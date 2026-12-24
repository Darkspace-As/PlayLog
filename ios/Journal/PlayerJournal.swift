import SwiftUI
import UniformTypeIdentifiers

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
    // Optional for old caches and v1 transfer bundles.
    var pastCompletions: [Int]?
    var completionDates: [Int] {
        Array(Set((pastCompletions ?? []) + [completedAt].compactMap{$0})).sorted()
    }
    // A challenge is a personal draft. It does not assert an unlock or import
    // an account's progress into the product-level profile.
    func suggestingChallenge(_ raw:String) -> Self? {
        let title=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !title.isEmpty,title != "隐藏成就",title.count<=120,!title.contains("\u{0}"),challenges.count<30,
              !challenges.contains(where:{PersonalIdentity.normalized($0.title)==PersonalIdentity.normalized(title)})
        else {return nil}
        var draft=self
        draft.challenges.append(PersonalChallenge(title:title,doneAt:nil))
        return draft
    }
    mutating func retainPastRounds(from prior:PersonalProfile) throws {
        var dates=Set((pastCompletions ?? []) + (prior.pastCompletions ?? []))
        if prior.status=="通关",status != "通关",let date=prior.completedAt {dates.insert(date)}
        guard dates.count<=100 else {throw SyncProblem.rejected}
        pastCompletions=dates.isEmpty ? nil : dates.sorted()
    }
    var id: PersonalIdentity { identity }
    static let statuses = ["未设置","未玩","在玩","通关","搁置","放弃"]
    // Explicit nulls are required by the API for optional scalar fields.
    enum CodingKeys: String,CodingKey { case identity,revision,status,favorite,rating,collections,note,completedAt,challenges,pastCompletions }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy:CodingKeys.self)
        try c.encode(identity,forKey:.identity); try c.encode(revision,forKey:.revision)
        try c.encode(status,forKey:.status); try c.encode(favorite,forKey:.favorite)
        try c.encode(rating,forKey:.rating); try c.encode(collections,forKey:.collections)
        try c.encode(note,forKey:.note); try c.encode(completedAt,forKey:.completedAt)
        try c.encode(challenges,forKey:.challenges); try c.encodeIfPresent(pastCompletions,forKey:.pastCompletions)
    }
}
struct SmartShelf: Codable, Identifiable, Equatable {
    var id=UUID().uuidString
    var name,platform,progress,collection,search: String
}
struct SmartShelfSnapshot: Codable, Equatable {
    enum Change {case rename(String), replaceFilters(SmartShelf), remove}

    func changing(_ expected:SmartShelf, to change:Change) throws -> [SmartShelf] {
        guard let index=items.firstIndex(of:expected) else {throw SyncProblem.conflict}
        var next=items
        switch change {
        case let .rename(raw):
            let name=raw.trimmingCharacters(in:.whitespacesAndNewlines)
            guard !name.isEmpty,name.count<=40,!name.contains("\u{0}"),
                  !items.contains(where:{$0.id != expected.id && PersonalIdentity.normalized($0.name)==PersonalIdentity.normalized(name)})
            else {throw SyncProblem.rejected}
            next[index].name=name
        case let .replaceFilters(filters):
            next[index].platform=filters.platform
            next[index].progress=filters.progress
            next[index].collection=filters.collection
            next[index].search=filters.search
        case .remove:
            next.remove(at:index)
        }
        return next
    }
    var revision=0
    var items=[SmartShelf]()
}
struct PersonalBundle: Codable {
    var format="playlog-personal"
    var version=1
    var profiles: [PersonalProfile]
    var shelves: [SmartShelf]
    var hasData: Bool { !profiles.isEmpty || !shelves.isEmpty }
}
struct PersonalReceipt: Decodable {
    var profilesAdded,profilesRetained,shelvesAdded,shelvesRetained: Int
    func matches(_ bundle:PersonalBundle) -> Bool {
        let p = bundle.profiles.count, s = bundle.shelves.count
        return profilesAdded >= 0 && profilesAdded <= p && profilesRetained == p - profilesAdded &&
               shelvesAdded >= 0 && shelvesAdded <= s && shelvesRetained == s - shelvesAdded
    }
    var message: String { "新增 \(profilesAdded) 个游戏档案、\(shelvesAdded) 个智能列表，保留已有 \(profilesRetained+shelvesRetained) 项。" }
}
struct PersonalCache: Codable, Equatable {
    let profiles: [PersonalProfile]
    let shelves: SmartShelfSnapshot
}

// Conditional writes run synchronously on the main actor. A read-only cloud
// worker also reads the cache and rechecks both defaults on return.
// Compare both collections because a profile-only edit need not advance shelves.
struct PersonalCacheStore {
    let defaults:UserDefaults
    let scope:String
    func read() throws -> PersonalCache {
        // A corrupt current cache must never fall back to an older snapshot,
        // which could then overwrite newer progress and history.
        if let raw=defaults.object(forKey:"playlog.personal.v2."+scope) {
            guard let data=raw as? Data else {throw SyncProblem.rejected}
            return try JSONDecoder().decode(PersonalCache.self,from:data)
        }
        if let raw=defaults.object(forKey:"playlog.personal."+scope) {
            guard let data=raw as? Data else {throw SyncProblem.rejected}
            return PersonalCache(profiles:try JSONDecoder().decode([PersonalProfile].self,from:data),shelves:SmartShelfSnapshot())
        }
        return PersonalCache(profiles:[],shelves:SmartShelfSnapshot())
    }

    func save(_ next:PersonalCache, replacing current:PersonalCache) throws {
        guard try read()==current else {throw SyncProblem.conflict}
        guard next.shelves.revision>=0, next.shelves.revision > current.shelves.revision ||
              next.shelves == current.shelves else {throw SyncProblem.rejected}
        let data=try JSONEncoder().encode(next)
        let key="playlog.personal.v2."+scope
        defaults.set(data,forKey:key)
        guard defaults.data(forKey:key)==data else {throw SyncProblem.rejected}
    }
}

