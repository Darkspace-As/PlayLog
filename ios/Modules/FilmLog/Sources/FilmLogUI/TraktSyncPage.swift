#if os(iOS)
import SwiftUI
import FilmLogCore

@MainActor struct TraktSyncPage: View {
    @ObservedObject var model: LibraryModel
    @State private var token = ""
    @State private var clientID = ""
    @State private var confirmOverlap = false
    @State private var page = 1
    @State private var pageLimit = 1
    @State private var cursor: TraktHistorySync.Continuation?
    @State private var selection: TraktSelection?
    @State private var message: String?
    @State private var reading: Task<Void, Never>?
    @State private var saving = false
    private var locked: Bool { reading != nil || saving }

    var body: some View {
        Form {
            Section("授权") {
                Group {
                    SecureField("访问令牌", text: $token).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField("Client ID", text: $clientID).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("film.trakt.client")
                }.disabled(locked || selection != nil)
                if !token.isEmpty || !clientID.isEmpty {
                    Button("清空本页授权和预览", role: .destructive) { disconnect() }.disabled(saving)
                        .accessibilityIdentifier("film.trakt.clear")
                }
            }
            Section("读取历史") {
                if let reading {
                    ProgressView("核对账号并读取历史…")
                    Button("停止读取", role: .cancel) { reading.cancel() }
                } else if selection == nil {
                    if let cursor {
                        LabeledContent("续读页码", value: "\(cursor.page)")
                        Text("会再次读取上一页，核对历史是否变化。").font(.caption)
                    } else {
                        Stepper("从第 \(page) 页开始", value: $page, in: 1...10_000)
                    }
                    Stepper("最多读取 \(pageLimit) 页", value: $pageLimit, in: 1...10)
                    Button("读取并预览") { reading = Task { await fetch() } }
                        .accessibilityIdentifier("film.trakt.preview")
                        .disabled(saving || token.isEmpty || clientID.isEmpty || model.busy || !model.ready)
                    if cursor != nil || page > 1 {
                        Button("回到开头") { reset() }.disabled(saving)
                    }
                }
            }
            if let selection { summary(selection) }
            if let message { Section("结果") { Text(message) } }
        }.navigationTitle("Trakt 历史").toolbar(.hidden, for: .tabBar)
            .onChange(of: token) { _, _ in reset() }
            .onChange(of: clientID) { _, _ in reset() }
            .onDisappear { reading?.cancel() }
    }

    @ViewBuilder private func summary(_ selection: TraktSelection) -> some View {
        let batch = selection.batch
        let preview = selection.preview
        Section("待确认") {
            LabeledContent("账号来源", value: String(batch.source.connection.uuidString.prefix(8)))
            LabeledContent("读取页码", value: "\(batch.first) – \(batch.last)")
            LabeledContent("匹配", value: "\(preview.events.count) / \(preview.received)")
            LabeledContent("未匹配", value: "\(preview.unmatched)")
            LabeledContent("远端总数", value: batch.total.map { String($0) } ?? "未知")
            if batch.total == nil { Text("未返回分页信息，仅预览本页。").font(.caption) }
            if batch.exceedsLimit { Text("已到可读上限，仍有未读取的记录。").font(.caption) }
            if !preview.events.isEmpty {
                NavigationLink("查看匹配记录") {
                    HistoryPage(events: preview.events, entries: model.entries)
                }
                if !selection.review.isEmpty {
                    NavigationLink("可能重复的记录 · \(selection.review.count)") {
                        HistoryPage(events: selection.review, entries: model.entries)
                    }
                    Toggle("确认保留为独立记录", isOn: $confirmOverlap)
                }
                Button("确认导入匹配记录") { Task { await commit(selection) } }
                    .disabled(model.busy || (!selection.review.isEmpty && !confirmOverlap))
            } else if batch.more != nil {
                Button("跳过未匹配项并继续") { finish(batch); message = "未写入记录。" }
            }
            Button("放弃本次预览", role: .cancel) { clearPreview() }
        }.disabled(locked)
    }

    private func clearPreview() {
        selection = nil
        confirmOverlap = false
        message = nil
    }

    private func reset() {
        reading?.cancel()
        cursor = nil
        page = 1
        clearPreview()
    }

    private func disconnect() {
        reset()
        token = ""
        clientID = ""
    }

    private func fetch() async {
        defer { reading = nil }
        clearPreview()
        do {
            try Task.checkCancellation()
            let identity = try await TraktHistorySync.identity(token: token, clientID: clientID)
            try Task.checkCancellation()
            let id = filmSourceID(provider: .trakt, identity: identity)
            let account = Source(.trakt, connection: id, profile: model.profile)
            let batch = try await TraktHistorySync.fetchBatch(source: account, token: token, clientID: clientID,
                first: cursor?.page ?? page, pageLimit: pageLimit, continuation: cursor)
            try Task.checkCancellation()
            let result = try await model.previewTrakt(batch)
            try Task.checkCancellation()
            selection = result
        } catch {
            if Task.isCancelled { return }
            model.log(.syncFailed)
            switch error {
            case SyncReadError.unauthorized: message = "授权失败，请核对账号与令牌。"
            case SyncReadError.rateLimited: message = "请求过于频繁，请稍后从原位置重试。"
            case FilmError.conflict: message = "账号或分页信息不一致，未写入。请回到开头重新读取。"
            default: message = "读取失败，未写入记录。请检查网络或减少页数重试。"
            }
        }
    }

    private func finish(_ batch: TraktHistorySync.Batch) {
        clearPreview()
        cursor = batch.more
        page = batch.first
    }

    private func commit(_ selection: TraktSelection) async {
        guard !locked else { return }
        saving = true
        defer { saving = false }
        do {
            let rows = try await model.importTrakt(selection, confirmOverlap: confirmOverlap)
            finish(selection.batch)
            message = "新增 \(rows.filter { $0 == .inserted }.count)，重复 \(rows.filter { $0 == .repeated }.count)，冲突 \(rows.filter { $0 == .conflict }.count)。"
        } catch FilmError.conflict {
            clearPreview()
            message = "本地档案已变化，请重新读取并确认。"
        } catch { message = "导入失败，原有记录保留。可重试或放弃本次预览。" }
    }
}
#endif
