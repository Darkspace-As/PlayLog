#if os(iOS)
import SwiftUI
import BookLogCore

struct CatalogSearchPage: View {
    let save: @MainActor (CatalogEdition) async throws -> Void
    @Environment(\.scenePhase) private var phase
    @State private var query = ""
    @State private var field: CatalogField = .title
    @State private var results = [CatalogEdition]()
    @State private var requested = false
    @State private var requestID = UUID()
    @State private var task: Task<Void, Never>?
    @State private var failure: String?
    @State private var selection: CatalogEdition?
    @State private var added = Set<String>()

    var body: some View {
        List {
            Section {
                Picker("查询类型", selection: $field) {
                    Text("书名").tag(CatalogField.title)
                    Text("ISBN").tag(CatalogField.isbn)
                }.pickerStyle(.segmented)
                TextField(field == .title ? "输入书名" : "10 或 13 位 ISBN", text: $query)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                if task != nil {
                    HStack { ProgressView(); Spacer(); Button("停止") { reset() } }
                } else {
                    Button("查询 Open Library") { search() }
                        .disabled(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || phase != .active)
                }
            } footer: {
                Text("点击查询后仅发送此处输入的书名或 ISBN。")
            }
            if let failure { Text(failure).foregroundStyle(.secondary) }
            else if requested && results.isEmpty && task == nil {
                ContentUnavailableView("没有匹配的版本", systemImage: "book.closed",
                    description: Text("尝试其他书名或改用 ISBN。"))
            } else if !results.isEmpty {
                Section("Open Library") {
                    ForEach(results) { item in
                        Button { selection = item } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(item.editionTitle ?? item.title).font(.headline).foregroundStyle(.primary)
                                Text(item.author ?? "作者未知").foregroundStyle(.secondary)
                                Text(item.publisher ?? "出版社未知").font(.caption).foregroundStyle(.secondary)
                                if let isbn = item.isbn { Text("ISBN \(isbn)").font(.caption.monospacedDigit()) }
                                if added.contains(item.id) { Label("已加入书架", systemImage: "checkmark") }
                            }.padding(.vertical, 4)
                        }.disabled(added.contains(item.id))
                    }
                }
            }
        }
        .navigationTitle("在线查找书籍")
        .onChange(of: query) { _, _ in reset() }
        .onChange(of: field) { _, _ in reset() }
        .onChange(of: phase) { _, next in if next != .active && task != nil { reset() } }
        .onDisappear { if task != nil { reset() } }
        .sheet(item: $selection) { item in
            NavigationStack {
                CatalogPreview(item: item) {
                    try await save(item)
                    added.insert(item.id)
                }
            }
        }
    }

    private func reset() {
        requestID = UUID()
        task?.cancel()
        task = nil
        requested = false
        results = []
        failure = nil
    }

    @MainActor private func search() {
        guard task == nil, phase == .active else { return }
        reset()
        let token = requestID, text = query, selected = field
        requested = true
        task = Task { @MainActor in
            defer { if token == requestID { task = nil } }
            do {
                let items = try await OpenLibrarySearch.shared.search(field: selected, text: text)
                guard token == requestID, !Task.isCancelled else { return }
                results = items
            } catch {
                guard token == requestID, !Task.isCancelled else { return }
                switch error as? CatalogError {
                case .invalidQuery: failure = "请检查书名长度或 ISBN 校验位。"
                case .rateLimited: failure = "查询太频繁，请稍后再试。"
                default: failure = "暂时无法查询。可返回书架手动添加，或从 EPUB 读取资料。"
                }
            }
        }
    }
}

private struct CatalogPreview: View {
    let item: CatalogEdition
    let confirm: @MainActor () async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var saving = false
    @State private var errorText: String?

    var body: some View {
        Form {
            Section("作品") {
                LabeledContent("书名", value: item.title)
                LabeledContent("作者", value: item.author ?? "未知")
            }
            Section("版本") {
                LabeledContent("版本名", value: item.editionTitle ?? "未知")
                LabeledContent("出版社", value: item.publisher ?? "未知")
                LabeledContent("ISBN", value: item.isbn ?? "未知")
                LabeledContent("Open Library", value: item.id)
            }
            if let errorText { Text(errorText).foregroundStyle(.secondary) }
            Button("确认添加作品与版本") { Task { await add() } }
                .disabled(saving)
        }
        .navigationTitle("核对资料").navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(saving) } }
        .interactiveDismissDisabled(saving)
    }

    @MainActor private func add() async {
        guard !saving else { return }
        saving = true
        defer { saving = false }
        do { try await confirm(); dismiss() }
        catch CatalogError.duplicate { errorText = "该版本已在书架中，已有记录未改动。" }
        catch { errorText = "未能添加，请稍后重试。" }
    }
}
#endif