extension SmartShelfSnapshot {
    // A successful replace echoes the normalized items. No-op writes retain
    // the existing revision. Conflicts must supply a strictly newer snapshot.
    func acknowledges(_ items:[SmartShelf], prior:Self, status:Int) -> Bool {
        if status==409 {return revision>prior.revision}
        guard status==200 else {return false}
        let expected=items.map { item in
            var normalized=item
            normalized.name=item.name.trimmingCharacters(in:.whitespacesAndNewlines)
            normalized.platform=item.platform.trimmingCharacters(in:.whitespacesAndNewlines)
            normalized.collection=item.collection.trimmingCharacters(in:.whitespacesAndNewlines)
            normalized.search=item.search.trimmingCharacters(in:.whitespacesAndNewlines)
            return normalized
        }
        guard self.items==expected else {return false}
        if expected==prior.items {return revision==prior.revision}
        return prior.revision<Int.max && revision==prior.revision+1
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
    static func validated(_ games:[Self]) throws -> [Self] {
        guard Set(games.map(\.id)).count==games.count else{throw SyncProblem.rejected}
        for game in games {
            guard game.uid.range(of:"^[0-9]{17}$",options:.regularExpression) != nil,
                  let app=UInt32(game.appId),app>0,game.updated>=0,
                  (0...100_000).contains(game.total),(0...game.total).contains(game.unlocked),
                  game.recent.count<=game.unlocked,
                  Set(game.recent.map(\.id)).count==game.recent.count,
                  game.recent.allSatisfy({ !$0.id.isEmpty && $0.time>=0 && ($0.rarity.map{(0...100).contains($0)} ?? true) })
            else{throw SyncProblem.rejected}
        }
        return games
    }
}
@MainActor final class PlayerJournalModel: ObservableObject {
    @Published private(set) var profiles = [PersonalProfile]()
    @Published private(set) var shelves = SmartShelfSnapshot()
    @Published private(set) var metadata = [PersonalIdentity:GameMetadata]()
    @Published private(set) var error = ""
    @Published private(set) var busy = false
    private var base: URL?
    private var secret = ""
    private var archive: String?
    private var proof: Archive.Proof?
    @Published private(set) var cacheReadable=true
    var hasProfileSnapshot: Bool {
        cacheReadable && (base == nil || defaults.data(forKey:"playlog.personal.v2."+scope) != nil)
    }
    private var scope = "local"
    private var generation = UUID()
    private var configured = false
    private let defaults:UserDefaults
    init(defaults:UserDefaults = .standard) { self.defaults=defaults }
    private var store:PersonalCacheStore { PersonalCacheStore(defaults:defaults,scope:scope) }
    private var snapshot:PersonalCache { PersonalCache(profiles:profiles,shelves:shelves) }

