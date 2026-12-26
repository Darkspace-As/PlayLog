import XCTest
import WebKit
@testable import PlayLog

final class BuildFiveTests:XCTestCase {
    func testPublicProfileLinks() throws {
        let steam=LibrarySite.steam
        XCTAssertEqual(steam.publicPlayer("76561198000000000"),"profiles/76561198000000000")
        XCTAssertEqual(steam.publicPlayer("https://steamcommunity.com/id/name-1/games/?tab=all"),"id/name-1")
        for url in ["https://steamcommunity.com.invalid/id/abc","https://example.com@steamcommunity.com/id/abc","http://steamcommunity.com/id/abc","https://steamcommunity.com:8080/id/abc","https://steamcommunity.com/profiles/12","https://steamcommunity.com/id/abc/friends","123"] {
            XCTAssertNil(steam.publicPlayer(url))
        }
        XCTAssertEqual(LibrarySite.psn.publicPlayer("https://psnprofiles.com/Player-1"),"Player-1")
        XCTAssertEqual(LibrarySite.xbox.publicPlayer("https://www.xbox.com/en-us/play/user/Test%20Player"),"Test Player")
        XCTAssertEqual(LibrarySite.xbox.publicPlayer("Another Player"),"Another Player")
        XCTAssertNil(LibrarySite.xbox.publicPlayer("https://psnprofiles.com/Player"))
        XCTAssertNil(LibrarySite.psn.publicPlayer("https://psnprofiles.com/trophies/1/Player"))
    }
    @MainActor func testPublicRefreshTargetFollowsNeitherTransferredNorChangedPlayerIdentity() {
        var profile=BrowserProfile(site:.gog,alias:"GOG1",id:UUID(),externalID:"fixture",publicPlayerID:"17",automatic:true)
        let prior=GamePublicRunner.Target(profile)
        profile.nickname="renamed"
        XCTAssertEqual(prior,GamePublicRunner.Target(profile))
        profile.publicPlayerID="18"
        XCTAssertNotEqual(prior,GamePublicRunner.Target(profile))
        profile.publicPlayerID="17"
        profile.transferID=String(repeating:"f",count:64)
        XCTAssertNotEqual(prior,GamePublicRunner.Target(profile))
    }

    @MainActor func testFailedRevocationHoldsOnlySelectedPublicAccount() throws {
        let suite="games-revoke-test-"+UUID().uuidString
        let settings=try XCTUnwrap(UserDefaults(suiteName:suite))
        defer {settings.removePersistentDomain(forName:suite)}
        let gog=BrowserProfile(site:.gog,alias:"GOG1",id:UUID(),externalID:"sample",publicPlayerID:"17",automatic:true)
        let steam=BrowserProfile(site:.steam,alias:"Steam1",id:UUID(),externalID:"id/test",automatic:true)
        let book=AccountLedger.Book(version:1,revision:3,accounts:[gog,steam])
        var store=GamePublicStore(load:{book},commit:{_,_ in throw CocoaError(.fileWriteOutOfSpace)},
                                  read:{[]},save:{_ in XCTFail("unexpected library update")})
        let target=GamePublicRunner.Target(gog)
        XCTAssertThrowsError(try GamePublicRunner(defaults:settings).revoke(target,store:store))
        let reopened=GamePublicRunner(defaults:settings)
        XCTAssertTrue(reopened.held(gog.id))
        XCTAssertFalse(reopened.held(steam.id))
        store=GamePublicStore(load:{book},commit:{_,revision in revision+1},read:{[]},save:{_ in})
        let result=try reopened.revoke(target,store:store)
        XCTAssertFalse(result.accounts[0].hasPublicOptIn)
        XCTAssertTrue(result.accounts[1].hasPublicOptIn)
        XCTAssertFalse(reopened.revocationPending)
    }

