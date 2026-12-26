#if os(iOS)
import SwiftUI
import FilmLogCore
import CryptoKit

// Scope the stable local key to the provider and account, without using
// tokens (which rotate) or retaining an address or account name.
func filmSourceID(provider: Provider, identity: String) -> UUID {
    let bytes = Array(SHA256.hash(data: Data(("FilmLog/" + provider.rawValue + "/" + identity).utf8)))
    return UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                       bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
}

struct PlaybackSnapshotsPage: View {
    let states: [StateSnapshot]
    var body: some View {
        List {
            ForEach(states, id: \.self) { state in
                Section {
                    LabeledContent("账号来源", value: String(state.source.connection.uuidString.prefix(8)))
                    if let episode = state.target.episode {
                        LabeledContent("单集标识", value: String(episode.uuidString.prefix(8)))
                    }
                    LabeledContent("播放位置", value: state.positionSeconds.map { "\($0.formatted(.number.precision(.fractionLength(0...1)))) 秒" } ?? "未知")
                    LabeledContent("播放次数", value: state.playCount.map { "\($0)" } ?? "未知")
                    LabeledContent("已播完", value: state.played.map { $0 ? "是" : "否" } ?? "未知")
                    LabeledContent("上次播放", value: state.lastPlayed?.formatted() ?? "未知")
                    LabeledContent("读取于", value: state.capturedAt.formatted())
                } header: { Text(state.source.provider == .jellyfin ? "Jellyfin" : "Emby") }
            }
        }.navigationTitle("服务器播放进度").toolbar(.hidden, for: .tabBar)
    }
}

@MainActor struct ServerSyncPage: View {
    @ObservedObject var model: LibraryModel
    let provider: Provider
    @Environment(\.scenePhase) private var phase
    @Environment(\.filmLogAutomaticRefreshAllowed) private var permitted
    @State private var challenge: JellyfinQuickConnect.Challenge?
    @State private var paired: JellyfinQuickConnect.Session?
    @State private var pairing: Task<Void, Never>?
    @State private var showingMatches = false
    @State private var base = ""
    @State private var userID = ""
    @State private var token = ""
    @State private var verifiedID: String?
    @State private var continuationSource: Source?
    @State private var preview: ServerSnapshotReader.Preview?
    @State private var pending: ServerSnapshotReader.Batch?
    @State private var pageLimit = 1
    @State private var start = 0
    @State private var loading = false
    @State private var reading: Task<Void, Never>?
    @State private var saving: Task<Void, Never>?
    @State private var message: String?

    private var available: Bool { phase == .active && permitted }
    private var validBase: Bool { URL(string: base).map(JellyfinQuickConnect.validBase) == true }

    var body: some View {
        Form {
            server
            if provider == .jellyfin && token.isEmpty { quickConnect }
            if challenge == nil { reader }
            if let pending, let preview { results(pending, preview) }
            if let message { Section("结果") { Text(message) } }
            if !token.isEmpty {
                Button("清空本页连接", role: .destructive) {
                    reset()
                    token = ""
                    userID = ""
                    base = ""
                }.disabled(loading && reading == nil)
            }
        }.navigationTitle(provider == .jellyfin ? "Jellyfin" : "Emby").toolbar(.hidden,for:.tabBar)
            .onChange(of: base) { _, _ in reset() }
            .onChange(of: userID) { _, _ in reset() }
            .onChange(of: token) { _, _ in reset() }
            .onChange(of: available) { _, allowed in
                if !allowed {
                    pairing?.cancel()
                    if paired != nil { reading?.cancel(); saving?.cancel() }
                }
            }
            .onDisappear {
                pairing?.cancel()
                reading?.cancel()
                saving?.cancel()
                if !showingMatches { leaveQuickConnect() }
            }
            .navigationDestination(isPresented: $showingMatches) {
                if let preview { matches(preview) }
            }
    }

