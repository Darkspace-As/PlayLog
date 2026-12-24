import CryptoKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ExportFile: FileDocument {
    static let readableContentTypes: [UTType] = [.data, .json]
    let bytes: Data
    init(_ bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw BackupSet.Invalid.format }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: bytes)
    }
}

private struct BackupPreview: Identifiable {
    let id = UUID()
    let report: BackupSet.Review
    let identical: Set<ModuleID>
    let unlocked: Bool

    init(_ bytes: Data, current: BackupSet, purpose: BackupLock.Purpose? = nil) throws {
        let checked: BackupSet.Review
        switch purpose {
        case .bookBackup: checked = try BackupSet.reviewBook(bytes, checks: BackupCenter.checks)
        case .filmBackup: checked = try BackupSet.reviewFilm(bytes, checks: BackupCenter.checks)
        case .bundle, nil: checked = try BackupSet.review(bytes, checks: BackupCenter.checks)
        default: throw BackupSet.Invalid.format
        }
        self.report = checked
        self.identical = checked.identical(in: current)
        self.unlocked = purpose != nil
    }
}

private enum PlaintextExport: Identifiable {
    case legacy
    case member(BackupSet.Item)

    var id: String {
        if case .member(let item) = self { return item.filename }
        return "PlayLog.playlogset"
    }
}

struct BackupCenter: View {
    let modules: [ModuleDescriptor]
    let preferences: ShellPreferences
    let open: (ModuleID) -> Void
    @State private var importing = false
    @State private var unpacking = false
    @State private var verifying = false
    @State private var pendingCheck: BackupLock.ExportCheck?
    @State private var savedCheck: BackupLock.ExportCheck?
    @State private var export: ExportFile?
    @State private var filename = ""
    @State private var exporting = false
    @State private var selection = BackupSet()
    @State private var review: BackupPreview?
    @State private var prompt: BackupPasswordPage.Request?
    @State private var protectedResult: BackupPasswordPage.Output?
    @State private var plaintext: PlaintextExport?
    @Environment(\.scenePhase) private var phase
    @State private var includesUnlockedData = false
    private enum ImportResult {
        case selection(BackupSet)
        case review(BackupPreview)
        case encrypted(Data)
    }
    @State private var feedback: String?
    @State private var operation: Task<Void, Never>?
    private var busy: Bool { operation != nil }

    nonisolated static func verifyTransfer(_ bytes: Data) throws {
        let packet = try MobileTransfer.decode(bytes)
        guard PlayerJournalModel.validTransferBundle(packet.personal),
              try packet.encode() == bytes else { throw BackupSet.Invalid.game }
    }

    nonisolated fileprivate static var checks: BackupSet.Checks {
        .init(digest: digest, verifyTransfer: verifyTransfer)
    }

