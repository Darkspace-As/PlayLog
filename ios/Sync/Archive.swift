import Foundation
import Security

// Only the window that opened a connection may change the remembered target.
// A later background refresh must never rewrite another window's Keychain item.
struct GameConnection: Equatable {
    let host:String
    let key:String
    let identity:String?

    func matches(host:String,key:String,identity:String?) -> Bool {
        self.host==host && self.key==key && self.identity==identity
    }
}

struct GameConnectionIntent {
    let previous:GameConnection?
    func canPersist(over current:GameConnection?) -> Bool { current==previous }
}

// The proof/cache files use identity (not host) for historical compatibility.
// A second window may read the account, but cannot replay the outbox in parallel.
struct GameSyncLocks {
    private var identities=Set<String>()
    mutating func acquire(_ identity:String) -> Bool { identities.insert(identity).inserted }
    mutating func release(_ identity:String) { identities.remove(identity) }
}

struct SessionDraft:Identifiable {
    let original:Session
    let scope:String?
    let pending:Session?
    var id:String {original.id}

    func enqueue(_ row:Session, in queue:inout [Session], confirmed:[Session]) throws {
        let index=queue.firstIndex(where:{$0.id==row.id})
        if id != row.id {
            guard row.rev==0,index==nil,!confirmed.contains(where:{$0.id==row.id}) else {throw SyncProblem.conflict}
        } else {
            guard index.map({queue[$0]})==pending, row.rev==original.rev else {throw SyncProblem.conflict}
            if let pending {
                guard pending==original else {throw SyncProblem.conflict}
            } else if row.rev>0 {
                guard confirmed.first(where:{$0.id==id})==original else {throw SyncProblem.conflict}
            }
        }
        if let index {queue[index]=row} else {queue.append(row)}
    }
}

