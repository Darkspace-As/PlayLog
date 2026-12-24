#if os(iOS)
import SwiftUI
import FilmLogCore

@MainActor struct ServerSyncPage: View {
    @ObservedObject var model: LibraryModel
    let provider: Provider
    @State private var base = ""
    @State private var userID = ""
    @State private var token = ""
    @State private var connection = UUID().uuidString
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
                TextField("固定来源 UUID",text:$connection).textInputAutocapitalization(.never)
                Text("同一服务器账号使用相同 UUID，不同账号使用不同 UUID。令牌仅在当前页面使用。").font(.caption)
            }.disabled(loading || pending != nil)
            Section("状态同步") {
                Stepper("起始位置 \(start)",value:$start,in:0...1000000,step:100).disabled(loading || pending != nil)
                Button("读取状态") { Task { await fetch() } }.disabled(loading || pending != nil || !model.ready)
                if let pending {
                    LabeledContent("响应大小",value:"\(pending.count) 字节")
                    Button("确认保存状态") { Task { await save(pending) } }.disabled(loading || model.busy)
                    Button("取消",role:.cancel) { self.pending = nil }.disabled(loading)
                }
                if loading { ProgressView() }
            }
            if let message { Section("结果") { Text(message) } }
        }.navigationTitle(provider == .jellyfin ? "Jellyfin" : "Emby").toolbar(.hidden,for:.tabBar)
    }
    private func fetch() async {
        guard let url = URL(string:base), UUID(uuidString:connection) != nil else { message = "地址或来源 UUID 无效。"; return }
        loading = true; defer { loading = false }
        do { capturedAt = Date(); pending = try await ServerSnapshotReader.fetch(provider:provider,base:url,userID:userID,token:token,start:start); message = "已读取，可确认保存匹配状态。" }
        catch { message = "读取失败，请检查 HTTPS、授权及服务器版本。" }
    }
    private func save(_ data: Data) async {
        guard let id = UUID(uuidString:connection) else { return }
        loading = true; defer { loading = false }
        do {
            let result = try await model.saveSnapshots(data,source:Source(provider,connection:id,profile:model.profile),capturedAt:capturedAt)
            message = "读取 \(result.received) 项，匹配 \(result.snapshots.count) 项，未匹配 \(result.unmatched) 项。状态已处理，不生成观看历史。"
            pending = nil
        } catch { message = "保存失败或身份冲突，原有状态保留。" }
    }
}
#endif