    var body: some View {
        List {
            Section {
                Button { choose(false) } label: {
                    Label(selection.items.isEmpty ? "添加应用备份" : "继续添加备份", systemImage: "doc.badge.plus")
                }.disabled(selection.items.count == 3).accessibilityIdentifier("shell.backup.add")
                Button { choose(true) } label: {
                    Label("检查并拆分组合备份", systemImage: "archivebox")
                }.accessibilityIdentifier("shell.backup.split")
                if savedCheck != nil {
                    Button { choose(false, verify: true) } label: {
                        Label("核对已保存的加密副本", systemImage: "checkmark.shield")
                    }.accessibilityIdentifier("shell.backup.verifyCopy")
                }
                if busy { ProgressView(verifying ? "正在核对副本" : "正在处理文件") }
                if !selection.items.isEmpty {
                    ProgressView(value: Double(selection.byteCount), total: Double(BackupSet.limit)) {
                        Text("已选容量").font(.subheadline)
                    } currentValueLabel: {
                        Text(ByteCountFormatter.string(fromByteCount: Int64(selection.byteCount), countStyle: .file))
                    }
                }
                if let feedback { Text(feedback).foregroundStyle(.secondary) }
            } footer: {
                Text("支持游戏原始互传 JSON、书籍便携备份、影视新版备份，每种一份，合计最多 64 MB。书籍或影视的独立加密备份请逐个添加。")
            }
            if !selection.items.isEmpty {
                Section {
                    ForEach(selection.items) { item in
                        Menu {
                            Button {
                                prompt = .init(action: .member(selection, item.id))
                            } label: {
                                Label("加密导出这一份", systemImage: "lock.doc")
                            }.accessibilityIdentifier("shell.backup.protect." + item.id.rawValue)
                            Button {
                                plaintext = .member(item)
                            } label: {
                                Label("导出明文副本", systemImage: "doc")
                            }
                            Button("移除", role: .destructive) {
                                selection.remove(item.id)
                                feedback = nil
                            }
                        } label: {
                            if let module = modules.first(where: { $0.id == item.id }) {
                                Label {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("导出 \(module.name)")
                                        Text(ByteCountFormatter.string(fromByteCount: Int64(item.bytes.count), countStyle: .file))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                } icon: { Image(systemName: module.icon) }
                            }
                        }
                        .accessibilityIdentifier("shell.backup.member." + item.id.rawValue)
                        .accessibilityAction(named: "移除") {
                            selection.remove(item.id)
                            feedback = nil
                        }
                        .swipeActions {
                            Button("移除", role: .destructive) {
                                selection.remove(item.id)
                                feedback = nil
                            }
                        }
                    }
                    Button {
                        prompt = .init(action: .protect(selection))
                    } label: {
                        Label("加密保存组合备份", systemImage: "lock.doc")
                    }
                    .accessibilityIdentifier("shell.backup.encrypt")
                    Menu("更多选项", systemImage: "ellipsis.circle") {
                        Button("导出未加密的旧版组合包") { plaintext = .legacy }
                        Button("清除本次选择", role: .destructive) { reset() }
                    }
                } header: {
                    Text("已选 \(selection.items.count) 份 · \(ByteCountFormatter.string(fromByteCount: Int64(selection.byteCount), countStyle: .file))")
                } footer: {
                    Text("点选单项可另设密码导出。书籍和影视可在对应应用解锁，游戏单项仍由备份中心拆分。原件保持不变。")
                }
            }
            if includesUnlockedData {
                Section {
                    Button { reset() } label: {
                        Label("锁定并清除选择", systemImage: "lock.fill")
                    }
                } footer: {
                    Text("进入后台将清空本次选择。已导出的文件不受影响。")
                }
            }
            Section("各应用的恢复入口") {
                ForEach(modules) { module in
                    Button { open(module.id) } label: {
                        VStack(alignment: .leading) {
                            Label("打开 \(module.name)", systemImage: module.icon)
                            Text(module.backupLocation).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }.disabled(!preferences.enabled(module.id))
                        .accessibilityIdentifier("shell.backup.open." + module.id.rawValue)
                }
            }
        }
        .disabled(busy)
        .onDisappear { operation?.cancel(); operation = nil }
        .onChange(of: exporting) { _, active in
            // Cancelling a document picker need not invoke the completion callback.
            if !active { export = nil; filename = "" }
        }
        .onChange(of: selection.items.count) { _, count in
            if count == 0 { includesUnlockedData = false }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            reset()
            importing = false
            prompt = nil
            protectedResult = nil
            plaintext = nil
            review = nil
            export = nil
            exporting = false
            filename = ""
        }
        .onChange(of: phase) { _, next in
            guard next == .background else { return }
            operation?.cancel()
            operation = nil
            prompt = nil
            protectedResult = nil
            plaintext = nil
            review = nil
            importing = false
            pendingCheck = nil
            savedCheck = nil
            if includesUnlockedData {
                reset()
                exporting = false
                export = nil
                filename = ""
            }
        }
        .navigationTitle("备份与恢复").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if busy {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("取消") {
                        operation?.cancel()
                        operation = nil
                        feedback = "本次处理已取消。"
                    }
                }
            }
        }
        .alert(item: $plaintext) { request in
            Alert(title: Text("导出未加密的文件？"),
                  message: Text("能打开 \(request.id) 的人可以查看其中的私人记录。"),
                  primaryButton: .destructive(Text("导出明文")) {
                      switch request {
                      case .legacy: pack()
                      case .member(let item): offer(item.bytes, as: item.filename)
                      }
                  }, secondaryButton: .cancel(Text("取消")))
        }
        .sheet(item: $prompt, onDismiss: finishProtection) { request in
            BackupPasswordPage(request: request) { result in
                protectedResult = result
                prompt = nil
            }
        }
        .sheet(item: $review) { preview in
            BackupReviewPage(preview: preview, current: selection, modules: modules) { updated in
                selection = updated
                includesUnlockedData = includesUnlockedData || preview.unlocked
                review = nil
                feedback = "已添加选中的文件。尚未写入任何应用。"
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data], allowsMultipleSelection: !unpacking && !verifying) { result in
            guard phase != .background, UIApplication.shared.isProtectedDataAvailable, !busy else { return }
            guard let urls = try? result.get() else {
                feedback = "未能打开所选文件。已有选择保持不变。"
                return
            }
            if verifying {
                guard let savedCheck, urls.count == 1, let url = urls.first else { return }
                checkCopy(url, against: savedCheck)
            } else {
                load(urls, split: unpacking)
            }
        }
        .fileExporter(isPresented: $exporting, document: export,
                      contentType: filename.hasSuffix(".json") ? .json : .data, defaultFilename: filename) { result in
            export = nil
            switch result {
            case .success:
                if let check = pendingCheck, phase != .background, UIApplication.shared.isProtectedDataAvailable {
                    savedCheck = check
                    feedback = "已导出。可重新选择刚保存的文件，核对加密副本。"
                } else {
                    feedback = "文件已导出。"
                }
            case .failure: feedback = "导出未完成，请重试。"
            }
            pendingCheck = nil
        }
    }

    private func reset() {
        operation?.cancel()
        operation = nil
        selection = BackupSet()
        pendingCheck = nil
        savedCheck = nil
        includesUnlockedData = false
        feedback = nil
    }

    private func finishProtection() {
        defer { protectedResult = nil }
        guard phase != .background, let result = protectedResult else { return }
        switch result {
        case .encrypted(let file, let name, let check): offer(file, as: name, check: check)
        case .preview(let page): review = page
        }
    }

    private func checkCopy(_ url: URL, against check: BackupLock.ExportCheck) {
        operation = Task { @MainActor in
            defer {
                if !Task.isCancelled {
                    operation = nil
                    verifying = false
                }
            }
            let job = Task.detached(priority: .userInitiated) {
                try StableBackupFile.coordinatedRead(url, maximum: check.count) { try check.verify($0) }
            }
            do {
                try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
                try Task.checkCancellation()
                guard savedCheck != nil, phase != .background else { return }
                feedback = "加密副本与本次导出的文件完全一致。"
            } catch {
                guard !Task.isCancelled else { return }
                switch error as? BackupSet.Invalid {
                case .checksum, .size:
                    feedback = "与本次导出不一致。请核对文件，暂时保留原件。"
                case .changed:
                    feedback = "核对时文件发生了变化，请等同步完成后重试。"
                default:
                    feedback = "暂时无法核对。请确认文件可用后重试。"
                }
            }
        }
    }

    private func choose(_ split: Bool, verify: Bool = false) {
        verifying = verify
        feedback = nil
        unpacking = split
        importing = true
    }

    private func load(_ urls: [URL], split: Bool) {
        let snapshot = selection
        operation = Task { @MainActor in
            defer { if !Task.isCancelled { operation = nil } }
            let job = Task.detached(priority: .userInitiated) { () throws -> ImportResult in
                if urls.count == 1, let url = urls.first {
                    let data = try StableBackupFile.coordinated(url, maximum: BackupLock.fileLimit)
                    try Task.checkCancellation()
                    if let purpose = BackupLock.backupPurpose(data) {
                        if purpose != .bundle && data.count > BackupSet.limit + 60 { throw BackupSet.Invalid.size }
                        return .encrypted(data)
                    }
                    guard !["bookloglock", "filmloglock", "playloglock"].contains(url.pathExtension.lowercased()) else {
                        throw BackupSet.Invalid.format
                    }
                    if split { return .review(try BackupPreview(data, current: snapshot)) }
                    var files = snapshot
                    try files.append(data, checks: Self.checks)
                    return .selection(files)
                }
                guard !split, !urls.contains(where: { ["bookloglock", "filmloglock", "playloglock"].contains($0.pathExtension.lowercased()) })
                else { throw BackupSet.Invalid.format }
                return .selection(try snapshot.adding(urls, split: false, checks: Self.checks,
                                                      read: StableBackupFile.coordinated))
            }
            do {
                let updated = try await withTaskCancellationHandler {
                    try await job.value
                } onCancel: { job.cancel() }
                try Task.checkCancellation()
                switch updated {
                case .selection(let files):
                    selection = files
                    feedback = "文件已添加。恢复时请在对应应用中确认。"
                case .encrypted(let file):
                    prompt = .init(action: .unlock(file, snapshot))
                case .review(let report):
                    review = report
                }
            } catch {
                guard !Task.isCancelled else { return }
                let reason: String
                switch error as? BackupSet.Invalid {
                case .duplicate: reason = "同一应用只能保留一份，请先左滑移除旧选择。"
                case .size: reason = "文件大小异常或超出剩余容量。超过 64 MB 的单份备份请在原应用中核对。"
                case .checksum: reason = "文件校验失败，请重新导出。"
                case .book: reason = "书籍备份损坏或不兼容，请在 BookLog 中检查。"
                case .film: reason = "影视快照不兼容或已损坏。"
                case .game: reason = "请选择游戏应用直接导出的跨设备文件。"
                case .format: reason = "不支持此文件格式或文件数量。"
                case .changed: reason = "读取期间文件已变化，请等同步完成后重新选择。"
                case nil: reason = "文件读取失败，请检查文件与可用空间。"
                }
                feedback = snapshot.items.isEmpty ? reason : reason + "已有选择保持不变。"
            }
        }
    }

    nonisolated fileprivate static func digest(_ bytes: Data) -> Data { Data(SHA256.hash(data: bytes)) }

    private func pack() {
        let snapshot = selection
        operation = Task { @MainActor in
            defer { if !Task.isCancelled { operation = nil } }
            do {
                let job = Task.detached(priority: .userInitiated) {
                    try snapshot.encode(digest: Self.digest)
                }
                let bytes = try await withTaskCancellationHandler {
                    try await job.value
                } onCancel: { job.cancel() }
                try Task.checkCancellation()
                offer(bytes, as: "PlayLog.playlogset")
            } catch { if !Task.isCancelled { feedback = "未能生成组合备份。" } }
        }
    }

    private func offer(_ data: Data, as name: String, check: BackupLock.ExportCheck? = nil) {
        pendingCheck = check
        savedCheck = nil
        filename = name
        export = ExportFile(data)
        exporting = true
    }
}

