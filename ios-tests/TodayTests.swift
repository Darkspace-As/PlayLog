import XCTest
@testable import PlayLog

final class TodayTests:XCTestCase {
    func testV4SharedMetricsAndThemeGeometry() {
        XCTAssertEqual(PlayLogPalette.allCases.count, 8)
        XCTAssertEqual(PlayLogLayout.allCases.count, 6)
        for layout in PlayLogLayout.allCases {
            XCTAssertTrue((16...20).contains(layout.radius), "Card radius must stay rounded in every preset")
            XCTAssertTrue([12, 16, 24].contains(layout.gap))
            XCTAssertEqual(PlayLogUI.moduleHorizontalInset(layout),
                           layout == .focus || layout == .stream ? 16 : 0)
        }
        XCTAssertEqual(PlayLogUI.coverRadius, 10)
        XCTAssertGreaterThanOrEqual(PlayLogUI.touchTarget, 44)
        XCTAssertEqual(PlayLogUI.metricWidth(total: 300, count: 3, spacing: 8), 284.0 / 3, accuracy: 0.001)
        XCTAssertEqual(PlayLogUI.metricWidth(total: 300, count: 1, spacing: 8), 300)
        XCTAssertEqual(PlayLogUI.metricWidth(total: 10, count: 3, spacing: 8), 0)
        XCTAssertEqual(PlayLogUI.metricWidth(total: 300, count: 0, spacing: 8), 0)
    }

    func testRecentPreviewAndCataloguePresentation() throws {
        let rows=(1...5).map{i in Session(id:"play-\(i)",title:"Game",platform:"Epic",device:"PC",start:i,end:i+1,rev:1,account:"Epic1",appId:"a")}
        var deleted=rows[0];deleted.id="deleted";deleted.deleted=true
        var library=rows[0];library.id="library";library.kind="library"
        let recent=RecentPlayPreview.events(rows+[deleted,library])
        XCTAssertEqual(recent.count,5)
        XCTAssertEqual(Array(recent.prefix(RecentPlayPreview.limit)).map(\.id),["play-5","play-4","play-3"])
        var profile=BrowserProfile(site:.epic,alias:"Epic1",id:UUID())
        let item=Candidate(title:"Game",appId:"a",cover:"")
        try profile.receive([item])
        try profile.completeCatalogue(item,steamID:10,steamTitle:"中文名称")
        let index=CatalogueVersionIndex([profile])
        var other=library;other.account="Epic2";other.id="other"
        XCTAssertNil(index.displayTitle(other))
        XCTAssertEqual(index.displayTitle(library),"中文名称")
        let query=ShelfQuery(entries:[library,other]+rows,groups:[],profiles:[],observations:[],platform:"Epic",account:"Epic1",order:"名称",search:"中文名称",progressFilter:"",collectionFilter:"",day:Date(),catalogue:index)
        let result=query.result()
        XCTAssertEqual(result.games.first?.title,"中文名称")
        XCTAssertEqual(result.games.first?.versions.first?.title,"Game")
        XCTAssertEqual(result.games.first?.sessions.count,5)
    }

    func testActivityMonthLeapYearAndGridBounds() throws {
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=TimeZone(secondsFromGMT:0)!
        let feb=try XCTUnwrap(cal.date(from:DateComponents(year:2024,month:2,day:23)))
        let month=ActivityMonth(rows:[],selected:feb,calendar:cal)
        XCTAssertEqual(month.days.count,29)
        XCTAssertEqual(month.leading,3)
        XCTAssertEqual(month.weekCount,5)
        XCTAssertNil(month.day(at:2))
        XCTAssertEqual(cal.component(.day,from:try XCTUnwrap(month.day(at:3)).id),1)
        XCTAssertEqual(cal.component(.day,from:try XCTUnwrap(month.day(at:31)).id),29)
        XCTAssertNil(month.day(at:32))
        let march=try XCTUnwrap(cal.date(byAdding:.month,value:1,to:feb))
        let next=ActivityMonth(rows:[],selected:march,calendar:cal)
        XCTAssertEqual(next.days.count,31)
        XCTAssertEqual(next.leading,4)
        XCTAssertEqual(next.weekCount,5)
    }

