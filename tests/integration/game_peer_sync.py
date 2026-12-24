"""Games v1 mobile snapshots and private checkpoints, no real player files.

Run python3 -m tests.integration.game_peer_sync. Label each distinct synthetic
input with a 32-byte fixture token. This tests checkpoint comparisons and local
I/O, leaving CryptoKit and the file provider for iOS verification.
"""
import subprocess

from tests.integration.game_accounts import model_sources
from tests.integration.game_recovery import declaration


def main():
    parts = model_sources() + [
        declaration("Sync/FolderSync.swift", "struct PeerCheckpoint:"),
        declaration("Sync/FolderSync.swift", "struct PeerCheckpointStore "),
        r"""
func check(_ result:Bool) {precondition(result)}
func rejects(_ operation:() throws -> Void) {
    do {try operation();fatalError("unexpected success")} catch {}
}
let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
defer {try? FileManager.default.removeItem(at:root)}
var labels=[Data:Data]()
func token(_ input:Data)->Data {
    if let known=labels[input] {return known}
    let value=Data(repeating:UInt8(labels.count+1),count:32)
    labels[input]=value
    return value
}
let peer=UUID(),home=UUID()
let empty=PersonalBundle(profiles:[],shelves:[])
let book=AccountLedger.Book(version:1,revision:0,accounts:[])
let local=MobileTransfer(device:home,accounts:[],rows:[],personal:empty)
let row=Session(id:"missing-event",title:"private-game",platform:"Steam",device:"peer",start:42,end:60,
                rev:4,note:"private-session-note",appId:"12")
var other=row
other.id="new";other.title="fresh";other.appId="99";other.rev=1;other.note=nil
let profile=PersonalProfile(identity:PersonalIdentity(row),revision:"test",note:"private-note")
let shelf=SmartShelf(name:"private-shelf",platform:"",progress:"",collection:"",search:"")
var source=BrowserProfile(site:.steam,alias:"private-account",id:UUID())
source.transferID=String(repeating:"a",count:64)
source.portrait=Data("private-portrait".utf8)
let first=MobileTransfer(device:peer,accounts:[PortableAccount(source)],rows:[row],
                         personal:PersonalBundle(profiles:[profile],shelves:[shelf]))
let second=MobileTransfer(device:peer,accounts:[],rows:[],personal:empty)
var third=first
third.rows.append(other)
let a=token(try first.encode()),b=token(try second.encode()),c=token(try third.encode())
let store=PeerCheckpointStore(url:root.appendingPathComponent("state.json"),device:peer)
let old=try store.read(digest:a,required:false)
rejects { _=try store.read(digest:a,required:true) }
let (pending,_)=try old.advancing(from:first,to:second,digest:b,hash:token)
try store.stage(previous:old,next:pending)
check(try store.read(digest:a,required:true).recent==[a])
check(try store.read(digest:b,required:true).recent==[b,a])
rejects { _=try store.read(digest:c,required:true) }
let raw=try Data(contentsOf:store.url)
for forbidden in ["private-","missing-event",source.portrait!.base64EncodedString(),source.transferID!] {
    check(!String(decoding:raw,as:UTF8.self).contains(forbidden))
}
try store.stage(previous:nil,next:pending)
rejects { _=try store.read(digest:a,required:true) }
rejects { _=try PeerCheckpointStore(url:store.url,device:UUID()).read(digest:b,required:true) }
print("PASS: legacy baseline, both interruption points, no retained names/notes, stale and foreign markers")

let (again,nothing)=try pending.advancing(from:second,to:second,digest:b,hash:token)
check(again.recent==pending.recent && nothing.isEmpty)
rejects { _=try pending.advancing(from:second,to:first,digest:a,hash:token) }
let (accepted,restored)=try pending.advancing(from:second,to:third,digest:c,hash:token)
check(restored.count==5 && accepted.omitted.isEmpty)
let plan=try TransferMerge(third,current:local,book:book,previous:second,reappeared:restored)
check(plan.conflicts.count==4 && plan.changedPersonal==0 && plan.changedAccounts==0)
check(plan.events.map(\.id)==[other.id])
let explicit=try TransferMerge(third,current:local,book:book,previous:nil)
check(explicit.changedAccounts==1 && explicit.changedPersonal==2 && explicit.events.count==2)
print("PASS: missing rows, accounts, profiles and shelves stay removed; new sibling and explicit recovery proceed")

var latest=accepted
var before=third
for i in 1...40 {
    var packet=third
    packet.rows[1].rev=i+1
    latest=try latest.advancing(from:before,to:packet,digest:token(packet.encode()),hash:token).0
    before=packet
}
check(latest.recent.count==PeerCheckpoint.window && latest.valid)
try store.stage(previous:nil,next:latest)
var corrupt=try JSONSerialization.jsonObject(with:Data(contentsOf:store.url)) as! [String:Any]
corrupt["version"]=99
let bad=try JSONSerialization.data(withJSONObject:corrupt)
try bad.write(to:store.url)
rejects { _=try store.read(digest:latest.recent[0],required:false) }
check(try Data(contentsOf:store.url)==bad)
print("PASS: bounded replay window and unreadable newer checkpoint never downgrade to legacy state")

let pendingStore=ReceptionStore(url:root.appendingPathComponent("pending.json"))
let folder=UUID().uuidString
let oldPending=PendingReception(packet:third,folderID:folder,paired:true)
try pendingStore.begin(oldPending)
check(try pendingStore.read()!.mayResume(enabled:true,folder:folder,authorization:nil))
check(!oldPending.mayResume(enabled:false,folder:folder,authorization:nil))
check(!oldPending.mayResume(enabled:true,folder:folder,authorization:UUID()))
let approved=UUID()
let fresh=PendingReception(packet:third,folderID:folder,paired:true,transaction:UUID(),authorization:approved)
rejects {try pendingStore.begin(fresh)}
try pendingStore.complete(expected:oldPending)
try pendingStore.begin(fresh)
rejects {try pendingStore.complete(expected:oldPending)}
check(fresh.mayResume(enabled:true,folder:folder,authorization:approved))
check(!fresh.mayResume(enabled:true,folder:UUID().uuidString,authorization:approved))
check(!fresh.mayResume(enabled:true,folder:folder,authorization:UUID()))
let advanced=try pendingStore.advance(fresh,through:.journal)
rejects {try pendingStore.complete(expected:fresh)}
check(try pendingStore.read()?.through == .journal)
try pendingStore.complete(expected:advanced)
print("PASS: legacy pending packet, identical later transaction, changed folder and revoked consent")

var large=third
large.rows[0].note=String(repeating:"x",count:660_000)
let operation=PendingReception(packet:large,folderID:nil,paired:false,transaction:UUID())
var cursor=try pendingStore.begin(operation)
var stale=cursor
let original=try Data(contentsOf:pendingStore.url)
var changed=original
changed[500_000] ^= 1
try changed.write(to:pendingStore.url,options:.atomic)
rejects {try pendingStore.markCommitted(&cursor,through:.journal)}
rejects {try pendingStore.complete(cursor)}
check(try Data(contentsOf:pendingStore.url)==changed)
try original.write(to:pendingStore.url,options:.atomic)
try pendingStore.markCommitted(&cursor,through:.journal)
rejects {try pendingStore.markCommitted(&stale,through:.personal)}
rejects {try pendingStore.complete(stale)}
check(try pendingStore.read()?.through == .journal)
try pendingStore.complete(cursor)
print("PASS: same-length change in a later chunk and stale progress cannot advance or discard a receipt")

let tx=UUID()
let waiting=PendingReception(packet:third,folderID:nil,paired:false,transaction:tx)
var claim=try pendingStore.begin(waiting)
let attempt=pendingStore.url.appendingPathExtension(tx.uuidString+".writing")
let step=pendingStore.url.appendingPathExtension(tx.uuidString+".step")
var calls=0
try FileManager.default.createDirectory(at:attempt,withIntermediateDirectories:true)
rejects {try pendingStore.perform(&claim,step:.accounts) {calls+=1}}
check(calls==0)
try FileManager.default.removeItem(at:attempt)
try pendingStore.perform(&claim,step:.accounts) {
    let bytes=try Data(contentsOf:attempt)
    check(bytes.count<512 && !String(decoding:bytes,as:UTF8.self).contains("private-"))
    calls+=1
}
let firstStep=try Data(contentsOf:step)
check(calls==1 && claim.operation.through == .accounts)
do {
    try pendingStore.perform(&claim,step:.journal) {throw CocoaError(.fileWriteOutOfSpace)}
    fatalError("disk failure was swallowed")
} catch let error as CocoaError {check(error.code == .fileWriteOutOfSpace)}
check(try Data(contentsOf:step)==firstStep)
check(!FileManager.default.fileExists(atPath:attempt.path))
check(try pendingStore.read()?.uncertain==nil)
try pendingStore.perform(&claim,step:.journal) {calls+=1}
check(calls==2 && claim.operation.through == .journal)
print("PASS: unavailable reservation blocks writes, simulated ENOSPC preserves prior progress, retry promotes a small private marker")
let priorClaim=claim
rejects {try pendingStore.perform(&claim,step:.personal) {throw SyncProblem.rejected}}
let uncertain=try pendingStore.read()!
check(uncertain.uncertain == .personal && uncertain.through == .journal)
rejects {try pendingStore.complete(priorClaim)}
rejects {try pendingStore.perform(&claim,step:.personal) {fatalError("unknown step replayed")}}
try pendingStore.complete(expected:uncertain)
check(!FileManager.default.fileExists(atPath:step.path) && !FileManager.default.fileExists(atPath:attempt.path))
print("PASS: ambiguous cache readback failure requires review and blocks stale dismissal or replay")
""",
    ]
    subprocess.run(["swift", "-"], input="\n".join(parts), text=True,
                   encoding="utf-8", check=True, timeout=180)


if __name__ == "__main__":
    main()
