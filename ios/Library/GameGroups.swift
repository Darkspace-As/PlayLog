import SwiftUI

struct GroupMember: Codable, Hashable {
    let platform, appId: String
}

struct GameGroup: Codable, Identifiable, Equatable {
    let id, title: String
    let members: [GroupMember]
}

struct GroupSnapshot: Codable, Equatable {
    var revision = 0
    var groups: [GameGroup] = []
}

// A group is presentation metadata, not a rewritten game or session.
// A stale editor cannot replace a newer revision from another device.
@MainActor final class GameGroupsModel: ObservableObject {
    @Published private(set) var snapshot = GroupSnapshot()
    @Published private(set) var busy = false
    @Published private(set) var error = ""
    private var scope = ""
    private var credential = ""
    private var base: URL?
    private var archive: String?
    private var proof: Archive.Proof?
    private var generation = UUID()
    private var configured = false
    private var cacheKey: String { "playlog.groups."+scope }

    func configure(_ base: URL?,key: String,archive: String? = nil,proof: Archive.Proof? = nil) {
        self.proof = proof
        let scope = base.map { Archive.scope($0.absoluteString,archive ?? "") } ?? "local"
        if configured, self.scope == scope,credential == key { return }
        generation = UUID()
        configured = true
        self.scope = scope
        self.base = base
        self.archive = archive
        credential = key
        busy = false
        error = ""
        snapshot = UserDefaults.standard.data(forKey:cacheKey).flatMap {
            try? JSONDecoder().decode(GroupSnapshot.self,from:$0)
        } ?? GroupSnapshot()
    }

    private func persist(_ value: GroupSnapshot) {
        snapshot = value
        if let data = try? JSONEncoder().encode(value) { UserDefaults.standard.set(data,forKey:cacheKey) }
    }

    func refresh() async {
        guard let base,!busy else { return }
        let id = generation
        busy = true
        defer { if id == generation { busy = false } }
        do {
            var request = URLRequest(url:base.appending(path:"game-groups"),timeoutInterval:15)
            request.setValue("Bearer "+credential,forHTTPHeaderField:"Authorization")
            try Archive.protectVerified(&request,archive,proof)
            let (data,response) = try await URLSession.shared.data(for:request)
            guard id == generation else { return }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
            persist(try JSONDecoder().decode(GroupSnapshot.self,from:data))
            error = ""
        } catch { if id == generation { self.error = "版本暂时无法同步，已保留原有档案。" } }
    }

    func replace(_ groups: [GameGroup],revision: Int) async -> Bool {
        guard !busy,revision == snapshot.revision else {
            error = "版本已更新，请重新选择。"
            return false
        }
        let next = GroupSnapshot(revision:revision,groups:groups)
        guard let base else {
            persist(GroupSnapshot(revision:revision+1,groups:groups))
            error = ""
            return true
        }
        let id = generation
        busy = true
        defer { if id == generation { busy = false } }
        do {
            var request = URLRequest(url:base.appending(path:"game-groups"),timeoutInterval:20)
            request.httpMethod = "POST"
            request.setValue("Bearer "+credential,forHTTPHeaderField:"Authorization")
            try Archive.protectVerified(&request,archive,proof)
            request.setValue("application/json",forHTTPHeaderField:"Content-Type")
            request.httpBody = try JSONEncoder().encode(next)
            let (data,response) = try await URLSession.shared.data(for:request)
            guard id == generation else { return false }
            let status = (response as? HTTPURLResponse)?.statusCode
            guard status == 200 || status == 409 else { throw SyncProblem.rejected }
            persist(try JSONDecoder().decode(GroupSnapshot.self,from:data))
            error = status == 409 ? "其他设备已修改版本，请重新选择。" : ""
            return status == 200
        } catch {
            if id == generation { self.error = "暂时无法保存，请检查网络后重试。" }
            return false
        }
    }
}