enum Archive {
    @MainActor static var syncLocks=GameSyncLocks()
    static func valid(_ identity: String) -> Bool {
        identity.range(of:"^[0-9a-f]{32}$",options:.regularExpression) != nil && identity.count == 32
    }
    static func scope(_ host: String,_ identity: String) -> String { host+"|"+identity }
    private static func url(_ identity: String) -> URL {
        URL.applicationSupportDirectory.appending(path:"playlog-cache-"+identity+".json")
    }
    struct Proof: Codable, Equatable {
        let cursor: Int
        let checkpoint: String
        static let zero = Proof(cursor:0,checkpoint:String(repeating:"0",count:32))
        var valid: Bool { cursor >= 0 && Archive.valid(checkpoint) }
        static func read(_ response: URLResponse,revision: Int) throws -> Proof {
            guard let http = response as? HTTPURLResponse,
                  let raw = http.value(forHTTPHeaderField:"X-PlayLog-Cursor"),
                  let cursor = Int(raw),cursor == revision,
                  let token = http.value(forHTTPHeaderField:"X-PlayLog-Checkpoint") else { throw SyncProblem.rejected }
            let result = Proof(cursor:cursor,checkpoint:token)
            guard result.valid else { throw SyncProblem.rejected }
            return result
        }
    }
    struct Cache: Codable {
        let host: String
        let identity: String
        let rows: [Session]
        let cursor: Int
        let proof: Proof?
        var revision: Int { cursor }
    }
    static func read(_ host: String,_ identity: String) -> Cache {
        let empty = Cache(host:host,identity:identity,rows:[],cursor:0,proof:nil)
        guard valid(identity),let data = try? Data(contentsOf:url(identity)),
              let cache = try? JSONDecoder().decode(Cache.self,from:data),
              cache.host == host,cache.identity == identity,cache.cursor >= 0,
              cache.proof?.valid != false,
              cache.rows.allSatisfy(\.validHistoryEvent),
              Set(cache.rows.map(\.id)).count == cache.rows.count,
              Set(cache.rows.map(\.rev)).count == cache.rows.count else { return empty }
        return cache
    }
    static func write(_ host: String,_ identity: String,_ rows: [Session],cursor:Int,proof:Proof) throws {
        guard valid(identity) else { throw SyncProblem.rejected }
        let target = url(identity)
        try FileManager.default.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(Cache(host:host,identity:identity,rows:rows,cursor:cursor,proof:proof)).write(to:target,options:[.atomic,.completeFileProtection])
    }
    private struct SavedProof: Codable { let host: String; let proof: Proof }
    private static func proofURL(_ identity: String) -> URL {
        URL.applicationSupportDirectory.appending(path:"playlog-proof-"+identity+".json")
    }
    static func storedProof(_ host: String,_ identity: String) -> Proof? {
        guard valid(identity),let data = try? Data(contentsOf:proofURL(identity)),
              let saved = try? JSONDecoder().decode(SavedProof.self,from:data),
              saved.host == host,saved.proof.valid else { return nil }
        return saved.proof
    }
    static func saveProof(_ host: String,_ identity: String,_ proof: Proof) throws {
        guard valid(identity),proof.valid else { throw SyncProblem.rejected }
        let target = proofURL(identity)
        try FileManager.default.createDirectory(at:target.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(SavedProof(host:host,proof:proof)).write(to:target,options:[.atomic,.completeFileProtection])
    }
    static func protectVerified(_ request: inout URLRequest,_ identity: String?,_ proof: Proof?) throws {
        guard let proof else { throw SyncProblem.rejected }
        try protect(&request,identity,proof)
    }
    static func protect(_ request: inout URLRequest,_ identity: String?,_ proof: Proof? = nil) throws {
        guard let identity,valid(identity) else { throw SyncProblem.rejected }
        request.setValue(identity,forHTTPHeaderField:"X-PlayLog-Archive")
        if let proof {
            guard proof.valid else { throw SyncProblem.rejected }
            request.setValue(String(proof.cursor),forHTTPHeaderField:"X-PlayLog-Cursor")
            request.setValue(proof.checkpoint,forHTTPHeaderField:"X-PlayLog-Checkpoint")
        }
    }
    static let query: [String:Any] = [
        kSecClass as String:kSecClassGenericPassword,
        kSecAttrService as String:"app.darkspace.playlog.sync",
        kSecAttrAccount as String:"owner"
    ]
    static func remember(_ host: String,_ key: String,_ identity: String) throws {
        guard valid(identity) else { throw SyncProblem.rejected }
        var q = query
        let data = try JSONEncoder().encode([host,key,identity])
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let result = SecItemUpdate(query as CFDictionary,[kSecValueData as String:data] as CFDictionary)
        if result == errSecItemNotFound {
            guard SecItemAdd(q as CFDictionary,nil) == errSecSuccess else { throw CocoaError(.fileWriteUnknown) }
        } else if result != errSecSuccess { throw CocoaError(.fileWriteUnknown) }
    }
    static func savedConnection() throws -> GameConnection? {
        var q = query
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        let result=SecItemCopyMatching(q as CFDictionary,&item)
        if result==errSecItemNotFound {return nil}
        guard result==errSecSuccess, let data = item as? Data,
              let values = try? JSONDecoder().decode([String].self,from:data),
              values.count==2 || (values.count==3 && valid(values[2])) else {throw SyncProblem.rejected}
        return GameConnection(host:values[0],key:values[1],identity:values.count==3 ? values[2] : nil)
    }
    static func credentials(_ host: String) -> GameConnection? {
        guard let saved=try? savedConnection(),saved.host==host else {return nil}
        return saved
    }
    static func clear(host:String,key:String,identity:String?) throws {
        guard let saved=try savedConnection(),saved.matches(host:host,key:key,identity:identity) else {return}
        guard SecItemDelete(query as CFDictionary)==errSecSuccess else {throw SyncProblem.rejected}
        // Scoped cache and pending queues remain available to their original archive.
    }
}

// Memory-only cloud preparation. Never use this path for removals: those
// must first preserve their original Agent projection receipts.
struct GameJournalUpdate:Sendable {
    struct Source:Sendable {
        let rows:[Session]
        let bytes:Data?
    }
    let prior:Data?
    let bytes:Data
    private init(prior:Data?,bytes:Data) {self.prior=prior;self.bytes=bytes}

    static func applying(_ changes:[Session],to saved:[Session]) throws -> [Session] {
        var index=[String:Session]()
        index.reserveCapacity(saved.count)
        for row in saved {
            try Task.checkCancellation()
            guard index.updateValue(row,forKey:row.id)==nil else {throw SyncProblem.rejected}
        }
        for var row in changes {
            try Task.checkCancellation()
            let previous=index[row.id]?.rev ?? 0
            guard previous==row.rev,previous>=0,previous<Int.max else {throw SyncProblem.conflict}
            row.rev=previous+1
            if row.deleted==true {index.removeValue(forKey:row.id)}
            else {index[row.id]=row}
        }
        return index.values.sorted {$0.start==$1.start ? $0.id<$1.id:$0.start>$1.start}
    }
    static func prepare(_ changes:[Session],source:Source) throws -> (rows:[Session],write:Self) {
        guard !changes.isEmpty,Set(changes.map(\.id)).count==changes.count,
              changes.allSatisfy({$0.deleted != true && $0.rev>=0 && $0.rev<Int.max-1})
        else {throw TransferFailure.invalid}
        let rows=try applying(changes,to:source.rows)
        guard rows.count<=100_000 else {throw TransferFailure.large}
        try Task.checkCancellation()
        let bytes=try JSONEncoder().encode(rows)
        // Local JSON can escape every slash. The portable limit is checked
        // separately against the merged packet including the other stores.
        guard bytes.count<=MobileTransfer.limit*2 else {throw TransferFailure.large}
        return (rows,Self(prior:source.bytes,bytes:bytes))
    }
}

// Independent from the disposable server cache, including on disconnect.
enum LocalJournal {
    static let url = URL.applicationSupportDirectory.appending(path:"playlog-local.json")

