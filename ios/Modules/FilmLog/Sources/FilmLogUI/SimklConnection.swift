#if os(iOS) || os(Linux)
import Foundation
import Observation
import FilmLogCore

@MainActor protocol SimklVault {
    var slot: String { get }
    func read() throws -> Data?
    func save(_ data: Data, new: Bool) throws
    func remove() throws
}

@MainActor protocol SimklArchive {
    var profile: UUID { get }
    var busy: Bool { get }
    func checkSimkl(_ cursor: SimklCursor, account: Int64) async throws
    func previewSimkl(_ batch: SimklBatch) async throws -> SimklPreview
    func commitSimkl(_ preview: SimklPreview, account: Int64, changes: Set<UUID>, skip: Bool) async throws -> SimklCursor
}

struct SimklService {
    var begin = SimklOAuth.begin
    var authorize = SimklOAuth.authorize
    var identify = SimklSync.identify
    var refresh = SimklOAuth.refresh
    var revoke = SimklOAuth.revoke
    var fetch = SimklSync.fetch
    var verify = SimklSync.verify
}

/// A single locally bound OAuth grant per archive. No grant or cursor goes
/// into scene state, app defaults, the SQLite store or an exported backup.
@MainActor @Observable final class SimklConnection {
    private struct Review: Codable {
        let id: UUID
        let date: Date
        let count: Int
        var data: Data?
    }
    enum ForegroundInterval: Int, CaseIterable, Codable {
        case quarterHour = 900, hour = 3600, sixHours = 21600, day = 86400
        var title: String { self == .quarterHour ? "15 分钟" : "\(rawValue / 3600) 小时" }
    }

    private struct Session: Codable {
        let id: UUID
        var grant: SimklGrant
        let account: Int64
        var cursor: SimklCursor?
        var automatic = false
        // Optional fields preserve grants created by the first V2 client.
        var automaticCheckedAt: Date?
        var foregroundInterval: ForegroundInterval?
        var retryLevel: Int?

        // Both readers share an attempt timestamp and transient backoff.
        // Only foreground reads use the user's foreground interval.
        func earliest(foreground: Bool, now: Date) -> Date? {
            guard let last = automaticCheckedAt, last <= now else { return nil }
            let preferred = foreground ? (foregroundInterval ?? .quarterHour).rawValue : 900
            let delay = 900 << min(4, max(0, retryLevel ?? 0))
            return last.addingTimeInterval(TimeInterval(max(preferred, delay)))
        }
        var suspended: Bool?
        var background: Bool?
        var review: Review?
        var requiresFullScan: Bool?
        var permitsBackground: Bool {
            background == true && suspended != true && requiresFullScan != true && cursor?.supportsDelta == true
        }
    }

    private(set) var connected = false
    private(set) var automatic = false
    private(set) var backgroundEnabled = false
    private(set) var canEnableBackground = false
    private(set) var reviewCount: Int?
    private(set) var reviewDate: Date?
    private(set) var suspended = false
    private(set) var hasCursor = false
    private(set) var needsRestart = false
    private(set) var device: SimklDevice?
    private(set) var pending: SimklPreview?
    private(set) var busy = false
    private(set) var message: String?
    var available = false
    private var visibleSession: UUID?
    private var pendingSession: UUID?
    private var pendingCursor: SimklCursor?
    private var pendingReviewID: UUID?
    private var visibleReviewID: UUID?
    private var backgroundPermission: (@MainActor () -> Bool)?
    private(set) var checkingAutomatically = false
    private var foregroundStopped = false
    private static var foregroundStops = [String: () -> Void]()
    private var canRequest: Bool {
        available && !foregroundStopped && !Task.isCancelled && (backgroundPermission?() ?? true)
    }

