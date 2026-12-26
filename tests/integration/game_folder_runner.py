"""Run the actual Games folder coordinator against isolated Swift fixtures.

Run python3 -m tests.integration.game_folder_runner. Replace only the platform
edges (SwiftUI, cloud provider, UI messages, credentials, and journal stores).
Use the real review, merge, receipts, permission checks and cancellation logic.
"""
import subprocess
from tests.integration.game_accounts import model_sources
from tests.integration.game_recovery import declaration


def runner_sources():
    parts = model_sources()
    parts[2] = r"""
#if os(Linux)
extension URL {
    func startAccessingSecurityScopedResource()->Bool {fatalError("no provider access")}
    func stopAccessingSecurityScopedResource() {fatalError("no provider access")}
    struct Options:OptionSet {
        let rawValue:Int
        static let minimalBookmark=Options(rawValue:1)
    }
    func bookmarkData(options:Options,includingResourceValuesForKeys:[String]?,relativeTo:URL?) throws -> Data {
        fatalError("no provider access")
    }
}
#endif
enum Fixture {
    static let suite="games-fixture-"+UUID().uuidString
    static let defaults=UserDefaults(suiteName:suite)!
    static let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    static var inputs=[MobileTransfer]()
    static var pause=false
    static let entered=DispatchSemaphore(value:0)
    static var fingerprints=[Data:Data]()
}
enum SHA256 {
    static func hash(data:Data)->[UInt8] {
        precondition(data==Data("local".utf8))
        return [UInt8](repeating:1,count:32)
    }
}
enum LocalJournal {
    static var url:URL {Fixture.root.appendingPathComponent("journal.fixture")}
    static var rows=[Session]()
    static var fail=false
    static var writes=0
    static var reads=0
    static var onRead:(()->Void)?
    static var cancelAfterSave=false
    static func read() throws -> [Session] {onRead?();reads+=1;return rows}
    static func cloudSource() throws -> GameJournalUpdate.Source {
        let saved=try read()
        return GameJournalUpdate.Source(rows:saved,bytes:try GameRelay.bytes(saved))
    }
    static func publishCloud(_ update:GameJournalUpdate,authorize:() throws -> Void) throws {
        guard try GameRelay.bytes(rows)==update.prior else {throw SyncProblem.conflict}
        try authorize()
        if fail {throw TransferFailure.busy}
        rows=try JSONDecoder().decode([Session].self,from:update.bytes)
        writes+=1
        if cancelAfterSave {withUnsafeCurrentTask {$0?.cancel()}}
    }
    static func save(_ input:[Session]) throws -> [Session] {
        if fail {throw TransferFailure.busy}
        for var row in input {
            if let index=rows.firstIndex(where:{$0.id==row.id}) {
                precondition(rows[index].rev==row.rev)
                row.rev+=1;rows[index]=row
            } else {precondition(row.rev==0);row.rev=1;rows.append(row)}
        }
        writes+=1
        if cancelAfterSave {withUnsafeCurrentTask {$0?.cancel()}}
        return rows
    }
}
struct PlayerJournalModel {
    func configure(_ base:URL?,key:String) {precondition(base==nil && key.isEmpty)}
    static func validTransferBundle(_ data:PersonalBundle)->Bool {Self().validBundle(data)}
    var canMergeLocal=true
    func reloadCache()->Bool {true}
    static var fail=false
    static var value=PersonalBundle(profiles:[],shelves:[])
    static var writes=0
    func validBundle(_ data:PersonalBundle)->Bool {data.version==1 && data.profiles.count<=1 && data.shelves.isEmpty}
    static func checkedLocalBundle() throws -> PersonalBundle {value}
    func applyTransfer(_ value:PersonalBundle) throws {
        if Self.fail {throw TransferFailure.busy}
        Self.value=value;Self.writes+=1
    }
}
@propertyWrapper struct Published<Value> {var wrappedValue:Value}
protocol ObservableObject {}
struct Notice {func send() {}}
extension ObservableObject {var objectWillChange:Notice {Notice()}}
enum Diagnostics {case folderSynced,folderInterrupted,folderPartial,folderFailed}
struct GameDiagnostics {
    static let shared=Self()
    func record(_ item:Diagnostics) {}
}
enum TransferFolder {
    private static let lock=NSLock()
    static func fingerprint(_ input:Data)->Data {
        lock.lock();defer {lock.unlock()}
        if let result=Fixture.fingerprints[input] {return result}
        var output=Data(repeating:0,count:24)
        withUnsafeBytes(of:UInt64(Fixture.fingerprints.count+1).bigEndian) {output.append(contentsOf:$0)}
        Fixture.fingerprints[input]=output
        return output
    }
    static func read(_ url:URL,limit:Int) throws -> Data {try TransferDisk.read(url,limit:limit)}
    static func exchange(_ bookmark:Data,packet:MobileTransfer,previous:Data?,receipt:OutgoingReceipt,
                         operation:TransferOperation) throws -> ([MobileTransfer],Int,Data) {
        precondition(bookmark==Data([1]))
        if Fixture.pause {
            Fixture.entered.signal()
            for _ in 0..<500 {
                try operation.check()
                Thread.sleep(forTimeInterval:0.01)
            }
            fatalError("worker was not stopped")
        }
        return (Fixture.inputs,0,Data(repeating:99,count:32))
    }
}
"""
    parts += [
        declaration("Sync/Archive.swift", "struct GameJournalUpdate:"),
        *(declaration("Sync/FolderSync.swift", start) for start in (
            "struct OutgoingReceipt ", "final class TransferOperation:",
            "struct PeerCheckpoint:", "struct PeerCheckpointStore ", "struct GameRelay:",
            "@MainActor final class FolderSync:",
        )),
    ]
    return parts


