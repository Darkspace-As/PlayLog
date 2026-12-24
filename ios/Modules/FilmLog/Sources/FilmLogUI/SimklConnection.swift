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
    private struct Session: Codable {
        let id: UUID
        var grant: SimklGrant
        let account: Int64
        var cursor: SimklCursor?
        var automatic = false
        // Optional fields preserve grants created by the first V2 client.
        var automaticCheckedAt: Date?
        var suspended: Bool?
    }

    private(set) var connected = false
    private(set) var automatic = false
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
    private var lastCheck = Date.distantPast
    private let slot: String
    private static var operations = Set<String>()

    private let vault: any SimklVault
    private let service: SimklService

    init(vault: any SimklVault, service: SimklService = SimklService()) {
        self.slot = vault.slot
        self.vault = vault
        self.service = service
    }

    private func session() throws -> Session? {
        guard let bytes = try vault.read() else { return nil }
        let saved = try JSONDecoder().decode(Session.self, from: bytes)
        try saved.grant.validate()
        guard saved.account > 0 else { throw SimklFailure.invalid }
        return saved
    }
    private func persist(_ value: Session, new: Bool = false) throws {
        let data = try JSONEncoder().encode(value)
        if !new {
            guard try session()?.id == value.id else { throw FilmError.conflict }
        }
        try vault.save(data, new: new)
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
            if visibleSession != active?.id { needsRestart = false }
            visibleSession = active?.id
            suspended = active?.suspended == true
            automatic = active?.automatic == true && !suspended
            hasCursor = active?.cursor != nil
            if suspended || active?.id != pendingSession || active?.cursor != pendingCursor { discard() }
        } catch {
            discard()
            automatic = false
            suspended = true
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
        await run {
            guard var active = try session() else { load(); return }
            guard active.id == visibleSession else { throw FilmError.conflict }
            // Record the user's choice before awaiting the network. A retry,
            // another window or relaunch cannot silently resume collection.
            active.automatic = false
            active.suspended = true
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
            visibleSession = nil
            automatic = false
            suspended = false
            hasCursor = false
            needsRestart = false
            message = remote ? "撤销请求已受理，本机连接已移除。" : "仅移除本机连接，请在 Simkl 核对远端授权。"
        }
    }

    func setAutomatic(_ enabled: Bool) {
        guard !Self.operations.contains(slot) else { return }
        do {
            guard var active = try session() else { throw SimklFailure.disconnected }
            guard active.id == visibleSession else { throw FilmError.conflict }
            guard active.suspended != true, !enabled || active.cursor != nil else { throw FilmError.invalid }
            active.automatic = enabled
            try persist(active)
        } catch { message = "未能保存自动检查设置。" }
    }

    func discard() {
        pending = nil
        pendingSession = nil
        pendingCursor = nil
    }

    private func renew(_ current: Session) async throws -> Session {
        guard available else { throw CancellationError() }
        var value = current
        value.grant = try await service.refresh(current.grant)
        try Task.checkCancellation()
        guard available else { throw CancellationError() }
        // Simkl invalidates the previous access token immediately.
        guard try await service.identify(value.grant) == current.account else { throw SimklFailure.disconnected }
        try Task.checkCancellation()
        guard available else { throw CancellationError() }
        try persist(value)
        return value
    }

    private func authenticated<T>(_ operation: (Session) async throws -> T) async throws -> T {
        guard var active = try session() else { throw SimklFailure.disconnected }
        guard active.id == visibleSession else { throw FilmError.conflict }
        guard active.suspended != true else { throw SimklFailure.disconnected }
        guard available else { throw CancellationError() }
        let expiring = active.grant.expires.timeIntervalSinceNow < 86400
        if expiring { active = try await renew(active) }
        do { return try await operation(active) }
        catch SyncReadError.unauthorized where !expiring {
            try Task.checkCancellation()
            let replacement = try await renew(active)
            return try await operation(replacement)
        }
    }

    func foreground(_ model: any SimklArchive) async {
        load()
        guard available, automatic, hasCursor, !needsRestart, pending == nil, !busy, !model.busy, !Task.isCancelled,
              Date().timeIntervalSince(lastCheck) >= 900 else { return }
        await read(model, restart: false, automatically: true)
    }

    func read(_ model: any SimklArchive, restart: Bool, automatically: Bool = false) async {
        await run {
            if automatically {
                guard available, var active = try session(), active.id == visibleSession,
                      active.automatic, active.suspended != true, active.cursor != nil,
                      Date().timeIntervalSince(active.automaticCheckedAt ?? .distantPast) >= 900 else { return }
                try Task.checkCancellation()
                active.automaticCheckedAt = Date()
                try persist(active)
            }
            lastCheck = Date()
            discard()
            guard available else { throw CancellationError() }
            guard let previous = try session(), previous.id == visibleSession else { throw SimklFailure.disconnected }
            guard previous.suspended != true else { throw SimklFailure.disconnected }
            guard !restart || needsRestart else { throw FilmError.invalid }
            let cursor = restart ? nil : previous.cursor
            if let cursor {
                do { try await model.checkSimkl(cursor, account: previous.account) }
                catch FilmError.conflict {
                    needsRestart = true
                    message = "片库已更换，请从头重新核对。"
                    return
                }
            }
            try Task.checkCancellation()
            try await authenticated { active in
                guard previous.id == active.id, previous.cursor == active.cursor else { throw FilmError.conflict }
                let result = try await service.fetch(active.grant, active.account, model.profile, cursor) {
                    await MainActor.run { self.available }
                }
                try Task.checkCancellation()
                guard available else { throw CancellationError() }
                switch result {
                case .unchanged: message = "片库活动没有变化。"
                case .review(let batch):
                    let value = try await model.previewSimkl(batch)
                    try Task.checkCancellation()
                    guard available, try session()?.id == active.id else { throw FilmError.conflict }
                    pendingSession = active.id
                    pendingCursor = active.cursor
                    pending = value
                }
            }
        }
    }

    func apply(_ model: any SimklArchive, changes: Set<UUID>, skip: Bool) async {
        guard let pending else { return }
        await run {
            try await authenticated { active in
                guard active.id == pendingSession, active.cursor == pendingCursor else { throw FilmError.conflict }
                try await service.verify(active.grant, active.account, pending)
                try Task.checkCancellation()
                guard available, try session()?.id == active.id else { throw FilmError.conflict }
                let cursor = try await model.commitSimkl(pending, account: active.account, changes: changes, skip: skip)
                discard()
                var updated = active
                updated.cursor = cursor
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
#endif
