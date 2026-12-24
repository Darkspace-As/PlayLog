import XCTest
import WebKit
@testable import PlayLog

final class ProfileTests:XCTestCase {
    func testRestoreAndDistinctLibraries() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:root)}
        let store=AccountLedger(scope:UUID().uuidString,directory:root)
        let book=try store.load()
        var accounts=[BrowserProfile]()
        for n in 1...3 {
            var profile=BrowserProfile(site:.steam,alias:"Steam"+String(n),id:UUID())
            try profile.receive([Candidate(title:"Same",appId:"730",cover:"",minutes:n*100)],owner:"profiles/"+String(n))
            accounts.append(profile)
        }
        _=try store.commit(accounts,at:book.revision)
        let recovered=try AccountLedger(scope:store.scope,directory:root).load()
        XCTAssertEqual(recovered.accounts.map(\.id),accounts.map(\.id))
        let rows=recovered.accounts.flatMap {$0.additions(existing:[])}
        XCTAssertEqual(Set(rows.map(\.id)).count,3)
        XCTAssertEqual(rows.map(\.minutes),[100,200,300])
        XCTAssertEqual(rows.map(\.account),["Steam1","Steam2","Steam3"])
        XCTAssertThrowsError(try accounts[0].receive([Candidate(title:"Other",appId:"99",cover:"")],owner:"profiles/2"))
        XCTAssertEqual(accounts[0].library.count,1)
    }

    func testCompletionHistoryAndConflictFields() throws {
        let row=Session(id:"test",title:"Game",platform:"Steam",device:"PC",start:1,end:20,rev:1,appId:"123")
        var first=PersonalProfile(identity:PersonalIdentity(row))
        first.status="通关";first.completedAt=100
        let old=try JSONDecoder().decode(PersonalProfile.self,from:JSONEncoder().encode(first))
        XCTAssertNil(old.pastCompletions)
        var next=old;next.status="在玩";next.completedAt=nil
        try next.retainPastRounds(from:old)
        XCTAssertEqual(next.completionDates,[100])
        var second=next;second.status="通关";second.completedAt=200
        try second.retainPastRounds(from:next)
        XCTAssertEqual(second.completionDates,[100,200])
        XCTAssertEqual(try JSONDecoder().decode(PersonalProfile.self,from:JSONEncoder().encode(second)),second)
        var remote=row;remote.rev=2;remote.note="server";remote.deleted=true
        XCTAssertEqual(PendingDifference.between(row,remote).map(\.id),["笔记","删除"])
    }

    func testStaleEditorPreservesAnotherWindowsPendingRow() throws {
        let row=Session(id:"synthetic",title:"Game",platform:"Steam",device:"PC",start:1,end:20,rev:1)
        let draft=SessionDraft(original:row,scope:"synthetic",pending:row)
        var queue=[row]
        var changed=row
        changed.note="another window"
        try draft.enqueue(changed,in:&queue,confirmed:[])
        XCTAssertThrowsError(try draft.enqueue(row,in:&queue,confirmed:[]))
        XCTAssertEqual(queue,[changed])
        var copy=row
        copy.id="copy"
        copy.rev=0
        try draft.enqueue(copy,in:&queue,confirmed:[])
        XCTAssertEqual(queue,[changed,copy])
    }

    func testRejectedPendingMutationDoesNotSavePartialChanges() throws {
        let scope = "fixture-" + UUID().uuidString
        let row = Session(id:"fixture",title:"Game",platform:"Steam",device:"PC",start:1,end:20,rev:1)
        defer { _ = try? PendingJournal.update(scope) { $0.removeAll() } }
        _ = try PendingJournal.update(scope) { $0.append(row) }
        let before = try Data(contentsOf:PendingJournal.url)
        XCTAssertThrowsError(try PendingJournal.update(scope) { rows in
            rows.removeAll()
            throw SyncProblem.conflict
        })
        XCTAssertEqual(try PendingJournal.read(scope),[row])
        XCTAssertEqual(try Data(contentsOf:PendingJournal.url),before)
    }

    func testTransferBundlePreflightNeedsNoLiveArchive() {
        let row=Session(id:"fixture",title:"Synthetic",platform:"Steam",device:"test",start:1,end:5,rev:1)
        let profile=PersonalProfile(identity:PersonalIdentity(row))
        let shelf=SmartShelf(name:"Weekend",platform:"Steam",progress:"",collection:"",search:"")
        var bundle=PersonalBundle(profiles:[profile],shelves:[shelf])
        XCTAssertTrue(PlayerJournalModel.validTransferBundle(bundle))
        bundle.shelves[0].progress="unsupported"
        XCTAssertFalse(PlayerJournalModel.validTransferBundle(bundle))
        bundle.shelves=[]
        bundle.profiles.append(profile)
        XCTAssertFalse(PlayerJournalModel.validTransferBundle(bundle))
    }

    @MainActor func testConcurrentLocalJournalEditsKeepNewestProfileAndLists() async throws {
        let suite=UUID().uuidString
        let defaults=try XCTUnwrap(UserDefaults(suiteName:suite))
        defer {defaults.removePersistentDomain(forName:suite)}
        let first=PlayerJournalModel(defaults:defaults)
        let second=PlayerJournalModel(defaults:defaults)
        first.configure(nil,key:"")
        second.configure(nil,key:"")
        let row=Session(id:"fixture",title:"Synthetic",platform:"Steam",device:"test",start:1,end:2,rev:1)
        var draft=first.profile(PersonalIdentity(row))
        draft.note="First"
        let saved=await first.save(draft)
        XCTAssertTrue(saved)
        let shelf=SmartShelf(name:"Next",platform:"",progress:"",collection:"",search:"")
        let stale=await second.saveShelves([shelf],revision:0)
        XCTAssertFalse(stale)
        XCTAssertEqual(second.profiles,first.profiles)
        let retry=await second.saveShelves([shelf],revision:0)
        XCTAssertTrue(retry)
        XCTAssertThrowsError(try first.applyTransfer(PersonalBundle(profiles:[],shelves:[])))
        let exported=try await first.exportBundle()
        XCTAssertEqual(exported.shelves,[shelf])
        XCTAssertEqual(exported.profiles.first?.note,"First")
        let original=try XCTUnwrap(exported.profiles.first)
        var replacement=original
        replacement.note="Another device reused a revision"
        try second.applyTransfer(PersonalBundle(profiles:[replacement],shelves:[shelf]))
        first.configure(nil,key:"")
        let replaced=await first.save(original,original:original)
        XCTAssertFalse(replaced)
        XCTAssertEqual(first.profiles,[replacement])
    }

    @MainActor func testCorruptPersonalCacheIsNotReplaced() async throws {
        let base=try XCTUnwrap(URL(string:"https://example.invalid"))
        let archive=UUID().uuidString
        let scope=Archive.scope(base.absoluteString,archive)
        let key="playlog.personal.v2."+scope
        let corrupt=Data("not json".utf8)
        UserDefaults.standard.set(corrupt,forKey:key)
        defer {UserDefaults.standard.removeObject(forKey:key)}
        let model=PlayerJournalModel()
        model.configure(base,key:"fixture",archive:archive)
        XCTAssertFalse(model.cacheReadable)
        XCTAssertFalse(model.error.isEmpty)
        let row=Session(id:"fixture",title:"Game",platform:"Steam",device:"PC",start:1,end:20,rev:1)
        let saved=await model.save(PersonalProfile(identity:PersonalIdentity(row)))
        XCTAssertFalse(saved)
        XCTAssertEqual(UserDefaults.standard.data(forKey:key),corrupt)
    }

    @MainActor func testWebKitProfilesAndRoutes() {
        let profiles=(1...3).map {BrowserProfile(site:.steam,alias:"Steam"+String($0),id:UUID())}
        let views=profiles.map{$0.makeBrowser()}
        for (profile,view) in zip(profiles,views) {
            XCTAssertTrue(view.configuration.websiteDataStore.isPersistent)
            XCTAssertEqual(view.configuration.websiteDataStore.identifier,profile.id)
        }
        XCTAssertEqual(profiles[0].makeBrowser().configuration.websiteDataStore.identifier,profiles[0].id)
        XCTAssertTrue(LibrarySite.epic.accepts(URL(string:LibrarySite.epic.address)))
        XCTAssertFalse(LibrarySite.epic.accepts(URL(string:LibrarySite.gog.address)))
        XCTAssertFalse(LibrarySite.gog.accepts(URL(string:LibrarySite.epic.address)))
        XCTAssertTrue(LibrarySite.gog.accepts(URL(string:"https://www.gog.com/en/account")))
        XCTAssertFalse(LibrarySite.steam.accepts(URL(string:"https://steamcommunity.com/login")))
        XCTAssertTrue(LibrarySite.gog.accepts(URL(string:"https://www.gog.com/en/account/games")))
        XCTAssertFalse(LibrarySite.gog.accepts(URL(string:"https://www.gog.com/")))
        XCTAssertFalse(LibrarySite.gog.accepts(URL(string:"https://www.gog.com/account/settings")))
    }

    func testRunHistoryLegacyFormatAndSafeMutations() throws {
        struct LegacyRun:Codable {var id=UUID();var started:Date;var finished:Date?;var goal:String;var hint:String}
        let now=Date(timeIntervalSince1970:1000)
        let legacy=LegacyRun(started:now,finished:nil,goal:"旧目标",hint:"旧提示")
        let old=try JSONEncoder().encode([legacy])
        let restored=try GameRunHistory.decode(old)
        XCTAssertEqual(restored.first?.id,legacy.id)
        XCTAssertEqual(restored.first?.goal,legacy.goal)
        XCTAssertThrowsError(try GameRunHistory.start(restored,goal:"重复开始",hint:"",now:now))
        let edited=try GameRunHistory.edit(restored,id:legacy.id,goal:" 新目标 ",hint:" 下一章 ")
        XCTAssertEqual(edited.first?.goal,"新目标")
        XCTAssertEqual(edited.first?.hint,"下一章")
        XCTAssertEqual(edited.first?.started,now)
        XCTAssertThrowsError(try GameRunHistory.finish(edited,id:legacy.id,now:now.addingTimeInterval(-1)))
        let finished=try GameRunHistory.finish(edited,id:legacy.id,now:now.addingTimeInterval(60))
        XCTAssertThrowsError(try GameRunHistory.edit(finished,id:legacy.id,goal:"改历史",hint:""))
        XCTAssertEqual(try GameRunHistory.decode(GameRunHistory.encode(finished)),finished)
        XCTAssertEqual(try GameRunHistory.start(finished,goal:"第二轮",hint:"",now:now.addingTimeInterval(80)).count,2)
        XCTAssertThrowsError(try GameRunHistory.decode(Data("bad json".utf8)))
        XCTAssertThrowsError(try GameRunHistory.validated(finished+finished))
    }

    func testRunBackupIdempotencyAndConflictPreservation() throws {
        let row=Session(id:"run",title:"Game",platform:"Steam",device:"PC",start:1,end:2,rev:1,appId:"123")
        let identity=PersonalIdentity(row)
        let now=Date(timeIntervalSince1970:1000)
        let first=GameRun(started:now,finished:now.addingTimeInterval(10),goal:"One",hint:"")
        let second=GameRun(started:now.addingTimeInterval(20),goal:"Two",hint:"")
        let data=try GameRunBackup(identity:identity,runs:[first,second]).encode()
        let packet=try GameRunBackup.decode(data,identity:identity)
        XCTAssertEqual(try GameRunHistory.merged([first],incoming:packet.runs),[first,second])
        XCTAssertEqual(try GameRunHistory.merged(packet.runs,incoming:packet.runs),packet.runs)
        var conflict=first;conflict.goal="Different"
        XCTAssertThrowsError(try GameRunHistory.merged([first],incoming:[conflict]))
        XCTAssertThrowsError(try GameRunHistory.merged([second],incoming:[GameRun(started:now,goal:"Other",hint:"")]))
        var other=row;other.appId="124"
        XCTAssertThrowsError(try GameRunBackup.decode(data,identity:PersonalIdentity(other)))
        XCTAssertThrowsError(try GameRunBackup.decode(Data(repeating:0,count:GameRunHistory.backupLimit+1),identity:identity))
    }

}
