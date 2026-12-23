import Foundation
import CryptoKit

// An explicitly requested, conservative copy into the old local journal.
// The original PC records remain exact (milliseconds, observed versus wall
// time, per-device identity); no server import, owned-library entry or account
// is manufactured. Local manual edits/deletions are not overwritten.
@MainActor enum AgentProjection {
    private static let receiptURL=URL.applicationSupportDirectory.appending(path:"playlog-agent-projection-v1.json")
    private static func receipts(at url:URL) throws -> Set<String> {
        do {
            let rows=try JSONDecoder().decode(Set<String>.self,from:Data(contentsOf:url))
            try agentRequire(rows.count<=100000 && rows.allSatisfy{$0.hasPrefix("agent-") && agentSHA(String($0.dropFirst(6)))},"兼容场次回执无效")
            return rows
        } catch let e as NSError where e.domain==NSCocoaErrorDomain &&
            (e.code==NSFileReadNoSuchFileError || e.code==NSFileNoSuchFileError){return []}
    }
    static func plan(device:String,game:AgentGame,archive:AgentDeviceArchive,existing:[Session],receipts known:Set<String>?=nil) throws -> [Session] {
        let projected=try known ?? receipts(at:receiptURL)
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
        let sessions=archive.sessions.values.map(\.row).filter{$0.game_id==game.id && $0.exactLegacy}.sorted{
            $0.start_ms==$1.start_ms ? $0.id<$1.id : $0.start_ms<$1.start_ms
        }
        for item in sessions {
            let id="agent-"+agentHash(Data((device+":"+item.id).utf8))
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
        let original=try receipts(at:receiptURL)
        var stored=original
        // Also record already-present deterministic IDs so a later local
        // deletion is never undone by another manual projection.
        stored.formUnion(existing.map(\.id).filter{$0.hasPrefix("agent-") && agentSHA(String($0.dropFirst(6)))})
        let changes=try plan(device:device,game:game,archive:archive,existing:existing,receipts:stored)
        guard !changes.isEmpty else {
            if stored != original {try JSONEncoder().encode(stored).write(to:receiptURL,options:[.atomic,.completeFileProtection])}
            return 0
        }
        try agentRequire(stored.count+changes.count<=100000,"兼容场次回执已达上限")
        _=try LocalJournal.save(changes)
        stored.formUnion(changes.map(\.id))
        do {try JSONEncoder().encode(stored).write(to:receiptURL,options:[.atomic,.completeFileProtection])}
        catch {throw AgentImportError.invalid("场次已保存，但兼容回执写入失败。请先核对本机记录后重试；不会覆盖已有记录。")}
        return changes.count
    }
}