    /// A refresh, response or preview may finish after the keychain slot has
    /// changed. Never replace later credentials or resurrect a revoked switch.
    private func checkRead(_ expected: Session) throws {
        guard canRequest, let current = try session(), current.id == expected.id,
              current.grant == expected.grant, current.account == expected.account,
              current.suspended != true, current.cursor == expected.cursor,
              current.requiresFullScan == expected.requiresFullScan,
              current.review?.id == expected.review?.id,
              current.foregroundInterval == expected.foregroundInterval,
              current.retryLevel == expected.retryLevel, current.automaticCheckedAt == expected.automaticCheckedAt,
              current.automatic == expected.automatic, current.background == expected.background,
              !checkingAutomatically || current.automatic,
              backgroundPermission == nil || current.permitsBackground else { throw CancellationError() }
    }
    private static var backgroundStops = [String: () -> Void]()
    private(set) var foregroundInterval = ForegroundInterval.quarterHour
    private(set) var lastAutomaticAttempt: Date?
    private(set) var earliestForeground: Date?
    private(set) var retrying = false
    private var lastCheck = Date.distantPast
    private let now: () -> Date
    private let slot: String
    private static var operations = Set<String>()

    private let vault: any SimklVault
    private let service: SimklService

    init(vault: any SimklVault, service: SimklService = SimklService(), now: @escaping () -> Date = Date.init) {
        self.now = now
        self.slot = vault.slot
        self.vault = vault
        self.service = service
    }

    private func session() throws -> Session? {
        guard let bytes = try vault.read() else { return nil }
        let saved = try JSONDecoder().decode(Session.self, from: bytes)
        try saved.grant.validate()
        guard saved.account > 0, (0...4).contains(saved.retryLevel ?? 0) else { throw SimklFailure.invalid }
        return saved
    }
    private func persist(_ value: Session, new: Bool = false) throws {
        let data = try JSONEncoder().encode(value)
        var notify = false, scheduleChanged = false
        if !new {
            guard let old = try session(), old.id == value.id else { throw FilmError.conflict }
            notify = old.permitsBackground != value.permitsBackground
            scheduleChanged = value.permitsBackground && backgroundPermission == nil &&
                (old.review?.id != value.review?.id || old.automaticCheckedAt != value.automaticCheckedAt ||
                 old.retryLevel != value.retryLevel)
        }
        try vault.save(data, new: new)
        showReview(value)
        if notify { NotificationCenter.default.post(name: FilmLogBackgroundRefresh.authorizationDidChange, object: nil) }
        else if scheduleChanged { NotificationCenter.default.post(name: FilmLogBackgroundRefresh.scheduleDidChange, object: nil) }
        connected = true
        visibleSession = value.id
        suspended = value.suspended == true
        automatic = value.automatic && !suspended
        hasCursor = value.cursor != nil
    }

    func load() {
        do {
            let active = try session()
            connected = active != nil
            needsRestart = active?.requiresFullScan == true
            visibleSession = active?.id
            suspended = active?.suspended == true
            automatic = active?.automatic == true && !suspended
            hasCursor = active?.cursor != nil
            showReview(active)
            if suspended || active?.id != pendingSession || active?.cursor != pendingCursor ||
               active?.review?.id != pendingReviewID { discard() }
        } catch {
            discard()
            automatic = false
            suspended = true
            showReview(nil)
            message = "无法读取本机授权，请解锁后重试。"
        }
    }

    private func run(_ action: () async throws -> Void) async {
        guard Self.operations.insert(slot).inserted else {
            message = "另一个窗口正在操作此账号，请稍后重试。"
            return
        }
        busy = true
        message = nil
        defer {
            busy = false
            Self.operations.remove(slot)
        }
        do { try await action() }
        catch is CancellationError { message = "操作已停止。" }
        catch SimklFailure.invalid { message = "无法核对授权或服务响应，操作已停止。" }
        catch SimklFailure.client { message = "请核对 Simkl AUTH V2 的公开 Client ID。" }
        catch SimklFailure.denied { message = "已拒绝授权。未连接 Simkl。" }
        catch SimklFailure.expired { message = "授权码已过期。若已经批准，请在 Simkl 核对连接后再申请。" }
        catch SimklFailure.scope {
            if visibleSession != nil { denyFurtherReads() }
            else { message = "未取得预期的只读权限，请核对 Simkl 应用配置和账号授权。" }
        }
        catch SimklFailure.disconnected { denyFurtherReads() }
        catch SyncReadError.unauthorized { denyFurtherReads() }
        catch SimklFailure.archiveTooLarge { message = "导入后会超出影视备份的恢复上限，已回滚本次更改。" }
        catch SimklFailure.tooLarge { message = "拆分后仍超过单次处理上限，片库和同步位置均未更新。" }
        catch SyncReadError.rateLimited { message = "服务限流，请稍后重试。" }
        catch SimklFailure.rateLimited { message = "服务限流，请稍后重试。" }
        catch FilmError.conflict { discard(); message = "账号、片库或远端数据已变化，请重新核对。" }
        catch { message = "未能完成操作，请检查网络、授权或本机存储后重试。" }
    }