@MainActor struct VersionGroupsView: View {
    let entries: [Session]
    @EnvironmentObject private var model: GameGroupsModel
    @State private var query = ""
    @State private var selection = [String]()
    @State private var confirmMerge = false
    @State private var undo: GameGroup?
    @State private var undoRevision = 0
    @State private var index: VersionIndex?
    private var input: VersionIndex.Input { .init(entries:entries,snapshot:model.snapshot) }

    private func merge() async {
        guard let index, index.source == input, let groups = index.merging(selection) else { return }
        if await model.replace(groups,revision:index.source.snapshot.revision) { selection = [] }
    }
    var body: some View {
        List {
            if !model.error.isEmpty { Text(model.error).font(.footnote).foregroundStyle(.orange) }
            if !model.snapshot.groups.isEmpty {
                Section("已合并") {
                    ForEach(model.snapshot.groups) { group in
                        HStack {
                            VStack(alignment:.leading,spacing:4) {
                                Text(group.title).font(.headline)
                                Text("\(group.members.count) 个版本 · "+Set(group.members.map(\.platform)).sorted().joined(separator:" / "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("解除合并") { undoRevision = model.snapshot.revision;undo = group }.font(.caption).buttonStyle(.borderless)
                        }
                    }
                }
            }
            Section {
                if let index, index.source == input {
                    ForEach(index.matching(query)) { item in
                        choiceRow(item)
                    }
                    if index.choices.isEmpty { Text("暂无带平台商品 ID 的游戏").foregroundStyle(.secondary) }
                } else { ProgressView("正在整理游戏版本") }
            } header: { Text("选择同一游戏的版本") } footer: {
                Text("仅合并带平台商品 ID 的游戏。账号时长、原始记录与成就独立保留，可随时解除合并。")
            }
        }
        .searchable(text:$query,prompt:"搜索游戏")
        .safeAreaInset(edge:.bottom) {
            Button("合并所选版本（\(selection.count)）") { confirmMerge = true }
                .buttonStyle(.borderedProminent).frame(maxWidth:.infinity).padding(12)
                .disabled(selection.count < 2 || model.busy || index?.source != input)
                .modifier(PlayLogActionSurface())
        }
        .navigationTitle("版本管理").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
        .disabled(model.busy)
        .task(id:input) {
            let source = input
            guard index?.source != source else { return }
            selection = []
            confirmMerge = false
            let worker = Task.detached(priority:.userInitiated) { VersionIndex(source) }
            let result = await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
            guard !Task.isCancelled, source == input else { return }
            index = result
        }
        .alert("合并所选版本？",isPresented:$confirmMerge) {
            Button("合并") { Task { await merge() } }
            Button("取消",role:.cancel) {}
        } message: { Text("合并仅改变游戏库与统计分组，不会删除记录或直接相加平台累计时长。") }
        .alert("解除合并？",isPresented:Binding(get:{undo != nil},set:{if !$0 {undo=nil}}),presenting:undo) { group in
            Button("解除合并",role:.destructive) { Task {
                _ = await model.replace(model.snapshot.groups.filter{$0.id != group.id},revision:undoRevision)
            } }
            Button("取消",role:.cancel) {}
        } message: { _ in Text("各版本将恢复独立显示。") }
    }
    private func choiceRow(_ item:VersionIndex.Choice) -> some View {
        Button {
            if let position = selection.firstIndex(of:item.id) { selection.remove(at:position) }
            else { selection.append(item.id) }
        } label: {
            HStack {
                GameCover(title:item.title,source:item.cover,steam:item.steam,resolution:.thumbnail)
                    .frame(width:62,height:36).clipShape(.rect(cornerRadius:6))
                VStack(alignment:.leading,spacing:4) {
                    Text(item.title).font(.subheadline.bold()).foregroundStyle(.primary)
                    Text(item.platforms).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName:selection.contains(item.id) ? "checkmark.circle.fill":"circle")
                    .foregroundStyle(selection.contains(item.id) ? Color.accentColor : Color.secondary)
            }
        }.buttonStyle(.plain)
    }
}
