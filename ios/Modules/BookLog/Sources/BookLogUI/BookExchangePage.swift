#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import BookLogCore

@MainActor struct BookExchangeActions {
    let status: @MainActor () async throws -> BookExchangeStatus?
    let draft: @MainActor (Bool) async throws -> BookExchangeDraft
    let sent: @MainActor (BookExchangeDraft) async throws -> Void
    let preview: @MainActor (Data) async throws -> BookExchangePreview
    let commit: @MainActor (BookExchangePreview, [String: BookExchangeChoice], Bool) async throws -> BookExchangeResult
    let reset: @MainActor (UUID) async throws -> Void
    let recover: @MainActor (String) async throws -> Void
}

private struct ExchangeDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    let bytes: Data
    init(_ data: Data) { bytes = data }
    init(configuration: ReadConfiguration) throws {
        guard configuration.file.isRegularFile, let data = configuration.file.regularFileContents,
              data.count <= BookExchangeFile.maximumBytes else { throw BookExchangeError.invalidFile }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

private func exchangeMessage(_ error: Error) -> String {
    if (error as? ArchiveRecoveryError) == .busy { return "正在更新档案，请稍后重试。" }
    switch error as? BookExchangeError {
    case .parallelRounds: return "同一版本在两端建立了编号相同的不同轮次。请分别保留两份档案并核对历史。"
    case .cannotResend: return "相关记录已变化，无法补存原文件。请使用上次保存的文件，或在两端断开后重新配对。"
    case .unavailable: return "当前设备无法核验同步记录。"
    case .tooLarge: return "超出同步文件容量，请使用独立备份。"
    case .wrongPair: return "文件不属于当前配对。首次连接需使用第 1 轮文件。"
    case .unexpectedTurn: return "同步轮次不匹配，请先接收另一台设备的最新回传。"
    case .repeatedFile: return "此文件已处理或已过期。"
    case .invalidFile: return "无法识别同步文件，请重新选择可信的原始文件。"
    case .invalidHistory: return "轮次或时长互相矛盾，无法合并。请核对两端历史。"
    case .unresolved: return "请逐项确认冲突和删除。"
    case .stale: return "档案已变化，请重新核对文件。"
    case .held: return "当前档案处于隐私保护状态。"
    case nil: return "操作未完成。请核对文件权限、可用空间和轮次记录。"
    }
}

@MainActor struct BookExchangePage: View {
    let actions: BookExchangeActions
    @Environment(\.scenePhase) private var phase
    @State private var status: BookExchangeStatus?
    @State private var ready = false
    @State private var working = false
    @State private var importing = false
    @State private var exporting = false
    @State private var confirmExport = false
    @State private var confirmReset = false
    @State private var confirmRecovery = false
    @State private var draft: BookExchangeDraft?
    @State private var preview: BookExchangePreview?
    @State private var message: String?
    @State private var recoveryID: String?
    @State private var job: Task<Void, Never>?

    var body: some View {
        List {
            if !ready {
                if message == nil { ProgressView("检查档案…") }
                else { Button("重试") { Task { await refresh() } } }
            } else {
                Section("当前档案") {
                    if let status {
                        LabeledContent("已完成", value: "第 \(status.turn) 轮")
                        Label(status.waitingForReply ? "等待另一台设备回传" : "可以生成回传文件",
                              systemImage: status.waitingForReply ? "tray.and.arrow.down" : "tray.and.arrow.up")
                    } else {
                        Label("尚未配对", systemImage: "arrow.left.arrow.right")
                    }
                }
                Section {
                    if status?.waitingForReply != true {
                        Button(status == nil ? "创建首个同步文件" : "生成回传文件") { prepare() }
                            .accessibilityIdentifier("book.exchange.prepare")
                    }
                    if status?.waitingForReply == true {
                        Button("补存本轮文件") { prepare(resend: true) }
                    }
                    if status?.waitingForReply != false {
                        Button("接收同步文件") { importing = true }
                            .accessibilityIdentifier("book.exchange.receive")
                    }
                } header: {
                    Text("自建书库")
                } footer: {
                    Text("两台设备轮流传递文件。包含自建作品及其个人记录，不含 Reeden 作品和账号。")
                }
            }
            if working { ProgressView("正在核对…") }
            if let message { Section { Text(message).foregroundStyle(.secondary) } }
            if recoveryID != nil {
                Section {
                    Button("切换到合并前副本") { confirmRecovery = true }
                } footer: { Text("也可通过“备份与恢复”查看本机档案。") }
            }
            if let status {
                Section {
                    Button("断开本机配对", role: .destructive) { confirmReset = true }
                        .confirmationDialog("断开本机配对？", isPresented: $confirmReset, titleVisibility: .visible) {
                            Button("断开配对", role: .destructive) {
                                perform {
                                    try await actions.reset(status.token)
                                    message = "已断开配对，现有记录保留。"
                                }
                            }
                        } message: { Text("旧回传不再适用。重新连接前，请在两台设备上分别断开。") }
                }
            }
        }
        .navigationTitle("设备间同步")
        .privacySensitive()
        .opacity(phase == .active ? 1 : 0)
        .accessibilityHidden(phase != .active)
        .disabled(working || phase != .active)
        .task(id: phase) { if phase == .active && !working { await refresh() } }
        .onChange(of: phase) { _, phase in
            guard phase != .active else { return }
            if !exporting && !importing {
                job?.cancel()
                draft = nil
                preview = nil
                confirmExport = false
                confirmRecovery = false
                confirmReset = false
            }
        }
        .confirmationDialog("创建未加密的同步文件？", isPresented: $confirmExport,
                            titleVisibility: .visible, presenting: draft) { _ in
            Button("选择保存位置") { exporting = true }
            Button("取消", role: .cancel) { draft = nil }
        } message: { draft in
            Text("本轮 \(draft.count) 条变动，含 \(draft.deletions) 条删除。可能包含私人笔记和阅读历史，请仅交给可信设备。")
        }
        .confirmationDialog("切换到合并前副本？", isPresented: $confirmRecovery,
                            titleVisibility: .visible, presenting: recoveryID) { id in
            Button("切换档案") { perform { try await actions.recover(id) } }
        } message: { _ in Text("当前档案会保留。副本不继承同步配对、连接或阅读摘要授权。") }
        .fileExporter(isPresented: $exporting, document: draft.map { ExchangeDocument($0.data) },
                      contentType: .data, defaultFilename: "BookLog-\(draft?.turn ?? 1).booklogsync") { result in
            guard let outgoing = draft else {
                if case .success = result { message = "本机未能确认本轮，请勿传递刚保存的文件。" }
                return
            }
            draft = nil
            switch result {
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled { message = "保存未完成，配对进度未变化。" }
            case .success:
                perform {
                    do {
                        try await actions.sent(outgoing)
                        message = "第 \(outgoing.turn) 轮文件已保存。请在另一台设备上接收。"
                    } catch {
                        message = "文件已保存，但本机未能确认本轮。请勿传递刚保存的文件，重新核对本机配对后再试。"
                    }
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled { message = "无法读取所选文件。" }
            }
        }
        .sheet(item: $preview) { plan in
            ExchangeReview(plan: plan, commit: actions.commit) { result in
                preview = nil
                recoveryID = result.recoveryID
                message = "已应用 \(result.applied) 条，保留本机 \(result.kept) 条，另存笔记 \(result.copied) 条。"
                Task { await refresh() }
            }
        }
    }

    private func refresh() async {
        do {
            status = try await actions.status()
            ready = true
        } catch {
            if !Task.isCancelled { ready = false; message = exchangeMessage(error) }
        }
    }

    private func perform(_ work: @escaping @MainActor () async throws -> Void) {
        guard !working else { return }
        working = true
        message = nil
        job = Task {
            defer { working = false; job = nil }
            do { try await work() }
            catch { if !Task.isCancelled { message = exchangeMessage(error) } }
            if !Task.isCancelled { await refresh() }
        }
    }

    private func prepare(resend: Bool = false) {
        perform {
            let prepared = try await actions.draft(resend)
            try Task.checkCancellation()
            draft = prepared
            confirmExport = true
        }
    }

    private func read(_ url: URL) {
        perform {
            let data = try await Task.detached(priority: .userInitiated) {
                let granted = url.startAccessingSecurityScopedResource()
                defer { if granted { url.stopAccessingSecurityScopedResource() } }
                return try BoundedLocalFile.read(url, maxBytes: BookExchangeFile.maximumBytes)
            }.value
            try Task.checkCancellation()
            let reviewed = try await actions.preview(data)
            try Task.checkCancellation()
            preview = reviewed
        }
    }
}

@MainActor private struct ExchangeReview: View {
    let plan: BookExchangePreview
    let commit: @MainActor (BookExchangePreview, [String: BookExchangeChoice], Bool) async throws -> BookExchangeResult
    let completed: (BookExchangeResult) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var decisions: [String: BookExchangeChoice] = [:]
    @State private var trust = false
    @State private var confirming = false
    @State private var merging = false
    @State private var failure: String?
    @State private var limit = 100
    @State private var writing: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            List {
                Section("第 \(plan.turn) 轮") {
                    LabeledContent("新增", value: String(plan.inserted))
                    LabeledContent("更新", value: String(plan.updated))
                    LabeledContent("删除", value: String(plan.deleted))
                    LabeledContent("无变化", value: String(plan.unchanged))
                    if plan.turn == 1 { Toggle("信任此文件并建立配对", isOn: $trust) }
                }
                if !plan.conflicts.isEmpty {
                    Section("需确认 · \(decisions.count) / \(plan.conflicts.count)") {
                        ForEach(plan.conflicts) { difference in
                            NavigationLink {
                                ExchangeComparison(item: difference, selection: Binding(
                                    get: { decisions[difference.id] }, set: { decisions[difference.id] = $0 }))
                            } label: {
                                summary(difference, decided: decisions[difference.id] != nil)
                            }
                        }
                    }
                }
                if merging { ProgressView("正在保存…") }
                if let failure { Text(failure).foregroundStyle(.secondary) }
                let automatic = plan.differences.filter { !$0.needsChoice }
                if !automatic.isEmpty {
                    Section("其他变动") {
                        ForEach(automatic.prefix(limit)) { difference in
                            NavigationLink { ExchangeComparison(item: difference, selection: .constant(nil)) }
                                label: { summary(difference, decided: false) }
                        }
                        if automatic.count > limit { Button("显示更多") { limit += 100 } }
                    }
                }
            }
            .navigationTitle("核对同步文件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("合并") { confirming = true }
                        .disabled((plan.turn == 1 && !trust) || decisions.count != plan.conflicts.count)
                }
            }
            .confirmationDialog("确认合并到当前档案？", isPresented: $confirming, titleVisibility: .visible) {
                Button("确认合并") {
                    merging = true
                    writing = Task {
                        defer { merging = false; writing = nil }
                        do { completed(try await commit(plan, decisions, trust)) }
                        catch { failure = exchangeMessage(error) }
                    }
                }
            } message: { Text("写入变动前会保留独立恢复副本。可在本机档案中切换回来。") }
        }
        .privacySensitive()
        .interactiveDismissDisabled(merging)
        .onChange(of: phase) { _, value in if value != .active { writing?.cancel() } }
        .onDisappear { writing?.cancel() }
        .disabled(merging || phase != .active)
        .opacity(phase == .active ? 1 : 0)
        .accessibilityHidden(phase != .active)
    }

    private func summary(_ item: BookExchangeDifference, decided: Bool) -> some View {
        HStack {
            VStack(alignment: .leading) {
                Text(item.context.isEmpty ? item.kind.label : "\(item.context) · \(item.kind.label)").lineLimit(2)
                Text(item.incoming ?? "对端已删除").font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            if decided {
                Spacer()
                Image(systemName: "checkmark.circle.fill").accessibilityLabel("已选择")
            }
        }
    }
}

@MainActor private struct ExchangeComparison: View {
    let item: BookExchangeDifference
    @Binding var selection: BookExchangeChoice?

    var body: some View {
        List {
            if item.needsChoice {
                Section("处理方式") {
                    choose(.keepLocal, "保留本机")
                    choose(.acceptPeer, item.incoming == nil ? "确认删除" : "采用对端")
                    if item.canKeepBoth { choose(.keepBothNotes, "保留两份笔记") }
                }
            }
            Section("本机") { Text(item.local ?? "本机没有这项记录") }
            Section("对端") { Text(item.incoming ?? "对端已删除") }
        }
        .navigationTitle(item.kind.label)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func choose(_ value: BookExchangeChoice, _ label: String) -> some View {
        Button { selection = value } label: {
            HStack {
                Text(label)
                Spacer()
                if selection == value { Image(systemName: "checkmark") }
            }
        }.accessibilityAddTraits(selection == value ? .isSelected : [])
    }
}
#endif
