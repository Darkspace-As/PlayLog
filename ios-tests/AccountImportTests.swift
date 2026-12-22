import XCTest
@testable import PlayLog

final class AccountImportTests:XCTestCase {
    let header="https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/620/header.jpg"
    let game=Candidate(title:"Portal 2",appId:"620",cover:"",minutes:56)

    func testAllPlatformsAndTwoSteamAccountsAreIndependentAfterRestart() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:root)}
        let ledger=AccountLedger(scope:"test",directory:root)
        let old=try ledger.load()
        var profiles=LibrarySite.allCases.map {BrowserProfile(site:$0,alias:"Player",id:UUID())}
        profiles.append(BrowserProfile(site:.steam,alias:"Player2",id:UUID()))
        for i in profiles.indices {try profiles[i].receive([game])}
        var rows=profiles.flatMap{$0.additions(existing:[])}
        XCTAssertEqual(Set(rows.map(\.id)).count,7)
        for i in profiles.indices {
            try profiles[i].matchCovers(["620":header])
            profiles[i].failed(.signIn,message:"需要重新登录")
        }
        _=try ledger.commit(profiles,at:old.revision)
        let stored=try ledger.read()
        for (i,profile) in stored.accounts.enumerated() {
            XCTAssertEqual(profile.accessIssue,.signIn)
            XCTAssertEqual(profile.lastRead,profiles[i].lastRead)
            let plan=profile.importPlan(existing:rows)
            XCTAssertEqual([plan.saved,plan.updated,plan.inserted,plan.covers],[1,1,0,1])
            let change=try XCTUnwrap(plan.artworkOnly.first)
            XCTAssertEqual(change.id,rows[i].id)
            XCTAssertEqual(change.cover,header)
            XCTAssertEqual(change.minutes,56)
            rows[i]=change
            XCTAssertTrue(profile.importPlan(existing:rows).changes.isEmpty)
        }
    }

    func testPartialManualImportNeverReplaysMissingFieldsOrStaleTitles() throws {
        var profile=BrowserProfile(site:.gog,alias:"g",id:UUID())
        try profile.receive([game,Candidate(title:"Old",appId:"7",cover:header,minutes:10)])
        var rows=profile.additions(existing:[])
        rows[0].minutes=200
        rows[1].title="New"
        rows[1].minutes=90
        rows[1].cover="https://images.gog-statics.com/recent.jpg"
        try profile.receive([Candidate(title:"Portal 2",appId:"620",cover:"")])
        XCTAssertTrue(profile.importPlan(existing:rows).changes.isEmpty)
        try profile.matchCovers(["620":header])
        try profile.receive([Candidate(title:"New title",appId:"620",cover:"https://images.gog-statics.com/another.jpg",minutes:220)])
        let plan=profile.importPlan(existing:rows)
        XCTAssertEqual(plan.changes.count,1)
        XCTAssertEqual(plan.changes.first?.minutes,220)
        XCTAssertEqual(plan.changes.first?.cover,header)
        XCTAssertEqual(plan.artworkOnly.first?.minutes,200)
        XCTAssertEqual(plan.artworkOnly.first?.title,game.title)
        profile.selectedIDs=[]
        XCTAssertTrue(profile.importPlan(existing:rows).changes.isEmpty)
    }

    func testCollisionsAndOldOrRestoredPreviewsCannotOverwriteOtherRows() throws {
        var account=BrowserProfile(site:.epic,alias:"A",id:UUID())
        try account.receive([game])
        var row=try XCTUnwrap(account.additions(existing:[]).first)
        row.minutes=200
        let restored=PortableAccount(account).local(account)
        XCTAssertTrue(restored.importPlan(existing:[row]).changes.isEmpty)
        let duplicate=account.importPlan(existing:[row,row])
        XCTAssertEqual(duplicate.conflicts,1)
        XCTAssertTrue(duplicate.changes.isEmpty)
        row.platform="Xbox"
        let collision=account.importPlan(existing:[row])
        XCTAssertEqual(collision.conflicts,1)
        XCTAssertTrue(collision.changes.isEmpty)
        account.failed(.unavailable,message:"离线")
        XCTAssertEqual(account.accessIssue,.unavailable)
        try account.receive([game])
        XCTAssertNil(account.accessIssue)
        XCTAssertNil(account.issue)
    }
}
