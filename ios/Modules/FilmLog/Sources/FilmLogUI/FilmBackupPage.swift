#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import FilmLogCore
import CryptoKit

private enum FilmBackupFile {
    // SHA-256 detects accidental corruption, not authenticity. Original v4/v5
    // SQLite snapshots can still be restored after the same validation.
    static let magic = Data("FilmLog/1\n".utf8)
    static func wrap(_ data: Data) -> Data {
        magic + Data(SHA256.hash(data: data)) + data
    }
    static func read(_ url: URL, profile: UUID) throws -> (FilmRestorePlan, Bool) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let maximum = 64_000_000 + magic.count + 32
        guard let data = try handle.read(upToCount: maximum + 1), data.count <= maximum else { throw FilmError.invalid }
        let wrapped = data.starts(with: magic)
        let bytes: Data
        if wrapped {
            let body = data.dropFirst(magic.count)
            bytes = Data(body.dropFirst(32))
            guard Data(body.prefix(32)) == Data(SHA256.hash(data: bytes)) else { throw FilmError.invalid }
        } else { bytes = data }
        return (try FilmRestorePlan(bytes: bytes, profile: profile), wrapped)
    }
}

private struct FilmBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    var bytes: Data
    init(bytes: Data) { self.bytes = bytes }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw FilmError.invalid }
        bytes = data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents:bytes)
    }
}
@MainActor struct FilmBackupPage: View {
    @ObservedObject var model: LibraryModel
    @State private var document: FilmBackupDocument?
    @State private var exporting = false
    @State private var inspecting = false
    @State private var staging = false
    @State private var plan: FilmRestorePlan?
    @State private var merge: FilmMergePreview?
    @State private var confirm = false
    @State private var message: String?

    private var busy: Bool { model.busy || staging || exporting || inspecting }
    var body: some View {
        List {
            Section {
                Button { Task { await prepare() } } label: { Label("创建并导出备份", systemImage: "externaldrive.badge.plus") }
                    .disabled(busy || !model.ready)
                    .accessibilityIdentifier("film.backup.export")
            } footer: {
                Text("备份含私人影视记录，未加密，不含访问令牌。请保存在可信位置。")
            }
            Section("从文件恢复") {
                Button("选择并检查备份") { inspecting = true }.disabled(busy || !model.ready)
                    .accessibilityIdentifier("film.backup.inspect")
                if staging { ProgressView("正在处理档案…") }
                if let plan {
                    LabeledContent("备份片库", value: "\(plan.inspection.libraryRows) 部")
                    LabeledContent("备份历史", value: "\(plan.inspection.eventRows) 条")
                    if let merge {
                        NavigationLink("查看合并明细") { MergeDetails(preview: merge, entries: model.entries) }
                        if merge.hasChanges {
                            Button("合并到本机") { confirm = true }
                                .disabled(busy || !model.ready)
                                .accessibilityIdentifier("film.backup.confirmMerge")
                        } else { Text("没有可安全添加的内容。").foregroundStyle(.secondary) }
                    } else {
                        Button("恢复到空档案") { confirm = true }.disabled(busy || !model.ready)
                    }
                    Button("取消选择", role: .cancel) { clear() }.disabled(busy)
                }
            }
            if let message { Section("结果") { Text(message) } }
        }.filmSurface().navigationTitle("备份与恢复").toolbar(.hidden, for: .tabBar)
            .fileImporter(isPresented: $inspecting, allowedContentTypes: [.data]) { result in
                clear()
                guard let url = try? result.get() else { return }
                Task { await inspect(url) }
            }
            .confirmationDialog(merge == nil ? "将备份恢复到空档案？" : "确认只添加预览中的内容？",
                                isPresented: $confirm, titleVisibility: .visible) {
                Button(merge == nil ? "确认恢复" : "确认合并") {
                    guard let plan else { return }
                    let preview = merge
                    Task { await apply(plan, preview: preview) }
                }
                Button("取消", role: .cancel) {}
            } message: {
                if let merge {
                    Text("新增 \(merge.works.count) 部作品、\(merge.events.count) 条历史，另存 \(merge.conflicts.count) 条冲突。保留本机版本。未合并的项目仍在来源文件中。")
                } else {
                    Text("确认这是你本人的备份。恢复会清除此档案的本机 Trakt 续读位置，保留备份中的观看历史。")
                }
            }
            .fileExporter(isPresented: $exporting, document: document, contentType: .data,
                          defaultFilename: "FilmLog-backup.filmlog") { result in
                document = nil
                switch result {
                case .success: model.log(.backupSaved); message = "备份已导出。"
                case .failure: model.log(.backupFailed); message = "导出未完成，请重试。"
                }
            }
    }
    private func clear() {
        plan = nil
        merge = nil
        message = nil
    }
    private func inspect(_ url: URL) async {
        guard !staging else { return }
        staging = true
        defer { staging = false }
        let profile = model.profile
        do {
            let (candidate, wrapped) = try await Task.detached(priority: .userInitiated) {
                try FilmBackupFile.read(url, profile: profile)
            }.value
            // Select the path from the live store and freeze it before showing
            // a confirmation. Neither path may silently fall back to the other.
            if try await model.hasArchiveData() {
                merge = try await model.previewMerge(candidate)
            }
            plan = candidate
            message = wrapped ? "校验和与档案检查通过。" : "旧版 SQLite 档案检查通过，无附带校验和。"
        } catch {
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
        } catch FilmError.conflict {
            message = "档案已变化，未执行导入。请重新选择文件并核对预览。"
        } catch { message = "导入失败，原数据保留。请重新检查备份。" }
    }
    private func prepare() async {
        guard !staging else { return }
        staging = true
        defer { staging = false }
        message = nil
        do {
            let url = try await model.makeBackup()
            defer { try? FileManager.default.removeItem(at:url) }
            let size = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? Int.max
            guard size <= 64_000_000 else { message = "备份超过当前64 MB导出限制。"; return }
            document = try await Task.detached(priority: .userInitiated) {
                FilmBackupDocument(bytes: FilmBackupFile.wrap(try Data(contentsOf: url)))
            }.value
            exporting = true
        } catch { model.log(.backupFailed); message = "无法创建备份，原数据库未被替换。" }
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
            Text(event.watchedAt?.formatted() ?? "日期未知").foregroundStyle(.secondary)
            Text(event.observedSeconds.map { "\($0) 秒" } ?? "观看时长未知").font(.caption)
            if let diary = event.diary { Text(diary).textSelection(.enabled) }
        }
    }
}
#endif
