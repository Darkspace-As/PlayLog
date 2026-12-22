import SwiftUI

struct EntryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var entry: Session
    let submit: (Session) async throws -> Void
    var canDelete = false
    @State private var saving = false
    @State private var deleting = false
    @State private var failure = ""
    @State private var conflict = false
    private let platforms = ["Epic","GOG","Amazon Games","Steam","Xbox","PSN","Switch","本地"]

    private func date(_ field: WritableKeyPath<Session, Int>) -> Binding<Date> {
        Binding(get: { Date(timeIntervalSince1970: Double(entry[keyPath:field])) },
                set: { entry[keyPath:field] = Int($0.timeIntervalSince1970) })
    }
    private func text(_ field: WritableKeyPath<Session, String?>) -> Binding<String> {
        Binding(get: { entry[keyPath:field] ?? "" }, set: { entry[keyPath:field] = $0 })
    }
    var invalid: Bool {
        [entry.title,entry.device,entry.platform].contains { $0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
        || entry.end < entry.start || entry.end > Int(Date.now.timeIntervalSince1970)
    }
    func save(delete: Bool = false, copy: Bool = false) {
        var value = entry
        if copy { value.id = UUID().uuidString; value.rev = 0 }
        value.deleted = delete
        saving = true
        Task { @MainActor in
            defer { saving = false }
            do { try await submit(value); dismiss() }
            catch SyncProblem.conflict {
                conflict = true
                failure = "其他设备已修改这条记录。可另存副本，或取消后查看最新版本。"
            } catch { failure = error.localizedDescription }
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("游戏") {
                    TextField("游戏名称",text:$entry.title)
                    HStack {
                        TextField("平台",text:$entry.platform)
                        Menu("选择") {
                            ForEach(platforms,id:\.self) { name in
                                Button(name) { entry.platform = name }
                            }
                        }
                    }
                    Picker("进度",selection:text(\.status)) {
                        Text("未设置").tag("")
                        ForEach(["在玩","通关","搁置","未玩"],id:\.self) { Text($0).tag($0) }
                    }
                }
                Section {
                    DatePicker("开始",selection:date(\.start),in:...Date.now)
                    DatePicker("结束",selection:date(\.end),in:...Date.now)
                    if entry.end < entry.start {
                        Text("结束时间不能早于开始时间").foregroundStyle(.red)
                    } else { LabeledContent("本次时长",value:duration([entry])) }
                }
                Section("足迹") {
                    TextField("解锁成就",text:text(\.achievement))
                    TextField("游玩笔记",text:text(\.note),axis:.vertical).lineLimit(3...8)
                    DisclosureGroup("更多选项") {
                    TextField("账号别名",text:text(\.account))
                    TextField("设备",text:$entry.device)
                    TextField("封面 https://",text:text(\.cover)).keyboardType(.URL).textInputAutocapitalization(.never)
                    }
                }
                if !failure.isEmpty { Text(failure).foregroundStyle(.red) }
                if conflict {
                    Button("另存副本") { save(copy:true) }.disabled(invalid)
                } else if entry.rev > 0 || canDelete {
                    Button("删除这条记录",role:.destructive) { deleting = true }
                }
            }
            .navigationTitle(entry.rev == 0 ? "记录游玩" : "编辑足迹")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) {
                    Button("保存") { save() }.disabled(invalid || conflict)
                }
            }
            .disabled(saving)
            .onChange(of:entry.title) { _,_ in entry.appId = nil }
            .onChange(of:entry.platform) { _,_ in entry.appId = nil }
            .confirmationDialog("确认删除这条游玩记录？",isPresented:$deleting,titleVisibility:.visible) {
                Button("删除",role:.destructive) { save(delete:true) }
            }
        }.interactiveDismissDisabled(saving)
    }
}

enum SyncProblem: LocalizedError, Equatable {
    case conflict, rejected, archiveChanged, historyChanged
    var errorDescription: String? {
        switch self {
        case .conflict: return "版本冲突"
        case .archiveChanged: return "服务器档案已变化，原记录保留"
        case .historyChanged: return "服务器历史已回退或不同，原记录保留"
        case .rejected: return "保存失败，请检查连接、密钥和字段长度。"
        }
    }
}