    func testRevokedPublicAccessRequiresANewOptIn() throws {
        let owner="profiles/76561198000000000"
        let old=Date(timeIntervalSince1970:10)
        let item=Candidate(title:"Sample",appId:"42",cover:"",minutes:99)
        for reason:ProfileAccess in [.privateProfile,.differentPlayer,.signIn] {
            var account=BrowserProfile(site:.steam,alias:"Steam1",id:UUID(),externalID:owner,automatic:true)
            try account.receive([item],owner:owner,now:old)
            let pending=try XCTUnwrap(GamePublicRequest(account,revision:1,manual:false,now:Date()))
            account.failed(reason,message:"blocked",now:old)
            XCTAssertFalse(account.publicRefreshDue(now:Date(),manual:true))
            XCTAssertThrowsError(try pending.index(in:.init(version:1,revision:1,accounts:[account])))
            XCTAssertEqual(account.lastRead,old)
            account.automatic=true // legacy opt-in saved before access was lost
            try account.receive([item],owner:owner)
            XCTAssertFalse(account.publicRefreshEnabled)
        }
    }

    func testForegroundUpdatesNeverInsertOrRewindTime() throws {
        let owner="profiles/76561198000000000"
        let old=Date(timeIntervalSince1970:20)
        var account=BrowserProfile(site:.steam,alias:"Steam1",id:UUID(),externalID:owner,automatic:true)
        let item=Candidate(title:"Sample",appId:"42",cover:"",minutes:90)
        try account.receive([item],owner:owner,now:old)
        let request=try XCTUnwrap(GamePublicRequest(account,revision:2,manual:false,now:Date()))
        let other=Candidate(title:"Other",appId:"1",cover:"",minutes:30)
        let reading=try AccountReading(account,rows:[item,other],owner:owner,name:nil)
        let saved=Session(id:"lib-test",title:"Sample",platform:"Steam",device:"Test",start:50,end:50,
                          rev:2,account:"Steam1",kind:"library",appId:"42",minutes:120)
        let result=try request.reconcile(reading,existing:[saved])
        XCTAssertEqual(result.0.library.first?.minutes,120)
        XCTAssertTrue(result.1.changes.isEmpty)
        XCTAssertEqual(result.1.inserted,0)
        XCTAssertThrowsError(try request.index(in:.init(version:1,revision:3,accounts:[account])))
    }

    func testTemporaryPausePreservesOptInAndBackoff() throws {
        let now=Date(timeIntervalSince1970:1000)
        var account=BrowserProfile(site:.steam,alias:"Steam1",id:UUID(),externalID:"profiles/76561198000000000",automatic:true)
        account.lastAttempt=now
        XCTAssertEqual(account.publicStatus(allowed:false,now:now),.paused)
        XCTAssertTrue(account.publicRefreshEnabled)
        XCTAssertEqual(account.publicStatus(allowed:true,now:now),.waiting(now.addingTimeInterval(1800)))
        account.failed(.unavailable,message:"offline",now:now)
        XCTAssertEqual(account.publicStatus(allowed:true,now:now),.waiting(now.addingTimeInterval(300)))
        XCTAssertEqual(account.publicStatus(allowed:true,now:now.addingTimeInterval(300)),.ready)
        account.failed(.signIn,message:"expired",now:now)
        XCTAssertEqual(account.publicStatus(allowed:true,now:now),.needsConfirmation)
    }

    func testSteamRefreshIntervals() {
        let now=Date()
        var a=BrowserProfile(site:.steam,alias:"Steam1",id:UUID())
        a.externalID="profiles/123"
        XCTAssertFalse(a.steamRefreshDue(now:now,manual:true))
        a.automatic=true
        XCTAssertFalse(a.steamRefreshDue(now:now,manual:true))
        a.externalID="profiles/76561198000000000"
        XCTAssertTrue(a.steamRefreshDue(now:now,manual:false))
        a.lastAttempt=now
        XCTAssertFalse(a.steamRefreshDue(now:now,manual:true))
        XCTAssertTrue(a.steamRefreshDue(now:now.addingTimeInterval(10),manual:true))
        XCTAssertFalse(a.steamRefreshDue(now:now.addingTimeInterval(300),manual:false))
        a.issue="offline"
        XCTAssertTrue(a.steamRefreshDue(now:now.addingTimeInterval(300),manual:false))
        a.externalID="id/not/valid"
        XCTAssertFalse(a.steamRefreshDue(now:now.addingTimeInterval(4000),manual:true))
    }