    func testDayActivityUsesActualIntervalsAndHalfOpenDates() {
        var calendar=Calendar(identifier:.gregorian)
        calendar.timeZone=TimeZone(secondsFromGMT:0)!
        let day=Date(timeIntervalSince1970:172800)
        let past=Session(id:"past",title:"Game",platform:"Steam",device:"PC",start:172700,end:172800,rev:1)
        var crossing=past;crossing.id="crossing";crossing.end=173000;crossing.achievement="manual"
        var next=past;next.id="next";next.start=259200;next.end=259300
        var deleted=crossing;deleted.id="deleted";deleted.deleted=true
        var owned=past;owned.id="owned";owned.kind="library";owned.start=172800;owned.end=172800;owned.minutes=9000
        var unknown=owned;unknown.id="unknown";unknown.start=0;unknown.end=0
        let result=DayActivitySnapshot(rows:[past,crossing,next,deleted,owned,unknown],day:day,calendar:calendar)
        XCTAssertEqual(result.plays.map(\.id),["crossing"])
        XCTAssertEqual(result.imports.map(\.id),["owned"])
        XCTAssertEqual(result.achievementNotes.map(\.id),["crossing"])
        let nextDay=DayActivitySnapshot(rows:[past,crossing,next,owned],day:day.addingTimeInterval(86400),calendar:calendar)
        XCTAssertEqual(nextDay.plays.map(\.id),["next"])
        XCTAssertTrue(nextDay.imports.isEmpty)
    }

    func testPlatformStatisticsUsesRealSessionsAndAccountVersions() {
        var library=Session(id:"lib",title:"Game",platform:"Steam",device:"导入",start:0,end:0,rev:1,account:"A",kind:"library",appId:"42",minutes:5000)
        var duplicate=library;duplicate.id="dup"
        var other=library;other.id="other";other.account="B"
        var play=library;play.id="play";play.kind=nil;play.device="PC";play.start=100;play.end=200
        var overlap=play;overlap.id="overlap";overlap.platform="Epic";overlap.device="Deck";overlap.start=150;overlap.end=250
        library.deleted=true
        let stats=RecordedPlatformStatistics([library,duplicate,other,play,overlap])
        XCTAssertEqual(stats.libraryCount,2)
        XCTAssertEqual(stats.playCount,2)
        XCTAssertEqual(stats.seconds,150)
        XCTAssertEqual(Set(stats.devices.map(\.id)),Set(["PC","Deck"]))
        XCTAssertEqual(stats.platforms.first(where:{$0.id=="Steam"})?.libraryCount,2)
        XCTAssertEqual(RecordedPlatformStatistics([duplicate]).devices.count,0)
    }

    func testAchievementTotalsAndExplicitRegion() throws {
        let totals=AchievementTotals([(0,0),(0,12),(4,4),(2,10),(7,3)])
        XCTAssertEqual(totals.covered,4)
        XCTAssertEqual(totals.perfect,1)
        XCTAssertEqual(totals.unlocked,6)
        XCTAssertEqual(totals.total,26)
        var profile=BrowserProfile(site:.steam,alias:"国区",id:UUID())
        XCTAssertEqual(profile.regionLabel,"未提供")
        let legacy=try JSONDecoder().decode(BrowserProfile.self,from:JSONEncoder().encode(profile))
        XCTAssertNil(legacy.declaredRegion)
        profile.declaredRegion="中国大陆"
        let restored=try JSONDecoder().decode(BrowserProfile.self,from:JSONEncoder().encode(profile))
        XCTAssertEqual(restored.regionLabel,"中国大陆（自填）")
    }

    func testV47ShelfPreferenceAndAccountIsolation() throws {
        let suite="v47.shelf."+UUID().uuidString
        let defaults=try XCTUnwrap(UserDefaults(suiteName:suite))
        defer{defaults.removePersistentDomain(forName:suite)}
        defaults.set(true,forKey:"shelfGrid")
        XCTAssertEqual(ShelfPresentationPreference.resolved("automatic",legacyGrid:true),"grid")
        XCTAssertEqual(ShelfPresentationPreference.choose("automatic",defaults:defaults),"automatic")
        XCTAssertNil(defaults.object(forKey:"shelfGrid"))
        XCTAssertEqual(ShelfPresentationPreference.resolved("tree",legacyGrid:false),"tree")
        let first=Session(id:"a",title:"Game A",platform:"Steam",device:"PC",start:100,end:200,rev:1,account:"shared",appId:"1")
        let second=Session(id:"b",title:"Game B",platform:"Epic",device:"PC",start:100,end:200,rev:1,account:"shared",appId:"2")
        var note=first;note.id="note";note.start=200;note.end=200;note.achievement="note"
        let all=ShelfQuery(entries:[first,second,note],groups:[],profiles:[],observations:[],platform:"全部",account:"",order:"名称",search:"",progressFilter:"",collectionFilter:"",day:.now)
        XCTAssertEqual(all.result().accountChoices,[["Epic","shared"],["Steam","shared"]])
        XCTAssertEqual(all.result().count,2)
        let steam=ShelfQuery(entries:[first,second,note],groups:[],profiles:[],observations:[],platform:"Steam",account:"shared",order:"名称",search:"",progressFilter:"",collectionFilter:"",day:.now)
        XCTAssertEqual(steam.result().games.count,1)
        XCTAssertEqual(steam.result().count,1)
        func matches(_ id:String,_ platform:String) -> [String] {
            ShelfQuery(entries:[first,second,note],groups:[],profiles:[],observations:[],platform:platform,account:"shared",order:"名称",search:id,progressFilter:"",collectionFilter:"",day:.now).result().games.map{ $0.title }
        }
        XCTAssertEqual(matches(" 1 ","Steam"),["Game A"])
        XCTAssertEqual(matches("1","Epic"),[])
        XCTAssertEqual(matches("2","Epic"),["Game B"])
    }

