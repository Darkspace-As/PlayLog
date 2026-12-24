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
    @State private var confirm = false
    @State private var message: String?
    var body: some View {
        List {
            Section("独立数据库") {
                Button { Task { await prepare() } } label: { Label("创建并导出备份",systemImage:"externaldrive.badge.plus") }
                    .disabled(model.busy || !model.ready || exporting)
                Text("备份包含私人影视档案、片库、观看历史及评价。请保存到可信位置。访问令牌不包含在数据库中。").font(.caption).foregroundStyle(.secondary)
            }
            Section("恢复到空档案") {
                Button("选择并检查备份") { inspecting = true }
                    .disabled(model.busy || exporting || staging)
                if staging { ProgressView("检查档案…") }
                if let plan {
                    LabeledContent("片库", value: "\(plan.inspection.libraryRows) 部")
                    LabeledContent("观看历史", value: "\(plan.inspection.eventRows) 条")
                    if model.entries.isEmpty && model.events.isEmpty {
                        Button("恢复此档案") { confirm = true }.disabled(model.busy || !model.ready)
                    } else { Text("本机已有影视记录，无法覆盖。").foregroundStyle(.secondary) }
                    Button("取消选择", role: .cancel) { self.plan = nil; message = nil }.disabled(model.busy)
                }
            }
            if let message { Section("结果") { Text(message) } }
        }.filmSurface().navigationTitle("数据库备份").toolbar(.hidden,for:.tabBar)
            .fileImporter(isPresented:$inspecting,allowedContentTypes:[.data]) { result in
                plan = nil
                message = nil
                guard let url = try? result.get() else { return }
                staging = true
                let profile = model.profile
                Task {
                    defer { staging = false }
                    do {
                        let (candidate, wrapped) = try await Task.detached(priority: .userInitiated) {
                            try FilmBackupFile.read(url, profile: profile)
                        }.value
                        plan = candidate
                        message = wrapped ? "校验和与档案检查通过。" : "旧版 SQLite 档案检查通过，无附带校验和。"
                    } catch {
                        model.log(.restoreFailed)
                        message = "文件损坏、档案不匹配或版本不受支持。"
                    }
                }
            }
            .confirmationDialog("将所选备份恢复到空白影视档案？", isPresented: $confirm, titleVisibility: .visible) {
                Button("确认恢复") {
                    guard let plan else { return }
                    Task {
                        do {
                            try await model.restore(plan)
                            self.plan = nil
                            message = "档案已恢复。"
                        } catch { message = "无法恢复，请确认本机影视档案为空。原数据保留。" }
                    }
                }
            }
            .fileExporter(isPresented:$exporting,document:document,contentType:.data,defaultFilename:"FilmLog-backup.filmlog") { result in
                document = nil
                switch result {
                case .success: model.log(.backupSaved); message = "备份已导出。"
                case .failure: model.log(.backupFailed); message = "导出未完成，请重试。"
                }
            }
    }
    private func prepare() async {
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
#endif