    private func denyFurtherReads() {
        discard()
        guard let visibleSession else {
            message = "未取得读取权限，请核对 Simkl 应用和账号。"
            return
        }
        do {
            guard var active = try session(), active.id == visibleSession else { load(); return }
            active.suspended = true
            active.automatic = false
            active.background = false
            active.review = nil
            try persist(active)
            message = "未取得读取权限，请移除本机连接后重新授权。"
        } catch {
            automatic = false
            suspended = true
            message = "目前无权读取。未能保存暂停状态，请解锁后断开连接。"
        }
    }

    func connect(clientID: String) async {
        await run {
            guard available else { throw CancellationError() }
            guard try session() == nil else { throw FilmError.conflict }
            let code = try await service.begin(clientID)
            try Task.checkCancellation()
            device = code
            defer { device = nil }
            let grant = try await service.authorize(code) { await MainActor.run { self.available } }
            try await bind(grant, expires: code.expires)
        }
    }

    func connectBrowser(_ authorize: () async throws -> SimklGrant) async {
        await run {
            guard available else { throw CancellationError() }
            guard try session() == nil else { throw FilmError.conflict }
            let expires = Date().addingTimeInterval(600)
            let grant = try await authorize()
            try await bind(grant, expires: expires)
        }
    }

    private func bind(_ grant: SimklGrant, expires: Date) async throws {
        do {
            try Task.checkCancellation()
            guard available else { throw CancellationError() }
            guard expires > Date() else { throw SimklFailure.expired }
            let account = try await service.identify(grant)
            try Task.checkCancellation()
            guard available else { throw CancellationError() }
            guard expires > Date() else { throw SimklFailure.expired }
            try persist(Session(id: UUID(), grant: grant, account: account), new: true)
            message = "已连接，可读取片库预览。"
        } catch {
            // Do not leave an unbound, usable grant behind on local failure.
            let cleanup = Task { try await self.service.revoke(grant) }
            do { try await cleanup.value }
            catch { message = "未保存授权，请在 Simkl 的连接应用中核对并撤销。"; return }
            throw error
        }
    }

    func disconnect(remote: Bool) async {
        let requestedSession = visibleSession
        if Self.backgroundStops[slot] != nil || Self.foregroundStops[slot] != nil {
            // Suspend both readers before waiting. A stale window must not
            // cancel a replacement user's operation, even for the same slot.
            do {
                guard var active = try session(), active.id == visibleSession else { throw FilmError.conflict }
                active.suspended = true
                active.automatic = false
                active.background = false
                active.review = nil
                Self.foregroundStops[slot]?()
                Self.backgroundStops[slot]?()
                try persist(active)
                discard()
            } catch {
                load()
                message = "未能暂停连接，请核对当前账号后重试。"
                return
            }
            for _ in 0..<40 where Self.operations.contains(slot) {
                do { try await Task.sleep(nanoseconds: 50_000_000) } catch { return }
            }
            guard !Self.operations.contains(slot) else {
                message = "已暂停读取，尚未断开。请稍后重试。"
                return
            }
        }
        await run {
            guard var active = try session() else { load(); return }
            guard active.id == requestedSession, active.id == visibleSession else { throw FilmError.conflict }
            // Record the user's choice before awaiting the network. A retry,
            // another window or relaunch cannot silently resume collection.
            active.automatic = false
            active.suspended = true
            active.background = false
            active.review = nil
            if remote {
                try persist(active)
                discard()
                do { try await service.revoke(active.grant) }
                catch {
                    message = "尚未确认撤销。已暂停读取，可重试撤销或仅移除本机连接。"
                    return
                }
            }
            guard try session()?.id == active.id else { throw FilmError.conflict }
            do { try vault.remove() }
            catch {
                if remote { message = "撤销请求已受理，但移除本机连接失败。请解锁后重试。" }
                else {
                    do {
                        try persist(active)
                        discard()
                        message = "本机连接未移除，已暂停读取。"
                    } catch { message = "无法移除本机连接，请解锁后重试。" }
                }
                return
            }
            discard()
            connected = false
            showReview(nil)
            NotificationCenter.default.post(name: FilmLogBackgroundRefresh.authorizationDidChange, object: nil)
            visibleSession = nil
            automatic = false
            suspended = false
            hasCursor = false
            needsRestart = false
            message = remote ? "撤销请求已受理，本机连接已移除。" : "仅移除本机连接，请在 Simkl 核对远端授权。"
        }
    }

