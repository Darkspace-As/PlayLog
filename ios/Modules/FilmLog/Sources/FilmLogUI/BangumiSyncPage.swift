#if os(iOS)
import SwiftUI
import FilmLogCore

@MainActor struct BangumiSyncPage: View {
    @State private var username = ""
    @State private var token = ""
    @State private var offset = 0
    @State private var page: BangumiReader.Page?
    @State private var loading = false
    @State private var message: String?
    var body: some View {
        Form {
            Section("账号") {
                TextField("Bangumi 用户名",text:$username).textInputAutocapitalization(.never).autocorrectionDisabled()
                SecureField("访问令牌",text:$token).textInputAutocapitalization(.never)
            }.disabled(loading)
            Section("收藏预览") {
                Stepper("起始位置 \(offset)",value:$offset,in:0...1000000,step:50).disabled(loading)
                Button("读取收藏") { Task { await fetch() } }.disabled(loading)
                if loading { ProgressView() }
                if let page {
                    LabeledContent("收藏总数",value:"\(page.total)")
                    ForEach(Array(page.data.enumerated()),id:\.offset) { _, item in
                        VStack(alignment:.leading) {
                            Text("Bangumi #\(item.id)")
                            Text(item.ep_status.map{"已记录 \($0) 集"} ?? "进度未知").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                if let message { Text(message) }
            }
            Section { Text("当前仅预览收藏，尚未建立 Bangumi 与本地作品的身份映射，不修改片库。").font(.caption) }
        }.navigationTitle("Bangumi").toolbar(.hidden,for:.tabBar)
        .onChange(of:username) { _,_ in page = nil }.onChange(of:token) { _,_ in page = nil }.onChange(of:offset) { _,_ in page = nil }
    }
    private func fetch() async {
        loading = true; page = nil; message = nil; defer { loading = false }
        do { page = try await BangumiReader.fetch(username:username,token:token,offset:offset) }
        catch { message = "读取失败，请检查授权与网络。" }
    }
}
#endif
