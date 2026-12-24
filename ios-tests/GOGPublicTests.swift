import XCTest
@testable import PlayLog

final class GOGPublicTests:XCTestCase {
    private func item(_ id:Int,_ time:Int?=nil,player:String="918")->[String:Any] {
        ["game":["id":id,"title":"Game \(id)","image":"//images.gog-statics.com/cover.jpg?private=discard"],
         "stats":time.map{[player:["playtime":$0]]} ?? [:]]
    }
    private func page(_ number:Int,_ pages:Int,_ total:Int,_ items:[[String:Any]]) throws->Data {
        try JSONSerialization.data(withJSONObject:["page":number,"pages":pages,"total":total,"_embedded":["items":items]])
    }
    func testUsernameAndFixedEndpoint() throws {
        XCTAssertEqual(GOGPublic.username(" https://www.gog.com/u/Player-1/games "),"Player-1")
        for value in ["https://gog.com.invalid/u/player","https://example@gog.com/u/player","http://gog.com/u/player","https://gog.com/u/%2F","https://gog.com/u/..","https://gog.com:8080/u/player","..","a/b"] {
            XCTAssertNil(GOGPublic.username(value),value)
        }
        let url=try XCTUnwrap(GOGPublic.requestURL(owner:"Player-1",page:2))
        XCTAssertEqual(url.host,"www.gog.com")
        XCTAssertEqual(url.path,"/u/Player-1/games/stats")
        XCTAssertNil(GOGPublic.requestURL(owner:"../one",page:1))
    }
    func testReadAllPagesAndMinutes() async throws {
        let pages=[try page(1,2,3,[item(1,123),item(2,0)]),try page(2,2,3,[item(3)])]
        let result=try await GOGPublic.collect(owner:"sample") { url in
            let p=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems?.first {$0.name=="page"}?.value
            return pages[(Int(p ?? "") ?? 0)-1]
        }
        XCTAssertEqual(result.player,"918")
        XCTAssertEqual(result.rows.map(\.minutes),[123,0,nil])
        XCTAssertEqual(result.rows[0].cover,"https://images.gog-statics.com/cover.jpg")
    }
    func testDuplicateChangedPlayerAndIncompletePagesFail() async throws {
        let first=try page(1,2,2,[item(1,1)])
        for second in [try page(2,2,2,[item(1,1)]),try page(2,2,2,[item(2,1,player:"919")]),try page(2,2,3,[item(2,1)]),try page(2,2,2,[])] {
            do {
                _=try await GOGPublic.collect(owner:"sample") {url in
                    url.query?.hasSuffix("page=1")==true ? first:second
                }
                XCTFail("Incomplete or ambiguous public profile accepted")
            }catch {}
        }
    }
    func testRefreshRequiresPinnedPlayerAndStopsOnFirstMismatch() async throws {
        let old=BrowserProfile(site:.gog,alias:"GOG1",id:UUID(),externalID:"sample",automatic:true)
        XCTAssertTrue(old.hasPublicRefresh)
        XCTAssertEqual(old.publicStatus(allowed:true),.needsConfirmation)
        XCTAssertFalse(old.publicRefreshDue(now:Date(),manual:true))
        let first=try page(1,2,2,[item(1,15,player:"919")])
        var calls=0
        do {
            _=try await GOGPublic.collect(owner:"sample",pinned:"918") {_ in
                calls+=1
                return first
            }
            XCTFail("unexpected response")
        } catch LedgerError.identity {}
        XCTAssertEqual(calls,1)
    }

    func testCooldownUsesProviderTimeAcrossPublicAccounts() throws {
        let suite="gog-tests-"+UUID().uuidString
        let settings=try XCTUnwrap(UserDefaults(suiteName:suite))
        defer {settings.removePersistentDomain(forName:suite)}
        let now=Date(timeIntervalSince1970:1000)
        XCTAssertNil(GOGPublic.recordDelay(status:403,retryAfter:"120",defaults:settings,now:now))
        let wait=try XCTUnwrap(GOGPublic.recordDelay(status:429,retryAfter:"120",defaults:settings,now:now))
        XCTAssertEqual(wait.until,now.addingTimeInterval(120))
        XCTAssertEqual(GOGPublic.recordDelay(status:503,retryAfter:"10",defaults:settings,now:now)?.until,wait.until)
        XCTAssertNil(GOGPublic.cooldown(defaults:settings,now:wait.until))
        let date=GOGPublic.recordDelay(status:503,retryAfter:"Tue, 01 Jan 2030 00:00:00 GMT",defaults:settings,now:now)
        let deadline=now.addingTimeInterval(86_400)
        XCTAssertEqual(date?.until,deadline)
        let key=try XCTUnwrap(settings.persistentDomain(forName:suite)?.keys.first)
        settings.set(Date.distantFuture,forKey:key)
        XCTAssertEqual(GOGPublic.cooldown(defaults:settings,now:now)?.until,deadline)
        let reopened=try XCTUnwrap(UserDefaults(suiteName:suite))
        XCTAssertEqual(GOGPublic.cooldown(defaults:reopened,now:wait.until)?.until,deadline)
        XCTAssertNil(GOGPublic.cooldown(defaults:reopened,now:deadline))
        let huge=GOGPublic.recordDelay(status:429,retryAfter:String(repeating:"9",count:120),defaults:settings,now:now)
        XCTAssertEqual(huge?.until,deadline)
    }

    func testPublicRefreshAndPortableIdentity() throws {
        let now=Date()
        var account=BrowserProfile(site:.gog,alias:"GOG1",id:UUID(),externalID:"sample")
        account.publicPlayerID="918";account.automatic=true
        XCTAssertTrue(account.publicRefreshDue(now:now,manual:false))
        account.lastAttempt=now
        XCTAssertFalse(account.publicRefreshDue(now:now,manual:true))
        let packet=PortableAccount(account)
        let decoded=try JSONDecoder().decode(PortableAccount.self,from:JSONEncoder().encode(packet))
        XCTAssertEqual(decoded.local().publicPlayerID,"918")
        XCTAssertFalse(AccountRoute(account,start:.publicGOG).startWeb)
        let prior=Candidate(title:"Old",appId:"1",cover:"",minutes:90)
        try account.receive([prior],owner:"sample")
        let next=try AccountReading(account,rows:[Candidate(title:"Old",appId:"1",cover:"")],owner:"sample",name:"sample")
        XCTAssertEqual(next.profile.library.first?.minutes,90)
    }
}
