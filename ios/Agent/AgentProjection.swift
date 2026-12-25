import Foundation
import CryptoKit

/// Receipt IDs are only for deterministic PC -> local journal projection.
/// They are not deletion events and must not suppress explicit mobile backup
/// imports. Keep the existing bare JSON array on disk for old installations.
struct ProjectionReceiptBackup: Codable {
    static let limit=8_000_000
    static let maxIDs=100000
    var format="playlog-agent-projection-receipts"
    var version=1
    let ids:[String]

    static func validID(_ id:String)->Bool {
        id.hasPrefix("agent-") && agentSHA(String(id.dropFirst(6)))
    }
    static func checked(_ ids:[String]) throws -> Set<String> {
        let set=Set(ids)
        try agentRequire(ids.count<=maxIDs && set.count==ids.count && ids.allSatisfy(validID),"兼容场次回执无效或超过上限")
        return set
    }
    static func combined(_ existing:Set<String>,_ incoming:Set<String>) throws -> Set<String> {
        let merged=existing.union(incoming)
        try agentRequire(merged.count<=maxIDs && merged.allSatisfy(validID),"兼容场次回执无效或超过上限")
        return merged
    }
    static func make(_ ids:Set<String>) throws -> Self {
        let sorted=ids.sorted()
        _=try checked(sorted)
        return Self(ids:sorted)
    }
    func encode() throws -> Data {
        try agentRequire(format=="playlog-agent-projection-receipts" && version==1,"不支持的兼容回执备份")
        _=try Self.checked(ids)
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        let data=try encoder.encode(Self(ids:ids.sorted()))
        try agentRequire(data.count<=Self.limit,"回执备份超过 8 MB")
        return data
    }
    static func decode(_ data:Data) throws -> Self {
        try agentRequire(data.count<=limit,"回执备份超过 8 MB")
        guard let raw=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              Set(raw.keys)==["format","version","ids"] else {throw AgentImportError.invalid("回执备份字段无效")}
        let value=try JSONDecoder().decode(Self.self,from:data)
        try agentRequire(value.format=="playlog-agent-projection-receipts" && value.version==1,"不支持的兼容回执备份")
        return try make(checked(value.ids))
    }
}

struct ProjectionReceiptStore {
    static var local:Self {Self(url:URL.applicationSupportDirectory.appending(path:"playlog-agent-projection-v1.json"))}
    let url:URL

    func read() throws -> Set<String> {
        do {
            // Fresh attributes lookup does not follow a dangling symlink.
            let attributes=try FileManager.default.attributesOfItem(atPath:url.path)
            let size=(attributes[.size] as? NSNumber)?.intValue
            try agentRequire((attributes[.type] as? FileAttributeType) == .typeRegular &&
                (size.map{$0>0 && $0<=ProjectionReceiptBackup.limit} ?? false),"兼容回执文件无效")
            let data=try Data(contentsOf:url)
            try agentRequire(data.count<=ProjectionReceiptBackup.limit,"兼容回执文件超过 8 MB")
            return try ProjectionReceiptBackup.checked(JSONDecoder().decode([String].self,from:data))
        }catch let e as NSError where e.domain==NSCocoaErrorDomain &&
            (e.code==NSFileReadNoSuchFileError || e.code==NSFileNoSuchFileError){return []}
    }
    func snapshot(existing:[Session]) throws -> Set<String> {
        try ProjectionReceiptBackup.combined(read(),Set(existing.map(\.id).filter(ProjectionReceiptBackup.validID)))
    }
    /// Append only. An optional baseline prevents applying a stale preview.
    /// Callers run synchronously with the local journal on the main actor.
    @discardableResult func append(_ ids:Set<String>,expected:Set<String>?=nil) throws -> Int {
        let before=try read()
        if let expected,expected != before {throw AgentImportError.stale}
        let merged=try ProjectionReceiptBackup.combined(before,ids)
        guard merged != before else {return 0}
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(merged.sorted()).write(to:url,options:[.atomic,.completeFileProtection])
        return merged.count-before.count
    }
    /// Remember an existing deterministic record before deleting it. A later
    /// journal write failure leaves its receipt harmlessly in place.
    func rememberRemoved(_ changes:[Session],existing:[Session]) throws {
        let existingIDs=Set(existing.map(\.id))
        let removed=Set(changes.filter{$0.deleted==true && existingIDs.contains($0.id)}.map(\.id).filter(ProjectionReceiptBackup.validID))
        if !removed.isEmpty {try append(removed)}
    }
}