    private var server: some View {
        Section("服务器") {
            TextField("HTTPS 地址",text:$base).textInputAutocapitalization(.never).autocorrectionDisabled()
                .accessibilityIdentifier("film.server.base")
            TextField(provider == .jellyfin ? "原用户 ID（选填）" : "用户 ID", text: $userID)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
            if challenge == nil && paired == nil {
                SecureField("访问令牌",text:$token).textInputAutocapitalization(.never).autocorrectionDisabled()
            }
        }.disabled(loading || pending != nil || challenge != nil || paired != nil)
    }

    private var reader: some View {
        Section("只读预览") {
            LabeledContent("起始位置") {
                TextField("位置", value: $start, format: .number.grouping(.never))
                    .keyboardType(.numberPad).multilineTextAlignment(.trailing)
            }.disabled(loading || pending != nil)
            Stepper("最多读取 \(pageLimit) 页", value: $pageLimit, in: 1...10)
                .disabled(loading || pending != nil)
            if let reading {
                ProgressView("读取中…")
                Button("停止读取", role: .cancel) { reading.cancel() }
            } else if pending == nil {
                Button("读取并预览") {
                    reading = Task { await fetch() }
                }.disabled(loading || !model.ready || base.isEmpty || (token.isEmpty && paired == nil)
                           || (paired != nil && !available) || (provider == .emby && userID.isEmpty) || !(0...1_000_000).contains(start))
                    .accessibilityIdentifier("film.server.preview")
                if start > 0 {
                    Button("回到开头") { reset() }.disabled(loading)
                }
            }
        }
    }

    private func results(_ pending: ServerSnapshotReader.Batch, _ preview: ServerSnapshotReader.Preview) -> some View {
        Section("本次读取") {
            LabeledContent("账号来源", value: String(pending.source.connection.uuidString.prefix(8)))
            LabeledContent("响应页数", value: "\(pending.pageCount)")
            LabeledContent("匹配", value: "\(preview.snapshots.count) / \(preview.received)")
            LabeledContent("未匹配", value: "\(preview.unmatched)")
            LabeledContent("服务器总数", value: pending.total.map { String($0) } ?? "未知")
            if let next = pending.nextStart { LabeledContent("下次起始位置", value: "\(next)") }
            if !preview.snapshots.isEmpty {
                Button("查看匹配作品") { showingMatches = true }
                Button("确认保存匹配状态") { saving = Task { await save(pending) } }
                    .disabled(loading || model.busy || (paired != nil && !available))
            } else if let next = pending.nextStart, next <= 1_000_000 {
                Button("跳过未匹配项并继续") { finish(pending); message = "未保存任何状态。" }
            }
            Button("放弃本次读取", role:.cancel) { self.pending = nil; self.preview = nil; message = nil }
                .disabled(loading)
        }
    }

    private func matches(_ preview: ServerSnapshotReader.Preview) -> some View {
        List(preview.snapshots, id: \.self) { row in
            VStack(alignment: .leading, spacing: 4) {
                Text(model.entries.first { $0.id == row.target.work }?.item.title ?? "未匹配")
                Text(row.positionSeconds.map { "播放位置 \($0.formatted()) 秒" } ?? "播放位置未知")
                    .foregroundStyle(.secondary).font(.caption)
            }
        }.navigationTitle("匹配作品")
    }

