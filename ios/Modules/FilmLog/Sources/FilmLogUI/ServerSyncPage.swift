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

    var body: some View {
        Form {
            Section("服务器") {
                TextField("HTTPS 地址",text:$base).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField(provider == .jellyfin ? "原用户 ID（选填）" : "用户 ID", text: $userID)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("访问令牌",text:$token).textInputAutocapitalization(.never).autocorrectionDisabled()
                Text(provider == .jellyfin ? "使用可信服务器的个人令牌核对当前用户。" : "仅使用可信服务器和自己的用户 ID。")
                    .font(.caption)
            }.disabled(loading || pending != nil)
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
                    }.disabled(loading || !model.ready || base.isEmpty || token.isEmpty
                               || (provider == .emby && userID.isEmpty) || !(0...1_000_000).contains(start))
                        .accessibilityIdentifier("film.server.preview")
                    if start > 0 {
                        Button("回到开头") { reset() }.disabled(loading)
                    }
                }
            }
            if let pending, let preview {
                Section("本次读取") {
                    LabeledContent("账号来源", value: String(pending.source.connection.uuidString.prefix(8)))
                    LabeledContent("响应页数", value: "\(pending.pageCount)")
                    LabeledContent("匹配", value: "\(preview.snapshots.count) / \(preview.received)")
                    LabeledContent("未匹配", value: "\(preview.unmatched)")
                    LabeledContent("服务器总数", value: pending.total.map { String($0) } ?? "未知")
                    if let next = pending.nextStart { LabeledContent("下次起始位置", value: "\(next)") }
                    if !preview.snapshots.isEmpty {
                        NavigationLink("查看匹配作品") {
                            List(preview.snapshots, id: \.self) { row in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(model.entries.first { $0.id == row.target.work }?.item.title ?? "未匹配")
                                    Text(row.positionSeconds.map { "播放位置 \($0.formatted()) 秒" } ?? "播放位置未知")
                                        .foregroundStyle(.secondary).font(.caption)
                                }
                            }.navigationTitle("匹配作品")
                        }
                        Button("确认保存匹配状态") { saving = Task { await save(pending) } }
                            .disabled(loading || model.busy)
                    } else if let next = pending.nextStart, next <= 1_000_000 {
                        Button("跳过未匹配项并继续") { finish(pending); message = "未保存任何状态。" }
                    }
                    Button("放弃本次读取", role:.cancel) { self.pending = nil; self.preview = nil; message = nil }
                        .disabled(loading)
                }
            }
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
            .onDisappear { reading?.cancel(); saving?.cancel() }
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
        let request = try ServerSnapshotReader.request(provider: provider, base: url, userID: spelling, token: token, start: start)
        guard var parts = request.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }),
              let host = parts.host else { throw FilmError.invalid }
        parts.host = host.lowercased()
        parts.query = nil
        if parts.port == 443 { parts.port = nil }
        guard let endpoint = parts.string else { throw FilmError.invalid }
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
                resolved = try await JellyfinAccount.identify(base: url, token: token, expected: userID)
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
            let selection = try await ServerSnapshotReader.fetchBatch(source: account, base: url, userID: resolved,
                                                                      token: token, start: start, pageLimit: pageLimit)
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
            case SyncReadError.unauthorized: message = "授权失败，请核对账号与令牌。"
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
                _ = try await JellyfinAccount.identify(base: url, token: token, expected: verifiedID)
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
