import SwiftUI

struct EntryEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var entry: Session
    let library: [Session]
    let submit: (Session) async throws -> Void
    var canDelete = false
    @State private var manual = false
    @State private var saving = false
    @State private var deleting = false
    @State private var failure = ""
    @State private var conflict = false
    private enum TimeField:String,Identifiable {case start="开始",end="结束";var id:String{rawValue}}
    @State private var timeField:TimeField?
    @State private var draftTime=Date.now

    private func timeRow(_ field:TimeField,_ value:Int)->some View {
        Button {
            draftTime=Date(timeIntervalSince1970:Double(value))
            timeField=field
        } label:{
            LabeledContent(field.rawValue) {
                HStack(spacing:6) {
                    Text(Date(timeIntervalSince1970:Double(value)).formatted(date:.abbreviated,time:.shortened))
                    Image(systemName:"chevron.right").font(.caption)
                }.foregroundStyle(.secondary)
            }
        }.buttonStyle(.plain).accessibilityIdentifier(field == .start ? "record.start":"record.end")
    }
    private let platforms = ["Epic","GOG","Amazon Games","Steam","Xbox","PSN","Switch","本地"]

    private func date(_ field: WritableKeyPath<Session, Int>) -> Binding<Date> {
        Binding(get: { Date(timeIntervalSince1970: Double(entry[keyPath:field])) },
                set: { entry[keyPath:field] = Int($0.timeIntervalSince1970) })
    }
    private func text(_ field: WritableKeyPath<Session, String?>) -> Binding<String> {
        Binding(get: { entry[keyPath:field] ?? "" }, set: { entry[keyPath:field] = $0 })
    }
    @ViewBuilder private var manualFields: some View {
        TextField("游戏名称", text:Binding(get:{entry.title},set:{ value in
            entry.editGame(title:value,platform:entry.platform)
        })).accessibilityIdentifier("record.title")
        HStack {
            TextField("平台", text:Binding(get:{entry.platform},set:{ value in
                entry.editGame(title:entry.title,platform:value)
            }))
            Menu("选择") {
                ForEach(platforms,id:\.self) { name in
                    Button(name) { entry.editGame(title:entry.title,platform:name) }
                }
            }
        }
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
                    if !library.isEmpty {
                        NavigationLink {
                            RecordingPicker(rows:library) { choice in
                                choice.apply(to:&entry)
                                manual = false
                            }
                        } label: {
                            if entry.title.isEmpty {
                                Label("从游戏库选择或搜索",systemImage:"magnifyingglass")
                                    .foregroundStyle(Color.accentColor)
                            } else {
                                RecordingLabel(row:entry)
                            }
                        }.accessibilityIdentifier("record.library")
                        DisclosureGroup("手动输入",isExpanded:$manual) { manualFields }
                    } else {
                        manualFields
                    }
                    Picker("进度",selection:text(\.status)) {
                        Text("未设置").tag("")
                        ForEach(["在玩","通关","搁置","未玩"],id:\.self) { Text($0).tag($0) }
                    }
                }
                Section {
                    timeRow(.start,entry.start)
                    timeRow(.end,entry.end)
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
                    Button("保存") { save() }.disabled(invalid || conflict).accessibilityIdentifier("record.save")
                }
            }
            .sheet(item:$timeField) { field in
                NavigationStack {
                    Form {
                        DatePicker("日期",selection:$draftTime,in:...Date.now,displayedComponents:.date)
                            .datePickerStyle(.graphical)
                        DatePicker("时间",selection:$draftTime,in:...Date.now,displayedComponents:.hourAndMinute)
                            .datePickerStyle(.compact)
                    }.navigationTitle(field.rawValue+"时间").navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement:.cancellationAction){Button("取消"){timeField=nil}}
                        ToolbarItem(placement:.confirmationAction){Button("确定"){
                            let seconds=Int(draftTime.timeIntervalSince1970)
                            if field == .start {entry.start=seconds} else {entry.end=seconds}
                            timeField=nil
                        }}
                    }
                }.presentationDetents([.large]).presentationDragIndicator(.visible)
            }
            .disabled(saving)
            .confirmationDialog("确认删除这条游玩记录？",isPresented:$deleting,titleVisibility:.visible) {
                Button("删除",role:.destructive) { save(delete:true) }
            }
        }.interactiveDismissDisabled(saving)
    }
}

private struct RecordingLabel: View {
    let row: Session
    var body: some View {
        HStack(spacing:12) {
            GameCover(title:row.title,source:row.cover ?? "",steam:row.platform == "Steam" ? Int(row.appId ?? "") : nil)
                .frame(width:68,height:42).clipShape(.rect(cornerRadius:6))
            VStack(alignment:.leading,spacing:4) {
                Text(row.title).font(.headline).lineLimit(2)
                let details = [row.platform,row.account ?? "",row.appId ?? ""].filter { !$0.isEmpty }
                Text(details.joined(separator:" · ")).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
        }
    }
}

private struct RecordingPicker: View {
    @Environment(\.dismiss) private var dismiss
    let rows: [Session]
    let select: (RecordingChoice) -> Void
    @State private var catalog: [RecordingChoice]?
    @State private var search = ""

    var body: some View {
        List {
            if let catalog {
                let query = search.trimmingCharacters(in:.whitespacesAndNewlines)
                let alias = StoreSearch.term(query)
                let matches = catalog.filter {
                    query.isEmpty || $0.keywords.localizedCaseInsensitiveContains(query) ||
                    (alias != query && $0.game.title.localizedCaseInsensitiveContains(alias))
                }
                if matches.isEmpty {
                    ContentUnavailableView("没有匹配的游戏",systemImage:"magnifyingglass",
                        description:Text("换个关键词，或返回记录页手动输入。"))
                }
                ForEach(matches) { choice in
                    Button {
                        select(choice)
                        dismiss()
                    } label: {
                        RecordingLabel(row:choice.game).frame(maxWidth:.infinity,alignment:.leading).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityIdentifier("record.choice")
                }
            } else { ProgressView("正在整理游戏库") }
        }
        .searchable(text:$search,prompt:"游戏名、平台、账号或商品 ID")
        .navigationTitle("选择游戏").navigationBarTitleDisplayMode(.inline)
        .task(id:rows) {
            let snapshot = rows
            let choices = await Task.detached(priority:.userInitiated) { RecordingChoice.catalog(snapshot) }.value
            guard !Task.isCancelled else { return }
            catalog = choices
        }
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