    func setForegroundInterval(_ interval: ForegroundInterval) {
        do {
            guard !Self.operations.contains(slot), var active = try session(),
                  active.id == visibleSession, active.automatic, active.suspended != true,
                  (active.foregroundInterval ?? .quarterHour) == foregroundInterval else { throw FilmError.conflict }
            active.foregroundInterval = interval == .quarterHour ? nil : interval
            try persist(active)
            message = nil
        } catch {
            load()
            message = "连接或检查间隔已变化，请核对后重试。"
        }
    }

    func setAutomatic(_ enabled: Bool) {
        guard !Self.operations.contains(slot) || (!enabled && Self.foregroundStops[slot] != nil) else {
            message = "另一个窗口正在操作此连接，请稍后重试。"
            return
        }
        do {
            guard var active = try session() else { throw SimklFailure.disconnected }
            guard active.id == visibleSession else { throw FilmError.conflict }
            guard active.suspended != true, !enabled || (active.cursor != nil && active.requiresFullScan != true) else { throw FilmError.invalid }
            if !enabled { Self.foregroundStops[slot]?() }
            active.automatic = enabled
            try persist(active)
            message = enabled ? "已允许前台自动检查。" : "已关闭前台自动检查。"
        } catch {
            load()
            message = "未能保存前台自动检查设置，请解锁后重试。"
        }
    }

    func discard() {
        pending = nil
        pendingSession = nil
        pendingCursor = nil
        pendingReviewID = nil
    }

    private func renew(_ current: Session) async throws -> Session {
        try checkRead(current)
        var value = current
        do { value.grant = try await service.refresh(current.grant) }
        catch { try checkRead(current); throw error }
        try checkRead(current)
        // Simkl invalidates the previous access token immediately.
        let account: Int64
        do { account = try await service.identify(value.grant) }
        catch { try checkRead(current); throw error }
        try checkRead(current)
        guard account == current.account else { throw SimklFailure.disconnected }
        try persist(value)
        return value
    }

    private func authenticated<T>(_ operation: (Session) async throws -> T) async throws -> T {
        guard var active = try session() else { throw SimklFailure.disconnected }
        guard active.id == visibleSession else { throw FilmError.conflict }
        guard active.suspended != true else { throw SimklFailure.disconnected }
        guard canRequest else { throw CancellationError() }
        let expiring = active.grant.expires.timeIntervalSinceNow < 86400
        func perform(_ value: Session, justRenewed: Bool) async throws -> T {
            do {
                // An unchanged local slot is not evidence of the remote account.
                // Renewal already verified the same grant immediately above.
                if !justRenewed {
                    let account = try await service.identify(value.grant)
                    try checkRead(value)
                    guard account == value.account else { throw SimklFailure.disconnected }
                }
                return try await operation(value)
            } catch {
                // An error from an old request must not suspend the live grant.
                try checkRead(value)
                throw error
            }
        }
        do {
            if expiring { active = try await renew(active) }
            do { return try await perform(active, justRenewed: expiring) }
            catch SyncReadError.unauthorized where !expiring {
                active = try await renew(active)
                return try await perform(active, justRenewed: true)
            }
        } catch {
            // Retry only transient automatic reads. A cancellation, changed slot
            // or auth rejection must never rewrite a later permission.
            if checkingAutomatically || backgroundPermission != nil {
                let temporary: Bool
                switch error {
                case SyncReadError.rateLimited, SimklFailure.rateLimited, SimklFailure.unavailable: temporary = true
                case SyncReadError.response(let code): temporary = (500...599).contains(code)
                case let network as URLError: temporary = network.code != .cancelled
                default: temporary = false
                }
                if temporary {
                    try checkRead(active)
                    active.retryLevel = min(4, (active.retryLevel ?? 0) + 1)
                    try persist(active)
                }
            }
            throw error
        }
    }

