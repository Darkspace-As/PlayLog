import XCTest
@testable import PlayLog

final class TodayTests:XCTestCase {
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
}
