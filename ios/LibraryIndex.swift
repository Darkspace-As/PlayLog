import Foundation

/// Keep per-version identities independent of the player's display groups.
struct RecordingChoice: Identifiable {
    struct Key: Hashable {
        let game: PersonalIdentity
        let account: String
    }

    let id: Key
    let game: Session
    let lastPlayed: Int
    let keywords: String

    static func catalog(_ rows: [Session]) -> [Self] {
        guard !Task.isCancelled else {return []}
        let live = rows.filter { $0.deleted != true && ($0.kind == "library" || $0.countsAsPlay) }
        let grouped = Dictionary(grouping: live) {
            Key(game: PersonalIdentity($0), account: $0.account ?? "")
        }
        return grouped.compactMap { key, versions -> Self? in
            guard !Task.isCancelled else {return nil}
            let recent = versions.filter(\.countsAsPlay).max { $0.end < $1.end }
            guard var game = versions.first(where: { $0.kind == "library" }) ?? recent else { return nil }
            if game.cover?.isEmpty != false {
                game.cover = versions.compactMap(\.cover).first { !$0.isEmpty }
            }
            let fields = [game.title, game.platform, key.account, game.appId ?? ""]
            return Self(id:key, game:game, lastPlayed:recent?.end ?? 0,
                        keywords:fields.joined(separator:" "))
        }.sorted {
            if $0.lastPlayed != $1.lastPlayed { return $0.lastPlayed > $1.lastPlayed }
            let order = $0.game.title.localizedStandardCompare($1.game.title)
            return order == .orderedSame ? $0.game.id < $1.game.id : order == .orderedAscending
        }
    }

    /// Public store selection is a game reference, never an ownership or account
    /// assertion. The existing draft keeps its ID, interval, note and revision.
    static func publicSteam(id:Int,title:String,cover:String?) -> Self? {
        guard id>0,id<=Int(UInt32.max),!title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {return nil}
        let row=Session(id:"steam-catalogue-\(id)",title:title,platform:"Steam",device:"",start:0,end:0,rev:0,
                        cover:cover,appId:String(id))
        return Self(id:Key(game:PersonalIdentity(row),account:""),game:row,lastPlayed:0,keywords:title)
    }

    func apply(to draft: inout Session) {
        draft.title = game.title
        draft.platform = game.platform
        draft.appId = game.appId
        draft.account = game.account
        draft.cover = game.cover
    }
}

extension Session {
    mutating func editGame(title newTitle: String, platform newPlatform: String) {
        guard title != newTitle || platform != newPlatform else { return }
        if platform != newPlatform { account = nil }
        if appId != nil || platform != newPlatform { cover = nil }
        title = newTitle
        platform = newPlatform
        appId = nil
    }
}

/// One identity map per library revision. Never rebuild the map inside a sort
/// comparator, a row label, or a search predicate.
struct VersionIndex {
    struct Input: Equatable {
        let entries: [Session]
        let snapshot: GroupSnapshot
    }
    struct Choice: Identifiable {
        let id: String
        let members: Set<GroupMember>
        let title: String
        let platforms: String
        let cover: String
        let steam: Int?
        let keywords: String
    }
    let source: Input
    let choices: [Choice]

    init(_ source: Input) {
        self.source = source
        let rows = source.entries.filter { $0.deleted != true }
        let identity = GameIdentity(rows, links: source.snapshot.groups)
        choices = identity.groups(rows).compactMap { key, versions -> Choice? in
            guard !Task.isCancelled else {return nil}
            let members = Set(versions.compactMap { identity.member($0) })
            guard !members.isEmpty else { return nil }
            let title = identity.title(versions)
            let platforms = Set(versions.map(\.platform)).sorted().joined(separator:" · ")
            let steam = members.first { $0.platform == "steam" }.flatMap { Int($0.appId) }
            let cover = versions.lazy.compactMap(\.cover).first { $0.hasPrefix("https://") } ?? ""
            let names = Set(versions.map { $0.title + " " + $0.platform })
            return Choice(id:key, members:members, title:title, platforms:platforms, cover:cover,
                          steam:steam, keywords:title+" "+names.joined(separator:" "))
        }.sorted {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
    }

    func matching(_ query:String) -> [Choice] {
        let text = query.trimmingCharacters(in:.whitespacesAndNewlines)
        return text.isEmpty ? choices : choices.filter { $0.keywords.localizedCaseInsensitiveContains(text) }
    }

    func merging(_ selection:[String]) -> [GameGroup]? {
        let keys = Set(selection)
        guard keys.count >= 2, keys.count == selection.count else { return nil }
        let selected = choices.filter { keys.contains($0.id) }
        guard selected.count == keys.count, let first = selected.first(where: { $0.id == selection.first }) else { return nil }
        var members = Set(selected.flatMap(\.members))
        let remaining = source.snapshot.groups.filter { group in
            if keys.contains("group:"+group.id) {
                members.formUnion(group.members)
                return false
            }
            return true
        }
        guard members.count >= 2 else { return nil }
        let combined = GameGroup(id:UUID().uuidString, title:first.title, members:members.sorted {
            ($0.platform,$0.appId) < ($1.platform,$1.appId)
        })
        return remaining + [combined]
    }
}