    nonisolated static func checkedLocalBundle() throws -> PersonalBundle {
        let value=try PersonalCacheStore(defaults:.standard,scope:"local").read()
        return PersonalBundle(profiles:value.profiles,shelves:value.shelves.items)
    }
    var canMergeLocal:Bool {configured && cacheReadable && base==nil && !busy}
    func applyTransfer(_ value:PersonalBundle) throws {
        guard canMergeLocal,validBundle(value) else {throw TransferFailure.busy}
        guard shelves.revision<Int.max else {throw TransferFailure.invalid}
        let lists=SmartShelfSnapshot(revision:shelves.revision+1,items:value.shelves)
        try persistState(value.profiles,lists)
    }
    private var bundle: PersonalBundle { PersonalBundle(profiles:profiles,shelves:shelves.items) }
    private func persistState(_ rows:[PersonalProfile],_ lists:SmartShelfSnapshot) throws {
        guard cacheReadable,validBundle(PersonalBundle(profiles:rows,shelves:lists.items)) else {throw SyncProblem.rejected}
        try store.save(PersonalCache(profiles:rows,shelves:lists),replacing:snapshot)
        profiles=rows;shelves=lists
    }
    private func checkCurrent() throws {
        guard try store.read()==snapshot else {throw SyncProblem.conflict}
    }
    private func reportConflict() {
        if reloadCache() {error="另一窗口已更新档案。当前草稿仍保留，请核对后重新读取。"}
    }
    func rereadForEditing() -> Bool {
        guard !busy, reloadCache() else {return false}
        error=""
        return true
    }
    @discardableResult func reloadCache() -> Bool {
        guard configured else { return false }
        do {
            let cache=try store.read()
            guard validBundle(PersonalBundle(profiles:cache.profiles,shelves:cache.shelves.items)),cache.shelves.revision>=0 else {throw SyncProblem.rejected}
            if cache != snapshot { profiles=cache.profiles;shelves=cache.shelves }
            cacheReadable=true
            return true
        } catch {
            cacheReadable=false
            self.error="个人档案无法读取，原数据保留；已暂停写入。"
            return false
        }
    }
    func configure(_ base: URL?,key: String,archive: String? = nil,proof: Archive.Proof? = nil) {
        let paused = self.proof != nil && proof == nil
        self.proof = proof
        let scope = base.map { Archive.scope($0.absoluteString,archive ?? "") } ?? "local"
        if configured && self.scope == scope && secret == key {
            if paused { generation=UUID();busy=false }
            if !busy { reloadCache() }
            return
        }
        configured = true; generation = UUID(); self.scope = scope
        self.base = base; self.secret = key; self.archive = archive
        busy = false; error = ""
        metadata=[:]
        profiles=[];shelves=SmartShelfSnapshot()
        reloadCache()
    }
    func profile(_ id: PersonalIdentity) -> PersonalProfile {
        profiles.first(where:{$0.identity == id}) ?? PersonalProfile(identity:id)
    }
    func profiles(for rows: [Session]) -> [PersonalProfile] {
        let ids = Set(rows.map { PersonalIdentity($0) })
        return profiles.filter { ids.contains($0.identity) }
    }
    private func persist(_ rows: [PersonalProfile]) throws {
        try persistState(rows,shelves)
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
        guard base != nil,!busy,reloadCache() else { return }
        let token = generation
        busy = true
        defer { if generation == token { busy = false } }
        do {
            let (data,response) = try await URLSession.shared.data(for:request("personal/profiles"))
            guard generation == token,!Task.isCancelled,(response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
            let profiles=try JSONDecoder().decode([PersonalProfile].self,from:data)
            guard validBundle(PersonalBundle(profiles:profiles,shelves:[])) else {throw SyncProblem.rejected}
            let (shelfData,shelfResponse)=try await URLSession.shared.data(for:request("personal/shelves"))
            guard generation==token,!Task.isCancelled,(shelfResponse as? HTTPURLResponse)?.statusCode==200 else {throw SyncProblem.rejected}
            try persistState(profiles,JSONDecoder().decode(SmartShelfSnapshot.self,from:shelfData))
            error = ""
        } catch SyncProblem.conflict {
            if generation==token {reportConflict()}
        } catch { if generation == token { self.error = "个人档案暂时无法同步，已保留原记录。" } }
    }
    func save(_ draft: PersonalProfile, original:PersonalProfile? = nil) async -> Bool {
        guard cacheReadable else {error="个人档案未能读取，原数据保留。";return false}
        guard PersonalProfile.statuses.contains(draft.status),draft.collections.count<=12,draft.collections.allSatisfy({!$0.isEmpty && $0.count<=40}),draft.note.count<=2000,draft.challenges.count<=30,draft.challenges.allSatisfy({!$0.title.isEmpty && $0.title.count<=120}) else {
            error = "请检查收藏夹、笔记或挑战长度。";return false
        }
        guard !busy,profile(draft.identity).revision == draft.revision,original == nil || original==profile(draft.identity) else { error = "档案已更新，请重新读取后编辑。"; return false }
        let token = generation
        busy = true
        defer { if generation == token { busy = false } }
        do {
            try checkCurrent()
            var value = draft
            try value.retainPastRounds(from:profile(draft.identity))
            guard validBundle(PersonalBundle(profiles:[value],shelves:[])) else {throw SyncProblem.rejected}
            if base != nil {
                let (data,response) = try await URLSession.shared.data(for:request("personal/profiles",body:try JSONEncoder().encode(value)))
                guard generation == token,!Task.isCancelled else { return false }
                let status = (response as? HTTPURLResponse)?.statusCode
                guard status == 200 || status == 409 else { throw SyncProblem.rejected }
                let received = try JSONDecoder().decode(PersonalProfile.self,from:data)
                guard received.identity==draft.identity,received.revision != draft.revision,
                      received.revision.range(of:"^[a-f0-9]{32}$",options:.regularExpression) != nil,
                      validBundle(PersonalBundle(profiles:[received],shelves:[])) else {throw SyncProblem.rejected}
                if status==200 {
                    var expected=value;expected.revision=received.revision
                    // Server canonicalizes whitespace and duplicate tags.
                    expected.note=expected.note.trimmingCharacters(in:.whitespacesAndNewlines)
                    expected.collections=expected.collections.map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}
                    var seen=Set<String>()
                    expected.collections=expected.collections.filter{seen.insert($0).inserted}
                    expected.challenges=expected.challenges.map{var c=$0;c.title=c.title.trimmingCharacters(in:.whitespacesAndNewlines);return c}
                    guard received==expected else {throw SyncProblem.rejected}
                }
                value=received
                try persist(profiles.filter { $0.identity != value.identity } + [value])
                if status == 409 { error = "其他设备已修改，草稿仍保留。请重新读取。"; return false }
            } else {
                value.revision = UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased()
                try persist(profiles.filter { $0.identity != value.identity } + [value])
            }
            error = ""; return true
        } catch SyncProblem.conflict {
            if generation==token {reportConflict()}
            return false
        } catch { if generation == token { self.error = "保存未确认，草稿仍保留。" }; return false }
    }
    nonisolated private static func validShelves(_ items:[SmartShelf]) -> Bool {
        guard items.count<=50,Set(items.map(\.id)).count==items.count,Set(items.map{PersonalIdentity.normalized($0.name)}).count==items.count else {return false}
        return items.allSatisfy { s in
            [s.name,s.platform,s.collection,s.search].allSatisfy{!$0.contains("\u{0}")} && s.id.range(of:"^[a-zA-Z0-9-]{1,80}$",options:.regularExpression) != nil &&
            !s.name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && s.name.count<=40 &&
            s.platform.count<=120 && s.collection.count<=40 && s.search.count<=120 &&
            (["","收藏"]+PersonalProfile.statuses).contains(s.progress)
        }
    }
    func saveShelves(_ items:[SmartShelf],revision:Int) async -> Bool {
        guard cacheReadable,!busy,revision==shelves.revision,Self.validShelves(items) else {error="列表名称重复、内容过长或档案已更新。";return false}
        let token=generation;busy=true
        defer {if generation==token {busy=false}}
        do {
            try checkCurrent()
            var value=SmartShelfSnapshot(revision:revision,items:items)
            if base != nil {
                let (data,response)=try await URLSession.shared.data(for:request("personal/shelves",body:try JSONEncoder().encode(value)))
                guard generation==token,!Task.isCancelled,let status=(response as? HTTPURLResponse)?.statusCode,status==200 || status==409 else {throw SyncProblem.rejected}
                value=try JSONDecoder().decode(SmartShelfSnapshot.self,from:data)
                guard value.acknowledges(items,prior:shelves,status:status) else {throw SyncProblem.rejected}
                try persistState(profiles,value)
                if status==409 { error="其他设备已修改收藏夹，请重新选择。";return false }
            } else {
                guard value.revision<Int.max else {throw SyncProblem.rejected};value.revision += 1;try persistState(profiles,value)
            }
            error="";return true
        } catch SyncProblem.conflict {
            if generation==token {reportConflict()}
            return false
        } catch {if generation==token {self.error="未确认保存，原列表已保留。"};return false}
    }
    func validBundle(_ b:PersonalBundle) -> Bool { Self.validTransferBundle(b) }

