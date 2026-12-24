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
    @State private var operation: Task<Void, Never>?
    private var busy: Bool { operation != nil }

    nonisolated static func verifyTransfer(_ bytes: Data) throws {
        let packet = try MobileTransfer.decode(bytes)
        guard packet.personal.format == "playlog-personal", packet.personal.version == 1,
              try packet.encode() == bytes else { throw BackupSet.Invalid.game }
    }

    nonisolated private static var checks: BackupSet.Checks {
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
                }.disabled(selection.items.count == 3).accessibilityIdentifier("shell.backup.split")
                if busy { ProgressView("正在处理文件") }
                if let feedback { Text(feedback).foregroundStyle(.secondary) }
            } footer: {
                Text("支持游戏原始互传 JSON、书籍便携备份、影视新版备份，每种一份，合计最多 64 MB。文件含私人记录且未加密。仅选择你信任的导出文件。")
            }
            if !selection.items.isEmpty {
                Section {
                    ForEach(selection.items) { item in
                        Button {
                            offer(item.bytes, as: item.filename)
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
                        .swipeActions {
                            Button("移除", role: .destructive) {
                                selection.remove(item.id)
                                feedback = nil
                            }
                        }
                    }
                    Button("保存组合备份") { pack() }
                    Button("清除本次选择", role: .cancel) { selection = BackupSet(); feedback = nil }
                } header: {
                    Text("已选 \(selection.items.count) 份 · \(ByteCountFormatter.string(fromByteCount: Int64(selection.byteCount), countStyle: .file))")
                } footer: {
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
                        .accessibilityIdentifier("shell.backup.open." + module.id.rawValue)
                }
            }
        }
        .disabled(busy)
        .onDisappear { operation?.cancel(); operation = nil }
        .navigationTitle("备份与恢复").navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data], allowsMultipleSelection: !unpacking) { result in
            guard let urls = try? result.get() else {
                feedback = "未能打开所选文件。已有选择保持不变。"
                return
            }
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
        let snapshot = selection
        operation = Task { @MainActor in
            defer { if !Task.isCancelled { operation = nil } }
            let job = Task.detached(priority: .userInitiated) {
                try snapshot.adding(urls, split: split, checks: Self.checks) { url, maximum in
                    let scope = url.startAccessingSecurityScopedResource()
                    defer { if scope { url.stopAccessingSecurityScopedResource() } }
                    return try BackupSet.readFile(url, maximum: maximum)
                }
            }
            do {
                let updated = try await withTaskCancellationHandler {
                    try await job.value
                } onCancel: { job.cancel() }
                try Task.checkCancellation()
                selection = updated
                feedback = split ? "组合备份已拆分。尚未写入任何应用。" : "文件已添加。恢复时请在对应应用中确认。"
            } catch {
                guard !Task.isCancelled else { return }
                let reason: String
                switch error as? BackupSet.Invalid {
                case .duplicate: reason = "同一应用只能保留一份，请先左滑移除旧选择。"
                case .size: reason = "文件大小异常或超出剩余容量。"
                case .checksum: reason = "文件校验失败，请重新导出。"
                case .book: reason = "书籍备份损坏或不兼容，请在 BookLog 中检查。"
                case .film: reason = "影视快照不兼容或已损坏。"
                case .game: reason = "请选择游戏应用直接导出的跨设备文件。"
                case .format: reason = "不支持此文件格式或文件数量。"
                case nil: reason = "文件读取失败，请检查文件与可用空间。"
                }
                feedback = snapshot.items.isEmpty ? reason : reason + "已有选择保持不变。"
            }
        }
    }

    nonisolated private static func digest(_ bytes: Data) -> Data { Data(SHA256.hash(data: bytes)) }

    private func pack() {
        let snapshot = selection
        operation = Task { @MainActor in
            defer { if !Task.isCancelled { operation = nil } }
            do {
                let bytes = try await Task.detached(priority: .userInitiated) {
                    try snapshot.encode(digest: Self.digest)
                }.value
                try Task.checkCancellation()
                offer(bytes, as: "PlayLog.playlogset")
            } catch { if !Task.isCancelled { feedback = "未能生成组合备份。" } }
        }
    }

    private func offer(_ data: Data, as name: String) {
        filename = name
        export = ExportFile(data)
        exporting = true
    }
}
