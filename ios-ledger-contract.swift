func exerciseLedger() throws {
let tmp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
let domain=UUID().uuidString
let defaults=UserDefaults(suiteName:domain)!
defer {try? FileManager.default.removeItem(at:tmp);defaults.removePersistentDomain(forName:domain)}
let firstID=UUID()
defaults.set(Data("[{\"site\":\"Steam\",\"alias\":\"Steam1\",\"id\":\"\(firstID)\"}]".utf8),forKey:"site.profiles.v1.local")
defaults.set("example",forKey:"psn.id.local")
let ledger=AccountLedger(scope:"local",directory:tmp)
let initial=try ledger.load(defaults:defaults)
precondition(initial.accounts.count==2 && initial.accounts.first?.id==firstID)
var first=initial.accounts[0]
var second=BrowserProfile(site:.steam,alias:"Steam2",id:UUID())
var third=BrowserProfile(site:.steam,alias:"Steam3",id:UUID())
let game=Candidate(title:"Same game",appId:"730",cover:"",minutes:10)
try first.receive([game],owner:"profiles/1")
first.nickname="主号"
first.portrait=Data([1,2])
first.automatic=true
try second.receive([Candidate(title:"Same game",appId:"730",cover:"",minutes:50)],owner:"profiles/2")
try third.receive([game],owner:"profiles/3")
third.issue="离线"
let saved=try ledger.commit([first,second,third,initial.accounts[1]],at:initial.revision)
let fresh=try AccountLedger(scope:"local",directory:tmp).load(defaults:defaults)
precondition(fresh.accounts.map(\.alias)==["Steam1","Steam2","Steam3","PSN1"])
precondition(fresh.accounts[0].display=="主号" && fresh.accounts[0].portrait==Data([1,2]) && fresh.accounts[0].automatic==true)
precondition(fresh.accounts[2].issue=="离线" && fresh.accounts[2].library.count==1)
let entries=fresh.accounts.flatMap{$0.additions(existing:[])}
precondition(Set(entries.map(\.id)).count==3 && entries[1].minutes==50)
try first.receive([Candidate(title:"Same game",appId:"730",cover:"",minutes:35),Candidate(title:"New",appId:"40",cover:"")],owner:"profiles/1")
let updates=first.additions(existing:entries,onlyKnown:true)
precondition(updates.count==1 && updates[0].minutes==35 && updates[0].account=="Steam1")
do {try first.receive([game],owner:"profiles/2");fatalError()} catch LedgerError.identity {}
do {try first.receive([]);fatalError()} catch LedgerError.invalid {}
precondition(first.library.count==2)
do {_=try ledger.commit([],at:0);fatalError()} catch LedgerError.stale {}
var psn=fresh.accounts[3]
try psn.receive([Candidate(title:"Console",appId:"ps-1",cover:"",earned:4,total:5)])
_=try ledger.commit([first,second,third,psn],at:saved)
let reloaded=try ledger.read()
precondition(reloaded.accounts.last?.library.first?.earned==4)
let separate=try AccountLedger(scope:"other",directory:tmp).load(defaults:defaults)
precondition(separate.accounts.isEmpty)
try Data("corrupt".utf8).write(to:ledger.file)
do {_=try ledger.load(defaults:defaults);fatalError()} catch is DecodingError {}
print("P0_LEDGER_OK migration, cold reload, three accounts, identity, stats, stale writes and damage")

}
try exerciseLedger()

var automated = BrowserProfile(site:.epic,alias:"Sample",id:UUID())
try automated.receive([Candidate(title:"Old",appId:"old",cover:"")])
let newReading = try AccountReading(automated,rows:[Candidate(title:"New",appId:"new",cover:"")],owner:nil,name:nil)
let automaticPlan = newReading.automaticPlan(existing:[])
precondition(automaticPlan.inserted==1 && automaticPlan.changes.first?.appId=="new")
precondition(newReading.plan(existing:[]).inserted==0)
let stamped=automaticPlan.rowsForSave(now:Date(timeIntervalSince1970:1234))
precondition(stamped.first?.start==1234 && stamped.first?.end==1234 && stamped.first?.countsAsPlay==false)
var catalogueProfile=BrowserProfile(site:.epic,alias:"Epic Sample",id:UUID())
let matched=Candidate(title:"Example",appId:"epic-original",cover:"",steamMetadataID:11)
let extensionItem=Candidate(title:"Expansion",appId:"epic-expansion",cover:"",productKind:"dlc")
let classified=try AccountReading(catalogueProfile,rows:[matched,extensionItem],owner:nil,name:nil)
precondition(classified.automaticPlan(existing:[]).inserted==1)
catalogueProfile=classified.profile
let catalogueIndex=CatalogueVersionIndex([catalogueProfile])
let original=classified.automaticPlan(existing:[]).changes[0]
precondition(original.appId=="epic-original" && original.platform=="Epic" && catalogueIndex.steamID(original)==11)
var unrelated=original;unrelated.account="Other"
precondition(catalogueIndex.steamID(unrelated)==nil)

