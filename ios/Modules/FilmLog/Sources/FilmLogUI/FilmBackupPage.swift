#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import FilmLogCore

private struct FilmBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    var bytes: Data
    init(bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents, data.count <= FilmBackupFile.maximumBytes else {
            throw FilmError.invalid
        }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents:bytes)
    }
}
@MainActor struct FilmBackupPage: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.filmLogBackupProtection) private var protection
    @Environment(\.scenePhase) private var phase
    @State private var creatingPassword = false
    @State private var password = ""
    @State private var repeatPassword = ""
    @State private var confirmPlainExport = false
    @State private var confirmPlainImport = false
    @State private var pendingPlain: Data?
    @State private var lockedFile: Data?
    @State private var operation: Task<Void, Never>?
    @State private var filename = "FilmLog-backup.filmlog"
    @State private var document: FilmBackupDocument?
    @State private var exporting = false
    @State private var inspecting = false
    @State private var staging = false
    @State private var plan: FilmRestorePlan?
    @State private var merge: FilmMergePreview?
    @State private var confirm = false
    @State private var pairedEmpty = false
    @State private var selected = Set<UUID>()
    @State private var approval: Approval?

    private struct Approval {
        let plan: FilmRestorePlan
        let merge: FilmMergePreview?
    }
    @State private var message: String?

    private var busy: Bool { model.busy || staging || exporting || inspecting }
    var body: some View {
        List {
            if creatingPassword, let protection {
                passwordForm(protection, exporting: true)
            } else if lockedFile == nil {
                Section {
                    NavigationLink("备份范围与容量") { FilmBackupInventoryPage(model: model) }
                        .accessibilityIdentifier("film.backup.inventory")
                    if protection != nil {
                        Button {
                            clear()
                            creatingPassword = true
                        } label: { Label("加密导出备份", systemImage: "lock.shield") }
                            .accessibilityIdentifier("film.backup.export")
                        Button("导出未加密备份") { confirmPlainExport = true }
                            .accessibilityIdentifier("film.backup.plain")
                    } else {
                        Button("导出未加密备份") { confirmPlainExport = true }
                            .accessibilityIdentifier("film.backup.export")
                    }
                } footer: {
                    Text("备份包含私人记录。账号密码、访问令牌、云配对和待确认内容留在本机。")
                }.disabled(busy || !model.ready)
            }
            if lockedFile != nil, let protection {
                passwordForm(protection, exporting: false)
            }
            Section("从文件恢复") {
                if !creatingPassword && lockedFile == nil {
                    Button("选择并检查备份") { inspecting = true }.disabled(busy || !model.ready)
                        .accessibilityIdentifier("film.backup.inspect")
                }
                if staging { ProgressView("正在处理档案…") }
                if let plan {
                    LabeledContent("备份片库", value: "\(plan.inspection.libraryRows) 部")
                    LabeledContent("备份历史", value: "\(plan.inspection.eventRows) 条")
                    if let merge {
                        if !merge.overlaps.isEmpty {
                            NavigationLink {
                                FilmRewatchReview(preview: merge, entries: model.entries, selected: $selected)
                            } label: {
                                LabeledContent("核对疑似重复观影", value: "已选 \(selected.count) / \(merge.overlaps.count)")
                            }.accessibilityIdentifier("film.backup.reviewRewatches")
                        }
                        NavigationLink("查看合并明细") {
                            if let effective = try? merge.includingRewatches(selected) {
                                MergeDetails(preview: effective, entries: model.entries)
                            } else { Text("选择已失效，请重新检查备份。") }
                        }
                        if merge.hasChanges || !selected.isEmpty {
                            Button("合并到本机") { requestApproval(plan, preview: merge) }
                                .disabled(busy || !model.ready)
                                .accessibilityIdentifier("film.backup.confirmMerge")
                        } else if merge.overlaps.isEmpty {
                            Text("没有可安全添加的内容。").foregroundStyle(.secondary)
                        }
                    } else if pairedEmpty {
                        Label("空档案仍已配对。请在设置中解除本机配对，再重新检查备份。", systemImage: "lock")
                    } else {
                        Button("恢复到空档案") { requestApproval(plan, preview: nil) }.disabled(busy || !model.ready)
                    }
                    Button("取消选择", role: .cancel) { clear() }.disabled(busy)
                }
            }
            if let message { Section("结果") { Text(message) } }
        }.filmSurface().navigationTitle("备份与恢复").toolbar(.hidden, for: .tabBar)
            .fileImporter(isPresented: $inspecting, allowedContentTypes: [.data]) { result in
                clear()
                guard let url = try? result.get() else { return }
                run { await select(url) }
            }
            .confirmationDialog("导出未加密的影视备份？", isPresented: $confirmPlainExport, titleVisibility: .visible) {
                Button("继续导出未加密备份", role: .destructive) {
                    clear()
                    run { await prepare(using: nil, password: "", confirmation: "") }
                }
                Button("取消", role: .cancel) {}
            } message: { Text("持有文件的人可查看你的私人记录。请只保存在可信位置。") }
            .confirmationDialog("检查未加密的影视备份？", isPresented: $confirmPlainImport, titleVisibility: .visible) {
                Button("确认来源并预览") {
                    guard let input = pendingPlain else { return }
                    pendingPlain = nil
                    run { await inspect(input, locked: false) }
                }
                Button("取消", role: .cancel) { pendingPlain = nil }
            } message: { Text("校验和只能检查文件是否损坏。请确认这是你本人保存的档案。") }
            .onChange(of: protection != nil) { _, available in
                if !available {
                    operation?.cancel()
                    clear()
                }
            }
            .onChange(of: phase) { _, newPhase in
                if newPhase != .active {
                    password = ""
                    repeatPassword = ""
                }
                if newPhase == .background {
                    operation?.cancel()
                    clear()
                    document = nil
                    exporting = false
                }
            }
            .onDisappear {
                operation?.cancel()
                discardInput()
            }
            .confirmationDialog(approval?.merge == nil ? "将备份恢复到空档案？" : "确认只添加预览中的内容？",
                                isPresented: $confirm, titleVisibility: .visible, presenting: approval) { decision in
                Button(decision.merge == nil ? "确认恢复" : "确认合并") {
                    Task { await apply(decision.plan, preview: decision.merge) }
                }
                Button("取消", role: .cancel) { approval = nil }
            } message: { decision in
                if let merge = decision.merge {
                    Text("新增 \(merge.works.count) 部作品、\(merge.events.count) 条历史，含已核对的 \(merge.confirmedRewatches) 次重看。另存 \(merge.conflicts.count) 条冲突。未合并的内容保留在来源文件。")
                } else {
                    Text("确认这是你本人的备份。恢复会清除此档案的本机 Trakt 续读位置，保留备份中的观看历史。")
                }
            }
            .fileExporter(isPresented: $exporting, document: document, contentType: .data,
                          defaultFilename: filename) { result in
                document = nil
                switch result {
                case .success: model.log(.backupSaved); message = "备份已导出。"
                case .failure: model.log(.backupFailed); message = "导出未完成，请重试。"
                }
            }
    }
    private func passwordForm(_ protection: FilmLogBackupProtection, exporting: Bool) -> some View {
        let valid = protection.accepted(password) != nil && (!exporting || password == repeatPassword)
        return Section {
            SecureField("备份密码", text: $password)
                .textContentType(exporting ? .newPassword : .password)
                .accessibilityIdentifier("film.backup.password")
            if exporting {
                SecureField("再次输入密码", text: $repeatPassword)
                    .textContentType(.newPassword)
                    .accessibilityIdentifier("film.backup.confirmPassword")
            }
            Button(exporting ? "加密并导出" : "解锁并预览") {
                let secret = password
                let confirmation = repeatPassword
                password = ""
                repeatPassword = ""
                if exporting {
                    run { await prepare(using: protection, password: secret, confirmation: confirmation) }
                } else if let input = lockedFile {
                    run { await unlock(input, using: protection, password: secret) }
                }
            }
            .disabled(!valid)
            .accessibilityIdentifier("film.backup.submitPassword")
            Button("取消", role: .cancel) { clear() }
                .accessibilityIdentifier("film.backup.cancelPassword")
        } header: {
            Text(exporting ? "设置备份密码" : "解锁影视备份")
        } footer: {
            Text(exporting ? "至少 12 个字符。请妥善保管密码，遗失后无法恢复。" : "密码只用于本次解锁，核对预览后再确认恢复。")
        }.disabled(busy || !model.ready)
    }

    private func discardInput() {
        password = ""
        repeatPassword = ""
        creatingPassword = false
        lockedFile = nil
        pendingPlain = nil
    }

    private func requestApproval(_ candidate: FilmRestorePlan, preview: FilmMergePreview?) {
        do {
            let effective = try preview?.includingRewatches(selected)
            approval = Approval(plan: candidate, merge: effective)
            confirm = true
        } catch { message = "选择已失效，请重新检查备份。" }
    }

    private func clear() {
        discardInput()
        selected = []
        pairedEmpty = false
        approval = nil
        confirm = false
        plan = nil
        merge = nil
        message = nil
    }

    private func run(_ action: @escaping @MainActor () async -> Void) {
        guard !staging, phase != .background else { return }
        staging = true
        message = nil
        operation = Task {
            defer { staging = false; operation = nil }
            if !Task.isCancelled { await action() }
        }
    }

    private func select(_ url: URL) async {
        do {
            let bytes = try await FilmBackupFile.worker { try FilmBackupFile.read(url) }
            let format = try FilmBackupFile.format(bytes)
            guard format == .locked || url.pathExtension.lowercased() != "filmloglock" else { throw FilmError.invalid }
            if format == .locked {
                guard let protection, protection.recognizes(bytes) else {
                    message = "此环境无法解锁该影视备份，请使用支持此格式的宿主。"
                    return
                }
                lockedFile = bytes
            } else {
                pendingPlain = bytes
                confirmPlainImport = true
            }
        } catch {
            guard !Task.isCancelled else { return }
            model.log(.restoreFailed)
            message = "无法读取影视备份，请核对文件类型及大小。"
        }
    }

    private func unlock(_ input: Data, using protection: FilmLogBackupProtection, password: String) async {
        do {
            let bytes = try await protection.unlockBackup(input, password: password)
            lockedFile = nil
            await inspect(bytes, locked: true)
        } catch {
            guard !Task.isCancelled else { return }
            model.log(.restoreFailed)
            message = "无法解锁，请核对密码或文件后重试。"
        }
    }

    private func inspect(_ data: Data, locked: Bool) async {
        let profile = model.profile
        do {
            let candidate = try await FilmBackupFile.worker {
                try FilmBackupFile.inspect(data, profile: profile, allowLegacy: !locked)
            }
            // Freeze the destination mode before showing a confirmation.
            let preview: FilmMergePreview?
            if try await model.hasArchiveData() { preview = try await model.previewMerge(candidate) }
            else { preview = nil }
            let blocked = preview == nil ? try await model.pairedForCloud() : false
            try Task.checkCancellation()
            pairedEmpty = blocked
            merge = preview
            plan = candidate
            if locked { message = "解锁与档案检查通过。" }
            else if data.starts(with: FilmBackupFile.magic) { message = "未加密备份的校验和与档案检查通过。" }
            else { message = "旧版 SQLite 档案检查通过，无附带校验和。" }
        } catch {
            guard !Task.isCancelled else { return }
            model.log(.restoreFailed)
            message = "无法预览，请核对文件、档案归属和版本。"
        }
    }
    private func apply(_ plan: FilmRestorePlan, preview: FilmMergePreview?) async {
        guard !staging else { return }
        staging = true
        defer { staging = false }
        clear()
        do {
            if let preview {
                try await model.commitMerge(preview)
                message = "已新增 \(preview.works.count) 部作品、\(preview.events.count) 条历史，另存 \(preview.conflicts.count) 条冲突。"
            } else {
                try await model.restore(plan)
                message = "档案已恢复。"
            }
        } catch FilmArchiveCapacity.exceeded {
            message = "结果会超过 64 MB 备份上限，未写入任何记录。请保留来源文件。"
        } catch FilmError.conflict {
            message = "档案已变化或空档案仍在配对中。未导入，请核对档案与配对状态后重新选择。"
        } catch { message = "导入失败，原数据保留。请重新检查备份。" }
    }
    private func prepare(using protection: FilmLogBackupProtection?, password: String, confirmation: String) async {
        do {
            let url = try await model.makeBackup()
            defer { try? FileManager.default.removeItem(at: url) }
            let portable = try await FilmBackupFile.worker {
                let data = try FilmBackupFile.read(url, ceiling: FilmBackupFile.databaseLimit)
                return try FilmBackupFile.wrap(data)
            }
            let bytes: Data
            if let protection {
                bytes = try await protection.protectBackup(portable, password: password, confirmation: confirmation)
                filename = "FilmLog-backup.filmloglock"
            } else {
                bytes = portable
                filename = "FilmLog-backup.filmlog"
            }
            try Task.checkCancellation()
            creatingPassword = false
            document = FilmBackupDocument(bytes: bytes)
            exporting = true
        } catch {
            guard !Task.isCancelled else { return }
            model.log(.backupFailed)
            message = "无法创建备份。请检查剩余空间及 64 MB 档案上限。"
        }
    }
}

