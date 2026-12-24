#if os(iOS)
import SwiftUI
import Combine
import UniformTypeIdentifiers
import BookLogCore

@MainActor struct BookExchangeActions {
    let storageWarning: @MainActor () async throws -> BookCloudStorageIssue?
    let status: @MainActor () async throws -> BookExchangeStatus?
    let draft: @MainActor (Bool) async throws -> BookExchangeDraft
    let inspect: @MainActor (Data, UUID) async throws -> BookExchangeReceiptMatch
    let pending: @MainActor () async throws -> PendingBookExchange?
    let stage: @MainActor (BookExchangeDraft, Data) async throws -> BookExchangeDraft
    let abandon: @MainActor (UUID) async throws -> Void
    let reviewSaved: @MainActor (Data, Data, UUID) async throws -> BookExchangeDraft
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
              data.count <= BookLogExchangeProtection.maximumBytes else { throw BookExchangeError.invalidFile }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

private func exchangeMessage(_ error: Error) -> String {
    if error is BookCloudStorageIssue { return "创建恢复副本需要可用空间。请在系统设置中检查储存空间后重试，原有副本和轮次已保留。" }
    if (error as? ArchiveRecoveryError) == .busy { return "正在更新档案，请稍后重试。" }
    switch error as? BookExchangeError {
    case .parallelRounds: return "同一编号的轮次存在日期重叠、状态差异或身份冲突。请保留两端档案，先核对重读日期和记录。"
    case .cannotResend: return "相关记录已变化，无法补存原文件。请使用上次保存的文件，或在两端断开后重新配对。"
    case .unavailable: return "当前设备无法核验同步记录。"
    case .tooLarge: return "单个历史组、回执或总行数超过同步上限。请先创建独立备份，当前轮次未完成。"
    case .wrongPair: return "文件不属于当前配对。首次连接需使用第 1 轮文件。"
    case .unexpectedTurn: return "同步轮次不匹配，请先接收另一台设备的最新回传。"
    case .repeatedFile: return "文件已处理、已过期或来自已断开的配对。请核对发送端的配对和轮次。"
    case .invalidFile: return "无法识别同步文件，请重新选择可信的原始文件。"
    case .invalidHistory: return "轮次或时长互相矛盾，无法合并。请核对两端历史。"
    case .unresolved: return "请逐项确认冲突和删除。"
    case .stale: return "档案已变化，请重新核对文件。"
    case .held: return "当前档案处于隐私保护状态。"
    case nil: return "操作未完成。请核对文件权限、可用空间和轮次记录。"
    }
}

@MainActor struct BookExchangePage<Archives: View>: View {
    let actions: BookExchangeActions
    let archives: @MainActor () -> Archives
    @State private var storageWarning: BookCloudStorageIssue?
    @Environment(\.bookLogCloudSupported) private var cloudSupported
    @Environment(\.scenePhase) private var phase
    @Environment(\.bookLogExchangeProtection) private var protection
    @State private var fileBytes: Data?
    @State private var lockedFile: Data?
    @State private var password = ""
    @State private var confirmation = ""
    @State private var encrypt = true
    @State private var status: BookExchangeStatus?
    @State private var ready = false
    @State private var working = false
    @State private var importing = false
    @State private var exporting = false
    @State private var confirmExport = false
    @State private var confirmReset = false
    @State private var pending: PendingBookExchange?
    @State private var verifying: PendingBookExchange?
    @State private var checkingReceipt: UUID?
    @State private var validatedSave: BookExchangeDraft?
    @State private var confirmAbandon = false
    @State private var confirmRecovery = false
    @State private var draft: BookExchangeDraft?
    @State private var preview: BookExchangePreview?
    @State private var message: String?
    @State private var recoveryID: String?
    @State private var job: Task<Void, Never>?

