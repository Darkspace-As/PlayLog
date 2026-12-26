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
            XCTAssertEqual(route.startWeb,!site.console)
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

    func testAccountOverviewTimeBucketsAndUnknown() {
        let boundaries = [0,1,59,60,179,180,599,600,1799,1800,5999,6000]
        var games = boundaries.enumerated().map {
            Candidate(title:"Game \($0.offset)",appId:"\($0.offset)",cover:"",minutes:$0.element)
        }
        games.append(Candidate(title:"Unknown",appId:"unknown",cover:""))
        games.append(Candidate(title:"DLC",appId:"dlc",cover:"",minutes:0,productKind:"dlc"))
        games.append(Candidate(title:"Other",appId:"other",cover:"",minutes:6000,productKind:"other"))
        let overview = AccountLibraryOverview(games)
        XCTAssertEqual(overview.games.count,13)
        XCTAssertEqual(overview.buckets.map(\.count),[1,2,2,2,2,2,1])
        XCTAssertEqual(overview.unknownTime,1)
        XCTAssertNil(overview.knownEarned)
        XCTAssertNil(overview.completion)
    }

    func testAccountOverviewUsesOnlyPairedPersonalCountsForCompletion() {
        let games = [
            Candidate(title:"A",appId:"a",cover:"",earned:4,total:8),
            Candidate(title:"B",appId:"b",cover:"",earned:2,total:2),
            Candidate(title:"C",appId:"c",cover:"",earned:9),
            Candidate(title:"D",appId:"d",cover:"",total:12),
            Candidate(title:"E",appId:"e",cover:"",earned:0,total:0),
            Candidate(title:"DLC",appId:"dlc",cover:"",earned:50,total:50,productKind:"dlc")
        ]
        let overview = AccountLibraryOverview(games)
        XCTAssertEqual(overview.knownEarned,15)
        XCTAssertEqual(overview.earnedCoverage,4)
        XCTAssertEqual(overview.pairedCoverage,3)
        XCTAssertEqual(overview.pairedEarned,6)
        XCTAssertEqual(overview.pairedTotal,10)
        XCTAssertEqual(overview.completion,0.6)
        XCTAssertEqual(overview.perfect,1)
        XCTAssertEqual(games[3].trophyLabel,"— / 12")
        let zero = AccountLibraryOverview([games[4]])
        XCTAssertEqual(zero.knownEarned,0)
        XCTAssertNil(zero.completion)
        XCTAssertEqual(zero.perfect,0)
        XCTAssertNil(AccountLibraryOverview([]).knownEarned)
    }


    func testAchievementFiltersPreserveUnknownAndStableOrder() {
        let games = [
            Candidate(title:"Same",appId:"b",cover:"",earned:2,total:4),
            Candidate(title:"Same",appId:"a",cover:"",earned:2,total:4),
            Candidate(title:"Perfect",appId:"p",cover:"",earned:3,total:3),
            Candidate(title:"Unknown",appId:"u",cover:""),
            Candidate(title:"Partial",appId:"q",cover:"",earned:9),
            Candidate(title:"Zero",appId:"z",cover:"",earned:0,total:0),
            Candidate(title:"DLC",appId:"d",cover:"",earned:10,total:10,productKind:"dlc")
        ]
        let overview=AccountLibraryOverview(games)
        XCTAssertEqual(overview.achievements(.perfect).map(\.id),["p"])
        XCTAssertEqual(overview.achievements(.inProgress).map(\.id),["a","b"])
        XCTAssertEqual(overview.achievements(.unknown).map(\.id),["q","u"])
        XCTAssertEqual(overview.achievements(.all,query:" same ").map(\.id),["a","b"])
        XCTAssertEqual(overview.achievements().map(\.id),["q","p","a","b","z"])
        XCTAssertEqual(PlayerStats(games).count,6)
        XCTAssertEqual(PlayerStats(games).perfect,1)
    }


    func testAccountTimeFiltersKeepZeroAndUnknownSeparate() {
        let games = [
            Candidate(title:"Zero",appId:"z",cover:"",minutes:0),
            Candidate(title:"Played",appId:"p",cover:"",minutes:3),
            Candidate(title:"Unknown",appId:"u",cover:""),
            Candidate(title:"Invalid",appId:"i",cover:"",minutes:-1)
        ]
        XCTAssertEqual(games.filter(AccountLibraryOverview.TimeFilter.all.accepts).map(\.id),["z","p","u","i"])
        XCTAssertEqual(games.filter(AccountLibraryOverview.TimeFilter.played.accepts).map(\.id),["p"])
        XCTAssertEqual(games.filter(AccountLibraryOverview.TimeFilter.unplayed.accepts).map(\.id),["z"])
        XCTAssertEqual(games.filter(AccountLibraryOverview.TimeFilter.unknown.accepts).map(\.id),["u","i"])
        XCTAssertEqual(PlayerStats(games).timeKnown,2)
        XCTAssertEqual(PlayerStats(games).minutes,3)
    }

    func testInvalidAchievementPairsRemainUnknown() {
        let games = [
            Candidate(title:"Zero",appId:"z",cover:"",earned:0,total:0),
            Candidate(title:"Invalid",appId:"i",cover:"",earned:5,total:4),
            Candidate(title:"Negative",appId:"n",cover:"",earned:-1,total:4),
            Candidate(title:"Partial",appId:"p",cover:"",earned:1)
        ]
        let overview=AccountLibraryOverview(games)
        XCTAssertEqual(overview.pairedCoverage,1)
        XCTAssertEqual(Set(overview.achievements(.unknown).map(\.id)),Set(["i","n","p"]))
        XCTAssertEqual(PlayerStats(games).pairedCoverage,1)
        XCTAssertEqual(PlayerStats(games).perfect,0)
        XCTAssertNil(overview.completion)
    }

    func testSteamAchievementSearchFiltersAndOrdering() {
        let rows = [
            SteamAchievement(id:"a",name:"Alpha",description:"Find a key",icon:"",unlocked:true,unlockTime:100,rarity:10),
            SteamAchievement(id:"b",name:"Beta",description:"Finish a stage",icon:"",unlocked:true,unlockTime:200,rarity:2),
            SteamAchievement(id:"c",name:"Gamma",description:"Find a key",icon:"",unlocked:false,unlockTime:nil,rarity:1),
            SteamAchievement(id:"d",name:"Delta",description:"Secret",icon:"",unlocked:true,unlockTime:nil,rarity:nil)
        ]
        func ids(_ mode:String="全部",_ query:String="",_ order:SteamAchievementQuery.Order = .recent)->[String] {
            SteamAchievementQuery.select(rows,mode:mode,query:query,order:order).map(\.id)
        }
        XCTAssertEqual(ids(),["b","a","d","c"])
        XCTAssertEqual(ids("已解锁"),["b","a","d"])
        XCTAssertEqual(ids("未解锁"),["c"])
        XCTAssertEqual(ids("全部"," KEY "),["a","c"])
        XCTAssertEqual(ids("全部","beta"),["b"])
        XCTAssertEqual(ids("全部","",.rare),["c","b","a","d"])
        XCTAssertEqual(ids("全部","",.name),["a","b","d","c"])
        XCTAssertTrue(ids("全部","absent").isEmpty)
        XCTAssertEqual(ids("全部","",.common),["a","b","c","d"])
        XCTAssertEqual(SteamAchievementQuery.select(rows,mode:"未解锁",query:"Key",order:.rare,rate:.one).map(\.id),["c"])
        XCTAssertEqual(SteamAchievementQuery.select(rows,mode:"全部",query:"",order:.name,rate:.unavailable).map(\.id),["d"])
        XCTAssertFalse(AchievementRate.one.includes(nil))
        XCTAssertTrue(AchievementRate.five.includes(5))
    }


    func testAccountPlayRowsDoNotGuessAmbiguousTitleOrOtherAccount() throws {
        let game=Candidate(title:"Game+",appId:"sku-a",cover:"")
        var profile=BrowserProfile(site:.epic,alias:"Epic1",id:UUID())
        try profile.receive([game])
        let row=Session(id:"legacy",title:"Game+",platform:"Epic",device:"test",start:1,end:3,rev:1,account:"Epic1")
        var other=row
        other.id="other";other.account="Epic2"
        var different=row
        different.title="Game";different.id="punctuation"
        let source=[row,other,different]
        XCTAssertEqual(AccountLibraryQuery.playRows(for:game,profile:profile,source:source).map(\.id),["legacy"])
        try profile.receive([Candidate(title:"Game+",appId:"sku-b",cover:"")])
        XCTAssertTrue(AccountLibraryQuery.playRows(for:game,profile:profile,source:source).isEmpty)
        XCTAssertEqual(AccountLibraryQuery.filtered(profile.library,search:"sku-a",time:.all),[game])
        XCTAssertFalse(PortableAccount(profile).local().mayAutoMatchCatalogue)
    }

    func testAccountLibraryQueryPreservesPreviewAndFullLibrarySemantics() {
        let games=[
            Candidate(title:"Orbit",appId:"b",cover:"",minutes:60,earned:3,total:10),
            Candidate(title:"Orbit",appId:"a",cover:"",minutes:60,earned:5,total:10),
            Candidate(title:"Forest",appId:"f",cover:"",minutes:0),
            Candidate(title:"Sky",appId:"s",cover:""),
            Candidate(title:"Orbit DLC",appId:"d",cover:"",minutes:120,productKind:"dlc"),
            Candidate(title:"Other",appId:"o",cover:"",productKind:"other")
        ]
        func ids(_ search:String="",_ time:AccountLibraryOverview.TimeFilter = .all,_ order:String="时长")->[String] {
            AccountLibraryQuery.ordered(AccountLibraryQuery.filtered(games,search:search,time:time),by:order).map(\.id)
        }
        XCTAssertEqual(ids(),["a","b","f","s"])
        XCTAssertEqual(ids(" Orbit "),["a","b"])
        XCTAssertEqual(ids("",.played),["a","b"])
        XCTAssertEqual(ids("",.unplayed),["f"])
        XCTAssertEqual(ids("",.unknown),["s"])
        XCTAssertEqual(ids("",.all,"成就"),["a","b","f","s"])
        XCTAssertEqual(ids("",.all,"名称"),["f","a","b","s"])
        XCTAssertTrue(ids("Orbit",.unplayed).isEmpty)
    }

}