    func testV47RejectsInvalidPlatformSnapshots() throws {
        let user="76561198000000001"
        let good=SteamGameActivity(appId:"42",minutes:0,recentMinutes:nil,lastPlayed:nil)
        let account=SteamAccountActivity(uid:user,synced:1,failed:0,automatic:0,entries:[good])
        XCTAssertEqual(try SteamActivityService.validated([account]),[account])
        XCTAssertThrowsError(try SteamActivityService.validated([account,account]))
        let overflow=SteamGameActivity(appId:"42",minutes:Int.max,recentMinutes:0,lastPlayed:0)
        XCTAssertThrowsError(try SteamActivityService.validated([SteamAccountActivity(uid:user,synced:1,failed:0,automatic:0,entries:[overflow])]))
        let medal=CachedAchievement.Entry(id:"test",name:"Example",icon:"",time:0,rarity:nil)
        let snapshot=CachedAchievement(uid:user,appId:"42",title:"Example",updated:1,total:1,unlocked:1,recent:[medal])
        XCTAssertEqual(try CachedAchievement.validated([snapshot]).count,1)
        XCTAssertThrowsError(try CachedAchievement.validated([snapshot,snapshot]))
        let invalid=CachedAchievement(uid:user,appId:"42",title:"Example",updated:1,total:0,unlocked:1,recent:[])
        XCTAssertThrowsError(try CachedAchievement.validated([invalid]))
        XCTAssertEqual(AchievementTotals([(Int.max,Int.max),(1,2)]).total,2)
    }

    func testArchiveSpecificOrderSurvivesReloadAndInvalidData() throws {
        var value=TodayLayout.read(Data(),dashboard:false)
        XCTAssertFalse(value.visible.contains(.metrics))
        value.show(.metrics,true)
        value.order.reverse()
        value.show(.reports,false)
        let store=try XCTUnwrap(UserDefaults(suiteName:"testing."+UUID().uuidString))
        defer { store.removeObject(forKey:TodayLayout.key("local")) }
        store.set(try JSONEncoder().encode(value),forKey:TodayLayout.key("local"))
        XCTAssertEqual(TodayLayout.read(try XCTUnwrap(store.data(forKey:TodayLayout.key("local"))),dashboard:true),value)
        XCTAssertNil(store.data(forKey:TodayLayout.key("another")))
        for module in TodayModule.allCases {value.show(module,false)}
        XCTAssertEqual(value.visible.count,1)
        value.order=[.week,.week]
        XCTAssertEqual(TodayLayout.read(try JSONEncoder().encode(value),dashboard:true).visible,TodayModule.allCases)
    }

    func testResumeAndLibraryUseConfirmedCoverWithoutChangingPlays() throws {
        let image="https://images.gog-statics.com/updated.jpg"
        var row=Session(id:"lib",title:"Portal",platform:"GOG",device:"导入",start:0,end:0,rev:1,account:"GOG1",cover:image,kind:"library",appId:"1")
        var play=row
        play.id="event";play.kind=nil;play.start=200;play.end=600;play.cover="https://images.gog-statics.com/old.jpg"
        var other=play
        other.account="GOG2";other.id="other";other.end=500;other.cover=nil
        let resume=ResumeGames([other,play,row]).games
        XCTAssertEqual(resume.map(\.id),["event","other"])
        XCTAssertEqual(resume.first?.cover,image)
        XCTAssertNil(resume.last?.cover)
        XCTAssertNotEqual(play.cover,image)
        let query=ShelfQuery(entries:[other,play,row],groups:[],profiles:[],observations:[],platform:"GOG",account:"GOG1",order:"名称",search:"portal",progressFilter:"",collectionFilter:"",day:Date())
        let result=query.result()
        XCTAssertEqual(result.aliases,["GOG1","GOG2"])
        XCTAssertEqual(result.games.first?.cover?.absoluteString,image)
        XCTAssertEqual(result.seconds,400)
        row.deleted=true
        XCTAssertTrue(ResumeGames([row]).games.isEmpty)
    }

