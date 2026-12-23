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
}
