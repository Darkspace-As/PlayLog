#if os(iOS)
import SwiftUI
import FilmLogCore

@MainActor struct OtherProviderPage: View {
    let provider: Provider
    @Environment(\.scenePhase) private var phase
    @Environment(\.filmLogAutomaticRefreshAllowed) private var permitted
    @State private var task: Task<Void, Never>?
    private var mayRead: Bool { phase == .active && (provider != .simkl || permitted) }
    @State private var address = ""
    @State private var token = ""
    @State private var clientID = ""
    @State private var start = 0
    @State private var loading = false
    @State private var message: String?
    var body: some View {
        Form {
            Section("连接") {
                if provider == .plex { TextField("HTTPS 服务器地址",text:$address).textInputAutocapitalization(.never); Stepper("起始位置 \(start)",value:$start,in:0...1000000,step:100) }
                else { TextField("Client ID",text:$clientID).textInputAutocapitalization(.never) }
                SecureField("访问令牌",text:$token).textInputAutocapitalization(.never)
            }.disabled(loading)
            Section("只读预览") {
                Button("读取") { task = Task { await fetch() } }.disabled(loading || !mayRead)
                if loading { ProgressView() }
                if let message { Text(message) }
            }
            Section { Text("当前仅显示读取数量，不导入未核验账号或未匹配影视的记录。").font(.caption) }
        }.navigationTitle(provider == .plex ? "Plex" : "Simkl").toolbar(.hidden,for:.tabBar)
        .onDisappear { task?.cancel(); token = "" }
        .onChange(of: mayRead) { _, allowed in if !allowed { task?.cancel() } }
        .onChange(of:address) { _,_ in message = nil }.onChange(of:token) { _,_ in message = nil }.onChange(of:clientID) { _,_ in message = nil }.onChange(of:start) { _,_ in message = nil }
    }
    private func fetch() async {
        guard mayRead, !Task.isCancelled else { return }
        loading = true; message = nil; defer { loading = false }
        do {
            if provider == .plex {
                guard let url = URL(string:address) else { throw FilmError.invalid }
                let rows = try await PlexHistoryReader.fetch(base:url,token:token,start:start)
                message = "读取 \(rows.count) 条历史，尚未导入。"
            } else {
                let result = try await SimklReader.fetch(token:token,clientID:clientID)
                guard mayRead, !Task.isCancelled else { return }
                message = "电影：\(result.movies.map { String($0.count) } ?? "未知")；剧集：\(result.shows.map { String($0.count) } ?? "未知")；动漫：\(result.anime.map { String($0.count) } ?? "未知")。"
            }
        } catch where Task.isCancelled { message = "读取已停止。" }
        catch { message = "读取失败，请检查授权、网络及接口版本。" }
    }
}
#endif