let checkedAt=Date(timeIntervalSince1970:100_000)
var queued=BrowserProfile(site:.epic,alias:"Epic Queue",id:UUID())
let native=Candidate(title:"Native",appId:"a",cover:"https://cdn1.epicgames.com/native.jpg",minutes:42,earned:2,total:5,epicStoreURL:"https://store.epicgames.com/p/native")
let missing=Candidate(title:"Missing",appId:"b",cover:"",minutes:17)
let noMatch=Candidate(title:"No match",appId:"c",cover:"")
try queued.receive([native,missing,noMatch,extensionItem],now:checkedAt)
let previousRows=queued.additions(existing:[])
precondition(queued.catalogueCandidates(now:checkedAt).map(\.id)==["a","b","c"])
try queued.completeCatalogue(native,steamID:21,steamTitle:"原生名称",now:checkedAt)
try queued.completeCatalogue(noMatch,steamID:nil,now:checkedAt)
precondition(queued.library.first?.cover==native.cover && queued.library.first?.steamMetadataID==21 && queued.library.first?.minutes==42)
precondition(queued.library.first?.epicStoreURL==native.epicStoreURL)
precondition(queued.library.first?.title=="Native" && queued.library.first?.displayTitle=="原生名称")
try queued.receive([native],now:checkedAt)
precondition(queued.library.first?.displayTitle=="原生名称" && queued.library.first?.id=="a")
let restored=try JSONDecoder().decode(BrowserProfile.self,from:JSONEncoder().encode(queued))
precondition(restored.catalogueCandidates(now:checkedAt).map(\.id)==["b"])
precondition(restored.catalogueCandidates(now:checkedAt,force:true).map(\.id)==["b","c"])
precondition(restored.catalogueCandidates(now:checkedAt.addingTimeInterval(86400)).map(\.id)==["b","c"])
try queued.completeCatalogue(missing,steamID:22,artwork:"https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/22/hash/capsule_sm_120.jpg",steamTitle:"匹配名称",now:checkedAt)
let repaired=queued.catalogueArtwork(existing:previousRows,product:missing.id)
precondition(repaired.count==1 && repaired[0].appId==missing.id && repaired[0].minutes==17 && repaired[0].cover?.contains("/22/")==true)
precondition(queued.catalogueArtwork(existing:repaired,product:missing.id).isEmpty)
precondition(repaired[0].cover?.contains("/hash/")==true)
let nativeRow=previousRows.first(where:{$0.appId==native.id})!
precondition(CatalogueVersionIndex([queued]).epicURL(nativeRow)?.absoluteString==native.epicStoreURL)
do {try queued.completeCatalogue(native,steamID:23,now:checkedAt);fatalError("must not replace identity")} catch LedgerError.invalid {}
do {try queued.completeCatalogue(extensionItem,steamID:23,now:checkedAt);fatalError("DLC not a base game")} catch LedgerError.stale {}
precondition(Candidate.epicProductURL("https://store.epicgames.com/en-US/p/native") != nil)
precondition(Candidate.epicProductURL("https://store.epicgames.com.evil.example/p/native")==nil)
precondition(Candidate.epicProductURL("https://store.epicgames.com/p/native?q=1")==nil)
print("Epic checkpoints, cooldown, durable metadata, original artwork and explicit store URL contracts passed")

let nativeMissing=Candidate(title:"Sample",appId:"native-missing",cover:"",minutes:5,epicStoreURL:"https://store.epicgames.com/p/sample")
var nativeQueue=BrowserProfile(site:.epic,alias:"Test",id:UUID())
try nativeQueue.receive([nativeMissing],now:checkedAt)
let nativeRows=nativeQueue.additions(existing:[])
do {
    try nativeQueue.completeCatalogue(nativeMissing,steamID:nil,nativeArtwork:"https://cdn1.epicgames.com.example.org/sample.jpg",now:checkedAt)
    fatalError("untrusted artwork")
} catch LedgerError.invalid {}
try nativeQueue.completeCatalogue(nativeMissing,steamID:nil,nativeArtwork:"https://cdn1.epicgames.com/sample.jpg",now:checkedAt)
let nativeRepair=nativeQueue.catalogueArtwork(existing:nativeRows,product:nativeMissing.id)
precondition(nativeRepair.count==1 && nativeRepair[0].minutes==5 && nativeRepair[0].appId=="native-missing")
precondition(nativeQueue.library.first?.steamMetadataID==nil && nativeRepair[0].cover=="https://cdn1.epicgames.com/sample.jpg")
precondition(nativeQueue.catalogueArtwork(existing:nativeRepair,product:nativeMissing.id).isEmpty)
print("Native Epic artwork preserves account and game identity")

// Old ledger entries with an App ID but no localized title keep their
// original presentation and become eligible for a public metadata refresh.
var titleQueue=BrowserProfile(site:.epic,alias:"Title fixture",id:UUID())
try titleQueue.receive([native],now:checkedAt)
try titleQueue.completeCatalogue(native,steamID:21,now:checkedAt)
precondition(titleQueue.library.first?.displayTitle=="Native")
precondition(titleQueue.catalogueCandidates(now:checkedAt).isEmpty)
precondition(titleQueue.catalogueCandidates(now:checkedAt.addingTimeInterval(899)).isEmpty)
precondition(titleQueue.catalogueCandidates(now:checkedAt.addingTimeInterval(900)).count==1)
do {try titleQueue.completeCatalogue(native,steamID:21,steamTitle:"",now:checkedAt);fatalError("empty name")} catch LedgerError.invalid {}
try titleQueue.completeCatalogue(native,steamID:21,steamTitle:"本地化名称",now:checkedAt)
precondition(titleQueue.library.first?.displayTitle=="本地化名称" && titleQueue.library.first?.title=="Native")
precondition(titleQueue.catalogueCandidates(now:checkedAt,force:true).isEmpty)
