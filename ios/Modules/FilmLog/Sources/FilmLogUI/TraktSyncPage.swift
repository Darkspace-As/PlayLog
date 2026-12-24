#if os(iOS)
import SwiftUI
import FilmLogCore

@MainActor struct TraktSyncPage: View {
    @ObservedObject var model: LibraryModel
    @State private var token = ""
    @State private var clientID = ""
    @State private var connection: UUID?
    @State private var confirmOverlap = false
    @State private var page = 1
    @State private var data: Data?
    @State private var preview: TraktImportPreview?
    @State private var message: String?
    @State private var loading = false
    var body: some View {
        Form {
            Section("授权") {
                SecureField("访问令牌",text:$token).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("Client ID",text:$clientID).textInputAutocapitalization(.never).autocorrectionDisabled()
                Text("使用令牌核对 Trakt 账号并读取历史。令牌仅在本页使用。").font(.caption)
            }.disabled(loading)
            Section("读取历史") {
                Stepper("第 \(page) 页",value:$page,in:1...10000).disabled(loading)
                Button("读取并预览") { Task { await fetch() } }.disabled(loading || model.busy || !model.ready)
                if loading { ProgressView() }
                if let preview {
                    LabeledContent("读取",value:"\(preview.received) 条")
                    LabeledContent("匹配",value:"\(preview.events.count) 条")
                    LabeledContent("未匹配",value:"\(preview.unmatched) 条")
                    let candidates = preview.needsReview(against: model.events)
                    if !candidates.isEmpty {
                        NavigationLink("可能重复的记录 · \(candidates.count)") { HistoryPage(events: candidates, entries: model.entries) }
                        Toggle("确认保留为独立记录", isOn: $confirmOverlap)
                    }
                    Button("确认导入匹配记录") { Task { await commit() } }
                        .disabled(loading || model.busy || preview.events.isEmpty || (!candidates.isEmpty && !confirmOverlap))
                }
            }
            if let message { Text(message) }
        }.navigationTitle("Trakt 历史").toolbar(.hidden,for:.tabBar)
        .onChange(of:token) { _,_ in clear() }.onChange(of:clientID) { _,_ in clear() }.onChange(of:page) { _,_ in clear() }
    }
    private func clear() { connection = nil; data = nil; preview = nil; confirmOverlap = false }
    private func fetch() async {
        clear(); message = nil
        loading = true; defer { loading = false }
        do {
            let identity = try await TraktHistorySync.identity(token: token, clientID: clientID)
            let id = filmSourceID(provider: .trakt, identity: identity)
            connection = id
            let bytes = try await TraktHistorySync.fetch(page:page,token:token,clientID:clientID)
            preview = try await model.previewTrakt(bytes,connection:id); data = bytes
        } catch { model.log(.syncFailed); message = "读取失败，请检查授权、网络或限流状态。" }
    }
    private func commit() async {
        guard let data, let id = connection, let preview,
              confirmOverlap || preview.needsReview(against: model.events).isEmpty else { return }
        loading = true; defer { loading = false }
        do {
            let rows = try await model.importTrakt(data,connection:id,expected:preview.events)
            message = "新增 \(rows.filter{$0 == .inserted}.count)，重复 \(rows.filter{$0 == .repeated}.count)，冲突 \(rows.filter{$0 == .conflict}.count)。"
            clear()
        } catch { message = "导入失败，原有记录保留。" }
    }
}
#endif
