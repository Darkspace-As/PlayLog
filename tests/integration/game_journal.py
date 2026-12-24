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