    // The host can preflight a decoded transfer without opening a model, a
    // live archive or any preferences. Keep the v1 validation rules shared.
    nonisolated static func validTransferBundle(_ b:PersonalBundle) -> Bool {
        guard b.format=="playlog-personal",b.version==1,b.profiles.count<=10000,Set(b.profiles.map(\.identity)).count==b.profiles.count,validShelves(b.shelves) else {return false}
        let limit=Int(Date.now.timeIntervalSince1970)+300
        func dateOK(_ d:Int?) -> Bool { d.map{$0>0 && $0<=limit} ?? true }
        func noNUL(_ values:[String]) -> Bool {values.allSatisfy{!$0.contains("\u{0}")}}
        return b.profiles.allSatisfy { p in
            let i=p.identity
            let previous=p.pastCompletions ?? []
            guard previous.count<=100,previous.allSatisfy({dateOK($0)}) else {return false}
            return noNUL([i.platform,i.value,p.note]+p.collections+p.challenges.map(\.title)) && !i.platform.isEmpty && i.platform.count<=120 && i.platform==PersonalIdentity.normalized(i.platform) &&
            ["id","title"].contains(i.kind) && !i.value.isEmpty && i.value.count <= (i.kind=="id" ? 256:300) &&
            (i.kind=="id" ? i.value==i.value.trimmingCharacters(in:.whitespacesAndNewlines):i.value==PersonalIdentity.normalized(i.value)) &&
            PersonalProfile.statuses.contains(p.status) && (p.rating.map{(1...10).contains($0)} ?? true) &&
            p.note.count<=2000 && dateOK(p.completedAt) && p.collections.count<=12 && p.collections.allSatisfy{!$0.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && $0.count<=40} &&
            p.challenges.count<=30 && Set(p.challenges.map(\.id)).count==p.challenges.count &&
            p.challenges.allSatisfy{$0.id.range(of:"^[a-zA-Z0-9-]{1,80}$",options:.regularExpression) != nil && !$0.title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && $0.title.count<=120 && dateOK($0.doneAt)}
        }
    }
    func exportBundle() async throws -> PersonalBundle {
        guard cacheReadable,!busy else {throw SyncProblem.rejected}
        let token=generation;busy=true
        defer {if generation==token {busy=false}}
        if base==nil {guard reloadCache() else {throw SyncProblem.rejected};return bundle}
        let (data,response)=try await URLSession.shared.data(for:request("personal/bundle"))
        guard generation==token,!Task.isCancelled,(response as? HTTPURLResponse)?.statusCode==200 else {throw SyncProblem.rejected}
        return try JSONDecoder().decode(PersonalBundle.self,from:data)
    }
    func importBundle(_ value:PersonalBundle) async throws -> PersonalReceipt {
        guard cacheReadable,!busy,validBundle(value) else {throw SyncProblem.rejected}
        let token=generation;busy=true
        defer {if generation==token {busy=false}}
        if base != nil {
            // Ignore imported revision numbers; the server assigns new ones.
            var clean=value
            for i in clean.profiles.indices {clean.profiles[i].revision=""}
            let (data,response)=try await URLSession.shared.data(for:request("personal/import",body:try JSONEncoder().encode(clean)))
            guard generation==token,!Task.isCancelled,(response as? HTTPURLResponse)?.statusCode==200 else {throw SyncProblem.rejected}
            let receipt=try JSONDecoder().decode(PersonalReceipt.self,from:data)
            guard receipt.matches(value) else { throw SyncProblem.rejected }
            // Pull again after returning and unlocking, not as part of the receipt.
            Task { await self.refresh() }
            return receipt
        }
        guard reloadCache() else {throw SyncProblem.rejected}
        let ids=Set(profiles.map(\.identity)),shelfIDs=Set(shelves.items.map(\.id)),names=Set(shelves.items.map{PersonalIdentity.normalized($0.name)})
        var additions=value.profiles.filter{!ids.contains($0.identity)}
        for i in additions.indices {additions[i].revision=UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased()}
        let lists=value.shelves.filter{!shelfIDs.contains($0.id) && !names.contains(PersonalIdentity.normalized($0.name))}
        guard profiles.count+additions.count<=10000,shelves.items.count+lists.count<=50 else {throw SyncProblem.rejected}
        guard lists.isEmpty || shelves.revision<Int.max else {throw SyncProblem.rejected}
        try persistState(profiles+additions,SmartShelfSnapshot(revision:shelves.revision+(lists.isEmpty ? 0:1),items:shelves.items+lists))
        return PersonalReceipt(profilesAdded:additions.count,profilesRetained:value.profiles.count-additions.count,shelvesAdded:lists.count,shelvesRetained:value.shelves.count-lists.count)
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
    func achievementCenter(expected: ActivityScope? = nil) async throws -> [CachedAchievement] {
        let token = generation
        if let expected {
            // A local-only view must never read a previously connected archive.
            guard expected.base != nil else { return [] }
            guard expected == ActivityScope(base:base,key:secret,archive:archive) else {
                throw SyncProblem.rejected
            }
        }
        guard base != nil else { return [] }
        let (data,response) = try await URLSession.shared.data(for:request("personal/achievements"))
        guard generation == token,!Task.isCancelled,(response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
        return try CachedAchievement.validated(JSONDecoder().decode([CachedAchievement].self,from:data))
    }
}

struct PersonalProfileEditor: View {
    @EnvironmentObject private var model: PlayerJournalModel
    @Environment(\.dismiss) private var dismiss
    let row: Session
    @State private var draft: PersonalProfile
    @State private var original: PersonalProfile
    @State private var tags: String
    @State private var challenge = ""
    init(row: Session,profile: PersonalProfile,proposed:PersonalProfile?=nil) {
        self.row = row
        _draft = State(initialValue:proposed ?? profile)
        _original = State(initialValue:profile)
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
            if !draft.completionDates.isEmpty {
                Section {
                    NavigationLink {
                        List {
                            ForEach(Array(draft.completionDates.reversed()),id:\.self) { stamp in
                                Label(Date(timeIntervalSince1970:Double(stamp)).formatted(date:.abbreviated,time:.omitted),systemImage:"checkmark.seal")
                            }
                        }.navigationTitle("通关历史").toolbar(.hidden,for:.tabBar)
                    } label:{LabeledContent("通关历史",value:"\(draft.completionDates.count) 次")}
                } footer:{Text("把进度改回在玩或未玩会保留此前通关，不会新增游玩时长。")}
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
                    }.disabled(challenge.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || challenge.count>120 || draft.challenges.count>=30)
                }
                if challenge.count>120 || draft.challenges.count>=30 {
                    Text(challenge.count>120 ? "挑战名称最多 120 字":"已达到 30 项挑战上限").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("个人笔记") { TextEditor(text:$draft.note).frame(minHeight:80) }
            if !model.error.isEmpty {
                Text(model.error).font(.caption).foregroundStyle(.orange)
                Button("重新读取档案（放弃当前草稿）") {
                    guard model.rereadForEditing() else {return}
                    original=model.profile(draft.identity)
                    draft=original;tags=draft.collections.joined(separator:"，");challenge=""
                }.disabled(model.busy)
            }
        }.navigationTitle(row.title).navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
            .toolbar {
                ToolbarItem(placement:.confirmationAction) {
                    Button("保存") {
                        var value=draft
                        value.collections=Array(Set(tags.components(separatedBy:CharacterSet(charactersIn:"，,")).map{$0.trimmingCharacters(in:.whitespacesAndNewlines)}.filter{!$0.isEmpty})).sorted()
                        if value.status=="通关" && value.completedAt==nil { value.completedAt=Int(Date.now.timeIntervalSince1970) }
                        if value.status != "通关" {value.completedAt=nil}
                        Task {if await model.save(value,original:original) {dismiss()}}
                    }.disabled(!model.cacheReadable || model.busy || tags.count>400 || draft.note.count>2000)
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
                if !data.cover.isEmpty { PublicArtwork(url:URL(string:data.cover),fit:true) { Image(systemName:"photo").foregroundStyle(.secondary) }.frame(maxHeight:140).clipShape(.rect(cornerRadius:10)) }
                if !data.description.isEmpty { Text(data.description).font(.subheadline) }
                let fields = [("类型",data.genres.joined(separator:" · ")),("发行日期",data.release),("开发商",data.developers.joined(separator:"、")),("发行商",data.publishers.joined(separator:"、")),("游戏模式",data.modes.joined(separator:" · ")),("平台",data.systems.joined(separator:" · ")),("语言",data.languages)]
                ForEach(fields.indices,id:\.self) { index in
                    LabeledContent(fields[index].0,value:fields[index].1.isEmpty ? "未提供":fields[index].1).font(.subheadline)
                }
                if !data.shots.isEmpty {
                    ScrollView(.horizontal,showsIndicators:false) {
                        HStack { ForEach(data.shots,id:\.self) { src in PublicArtwork(url:URL(string:src)) {Color.secondary.opacity(0.12)}.frame(width:190,height:107).clipped().clipShape(.rect(cornerRadius:8)) } }
                    }
                }
                Text(data.source+" · "+(data.stale==true ? "上次成功 ":"")+Date(timeIntervalSince1970:Double(data.checked)).formatted()).font(.caption).foregroundStyle(.secondary)
            } else { Text("暂无已确认的对应资料。").font(.caption).foregroundStyle(.secondary) }
        }.task(id:id) {await model.loadMetadata(id)}
    }
}
struct CachedAchievementRow: View {
    let item:CachedAchievement.Entry
    let subtitle:String
    var body:some View {
        HStack(alignment:.top,spacing:PlayLogUI.small) {
            PublicArtwork(url:item.icon.hasPrefix("https://") ? URL(string:item.icon):nil,resolution:.thumbnail) {
                Image(systemName:"trophy.fill").foregroundStyle(.orange)
            }.frame(width:48,height:48).clipShape(.rect(cornerRadius:PlayLogUI.coverRadius))
            VStack(alignment:.leading,spacing:4) {
                Text(item.name).font(.subheadline.bold())
                Text(subtitle).font(.caption).foregroundStyle(.secondary)
                Text(item.time>0 ? Date(timeIntervalSince1970:Double(item.time)).formatted(date:.abbreviated,time:.shortened):"解锁时间未提供")
                    .font(.caption).foregroundStyle(.secondary)
                if let rarity=item.rarity {Text("全球解锁率 "+String(format:"%.1f%%",rarity)).font(.caption).foregroundStyle(.secondary)}
            }
            Spacer(minLength:0)
        }.padding(.vertical,4)
    }
}

struct AchievementTotals {
    let unlocked,total,perfect,covered:Int
    init(_ values:[(Int,Int)]) {
        let valid=values.filter{(0...100_000).contains($0.1) && (0...$0.1).contains($0.0)}
        unlocked=valid.reduce(0){$0+$1.0}
        total=valid.reduce(0){$0+$1.1}
        perfect=valid.filter{$0.1>0 && $0.0==$0.1}.count
        covered=valid.count
    }
}

struct PersonalAchievementCenter: View {
    @EnvironmentObject private var model: PlayerJournalModel
    @Environment(\.playlogArchive) private var archive
    let rows:[Session]
    let profiles:[BrowserProfile]
    let base:URL?
    let key:String
    @State private var snapshots=[CachedAchievement]()
    @State private var snapshotScope: ActivityScope?
    @State private var refreshTicket=UUID()
    @State private var refreshError=""
    @State private var loading=true
    private var scope: ActivityScope { ActivityScope(base:base,key:key,archive:archive) }
    private var games: [CachedAchievement] { snapshotScope==scope ? snapshots:[] }
    private var visibleError: String { snapshotScope==scope ? refreshError:"" }
    private var titles:[PersonalIdentity:String] {
        Dictionary(rows.map{(PersonalIdentity($0),$0.title)},uniquingKeysWith:{first,_ in first})
    }
    private struct Milestone: Identifiable {
        let id,title,detail:String
        let stamp:Int
    }
    private var timeline:[Milestone] {
        var items=[Milestone]()
        for p in model.profiles {
            guard let title=titles[p.identity] else {continue}
            let identity=[p.identity.platform,p.identity.kind,p.identity.value].map{"\($0.utf8.count):"+$0}.joined()
            for done in p.completionDates where done>0 {items.append(Milestone(id:identity+"/completion/"+String(done),title:title,detail:"个人通关",stamp:done))}
            for c in p.challenges {if let done=c.doneAt,done>0 {items.append(Milestone(id:identity+"/challenge/"+c.id,title:c.title,detail:title+" · 个人挑战",stamp:done))}}
        }
        for r in rows where r.kind != "library" && r.end>0 && !(r.achievement ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty {
            items.append(Milestone(id:"record/"+r.id,title:r.achievement ?? "",detail:r.title+" · 手动记录（场次结束）",stamp:r.end))
        }
        return items.sorted{$0.stamp == $1.stamp ? $0.id<$1.id : $0.stamp>$1.stamp}
    }
    private var totals:AchievementTotals {AchievementTotals(games.map{($0.unlocked,$0.total)})}
    private var cachedAccounts:[BrowserProfile] {profiles.filter{!$0.library.isEmpty}}
    @ViewBuilder private func milestoneRow(_ value:Milestone)->some View {
        VStack(alignment:.leading,spacing:4) {
            Text(value.title).font(.subheadline.bold())
            Text(value.detail+" · "+Date(timeIntervalSince1970:Double(value.stamp)).formatted(date:.abbreviated,time:.omitted)).font(.caption).foregroundStyle(.secondary)
        }
    }
    private func gameDetail(_ game:CachedAchievement)->some View {
        let verified=rows.filter{$0.platform=="Steam" && $0.account==game.uid && $0.appId==game.appId}
        return List {
            if let base,!verified.isEmpty {
                SteamAchievements(base:base,key:key,versions:Array(verified.prefix(1))).modifier(PlayLogModuleRow())
            } else {
                Section("已缓存的近期解锁") {
                    if game.recent.isEmpty {Text("暂无已缓存解锁").foregroundStyle(.secondary)}
                    ForEach(game.recent) {item in CachedAchievementRow(item:item,subtitle:game.title)}
                }
                Section {Text("完整成就需关联可验证的 Steam 账号版本。").font(.caption).foregroundStyle(.secondary)}
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:game.title))
    }
    private func accountDetail(_ profile:BrowserProfile)->some View {
        AccountAchievementList(profile: profile)
    }
    private var orderedSteamGames:[CachedAchievement] {
        games.sorted {
            if $0.unlocked != $1.unlocked { return $0.unlocked > $1.unlocked }
            let title = $0.title.localizedStandardCompare($1.title)
            return title == .orderedSame ? $0.id < $1.id : title == .orderedAscending
        }
    }
    private func steamList()->some View {
        List {
            Section {
                PlayLogDetailMetrics(values:[
                    ("\(totals.unlocked)/\(totals.total)","已获取成就"),
                    (totals.total>0 ? (Double(totals.unlocked)/Double(totals.total)).formatted(.percent.precision(.fractionLength(1))):"—","已知完成率"),
                    (String(totals.perfect),"全成就账号版本")
                ]).modifier(PlayLogModuleRow())
            } footer: {
                Text("仅统计已同步的 Steam 账号版本；不与账号导入的汇总重复相加。")
            }
            ForEach(orderedSteamGames) {game in
                NavigationLink {gameDetail(game)} label:{
                    VStack(alignment:.leading,spacing:PlayLogUI.small) {
                        HStack(spacing:PlayLogUI.small) {
                            GameCover(title:game.title,source:"",steam:Int(game.appId),resolution:.thumbnail)
                                .frame(width:76,height:43).clipShape(.rect(cornerRadius:PlayLogUI.coverRadius))
                            VStack(alignment:.leading,spacing:PlayLogUI.tiny) {
                                Text(game.title).font(.subheadline.bold())
                                Text("Steam "+String(game.uid.suffix(6))).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength:PlayLogUI.tiny)
                            Text("\(game.unlocked)/\(game.total)").font(.caption.monospacedDigit())
                        }
                        if game.total>0 {ProgressView(value:Double(game.unlocked),total:Double(game.total))}
                        if let item=game.recent.sorted(by:{
                            $0.time == $1.time ? $0.id < $1.id : $0.time > $1.time
                        }).first {
                            CachedAchievementRow(item:item,subtitle:"近期已同步解锁")
                        }
                    }
                }
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"Steam 成就"))
    }
    var body:some View {
        List {
            Section("已同步的 Steam 成就") {
                if loading || snapshotScope != scope {ProgressView()}
                if games.isEmpty && !loading && snapshotScope==scope {Text(visibleError.isEmpty ? "暂无已读取的 Steam 成就快照":visibleError).foregroundStyle(.secondary)}
                if !games.isEmpty {
                    PlayLogDetailMetrics(values:[
                        (totals.covered>0 ? "\(totals.unlocked)/\(totals.total)":"—","已获取成就"),
                        (totals.total>0 ? (Double(totals.unlocked)/Double(totals.total)).formatted(.percent.precision(.fractionLength(1))):"—","已知完成率"),
                        (totals.covered>0 ? String(totals.perfect):"—","全成就账号版本")
                    ]).modifier(PlayLogModuleRow())
                    ForEach(Array(orderedSteamGames.prefix(3))) {game in
                        if let item=game.recent.sorted(by: { $0.time == $1.time ? $0.id < $1.id : $0.time > $1.time }).first {
                            NavigationLink {gameDetail(game)} label:{CachedAchievementRow(item:item,subtitle:game.title+" · Steam "+String(game.uid.suffix(6)))}
                        } else {
                            NavigationLink {gameDetail(game)} label:{LabeledContent(game.title,value:"\(game.unlocked)/\(game.total)")}
                        }
                    }
                    NavigationLink {steamList()} label:{Label("全部 Steam 成就 · \(games.count) 个版本",systemImage:"trophy")}
                }
                if !visibleError.isEmpty && !games.isEmpty {Text(visibleError).font(.caption).foregroundStyle(.secondary)}
            }
            Section("游戏账号进度") {
                if cachedAccounts.isEmpty {Text("暂无账号进度").foregroundStyle(.secondary)}
                ForEach(cachedAccounts) {profile in
                    let overview=AccountLibraryOverview(profile.library)
                    NavigationLink {accountDetail(profile)} label:{
                        HStack {
                            PlatformMark(site:profile.site,size:24)
                            VStack(alignment:.leading,spacing:4) {Text(profile.display).font(.subheadline.bold());Text(profile.site.rawValue+" · "+profile.alias).font(.caption).foregroundStyle(.secondary)}
                            Spacer()
                            Text("\(overview.pairedCoverage)/\(overview.games.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            Section("个人里程碑 · \(timeline.count)") {
                if timeline.isEmpty {Text("暂无里程碑").foregroundStyle(.secondary)}
                ForEach(Array(timeline.prefix(3))){milestoneRow($0)}
                if timeline.count>3 {
                    NavigationLink {
                        List {ForEach(timeline){milestoneRow($0)}}.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"全部里程碑"))
                    } label:{Label("全部里程碑",systemImage:"flag.checkered")}
                }
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"成就与里程碑"))
            .task(id:scope) {await load()}.refreshable {await load()}
    }
    @MainActor private func load() async {
        let target=scope, ticket=UUID()
        refreshTicket=ticket
        if snapshotScope != target {snapshots=[];snapshotScope=target;refreshError=""}
        loading=true
        defer {if refreshTicket==ticket {loading=false}}
        do {
            let next=try await model.achievementCenter(expected:target)
            guard !Task.isCancelled,scope==target,refreshTicket==ticket else {return}
            snapshots=next;refreshError=""
        } catch {
            guard !Task.isCancelled,scope==target,refreshTicket==ticket else {return}
            refreshError="暂时无法刷新平台成就，保留同一档案上次数据。"
        }
    }
}

private struct PersonalBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data:Data
    init(data:Data=Data()) { self.data=data }
    init(configuration:ReadConfiguration) throws {
        guard let data=configuration.file.regularFileContents,data.count<=8_000_000 else {throw SyncProblem.rejected}
        self.data=data
    }
    func fileWrapper(configuration:WriteConfiguration) throws -> FileWrapper {FileWrapper(regularFileWithContents:data)}
}
struct PersonalBackupView: View {
    @EnvironmentObject private var model:PlayerJournalModel
    @State private var document=PersonalBackupDocument()
    @State private var exporting=false
    @State private var importing=false
    @State private var pending:PersonalBundle?
    @State private var confirmImport=false
    @State private var message=""
    var body: some View {
        Form {
            Section {
                LabeledContent("个人游戏档案",value:String(model.profiles.count))
                LabeledContent("智能列表",value:String(model.shelves.items.count))
                Button {
                    Task {
                        do {
                            let value=try await model.exportBundle()
                            let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
                            document=PersonalBackupDocument(data:try encoder.encode(value));exporting=true
                        } catch {message="暂时无法读取备份，请稍后重试。"}
                    }
                } label:{Label("导出备份",systemImage:"square.and.arrow.up")}
                Button {importing=true} label:{Label("导入备份",systemImage:"square.and.arrow.down")}
            }
            if !message.isEmpty {Text(message).font(.subheadline).foregroundStyle(.secondary)}
        }.modifier(PlayLogPageChrome(title:"个人档案备份"))
        .disabled(model.busy)
        .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:"PlayLog-个人档案") { result in
            if case .failure = result {message="未能导出备份。"}
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            do {
                let url=try result.get(),access=url.startAccessingSecurityScopedResource()
                defer {if access {url.stopAccessingSecurityScopedResource()}}
                guard let size=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<=8_000_000 else {throw SyncProblem.rejected}
                let data=try Data(contentsOf:url)
                guard data.count<=8_000_000 else {throw SyncProblem.rejected}
                let value=try JSONDecoder().decode(PersonalBundle.self,from:data)
                guard value.format=="playlog-personal",value.version==1 else {throw SyncProblem.rejected}
                pending=value;confirmImport=true
            } catch {message="无法读取有效备份，原档案未改动。"}
        }
        .alert("合并个人档案？",isPresented:$confirmImport) {
            Button("合并") {
                guard let pending else {return}
                Task {
                    do {message=try await model.importBundle(pending).message}
                    catch {message="未确认导入，请检查文件或稍后重试。不会覆盖已有档案。"}
                    self.pending=nil
                }
            }
            Button("取消",role:.cancel) {pending=nil}
        } message: {
            Text("将新增缺失的 \(pending?.profiles.count ?? 0) 个个人档案和 \(pending?.shelves.count ?? 0) 个智能列表。已有条目和原文件保留。")
        }
    }
}

private extension SmartShelf {
    var summary:String {
        let fields=[platform,progress,collection,search].filter{!$0.isEmpty}
        return fields.isEmpty ? "全部游戏":fields.joined(separator:" · ")
    }
}

struct SmartShelvesView: View {
    @EnvironmentObject private var model:PlayerJournalModel
    @Environment(\.dismiss) private var dismiss
    var current:SmartShelf
    let apply:(SmartShelf)->Void
    @State private var name=""
    @State private var target:SmartShelf?
    @State private var rename=""
    @State private var confirmingRename=false
    @State private var confirmingUpdate=false
    @State private var confirmingRemoval=false
    @State private var message=""
    private func change(_ item:SmartShelf,_ operation:SmartShelfSnapshot.Change) {
        let snapshot=model.shelves
        do {
            let next=try snapshot.changing(item,to:operation)
            Task {
                if await model.saveShelves(next,revision:snapshot.revision) {message="已保存"}
                else {message=model.error}
            }
        } catch SyncProblem.conflict {message="列表内容已变化，请核对后重试。"}
        catch {message="列表名称重复、为空或超过 40 字。"}
    }
    var body: some View {
        List {
            Section("智能列表") {
                LabeledContent("当前筛选",value:current.summary)
                HStack {
                    TextField("列表名称",text:$name)
                    Button("保存当前筛选") {
                        var item=current
                        item.id=UUID().uuidString;item.name=name.trimmingCharacters(in:.whitespacesAndNewlines)
                        let snapshot=model.shelves
                        Task {
                            if await model.saveShelves(snapshot.items+[item],revision:snapshot.revision) {name="";message="已保存"}
                            else {message=model.error}
                        }
                    }.disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || name.count>40 || model.busy)
                }
                ForEach(model.shelves.items) { item in
                    Button {apply(item);dismiss()} label:{
                        VStack(alignment:.leading,spacing:5){
                            Text(item.name).font(.headline)
                            Text(item.summary).font(.caption).foregroundStyle(.secondary)
                        }
                    }.swipeActions(allowsFullSwipe:false) {
                        Button("移除",role:.destructive){target=item;confirmingRemoval=true}
                        Button("重命名"){target=item;rename=item.name;confirmingRename=true}.tint(.indigo)
                    }.contextMenu {
                        Button {target=item;rename=item.name;confirmingRename=true} label:{Label("重命名",systemImage:"pencil")}
                        Button {target=item;confirmingUpdate=true} label:{
                            Label("用当前筛选更新",systemImage:"line.3.horizontal.decrease.circle")
                        }
                        Button(role:.destructive){target=item;confirmingRemoval=true} label:{Label("移除",systemImage:"trash")}
                    }
                }
                if !message.isEmpty {Text(message).font(.caption).foregroundStyle(.secondary)}
            }
            Section("游戏收藏") {
                ForEach(Set(model.profiles.flatMap(\.collections)).sorted(),id:\.self) {tag in
                    Button {apply(SmartShelf(name:tag,platform:"",progress:"",collection:tag,search:""));dismiss()} label:{Label(tag,systemImage:"folder")}
                }
            }
        }.navigationTitle("收藏夹").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
        .alert("重命名智能列表",isPresented:$confirmingRename,presenting:target) { item in
            TextField("列表名称",text:$rename)
            Button("保存"){change(item,.rename(rename))}
            Button("取消",role:.cancel){}
        }
        .alert("用当前筛选更新列表？",isPresented:$confirmingUpdate,presenting:target) { item in
            Button("更新"){change(item,.replaceFilters(current))}
            Button("取消",role:.cancel){}
        } message:{ item in Text("「"+item.name+"」将从「"+item.summary+"」改为「"+current.summary+"」。") }
        .alert("移除此智能列表？",isPresented:$confirmingRemoval,presenting:target) { item in
            Button("移除",role:.destructive){change(item,.remove)}
            Button("取消",role:.cancel){}
        } message:{ _ in Text("游戏记录、个人收藏及标签不会被删除。")}
    }
}

struct JournalBackupView: View {
    private struct BundleV1: Codable {
        let format: String
        let rows: [Session]
    }
    let reload: () -> Void
    @State private var document = PersonalBackupDocument()
    @State private var exporting = false
    @State private var importing = false
    @State private var confirm = false
    @State private var pending: JournalRestorePlan?
    @State private var message = ""

