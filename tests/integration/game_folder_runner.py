"""Run the actual Games folder coordinator against isolated Swift fixtures.

Run python3 -m tests.integration.game_folder_runner. Replace only the platform
edges (SwiftUI, cloud provider, UI messages, credentials, and journal stores).
Use the real review, merge, receipts, permission checks and cancellation logic.
"""
import subprocess
from tests.integration.game_accounts import model_sources
from tests.integration.game_recovery import declaration


def main():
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
    static var rows=[Session]()
    static var fail=false
    static var writes=0
    static func read() throws -> [Session] {rows}
    static func save(_ input:[Session]) throws -> [Session] {
        if fail {throw TransferFailure.busy}
        for var row in input {
            if let index=rows.firstIndex(where:{$0.id==row.id}) {
                precondition(rows[index].rev==row.rev)
                row.rev+=1;rows[index]=row
            } else {precondition(row.rev==0);row.rev=1;rows.append(row)}
        }
        writes+=1
        return rows
    }
}
struct PlayerJournalModel {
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
    static func fingerprint(_ input:Data)->Data {
        if let result=Fixture.fingerprints[input] {return result}
        let output=Data(repeating:UInt8(Fixture.fingerprints.count+1),count:32)
        Fixture.fingerprints[input]=output
        return output
    }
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
        *(declaration("Sync/FolderSync.swift", start) for start in (
            "struct OutgoingReceipt ", "final class TransferOperation:",
            "struct PeerCheckpoint:", "struct PeerCheckpointStore ",
            "@MainActor final class FolderSync:",
        )),
        r"""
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
}
try await exercise()
""",
    ]
    swift = "\n".join(parts).replace("UserDefaults.standard", "Fixture.defaults")
    swift = swift.replace("defaults:UserDefaults = .standard", "defaults:UserDefaults = Fixture.defaults")
    swift = swift.replace("URL.applicationSupportDirectory", "Fixture.root")
    swift = swift.replace("directory:URL = .applicationSupportDirectory", "directory:URL = Fixture.root")
    assert ".applicationSupportDirectory" not in swift and "UserDefaults.standard" not in swift
    subprocess.run(["swift", "-"], input=swift, text=True, encoding="utf-8", check=True, timeout=180)


if __name__ == "__main__":
    main()
