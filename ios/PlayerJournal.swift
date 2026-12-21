import SwiftUI

struct PersonalIdentity: Codable, Hashable {
    let platform, kind, value: String
    static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in:.whitespacesAndNewlines).precomposedStringWithCompatibilityMapping.lowercased()
    }
    init(_ row: Session) {
        platform = Self.normalized(row.platform)
        let app = (row.appId ?? "").trimmingCharacters(in:.whitespacesAndNewlines)
        kind = app.isEmpty ? "title" : "id"
        value = app.isEmpty ? Self.normalized(row.title) : app
    }
}
struct PersonalChallenge: Codable, Identifiable, Equatable {
    var id = UUID().uuidString
    var title: String
    var doneAt: Int?
}
struct PersonalProfile: Codable, Identifiable, Equatable {
    var identity: PersonalIdentity
    var revision = ""
    var status = "未设置"
    var favorite = false
    var rating: Int?
    var collections = [String]()
    var note = ""
    var completedAt: Int?
    var challenges = [PersonalChallenge]()
    var id: PersonalIdentity { identity }
    static let statuses = ["未设置","未玩","在玩","通关","搁置","放弃"]
    // Explicit nulls are required by the API for optional scalar fields.
    enum CodingKeys: String,CodingKey { case identity,revision,status,favorite,rating,collections,note,completedAt,challenges }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy:CodingKeys.self)
        try c.encode(identity,forKey:.identity); try c.encode(revision,forKey:.revision)
        try c.encode(status,forKey:.status); try c.encode(favorite,forKey:.favorite)
        try c.encode(rating,forKey:.rating); try c.encode(collections,forKey:.collections)
        try c.encode(note,forKey:.note); try c.encode(completedAt,forKey:.completedAt)
        try c.encode(challenges,forKey:.challenges)
    }
}
struct GameMetadata: Codable {
    let source, name, description, release, languages, cover: String
    let genres, modes, systems, developers, publishers, shots: [String]
    let checked: Int
    let stale: Bool?
}
struct CachedAchievement: Decodable, Identifiable {
    struct Entry: Decodable, Identifiable {
        let id,name,icon: String
        let time: Int
        let rarity: Double?
    }
    let uid,appId,title: String
    let updated,total,unlocked: Int
    let recent: [Entry]
    var id: String { uid+"/"+appId }
}
@MainActor final class PlayerJournalModel: ObservableObject {
    @Published private(set) var profiles = [PersonalProfile]()
    @Published private(set) var metadata = [PersonalIdentity:GameMetadata]()
    @Published private(set) var error = ""
    @Published private(set) var busy = false
    private var base: URL?
    private var secret = ""
    private var archive: String?
    private var proof: Archive.Proof?
    private var scope = "local"
    private var generation = UUID()
    private var configured = false
    private var cacheKey: String { "playlog.personal."+scope }
    func configure(_ base: URL?,key: String,archive: String? = nil,proof: Archive.Proof? = nil) {
        self.proof = proof
        let scope = base.map { Archive.scope($0.absoluteString,archive ?? "") } ?? "local"
        if configured && self.scope == scope && secret == key { return }
        configured = true; generation = UUID(); self.scope = scope
        self.base = base; self.secret = key; self.archive = archive
        busy = false; error = ""
        profiles = UserDefaults.standard.data(forKey:cacheKey).flatMap { try? JSONDecoder().decode([PersonalProfile].self,from:$0) } ?? []
    }
    func profile(_ id: PersonalIdentity) -> PersonalProfile {
        profiles.first(where:{$0.identity == id}) ?? PersonalProfile(identity:id)
    }
    func profiles(for rows: [Session]) -> [PersonalProfile] {
        let ids = Set(rows.map { PersonalIdentity($0) })
        return profiles.filter { ids.contains($0.identity) }
    }
    private func persist(_ rows: [PersonalProfile]) {
        profiles = rows
        if let data = try? JSONEncoder().encode(rows) { UserDefaults.standard.set(data,forKey:cacheKey) }
    }
    private func request(_ path: String, query: [URLQueryItem] = [], body: Data? = nil) throws -> URLRequest {
        guard let base,base.scheme == "https",!secret.isEmpty else { throw SyncProblem.rejected }
        let url = base.appending(path:path)
        var req = URLRequest(url:query.isEmpty ? url : url.appending(queryItems:query),timeoutInterval:35)
        req.setValue("Bearer "+secret,forHTTPHeaderField:"Authorization")
        try Archive.protectVerified(&req,archive,proof)
        if let body { req.httpMethod = "POST"; req.httpBody = body; req.setValue("application/json",forHTTPHeaderField:"Content-Type") }
        return req
    }
    func refresh() async {
        guard base != nil,!busy else { return }
        let token = generation
        busy = true
        defer { if generation == token { busy = false } }
        do {
            let (data,response) = try await URLSession.shared.data(for:request("personal/profiles"))
            guard generation == token,!Task.isCancelled,(response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
            persist(try JSONDecoder().decode([PersonalProfile].self,from:data)); error = ""
        } catch { if generation == token { error = "个人档案暂时无法同步，已保留原记录。" } }
    }
    func save(_ draft: PersonalProfile) async -> Bool {
        guard PersonalProfile.statuses.contains(draft.status),draft.collections.count<=12,draft.collections.allSatisfy({!$0.isEmpty && $0.count<=40}),draft.note.count<=2000,draft.challenges.count<=30,draft.challenges.allSatisfy({!$0.title.isEmpty && $0.title.count<=120}) else {
            error = "请检查收藏夹、笔记或挑战长度。";return false
        }
        guard !busy,profile(draft.identity).revision == draft.revision else { error = "档案已更新，请重新读取后编辑。"; return false }
        let token = generation
        busy = true
        defer { if generation == token { busy = false } }
        do {
            var value = draft
            if base != nil {
                let (data,response) = try await URLSession.shared.data(for:request("personal/profiles",body:try JSONEncoder().encode(draft)))
                guard generation == token,!Task.isCancelled else { return false }
                let status = (response as? HTTPURLResponse)?.statusCode
                guard status == 200 || status == 409 else { throw SyncProblem.rejected }
                value = try JSONDecoder().decode(PersonalProfile.self,from:data)
                persist(profiles.filter { $0.identity != value.identity } + [value])
                if status == 409 { error = "其他设备已修改，草稿仍保留。请重新读取。"; return false }
            } else {
                value.revision = UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased()
                persist(profiles.filter { $0.identity != value.identity } + [value])
            }
            error = ""; return true
        } catch { if generation == token { error = "保存未确认，草稿仍保留。" }; return false }
    }
    func loadMetadata(_ id: PersonalIdentity) async {
        guard id.kind == "id",base != nil else { return }
        let token = generation
        do {
            let req = try request("personal/metadata",query:[URLQueryItem(name:"platform",value:id.platform),URLQueryItem(name:"appId",value:id.value)])
            let (data,response) = try await URLSession.shared.data(for:req)
            guard generation == token,!Task.isCancelled,(response as? HTTPURLResponse)?.statusCode == 200 else { return }
            metadata[id] = try JSONDecoder().decode(GameMetadata.self,from:data)
            if metadata.count > 200,let first = metadata.keys.first(where:{$0 != id}) { metadata[first] = nil }
        } catch {}
    }
    func achievementCenter() async throws -> [CachedAchievement] {
        let token = generation
        guard base != nil else { return [] }
        let (data,response) = try await URLSession.shared.data(for:request("personal/achievements"))
        guard generation == token,!Task.isCancelled,(response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
        return try JSONDecoder().decode([CachedAchievement].self,from:data)
    }
}

struct PersonalProfileEditor: View {
    @EnvironmentObject private var model: PlayerJournalModel
    @Environment(\.dismiss) private var dismiss
    let row: Session
    @State private var draft: PersonalProfile
    @State private var tags: String
    @State private var challenge = ""
    init(row: Session,profile: PersonalProfile) {
        self.row = row
        _draft = State(initialValue:profile)
        _tags = State(initialValue:profile.collections.joined(separator:"，"))
    }
    var body: some View {
        Form {
            Section {
                Picker("进度",selection:$draft.status) { ForEach(PersonalProfile.statuses,id:\.self) { Text($0).tag($0) } }
                Toggle("收藏游戏",isOn:$draft.favorite)
                Picker("个人评分",selection:$draft.rating) {
                    Text("未评分").tag(Int?.none)
                    ForEach(1...10,id:\.self) { Text("\($0) / 10").tag(Optional($0)) }
                }
                if draft.status == "通关" {
                    DatePicker("通关日期",selection:Binding(get:{Date(timeIntervalSince1970:Double(draft.completedAt ?? Int(Date.now.timeIntervalSince1970)))},set:{draft.completedAt=Int($0.timeIntervalSince1970)}),in:...Date.now,displayedComponents:.date)
                }
            }
            Section("收藏夹") {
                TextField("例如：独立游戏，周末游玩",text:$tags)
                Text("以逗号分隔，可在游戏库按收藏夹筛选。").font(.caption).foregroundStyle(.secondary)
            }
            Section("个人挑战") {
                ForEach($draft.challenges) { $item in
                    Toggle(item.title,isOn:Binding(get:{item.doneAt != nil},set:{item.doneAt=$0 ? Int(Date.now.timeIntervalSince1970) : nil}))
                }.onDelete { draft.challenges.remove(atOffsets:$0) }
                HStack {
                    TextField("新增挑战",text:$challenge)
                    Button("添加") {
                        let title = challenge.trimmingCharacters(in:.whitespacesAndNewlines)
                        guard !title.isEmpty,title.count<=120,draft.challenges.count<30 else { return }
                        draft.challenges.append(PersonalChallenge(title:title,doneAt:nil));challenge = ""
                    }.disabled(challenge.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
            }
            Section("个人笔记") { TextEditor(text:$draft.note).frame(minHeight:80) }
            if !model.error.isEmpty {
                Text(model.error).font(.caption).foregroundStyle(.orange)
                Button("重新读取档案（放弃当前草稿）") {
                    draft=model.profile(draft.identity);tags=draft.collections.joined(separator:"，")
                }
            }
        }.navigationTitle(row.title).navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
            .toolbar {
                ToolbarItem(placement:.confirmationAction) {
                    Button("保存") {
                        var value=draft
                        value.collections=Array(Set(tags.components(separatedBy:CharacterSet(charactersIn:"，,")).map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{!$0.isEmpty})).sorted()
                        if value.status=="通关" && value.completedAt==nil { value.completedAt=Int(Date.now.timeIntervalSince1970) }
                        if value.status != "通关" {value.completedAt=nil}
                        Task {if await model.save(value) {dismiss()}}
                    }.disabled(model.busy || tags.count>400 || draft.note.count>2000)
                }
            }
    }
}

struct GameMetadataCard: View {
    @EnvironmentObject private var model: PlayerJournalModel
    let row: Session
    private var id: PersonalIdentity { PersonalIdentity(row) }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            if let data=model.metadata[id] {
                Text(data.name).font(.headline)
                if !data.cover.isEmpty { AsyncImage(url:URL(string:data.cover)) { image in image.resizable().scaledToFit() } placeholder: { Image(systemName:"photo").foregroundStyle(.secondary) }.frame(maxHeight:140).clipShape(.rect(cornerRadius:10)) }
                if !data.description.isEmpty { Text(data.description).font(.subheadline) }
                let fields = [("类型",data.genres.joined(separator:" · ")),("发行日期",data.release),("开发商",data.developers.joined(separator:"、")),("发行商",data.publishers.joined(separator:"、")),("游戏模式",data.modes.joined(separator:" · ")),("平台",data.systems.joined(separator:" · ")),("语言",data.languages)]
                ForEach(fields.indices,id:\.self) { index in
                    LabeledContent(fields[index].0,value:fields[index].1.isEmpty ? "未提供":fields[index].1).font(.subheadline)
                }
                if !data.shots.isEmpty {
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack { ForEach(data.shots,id:\.self) { src in AsyncImage(url:URL(string:src)) { image in image.resizable().scaledToFill() } placeholder:{Color.secondary.opacity(0.12)}.frame(width:190,height:107).clipped().clipShape(.rect(cornerRadius:8)) } }
                    }
                }
                Text(data.source+" · "+(data.stale==true ? "上次成功 ":"")+Date(timeIntervalSince1970:Double(data.checked)).formatted()).font(.caption).foregroundStyle(.secondary)
            } else { Text("暂无已确认的对应资料。").font(.caption).foregroundStyle(.secondary) }
        }.task(id:id) {await model.loadMetadata(id)}
    }
}
struct PersonalAchievementCenter: View {
    @EnvironmentObject private var model: PlayerJournalModel
    let rows: [Session]
    @State private var games = [CachedAchievement]()
    @State private var error = ""
    private var titles: [PersonalIdentity:String] {
        Dictionary(rows.map{(PersonalIdentity($0),$0.title)},uniquingKeysWith:{first,_ in first})
    }
    private struct Milestone: Identifiable {
        let id,title,detail: String
        let stamp: Int
    }
    private var timeline: [Milestone] {
        var items = [Milestone]()
        for p in model.profiles {
            guard let title=titles[p.identity] else {continue}
            if let done=p.completedAt {items.append(Milestone(id:title+p.revision,title:title,detail:"个人通关",stamp:done))}
            for c in p.challenges { if let done=c.doneAt {items.append(Milestone(id:title+c.id,title:c.title,detail:title+" · 个人挑战",stamp:done))} }
        }
        for g in games {for a in g.recent {items.append(Milestone(id:g.id+a.id,title:a.name,detail:g.title+" · Steam "+String(g.uid.suffix(6)),stamp:a.time))}}
        for r in rows where r.kind != "library" && !(r.achievement ?? "").isEmpty {items.append(Milestone(id:r.id,title:r.achievement ?? "",detail:r.title+" · 手动记录",stamp:r.end))}
        return items.sorted{$0.stamp>$1.stamp}
    }
    var body: some View {
        List {
            Section("已读取的 Steam 成就") {
                if games.isEmpty {Text("打开游戏详情的成就页后，这里将汇总已确认的快照。").foregroundStyle(.secondary)}
                ForEach(games) {game in
                    VStack(alignment:.leading,spacing:5) {
                        LabeledContent(game.title,value:"\(game.unlocked)/\(game.total)")
                        if game.total>0 {ProgressView(value:Double(game.unlocked)/Double(game.total))}
                        Text("Steam "+String(game.uid.suffix(6))+" · "+Date(timeIntervalSince1970:Double(game.updated)).formatted()).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            Section("个人里程碑") {
                if timeline.isEmpty {Text("暂无里程碑").foregroundStyle(.secondary)}
                ForEach(Array(timeline.prefix(300))) {m in
                    VStack(alignment:.leading,spacing:4) {Text(m.title).font(.headline);Text(m.detail+" · "+Date(timeIntervalSince1970:Double(m.stamp)).formatted(date:.abbreviated,time:.omitted)).font(.caption).foregroundStyle(.secondary)}
                }
            }
            if !error.isEmpty {Text(error).font(.caption).foregroundStyle(.secondary)}
        }.navigationTitle("成就与里程碑").toolbar(.hidden,for:.tabBar)
            .task { do {games=try await model.achievementCenter()} catch {self.error="暂时无法读取平台成就。"} }
            .refreshable { do {games=try await model.achievementCenter();error=""} catch {self.error="暂时无法刷新，保留最近数据。"} }
    }
}
