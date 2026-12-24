"""Opt-in Swift Foundation tests for Games. No app, credentials, or live archives.

Run from the repository with python3 -m tests.integration.game_recovery.
Extract complete, unmodified declarations from the iOS sources so a Linux
Swift toolchain can exercise them without SwiftUI, Keychain or CryptoKit.
"""
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[2] / "ios"


def declaration(file, start):
    source = (ROOT / file).read_text(encoding="utf-8")
    offset = source.index("\n" + start) + 1
    end = source.index("\n}", offset) + 2
    return source[offset:end]


def main():
    parts = [
        (ROOT / "Session.swift").read_text(encoding="utf-8"),
        declaration("Library/Editor.swift", "enum SyncProblem:"),
        *(declaration("Library/SteamAchievements.swift", start) for start in (
            "struct SteamAchievement:", "enum AchievementRate:", "enum SteamAchievementQuery ",
            "struct AchievementSnapshot:",
        )),
        *(declaration("Sync/Archive.swift", start) for start in (
            "struct GameConnection:", "struct GameConnectionIntent ",
            "struct GameSyncLocks ", "struct SessionDraft:",
        )),
        *(declaration("Journal/PlayerJournal.swift", start) for start in (
            "struct PersonalIdentity:", "struct PersonalChallenge:", "struct PersonalProfile:",
            "struct SmartShelf:", "struct SmartShelfSnapshot:", "extension SmartShelfSnapshot ",
            "struct PersonalCache:", "struct PersonalCacheStore ",
        )),
        declaration("Library/GameGroups.swift", "struct GroupMember:"),
        declaration("Library/GameGroups.swift", "struct GameGroup:"),
        declaration("Library/GameGroups.swift", "struct GroupSnapshot:"),
        declaration("Library/GameGroups.swift", "struct GroupSnapshotCache "),
        declaration("Sync/MobileTransfer.swift", "enum TransferFailure:"),
        declaration("Sync/FolderSync.swift", "enum TransferDisk "),
        declaration("Sync/FolderSync.swift", "struct OutgoingReceipt "),
        declaration("App/HelpCenter.swift", "struct GameDiagnosticLog "),
        declaration("App/HelpCenter.swift", "struct GameHelpTopic:"),
        declaration("Design/NavigationGlyph.swift", "enum NavigationGlyph:"),
        declaration("Design/NavigationGlyph.swift", "extension NavigationGlyph "),
        declaration("Design/NavigationGlyph.swift", "enum PlayLogTabPolicy "),
        declaration("Agent/AgentZIP.swift", "enum AgentImportError:"),
        declaration("Agent/AgentZIP.swift", "func agentRequire("),
        declaration("Agent/AgentZIP.swift", "func agentSHA("),
        declaration("Agent/AgentProjection.swift", "struct ProjectionReceiptBackup:"),
        declaration("Agent/AgentProjection.swift", "struct ProjectionReceiptStore "),
        declaration("Agent/AgentProjection.swift", "struct AgentShelfIdentity "),
        r"""
#if os(Linux)
// Only the explicit temporary URL initializer may be used in these tests.
extension URL {
    static var applicationSupportDirectory: URL { fatalError("unexpected production path") }
}
#endif
let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: temp) }
func check(_ passed: Bool) { precondition(passed) }
func rejects(_ operation: () throws -> Void) {
    do { try operation(); fatalError("unexpected success") } catch {}
}
let shelfIdentity=AgentShelfIdentity([
    Session(id:"copy",title:"重名",platform:"Steam",device:"Agent-D",start:100,end:101,rev:0,appId:"42"),
    Session(id:"local",title:"重名",platform:"本地",device:"Agent-D",start:100,end:101,rev:0,appId:"agent-g"),
    Session(id:"gone",title:"重名",platform:"Epic",device:"Agent-D",start:100,end:101,rev:0,deleted:true,appId:"42")
])
check(shelfIdentity.matches(provider:"Steam",product:"42",profile:nil))
check(!shelfIdentity.matches(provider:"Epic",product:"42",profile:nil))
check(!shelfIdentity.matches(provider:"Steam",product:"42",profile:"private"))
check(!shelfIdentity.matches(provider:"Steam",product:"042",profile:nil))
check(shelfIdentity.matches(device:"D",game:"g") && !shelfIdentity.matches(device:"E",game:"g"))
let copies=shelfIdentity.copyCounts(["copy","copy","gone","uncopied"],receipts:["copy","gone","unrelated"])
check(copies.present==1 && copies.receiptOnly==1)
print("PASS: PC shelf exact provider, device and game IDs, distinguish current copies from removed copies")
let help=GameHelpTopic.all
check(Set(help.map(\.id)).count==5 && help.count==5)
check(help.allSatisfy { !$0.questions.isEmpty && $0.matches("  ").count==$0.questions.count })
check(help.flatMap{$0.matches("资料 epic  订单")}.count==1)
check(help.flatMap{$0.matches("增量包 pc  前序")}.count==1)
check(help.flatMap{$0.matches("未知词组不存在")}.isEmpty)
check(help.flatMap{$0.matches("商品 ID")}.count==1)
print("PASS: five help categories, localized multi-term question and answer search")
check(NavigationGlyph.moved(.today,in:"",by:-1)==nil)
check(NavigationGlyph.moved(.profile,in:"",by:1)==nil)
check(NavigationGlyph.moved(.profile,in:"",by:Int.min)==nil)
let reordered=NavigationGlyph.moved(.profile,in:"invalid",by:-1)!
check(NavigationGlyph.ordered(reordered)==[.today,.discover,.library,.profile,.footprint])
check(NavigationGlyph.ordered(NavigationGlyph.moved(.profile,in:reordered,by:1)!)==NavigationGlyph.standard)
check([0,1,2,3,2,1,0].map{PlayLogTabPolicy.hidesTabBar(rootDepth:$0)}==[false,true,true,true,true,true,false])
print("PASS: tab order boundaries, round trip and native tab visibility over a three-level path")
let old = Data(repeating: 1, count: 32)
let new = Data(repeating: 2, count: 32)
let other = Data(repeating: 3, count: 32)
let url = temp.appendingPathComponent("outgoing.json")
let receipt = OutgoingReceipt(url: url, device: UUID())
check(try receipt.permits(nil, legacy: nil))
check(try !receipt.permits(nil, legacy: old))
rejects { try receipt.stage(previous:old,intended:Data()) }
let file = temp.appendingPathComponent("file.json")
let link = temp.appendingPathComponent("link.json")
let large = Data(repeating:42,count:530_000)
try large.write(to:file)
check(try TransferDisk.read(file,limit:large.count)==large)
rejects { _ = try TransferDisk.read(file,limit:large.count-1) }
rejects { _ = try TransferDisk.read(temp,limit:large.count) }
try FileManager.default.createSymbolicLink(at:link,withDestinationURL:file)
rejects { _ = try TransferDisk.readIfPresent(link,limit:large.count) }
try FileManager.default.removeItem(at:file)
rejects { _ = try TransferDisk.readIfPresent(link,limit:large.count) }
check(try TransferDisk.readIfPresent(file,limit:large.count)==nil)
try Data().write(to:file)
rejects { _ = try TransferDisk.read(file,limit:large.count) }
print("PASS: bounded multi-chunk reads, missing, empty, oversize, directory, links and dangling links")
check(try receipt.permits(old, legacy: old))
check(try !receipt.permits(other, legacy: old))
try receipt.stage(previous: old, intended: new)
check(try receipt.permits(old, legacy: nil))
check(try receipt.permits(new, legacy: old))
check(try !receipt.permits(other, legacy: other))
check(try !receipt.permits(nil, legacy: nil))
rejects { _ = try OutgoingReceipt(url: url, device: UUID()).permits(old, legacy: old) }
try receipt.confirm(new)
check(try !receipt.permits(old, legacy: old))
check(try receipt.permits(new, legacy: nil))
try Data("corrupt".utf8).write(to: url)
rejects { _ = try receipt.permits(new, legacy: new) }
print("PASS: outgoing receipt before/after interruption, external change, wrong device, corrupt marker")

let store = ProjectionReceiptStore(url: temp.appendingPathComponent("projection.json"))
let id = "agent-" + String(repeating: "a", count: 64)
let row = Session(id: id, title: "Synthetic", platform: "Steam", device: "test", start: 1, end: 5, rev: 1)
var deletion = row
deletion.deleted = true
try store.rememberRemoved([deletion], existing: [row])
check(try store.read() == [id])
check(try store.append([id]) == 0)
rejects { _ = try store.append([id], expected: []) }
check(try ProjectionReceiptBackup.decode(ProjectionReceiptBackup.make([id]).encode()).ids == [id])
let ids = Set((0..<100000).map { "agent-" + String(format: "%064x", $0) })
check(try ProjectionReceiptBackup.decode(ProjectionReceiptBackup.make(ids).encode()).ids.count == 100000)
rejects { _ = try ProjectionReceiptBackup.combined(ids, [id]) }
print("PASS: projection deletion, replay, stale preview and 100000-ID portable round trip")

var locks = GameSyncLocks()
check(locks.acquire("a"))
check(!locks.acquire("a"))
check(locks.acquire("b"))
locks.release("a")
check(locks.acquire("a"))
let earlier = GameConnection(host:"https://example.invalid",key:"fixture",identity:"a")
let later = GameConnection(host:earlier.host,key:"second-fixture",identity:"b")
let intent = GameConnectionIntent(previous:earlier)
check(intent.canPersist(over:earlier))
check(!intent.canPersist(over:nil) && !intent.canPersist(over:later))
check(!earlier.matches(host:"https://example.org",key:earlier.key,identity:"a"))
check(!earlier.matches(host:earlier.host,key:later.key,identity:"a"))
check(!earlier.matches(host:earlier.host,key:earlier.key,identity:"b"))
print("PASS: overlapping archive refreshes and cross-window saved connection replacement")

var queue = [Session]()
let editor = SessionDraft(original:row,scope:"a",pending:nil)
var first = row
first.note="first"
try editor.enqueue(first,in:&queue,confirmed:[row])
rejects {try editor.enqueue(row,in:&queue,confirmed:[row])}
let waiting = SessionDraft(original:first,scope:"a",pending:first)
var second = first
second.note="second"
try waiting.enqueue(second,in:&queue,confirmed:[row])
rejects {try waiting.enqueue(first,in:&queue,confirmed:[row])}
check(queue==[second])
queue.removeAll()
rejects {try waiting.enqueue(first,in:&queue,confirmed:[row])}
var changedRow = row
changedRow.rev += 1
rejects {try editor.enqueue(first,in:&queue,confirmed:[changedRow])}
var copy = first
copy.id="copy"
copy.rev=0
try editor.enqueue(copy,in:&queue,confirmed:[changedRow])
check(queue==[copy])
rejects {try editor.enqueue(copy,in:&queue,confirmed:[changedRow])}
print("PASS: outbox conflict on insert/update/delete, newer revision, save-as-copy and duplicate copy")

var log = GameDiagnosticLog()
for i in 0...50 { log.record(.folderSynced, at: Date(timeIntervalSince1970: Double(i))) }
check(log.entries.count == 50 && log.entries.last?.date.timeIntervalSince1970 == 1)
log.record(.accountChanged)
check(log.entries.first?.event == .accountChanged && Set(log.entries.map(\.id)).count == 50)
log.clear()
check(log.entries.isEmpty)
print("PASS: diagnostics retention and clear")

let suite = UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
defer { defaults.removePersistentDomain(forName: suite) }
let cache = GroupSnapshotCache(defaults: defaults, key: "synthetic")
let group = GameGroup(id: "A", title: "Synthetic", members: [
    GroupMember(platform: "steam", appId: "1"),
    GroupMember(platform: "epic", appId: "1")
])
let initial = GroupSnapshot()
let fresh = GroupSnapshot(revision: 1, groups: [group])
try cache.save(fresh, replacing: initial)
check(try cache.read() == fresh)
rejects { try cache.save(GroupSnapshot(revision: 2), replacing: initial) }
rejects { try cache.save(initial, replacing: fresh) }
rejects { try cache.save(GroupSnapshot(revision: 1), replacing: fresh) }
check(try cache.read() == fresh)
let ambiguous = GameGroup(id: "B", title: "Another", members: [
    GroupMember(platform: " Steam", appId: "1 "),
    GroupMember(platform: "gog", appId: "2")
])
check(!GroupSnapshot(revision: 2, groups: [group, ambiguous]).valid)
check(!GroupSnapshot(revision: Int.max, groups: [group]).valid)
let corrupt = Data("invalid".utf8)
defaults.set(corrupt, forKey: cache.key)
rejects { _ = try cache.read() }
rejects { try cache.save(GroupSnapshot(revision: 2), replacing: fresh) }
check(defaults.data(forKey: cache.key) == corrupt)
print("PASS: version group stale edits, duplicate products, rollback, corrupt data preservation")

let journal = PersonalCacheStore(defaults: defaults, scope: "synthetic")
var profile = PersonalProfile(identity: PersonalIdentity(row))
let achievements = [
    SteamAchievement(id:"a",name:"Bronze",description:"Win",icon:"",unlocked:true,unlockTime:1,rarity:10),
    SteamAchievement(id:"b",name:"Silver",description:"Win",icon:"",unlocked:false,unlockTime:nil,rarity:5),
    SteamAchievement(id:"c",name:"Gold",description:"Win",icon:"",unlocked:false,unlockTime:nil,rarity:1),
    SteamAchievement(id:"d",name:"隐藏成就",description:"",icon:"",unlocked:false,unlockTime:nil,rarity:nil),
]
func results(_ rate:AchievementRate,_ term:String="") -> [String] {
    SteamAchievementQuery.select(achievements,mode:"未解锁",query:term,order:.common,rate:rate).map(\.id)
}
check(results(.all)==["b","c","d"])
check(results(.five,"  win ")==["b","c"])
check(results(.one)==["c"] && results(.unavailable)==["d"])
check(!AchievementRate.ten.includes(nil) && AchievementRate.ten.includes(10))
check(!AchievementRate.all.includes(-1) && !AchievementRate.all.includes(.infinity))
check(AchievementSnapshot(entries:achievements,updated:12,stale:false).valid)
check(!AchievementSnapshot(entries:achievements+achievements,updated:12,stale:false).valid)
let invalid=SteamAchievement(id:"x",name:"Future",description:"",icon:"",unlocked:false,unlockTime:5,rarity:1)
check(!AchievementSnapshot(entries:[invalid],updated:1,stale:false).valid)
let proposal=profile.suggestingChallenge(" Silver ")!
check(profile.challenges.isEmpty && proposal.challenges.count==1 && proposal.challenges.first?.doneAt==nil)
check(proposal.suggestingChallenge("Ｓｉｌｖｅｒ")==nil && proposal.suggestingChallenge("隐藏成就")==nil)
check(proposal.suggestingChallenge(String(repeating:"x",count:121))==nil)
print("PASS: achievement rate boundaries, unavailable metadata, malformed snapshots and challenge drafts")

profile.note = "v1"
let legacy = try JSONEncoder().encode([profile])
defaults.set(legacy, forKey: "playlog.personal.synthetic")
let firstWindow = try journal.read()
let secondWindow = try journal.read()
check(firstWindow.profiles == [profile] && firstWindow.shelves.revision == 0)
profile.note = "v2"
let changed = PersonalCache(profiles: [profile], shelves: firstWindow.shelves)
try journal.save(changed, replacing: firstWindow)
let shelf = SmartShelf(name:"Weekend", platform:"Steam", progress:"", collection:"", search:"")
let list = SmartShelfSnapshot(revision:1, items:[shelf])
rejects { try journal.save(PersonalCache(profiles:secondWindow.profiles,shelves:list), replacing:secondWindow) }
check(try journal.read() == changed)
let renamed = try list.changing(shelf,to:.rename("  After work  "))
check(renamed.first?.id==shelf.id && renamed.first?.name=="After work")
let filter = SmartShelf(name:"New",platform:"Epic",progress:"收藏",collection:"Other",search:"sample")
let updated = try list.changing(shelf,to:.replaceFilters(filter))
check(updated.first?.id==shelf.id && updated.first?.name==shelf.name && updated.first?.search=="sample")
check(try list.changing(shelf,to:.remove).isEmpty)
rejects { _ = try list.changing(renamed[0],to:.remove) }
rejects { _ = try list.changing(shelf,to:.rename(" ")) }
rejects { _ = try SmartShelfSnapshot(revision:2,items:[shelf,filter]).changing(shelf,to:.rename("ＮＥＷ")) }
print("PASS: shelf rename, duplicate, filter replacement and stale removal")
let combined = PersonalCache(profiles:[profile], shelves:list)
try journal.save(combined, replacing:changed)
rejects { try journal.save(firstWindow, replacing:combined) }
rejects { try journal.save(PersonalCache(profiles:[],shelves:SmartShelfSnapshot(revision:1)), replacing:combined) }
check(try journal.read() == combined)
check(defaults.data(forKey:"playlog.personal.synthetic") == legacy)
var spaced = shelf
spaced.name += " "
check(list.acknowledges([spaced], prior:firstWindow.shelves, status:200))
check(list.acknowledges([spaced], prior:list, status:200))
check(!list.acknowledges([], prior:list, status:200))
check(!list.acknowledges([], prior:list, status:409))
check(list.acknowledges([], prior:firstWindow.shelves, status:409))
check(!SmartShelfSnapshot(revision:2,items:[shelf]).acknowledges([shelf],prior:firstWindow.shelves,status:200))
defaults.set(corrupt, forKey:"playlog.personal.v2.synthetic")
rejects { _ = try journal.read() }
rejects { try journal.save(combined, replacing:firstWindow) }
check(defaults.data(forKey:"playlog.personal.v2.synthetic") == corrupt)
print("PASS: personal v1 retention, stale window, shelf revision/receipt, rollback, corrupt v2")
""",
    ]
    subprocess.run(["swift", "-"], input="\n".join(parts), text=True,
                   encoding="utf-8", check=True, timeout=120)


if __name__ == "__main__":
    main()