    private static func decode(_ data:Data) throws -> [Session] {
        let rows=try JSONDecoder().decode([Session].self,from:data)
        guard Set(rows.map(\.id)).count==rows.count else {throw SyncProblem.rejected}
        return rows
    }
    static func read() throws -> [Session] {
        do {return try decode(Data(contentsOf:url))}
        catch let failure as NSError where failure.domain == NSCocoaErrorDomain && failure.code == NSFileReadNoSuchFileError { return [] }
    }
    static func cloudSource() throws -> GameJournalUpdate.Source {
        let bytes=try TransferDisk.readIfPresent(url,limit:MobileTransfer.limit*2)
        return GameJournalUpdate.Source(rows:try bytes.map(decode) ?? [],bytes:bytes)
    }
    static func publishCloud(_ update:GameJournalUpdate,authorize:() throws -> Void) throws {
        do {try TransferDisk.verify(url,expected:update.prior)}
        catch TransferFailure.changedFile {throw SyncProblem.conflict}
        catch TransferFailure.large {throw SyncProblem.conflict}
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try Task.checkCancellation()
        try authorize()
        try update.bytes.write(to:url,options:[.atomic,.completeFileProtection])
    }
    static func save(_ changes: [Session]) throws -> [Session] {
        let saved = try read()
        let result=try GameJournalUpdate.applying(changes,to:saved)
        // Record deterministic Agent IDs before a successful deletion can
        // remove the last local evidence of an already projected session.
        // This does not change normal rows or the mobile wire format.
        if changes.contains(where:{$0.deleted == true && ProjectionReceiptBackup.validID($0.id)}) {
            try ProjectionReceiptStore.local.rememberRemoved(changes,existing:saved)
        }
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(result).write(to:url,options:[.atomic,.completeFileProtection])
        return result
    }
}

// Pending writes are independent of server cache and survive disconnect.
// Queues use the verified archive identity and host, never the address alone.
enum PendingJournal {
    static let url = URL.applicationSupportDirectory.appending(path:"playlog-outbox.json")
    private static func all() throws -> [String:[Session]] {
        do {
            let queues = try JSONDecoder().decode([String:[Session]].self,from:Data(contentsOf:url))
            guard queues.values.allSatisfy({ Set($0.map(\.id)).count == $0.count }) else { throw SyncProblem.rejected }
            return queues
        } catch let failure as NSError where failure.domain == NSCocoaErrorDomain && failure.code == NSFileReadNoSuchFileError { return [:] }
    }
    static func read(_ host:String) throws -> [Session] { try all()[host] ?? [] }
    static func otherCount(host:String,scope:String) throws -> Int {
        try all().filter { $0.key == host || ($0.key.hasPrefix(host+"|") && $0.key != scope) }.values.reduce(0) { $0+$1.count }
    }
    static func adoptLegacy(host:String,identity:String) throws -> [Session] {
        guard Archive.valid(identity) else { throw SyncProblem.rejected }
        var queues = try all()
        let target = Archive.scope(host,identity)
        var rows = queues[target] ?? []
        let legacy = queues[host] ?? []
        guard Set(rows.map(\.id)).isDisjoint(with:Set(legacy.map(\.id))) else { throw SyncProblem.conflict }
        rows.append(contentsOf:legacy)
        queues[target] = rows
        queues[host] = nil
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(queues).write(to:url,options:[.atomic,.completeFileProtection])
        return rows
    }
    static func update(_ host:String,_ change:(inout [Session]) throws -> Void) throws -> [Session] {
        var queues = try all()
        var rows = queues[host] ?? []
        try change(&rows)
        queues[host] = rows.isEmpty ? nil : rows
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(queues).write(to:url,options:[.atomic,.completeFileProtection])
        return rows
    }
}
