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
    @State private var source: Source?
    @State private var preview: ServerSnapshotReader.Preview?
    @State private var start = 0
    @State private var loading = false
    @State private var message: String?
    @State private var pending: Data?
    @State private var capturedAt = Date()
    var body: some View {
        Form {
            Section("服务器") {
                TextField("HTTPS 地址",text:$base).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("用户 ID",text:$userID).textInputAutocapitalization(.never)
                SecureField("访问令牌",text:$token).textInputAutocapitalization(.never)
                Text("仅使用可信服务器和自己的用户 ID。令牌仅在此页面使用。").font(.caption)
            }.disabled(loading || pending != nil)
            Section("状态同步") {
                Stepper("起始位置 \(start)",value:$start,in:0...1000000,step:100).disabled(loading || pending != nil)
                Button("读取状态") { Task { await fetch() } }.disabled(loading || pending != nil || !model.ready)
                if let pending, let preview {
                    LabeledContent("匹配", value: "\(preview.snapshots.count) / \(preview.received)")
                    LabeledContent("未匹配", value: "\(preview.unmatched)")
                    Button("确认保存状态") { Task { await save(pending) } }.disabled(loading || model.busy || preview.snapshots.isEmpty)
                    Button("取消",role:.cancel) { self.pending = nil }.disabled(loading)
                }
                if loading { ProgressView() }
            }
            if let message { Section("结果") { Text(message) } }
        }.navigationTitle(provider == .jellyfin ? "Jellyfin" : "Emby").toolbar(.hidden,for:.tabBar)
    }
    private func fetch() async {
        guard let url = URL(string:base) else { message = "地址无效。"; return }
        loading = true; defer { loading = false }
        do {
            let request = try ServerSnapshotReader.request(provider: provider, base: url, userID: userID, token: token, start: start)
            guard var parts = request.url.flatMap({ URLComponents(url: $0, resolvingAgainstBaseURL: false) }),
                  let host = parts.host else { throw FilmError.invalid }
            parts.host = host.lowercased()
            parts.query = nil
            if parts.port == 443 { parts.port = nil }
            guard let endpoint = parts.string else { throw FilmError.invalid }
            let id = filmSourceID(provider: provider, identity: endpoint)
            let account = Source(provider, connection: id, profile: model.profile)
            capturedAt = Date()
            let bytes = try await SyncTransport.read(request)
            preview = try await model.previewSnapshots(bytes, source: account, capturedAt: capturedAt)
            source = account
            pending = bytes
            message = "已读取，未匹配的项目不会写入。"
        } catch { model.log(.syncFailed); message = "读取失败，请检查 HTTPS、授权及服务器版本。" }
    }
    private func save(_ data: Data) async {
        guard let source, let preview else { return }
        loading = true; defer { loading = false }
        do {
            let result = try await model.saveSnapshots(data,source:source,capturedAt:capturedAt,expected:preview.snapshots)
            message = "读取 \(result.received) 项，匹配 \(result.snapshots.count) 项，未匹配 \(result.unmatched) 项。状态已处理，不生成观看历史。"
            pending = nil
        } catch { model.log(.syncFailed); message = "保存失败或身份冲突，原有状态保留。" }
    }
}
#endif