def main():
    parts = runner_sources() + [
        declaration("Sync/MobileSyncPanel.swift", "@MainActor final class GameFileReader"),
        r"""
@MainActor func checkReader() async throws {
    let reader=GameFileReader<Int>()
    let entered=DispatchSemaphore(value:0),proceed=DispatchSemaphore(value:0),finished=DispatchSemaphore(value:0)
    var delivered=[Int]()
    reader.start({
        entered.signal()
        precondition(proceed.wait(timeout:.now()+15) == .success)
        precondition(Task.isCancelled)
        finished.signal()
        return 1
    }) {result in delivered.append((try? result.get()) ?? -1)}
    await Task.detached {precondition(entered.wait(timeout:.now()+15) == .success)}.value
    precondition(reader.active)
    reader.cancel()
    precondition(!reader.active)
    reader.start({2}) {result in delivered.append((try? result.get()) ?? -1)}
    proceed.signal()
    await Task.detached {precondition(finished.wait(timeout:.now()+15) == .success)}.value
    for _ in 0..<1000 where reader.active {try await Task.sleep(nanoseconds:5_000_000)}
    precondition(!reader.active && delivered==[2])
    reader.start({throw TransferFailure.invalid}) {result in
        if case .failure(TransferFailure.invalid)=result {delivered.append(3)}
    }
    for _ in 0..<1000 where reader.active {try await Task.sleep(nanoseconds:5_000_000)}
    precondition(!reader.active && delivered==[2,3])
    print("PASS: cancelled file read cannot replace a newer preview and a new failure is delivered once")
}
try await checkReader()
@MainActor func exercise() async throws {
    let root=Fixture.root
    try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
    defer {
        Fixture.defaults.removePersistentDomain(forName:Fixture.suite)
        try? FileManager.default.removeItem(at:root)
    }
    Fixture.defaults.set(Data([1]),forKey:"playlog.folder")
    Fixture.defaults.set(UUID().uuidString,forKey:"playlog.folder.id")
    let device=UUID()
    let personal=PlayerJournalModel()
    func packet(_ rev:Int) throws -> MobileTransfer {
        let row=Session(id:"synthetic",title:"Fixture",platform:"Steam",device:"remote",start:42,end:60,
                        rev:rev,note:"Version "+String(rev))
        return MobileTransfer(device:device,accounts:[],rows:[row],personal:try PlayerJournalModel.checkedLocalBundle())
    }
    let first=try packet(1)
    Fixture.inputs=[first]
    let original=FolderSync()
    await original.run(personal)
    precondition(!original.paired(device) && LocalJournal.rows.isEmpty)
    let review=try original.plan(first,personal:personal,useBaseline:true).1
    LocalJournal.fail=true
    do {
        _=try original.receive(first,personal:personal,pair:true,review:review)
        fatalError("injected write failure ignored")
    } catch TransferFailure.busy {}
    let sync=FolderSync()
    precondition(sync.needsRecovery)
    await sync.run(personal)
    precondition(sync.peers.isEmpty && LocalJournal.rows.isEmpty)
    let receipt=try sync.recovery()!
    precondition(sync.canResumePair(receipt))
    LocalJournal.fail=false
    let resume=try sync.plan(first,personal:personal,useBaseline:true).1
    _=try sync.receive(first,personal:personal,pair:true,review:resume)
    precondition(!sync.needsRecovery && sync.paired(device) && LocalJournal.writes==1)
    let version=sync.changed
    await sync.run(personal)
    precondition(LocalJournal.writes==1 && sync.changed==version)
    print("PASS: partial journal failure, restart, blocked export, reviewed resume and no-op replay")

    Fixture.inputs=[try packet(2)]
    await sync.run(personal)
    precondition(LocalJournal.rows.count==1 && LocalJournal.rows[0].rev==2 && LocalJournal.writes==2)
    Fixture.inputs=[first]
    await sync.run(personal)
    precondition(LocalJournal.rows[0].rev==2 && LocalJournal.writes==2 && !sync.needsRecovery)
    let third=try packet(3)
    Fixture.inputs=[third];LocalJournal.fail=true
    await sync.run(personal)
    let stale=try sync.plan(third,personal:personal,useBaseline:true).1
    let blocked=try sync.recovery()!
    sync.unpair(device);LocalJournal.fail=false
    precondition(!sync.canResumePair(blocked) && !sync.paired(device))
    do {
        _=try sync.receive(third,personal:personal,pair:true,review:stale)
        fatalError("revocation ignored")
    } catch TransferFailure.permission {}
    precondition(LocalJournal.writes==2 && sync.needsRecovery)
    do {
        _=try sync.receive(third,personal:personal,pair:false,review:stale)
        fatalError("a stale paired approval cannot be reused for a one-off recovery")
    } catch TransferFailure.stalePreview {}
    precondition(LocalJournal.writes==2 && sync.needsRecovery)
    let manual=try sync.plan(third,personal:personal,useBaseline:false).1
    _=try sync.receive(third,personal:personal,pair:false,review:manual)
    precondition(!sync.paired(device) && !sync.needsRecovery && LocalJournal.rows[0].rev==2)
    print("PASS: update, stale source replay, revoke during recovery and one-time merge without re-pairing")

    Fixture.pause=true
    for command in 0...2 {
        let job=Task {await sync.run(personal)}
        await Task.detached{precondition(Fixture.entered.wait(timeout:.now()+20) == .success)}.value
        switch command {
        case 0:sync.cancelRun()
        case 1:job.cancel()
        default:sync.stop()
        }
        await job.value
        precondition(!sync.working && sync.progress.isEmpty && LocalJournal.writes==2)
    }
    precondition(!sync.enabled && sync.peers.isEmpty && !sync.paired(device))
    print("PASS: UI cancellation, parent task cancellation and folder revocation stop in-flight work")

    var later=try packet(4)
    later.rows[0].id="added"
    later.personal.profiles=[PersonalProfile(identity:PersonalIdentity(later.rows[0]),
        revision:String(repeating:"1",count:32),note:"fixture")]
    var profile=BrowserProfile(site:.steam,alias:"Steam1",id:UUID())
    profile.transferID=String(repeating:"c",count:64)
    later.accounts=[PortableAccount(profile)]
    let start=try sync.plan(later,personal:personal,useBaseline:false).1
    PlayerJournalModel.fail=true
    do {
        _=try sync.receive(later,personal:personal,pair:false,review:start)
        fatalError("injected personal failure ignored")
    } catch TransferFailure.busy {}
    let partial=try sync.recovery()!
    precondition(partial.through == .journal && LocalJournal.rows.count==2)
    LocalJournal.rows.removeAll{$0.id=="added"}
    let ledger=AccountLedger(scope:"local")
    let book=try ledger.read()
    precondition(book.accounts.count==1)
    _=try ledger.commit([],at:book.revision)
    let restarted=FolderSync()
    PlayerJournalModel.fail=false
    let retry=try restarted.plan(later,personal:personal,useBaseline:false)
    precondition(retry.0.changedAccounts==0 && retry.0.events.isEmpty && retry.0.changedPersonal==1)
    _=try restarted.receive(later,personal:personal,pair:false,review:retry.1)
    let after=try ledger.read()
    precondition(after.accounts.isEmpty && !restarted.needsRecovery && LocalJournal.rows.count==1)
    precondition(LocalJournal.writes==3 && PlayerJournalModel.writes==1)
    print("PASS: resume only unfinished stores after account and session removal during personal write failure")

    let staleDraft=try restarted.relayDraft(personal)
    LocalJournal.rows[0].note="Another window"
    do {
        _=try restarted.issueRelay(staleDraft,personal:personal)
        fatalError("stale preview exported")
    } catch TransferFailure.stalePreview {}
    let fresh=try restarted.relayDraft(personal)
    let offerBytes=try restarted.issueRelay(fresh,personal:personal)
    let currentStatus=try restarted.relayStatus()!
    precondition(currentStatus.turn==1 && currentStatus.waiting)
    let newWindow=FolderSync()
    let resend=try newWindow.relayDraft(personal)
    let reissued=try newWindow.issueRelay(resend,personal:personal)
    precondition(reissued==offerBytes)
    let offer=try GameRelay.decode(offerBytes)
    let remote=try GameRelay.State().advancing(offer,owner:device,sending:false)
    var other=MobileTransfer(device:device,accounts:[],rows:offer.changes.rows,personal:offer.changes.personal)
    other.rows[0].rev=1;other.rows[0].note="remote return"
    let response=try remote.draft(other)
    let reply=try newWindow.plan(response.changes,personal:personal,useBaseline:false,relay:response.header)
    let keep=try newWindow.plan(response.changes,personal:personal,useBaseline:false,
                                relay:response.header,keepExisting:true)
    precondition(keep.0.events.isEmpty && keep.0.conflicts.count==1 && reply.0.events.count==1)
    LocalJournal.fail=true
    do {
        _=try newWindow.receive(response.changes,personal:personal,pair:false,review:reply.1)
        fatalError("failed relay journal ignored")
    } catch TransferFailure.busy {}
    let recovered=FolderSync()
    let interrupted=try recovered.recovery()!
    precondition(interrupted.relay==response.header)
    let recoveryFile=ReceptionStore().url
    let rescueBytes=try Data(contentsOf:recoveryFile)
    var corrupted=interrupted
    corrupted.keepExisting=true
    try JSONEncoder().encode(corrupted).write(to:recoveryFile)
    do {_=try recovered.recovery();fatalError("changed recovery policy accepted")}
    catch TransferFailure.invalid {}
    try rescueBytes.write(to:recoveryFile)
    do {
        _=try recovered.plan(interrupted.packet,personal:personal,useBaseline:false)
        fatalError("v1 import bypassed pending relay")
    } catch TransferFailure.permission {}
    do {
        _=try recovered.relayDraft(personal)
        fatalError("relay exposed partial import")
    } catch TransferFailure.busy {}
    LocalJournal.fail=false
    let resumed=try recovered.plan(interrupted.packet,personal:personal,useBaseline:false,relay:interrupted.relay)
    _=try recovered.receive(interrupted.packet,personal:personal,pair:false,review:resumed.1)
    let finalStatus=try recovered.relayStatus()!
    precondition(finalStatus.turn==2 && !finalStatus.waiting && LocalJournal.rows[0].note=="remote return")
    // A crash can occur after writing the turn file but before removing the
    // pending transaction. The original proof may now finish only the receipt.
    let completedWrites=LocalJournal.writes
    LocalJournal.rows[0].note="changed locally after turn"
    try ReceptionStore().begin(interrupted)
    let cleanup=try recovered.plan(interrupted.packet,personal:personal,useBaseline:false,relay:interrupted.relay)
    precondition(cleanup.0.events.isEmpty && cleanup.0.changedPersonal==0)
    _=try recovered.receive(interrupted.packet,personal:personal,pair:false,review:cleanup.1)
    precondition(!recovered.needsRecovery && LocalJournal.writes==completedWrites)
    precondition(LocalJournal.rows[0].note=="changed locally after turn")
    print("PASS: corrupt policy rejected and interrupted receipt cleanup leaves a later edit untouched")
    do {try recovered.closeRelay(currentStatus);fatalError("old close confirmation accepted")}
    catch TransferFailure.stalePreview {}
    let delayed=try recovered.relayDraft(personal)
    try recovered.closeRelay(finalStatus)
    do {_=try recovered.issueRelay(delayed,personal:personal);fatalError("closed session exported")}
    catch TransferFailure.stalePreview {}
    print("PASS: stale draft, resend, interrupted relay recovery, v1 bypass refusal and revocation")

    var offerLocal=try packet(1)
    offerLocal.rows[0].id="remote-added"
    let intro=try GameRelay.State().draft(offerLocal)
    let join=try recovered.plan(intro.changes,personal:personal,useBaseline:false,relay:intro.header)
    LocalJournal.fail=true
    do {
        _=try recovered.receive(intro.changes,personal:personal,pair:false,review:join.1)
        fatalError("journal failure ignored on new session")
    } catch TransferFailure.busy {}
    let stopped=try recovered.recovery()!
    try recovered.finishRecovery(stopped)
    LocalJournal.fail=false
    do {
        _=try recovered.plan(intro.changes,personal:personal,useBaseline:false,relay:intro.header)
        fatalError("stopped invitation revived")
    } catch TransferFailure.permission {}
    precondition(!recovered.needsRecovery && !LocalJournal.rows.contains{$0.id=="remote-added"})
    print("PASS: cancelled first reception retires the invitation without importing its game")

    let newOffer=try recovered.relayDraft(personal)
    let newData=try recovered.issueRelay(newOffer,personal:personal)
    let firstHop=try GameRelay.State().advancing(GameRelay.decode(newData),owner:device,sending:false)
    other.rows=newOffer.packet.changes.rows
    other.rows[0].note="other edit"
    other.rows.append(offerLocal.rows[0])
    let selective=try firstHop.draft(other)
    let insertion=try recovered.plan(selective.changes,personal:personal,useBaseline:false,
                                     relay:selective.header,keepExisting:true)
    precondition(insertion.0.events.count==1 && insertion.0.events[0].id=="remote-added")
    LocalJournal.fail=true
    do {
        _=try recovered.receive(selective.changes,personal:personal,pair:false,review:insertion.1)
        fatalError("injected selective failure ignored")
    } catch TransferFailure.busy {}
    LocalJournal.fail=false
    let recoveredAgain=FolderSync()
    let selection=try recoveredAgain.recovery()!
    let resumeAdd=try recoveredAgain.plan(selection.packet,personal:personal,useBaseline:false,relay:selection.relay)
    precondition(resumeAdd.1.keepExisting && resumeAdd.0.events.count==1)
    let inspected=try recoveredAgain.relayRecoveryPlan(personal)
    precondition(inspected.2==resumeAdd.1 && inspected.1.events==resumeAdd.0.events)
    precondition(inspected.0.header==selection.relay && inspected.2.keepExisting)
    do {
        _=try recoveredAgain.plan(selection.packet,personal:personal,useBaseline:false,
                                  relay:selection.relay,keepExisting:false)
        fatalError("recovery switched consent")
    } catch TransferFailure.stalePreview {}
    _=try recoveredAgain.receive(selection.packet,personal:personal,pair:false,review:resumeAdd.1)
    precondition(LocalJournal.rows[0].note=="changed locally after turn" && LocalJournal.rows.count==2)
    print("PASS: additions-only confirmation survives process restart and cannot be widened")

    do {
        var after=try packet(10)
        after.rows[0].id="cancel-during-commit"
        let inspectedAfter=try recoveredAgain.plan(after,personal:personal,useBaseline:false)
        let startWrites=LocalJournal.writes
        LocalJournal.cancelAfterSave=true
        let stoppedDuringWrite=Task {
            try recoveredAgain.receive(after,personal:personal,pair:false,review:inspectedAfter.1)
        }
        do {_=try await stoppedDuringWrite.value;fatalError("cancelled write continued")} catch is CancellationError {}
        LocalJournal.cancelAfterSave=false
        let restarted=FolderSync()
        let committed=try restarted.recovery()!
        precondition(committed.through == .journal && LocalJournal.writes==startWrites+1)
        LocalJournal.rows.removeAll{$0.id=="cancel-during-commit"}
        let recovery=try restarted.plan(after,personal:personal,useBaseline:false)
        precondition(recovery.0.events.isEmpty)
        _=try restarted.receive(after,personal:personal,pair:false,review:recovery.1)
        precondition(LocalJournal.writes==startWrites+1 && !restarted.needsRecovery)
    }
    print("PASS: cancellation just after save durably marks the journal; reviewed resume preserves a later local removal")

    do {
        var after=try packet(11)
        after.rows[0].id="saved-before-marker"
        let store=ReceptionStore()
        let operation=PendingReception(packet:after,folderID:nil,paired:false,transaction:UUID())
        var cursor=try store.begin(operation)
        let before=try restarted.plan(after,personal:personal,useBaseline:false)
        precondition(before.0.events.count==1 && before.1.uncertain==nil)
        let bytes=try Data(contentsOf:store.url)
        let writes=LocalJournal.writes
        do {
            try store.perform(&cursor,step:.journal) {
                _=try LocalJournal.save(before.0.events)
                // Prevent promotion while retaining the exact staged marker.
                try Data([0]).write(to:store.url,options:.atomic)
            }
            fatalError("replaced receipt silently promoted")
        } catch TransferFailure.stalePreview {}
        try bytes.write(to:store.url,options:.atomic)
        LocalJournal.rows.removeAll{$0.id=="saved-before-marker"}
        let retry=FolderSync()
        let unknown=try retry.recovery()!
        precondition(unknown.uncertain == .journal && unknown.through==nil && unknown.caution != nil)
        do {
            _=try retry.receive(after,personal:personal,pair:false,review:before.1)
            fatalError("obsolete approval allowed a previously unknown outcome")
        } catch TransferFailure.stalePreview {}
        let review=try retry.plan(after,personal:personal,useBaseline:false)
        precondition(review.1.uncertain == .journal && review.0.events.isEmpty)
        _=try retry.receive(after,personal:personal,pair:false,review:review.1)
        precondition(!retry.needsRecovery && LocalJournal.writes==writes+1)
        precondition(!LocalJournal.rows.contains{$0.id=="saved-before-marker"})
    }
    print("PASS: interrupted promotion requires new approval and never replays a later removal")
}
try await exercise()
""",
    ]
    execute(parts)


def execute(parts):
    swift = "\n".join(parts).replace("UserDefaults.standard", "Fixture.defaults")
    swift = swift.replace("defaults:UserDefaults = .standard", "defaults:UserDefaults = Fixture.defaults")
    swift = swift.replace("URL.applicationSupportDirectory", "Fixture.root")
    swift = swift.replace("directory:URL = .applicationSupportDirectory", "directory:URL = Fixture.root")
    assert ".applicationSupportDirectory" not in swift and "UserDefaults.standard" not in swift
    subprocess.run(["swift", "-"], input=swift, text=True, encoding="utf-8", check=True, timeout=180)


if __name__ == "__main__":
    main()