    func testTwoDirectoriesPeersAndDamagedFile() throws {
        let fm=FileManager.default
        let root=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:root)}
        func packet()->MobileTransfer {
            MobileTransfer(device:UUID(),accounts:[],rows:[],personal:PersonalBundle(profiles:[],shelves:[]))
        }
        let a=packet(),b=packet()
        XCTAssertTrue(try TransferFolder.exchange(in:root,packet:a).0.isEmpty)
        XCTAssertEqual(try TransferFolder.exchange(in:root,packet:b).0.first?.device,a.device)
        XCTAssertEqual(try TransferFolder.exchange(in:root,packet:a).0.first?.device,b.device)
        let damaged=root.appendingPathComponent(b.fileName),bytes=Data("invalid".utf8)
        try bytes.write(to:damaged)
        XCTAssertThrowsError(try TransferFolder.exchange(in:root,packet:b))
        XCTAssertEqual(try TransferFolder.exchange(in:root,packet:a).1,1)
        XCTAssertEqual(try Data(contentsOf:damaged),bytes)
    }

    @MainActor func testAccountPagesInWebKit() async throws {
        let web=WKWebView(frame:.zero,configuration:WKWebViewConfiguration())
        let url=try XCTUnwrap(Bundle.main.url(forResource:"AccountRead",withExtension:"js"))
        let source="""
        const document=new DOMParser().parseFromString(html,'text/html')
        const location=new URL(pageURL)
        const fetch=async()=>({ok:true,json:async()=>JSON.parse(payload)})
        """ + "\n" + (try String(contentsOf:url,encoding:.utf8))
        func read(_ site:LibrarySite,_ page:String,_ html:String="",_ json:String="{}") async throws -> Candidate {
            let raw=try await web.callAsyncJavaScript(source,arguments:["platform":site.rawValue,"pageURL":"https://"+page,"html":html,"payload":json],in:nil,contentWorld:.defaultClient)
            let result=try JSONDecoder().decode([Candidate].self,from:Data(try XCTUnwrap(raw as? String).utf8))
            XCTAssertEqual(result.count,1,site.rawValue)
            return try XCTUnwrap(result.first)
        }
        let steam=try await read(.steam,"steamcommunity.com/profiles/123/games/","<div class='gameListRow'><a href='https://store.steampowered.com/app/730/'>Game</a><div class='hours_played'>1.5 hrs</div></div>")
        XCTAssertEqual(steam.minutes,90)
        let ps=try await read(.psn,"psnprofiles.com/player","<div class='game-row'><a class='title' href='https://psnprofiles.com/trophies/45-title/player'>Game</a>12 of 40 Trophies</div>")
        XCTAssertEqual(ps.earned,12)
        let xbox=try await read(.xbox,"www.xbox.com/en-us/play/user/example","<div data-title-id='17'><h3>Game</h3>4/30 成就</div>")
        XCTAssertEqual(xbox.total,30)
        let nintendo=try await read(.nintendo,"accounts.nintendo.com/history","<div data-nsa-id='101'><h3>Game</h3>30 小时</div>")
        XCTAssertEqual(nintendo.minutes,1800)
        let epic=try await read(.epic,"www.epicgames.com/account","",#"{"orders":[{"items":[{"description":"Game","offerId":"33"}]}]}"#)
        XCTAssertEqual(epic.appId,"33")
        let gog=try await read(.gog,"www.gog.com/en/account","",#"{"totalPages":1,"products":[{"id":6,"title":"Test"}]}"#)
        XCTAssertEqual(gog.appId,"6")
    }
}
