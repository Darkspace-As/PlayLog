#if os(iOS)
import SwiftUI
import FilmLogCore

@MainActor struct TraktSyncPage: View {
    @ObservedObject var model: LibraryModel
    @State private var token = ""
    @State private var clientID = ""
    @State private var confirmOverlap = false
    @State private var allowSkipping = false
    @State private var remember = false
    @State private var restart = false
    @State private var progress: TraktProgressBook?
    @State private var progressError = false
    @State private var removing: TraktProgress?
    @State private var page = 1
    @State private var pageLimit = 1
    @State private var cursor: TraktHistorySync.Continuation?
    @State private var selection: TraktSelection?
    @State private var message: String?
    @State private var reading: Task<Void, Never>?
    @State private var committing: Task<Void, Never>?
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
            Section {
                Toggle("在本机记住续读位置", isOn: $remember)
                    .disabled(locked || selection != nil)
                    .accessibilityIdentifier("film.trakt.remember")
                if remember {
                    Toggle("本次从头核对", isOn: $restart)
                        .disabled(locked || selection != nil)
                        .accessibilityIdentifier("film.trakt.restart")
                }
            } footer: {
                if remember {
                    Text("按账号保存电影和剧集活动时间、上一页的核对信息。令牌不会保存。")
                }
            }
            Section("读取历史") {
                if let reading {
                    ProgressView("核对账号并读取历史…")
                    Button("停止读取", role: .cancel) { reading.cancel() }
                } else if selection == nil {
                    if remember {
                        Text(restart ? "从第一页开始，确认后更新位置。" : "核对账号后，从上次确认的位置继续。")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else if let cursor {
                        LabeledContent("续读页码", value: "\(cursor.page)")
                        Text("会再次读取上一页，核对历史是否变化。").font(.caption)
                    } else {
                        Stepper("从第 \(page) 页开始", value: $page, in: 1...10_000)
                    }
                    Stepper("最多读取 \(pageLimit) 页", value: $pageLimit, in: 1...10)
                    Button("读取并预览") { reading = Task { await fetch() } }
                        .accessibilityIdentifier("film.trakt.preview")
                        .disabled(saving || token.isEmpty || clientID.isEmpty || model.busy || !model.ready)
                    if !remember && (cursor != nil || page > 1) {
                        Button("回到开头") { reset() }.disabled(saving)
                    }
                }
            }
            if let selection { summary(selection) }
            if let message { Section("结果") { Text(message).accessibilityIdentifier("film.trakt.result") } }
            if !locked && selection == nil { locations }
        }.navigationTitle("Trakt 历史").toolbar(.hidden, for: .tabBar)
            .onChange(of: token) { _, _ in reset() }
            .onChange(of: clientID) { _, _ in reset() }
            .onChange(of: remember) { _, _ in reset() }
            .task { await reloadLocations() }
            .onDisappear { reading?.cancel(); committing?.cancel() }
    }

    @ViewBuilder private var locations: some View {
        if progressError {
            Section("本机续读位置") {
                Button("位置读取失败，重试") { Task { await reloadLocations() } }
            }
        } else if let progress, !progress.entries.isEmpty {
            Section("本机续读位置") {
                ForEach(progress.entries) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        Text("账号来源 " + String(entry.id.uuidString.prefix(8))).font(.headline)
                        Text(entry.nextPage.map { "下次读取第 \($0) 页" } ?? "已核对到末页")
                        Text("\(entry.checkedAt.formatted()) · 已跳过 \(entry.skipped) 项")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("移除本机位置", role: .destructive) { removing = entry }
                            .accessibilityHint("保留已导入的历史")
                            .buttonStyle(.borderless)
                            .confirmationDialog("移除此账号的本机续读位置？",
                                isPresented: Binding(get: { removing?.id == entry.id },
                                                     set: { if !$0 { removing = nil } }),
                                titleVisibility: .visible) {
                                    Button("移除位置", role: .destructive) {
                                        Task { await forget(entry, expected: progress) }
                                    }
                                } message: { Text("不删除观看历史，也不会撤销服务端授权。") }
                    }.padding(.vertical, 4)
                }
            }
        }
    }

    private func reloadLocations() async {
        do { progress = try await model.traktProgress(); progressError = false }
        catch { progress = nil; progressError = true }
    }

    private func forget(_ entry: TraktProgress, expected: TraktProgressBook) async {
        guard !locked, selection == nil else { return }
        saving = true
        defer { saving = false }
        do {
            try await model.forgetProgress(entry, expected: expected)
            disconnect()
            message = "已移除本机位置，观看历史已保留。"
        } catch { message = "位置已变化或暂时不可用，请重新核对。" }
        await reloadLocations()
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
            }
            if batch.tracksProgress && preview.unmatched > 0 {
                Toggle("跳过本批未匹配项并更新位置", isOn: $allowSkipping)
                    .accessibilityHint("补全片库后需从头读取以重新匹配")
            }
            if batch.tracksProgress || !preview.events.isEmpty {
                Button(batch.tracksProgress ? "确认并更新续读位置" : "确认导入匹配记录") {
                    committing = Task { await commit(selection) }
                }.disabled(model.busy || (!selection.review.isEmpty && !confirmOverlap)
                           || (batch.tracksProgress && preview.unmatched > 0 && !allowSkipping))
            } else if batch.more != nil {
                Button("跳过未匹配项并继续") { finish(batch); message = "未写入记录。" }
            }
            Button("放弃本次预览", role: .cancel) { clearPreview() }
        }.disabled(locked)
    }

    private func clearPreview() {
        selection = nil
        confirmOverlap = false
        allowSkipping = false
        message = nil
    }

    private func reset() {
        reading?.cancel()
        cursor = nil
        page = 1
        restart = false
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
            let batch: TraktHistorySync.Batch
            if remember {
                let book = try await model.traktProgress()
                try Task.checkCancellation()
                let result = try await TraktHistorySync.fetchTracked(source: account, token: token, clientID: clientID,
                    pageLimit: pageLimit, book: book, restart: restart)
                try Task.checkCancellation()
                switch result {
                case .unchanged(let entry):
                    message = "已核对到末页，电影和剧集的活动时间没有变化。上次累计跳过 \(entry.skipped) 项。"
                    return
                case .preview(let value): batch = value
                }
            } else {
                batch = try await TraktHistorySync.fetchBatch(source: account, token: token, clientID: clientID,
                    first: cursor?.page ?? page, pageLimit: pageLimit, continuation: cursor)
            }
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
            case FilmError.conflict: message = "账号、活动或分页已变化，未写入。请从头核对。"
            case SyncReadError.invalidResponse: message = "无法确认分页或活动信息，可关闭本机续读并按页预览。"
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
        defer { saving = false; committing = nil }
        do {
            try Task.checkCancellation()
            let identity = try await TraktHistorySync.identity(token: token, clientID: clientID)
            guard filmSourceID(provider: .trakt, identity: identity) == selection.batch.source.connection else {
                throw FilmError.conflict
            }
            try await TraktHistorySync.verifyActivity(selection, token: token, clientID: clientID)
            try Task.checkCancellation()
            let rows: [ImportResult]
            var note = ""
            if selection.batch.tracksProgress {
                let commit = try await model.importTrackedTrakt(selection, confirmOverlap: confirmOverlap,
                                                               allowSkipping: allowSkipping)
                rows = commit.results
                if let saved = commit.savedProgress {
                    note = saved.nextPage.map { "下次从第 \($0) 页继续。" } ?? "已核对到末页。"
                } else { note = "历史已处理，位置未确认，请重新核对。" }
                restart = false
                await reloadLocations()
            } else {
                rows = try await model.importTrakt(selection, confirmOverlap: confirmOverlap)
            }
            finish(selection.batch)
            message = "新增 \(rows.filter { $0 == .inserted }.count)，重复 \(rows.filter { $0 == .repeated }.count)，冲突 \(rows.filter { $0 == .conflict }.count)。" + note
        } catch FilmError.conflict {
            clearPreview()
            message = "账号、历史或本机位置已变化，请重新读取。"
            await reloadLocations()
        } catch SyncReadError.unauthorized {
            clearPreview()
            message = "授权已失效，本次未导入。请核对账号和令牌。"
        } catch { message = "确认失败，原有记录保留。可重试或放弃本次预览。" }
    }
}
#endif