func agentProjectionID(_ device:String,_ session:String)->String {
    "agent-"+agentHash(Data((device+":"+session).utf8))
}

// Never use a display name or a bare store ID for cross-archive joins.
struct AgentShelfIdentity {
    private let products:Set<[String]>
    private let local:Set<[String]>
    private let active:Set<String>
    init(_ entries:[Session]) {
        let rows=entries.filter{$0.deleted != true}
        active=Set(rows.filter(\.countsAsPlay).map(\.id))
        products=Set(rows.compactMap { row -> [String]? in
            guard ["Steam","Epic","GOG","Xbox","Amazon"].contains(row.platform),
                  let app=row.appId,!app.isEmpty else{return nil}
            return [row.platform,app]
        })
        local=Set(rows.filter{$0.platform=="本地"}.map{[$0.device,$0.appId ?? ""]})
    }
    func matches(provider:String,product:String,profile:String?)->Bool {
        (profile ?? "").isEmpty && products.contains([provider,product])
    }
    func matches(device:String,game:String)->Bool {
        local.contains(["Agent-"+device,"agent-"+game])
    }
    func copyCounts(_ ids:Set<String>,receipts:Set<String>)->(present:Int,receiptOnly:Int) {
        (ids.intersection(active).count,ids.intersection(receipts).subtracting(active).count)
    }
}

// An explicitly requested, conservative copy into the old local journal.
// The original PC records remain exact (milliseconds, observed versus wall
// time, per-device identity); no server import, owned-library entry or account
// is manufactured. Local manual edits/deletions are not overwritten.
@MainActor enum AgentProjection {
    static func plan(device:String,game:AgentGame,archive:AgentDeviceArchive,existing:[Session],receipts known:Set<String>?=nil) throws -> [Session] {
        let projected=try known ?? ProjectionReceiptStore.local.read()
        let ids=Set(existing.map(\.id)).union(projected)
        let products=archive.products.values.map(\.row).filter{$0.game_id==game.id && ["Steam","Epic","GOG"].contains($0.provider)}
        let unique=Set(products.map{[$0.provider,$0.product_id]})
        let official=unique.count==1 ? unique.first:nil
        let platform=official?.first ?? "本地"
        let app=official?.last ?? "agent-"+game.id
        // Conservatively avoid overlapping prior local records (possibly
        // mirrored from another device); an overlap remains in PC archive.
        var intervals=[(Int,Int)]()
        for row in existing.filter(\.countsAsPlay).sorted(by:{$0.start<$1.start}) {
            if let last=intervals.last,last.1>=row.start {
                intervals[intervals.count-1].1=max(last.1,row.end)
            } else {intervals.append((row.start,row.end))}
        }
        var cursor=0,lastEnd=0,result=[Session]()
        let rows: [AgentObservedSession] = archive.sessions.values.map(\.row)
        let eligible = rows.filter { $0.game_id == game.id && $0.exactLegacy }
        let sessions = eligible.sorted { lhs, rhs in
            if lhs.start_ms == rhs.start_ms { return lhs.id < rhs.id }
            return lhs.start_ms < rhs.start_ms
        }
        for item in sessions {
            let id=agentProjectionID(device,item.id)
            if ids.contains(id) {continue}
            let start=Int(item.start_ms/1000),end=Int(item.end_ms/1000)
            while cursor<intervals.count && intervals[cursor].1<=start {cursor+=1}
            guard start>=lastEnd,cursor>=intervals.count || intervals[cursor].0>=end else {continue}
            result.append(Session(id:id,title:game.title,platform:platform,device:"Agent-"+device,
                                  start:start,end:end,rev:0,account:nil,appId:app))
            lastEnd=end
        }
        try agentRequire(existing.count+result.count<=100000,"旧式本机记录已达上限")
        return result
    }
    static func add(device:String,game:AgentGame,archive:AgentDeviceArchive) throws -> Int {
        let existing=try LocalJournal.read()
        let store=ProjectionReceiptStore.local
        let stored=try store.snapshot(existing:existing)
        let changes=try plan(device:device,game:game,archive:archive,existing:existing,receipts:stored)
        let next=try ProjectionReceiptBackup.combined(stored,Set(changes.map(\.id)))
        // Existing IDs are safe to record before saving any new sessions.
        try store.append(stored)
        guard !changes.isEmpty else {return 0}
        _=try LocalJournal.save(changes)
        do {try store.append(next)}
        catch {throw AgentImportError.invalid("场次已保存，但兼容回执写入失败。请先核对本机记录后重试；不会覆盖已有记录。")}
        return changes.count
    }
}