@MainActor private struct FilmBackupInventoryPage: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.filmLogBackupProtection) private var protection
    @State private var inventory: FilmBackupInventory?
    @State private var failed = false

    var body: some View {
        List {
            if let inventory {
                Section("快照容量") {
                    LabeledContent("影视数据库", value: ByteCountFormatter.string(fromByteCount: inventory.bytes, countStyle: .file))
                        .accessibilityIdentifier("film.backup.capacity")
                    ProgressView(value: min(1, Double(inventory.bytes) / Double(FilmBackupFile.databaseLimit)))
                        .accessibilityLabel("已使用的备份容量")
                    LabeledContent("数据库上限", value: "64 MB")
                    if inventory.exportable {
                        let extra = FilmBackupFile.magic.count + 32 + (protection == nil ? 0 : FilmBackupFile.overhead)
                        LabeledContent(protection == nil ? "预计文件大小" : "预计加密大小",
                                       value: "\(inventory.bytes + Int64(extra)) 字节")
                    } else {
                        Label("已超出备份上限", systemImage: "exclamationmark.triangle")
                    }
                }
                Section {
                    LabeledContent("作品", value: "\(inventory.works) 部")
                    LabeledContent("季度资料", value: "\(inventory.seasons) 季")
                    LabeledContent("观影记录", value: "\(inventory.events) 条")
                    LabeledContent("历史冲突", value: "\(inventory.conflicts) 条")
                    LabeledContent("服务器播放状态", value: "\(inventory.snapshots) 条")
                    LabeledContent("私人档案与片单", value: inventory.personal ? "已保存" : "暂无")
                } header: { Text("包含内容") } footer: {
                    Text("不含访问令牌、配对信息、云端待核对版本和自动采集的待确认内容。")
                }
                Button("刷新") { Task { await refresh() } }
            } else if failed {
                Button("重新检查档案") { Task { await refresh() } }
            } else {
                ProgressView("正在检查容量")
            }
        }
        .navigationTitle("备份范围与容量")
        .navigationBarTitleDisplayMode(.inline)
        .task { await refresh() }
    }

    private func refresh() async {
        failed = false
        do { inventory = try await model.backupInventory() }
        catch { inventory = nil; failed = true }
    }
}

