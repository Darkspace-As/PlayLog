#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import FilmLogCore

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
    @State private var message: String?
    var body: some View {
        List {
            Section("独立数据库") {
                Button { Task { await prepare() } } label: { Label("创建并导出备份",systemImage:"externaldrive.badge.plus") }
                    .disabled(model.busy || !model.ready || exporting)
                Text("备份包含私人影视档案、片库、观看历史及评价。请保存到可信位置。访问令牌不包含在数据库中。").font(.caption).foregroundStyle(.secondary)
            }
            Section("恢复准备") { Button("检查备份文件") { inspecting = true }.disabled(model.busy || exporting); Text("仅检查，不替换现有档案。").font(.caption).foregroundStyle(.secondary) }
            if let message { Section("结果") { Text(message) } }
        }.filmSurface().navigationTitle("数据库备份").toolbar(.hidden,for:.tabBar)
            .fileImporter(isPresented:$inspecting,allowedContentTypes:[.data]) { result in
                do {
                    let url = try result.get()
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let report = try FilmBackupInspector.inspect(url:url)
                    message = "结构检查通过：V\(report.schemaVersion)，\(report.libraryRows) 部片库记录，\(report.eventRows) 条观看事件。未恢复数据。"
                } catch { message = "备份无效或版本不受支持，原数据库未改变。" }
            }
            .fileExporter(isPresented:$exporting,document:document,contentType:.data,defaultFilename:"FilmLog-backup.sqlite") { result in
                document = nil
                switch result {
                case .success: message = "备份已导出。"
                case .failure: message = "导出未完成，请重试。"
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
            document = FilmBackupDocument(bytes:try Data(contentsOf:url))
            exporting = true
        } catch { message = "无法创建备份，原数据库未被替换。" }
    }
}
#endif