    private func preview(_ url:URL) throws {
        pending = nil
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let properties = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard properties.isRegularFile == true, properties.isSymbolicLink != true,
              let size = properties.fileSize, size <= 32_000_000 else { throw SyncProblem.rejected }
        let data=try Data(contentsOf:url)
        guard data.count<=32_000_000 else { throw SyncProblem.rejected }
        let bundle=try JSONDecoder().decode(BundleV1.self,from:data)
        guard bundle.format=="playlog-local-v1",
              let plan = JournalRestorePlan(backup: bundle.rows, current: try LocalJournal.read()) else {
            throw SyncProblem.rejected
        }
        message = "可新增 \(plan.additions.count) 条 · 相同 \(plan.unchanged) 条 · 冲突保留本机 \(plan.conflicts) 条"
        guard !plan.additions.isEmpty else { return }
        pending = plan
        confirm = true
    }

    private func restore() {
        defer { pending = nil }
        do {
            guard let pending else { return }
            let current = try LocalJournal.read()
            let ids = Set(current.map(\.id))
            let products = Set(current.compactMap(\.libraryProductKey))
            guard ids.isDisjoint(with: pending.additions.map(\.id)),
                  products.isDisjoint(with: pending.additions.compactMap(\.libraryProductKey)) else {
                message = "本机游戏库已变化，请重新预览备份。"
                return
            }
            _ = try LocalJournal.save(pending.additions)
            message = "已新增 \(pending.additions.count) 条，冲突保留本机 \(pending.conflicts) 条。"
            reload()
        } catch { message = "恢复失败，请检查本机档案。" }
    }

