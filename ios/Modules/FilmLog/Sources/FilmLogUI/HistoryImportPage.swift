#if os(iOS)
import SwiftUI
import UniformTypeIdentifiers
import FilmLogCore

@MainActor struct HistoryImportPage: View {
    @ObservedObject var model: LibraryModel
    @AppStorage("FilmLog.fileImportConnection") private var connection = ""
    @State private var selecting = false
    @State private var pending: Data?
    @State private var csv = false
    @State private var message: String?
    var body: some View {
        List {
            Section("FilmLog JSON / CSV") {
                Button("选择历史文件") { selecting = true }.disabled(model.busy)
                if let pending {
                    LabeledContent("文件大小",value:"\(pending.count) 字节")
                    Button("确认导入") { Task { await commit(pending) } }.disabled(model.busy)
                    Button("取消选择",role:.cancel) { self.pending = nil }
                }
                Text("支持 FilmLog JSON 或五列 CSV（externalID,work,episode,watchedAt,observedSeconds），须使用本地作品 UUID 和稳定事件 ID。").font(.caption).foregroundStyle(.secondary)
            }
            if let message { Section("结果") { Text(message) } }
        }.navigationTitle("导入历史").toolbar(.hidden,for:.tabBar)
            .fileImporter(isPresented:$selecting,allowedContentTypes:[.json,.commaSeparatedText]) { result in
                pending = nil; message = nil
                do {
                    let url = try result.get()
                    let access = url.startAccessingSecurityScopedResource()
                    defer { if access { url.stopAccessingSecurityScopedResource() } }
                    let handle = try FileHandle(forReadingFrom:url)
                    defer { try? handle.close() }
                    let data = try handle.read(upToCount:8_000_001) ?? Data()
                    guard data.count <= 8_000_000 else { throw FilmError.invalid }
                    csv = url.pathExtension.lowercased() == "csv"
                    pending = data
                } catch { message = "无法读取文件或文件超过 8 MB。" }
            }
    }
    private func commit(_ data: Data) async {
        // A random AppStorage default isn't written until the first mutation.
        // Keep the same identity across views and restores of the local profile.
        if connection.isEmpty { connection = model.profile.uuidString }
        guard let id = UUID(uuidString:connection) else { message = "导入来源标识无效。"; return }
        do {
            let rows = try await model.importHistory(data,connection:id,csv:csv)
            message = "新增 \(rows.filter{$0 == .inserted}.count) 条，重复 \(rows.filter{$0 == .repeated}.count) 条，冲突 \(rows.filter{$0 == .conflict}.count) 条。"
            pending = nil
        } catch { message = "导入失败：格式、作品身份或存储状态不符合要求。" }
    }
}
#endif
