import XCTest
import UIKit
@testable import PlayLog

final class AccountDisplayTests: XCTestCase {
    func testSameAliasNeverChoosesAnotherStore() throws {
        let profiles = LibrarySite.allCases.map { BrowserProfile(site:$0,alias:"A",id:UUID()) }
        for (site,host) in [(LibrarySite.gog,"www.gog.com"),(.epic,"www.epicgames.com"),(.steam,"steamcommunity.com"),(.nintendo,"accounts.nintendo.com")] {
            let value = try XCTUnwrap(AccountRoute.existing(in:profiles,site:site,alias:"A"))
            let route = AccountRoute(value,start:.login)
            XCTAssertEqual(route.profile.page?.host,host)
            XCTAssertEqual(route.startWeb,!site.console || site == .nintendo)
            XCTAssertTrue(route.matches(value))
            XCTAssertFalse(route.matches(BrowserProfile(site:site,alias:"A",id:UUID())))
            XCTAssertFalse(route.matches(BrowserProfile(site:site == .steam ? .gog : .steam,alias:"A",id:value.id)))
            XCTAssertFalse(AccountRoute(value).startWeb)
        }
        XCTAssertFalse(AccountRoute(profiles[0],start:.publicSteam).startWeb)
        XCTAssertNil(AccountRoute.existing(in:profiles,site:.gog,alias:"B"))
    }

    @MainActor func testAppBundleContainsTheFourMarks() throws {
        let sites: [LibrarySite] = [.steam,.epic,.gog,.nintendo]
        XCTAssertEqual(Set(sites.compactMap(\.assetName)).count,4)
        for site in sites {
            let name = try XCTUnwrap(site.assetName)
            let icon = try XCTUnwrap(UIImage(named:name))
            XCTAssertGreaterThan(icon.size.width,0)
        }
        XCTAssertNil(LibrarySite.psn.assetName)
        XCTAssertNil(LibrarySite.xbox.assetName)
    }

    @MainActor func testRetryBypassesOnlyOlderFailures() {
        let failed = Date(timeIntervalSince1970:500)
        let retry = failed.addingTimeInterval(2)
        XCTAssertFalse(ArtworkPool.mayAttempt(failed:failed,retry:.distantPast,now:retry))
        XCTAssertTrue(ArtworkPool.mayAttempt(failed:failed,retry:retry,now:retry))
        XCTAssertFalse(ArtworkPool.mayAttempt(failed:retry,retry:retry,now:retry))
        XCTAssertTrue(ArtworkPool.mayAttempt(failed:failed,retry:.distantPast,now:failed.addingTimeInterval(45)))
    }

    func testHeaderUsesDisplayNameAndPrefersRealCovers() {
        var account = BrowserProfile(site:.steam,alias:"Steam1",id:UUID(),externalID:"profiles/123")
        XCTAssertEqual(account.bannerTitle,"Steam1")
        account.remoteName = "远山"
        XCTAssertEqual(account.bannerTitle,"远山")
        let noImage = Candidate(title:"A",appId:"41",cover:"",minutes:900)
        let withImage = Candidate(title:"B",appId:"42",cover:"https://images.gog-statics.com/game.jpg")
        XCTAssertEqual(PlayerStats([noImage,withImage],site:.gog).top.first?.id,"42")
        XCTAssertEqual(PlayerStats([noImage,withImage],site:.steam).top.first?.id,"41")
    }
}