    @ViewBuilder private var pairingStatus: some View {
        Section("当前档案") {
            if let status {
                LabeledContent("本机进度", value: "第 \(status.turn) 轮")
                if status.deferredRecords > 0 {
                    Label("上次发送时还有 \(status.deferredRecords) 条书库变动待后续轮次核对",
                          systemImage: "books.vertical")
                        .accessibilityIdentifier("book.exchange.deferredRecords")
                }
                if status.deferredNotes > 0 {
                    Label("上次发送时还有 \(status.deferredNotes) 条笔记待后续轮次核对",
                          systemImage: "square.stack.3d.up")
                        .accessibilityIdentifier("book.exchange.deferred")
                }
                if let verified = status.cloudReadBack {
                    Label(verified ? "云端文件已核对，等待回传" : "已预留发送轮次，尚未从云端读回",
                          systemImage: verified ? "checkmark.icloud" : "icloud.and.arrow.up")
                        .accessibilityIdentifier("book.exchange.cloud.state")
                } else {
                    Label(status.waitingForReply ? "等待另一台设备回传" : "可以生成回传文件",
                          systemImage: status.waitingForReply ? "tray.and.arrow.down" : "tray.and.arrow.up")
                }
            } else {
                Label("尚未配对", systemImage: "arrow.left.arrow.right")
            }
        }
    }

    @ViewBuilder private var exchangeControls: some View {
        if draft != nil || lockedFile != nil {
            if let protection {
                protectionSection(protection)
            } else {
                Button("取消准备") { discard() }
            }
        } else if let pending {
            pendingSection(pending)
        } else {
            exchangeSection
            if cloudSupported {
                Section("加密云同步") {
                    if (status?.turn ?? 0) < 2 {
                        Text("先手动发送并接收一次回传，完成两台设备的配对。")
                    } else {
                        cloudStorageSection
                        Text("从应用切换器进入“加密云同步”。出现冲突时可取回文件，在此核对。手动收发新轮次后需重新授权。")
                    }
                }
                .accessibilityIdentifier("book.exchange.cloud")
            }
        }
    }

    private var exchangeList: some View {
        List {
            if !ready {
                if message == nil { ProgressView("检查档案…") }
                else { Button("重试") { Task { await refresh() } } }
            } else {
                pairingStatus
                exchangeControls
            }
            if working { ProgressView("正在处理…") }
            if let message { Section { Text(message).foregroundStyle(.secondary) } }
            if recoveryID != nil && draft == nil && lockedFile == nil {
                Section {
                    Button("切换到合并前副本") { confirmRecovery = true }
                } footer: { Text("也可通过“备份与恢复”查看本机档案。") }
            }
            if let status, draft == nil, lockedFile == nil {
                Section {
                    Button("断开本机配对", role: .destructive) { confirmReset = true }
                        .confirmationDialog("断开本机配对？", isPresented: $confirmReset, titleVisibility: .visible) {
                            Button("断开配对", role: .destructive) {
                                perform {
                                    try await actions.reset(status.token)
                                    message = "已断开配对，现有记录保留。"
                                }
                            }
                        } message: { Text("仅断开本机。请在另一端也断开，并在服务器撤销访问权限。旧文件无法再次配对，已交出的文件无法收回。") }
                }
            }
        }
        .disabled(working || phase != .active)
        .navigationTitle("设备间同步")
        .toolbar {
            if working && (draft != nil || lockedFile != nil) {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { discard() }
                }
            }
        }
        .privacySensitive()
        .opacity(phase == .active ? 1 : 0)
        .accessibilityHidden(phase != .active)
    }

    private var observedList: some View {
        exchangeList
        .task(id: phase) { if phase == .active && !working { await refresh() } }
        .onReceive(NotificationCenter.default.publisher(for: .init("BookLog.exchangeChanged"))
            .merge(with: NotificationCenter.default.publisher(for: BookLogCloud.cursorChanged))) { _ in
            if phase == .active && !working && !importing && !exporting {
                Task { await refresh() }
            }
        }
        .onDisappear {
            clearSecrets()
            if !exporting && !importing && preview == nil { discard() }
        }
        .onChange(of: protection != nil) { _, _ in
            if !exporting { discard() }
        }
        .onChange(of: phase) { _, phase in
            guard phase != .active else { return }
            clearSecrets()
            if !exporting && !importing {
                discard()
                preview = nil
                confirmRecovery = false
                confirmReset = false
            }
        }
    }

