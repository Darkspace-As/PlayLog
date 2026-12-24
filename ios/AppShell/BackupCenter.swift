import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

private struct ExportFile: FileDocument {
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

struct BackupCenter: View {
    let modules: [ModuleDescriptor]
    let preferences: ShellPreferences
    let open: (ModuleID) -> Void
    @State private var importing = false
    @State private var unpacking = false
    @State private var export: ExportFile?
    @State private var filename = ""
    @State private var exporting = false
    @State private var selection = BackupSet()
    @State private var feedback: String?
    @State private var busy = false

    var body: some View {
        List {
            Section {
                Button("选择各应用已导出的文件") { choose(false) }
                Button("检查并拆分组合备份") { choose(true) }
                if busy { ProgressView("正在校验文件") }
                if let feedback { Text(feedback).foregroundStyle(.secondary) }
            } footer: {
                Text("支持游戏互传 JSON、书籍便携备份、影视新版备份，每种一份，合计最多 64 MB。文件含私人记录且未加密。仅选择你信任的导出文件。")
            }
            if !selection.items.isEmpty {
                Section {
                    ForEach(selection.items) { item in
                        Button {
                            offer(item.bytes, as: item.filename)
                        } label: {
                            VStack(alignment: .leading) {
                                Text("导出 \(item.filename)")
                                Text(ByteCountFormatter.string(fromByteCount: Int64(item.bytes.count), countStyle: .file))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button("保存组合备份") { pack() }
                    Button("清除本次选择", role: .cancel) { selection = BackupSet(); feedback = nil }
                } header: { Text("已选文件") } footer: {
                    Text("校验和只检查文件完整性。恢复时请在对应应用中选择拆出的文件，预览后确认。单独的 PC 档案与周目仍需独立备份。")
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
                }
            }
        }
        .disabled(busy)
        .navigationTitle("备份与恢复").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data], allowsMultipleSelection: !unpacking) { result in
            guard let urls = try? result.get() else { return }
            load(urls, split: unpacking)
        }
        .fileExporter(isPresented: $exporting, document: export,
                      contentType: filename.hasSuffix(".json") ? .json : .data, defaultFilename: filename) { result in
            export = nil
            switch result {
            case .success: feedback = "文件已导出。"
            case .failure: feedback = "导出未完成，请重试。"
            }
        }
    }

    private func choose(_ split: Bool) {
        feedback = nil
        unpacking = split
        importing = true
    }

    private func load(_ urls: [URL], split: Bool) {
        busy = true
        selection = BackupSet()
        Task {
            defer { busy = false }
            do {
                selection = try await Task.detached(priority: .userInitiated) {
                    guard (1...3).contains(urls.count), !split || urls.count == 1 else { throw BackupSet.Invalid.format }
                    var result = BackupSet()
                    for url in urls {
                        let scope = url.startAccessingSecurityScopedResource()
                        defer { if scope { url.stopAccessingSecurityScopedResource() } }
                        let attrs = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
                        guard attrs.isRegularFile == true, attrs.isSymbolicLink != true, let size = attrs.fileSize,
                              (1...BackupSet.limit + 8192).contains(size) else { throw BackupSet.Invalid.size }
                        let handle = try FileHandle(forReadingFrom: url)
                        defer { try? handle.close() }
                        guard let data = try handle.read(upToCount: size + 1), data.count == size else { throw BackupSet.Invalid.size }
                        if split { return try BackupSet.inspect(data, digest: Self.digest) }
                        try result.append(data, digest: Self.digest)
                    }
                    return result
                }.value
                feedback = split ? "组合备份校验通过。尚未写入任何应用。" : "已识别所选文件，恢复时还需由各应用核验。"
            } catch { feedback = "文件重复、超出上限、已损坏或格式不支持。未写入任何应用。" }
        }
    }

    nonisolated private static func digest(_ bytes: Data) -> Data { Data(SHA256.hash(data: bytes)) }

    private func pack() {
        let snapshot = selection
        busy = true
        Task {
            defer { busy = false }
            do {
                let bytes = try await Task.detached(priority: .userInitiated) {
                    try snapshot.encode(digest: Self.digest)
                }.value
                offer(bytes, as: "PlayLog.playlogset")
            } catch { feedback = "未能生成组合备份。" }
        }
    }

    private func offer(_ data: Data, as name: String) {
        filename = name
        export = ExportFile(data)
        exporting = true
    }
}
