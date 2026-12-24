"""Run the iOS personal journal model against isolated, scripted replies.

Use python3 -m tests.integration.game_journal with Swift Foundation. SwiftUI
state, Keychain-dependent archive verification and URLSession are test doubles.
No network, application defaults, real accounts or data files are used.
"""
import subprocess

from tests.integration.game_recovery import ROOT, declaration


def main():
    source = (ROOT / "Journal/PlayerJournal.swift").read_text(encoding="utf-8")
    model = source[source.index("struct PersonalIdentity:"):source.index("struct PersonalProfileEditor:")]
    transfer = (ROOT / "Sync/MobileTransfer.swift").read_text(encoding="utf-8")
    limit = next(line for line in transfer.splitlines() if "static let limit=" in line)
    journal = declaration("Sync/Archive.swift", "enum LocalJournal ").replace(
        'URL.applicationSupportDirectory.appending(path:"playlog-local.json")',
        'JournalFixture.root.appendingPathComponent("playlog-local.json")')
    assert "applicationSupportDirectory" not in journal
    parts = [
        (ROOT / "Session.swift").read_text(encoding="utf-8"),
        declaration("Library/Editor.swift", "enum SyncProblem:"),
        declaration("Library/Library.swift", "struct ActivityScope:"),
        declaration("Sync/MobileTransfer.swift", "enum TransferFailure:"),
        """
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
protocol ObservableObject {}
@propertyWrapper struct Published<Value> {var wrappedValue:Value}
enum Archive {
    struct Proof {}
    static func scope(_ base:String,_ archive:String)->String {base+"|"+archive}
    static func protectVerified(_ request:inout URLRequest,_ id:String?,_ proof:Proof?) throws {
        guard request.url?.host=="example.invalid",id=="fixture",proof != nil else {throw SyncProblem.rejected}
    }
}
@MainActor final class URLSession {
    static let shared=URLSession()
    var replies=[(String,Int,Data)]()
    func data(for request:URLRequest) async throws -> (Data,URLResponse) {
        let (path,code,body)=replies.removeFirst()
        let url=request.url!
        precondition(path==url.path)
        return (body,HTTPURLResponse(url:url,statusCode:code,httpVersion:nil,headerFields:nil)!)
    }
}
""",
        model,
        declaration("Sync/FolderSync.swift", "enum TransferDisk "),
        "enum MobileTransfer {" + limit + "}",
        """
enum JournalFixture {
    static let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
}
enum ProjectionReceiptBackup {
    static func validID(_ value:String)->Bool {fatalError("unexpected remove")}
}
struct ProjectionReceiptStore {
    static let local=Self()
    func rememberRemoved(_ rows:[Session],existing:[Session]) throws {fatalError("unexpected projection")}
}
""",
        declaration("Sync/Archive.swift", "struct GameJournalUpdate:"),
        journal,
        r"""
func checkJournalWrite() throws {
    defer {try? FileManager.default.removeItem(at:JournalFixture.root)}
    let blank=try LocalJournal.cloudSource()
    precondition(blank.rows.isEmpty && blank.bytes==nil)
    let one=Session(id:"sample",title:"Synthetic",platform:"Steam",device:"local",start:101,end:120,rev:0)
    let first=try GameJournalUpdate.prepare([one],source:blank)
    do {
        try LocalJournal.publishCloud(first.write) {throw CancellationError()}
        fatalError("revoked publication")
    } catch is CancellationError {}
    precondition(!FileManager.default.fileExists(atPath:LocalJournal.url.path))
    try LocalJournal.publishCloud(first.write) {}
    let saved=try LocalJournal.read()
    precondition(saved==first.rows && saved.first?.rev==1)
    do {
        try LocalJournal.publishCloud(first.write) {fatalError("stale source reached authorization")}
        fatalError("missing source replaced current")
    } catch SyncProblem.conflict {}
    let original=try LocalJournal.cloudSource()
    var invalid=saved[0];invalid.deleted=true
    for rejected in [[invalid],[saved[0],saved[0]],[one]] {
        do {
            _=try GameJournalUpdate.prepare(rejected,source:original)
            fatalError("delete, duplicate or old revision accepted")
        } catch TransferFailure.invalid {} catch SyncProblem.conflict {}
    }
    print("PASS: real journal absent-file creation, late grant denial, duplicate, deletion and stale revision protection")
    var additions=[Session]()
    for i in 0..<10_000 {
        var sample=one
        sample.start=i+2;sample.end=sample.start+10;sample.id="sample-"+String(i)
        additions.append(sample)
    }
    let large=try GameJournalUpdate.prepare(additions,source:original)
    try LocalJournal.publishCloud(large.write) {}
    let packed=try LocalJournal.cloudSource()
    precondition(packed.rows.count==10_001 && packed.rows==large.rows && packed.rows.first?.id=="sample-9999")
    var edited=packed.rows[0];edited.note="New"
    let update=try GameJournalUpdate.prepare([edited],source:packed)
    let baseline=packed.bytes!
    var altered=baseline
    altered[baseline.count-10] ^= 1
    try altered.write(to:LocalJournal.url,options:.atomic)
    do {
        try LocalJournal.publishCloud(update.write) {fatalError("changed source reached publication")}
        fatalError("same-size replacement accepted")
    } catch SyncProblem.conflict {}
    let unchanged=try Data(contentsOf:LocalJournal.url)
    precondition(unchanged==altered)
    try baseline.write(to:LocalJournal.url,options:.atomic)
    try LocalJournal.publishCloud(update.write) {}
    let automatic=try LocalJournal.read()
    try baseline.write(to:LocalJournal.url,options:.atomic)
    let ordinary=try LocalJournal.save([edited])
    let names=try FileManager.default.contentsOfDirectory(atPath:JournalFixture.root.path)
    precondition(automatic==ordinary && ordinary[0].rev==2 && names==["playlog-local.json"])
    print("PASS: production 10,001-row file, late same-size edit detected, same revisions and order as local save, no extra files")
}
try checkJournalWrite()
""",
        """
func validateWithoutModel() {
    let row=Session(id:"fixture",title:"Synthetic",platform:"Steam",device:"test",start:1,end:5,rev:1)
    let profile=PersonalProfile(identity:PersonalIdentity(row))
    let shelf=SmartShelf(name:"Weekend",platform:"Steam",progress:"",collection:"",search:"")
    let valid=PersonalBundle(profiles:[profile],shelves:[shelf])
    precondition(PlayerJournalModel.validTransferBundle(valid))
    var bad=valid
    bad.profiles.append(profile)
    precondition(!PlayerJournalModel.validTransferBundle(bad))
    bad=valid
    bad.shelves.append(SmartShelf(name:" ＷＥＥＫＥＮＤ ",platform:"",progress:"",collection:"",search:""))
    precondition(!PlayerJournalModel.validTransferBundle(bad))
    bad=valid
    bad.profiles[0].rating=11
    precondition(!PlayerJournalModel.validTransferBundle(bad))
    bad=valid
    bad.profiles[0].completedAt=Int.max
    precondition(!PlayerJournalModel.validTransferBundle(bad))
    bad=valid
    bad.version=2
    precondition(!PlayerJournalModel.validTransferBundle(bad))
    print("PASS: model-free personal preflight, invalid version, duplicate profiles/lists and invalid fields")
}
validateWithoutModel()
@MainActor func verify() async throws {
    let suite=UUID().uuidString
    let defaults=UserDefaults(suiteName:suite)!
    defer {defaults.removePersistentDomain(forName:suite)}
    let first=PlayerJournalModel(defaults:defaults)
    let second=PlayerJournalModel(defaults:defaults)
    first.configure(nil,key:"")
    second.configure(nil,key:"")
    let row=Session(id:"fixture",title:"Synthetic",platform:"Steam",device:"test",start:1,end:5,rev:1)
    var draft=first.profile(PersonalIdentity(row))
    draft.note="first"
    let ok=await first.save(draft)
    precondition(ok)
    let item=SmartShelf(name:"Weekend",platform:"Steam",progress:"",collection:"",search:"")
    let stale=await second.saveShelves([item],revision:0)
    precondition(!stale && second.profiles==first.profiles)
    let retry=await second.saveShelves([item],revision:0)
    precondition(retry)
    do {
        try first.applyTransfer(PersonalBundle(profiles:[],shelves:[]))
        fatalError("stale transfer accepted")
    } catch SyncProblem.conflict {}
    let exported=try await first.exportBundle()
    let original=exported.profiles.first!
    precondition(exported.shelves==[item] && original.note=="first")
    var replaced=original
    replaced.note="same revision different device"
    try second.applyTransfer(PersonalBundle(profiles:[replaced],shelves:[item]))
    first.configure(nil,key:"")
    let edited=await first.save(original,original:original)
    precondition(!edited && first.profiles==[replaced])
    print("PASS: two journal models, stale local edits, export and stale import")

    let base=URL(string:"https://example.invalid")!
    first.configure(base,key:"fixture",archive:"fixture",proof:Archive.Proof())
    let remoteKey="playlog.personal.v2."+Archive.scope(base.absoluteString,"fixture")
    let encoder=JSONEncoder()
    let lists=SmartShelfSnapshot(revision:1,items:[item])
    let response=try encoder.encode(lists)
    let initial=try encoder.encode([original])
    let changed=try encoder.encode([replaced])
    let profiles="/personal/profiles"
    let shelves="/personal/shelves"
    URLSession.shared.replies=[(profiles,200,initial),(shelves,200,response)]
    await first.refresh()
    precondition(first.error.isEmpty && first.profiles==[original] && first.shelves==lists)
    let before=defaults.data(forKey:remoteKey)!
    for (status,body) in [(500,Data()),(200,Data("bad".utf8)),(200,try encoder.encode(SmartShelfSnapshot()))] {
        URLSession.shared.replies=[(profiles,200,changed),(shelves,status,body)]
        await first.refresh()
        precondition(!first.error.isEmpty && first.profiles==[original] && first.shelves==lists)
        precondition(defaults.data(forKey:remoteKey)==before)
    }
    print("PASS: failed, damaged and rolled-back shelf responses preserve both collections")

    URLSession.shared.replies=[(shelves,200,response)]
    let falseReceipt=await first.saveShelves([],revision:1)
    precondition(!falseReceipt && defaults.data(forKey:remoteKey)==before)
    let next=SmartShelfSnapshot(revision:2,items:[])
    URLSession.shared.replies=[(shelves,409,try encoder.encode(next))]
    let conflict=await first.saveShelves([item],revision:1)
    precondition(!conflict && first.shelves==next && !first.error.isEmpty)
    first.configure(nil,key:"")
    precondition(first.profiles==[replaced] && first.shelves.items==[item])
    precondition(URLSession.shared.replies.isEmpty)
    print("PASS: mismatched 200, current 409 and local/remote profile separation")
}
try await verify()
""",
    ]
    subprocess.run(["swift", "-"], input="\n".join(parts), text=True,
                   encoding="utf-8", check=True, timeout=120)


if __name__ == "__main__":
    main()