/// Checking a set is read-only. Extraction always requires a separate user decision.
private struct BackupReviewPage: View {
    let preview: BackupPreview
    private var report: BackupSet.Review { preview.report }
    let current: BackupSet
    let modules: [ModuleDescriptor]
    let accept: (BackupSet) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var chosen = Set<ModuleID>()
    @State private var failed = false
    @State private var confirming = false

    private var occupied: Set<ModuleID> { report.conflicts(in: current) }
    private var eligible: Set<ModuleID> { report.validIDs.subtracting(preview.identical) }
    private var fresh: Set<ModuleID> { eligible.subtracting(occupied) }
    private var replacing: Set<ModuleID> { chosen.intersection(occupied) }
    private var remaining: Int {
        BackupSet.limit - current.items.reduce(0) { $0 + (replacing.contains($1.id) ? 0 : $1.bytes.count) }
    }
    private func add() {
        do { accept(try report.adding(chosen, to: current, replacing: replacing)) }
        catch { failed = true }
    }
    private var size: Int {
        report.rows.reduce(0) { total, row in total + (chosen.contains(row.id) ? row.count : 0) }
    }

    private func status(_ item: BackupSet.Review.Row) -> String {
        if item.failure == .checksum { return "校验和不符" }
        if item.failure != nil { return "内容损坏或格式不兼容" }
        if preview.identical.contains(item.id) { return "内容相同，已跳过" }
        if let old = current.items.first(where: { $0.id == item.id }) {
            let size = ByteCountFormatter.string(fromByteCount: Int64(old.bytes.count), countStyle: .file)
            return replacing.contains(item.id) ? "将替换已选的 \(size) 文件" : "已选另一份 \(size) 文件，点选可替换"
        }
        return "校验通过"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(report.rows) { item in
                        let available = eligible.contains(item.id)
                        let selected = chosen.contains(item.id)
                        let module = modules.first { $0.id == item.id }
                        Button {
                            if selected { chosen.remove(item.id) } else { chosen.insert(item.id) }
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: module?.icon ?? "doc").font(.title2)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(module?.name ?? item.id.rawValue).font(.headline)
                                    Text(ByteCountFormatter.string(fromByteCount: Int64(item.count), countStyle: .file))
                                        .font(.caption).foregroundStyle(.secondary)
                                    Text(status(item)).font(.subheadline)
                                }
                                Spacer()
                                if item.failure != nil {
                                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                                } else if available {
                                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                }
                            }.padding(.vertical, 4).contentShape(Rectangle())
                        }
                        .disabled(!available)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("shell.review." + item.id.rawValue)
                    }
                } header: {
                    Text("通过校验 \(report.validIDs.count) / \(report.rows.count)")
                } footer: {
                    Text(preview.unlocked ? "备份已解密并通过认证。进入后台会关闭预览。" : "未加密的组合包。校验和不能证明文件来源。")
                }
                if !eligible.isEmpty {
                    Section {
                        if !fresh.isEmpty {
                            Button(fresh.isSubset(of: chosen) ? "取消选择新增文件" : "全选新增文件") {
                                if fresh.isSubset(of: chosen) { chosen.subtract(fresh) }
                                else { chosen.formUnion(fresh) }
                            }
                        }
                        LabeledContent("本次添加", value: ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))
                        if size > remaining {
                            Text("超过 64 MB 上限，请减少选择。").foregroundStyle(.red)
                        }
                    }
                }
                if failed { Text("选择未保存，请重新检查文件。").foregroundStyle(.red) }
            }
            .navigationTitle("核对备份内容").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(replacing.isEmpty ? "添加" : "核对替换") {
                        if replacing.isEmpty { add() } else { confirming = true }
                    }.disabled(chosen.isEmpty || size > remaining)
                        .alert("替换已选文件？", isPresented: $confirming) {
                            Button("仅替换本次选择", role: .destructive) { add() }
                            Button("取消", role: .cancel) {}
                        } message: {
                            let names = modules.filter { replacing.contains($0.id) }.map(\.name)
                            Text(names.joined(separator: "、") + " 的原文件和应用内记录均不会改变。")
                        }
                }
            }
        }
    }
}