@MainActor private struct FilmRewatchReview: View {
    let preview: FilmMergePreview
    let entries: [LibraryEntry]
    @Binding var selected: Set<UUID>

    var body: some View {
        List {
            Section {
                LabeledContent("另计为重看", value: "\(selected.count) 条")
                if !selected.isEmpty { Button("清空选择") { selected = [] } }
            } footer: {
                Text("不同来源在两分钟内记录了相同作品或剧集。仅在确认为两次观看时勾选。未选项留在原备份。")
            }
            ForEach(preview.overlaps) { pair in
                Section {
                    Text("备份记录").font(.caption).foregroundStyle(.secondary)
                    FilmEventDetail(entries: entries, event: pair.candidate)
                    Text("本机相近记录示例").font(.caption).foregroundStyle(.secondary)
                    FilmEventDetail(entries: entries, event: pair.example)
                    Toggle("确认为另一次观看", isOn: Binding(get: { selected.contains(pair.id) }, set: { value in
                        if value { selected.insert(pair.id) } else { selected.remove(pair.id) }
                    }))
                }
            }
        }
        .navigationTitle("核对疑似重复观影")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension FilmMergePreview.Issue {
    var title: String {
        switch self {
        case .work: "作品身份、资料或观看状态不同"
        case .season: "季集资料不同"
        case .history: "无法确认归属的历史"
        case .possibleDuplicate: "跨来源疑似重复"
        case .serverState: "未合并的服务器状态"
        case .note: "未合并的评分、影评或收藏"
        case .collection: "未合并的片单"
        }
    }
}

@MainActor private struct MergeDetails: View {
    let preview: FilmMergePreview
    let entries: [LibraryEntry]

    var body: some View {
        List {
            Section("可添加") {
                LabeledContent("作品", value: "\(preview.works.count)")
                LabeledContent("季", value: "\(preview.seasons.count)")
                LabeledContent("观看事件", value: "\(preview.events.count)")
                LabeledContent("服务器状态", value: "\(preview.snapshots.count)")
                LabeledContent("作品笔记与收藏", value: "\(preview.addedNotes)")
                LabeledContent("片单", value: "\(preview.addedCollections)")
                if !preview.events.isEmpty {
                    NavigationLink("预览新增历史") {
                        HistoryPage(events: preview.events, entries: entries + preview.works)
                    }
                }
            }
            Section {
                LabeledContent("已有相同记录", value: "\(preview.unchanged)")
                if !preview.conflicts.isEmpty {
                    NavigationLink("另存为冲突 · \(preview.conflicts.count)") {
                        HistoryPage(events: preview.conflicts, entries: entries + preview.works)
                    }
                }
                ForEach(FilmMergePreview.Issue.allCases, id: \.self) { issue in
                    if let count = preview.skipped[issue] {
                        LabeledContent(issue.title, value: "\(count)")
                    }
                }
            } header: { Text("保留本机版本") } footer: { Text("另存的冲突不会计入统计。其余未合并项留在原备份，请保留来源文件。") }
            if !preview.works.isEmpty {
                Section("新增作品") {
                    ForEach(preview.works) { entry in
                        LabeledContent(entry.item.title, value: entry.item.kind.name)
                    }
                }
            }
        }.navigationTitle("合并预览").toolbar(.hidden, for: .tabBar)
    }
}

@MainActor struct FilmConflictPage: View {
    @ObservedObject var model: LibraryModel
    var body: some View {
        List {
            if model.historyConflicts.isEmpty {
                ContentUnavailableView("暂无历史冲突", systemImage: "checkmark.circle")
                    .accessibilityIdentifier("film.conflicts.empty")
            } else {
                Section {
                    ForEach(model.historyConflicts, id: \.self) { candidate in
                        NavigationLink {
                            FilmConflictChoicePage(model: model, candidate: candidate,
                                current: model.events.first { $0.source == candidate.source && $0.externalID == candidate.externalID })
                        } label: { FilmEventDetail(entries: model.entries, event: candidate) }
                    }
                } footer: { Text("冲突副本单独保存，不参与统计。") }
            }
        }.navigationTitle("历史冲突").toolbar(.hidden, for: .tabBar)
    }
}

@MainActor private struct FilmConflictChoicePage: View {
    @ObservedObject var model: LibraryModel
    let candidate: WatchEvent
    let current: WatchEvent?
    @State private var confirming = false
    @State private var expected: WatchEvent?
    @State private var message: String?
    @State private var replaced: WatchEvent?

    var body: some View {
        List {
            if let active = replaced == nil ? current : candidate {
                Section("目前计入统计") { FilmEventDetail(entries: model.entries, event: active) }
            }
            Section("冲突副本") { FilmEventDetail(entries: model.entries, event: replaced ?? candidate) }
            if let current, current != candidate, replaced == nil {
                Section {
                    Button("改用此副本") { expected = current; confirming = true }
                        .disabled(!model.ready || model.busy)
                        .confirmationDialog("将副本计入统计？", isPresented: $confirming, titleVisibility: .visible) {
                            Button("切换版本") {
                                if let expected { Task { await choose(over: expected) } }
                            }
                            Button("取消", role: .cancel) {}
                        } message: {
                            Text("原版本将保留为冲突副本，可以再次切换。")
                        }
                }
            }
            if let message { Text(message).foregroundStyle(.secondary) }
        }.navigationTitle("记录对比")
    }

    private func choose(over expected: WatchEvent) async {
        do {
            try await model.preferConflict(candidate, over: expected)
            replaced = expected
            message = "已切换版本，原记录保留为副本。"
        } catch FilmError.conflict {
            message = "记录已更改，请重新打开档案核对。"
        } catch { message = "未能切换版本，原记录保留。" }
    }
}

private struct FilmEventDetail: View {
    let entries: [LibraryEntry]
    let event: WatchEvent
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(entries.first { $0.id == event.target.work }?.item.title ?? "未匹配作品").font(.headline)
            if let episode = event.target.episode {
                Text("单集标识 " + String(episode.uuidString.prefix(8))).font(.caption)
            }
            Text(event.source.provider.rawValue + " · " + String(event.source.connection.uuidString.prefix(8)))
                .font(.caption).foregroundStyle(.secondary)
            Text(event.watchedAt?.formatted(date: .abbreviated, time: .standard) ?? "日期未知").foregroundStyle(.secondary)
            Text(event.observedSeconds.map { "\($0) 秒" } ?? "观看时长未知").font(.caption)
            if let diary = event.diary { Text(diary).textSelection(.enabled) }
        }
    }
}
#endif
