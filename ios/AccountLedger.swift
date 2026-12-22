import Foundation
import CryptoKit

enum LibrarySite: String, Codable, CaseIterable {
    case steam = "Steam", epic = "Epic", gog = "GOG", nintendo = "Switch", psn = "PSN", xbox = "Xbox"
    var console: Bool { self == .psn || self == .xbox || self == .nintendo }
}

struct Candidate: Codable, Identifiable, Equatable {
    let title, appId: String
    var cover: String
    var minutes: Int?
    var earned: Int?
    var total: Int?
    var id: String { appId }
    var valid:Bool {
        !title.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && title.count<=300 &&
        appId.range(of:"^[A-Za-z0-9_.:-]{1,200}$",options:.regularExpression) != nil &&
        (0...100_000_000).contains(minutes ?? 0) && (0...100000).contains(earned ?? 0) &&
        (0...100000).contains(total ?? 0) && (total == nil || (earned ?? 0) <= (total ?? 0)) &&
        cover.count<=2000 && (cover.isEmpty || URL(string:cover)?.scheme=="https")
    }
}

struct BrowserProfile: Codable, Identifiable {
    let site: LibrarySite
    let alias: String
    let id: UUID
    var lastRead: Date?
    var count: Int?
    var nickname:String?
    var portrait:Data?
    var externalID:String?
    var remoteName:String?
    var games:[Candidate]?
    var lastAttempt:Date?
    var lastImport:Date?
    var issue:String?
    var automatic:Bool?
    var selectedIDs:Set<String>?
    var transferID:String?
    var display:String {
        for name in [nickname,remoteName,externalID] {
            if let name,!name.isEmpty { return name }
        }
        return alias
    }
    var library:[Candidate] {games ?? []}
    var checked:Set<String> { selectedIDs ?? Set(library.map(\.id)) }
    var status:String {
        if let issue {return issue}
        if let read=lastRead {return "上次读取 "+read.formatted(date:.abbreviated,time:.shortened)}
        return "尚未读取游戏"
    }
    mutating func receive(_ rows:[Candidate], owner:String?=nil, name:String?=nil, now:Date=Date()) throws {
        guard rows.count<=10000, !rows.isEmpty, rows.allSatisfy(\.valid),Set(rows.map(\.id)).count==rows.count else {throw LedgerError.invalid}
        if let owner, let old=externalID, owner != old {throw LedgerError.identity}
        if let owner {externalID=owner}
        if let name,!name.isEmpty {remoteName=String(name.prefix(64))}
        var merged=library
        var positions=Dictionary(uniqueKeysWithValues:merged.enumerated().map{($0.element.id,$0.offset)})
        var checkedIDs=checked
        for var game in rows {
            if let i=positions[game.id] {
                let old=merged[i]
                if game.cover.isEmpty {game.cover=old.cover}
                game.minutes=game.minutes ?? old.minutes
                if game.earned==nil && game.total==nil {game.earned=old.earned;game.total=old.total}
                merged[i]=game
            } else {
                checkedIDs.insert(game.id)
                positions[game.id]=merged.count
                merged.append(game)
            }
        }
        guard merged.count<=10000 else {throw LedgerError.invalid}
        games=merged;selectedIDs=checkedIDs;lastAttempt=now;lastRead=now;count=rows.count;issue=nil
    }
    func additions(existing:[Session],onlyKnown:Bool=false,observed:[Candidate]?=nil) -> [Session] {
        var previous=[String:Session]()
        for row in existing where row.kind=="library" && row.platform==site.rawValue && row.account==alias {
            if let app=row.appId {previous[app]=row}
        }
        let selection=checked
        var changes=[Session]()
        for game in (observed ?? library) where selection.contains(game.id) {
            if var row=previous[game.id] {
                let old=row
                row.title=game.title
                if !game.cover.isEmpty {row.cover=game.cover}
                if let minutes=game.minutes {row.minutes=minutes}
                if row != old {changes.append(row)}
            } else if !onlyKnown {
                let input=Data([site.rawValue,alias,game.id].joined(separator:"\u{0}").utf8)
                let hash=SHA256.hash(data:input).map{String(format:"%02x",$0)}.joined()
                changes.append(Session(id:"lib-"+hash,title:game.title,platform:site.rawValue,device:"导入",
                    start:0,end:0,rev:0,account:alias,cover:game.cover,kind:"library",appId:game.id,minutes:game.minutes))
            }
        }
        return changes
    }
}

