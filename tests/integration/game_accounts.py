"""Offline Swift checks of Games account matching and portable replay.

Run python3 -m tests.integration.game_accounts. The account fixtures carry
explicit transfer identifiers. No production path, credentials, real SHA
operation or live endpoint may be reached from this contract.
"""
import subprocess

from tests.integration.game_recovery import ROOT, declaration


def model_sources():
    ledger = (ROOT / "AccountLedger.swift").read_text(encoding="utf-8")
    transfers = (ROOT / "Sync/MobileTransfer.swift").read_text(encoding="utf-8")
    profiles = (ROOT / "Journal/PlayerJournal.swift").read_text(encoding="utf-8")
    return [
        (ROOT / "Session.swift").read_text(encoding="utf-8"),
        (ROOT / "StoreSearch.swift").read_text(encoding="utf-8"),
        """
#if os(Linux)
extension URL {static var applicationSupportDirectory: URL {fatalError("unexpected production path")}}
#endif
enum SHA256 {static func hash(data:Data)->[UInt8] {fatalError("use explicit fixture IDs")}}
enum LocalJournal {static func read() throws -> [Session] {fatalError("must not access real journal")}}
enum PlayerJournalModel {
    static func checkedLocalBundle() throws -> PersonalBundle {fatalError("must not access real bundle")}
}
""",
        declaration("Library/Editor.swift", "enum SyncProblem:"),
        profiles[profiles.index("struct PersonalIdentity:"):profiles.index("struct PersonalReceipt:")],
        ledger[ledger.index("enum LibrarySite:"):],
        transfers[transfers.index("enum TransferFailure:"):],
        declaration("Sync/FolderSync.swift", "enum TransferDisk "),
        declaration("Sync/FolderSync.swift", "struct PendingReception:"),
        declaration("Sync/FolderSync.swift", "struct ReceptionStore "),
    ]


def main():
    parts = model_sources() + [
        declaration("Accounts/PlayerShelf.swift", "struct AccountLibraryOverview "),
        declaration("Accounts/PlayerShelf.swift", "enum AccountLibraryQuery "),
        r"""
let title="Game+"
let product=Candidate(title:title,appId:"sku-A",cover:"",steamMetadataID:42,steamMetadataTitle:"Matched")
var profile=BrowserProfile(site:.epic,alias:"Epic1",id:UUID())
profile.transferID=String(repeating:"a",count:64)
try profile.receive([product])
precondition(profile.mayAutoMatchCatalogue)
let restored=PortableAccount(profile).local()
precondition(!restored.mayAutoMatchCatalogue && restored.automatic==false)
var local=profile
try local.matchCovers([product.id:"https://example.invalid/local.jpg"])
var incoming=profile
incoming.games?[0].cover="https://example.invalid/peer.jpg"
let updated=PortableAccount(incoming).local(local)
precondition(updated.library.first?.cover=="https://example.invalid/local.jpg")
precondition(updated.pendingArtwork==[product.id])
var owner=BrowserProfile(site:.steam,alias:"Steam1",id:UUID())
owner.automatic=true
owner.transferID=String(repeating:"b",count:64)
var peer=owner
peer.externalID="profiles/76561198000000000"
let associated=PortableAccount(peer).local(owner)
precondition(associated.automatic==false && associated.hasPublicRefresh)
for raw in ["profiles/2","profiles/invalid","id/foo/bar","id/abc\n","id/"+String(repeating:"n",count:65)] {
    peer.externalID=raw
    precondition(!peer.hasPublicRefresh)
}
print("PASS: transferred identities, opt-in, public lookup boundaries and local cover selection")

var malformed=local
malformed.games=[product,product]
let badBook=AccountLedger.Book(version:1,revision:0,accounts:[malformed])
let guarded=PortableAccount(incoming).local(malformed)
precondition(guarded.chosenCovers?.isEmpty==true && guarded.pendingArtwork.isEmpty)
let snapshot=MobileTransfer(device:UUID(),accounts:[PortableAccount(incoming)],rows:[],
                            personal:PersonalBundle(profiles:[],shelves:[]))
do {_=try TransferMerge(snapshot,current:snapshot,book:badBook,previous:nil);fatalError("duplicate products accepted")}
catch LedgerError.invalid {}
var transfer=try JSONSerialization.jsonObject(with:snapshot.encode()) as! [String:Any]
var entries=transfer["accounts"] as! [[String:Any]]
entries[0]["selected"]=[product.id,product.id]
transfer["accounts"]=entries
do {_=try MobileTransfer.decode(JSONSerialization.data(withJSONObject:transfer));fatalError("duplicate selection accepted")}
catch TransferFailure.invalid {}
print("PASS: ambiguous historical covers are not reused and malformed ledgers or selections are rejected")

let base=Session(id:"fixture",title:title,platform:"Epic",device:"test",start:1,end:4,rev:1,account:"Epic1")
var dupRows=snapshot
dupRows.rows=[base,base]
let safeBook=AccountLedger.Book(version:1,revision:0,accounts:[profile])
do {_=try TransferMerge(snapshot,current:snapshot,book:safeBook,previous:dupRows);fatalError("duplicate events accepted")}
catch TransferFailure.invalid {}
var exact=base
exact.id="exact";exact.appId=product.id
var other=base
other.id="other";other.account="Epic2"
var punctuation=base
punctuation.id="different";punctuation.title="Game"
let history=[base,exact,other,punctuation]
precondition(Set(AccountLibraryQuery.playRows(for:product,profile:profile,source:history).map(\.id))==["fixture","exact"])
let sibling=Candidate(title:title,appId:"sku-B",cover:"")
try profile.receive([sibling])
precondition(AccountLibraryQuery.playRows(for:product,profile:profile,source:history).map(\.id)==["exact"])
precondition(AccountLibraryQuery.filtered(profile.library,search:"sku-b",time:.all).map(\.id)==["sku-B"])
precondition(CatalogueVersionIndex([profile]).steamID(exact)==42)
var dlc=product
dlc.productKind="dlc"
try profile.receive([dlc])
precondition(CatalogueVersionIndex([profile]).steamID(exact)==nil && dlc.displayTitle==title)
for raw in ["+42","-1","0","4294967296","0042"] {precondition(Candidate.steamProduct(raw)==nil)}
precondition(Candidate.steamProduct("42")==42)
print("PASS: account and product isolation, punctuation, anonymous ambiguity, DLC and Steam ID bounds")

let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer {try? FileManager.default.removeItem(at:root)}
let store=ReceptionStore(url:root.appendingPathComponent("pending.json"))
let packet=MobileTransfer(device:UUID(),accounts:[PortableAccount(peer)],rows:[exact],
                          personal:PersonalBundle(profiles:[],shelves:[]))
let first=PendingReception(packet:packet,folderID:"first",paired:true)
let second=PendingReception(packet:packet,folderID:"second",paired:true)
try store.begin(first)
try store.complete(expected:first)
try store.begin(second)
do {try store.complete(expected:first);fatalError("stale confirmation accepted")} catch TransferFailure.stalePreview {}
let retained=try store.read()
precondition(retained?.folderID=="second")
try store.complete(expected:second)
let empty=try store.read()
precondition(empty==nil)
print("PASS: a stale recovery dialog cannot discard the next pending reception")
""",
    ]
    subprocess.run(["swift", "-"], input="\n".join(parts), text=True,
                   encoding="utf-8", cwd=ROOT.parent, check=True, timeout=120)


if __name__ == "__main__":
    main()