    private var quickConnect: some View {
        Section {
            if let paired {
                Label("已配对 · 临时会话", systemImage: "checkmark.shield")
                LabeledContent("配对用户", value: String(paired.account.prefix(8))).privacySensitive()
                Button("退出本次配对", role: .destructive) { leaveQuickConnect() }.disabled(loading)
            } else if loading {
                ProgressView("正在连接…")
                Button("停止", role: .cancel) { pairing?.cancel() }
            } else if let code = challenge {
                Text(code.code).font(.title2.monospaced().bold()).privacySensitive()
                    .accessibilityLabel("配对码 " + code.code.map(String.init).joined(separator: " "))
                LabeledContent("到期", value: code.expires.formatted(date: .omitted, time: .standard))
                Button("已在 Jellyfin 批准，读取预览") {
                    pairing = Task { await signIn(code) }
                }.disabled(!available || !model.ready)
                Button("取消配对", role: .cancel) {
                    challenge = nil
                    message = "已取消。若已在其他设备批准，请在 Jellyfin 中核对本次会话。"
                }
            } else {
                Button("获取配对码") {
                    pairing = Task { await beginPairing() }
                }.disabled(!validBase || !available || !model.ready || !JellyfinQuickConnect.validExpectedAccount(userID)
                           || !(0...1_000_000).contains(start))
                    .accessibilityIdentifier("film.server.quickConnect")
            }
        } header: { Text("Quick Connect") } footer: {
            if !permitted { Text("宿主已暂停配对读取。") }
            else if !JellyfinQuickConnect.validExpectedAccount(userID) { Text("原用户 ID 需为 Jellyfin 用户标识，也可留空。") }
            else if challenge != nil { Text("请在已登录的 Jellyfin 设备上输入配对码。") }
            else { Text("个人会话可能具有写权限。FilmLog 只读取状态，离开时请求注销。") }
        }
    }

    private func beginPairing() async {
        guard !loading, available, let address = URL(string: base) else { pairing = nil; return }
        loading = true
        message = nil
        defer { loading = false; pairing = nil }
        do {
            let value = try await JellyfinQuickConnect.start(base: address)
            try Task.checkCancellation()
            guard available, address == URL(string: base) else { return }
            challenge = value
        } catch JellyfinQuickConnect.Failure.unavailable {
            message = "此服务器未启用 Quick Connect，仍可使用个人访问令牌。"
        } catch { message = Task.isCancelled ? nil : "无法获取配对码，请核对服务器地址与网络。" }
    }

    private func signIn(_ code: JellyfinQuickConnect.Challenge) async {
        guard available, !loading else { pairing = nil; return }
        loading = true
        defer { loading = false; pairing = nil }
        do {
            let session = try await JellyfinQuickConnect.signIn(code, expected: userID)
            paired = session
            challenge = nil
            guard !Task.isCancelled, available else { leaveQuickConnect(); return }
            reading = pairing
            await fetch()
        } catch JellyfinQuickConnect.Failure.notApproved {
            message = "尚未确认批准，请在 Jellyfin 核对配对码后重试。"
        } catch JellyfinQuickConnect.Failure.expired {
            challenge = nil
            message = "配对码已过期，请重新获取。"
        } catch SyncReadError.unauthorized {
            challenge = nil
            message = "配对账号与填写的用户 ID 不符，请重新核对。"
        } catch {
            challenge = nil
            message = "登录未完成。若已批准，请在 Jellyfin 核对并移除本次会话。"
        }
    }

    private func leaveQuickConnect() {
        challenge = nil
        guard let session = paired else { return }
        paired = nil
        reset()
        Task {
            do { try await session.logout() }
            catch {
                model.log(.logoutUnconfirmed)
                model.errorMessage = "未确认 Jellyfin 注销，请在已登录设备上移除本次 FilmLog 会话。"
            }
        }
    }

    private func reset() {
        reading?.cancel()
        start = 0
        verifiedID = nil
        continuationSource = nil
        preview = nil
        pending = nil
        message = nil
    }

    // Keep the historical HTTPS endpoint key even though current Jellyfin
    // requests use /Items?UserId= instead of the legacy route.
    private func source(url: URL, spelling: String) throws -> Source {
        let endpoint = try ServerSnapshotReader.sourceIdentity(provider: provider, base: url, userID: spelling)
        let id = filmSourceID(provider: provider, identity: endpoint)
        return Source(provider, connection: id, profile: model.profile)
    }