    func foreground(_ model: any SimklArchive) async {
        load()
        if reviewCount != nil {
            if pending == nil { await restoreReview(model) }
            return
        }
        guard available, automatic, hasCursor, !needsRestart, pending == nil, !busy, !model.busy, !Task.isCancelled,
              (lastCheck > now() || now().timeIntervalSince(lastCheck) >= 900),
              (earliestForeground ?? .distantPast) <= now() else { return }
        await read(model, restart: false, automatically: true)
    }

    func read(_ model: any SimklArchive, restart: Bool, automatically: Bool = false) async {
        await run {
            defer {
                if checkingAutomatically {
                    Self.foregroundStops.removeValue(forKey: slot)
                    checkingAutomatically = false
                    foregroundStopped = false
                }
            }
            if automatically {
                guard available, var active = try session(), active.id == visibleSession,
                      active.automatic, active.suspended != true, active.cursor != nil,
                      (active.earliest(foreground: true, now: now()) ?? .distantPast) <= now() else { return }
                try Task.checkCancellation()
                active.automaticCheckedAt = now()
                try persist(active)
                checkingAutomatically = true
                Self.foregroundStops[slot] = { [weak self] in
                    self?.foregroundStopped = true
                    self?.automatic = false
                }
            }
            lastCheck = now()
            discard()
            guard canRequest else { throw CancellationError() }
            guard let previous = try session(), previous.id == visibleSession else { throw SimklFailure.disconnected }
            guard previous.suspended != true else { throw SimklFailure.disconnected }
            guard restart == (previous.requiresFullScan == true) else { throw FilmError.invalid }
            let cursor = restart ? nil : previous.cursor
            if let cursor {
                do { try await model.checkSimkl(cursor, account: previous.account) }
                catch FilmError.conflict {
                    try checkRead(previous)
                    try archiveChanged(previous)
                    message = "片库已更换，请从头重新核对。"
                    return
                }
            }
            try checkRead(previous)
            try await authenticated { active in
                guard previous.id == active.id, previous.cursor == active.cursor else { throw FilmError.conflict }
                let result = try await service.fetch(active.grant, active.account, model.profile, cursor) {
                    await MainActor.run { (try? self.checkRead(active)) != nil }
                }
                try checkRead(active)
                switch result {
                case .unchanged:
                    if active.review != nil || active.retryLevel != nil {
                        var updated = active
                        updated.review = nil
                        updated.retryLevel = nil
                        try persist(updated)
                    }
                    message = "片库活动没有变化。"
                case .review(let batch):
                    let value = try await model.previewSimkl(batch)
                    try checkRead(active)
                    if active.retryLevel != nil {
                        var updated = active
                        updated.retryLevel = nil
                        try persist(updated)
                    }
                    pendingReviewID = active.review?.id
                    pendingSession = active.id
                    pendingCursor = active.cursor
                    pending = value
                }
            }
        }
    }

