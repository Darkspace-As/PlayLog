"""Exercise the Games mailbox adapter as two independent cold-start devices.

Run python3 -m tests.integration.game_cloud. No server, credential or provider.
Both sides execute the same controller and store. The active test directory,
device identity, player cache and process singleton switch on each cold boot.
"""
from tests.integration.game_folder_runner import execute, runner_sources
from tests.integration.game_recovery import declaration


def main():
    parts = runner_sources()
    parts = [s.replace("static let root=FileManager", "static var root=FileManager")
             .replace("static let shared=FolderSync()", "static var shared=FolderSync()")
             for s in parts]
    parts += [
        declaration("Sync/FolderSync.swift", "@MainActor enum GameRelayCloud "),
        r"""
func check(_ ok:Bool) {precondition(ok)}
@MainActor func rejects(_ block:() async throws -> Void) async {
    do {try await block();fatalError("unexpected success")} catch {}
}

@MainActor final class Side {
    let id=UUID()
    let directory:URL
    var rows=[Session]()
    var personal=PersonalBundle(profiles:[],shelves:[])
    var key=Data()
    init(_ root:URL) throws {
        directory=root.appendingPathComponent(id.uuidString)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
    }
    func boot() {
        Fixture.defaults.set(id.uuidString,forKey:"mobile.device.v1")
        Fixture.root=directory
        PlayerJournalModel.value=personal
        LocalJournal.rows=rows
        FolderSync.shared=FolderSync()
    }
    func save() {
        rows=LocalJournal.rows
        personal=PlayerJournalModel.value
    }
    func step(_ data:Data?,check:@escaping @Sendable () throws -> Void={}) async throws -> Data? {
        boot();defer {save()}
        return try await GameRelayCloud.step(binding:key,incoming:data,authorize:check)
    }
    func previewManual(_ data:Data) throws -> FolderSync.Review {
        let packet=try GameRelay.decode(data)
        return try FolderSync.shared.plan(packet.changes,personal:PlayerJournalModel(),useBaseline:false,relay:packet.header).1
    }
    func importManual(_ data:Data) throws {
        boot();defer {save()}
        let packet=try GameRelay.decode(data)
        _=try FolderSync.shared.receive(packet.changes,personal:PlayerJournalModel(),pair:false,review:previewManual(data))
    }
    func exportManual() throws -> Data {
        boot();defer {save()}
        let target=FolderSync.shared,model=PlayerJournalModel()
        return try target.issueRelay(target.relayDraft(model),personal:model)
    }
    func state() throws -> GameRelay.State {
        try GameRelay.Store(url:directory.appendingPathComponent("game-relay.v1.json")).read(owner:id)
    }
}
final class Stop:@unchecked Sendable {
    private var calls=0
    private let lock=NSLock()
    func after(_ n:Int) throws {
        lock.lock();defer {lock.unlock()}
        calls+=1
        if calls>n {throw CancellationError()}
    }
}

@MainActor func checkLegacy(_ a:Side,account:BrowserProfile,ledger:AccountLedger,first:Data) async throws {
    let preserved=try a.state(),originalPersonal=a.personal
    let relayStore=GameRelay.Store()
    check(preserved.link?.manualChildren?.count==4)
    check(try !FolderSync.shared.relayStatus()!.legacyPairing)
    check(!String(decoding:first,as:UTF8.self).contains("manualChildren"))
    var invalid=preserved
    invalid.link?.manualChildren=[Data([0])]
    await rejects {try relayStore.commit(invalid,replacing:preserved,owner:a.id)}
    var legacy=preserved
    legacy.link?.manualChildren=nil
    try relayStore.commit(legacy,replacing:preserved,owner:a.id)
    check(try FolderSync.shared.relayStatus()!.legacyPairing)
    check(try !GameRelay.bytes(legacy).contains(Data("manualChildren".utf8)))
    _=try await GameRelayCloud.binding()
    a.personal.profiles[0].revision="another local version";a.boot()
    _=try await GameRelayCloud.binding()
    a.personal.profiles[0].challenges=[];a.boot()
    await rejects {_=try await GameRelayCloud.binding()}
    await rejects {_=try await a.step(nil)}
    a.personal=originalPersonal;a.boot()
    var removed=account
    removed.games=[];removed.selectedIDs=[]
    _=try ledger.commit([removed],at:ledger.read().revision)
    await rejects {_=try await GameRelayCloud.binding()}
    await rejects {_=try await a.step(nil)}
    try relayStore.commit(preserved,replacing:legacy,owner:a.id)
    await rejects {_=try await GameRelayCloud.binding()}
    _=try ledger.commit([account],at:ledger.read().revision)
    a.personal.profiles[0].pastCompletions=[];a.boot()
    await rejects {_=try await GameRelayCloud.binding()}
    await rejects {_=try await a.step(nil)}
    a.personal=originalPersonal
    a.personal.profiles[0].note="non-destructive change";a.boot()
    _=try await GameRelayCloud.binding()
    a.personal=originalPersonal
    check(try a.state().link?.turn==2)
    print("PASS: legacy parent proof, manual child digests, invalid markers and lost product, completion or challenge blocked")

}

@MainActor func checkCombinedSize(_ b:Side,initial:Session,fifth:Data) async throws {
    let before=b.rows
    var localLarge=initial
    localLarge.id="local-large"
    localLarge.note=String(repeating:"a",count:12_000_000)
    var remoteLarge=localLarge
    remoteLarge.id="remote-large"
    b.rows.append(localLarge)
    var large=try GameRelay.decode(fifth)
    large.changes.rows=[remoteLarge]
    let priorWrites=LocalJournal.writes
    do {
        _=try await b.step(large.encode())
        fatalError("merged record would exceed the v1 snapshot limit")
    } catch TransferFailure.large {}
    check(try b.state().link?.turn==4 && LocalJournal.writes==priorWrites)
    check(try ReceptionStore().read()==nil)
    b.rows=before
    print("PASS: two valid 12 MB additions exceed 24 MB together, rejected before journal or receipt writes")
}

final class Revocations:@unchecked Sendable {
    private let lock=NSLock()
    private var count=0
    func observe(_ note:Notification) {
        precondition(note.object==nil)
        lock.lock();defer {lock.unlock()}
        count+=1
    }
    var total:Int {
        lock.lock();defer {lock.unlock()}
        return count
    }
}

final class ReadGate:@unchecked Sendable {
    let entered=DispatchSemaphore(value:0)
    let proceed=DispatchSemaphore(value:0)
    func block() {
        entered.signal()
        // If the library is read inline on the main actor, the test fails
        // here instead of deadlocking the entire test process.
        precondition(proceed.wait(timeout:.now()+10) == .success)
    }
    @MainActor func suspendUntilReading() async throws {
        for _ in 0..<2000 {
            if entered.wait(timeout:.now()) == .success {return}
            try await Task.sleep(nanoseconds:5_000_000)
        }
        fatalError("worker never reached the journal")
    }
}

@MainActor func checkPendingRead(_ device:Side,data:Data) async throws {
    let before=try device.state()
    for mode in 0..<4 {
        let gate=ReadGate()
        LocalJournal.onRead=gate.block
        let candidate=mode==3 ? data+Data([0]):data
        let task=Task {try await GameRelayCloud.validateOutgoing(binding:device.key,data:candidate)}
        try await gate.suspendUntilReading()
        switch mode {
        case 0,3:
            let ledger=AccountLedger(scope:"local")
            let current=try ledger.read()
            _=try ledger.commit(current.accounts,at:current.revision)
        case 1:
            Fixture.defaults.set(Data([1]),forKey:"playlog.personal.v2.local")
        default:task.cancel()
        }
        gate.proceed.signal()
        do {
            let valid=try await task.value
            check(mode==3 && !valid)
        } catch is GameRelayCloud.RetryableChange {check(mode==0 || mode==1)}
          catch is CancellationError {check(mode==2)}
        LocalJournal.onRead=nil
        Fixture.defaults.removeObject(forKey:"playlog.personal.v2.local")
    }
    check(try GameRelay.bytes(device.state())==GameRelay.bytes(before))
    print("PASS: main actor stays responsive; two concurrent edits invalidate the read and cancellation never mutates the outbox")
}

@MainActor func checkSendPreparation(_ device:Side) async throws {
    let before=try device.state()
    for mode in 0..<3 {
        let gate=ReadGate(),grant=Stop(),limit=before.link?.waiting==true ? 2:3
        LocalJournal.onRead=gate.block
        let task=Task {
            try await GameRelayCloud.step(binding:device.key,incoming:nil) {
                try grant.after(mode==2 ? limit:100)
            }
        }
        try await gate.suspendUntilReading()
        if mode==0 {task.cancel()}
        if mode==1 {try Data([1]).write(to:LocalJournal.url,options:.atomic)}
        gate.proceed.signal()
        do {
            _=try await task.value
            fatalError("upload prepared from invalid source")
        } catch is GameRelayCloud.RetryableChange {check(mode==1)}
          catch is CancellationError {check(mode != 1)}
        LocalJournal.onRead=nil
        check(try GameRelay.bytes(device.state())==GameRelay.bytes(before))
        check(try ReceptionStore().read()==nil)
    }
    if before.link?.waiting==true {print("PASS: cancelled build, journal replacement and permission expiry never stage a new item or consume a retry")}
}

@MainActor func checkReceivePreparation(_ device:Side,packet:Data) async throws {
    let before=try device.state(),rows=LocalJournal.rows,writes=LocalJournal.writes
    for cancel in [true,false] {
        let gate=ReadGate()
        LocalJournal.onRead=gate.block
        let task=Task {
            try await GameRelayCloud.step(binding:device.key,incoming:packet) {}
        }
        try await gate.suspendUntilReading()
        if cancel {task.cancel()}
        else {
            let ledger=AccountLedger(scope:"local"),book=try ledger.read()
            _=try ledger.commit(book.accounts,at:book.revision)
        }
        gate.proceed.signal()
        do {
            _=try await task.value
            fatalError("invalid receive started")
        } catch is GameRelayCloud.RetryableChange {check(!cancel)}
          catch is CancellationError {check(cancel)}
        LocalJournal.onRead=nil
        check(try ReceptionStore().read()==nil)
        check(try GameRelay.bytes(device.state())==GameRelay.bytes(before))
        check(rows==LocalJournal.rows && writes==LocalJournal.writes)
    }
    print("PASS: while a new inbound packet is compared, another window can edit or cancel without creating a receipt")
}

@MainActor func checkLargeRead(_ device:Side,data:Data) async throws {
    let original=LocalJournal.rows
    defer {LocalJournal.rows=original;LocalJournal.onRead=nil}
    let gate=ReadGate()
    LocalJournal.onRead=gate.block
    for index in 0..<10_000 {
        var row=original[0]
        row.id="large-"+String(index)
        LocalJournal.rows.append(row)
    }
    let task=Task {try await GameRelayCloud.validateOutgoing(binding:device.key,data:data)}
    try await gate.suspendUntilReading()
    var beats=0
    let actor=Task { @MainActor in
        while !Task.isCancelled {
            beats+=1
            do {try await Task.sleep(nanoseconds:5_000_000)} catch {return}
        }
    }
    defer {actor.cancel()}
    gate.proceed.signal()
    let valid=try await task.value
    actor.cancel();LocalJournal.onRead=nil
    check(valid && LocalJournal.rows.count==10_001)
    print("PASS: 10,001 local records, unchanged staged record accepted; main actor 5 ms timer ticks during worker read:",beats)
    LocalJournal.rows[9_900].title=""
    do {
        _=try await GameRelayCloud.validateOutgoing(binding:device.key,data:data)
        fatalError("corrupt local row accepted")
    } catch TransferFailure.invalid {}
}

@MainActor func checkAccountWrite(_ account:BrowserProfile) async throws {
    let ledger=AccountLedger(scope:"local"),initial=try ledger.read()
    let original=try Data(contentsOf:ledger.file)
    let source=try FolderSync.CloudAccounts()
    var large=account
    large.games=(1...5000).map{Candidate(title:"Synthetic "+String($0),appId:String($0),cover:"")}
    let draft=try source.preparing([large])
    await rejects {try draft.publish {throw CancellationError()}}
    check(try Data(contentsOf:ledger.file)==original)
    var changed=original
    changed[original.count-2] ^= 1
    try changed.write(to:ledger.file,options:.atomic)
    await rejects {try draft.publish {fatalError("damaged source accepted")}}
    check(try Data(contentsOf:ledger.file)==changed)
    try FileManager.default.removeItem(at:ledger.file)
    await rejects {try draft.publish {fatalError("missing ledger recreated")}}
    try original.write(to:ledger.file,options:.atomic)
    try draft.publish {}
    let loaded=try ledger.read()
    check(loaded.accounts.first?.library.count==5000 && loaded.revision==initial.revision+1)
    await rejects {try draft.publish {fatalError("obsolete draft reused")}}
    try original.write(to:ledger.file,options:.atomic)
    print("PASS: 5,000-product account preflight rejects cancellation, source loss, equal-size mutation and stale reuse")
}

@MainActor func exercise() async throws {
    let revocations=Revocations()
    let observer=NotificationCenter.default.addObserver(forName:GameRelayCloud.pairingRevoked,object:nil,queue:nil) {
        revocations.observe($0)
    }
    defer {NotificationCenter.default.removeObserver(observer)}
    let root=Fixture.root
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    defer {
        Fixture.defaults.removePersistentDomain(forName:Fixture.suite)
        try? FileManager.default.removeItem(at:root)
    }
    let a=try Side(root),b=try Side(root)
    Fixture.root=a.directory
    await rejects {_=try await GameRelayCloud.binding()}
    check(Fixture.defaults.string(forKey:"mobile.device.v1")==nil)
    check(try FileManager.default.contentsOfDirectory(atPath:a.directory.path).isEmpty)
    let initial=Session(id:"synthetic",title:"A",platform:"Steam",device:"first",start:100,end:130,rev:5)
    a.rows=[initial]
    a.personal=PersonalBundle(profiles:[PersonalProfile(identity:PersonalIdentity(initial),revision:"v1",
        completedAt:92,challenges:[PersonalChallenge(title:"known")],pastCompletions:[87])],shelves:[])
    a.boot()
    var account=BrowserProfile(site:.steam,alias:"Fixture",id:UUID())
    account.transferID=String(repeating:"e",count:64)
    try account.receive([Candidate(title:"Synthetic",appId:"42",cover:"")])
    let ledger=AccountLedger(scope:"local")
    let book=try ledger.load()
    _=try ledger.commit([account],at:book.revision)
    try await checkAccountWrite(account)
    let first=try a.exportManual()
    await rejects {_=try await GameRelayCloud.binding()}
    try b.importManual(first)
    await rejects {_=try await GameRelayCloud.binding()}
    let manual=try b.exportManual()
    b.key=try await GameRelayCloud.binding()
    check(try await b.step(nil)==nil)
    check(try await !GameRelayCloud.validateOutgoing(binding:b.key,data:manual))
    try a.importManual(manual)
    a.key=try await GameRelayCloud.binding()
    check(a.key != b.key && a.key.count==48 && b.key.count==48)
    check(try await !GameRelayCloud.validate(binding:b.key))
    let secondConfiguration=try await GameRelayCloud.binding()
    check(secondConfiguration != a.key)
    var changedNonce=secondConfiguration;changedNonce[0] ^= 1
    check(try await !GameRelayCloud.validate(binding:changedNonce))
    print("PASS: read-only cold start, reciprocal manual pairing required, no implicit manual publication")

    try await checkLegacy(a,account:account,ledger:ledger,first:first)
    a.rows[0].note="A updated";a.rows[0].rev+=1
    await rejects {_=try await a.step(nil,check:{throw CancellationError()})}
    check(try a.state().link?.turn==2)
    try await checkSendPreparation(a)
    let third=try await a.step(nil)!
    check(try GameRelay.decode(third).header.turn==3)
    check(try await GameRelayCloud.validateOutgoing(binding:a.key,data:third))
    try await checkPendingRead(a,data:third)
    try await checkLargeRead(a,data:third)
    try await checkSendPreparation(a)
    let rawLedger=try Data(contentsOf:GameRelay.Store().url)
    check(!String(decoding:rawLedger,as:UTF8.self).contains(a.key.base64EncodedString()))
    check(try await !GameRelayCloud.validateOutgoing(binding:a.key,data:manual))
    check(try await a.step(nil)==third)
    check(try await !GameRelayCloud.validate(binding:secondConfiguration))
    let originalBinding=a.key
    a.key=try await GameRelayCloud.binding()
    check(a.key != originalBinding)
    check(try await !GameRelayCloud.validateOutgoing(binding:a.key,data:third))
    await rejects {_=try await a.step(nil)}
    a.key=originalBinding
    check(try await a.step(nil)==third)
    print("PASS: fresh configuration nonce and old unpublished outbox cannot be reused at another endpoint")
    a.rows[0].note="edited after encryption";a.boot()
    check(try await !GameRelayCloud.validateOutgoing(binding:a.key,data:third))
    await rejects {_=try await a.step(nil)}
    a.rows[0].note="A updated"
    check(try !FolderSync.shared.relayStatus()!.deliveryConfirmed)
    let idleReads=LocalJournal.reads
    for _ in 0..<3 {check(try await a.step(third)==nil)}
    check(try FolderSync.shared.relayStatus()!.deliveryConfirmed)
    check(LocalJournal.reads==idleReads)
    print("PASS: repeated GET of the exact issued bundle skips full local library scans")
    check(try await !GameRelayCloud.validateOutgoing(binding:a.key,data:third))
    await rejects {_=try await a.step(nil)}
    print("PASS: first PUT, pre-authorization failure, local commit before transport, exact retry and stale upload gate")

    var added=initial;added.id="B-new";added.title="B";added.rev=1
    b.rows.append(added)
    b.boot()
    try await checkReceivePreparation(b,packet:third)
    let interruption=Stop()
    await rejects {_=try await b.step(third,check:{try interruption.after(7)})}
    check(try b.state().link?.turn==3)
    let knownB=b.rows.firstIndex{$0.id=="synthetic"}!
    check(b.rows[knownB].note=="A updated" && b.rows[knownB].rev==2)
    let mergedWrites=LocalJournal.writes
    let committed=try ReceptionStore().read()!
    let committedLink=try b.state().link!
    check(committed.through == .journal && committed.transaction != nil)
    check(committedLink.cloud?.acceptedTransaction==committed.transaction)
    await rejects {_=try await b.step(nil)}
    await rejects {_=try await b.step(manual)}
    let originalGrant=b.key
    b.key=try committedLink.binding()
    await rejects {_=try await b.step(third)}
    b.key=originalGrant
    let beforeCleanup=Stop()
    await rejects {_=try await b.step(third,check:{try beforeCleanup.after(2)})}
    check(try ReceptionStore().read()!.matches(committed))
    check(LocalJournal.writes==mergedWrites)
    let fourth=try await b.step(third)!
    check(try ReceptionStore().read()==nil && !FolderSync.shared.needsRecovery)
    print("PASS: only exact committed transaction, mailbox and live grant may clear interrupted cleanup")
    check(b.rows[knownB].note=="A updated" && b.rows[knownB].rev==2 && mergedWrites==LocalJournal.writes)
    print("PASS: interruption after durable receive before reply does not reapply an accepted journal")
    check(try GameRelay.decode(fourth).changes.rows.map(\.id)==["B-new"])
    check(try await b.step(third)==fourth)
    b.key=try await GameRelayCloud.binding()
    await rejects {_=try await b.step(third)}
    check(try await !GameRelayCloud.validateOutgoing(binding:b.key,data:fourth))
    check(try await b.step(fourth)==nil)
    await rejects {_=try await b.step(third)}
    await rejects {_=try await b.step(nil)}
    await rejects {_=try await b.step(first)}
    check(try b.state().link?.turn==4)
    a.boot()
    a.key=try await GameRelayCloud.binding()
    let fifth=try await a.step(fourth)!
    check(a.rows.count==2 && a.rows.map(\.id)==["B-new","synthetic"])
    check(try GameRelay.decode(fifth).changes.rows.isEmpty)
    check(try await GameRelayCloud.validate(binding:a.key))
    check(try await !GameRelayCloud.validateOutgoing(binding:a.key,data:third))
    print("PASS: both directions across restarts, retry against exact predecessor, rejected rollback and empty acknowledgement")

    let before=b.rows
    b.rows.removeLast()
    b.boot()
    check(try await GameRelayCloud.validate(binding:b.key))
    await rejects {_=try await b.step(fifth)}
    check(try b.state().link?.turn==4)
    b.rows=before
    try await checkCombinedSize(b,initial:initial,fifth:fifth)
    let prior=b.personal
    b.personal.profiles[0].challenges=[]
    await rejects {_=try await b.step(fifth)}
    b.personal=prior
    var missing=try GameRelay.decode(fifth)
    var profile=prior.profiles[0];profile.challenges=[];profile.revision="v2"
    missing.changes.personal.profiles=[profile]
    let dropped=try missing.encode()
    await rejects {_=try await b.step(dropped)}
    check(try b.state().link?.turn==4)
    check(b.personal.profiles==prior.profiles)
    let ledgerB=AccountLedger(scope:"local")
    let originalBook=try ledgerB.read()
    var swapped=account
    swapped.externalID="id/fixture"
    var replaced=try GameRelay.decode(fifth)
    replaced.changes.accounts=[PortableAccount(swapped)]
    await rejects {_=try await b.step(replaced.encode())}
    var emptyAccount=account
    emptyAccount.games=[];emptyAccount.selectedIDs=[]
    replaced.changes.accounts=[PortableAccount(emptyAccount)]
    await rejects {_=try await b.step(replaced.encode())}
    check(try ledgerB.read().revision==originalBook.revision)
    print("PASS: automatic reception cannot reassign a linked player or drop a nested platform game")
    print("PASS: local deletion, missing challenge and inbound nested removal freeze without a partial import")

    let rowB=b.rows.firstIndex{$0.id=="synthetic"}!
    b.rows[rowB].note="B edit";b.rows[rowB].rev+=1
    var sibling=added;sibling.id="B-more";b.rows.append(sibling)
    let sixth=try await b.step(fifth)!
    let original=a.rows
    let rowA=a.rows.firstIndex{$0.id=="synthetic"}!
    a.rows[rowA].note="A edit";a.rows[rowA].rev+=1
    let countBefore=LocalJournal.writes
    await rejects {_=try await a.step(sixth)}
    check(a.rows.count==2 && a.rows[rowA].note=="A edit" && countBefore==LocalJournal.writes)
    check(try a.state().link?.turn==5)
    a.rows=original
    let stop=Stop()
    await rejects {_=try await a.step(sixth,check:{try stop.after(4)})}
    check(try a.state().link?.turn==5)
    check(try ReceptionStore().read()==nil)
    LocalJournal.fail=true
    await rejects {_=try await a.step(sixth)}
    LocalJournal.fail=false
    check(try ReceptionStore().read()?.relay?.turn==6)
    check(try await GameRelayCloud.validate(binding:a.key))
    await rejects {_=try await a.step(sixth)}
    a.boot()
    let (restored,proposal,review)=try FolderSync.shared.relayRecoveryPlan(PlayerJournalModel())
    check(try restored.encode()==sixth && review.interrupted && !review.keepExisting)
    check(proposal.events.count==2)
    _=try FolderSync.shared.receive(restored.changes,personal:PlayerJournalModel(),pair:false,review:review)
    a.save()
    check(revocations.total==1)
    await rejects {_=try FolderSync.shared.relayRecoveryPlan(PlayerJournalModel())}
    check(a.rows.count==3 && a.rows.first(where:{$0.id=="synthetic"})?.note=="B edit")
    check(try await !GameRelayCloud.validate(binding:a.key))
    print("PASS: all-or-nothing conflict freeze, late revocation, failed write, explicit recovery invalidates old cloud binding")

    a.key=try await GameRelayCloud.binding()
    var fresh=BrowserProfile(site:.steam,alias:"New local account",id:UUID(),externalID:"id/tester",automatic:true)
    fresh.transferID=String(repeating:"d",count:64)
    let current=try ledger.read()
    _=try ledger.commit(current.accounts+[fresh],at:current.revision)
    let seventh=try await a.step(sixth)!
    let seventhPacket=try GameRelay.decode(seventh)
    check(seventhPacket.changes.accounts.map(\.alias)==[fresh.alias])
    _=try await b.step(seventh)
    let imported=try ledgerB.read().accounts.first{$0.alias==fresh.alias}
    check(imported?.automatic==false && imported?.externalID==fresh.externalID)
    a.boot()
    print("PASS: two-device account addition round trip retains the player and never imports an automatic opt-in")
    let expected=try FolderSync.shared.relayStatus()!
    try FolderSync.shared.closeRelay(expected)
    check(revocations.total==2)
    check(try await !GameRelayCloud.validate(binding:a.key))
    check(try await !GameRelayCloud.validateOutgoing(binding:a.key,data:seventh))
    await rejects {_=try await a.step(sixth)}
    print("PASS: ending a session invalidates both subsequent steps and the previously staged upload")
}
try await exercise()
""",
    ]
    execute(parts)


if __name__ == "__main__":
    main()