    private var confirmedList: some View {
        observedList
        .confirmationDialog("创建未加密的同步文件？", isPresented: $confirmExport,
                            titleVisibility: .visible, presenting: draft) { outgoing in
            Button("选择保存位置") {
                perform { try await presentFile(outgoing.data, draft: outgoing) }
            }
            Button("取消", role: .cancel) { discard() }
        } message: { draft in
            Text("本轮 \(draft.count) 条变动，含 \(draft.deletions) 条删除。\(batchHint(draft))可能包含私人笔记和阅读历史，请仅交给可信设备。")
        }
        .confirmationDialog("切换到合并前副本？", isPresented: $confirmRecovery,
                            titleVisibility: .visible, presenting: recoveryID) { id in
            Button("切换档案") { perform { try await actions.recover(id) } }
        } message: { _ in Text("当前档案会保留。副本不继承同步配对、连接或阅读摘要授权。") }
    }

    var body: some View {
        confirmedList
        .fileExporter(isPresented: $exporting, document: fileBytes.map { ExchangeDocument($0) },
                      contentType: .data, defaultFilename: "BookLog-\(draft?.turn ?? 1).booklogsync") { result in
            fileBytes = nil
            guard let outgoing = draft else {
                if case .success = result { message = "本机未能确认本轮，请勿传递刚保存的文件。" }
                return
            }
            draft = nil
            switch result {
            case .failure(let error):
                if (error as? CocoaError)?.code == .userCancelled {
                    if !outgoing.isResend {
                        perform { try await actions.abandon(outgoing.id) }
                    }
                } else {
                    message = "保存未完成，配对进度未变化。请检查是否已生成文件。"
                    Task { await refresh() }
                }
            case .success:
                perform {
                    do {
                        try await actions.sent(outgoing)
                        message = "第 \(outgoing.turn) 轮文件已保存。请在另一台设备上接收。"
                    } catch {
                        message = "文件已保存，但本机未登记。请先核对已保存的文件，确认前不要传给另一台设备。"
                    }
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure(let error):
                verifying = nil
                checkingReceipt = nil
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

    private func pendingSection(_ pending: PendingBookExchange) -> some View {
        Section {
            Label("第 \(pending.turn) 轮保存结果待核对", systemImage: "doc.badge.clock")
                .accessibilityIdentifier("book.exchange.pending")
            Button("核对已保存的文件") {
                checkingReceipt = nil
                verifying = pending
                importing = true
            }.accessibilityIdentifier("book.exchange.verifySaved")
            Button("放弃本轮保存", role: .destructive) { confirmAbandon = true }
                .accessibilityIdentifier("book.exchange.abandon")
        } header: {
            Text("保存中断")
        } footer: {
            Text("确认前不要传递这个文件。自动发送已暂停。如文件不存在或本地内容已变化，请放弃后重新生成。")
        }
        .confirmationDialog("放弃这次保存？", isPresented: $confirmAbandon, titleVisibility: .visible) {
            Button("放弃保存", role: .destructive) {
                perform {
                    try await actions.abandon(pending.id)
                    message = "已放弃。请勿传递旧文件，重新生成后再发送。"
                }
            }
            Button("取消", role: .cancel) {}
        } message: { Text("本机不会前进到下一轮，也不会删除已保存的外部文件。") }
        .confirmationDialog("登记已核对的文件？", isPresented: Binding(get: { validatedSave != nil },
            set: { if !$0 { validatedSave = nil } }), titleVisibility: .visible, presenting: validatedSave) { item in
            Button("确认登记") {
                perform {
                    try await actions.sent(item)
                    message = "已登记第 \(item.turn) 轮，现在可将该文件交给另一台设备。"
                }
            }
            Button("取消", role: .cancel) {}
        } message: { item in
            Text("文件与本机第 \(item.turn) 轮的 \(item.count) 条变动一致，含 \(item.deletions) 条删除。只确认发送进度，不导入记录。")
        }
    }

    @ViewBuilder private var cloudStorageSection: some View {
        if let storageWarning {
            Label(storageWarning == .insufficient ? "空间不足，已暂停自动合并" : "无法确认可用空间，已暂停自动合并",
                  systemImage: "exclamationmark.triangle")
                .accessibilityIdentifier("book.exchange.cloud.storage")
            Text("请在系统设置中检查并释放设备储存空间，再从应用切换器重试。所有已存副本仍保留。")
                .foregroundStyle(.secondary)
            Button("重新检查空间") { Task { await refresh() } }
        }
        if let count = status?.cloudCopyCount, count > 0 {
            LabeledContent("本配对累计生成的自动副本", value: "\(count) 份")
                .accessibilityIdentifier("book.exchange.cloud.copies")
        }
        NavigationLink("查看本机档案") { archives() }
    }

    private var exchangeSection: some View {
        Section {
            if status?.waitingForReply != true {
                Button(status == nil ? "创建首个同步文件" : "生成回传文件") { prepare() }
                    .accessibilityIdentifier("book.exchange.prepare")
            }
            if let status {
                Button("核对本轮文件") {
                    checkingReceipt = status.token
                    verifying = nil
                    importing = true
                }.accessibilityIdentifier("book.exchange.inspect")
            }
            if status?.waitingForReply == true {
                Button("补存本轮文件") { prepare(resend: true) }
            }
            if status?.waitingForReply != false {
                Button("接收同步文件") { verifying = nil; checkingReceipt = nil; importing = true }
                    .accessibilityIdentifier("book.exchange.receive")
            }
        } header: {
            Text("自建书库")
        } footer: {
            Text("两台设备轮流传递文件。只含自建作品及其个人记录。书库较大时，收到回传后继续发送下一批。")
        }
    }

    private func batchHint(_ draft: BookExchangeDraft) -> String {
        var pending: [String] = []
        if draft.deferredRecords > 0 { pending.append("\(draft.deferredRecords) 条书库变动") }
        if draft.deferredNotes > 0 { pending.append("\(draft.deferredNotes) 条笔记") }
        guard !pending.isEmpty else { return "" }
        return "还有" + pending.joined(separator: "和") + "待回传后核对。"
    }

    private func protectionSection(_ provider: BookLogExchangeProtection) -> some View {
        Section {
            if let draft {
                LabeledContent("第 \(draft.turn) 轮", value: "\(draft.count) 条变动，删除 \(draft.deletions) 条")
                LabeledContent("加密前大小", value: ByteCountFormatter.string(fromByteCount: Int64(draft.data.count), countStyle: .file))
                if draft.deferredNotes > 0 || draft.deferredRecords > 0 {
                    Text(batchHint(draft)).foregroundStyle(.secondary)
                }
                Toggle("加密同步文件", isOn: $encrypt)
                    .accessibilityIdentifier("book.exchange.encrypt")
                    .onChange(of: encrypt) { _, _ in clearSecrets() }
            }
            if lockedFile != nil || encrypt {
                SecureField("密码（至少 12 个字符）", text: $password)
                    .accessibilityIdentifier("book.exchange.password")
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                if draft != nil {
                    SecureField("再次输入密码", text: $confirmation)
                        .accessibilityIdentifier("book.exchange.confirm")
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
                if !password.isEmpty && provider.accepted(password) == nil {
                    Text("至少 12 个字符，最多 1024 个 UTF-8 字节，不能全为空白或包含空字符。")
                        .foregroundStyle(.secondary)
                } else if !confirmation.isEmpty && confirmation != password {
                    Text("两次输入的密码不同。").foregroundStyle(.secondary)
                }
                Button(lockedFile == nil ? "加密并选择保存位置" : "解锁并核对") {
                    submitPassword(provider)
                }
                .accessibilityIdentifier("book.exchange.submit")
                .disabled(provider.accepted(password) == nil || (draft != nil && confirmation != password))
            } else {
                Button("导出未加密文件") { confirmExport = true }
            }
            Button("取消", role: .cancel) { discard() }
        } header: {
            Text(lockedFile == nil ? "文件保护" : "加密的同步文件")
        } footer: {
            if lockedFile != nil && checkingReceipt != nil {
                Text("只核对本轮收发记录，不会导入或发送文件。")
            } else if lockedFile != nil { Text(verifying == nil ? "解锁后仍需核对内容并确认合并。" : "解锁后核对本机发送进度，不会导入记录。") }
            else if encrypt { Text("密码无法找回。请与文件分开传递。") }
            else { Text("持有文件的人可以查看其中的阅读历史和笔记。") }
        }
    }

    private func clearSecrets() {
        password = ""
        confirmation = ""
    }

    private func discard() {
        job?.cancel()
        clearSecrets()
        draft = nil
        lockedFile = nil
        fileBytes = nil
        verifying = nil
        checkingReceipt = nil
        validatedSave = nil
        confirmAbandon = false
        confirmExport = false
        encrypt = true
    }

    private func submitPassword(_ provider: BookLogExchangeProtection) {
        let pass = password, repeated = confirmation
        clearSecrets()
        if let outgoing = draft, encrypt {
            perform {
                let encrypted: Data
                do {
                    encrypted = try await provider.protectedData(outgoing.data, password: pass, confirmation: repeated)
                } catch {
                    if !Task.isCancelled { message = "加密未完成，请重新输入密码后再试。" }
                    return
                }
                try await presentFile(encrypted, draft: outgoing)
            }
        } else if let lockedFile {
            perform {
                let data: Data
                do {
                    data = try await provider.unlocked(lockedFile, password: pass)
                } catch {
                    if !Task.isCancelled { message = "密码不正确或文件已损坏，请重试。" }
                    return
                }
                try Task.checkCancellation()
                self.lockedFile = nil
                try await review(data, original: lockedFile)
            }
        }
    }

    private func presentFile(_ bytes: Data, draft outgoing: BookExchangeDraft) async throws {
        try Task.checkCancellation()
        let staged: BookExchangeDraft
        do { staged = try await actions.stage(outgoing, bytes) }
        catch {
            draft = nil
            fileBytes = nil
            throw error
        }
        try Task.checkCancellation()
        guard phase == .active, draft?.id == outgoing.id else { return }
        draft = staged
        fileBytes = bytes
        exporting = true
    }

    private func review(_ data: Data, original: Data) async throws {
        try Task.checkCancellation()
        if let checkingReceipt {
            defer { self.checkingReceipt = nil }
            do {
                let match = try await actions.inspect(data, checkingReceipt)
                try Task.checkCancellation()
                guard phase == .active else { return }
                switch match {
                case .sent(let turn):
                    message = "这是本机第 \(turn) 轮的发出文件。请等待另一台设备回传。"
                case .sentBeforeLocalChanges(let turn):
                    message = "这是本机第 \(turn) 轮旧文件，相关内容已修改或删除。请勿再次传递。"
                case .received(let turn):
                    message = "本机已接收第 \(turn) 轮文件，无需重复导入。"
                }
            } catch BookExchangeError.unexpectedTurn {
                message = "这不是本轮文件。若为对端的新回传，请从“接收同步文件”核对。"
            }
            return
        }
        if let verifying {
            defer { self.verifying = nil }
            do {
                let item = try await actions.reviewSaved(original, data, verifying.id)
                try Task.checkCancellation()
                if phase == .active { validatedSave = item }
            } catch BookExchangeError.stale {
                message = "文件不匹配或本机记录已变化。请核对原文件，必要时放弃保存后重新生成。"
            }
            return
        }
        let reviewed = try await actions.preview(data)
        try Task.checkCancellation()
        if phase == .active { preview = reviewed }
    }

    private func refresh() async {
        do {
            pending = try await actions.pending()
            status = try await actions.status()
            if cloudSupported, (status?.turn ?? 0) >= 2 {
                storageWarning = try await actions.storageWarning()
            } else {
                storageWarning = nil
            }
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
            if !Task.isCancelled && !exporting && preview == nil { await refresh() }
        }
    }

    private func prepare(resend: Bool = false) {
        perform {
            let prepared = try await actions.draft(resend)
            try Task.checkCancellation()
            encrypt = true
            draft = prepared
            confirmExport = protection == nil
        }
    }

    private func read(_ url: URL) {
        perform {
            let data = try await Task.detached(priority: .userInitiated) {
                let granted = url.startAccessingSecurityScopedResource()
                defer { if granted { url.stopAccessingSecurityScopedResource() } }
                return try BoundedLocalFile.read(url, maxBytes: BookLogExchangeProtection.maximumBytes)
            }.value
            try Task.checkCancellation()
            if protection?.recognizes(data) == true {
                lockedFile = data
            } else {
                try await review(data, original: data)
            }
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
    @State private var filter = BookExchangeReviewFilter.all
    @State private var writing: Task<Void, Never>?

    var body: some View {
        let review = plan.review(filter, decisions: decisions, limit: limit)
        NavigationStack {
            List {
                Section("第 \(plan.turn) 轮") {
                    LabeledContent("新增", value: String(plan.inserted))
                    LabeledContent("更新", value: String(plan.updated))
                    LabeledContent("删除", value: String(plan.deleted))
                    LabeledContent("无变化", value: String(plan.unchanged))
                    if plan.turn == 1 { Toggle("信任此文件并建立配对", isOn: $trust) }
                }
                if !plan.differences.isEmpty {
                    Section {
                        Picker("查看变动", selection: $filter) {
                            Text("全部").tag(BookExchangeReviewFilter.all)
                            Text("未处理").tag(BookExchangeReviewFilter.unresolved)
                            Text("已选择").tag(BookExchangeReviewFilter.selected)
                            Text("删除").tag(BookExchangeReviewFilter.deletions)
                            Text("阅读历史").tag(BookExchangeReviewFilter.history)
                            Text("笔记").tag(BookExchangeReviewFilter.notes)
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("book.exchange.filter")
                        .onChange(of: filter) { _, _ in limit = 100 }
                        if review.required > 0 {
                            LabeledContent("本轮尚未处理", value: "\(review.unresolved) / \(review.required)")
                                .accessibilityIdentifier("book.exchange.unresolved")
                        }
                        if review.applied > 0 && review.deletions > 0 {
                            Label("已确认删除 \(review.deletions) 条", systemImage: "trash")
                                .foregroundStyle(.red)
                        }
                    }
                    if review.matchingChoices == 0 && review.matchingAutomatic == 0 {
                        Text("没有符合筛选条件的变动").foregroundStyle(.secondary)
                    }
                }
                if !review.choices.isEmpty {
                    Section("逐项确认 · \(review.matchingChoices)") {
                        ForEach(review.choices) { difference in
                            NavigationLink {
                                ExchangeComparison(item: difference, selection: Binding(
                                    get: { decisions[difference.id] }, set: { decisions[difference.id] = $0 }))
                            } label: {
                                summary(difference, decided: decisions[difference.id] != nil)
                            }
                        }
                        if review.matchingChoices > review.choices.count {
                            Button("显示更多待核对变动") { limit += 100 }
                        }
                    }
                }
                if merging { ProgressView("正在保存…") }
                if let failure { Text(failure).foregroundStyle(.secondary) }
                if !review.automatic.isEmpty {
                    Section("其他变动 · \(review.matchingAutomatic)") {
                        ForEach(review.automatic) { difference in
                            NavigationLink { ExchangeComparison(item: difference, selection: .constant(nil)) }
                                label: { summary(difference, decided: false) }
                        }
                        if review.matchingAutomatic > review.automatic.count { Button("显示更多") { limit += 100 } }
                    }
                }
            }
            .navigationTitle("核对同步文件")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("合并") { confirming = true }
                        .disabled((plan.turn == 1 && !trust) || !review.complete)
                }
            }
            .confirmationDialog("确认合并到当前档案？", isPresented: $confirming, titleVisibility: .visible) {
                Button(review.deletions > 0 ? "确认删除并合并" : "确认合并",
                       role: review.deletions > 0 ? .destructive : nil) {
                    guard review.complete, phase == .active, !merging else { return }
                    merging = true
                    writing = Task {
                        defer { merging = false; writing = nil }
                        do { completed(try await commit(plan, decisions, trust)) }
                        catch { failure = exchangeMessage(error) }
                    }
                }
            } message: {
                Text("整轮将应用 \(review.applied) 条变动，含删除 \(review.deletions) 条。保留本机 \(review.kept) 条，另存笔记 \(review.copied) 条。写入变动前保留独立恢复副本。")
            }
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
                Text(item.alignsRound ? "确认是否为同一次阅读" : (item.incoming ?? "对端已删除")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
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
            if !item.context.isEmpty { Section("关联记录") { Text(item.context).font(.headline) } }
            if item.alignsRound {
                Section {
                    choose(.acceptPeer, "确认是同一次阅读")
                        .accessibilityIdentifier("book.exchange.sameRound")
                    if selection != nil { Button("取消选择") { selection = nil } }
                } header: { Text("两端分别创建了相同编号的轮次") }
                  footer: { Text("确认后采用对端轮次编号，保留两端时长和历史。书签不同需另行选择。如属两次不同阅读，请取消本次合并。") }
            } else if item.needsChoice {
                Section("处理方式") {
                    choose(.keepLocal, "保留本机")
                    choose(.acceptPeer, item.incoming == nil ? "确认删除" : "采用对端")
                    if item.canKeepBoth { choose(.keepBothNotes, "保留两份笔记") }
                    if selection != nil { Button("取消选择") { selection = nil } }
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