    private func fetch() async {
        loading = true
        defer { loading = false; reading = nil }
        guard let url = URL(string:base) else { message = "地址无效。"; return }
        message = nil
        do {
            let resolved: String
            if provider == .jellyfin {
                if let paired {
                    guard available else { throw CancellationError() }
                    resolved = try await paired.identify(base: url, expected: userID)
                } else {
                    resolved = try await JellyfinAccount.identify(base: url, token: token, expected: userID)
                }
                try Task.checkCancellation()
            } else { resolved = userID }
            let spelling: String
            if provider == .jellyfin && userID.isEmpty {
                let known = Set(model.snapshots.map(\.source))
                spelling = try JellyfinAccount.preservingLegacySpelling(resolved) { value in
                    known.contains(try source(url: url, spelling: value))
                }
            } else { spelling = resolved }
            let account = try source(url: url, spelling: spelling)
            if let continuationSource, start > 0, account != continuationSource { throw FilmError.conflict }
            let selection: ServerSnapshotReader.Batch
            if let paired {
                guard available else { throw CancellationError() }
                selection = try await paired.fetch(source: account, base: url, userID: resolved, start: start, pageLimit: pageLimit)
            } else {
                selection = try await ServerSnapshotReader.fetchBatch(source: account, base: url, userID: resolved,
                                                                      token: token, start: start, pageLimit: pageLimit)
            }
            let result = try await model.previewSnapshots(selection)
            try Task.checkCancellation()
            preview = result
            verifiedID = resolved
            pending = selection
            message = result.received == 0 ? "本次没有返回项目。" : "仅预览，尚未写入。"
        } catch {
            if Task.isCancelled { message = "读取已取消，起始位置不变。"; return }
            model.log(.syncFailed)
            switch error {
            case SyncReadError.unauthorized:
                if paired != nil { leaveQuickConnect() }
                message = "授权失败，请核对账号与令牌。"
            case SyncReadError.response(400) where provider == .jellyfin:
                message = "请使用可核对当前用户的 Jellyfin 个人令牌，并检查服务器地址。"
            case SyncReadError.rateLimited: message = "请求过于频繁，请稍后从原位置重试。"
            case FilmError.conflict: message = "账号或分页不一致，请核对原用户 ID 并从头读取。"
            default: message = "读取失败，未保存任何项目。请核对连接，或减少页数重试。"
            }
        }
    }

    private func finish(_ batch: ServerSnapshotReader.Batch) {
        pending = nil
        preview = nil
        if let next = batch.nextStart, next <= 1_000_000 {
            start = next
            continuationSource = batch.source
        }
    }

    private func save(_ batch: ServerSnapshotReader.Batch) async {
        guard let preview else { return }
        loading = true; defer { loading = false; saving = nil }
        do {
            try Task.checkCancellation()
            if provider == .jellyfin {
                guard let url = URL(string: base), let verifiedID else { throw FilmError.invalid }
                if let paired {
                    guard available else { throw CancellationError() }
                    _ = try await paired.identify(base: url, expected: verifiedID)
                } else {
                    _ = try await JellyfinAccount.identify(base: url, token: token, expected: verifiedID)
                }
                try Task.checkCancellation()
            }
            let result = try await model.saveSnapshots(batch, expected: preview.snapshots)
            message = "匹配 \(result.snapshots.count) 项，未匹配 \(result.unmatched) 项。状态已处理，不生成观看历史。"
            if let next = batch.nextStart, next > 1_000_000 {
                message = "本批已处理，后续位置超过可读范围，仍有未验证项目。"
            }
            finish(batch)
        } catch SyncReadError.unauthorized {
            model.log(.syncFailed)
            if paired != nil { leaveQuickConnect() }
            reset()
            message = "需要重新核对当前账号，原有状态保留。"
        } catch {
            if Task.isCancelled { return }
            model.log(.syncFailed)
            message = "保存失败或身份冲突，原有状态保留。可重试或重新预览。"
        }
    }
}
#endif
