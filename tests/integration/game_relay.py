"""Two offline peers exercising the real Games relay and local receipts.

Run python3 -m tests.integration.game_relay. Stable fixture tokens replace
CryptoKit. All device IDs, game content and store directories are synthetic.
"""
import subprocess

from tests.integration.game_accounts import model_sources
from tests.integration.game_recovery import declaration


def main():
    parts = model_sources() + [
        declaration("Sync/FolderSync.swift", "struct GameRelay:"),
        declaration("Sync/MobileSyncPanel.swift", "struct GameRelayProtection:"),
        r"""
enum TransferFolder {
    static var tokens=[Data:Data]()
    static func fingerprint(_ input:Data)->Data {
        if let value=tokens[input] {return value}
        var result=Data(repeating:0,count:24)
        withUnsafeBytes(of:UInt64(tokens.count+1).bigEndian) {result.append(contentsOf:$0)}
        tokens[input]=result
        return result
    }
}
func check(_ ok:Bool){precondition(ok)}
func rejects(_ body:() throws -> Void) {
    do {try body();fatalError("unexpected success")} catch {}
}
let a=UUID(),b=UUID(),c=UUID()
let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
defer {try? FileManager.default.removeItem(at:folder)}
let firstStore=GameRelay.Store(url:folder.appendingPathComponent("A.json"))
let secondStore=GameRelay.Store(url:folder.appendingPathComponent("B.json"))
let empty=PersonalBundle(profiles:[],shelves:[])
let first=Session(id:"initial",title:"unchanged-secret",platform:"Steam",device:"remote",start:1,end:10,rev:17)
var second=first;second.id="second";second.title="changed";second.note="original"
let profile=PersonalProfile(identity:PersonalIdentity(first),revision:"fixture",note:"unchanged-note")
let shelf=SmartShelf(name:"unchanged-shelf",platform:"",progress:"",collection:"",search:"")
let bundle=PersonalBundle(profiles:[profile],shelves:[shelf])
var source=BrowserProfile(site:.steam,alias:"Local1",id:UUID())
source.transferID=String(repeating:"a",count:64)
source.nickname="unchanged-person"
let account=PortableAccount(source)
let book=AccountLedger.Book(version:1,revision:0,accounts:[source])
var alice=MobileTransfer(device:a,accounts:[account],rows:[first,second],personal:bundle)
var bob=MobileTransfer(device:b,accounts:[],rows:[],personal:empty)
let none=GameRelay.State()
var oversized=alice
oversized.rows[0].note=String(repeating:"x",count:MobileTransfer.limit)
rejects {_=try none.draft(oversized)}
oversized.rows.removeAll()
check(!FileManager.default.fileExists(atPath:firstStore.url.path))
print("PASS: oversized first export rejected without creating a session")
let offer=try none.draft(alice)
let start=try none.advancing(offer,owner:a,sending:true)
try firstStore.commit(start,replacing:none,owner:a)
let offerBytes=try offer.encode()
// The host performs real encryption. A fixed opaque test token lets the
// Games contract check call order, encoding and failures without a cipher.
let passphrase=String(repeating:"é",count:12)
let composed=String(repeating:"e\u{301}",count:12)
let opaque=Data(repeating:0x42,count:offerBytes.count+80)
let bridge=GameRelayProtection(
    seal:{bytes,secret in
        guard bytes==offerBytes,secret==passphrase else {throw TransferFailure.invalid}
        return opaque
    },
    open:{bytes,secret in
        guard bytes==opaque,secret==passphrase else {throw TransferFailure.invalid}
        return offerBytes
    },
    recognizes:{$0==opaque},validPassword:{$0 != "denied by host"})
check(try bridge.password(composed,repeatValue:passphrase).utf8.elementsEqual(passphrase.utf8))
for invalid in ["short",String(repeating:" ",count:20),"abcde\u{0}123456789",
                String(repeating:"é",count:513),"denied by host"] {
    rejects {_=try bridge.password(invalid)}
}
rejects {_=try bridge.password(composed,repeatValue:"wrong repeat")}
check(try bridge.password(String(repeating:"é",count:512)).utf8.count==1024)
let sealed=try await Task.detached {try bridge.protect(offerBytes,with:composed)}.value
check(sealed==opaque)
let unlocked=try await Task.detached {try bridge.unlock(opaque,with:composed)}.value
check(try unlocked.encode()==offerBytes)
rejects {_=try bridge.unlock(opaque,with:"incorrect fixture")}
rejects {_=try bridge.unlock(offerBytes,with:passphrase)}
let invalidService=GameRelayProtection(seal:{raw,_ in raw},open:{_,_ in Data("{}".utf8)},
    recognizes:{_ in true},validPassword:{_ in true})
rejects {_=try invalidService.protect(offerBytes,with:passphrase)}
rejects {_=try invalidService.unlock(opaque,with:passphrase)}
let cancelled=Task.detached {
    while !Task.isCancelled {await Task.yield()}
    return try bridge.protect(offerBytes,with:passphrase)
}
cancelled.cancel()
do {_=try await cancelled.value;fatalError("cancelled protection continued")} catch is CancellationError {}
print("PASS: NFC, password limits, host rejection, cancellation, opaque output and post-unlock validation")

let loaded=try firstStore.read(owner:a)
alice.rows[0].note="newer-edit"
check(try loaded.draft(alice).encode()==offerBytes)
alice.rows[0]=first
rejects {_=try firstStore.read(owner:c)}
rejects {try firstStore.commit(start,replacing:none,owner:a)}
rejects {_=try start.advancing(offer,owner:a,sending:false)}
let received=try GameRelay.decode(offerBytes)
let joined=try none.advancing(received,owner:b,sending:false)
try secondStore.commit(joined,replacing:none,owner:b)
rejects {_=try joined.advancing(received,owner:b,sending:false)}
check(try !String(decoding:Data(contentsOf:secondStore.url),as:UTF8.self).contains("unchanged-"))
print("PASS: issued offer, exact re-export after edits, two independent owners, stale CAS and duplicate rejection")

bob.accounts=received.changes.accounts
bob.rows=received.changes.rows.map{var r=$0;r.rev=1;return r}
bob.personal=received.changes.personal
bob.personal.profiles[0].revision="different"
let emptyAck=try joined.draft(bob)
check(emptyAck.changes.rows.isEmpty && emptyAck.changes.accounts.isEmpty && !emptyAck.changes.personal.hasData)
bob.rows[1].note="B-edited";bob.rows[1].rev=2
var third=second;third.id="new";third.note="new";third.rev=1;third.account="Local1"
bob.rows.append(third)
let reply=try joined.draft(bob)
check(reply.header.turn==2 && reply.header.recipient==a && reply.changes.rows.map(\.id)==["second","new"])
let replyBytes=try reply.encode()
check(replyBytes.count<offerBytes.count && !String(decoding:replyBytes,as:UTF8.self).contains("unchanged-"))
let sent=try joined.advancing(reply,owner:b,sending:true)
try secondStore.commit(sent,replacing:joined,owner:b)
let back=try start.advancing(GameRelay.decode(replyBytes),owner:a,sending:false)
let (old,known)=try start.comparison(reply.changes,current:alice)
let incoming=try TransferMerge(reply.changes,current:alice,book:book,previous:old,
                               reappeared:known,independentRevisions:true)
check(incoming.events.map(\.id)==["second","new"] && incoming.events[0].rev==17 && incoming.events[1].rev==0)
check(incoming.conflicts.isEmpty)
print("PASS: empty acknowledgement, only changes travel, new row and update across independent local revisions")

alice.rows[1].note="A-edited";alice.rows[1].rev+=1
let (concurrent,protected)=try start.comparison(reply.changes,current:alice)
let conflict=try TransferMerge(reply.changes,current:alice,book:book,previous:concurrent,
                               reappeared:protected,independentRevisions:true)
check(conflict.events.map(\.id)==["new"] && conflict.conflicts.count==1)
var removed=alice;removed.rows.removeLast()
let (same,prior)=try start.comparison(reply.changes,current:removed)
let protectedMerge=try TransferMerge(reply.changes,current:removed,book:book,previous:same,
                                    reappeared:prior,independentRevisions:true)
check(protectedMerge.events.map(\.id)==["new"] && protectedMerge.conflicts.count==1)
var other=source;other.transferID=String(repeating:"c",count:64)
removed.accounts=[PortableAccount(other)]
let unlinked=try start.link!.index.unlinked(reply.changes,current:removed)
check(unlinked==Set([["Steam","Local1"]]))
let blocked=try TransferMerge(reply.changes,current:removed,book:AccountLedger.Book(version:1,revision:0,accounts:[other]),
    previous:same,reappeared:prior,independentRevisions:true,unlinked:unlinked)
check(blocked.events.isEmpty)
print("PASS: independent edits, local deletion and reassigned platform identity do not overwrite user records")

alice.rows.append(third)
let answer=try back.draft(alice)
check(answer.header.turn==3 && answer.changes.rows.map(\.id)==["second"])
let next=try back.advancing(answer,owner:a,sending:true)
let returned=try sent.advancing(answer,owner:b,sending:false)
let (reviewed,knownB)=try sent.comparison(answer.changes,current:bob)
let alternative=try TransferMerge(answer.changes,current:bob,book:book,previous:reviewed,
                                  reappeared:knownB,independentRevisions:true)
check(alternative.events.count==1 && alternative.events[0].note=="A-edited")
bob.rows[1]=alternative.events[0];bob.rows[1].rev+=1
let confirmation=try returned.draft(bob)
check(confirmation.changes.rows.isEmpty && confirmation.header.turn==4)
_=try next.advancing(confirmation,owner:a,sending:false)
print("PASS: four alternating turns, explicitly returned local edit and convergence without a revision echo")

var title=first;title.kind="library";title.appId="123";title.minutes=500
var progress=profile;progress.status="通关";progress.completedAt=200
let tracked=MobileTransfer(device:a,accounts:[],rows:[title],
    personal:PersonalBundle(profiles:[progress],shelves:[]))
let initial=try none.draft(tracked)
let active=try none.advancing(initial,owner:a,sending:true)
var alteredProgress=MobileTransfer(device:b,accounts:[],rows:tracked.rows,personal:tracked.personal)
alteredProgress.rows[0].minutes=420
alteredProgress.personal.profiles[0].completedAt=100
func examine(_ update:MobileTransfer) throws -> TransferMerge {
    let (base,protected)=try active.comparison(update,current:tracked)
    return try TransferMerge(update,current:tracked,book:AccountLedger.Book(version:1,revision:0,accounts:[]),
                             previous:base,reappeared:protected,independentRevisions:true)
}
let protectedHistory=try examine(alteredProgress)
check(protectedHistory.conflicts.count==2 && protectedHistory.events.isEmpty && protectedHistory.changedPersonal==0)
alteredProgress.rows[0].minutes=nil
check(try examine(alteredProgress).events.isEmpty)
alteredProgress.rows[0].minutes=700
alteredProgress.personal.profiles[0].pastCompletions=[200]
let more=try examine(alteredProgress)
check(more.changedPersonal==1 && more.events.first?.minutes==700 && more.events.first?.kind=="library")
check(more.personal.profiles[0].revision != profile.revision)
var newOwner=source;newOwner.transferID=String(repeating:"b",count:64)
var replaced=reply.changes;replaced.accounts=[PortableAccount(newOwner)]
var missing=alice;missing.accounts=[]
let (matching,occupied)=try start.comparison(replaced,current:missing)
let aliasAttempt=try TransferMerge(replaced,current:missing,book:AccountLedger.Book(version:1,revision:0,accounts:[]),
                                   previous:matching,reappeared:occupied,independentRevisions:true)
check(aliasAttempt.changedAccounts==0 && !aliasAttempt.events.contains{$0.id==third.id})
print("PASS: no cumulative regression, synthetic sessions, lost completion dates or silently reused aliases")

func forged(_ source:UUID,_ target:UUID,_ turn:Int,_ head:Data)->GameRelay {
    let header=GameRelayHeader(session:offer.header.session,turn:turn,recipient:target,parent:head)
    let packet=MobileTransfer(device:source,accounts:[],rows:[],personal:empty)
    return GameRelay(header:header,changes:packet)
}
rejects {_=try sent.advancing(forged(c,b,3,answer.header.parent!),owner:b,sending:false)}
rejects {_=try sent.advancing(forged(a,c,3,answer.header.parent!),owner:b,sending:false)}
rejects {_=try sent.advancing(forged(a,b,5,answer.header.parent!),owner:b,sending:false)}
rejects {_=try sent.advancing(forged(a,b,3,Data(repeating:9,count:32)),owner:b,sending:false)}
rejects {_=try sent.advancing(reply,owner:b,sending:true)}
rejects {_=try GameRelay.decode(alice.encode())}
rejects {_=try MobileTransfer.decode(offerBytes)}
let altered=String(decoding:replyBytes,as:UTF8.self).replacingOccurrences(of:"B-edited",with:"modified")
rejects {_=try GameRelay.decode(Data(altered.utf8))}
let retired=try sent.closing()
try secondStore.commit(retired,replacing:sent,owner:b)
rejects {_=try secondStore.read(owner:b).advancing(offer,owner:b,sending:false)}
check(try secondStore.read(owner:b).draft(bob).header.session != offer.header.session)
let broken=Data("{}".utf8)
try broken.write(to:firstStore.url)
rejects {_=try firstStore.read(owner:a)}
check(try Data(contentsOf:firstStore.url)==broken)
try FileManager.default.removeItem(at:firstStore.url)
rejects {_=try firstStore.read(owner:a)}
print("PASS: wrong owner, target, turn, parent, changed payload, legacy isolation, retired session and missing state")
""",
    ]
    subprocess.run(["swift", "-"], input="\n".join(parts), text=True, encoding="utf-8", check=True, timeout=180)


if __name__ == "__main__":
    main()