    func apply(_ model: any SimklArchive, changes: Set<UUID>, skip: Bool, expected: UUID? = nil) async {
        guard let pending else { return }
        if let expected, expected != pending.id {
            message = "预览已更新，请重新选择。"
            return
        }
        await run {
            try await authenticated { active in
                guard active.id == pendingSession, active.cursor == pendingCursor,
                      active.review?.id == pendingReviewID else { throw FilmError.conflict }
                do { try await service.verify(active.grant, active.account, pending) }
                catch FilmError.conflict {
                    try checkRead(active)
                    // Never resurrect a known stale staged result after relaunch.
                    discard()
                    if active.review != nil {
                        var updated = active
                        updated.review = nil
                        try persist(updated)
                    }
                    message = "Simkl 片库已变化，请重新读取。原同步位置保留。"
                    return
                }
                try Task.checkCancellation()
                try checkRead(active)
                guard self.pending?.id == pending.id else {
                    throw FilmError.conflict
                }
                let cursor: SimklCursor
                do {
                    cursor = try await model.commitSimkl(pending, account: active.account, changes: changes, skip: skip)
                } catch FilmError.conflict {
                    // The remote position was verified but local rows changed.
                    // Rebuild against the new snapshot without replaying consent.
                    let revised = try await model.previewSimkl(pending.batch)
                    try Task.checkCancellation()
                    try checkRead(active)
                    self.pending = revised
                    message = "本机片库有变化或未能保存。已重新核对，请重新选择状态更新。"
                    return
                }
                discard()
                var updated = active
                updated.cursor = cursor
                updated.requiresFullScan = nil
                updated.review = nil
                do {
                    try persist(updated)
                    needsRestart = false
                    message = "新增 \(pending.additions.count) 部，更新 \(changes.count) 部。"
                } catch {
                    message = "片库已处理，但同步位置未确认。请重新读取并核对。"
                }
            }
        }
    }
}

extension SimklConnection {
    var backgroundSchedule: FilmLogBackgroundRefresh.Schedule? {
        do {
            guard let active = try session(), active.permitsBackground else { return .unauthorized }
            if active.review != nil { return .waitingForReview }
            return .ready(notBefore: active.earliest(foreground: false, now: now()))
        } catch { return nil }
    }

    var backgroundAuthorized: Bool {
        guard let backgroundSchedule else { return false }
        return backgroundSchedule != .unauthorized
    }

    private func showReview(_ value: Session?) {
        foregroundInterval = value?.foregroundInterval ?? .quarterHour
        lastAutomaticAttempt = value?.automaticCheckedAt
        earliestForeground = value?.earliest(foreground: true, now: now())
        retrying = (value?.retryLevel ?? 0) > 0
        backgroundEnabled = value?.permitsBackground == true
        canEnableBackground = value?.cursor?.supportsDelta == true && value?.suspended != true
            && value?.requiresFullScan != true
        let review = backgroundEnabled ? value?.review : nil
        visibleReviewID = review?.id
        reviewCount = review?.count
        reviewDate = review?.date
    }

    func setBackground(_ enabled: Bool) {
        guard !Self.operations.contains(slot) || (!enabled && Self.backgroundStops[slot] != nil) else {
            message = "另一个窗口正在操作此连接，请稍后重试。"
            return
        }
        do {
            guard var active = try session(), active.id == visibleSession,
                  !enabled || (active.suspended != true && active.requiresFullScan != true && active.cursor?.supportsDelta == true) else {
                throw FilmError.conflict
            }
            active.background = enabled
            if !enabled {
                Self.backgroundStops[slot]?()
                active.review = nil
                if pendingReviewID != nil { discard() }
            }
            try persist(active)
            message = enabled ? "已允许系统安排后台检查。" : "已停止后台检查。"
        } catch { message = "后台检查设置未保存，请解锁后重试。" }
    }

    func clearReview() {
        guard let seen = visibleReviewID else { discard(); return }
        guard !Self.operations.contains(slot) else { return }
        do {
            guard var active = try session(), active.id == visibleSession, active.review?.id == seen else {
                throw FilmError.conflict
            }
            active.review = nil
            try persist(active)
            discard()
            message = "待核对内容已清除，同步位置不变。"
        } catch { message = "无法清除待核对内容，请重新打开连接。" }
    }

    private func archiveChanged(_ active: Session) throws {
        needsRestart = true
        discard()
        var updated = active
        updated.requiresFullScan = true
        updated.automatic = false
        updated.background = false
        updated.review = nil
        try persist(updated)
    }