    var body: some View {
        Form {
            Section {
                Button("导出本机游戏和场次") {
                    do {
                        let payload=BundleV1(format:"playlog-local-v1",rows:try LocalJournal.read())
                        let data=try JSONEncoder().encode(payload)
                        guard data.count<=32_000_000 else { message="备份超过 32 MB，无法导出";return }
                        document=PersonalBackupDocument(data:data);exporting=true
                    } catch { message="无法读取本机档案。" }
                }
                Button("从文件恢复") { importing=true }
            } footer: { Text("只新增缺失的记录，不覆盖同 ID 的内容。评分、智能列表等请另做个人档案备份。文件含游玩记录及账号别名，请妥善保管。") }
            if !message.isEmpty { Text(message) }
        }.navigationTitle("本机游戏库与场次").toolbar(.hidden,for:.tabBar)
         .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:"PlayLog-local") { result in
            switch result { case .success: message="已导出"; case .failure: message="未完成导出" }
         }
         .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            do { try preview(result.get()) } catch { message="无法识别备份或文件超过 32 MB。未更改本机记录。" }
         }
         .alert("恢复缺失的游戏与场次？", isPresented: $confirm) {
            Button("恢复") { restore() }
            Button("取消", role: .cancel) { pending = nil }
         } message: { Text(message) }
    }
}