    func testCalendarSweepAndReportRankingPreserveRealData() throws {
        var calendar=Calendar(identifier:.gregorian)
        calendar.timeZone=TimeZone(secondsFromGMT:0)!
        let day=try XCTUnwrap(calendar.date(from:DateComponents(year:2024,month:2,day:29)))
        let midnight=Int(day.timeIntervalSince1970)
        let a=Session(id:"a",title:"Game",platform:"Steam",device:"PC",start:midnight-60,end:midnight+120,rev:1,appId:"10")
        let b=Session(id:"b",title:"Game",platform:"Steam",device:"PC",start:midnight+60,end:midnight+180,rev:1,appId:"10")
        var deleted=a;deleted.id="gone";deleted.deleted=true
        var library=a;library.id="lib";library.kind="library";library.start=0;library.end=0
        let rows=[a,b,deleted,library]
        XCTAssertEqual(daily(rows,count:2,ending:day,calendar:calendar).map(\.seconds),[60,180])
        let overview=HomeOverviewInput(rows:rows,links:[],day:day,calendar:calendar).result()
        XCTAssertEqual(overview,HomeOverviewResult(today:180,active:2,games:1))
        let report=UsageReportInput(rows:rows,identityRows:rows,links:[],range:7,focus:day,platform:"",anchor:day,calendar:calendar).result()
        XCTAssertEqual(report.subset.first?.seconds,180)
        XCTAssertEqual(report.sessions,2)
        XCTAssertEqual(report.ranking.first?.seconds,180)
        let annual=AnnualReportInput(rows:rows,identityRows:rows,links:[],profiles:[],year:2024,calendar:calendar).result()
        XCTAssertEqual(annual.days.count,366)
        XCTAssertEqual(annual.seconds,240)
        XCTAssertEqual(annual.months[1],240)
        XCTAssertEqual(annual.sessions,2)
        XCTAssertEqual(annual.ranking.count,1)
    }

    func testLargeShelfOnWorker() async {
        let entries=(1...10000).map {i in
            Session(id:String(i),title:"Game \(i)",platform:"Epic",device:"导入",start:0,end:0,rev:1,
                    account:"A",kind:"library",appId:String(i),minutes:i)
        }
        let query=ShelfQuery(entries:entries,groups:[],profiles:[],observations:[],platform:"全部",account:"",order:"平台时长",search:"",progressFilter:"",collectionFilter:"",day:Date())
        let start=Date()
        let result=await Task.detached{query.result()}.value
        XCTAssertEqual(result.games.count,10000)
        XCTAssertEqual(result.games.first?.title,"Game 10000")
        print("SHELF_QUERY_10000 seconds",Date().timeIntervalSince(start))
    }

    func testMonthlyRecapClipsBoundariesAndDoesNotDoubleCount() throws {
        var cal=Calendar(identifier:.gregorian);cal.timeZone=TimeZone(secondsFromGMT:0)!
        let first=try XCTUnwrap(cal.date(from:DateComponents(year:2024,month:2,day:1)))
        let end=try XCTUnwrap(cal.date(byAdding:.month,value:1,to:first))
        let a=Int(first.timeIntervalSince1970),b=Int(end.timeIntervalSince1970)
        let cross=Session(id:"cross",title:"Game",platform:"Steam",device:"PC",start:a-60,end:a+120,rev:1)
        var overlap=cross;overlap.id="overlap";overlap.start=a+60;overlap.end=a+180
        var last=cross;last.id="last";last.start=b-30;last.end=b+100
        var deleted=cross;deleted.id="deleted";deleted.deleted=true
        var library=cross;library.id="library";library.kind="library";library.minutes=5000
        var outside=cross;outside.id="outside";outside.start=b;outside.end=b+20
        let snapshot=MonthlyPlaySnapshot(rows:[cross,overlap,last,deleted,library,outside],selected:first,calendar:cal)
        XCTAssertEqual(snapshot.days.count,29)
        XCTAssertEqual(snapshot.seconds,210)
        XCTAssertEqual(snapshot.active,2)
        XCTAssertEqual(snapshot.sessions.count,3)
        XCTAssertEqual(snapshot.peakDay?.id,first)
        XCTAssertEqual(snapshot.sessions.first?.end,b)
        XCTAssertEqual(snapshot.sessions(on:first).map(\.id),["overlap","cross"])
        XCTAssertEqual(snapshot.sessions(on:first).map(\.start),[a+60,a])
        XCTAssertTrue(snapshot.sessions(on:end).isEmpty)
        XCTAssertNil(MonthlyPlaySnapshot(rows:[],selected:first,calendar:cal).peakDay)
    }

}
