import XCTest
@testable import FilmLogCore

final class SeriesTests: XCTestCase {
    private func season(_ episodes: [Int64] = [101,102], number: Int = 1, id: Int64 = 10) -> RemoteSeason {
        RemoteSeason(id:id,number:number,title:"Fixture",episodes:episodes.enumerated().map { RemoteEpisode(id:$0.element,number:$0.offset+1,title:"Episode",airDate:nil,runtimeMinutes:24,special:number == 0) })
    }
    func testSeasonDecodeAndRequest() throws {
        let show = Data(#"{"id":42,"seasons":[{"id":10,"season_number":1,"episode_count":2},{"id":9,"season_number":0,"name":""}]}"#.utf8)
        let rows = try TMDBSeries.decodeSeasons(show,status:200,seriesID:42); XCTAssertEqual(rows.map(\.number),[0,1]); XCTAssertNil(rows[0].episodeCount)
        XCTAssertThrowsError(try TMDBSeries.decodeSeasons(show,status:200,seriesID:43))
        let data = Data(#"{"id":10,"season_number":1,"episodes":[{"id":101,"episode_number":1,"season_number":1,"name":"","runtime":24},{"id":102,"episode_number":2,"season_number":1,"episode_type":"special"}]}"#.utf8)
        let season = try TMDBSeries.decodeSeason(data,status:200,number:1,expectedID:10); XCTAssertEqual(season.episodes.count,2); XCTAssertEqual(season.episodes[0].runtimeMinutes,24); XCTAssertTrue(season.episodes[1].special); XCTAssertNil(season.episodes[1].runtimeMinutes)
        XCTAssertThrowsError(try TMDBSeries.decodeSeason(data,status:200,number:0,expectedID:10))
        XCTAssertEqual(try TMDBSeries.request(seriesID:42,season:1,token:"token").url?.path,"/3/tv/42/season/1")
        XCTAssertEqual(try TMDBSearch.trendingRequest(token:"token").url?.path,"/3/trending/all/week")
    }
    func testIdentityAndRewatchPreservedAfterRefreshAndReopen() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true); defer { try? FileManager.default.removeItem(at:dir) }
        let url = dir.appendingPathComponent("db.sqlite"), p = UUID(), store = try FilmStore(url:url)
        let work = try await store.save(item:CatalogItem(source:.tmdbTV,externalID:"42",title:"Fixture",kind:.anime),status:.watching,profile:p)
        let a = try await store.cacheSeason(season(),work:work.id,profile:p,seriesID:42,at:Date(timeIntervalSince1970:10)), first = a.activeEpisodes[0].id
        let eventID = UUID(), date = Date(timeIntervalSince1970:100)
        try await store.recordEpisodeWatch(work:work.id,episode:first,profile:p,watchedAt:date,eventID:eventID)
        try await store.recordEpisodeWatch(work:work.id,episode:first,profile:p,watchedAt:date,eventID:eventID)
        try await store.recordEpisodeWatch(work:work.id,episode:first,profile:p,watchedAt:date)
        let b = try await store.cacheSeason(season([102,103]),work:work.id,profile:p,seriesID:42,at:Date(timeIntervalSince1970:20))
        XCTAssertEqual(a.id,b.id); XCTAssertEqual(b.activeEpisodes[0].id,a.activeEpisodes[1].id); XCTAssertEqual(b.episodes.first(where:{$0.remote.id == 101})?.active,false)
        let reopened = try FilmStore(url:url), events = try await reopened.events(profile:p), cached = try await reopened.seasons(work:work.id,profile:p)
        XCTAssertEqual(events.count,2); XCTAssertTrue(events.allSatisfy{$0.observedSeconds == nil}); XCTAssertEqual(cached,[b]); XCTAssertEqual(b.progress(events:events).completed,0)
        let c = try await store.cacheSeason(season(),work:work.id,profile:p,seriesID:42,at:Date(timeIntervalSince1970:30)); XCTAssertEqual(c.activeEpisodes[0].id,first); XCTAssertEqual(c.progress(events:events).completed,1)
        let foreign = try await store.seasons(work:work.id,profile:UUID()); XCTAssertTrue(foreign.isEmpty)
        do { try await store.recordEpisodeWatch(work:work.id,episode:first,profile:UUID(),watchedAt:date); XCTFail("foreign profile") } catch FilmError.invalid {}
    }
    func testConflictAndSpecials() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true); defer { try? FileManager.default.removeItem(at:dir) }
        let store = try FilmStore(url:dir.appendingPathComponent("db.sqlite")), p = UUID()
        let work = try await store.save(item:CatalogItem(source:.tmdbTV,externalID:"42",title:"Fixture",kind:.series),status:.watching,profile:p)
        let a = try await store.cacheSeason(season(),work:work.id,profile:p,seriesID:42,at:Date(timeIntervalSince1970:20))
        do { _ = try await store.cacheSeason(season([101],number:2,id:11),work:work.id,profile:p,seriesID:42); XCTFail("cross-season identity") } catch FilmError.conflict {}
        do { _ = try await store.cacheSeason(season(),work:work.id,profile:p,seriesID:43); XCTFail("wrong series") } catch FilmError.invalid {}
        do { _ = try await store.cacheSeason(season(),work:work.id,profile:p,seriesID:42,at:Date(timeIntervalSince1970:10)); XCTFail("stale") } catch FilmError.conflict {}
        let special = try await store.cacheSeason(season([200],number:0,id:9),work:work.id,profile:p,seriesID:42)
        try await store.recordEpisodeWatch(work:work.id,episode:special.activeEpisodes[0].id,profile:p,watchedAt:Date(timeIntervalSince1970:50))
        let events = try await store.events(profile:p), rows = try await store.seasons(work:work.id,profile:p)
        XCTAssertEqual(rows.count,2); XCTAssertEqual(a.progress(events:events).completed,0); XCTAssertEqual(special.progress(events:events).total,0); XCTAssertEqual(special.completedIDs(events:events).count,1)
    }
    func testArchiveCalendarUsesHalfOpenLocalPeriod() throws {
        var cal = Calendar(identifier:.gregorian); cal.timeZone = TimeZone(secondsFromGMT:9*3600)!
        let p = UUID(), source = Source(.manual,connection:p,profile:p), anchor = cal.date(from:DateComponents(year:2026,month:12,day:1))!
        let end = cal.date(byAdding:.month,value:1,to:anchor)!, work = UUID()
        func event(_ id: String,_ date: Date?,episode: Bool = false) throws -> WatchEvent { try WatchEvent(source:source,externalID:id,target:Target(work:work,episode:episode ? UUID() : nil),watchedAt:date,observedSeconds:nil) }
        let rows = try [event("before",anchor.addingTimeInterval(-1)),event("start",anchor),event("episode",anchor.addingTimeInterval(50),episode:true),event("end",end),event("unknown",nil)]
        let month = ArchiveStats(events:rows,profile:p,period:.month,anchor:anchor,calendar:cal)
        XCTAssertEqual(month.days.count,1); XCTAssertEqual(month.events.count,2); XCTAssertEqual(month.movieEvents,1); XCTAssertEqual(month.episodeEvents,1); XCTAssertEqual(month.undatedEvents,1); XCTAssertEqual(month.knownDurationEvents,0)
        XCTAssertEqual(ArchiveStats(events:rows,profile:p,period:.all,anchor:anchor,calendar:cal).events.count,5)
    }
}