// Keep the rows actually observed in this request separate from the durable
// library. Missing games and missing fields must not roll back a newer import.
struct AccountReading {
    let profile:BrowserProfile
    let rows:[Candidate]
    init(_ previous:BrowserProfile,rows:[Candidate],owner:String?,name:String?) throws {
        var copy=previous
        try copy.receive(rows,owner:owner,name:name)
        self.profile=copy
        self.rows=rows
    }
    func updates(existing:[Session])->[Session] {
        profile.additions(existing:existing,onlyKnown:true,observed:rows)
    }
}

enum LedgerError:Error { case invalid,identity,stale }
struct AccountLedger {
    struct Book:Codable {
        let version:Int
        var revision:Int
        var accounts:[BrowserProfile]
        func validate() throws {
            guard version==1,revision>=0,revision<Int.max,Set(accounts.map(\.id)).count==accounts.count,
                  Set(accounts.map{[$0.site.rawValue,$0.alias]}).count==accounts.count else {throw LedgerError.invalid}
            for a in accounts {
                guard !a.alias.isEmpty, a.library.count<=10000, a.library.allSatisfy(\.valid),
                      Set(a.library.map(\.id)).count==a.library.count else {throw LedgerError.invalid}
            }
        }
    }
    let scope:String
    var directory:URL = .applicationSupportDirectory
    var file:URL {directory.appendingPathComponent("accounts-"+SHA256.hash(data:Data(scope.utf8)).map{String(format:"%02x",$0)}.joined()+".json")}
    func read() throws -> Book {
        let book=try JSONDecoder().decode(Book.self,from:Data(contentsOf:file))
        try book.validate()
        return book
    }
    func load(defaults:UserDefaults = .standard) throws -> Book {
        do {return try read()} catch let failure as NSError where failure.domain == NSCocoaErrorDomain && failure.code == NSFileReadNoSuchFileError {}
        let key="site.profiles.v1."+scope
        var profiles=try defaults.data(forKey:key).map{try JSONDecoder().decode([BrowserProfile].self,from:$0)} ?? []
        for (site,prefix) in [(LibrarySite.psn,"psn.id."),(.xbox,"xbox.id.")] {
            if let player=defaults.string(forKey:prefix+scope),!player.isEmpty {
                profiles.append(BrowserProfile(site:site,alias:site.rawValue+"1",id:UUID(),externalID:player))
            }
        }
        let book=Book(version:1,revision:0,accounts:profiles)
        try write(book)
        let loaded=try read()
        defaults.removeObject(forKey:key)
        for prefix in ["psn.id.","xbox.id."] {defaults.removeObject(forKey:prefix+scope)}
        return loaded
    }
    func commit(_ profiles:[BrowserProfile],at revision:Int) throws -> Int {
        let current=try read()
        guard current.revision==revision else {throw LedgerError.stale}
        let next=Book(version:1,revision:revision+1,accounts:profiles)
        try write(next)
        return next.revision
    }
    private func write(_ book:Book) throws {
        try book.validate()
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        let data=try JSONEncoder().encode(book)
        #if os(iOS)
        try data.write(to:file,options:[.atomic,.completeFileProtection])
        #else
        try data.write(to:file,options:.atomic)
        #endif
    }
}

// The account screen owns the work. Pull-to-refresh bypasses the normal
// interval, but never refreshes a profile without the player's opt-in.
extension BrowserProfile {
    func steamRefreshDue(now:Date,manual:Bool) -> Bool {
        guard site == .steam, automatic==true,let owner=externalID,
              owner.range(of:"^(profiles|id)/[A-Za-z0-9_-]+$",options:.regularExpression) != nil else {return false}
        guard let lastAttempt else {return true}
        let elapsed=now.timeIntervalSince(lastAttempt)
        return elapsed<0 || elapsed >= (manual ? 10 : (issue==nil ? 1800 : 300))
    }
}
