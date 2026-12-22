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