/// Passwords are transient view state, never scene storage, preferences or part of a document.
private struct BackupPasswordPage: View {
    struct Request: Identifiable {
        enum Action { case protect(BackupSet), member(BackupSet, ModuleID), unlock(Data, BackupSet) }
        let id = UUID()
        let action: Action
        var saving: Bool {
            if case .unlock = action { return false }
            return true
        }
    }
    enum Output { case encrypted(Data, String, BackupLock.ExportCheck), preview(BackupPreview) }
    let request: Request
    let finish: (Output?) -> Void
    @State private var password = ""
    @State private var repeated = ""
    @State private var message: String?
    @State private var running: Task<Void, Never>?
    @Environment(\.scenePhase) private var phase
    private var title: String {
        if case .member(_, let id) = request.action {
            switch id {
            case .books: return "加密书籍备份"
            case .film: return "加密影视备份"
            case .games: return "加密游戏备份"
            case .music: break
            }
        }
        return request.saving ? "加密备份" : "解锁备份"
    }
    private var matches: Bool { !request.saving || password == repeated }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField(request.saving ? "设置备份密码" : "备份密码", text: $password)
                        .accessibilityIdentifier("shell.backup.password")
                    if request.saving {
                        SecureField("再输入一次", text: $repeated)
                            .accessibilityIdentifier("shell.backup.repeat")
                    }
                } header: {
                    Label(request.saving ? "保护私人记录" : "验证加密备份", systemImage: "lock.shield")
                } footer: {
                    if request.saving {
                        Text("请使用至少 12 个字符的独立长密码，并另行妥善保管。PlayLog 不保存密码，遗忘后无法恢复。")
                    } else {
                        Text("验证后可选择要取出的文件。应用内的记录不会自动改变。")
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                if !password.isEmpty && !BackupLock.validPassword(password) {
                    Text("密码需至少 12 个字符，最多 1024 字节，不能全为空白或含空字符。")
                        .foregroundStyle(.secondary)
                } else if !repeated.isEmpty && !matches {
                    Text("两次输入不一致。").foregroundStyle(.secondary)
                }
                if let message { Text(message).foregroundStyle(.red) }
                if running != nil { ProgressView(request.saving ? "正在加密" : "正在验证") }
            }
            .disabled(running != nil)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { clear(); finish(nil) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(request.saving ? "加密" : "解锁") { process() }
                        .disabled(running != nil || !matches || !BackupLock.validPassword(password))
                        .accessibilityIdentifier("shell.backup.confirm")
                }
            }
            .interactiveDismissDisabled(running != nil)
            .onDisappear { clear() }
            .onChange(of: phase) { _, next in if next == .background { clear() } }
        }
    }

    private func clear() {
        running?.cancel()
        running = nil
        password = ""
        repeated = ""
    }

    private func process() {
        let secret = password
        let action = request.action
        message = nil
        password = ""
        repeated = ""
        running = Task { @MainActor in
            let job = Task.detached(priority: .userInitiated) { () throws -> Output in
                try Task.checkCancellation()
                switch action {
                case .protect(let files):
                    let raw = try files.encode(digest: BackupCenter.digest)
                    let sealed = try BackupLock.seal(raw, password: secret)
                    return .encrypted(sealed, "PlayLog.playloglock", try BackupLock.ExportCheck(sealed))
                case .member(let files, let id):
                    let output = try BackupLock.sealMember(id, in: files, password: secret, digest: BackupCenter.digest)
                    return .encrypted(output.bytes, output.filename, try BackupLock.ExportCheck(output.bytes))
                case .unlock(let file, let snapshot):
                    guard let purpose = BackupLock.backupPurpose(file) else { throw BackupSet.Invalid.format }
                    let raw = try BackupLock.open(file, password: secret, for: purpose)
                    return .preview(try BackupPreview(raw, current: snapshot, purpose: purpose))
                }
            }
            do {
                let result = try await withTaskCancellationHandler {
                    try await job.value
                } onCancel: { job.cancel() }
                try Task.checkCancellation()
                running = nil
                finish(result)
            } catch {
                guard !Task.isCancelled else { return }
                running = nil
                message = request.saving ? "未能加密，未导出文件。" : "无法解锁，请核对密码和文件完整性。"
            }
        }
    }
}
