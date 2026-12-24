#if os(iOS)
import SwiftUI
import FilmLogCore

@MainActor struct PersonalNotePage: View {
    @ObservedObject var model: LibraryModel
    let entry: LibraryEntry
    @State private var draft = PersonalArchive()
    @State private var rating = 0
    @State private var review = ""
    @State private var tags = ""
    @State private var loaded = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Form {
            Section("个人评分") {
                Picker("评分",selection:$rating) {
                    Text("未评分").tag(0)
                    ForEach(1...10,id:\.self) { Text("\($0) / 10").tag($0) }
                }
            }
            Section("影评") { TextEditor(text:$review).frame(minHeight:160) }
            Section("标签") { TextField("以逗号分隔",text:$tags) }
            Section("片单") {
                ForEach(draft.collections) { collection in
                    Toggle(collection.name,isOn:Binding(get:{ draft.collections.first(where:{$0.id == collection.id})?.works.contains(entry.id) ?? false },set:{ value in
                        guard let index = draft.collections.firstIndex(where:{$0.id == collection.id}) else { return }
                        draft.collections[index].works.removeAll { $0 == entry.id }
                        if value { draft.collections[index].works.append(entry.id) }
                    }))
                }
            }
        }.navigationTitle("个人档案").toolbar(.hidden,for:.tabBar)
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("保存") { Task { await save() } }.disabled(!loaded || model.busy) } }
            .onAppear { if !loaded { draft = model.personal; let note = draft.notes[entry.id] ?? PersonalNote(); rating = note.rating ?? 0; review = note.review; tags = note.tags.joined(separator:", "); loaded = true } }
    }
    private func save() async {
        var seen = Set<String>()
        let values = tags.replacingOccurrences(of:"，",with:",").split(separator:",").map { $0.trimmingCharacters(in:.whitespacesAndNewlines) }.filter { !$0.isEmpty && seen.insert($0).inserted }
        draft.notes[entry.id] = PersonalNote(rating:rating == 0 ? nil : rating,review:review,tags:values,favorite:draft.notes[entry.id]?.favorite)
        if await model.savePersonal(draft) { dismiss() }
    }
}

@MainActor struct PersonalCollectionsPage: View {
    @ObservedObject var model: LibraryModel
    @State private var showCreate = false
    @State private var name = ""
    var body: some View {
        List {
            NavigationLink("智能筛选") { SmartCollectionsPage(model:model) }
            if model.personal.collections.isEmpty { ContentUnavailableView("暂无自定义片单",systemImage:"rectangle.stack") }
            ForEach(model.personal.collections) { collection in
                NavigationLink { PersonalCollectionDetail(model:model,id:collection.id) } label:{
                    HStack { Label(collection.name,systemImage:"rectangle.stack"); Spacer(); Text("\(collection.works.count) 部").foregroundStyle(.secondary) }
                }
            }
        }.filmSurface().navigationTitle("自定义片单").toolbar(.hidden,for:.tabBar)
            .toolbar { ToolbarItem(placement:.topBarTrailing) { Button { name = ""; showCreate = true } label:{ Image(systemName:"plus") }.disabled(model.busy || !model.ready) } }
            .alert("新建片单",isPresented:$showCreate) {
                TextField("名称",text:$name)
                Button("取消",role:.cancel) {}
                Button("创建") { Task { var draft = model.personal; draft.collections.append(FilmCollection(name:name.trimmingCharacters(in:.whitespacesAndNewlines))); _ = await model.savePersonal(draft) } }
            }
    }
}
@MainActor private struct PersonalCollectionDetail: View {
    @ObservedObject var model: LibraryModel
    let id: UUID
    @State private var edit = false
    @State private var draft = PersonalArchive()
    var body: some View {
        List {
            if let collection = model.personal.collections.first(where:{$0.id == id}) {
                ForEach(collection.works,id:\.self) { work in
                    if let entry = model.entries.first(where:{$0.id == work}) {
                        NavigationLink { WorkPage(model:model,item:entry.item) } label:{ HStack { FilmPoster(item:entry.item).frame(width:48,height:72); Text(entry.item.title) } }
                    }
                }
            }
        }.filmSurface().navigationTitle(model.personal.collections.first(where:{$0.id == id})?.name ?? "片单").toolbar(.hidden,for:.tabBar)
            .toolbar { ToolbarItem(placement:.topBarTrailing) { Button("编辑") { draft = model.personal; edit = true }.disabled(model.busy) } }
            .sheet(isPresented:$edit) {
                NavigationStack {
                    List {
                        if let index = draft.collections.firstIndex(where:{$0.id == id}) {
                            TextField("片单名称",text:$draft.collections[index].name)
                            ForEach(model.entries) { entry in
                                Toggle(entry.item.title,isOn:Binding(get:{draft.collections[index].works.contains(entry.id)},set:{value in draft.collections[index].works.removeAll{$0 == entry.id}; if value { draft.collections[index].works.append(entry.id) } }))
                            }
                        }
                    }.navigationTitle("编辑片单").toolbar {
                        ToolbarItem(placement:.cancellationAction) { Button("取消") { edit = false } }
                        ToolbarItem(placement:.confirmationAction) { Button("保存") { Task { if await model.savePersonal(draft) { edit = false } } }.disabled(model.busy) }
                    }
                }
            }
    }
}
#endif
