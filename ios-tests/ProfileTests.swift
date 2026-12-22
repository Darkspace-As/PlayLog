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
    }
}