    private func restoreReview(_ model: any SimklArchive) async {
        guard available, !busy, !model.busy, !Task.isCancelled else { return }
        await run {
            guard let active = try session(), active.id == visibleSession, active.permitsBackground,
                  let cursor = active.cursor, let review = active.review, review.id == visibleReviewID else {
                throw FilmError.conflict
            }
            do { try await model.checkSimkl(cursor, account: active.account) }
            catch FilmError.conflict {
                try checkRead(active)
                try archiveChanged(active)
                throw FilmError.conflict
            }
            try checkRead(active)
            guard let data = review.data else {
                message = "待核对内容较多，请重新读取完整变化。"
                return
            }
            let batch = try SimklBatch.resume(data, cursor: cursor, received: review.count)
            let value = try await model.previewSimkl(batch)
            try Task.checkCancellation()
            try checkRead(active)
            pendingSession = active.id
            pendingCursor = cursor
            pendingReviewID = review.id
            pending = value
        }
    }

    /// Invoked on a separate, non-visual connection. Never commit works or
    /// advance the user's cursor without a foreground confirmation.
    func runBackground(profile: UUID, check: (SimklCursor, Int64) async throws -> Void,
                       permitted: @escaping @MainActor () -> Bool) async -> FilmLogBackgroundRefresh.Outcome {
        guard !Task.isCancelled else { return .cancelled }
        guard permitted() else { return .unavailable }
        guard Self.operations.insert(slot).inserted else { return .skipped }
        let wasAvailable = available
        backgroundPermission = permitted
        available = true
        Self.backgroundStops[slot] = { [weak self] in self?.available = false }
        defer {
            available = wasAvailable
            backgroundPermission = nil
            Self.backgroundStops.removeValue(forKey: slot)
            Self.operations.remove(slot)
        }
        do {
            guard var active = try session(), active.permitsBackground, active.review == nil,
                  let cursor = active.cursor,
                  (active.earliest(foreground: false, now: now()) ?? .distantPast) <= now() else { return .skipped }
            visibleSession = active.id
            do { try await check(cursor, active.account) }
            catch FilmError.conflict {
                try checkRead(active)
                try archiveChanged(active)
                return .unavailable
            }
            try Task.checkCancellation()
            try checkRead(active)
            active.automaticCheckedAt = now()
            try persist(active)
            return try await authenticated { latest in
                guard latest.id == active.id, latest.permitsBackground, latest.cursor == cursor else {
                    throw FilmError.conflict
                }
                let result = try await service.fetch(latest.grant, latest.account, profile, cursor) {
                    await MainActor.run { (try? self.checkRead(latest)) != nil }
                }
                guard (try? checkRead(latest)) != nil else { return .cancelled }
                try Task.checkCancellation()
                guard available, permitted() else { return .cancelled }
                do { try await check(cursor, latest.account) }
                catch FilmError.conflict {
                    try checkRead(latest)
                    try archiveChanged(latest)
                    return .unavailable
                }
                try Task.checkCancellation()
                try checkRead(latest)
                guard available, permitted(), var current = try session(), current.id == latest.id,
                      current.permitsBackground, current.cursor == cursor, current.review == nil else { return .cancelled }
                switch result {
                case .unchanged:
                    if current.retryLevel != nil {
                        current.retryLevel = nil
                        try persist(current)
                    }
                    return .unchanged
                case .review(let delta):
                    current.retryLevel = nil
                    current.review = Review(id: UUID(), date: Date(), count: delta.received,
                                            data: try delta.staged(for: cursor))
                    // Avoid unbounded password items on the device. When the
                    // envelope is large, retain only the count and time.
                    if try JSONEncoder().encode(current).count > 3_900 { current.review?.data = nil }
                    try Task.checkCancellation()
                    guard available, permitted() else { return .cancelled }
                    try persist(current)
                    return .updated
                }
            }
        } catch is CancellationError { return .cancelled }
        catch SimklFailure.disconnected { denyFurtherReads(); return .unavailable }
        catch SimklFailure.scope { denyFurtherReads(); return .unavailable }
        catch SyncReadError.unauthorized { denyFurtherReads(); return .unavailable }
        catch FilmError.conflict { return .unavailable }
        catch { return Task.isCancelled ? .cancelled : .failed }
    }
}
#endif
