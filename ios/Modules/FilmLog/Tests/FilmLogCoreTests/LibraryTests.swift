import XCTest
import CSQLite
@testable import FilmLogCore
final class LibraryTests: XCTestCase {
    private func location() throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("film.sqlite")
    }
    func testLibraryReopenIdentityAndProfiles() async throws {
        let url = try location(); defer { try? FileManager.default.removeItem(at:url.deletingLastPathComponent()) }
        let p = UUID(), other = UUID(), store = try FilmStore(url:url)
        let movie = try CatalogItem(source:.tmdbMovie,externalID:"42",title:"同名",kind:.movie)
        let tv = try CatalogItem(source:.tmdbTV,externalID:"42",title:"同名",kind:.series)
        let a = try await store.save(item:movie,status:.planned,profile:p)
        let b = try await store.save(item:movie,status:.watching,profile:p)
        XCTAssertEqual(a.id,b.id); XCTAssertEqual(a.addedAt,b.addedAt)
        let c = try await store.save(item:tv,status:.completed,profile:p); XCTAssertNotEqual(a.id,c.id)
        _ = try await store.save(item:movie,status:.completed,profile:other)
        let reopened = try FilmStore(url:url); let rows = try await reopened.library(profile:p)
        XCTAssertEqual(rows.count,2); XCTAssertEqual(rows.first(where:{$0.id == a.id})?.status,.watching)
        let others = try await reopened.library(profile:other); XCTAssertEqual(others.count,1)
        let events = try await reopened.events(profile:p); XCTAssertTrue(events.isEmpty)
    }
    func testAnimeClassificationAndExplicitHistory() async throws {
        let url = try location(); defer { try? FileManager.default.removeItem(at:url.deletingLastPathComponent()) }
        let p = UUID(), store = try FilmStore(url:url)
        let movie = try CatalogItem(source:.tmdbMovie,externalID:"8",title:"Fixture",kind:.movie)
        let a = try await store.save(item:movie.classified(as:.anime),status:.completed,profile:p)
        let b = try await store.save(item:movie,status:.completed,profile:p); XCTAssertEqual(b.item.kind,.anime); XCTAssertEqual(a.id,b.id)
        let date = Date(timeIntervalSince1970:1000), event = UUID()
        try await store.recordMovieWatch(entryID:a.id,profile:p,watchedAt:date,eventID:event)
        try await store.recordMovieWatch(entryID:a.id,profile:p,watchedAt:date,eventID:event)
        try await store.recordMovieWatch(entryID:a.id,profile:p,watchedAt:date)
        let rows = try await store.events(profile:p); XCTAssertEqual(rows.count,2); XCTAssertTrue(rows.allSatisfy{$0.observedSeconds == nil})
        let series = try await store.save(item:.manual(title:"TV",kind:.series),status:.watching,profile:p)
        do { try await store.recordMovieWatch(entryID:series.id,profile:p,watchedAt:date); XCTFail("series must use episode identity") } catch FilmError.invalid {}
    }
    func testV1MigrationAndBackup() async throws {
        let url = try location(); defer { try? FileManager.default.removeItem(at:url.deletingLastPathComponent()) }
        var db: OpaquePointer?; XCTAssertEqual(sqlite3_open(url.path,&db),SQLITE_OK)
        XCTAssertEqual(sqlite3_exec(db,"CREATE TABLE events (source TEXT NOT NULL, external_id TEXT NOT NULL, payload BLOB NOT NULL, PRIMARY KEY(source,external_id)); CREATE TABLE conflicts (source TEXT NOT NULL, external_id TEXT NOT NULL, payload BLOB NOT NULL, PRIMARY KEY(source,external_id,payload)); PRAGMA user_version=1;",nil,nil,nil),SQLITE_OK); sqlite3_close(db)
        let p = UUID(), store = try FilmStore(url:url), item = try CatalogItem.manual(title:"Local",kind:.movie)
        let entry = try await store.save(item:item,status:.planned,profile:p)
        let backup = url.deletingLastPathComponent().appendingPathComponent("backup.sqlite"); try await store.backup(to:backup)
        let snapshot = try FilmStore(url:backup); let rows = try await snapshot.library(profile:p); XCTAssertEqual(rows,[entry])
    }
    func testIdentityAndPosterValidation() throws {
        XCTAssertThrowsError(try CatalogItem(source:.tmdbTV,externalID:"0001",title:"X",kind:.series))
        XCTAssertThrowsError(try CatalogItem(source:.tmdbTV,externalID:"1",title:"X",kind:.movie))
        let a = try CatalogItem(source:.tmdbMovie,externalID:"1",title:"X",posterPath:"/abc.jpg",kind:.movie)
        XCTAssertEqual(a.posterURL?.host,"image.tmdb.org")
        let b = try CatalogItem(source:.tmdbMovie,externalID:"1",title:"X",posterPath:"/../evil.jpg",kind:.movie); XCTAssertNil(b.posterURL)
        XCTAssertThrowsError(try CatalogItem.manual(title:"  ",kind:.movie))
    }
    func testSearchRequestAndErrors() throws {
        let request = try TMDBSearch.request(query:"动画 & 海",page:2,token:"test-token")
        let parts = URLComponents(url:request.url!,resolvingAgainstBaseURL:false)!
        XCTAssertEqual(parts.host,"api.themoviedb.org"); XCTAssertEqual(parts.queryItems?.first(where:{$0.name == "query"})?.value,"动画 & 海")
        XCTAssertEqual(request.value(forHTTPHeaderField:"Authorization"),"Bearer test-token"); XCTAssertFalse(request.url!.absoluteString.contains("test-token"))
        XCTAssertThrowsError(try TMDBSearch.request(query:"",token:"abc")); XCTAssertThrowsError(try TMDBSearch.request(query:"x",token:"abc\r\ninjected"))
        XCTAssertThrowsError(try TMDBSearch.decode(Data(),status:429,expectedPage:1)) { XCTAssertEqual($0 as? TMDBError,.rateLimited) }
        XCTAssertThrowsError(try TMDBSearch.decode(Data(),status:401,expectedPage:1)) { XCTAssertEqual($0 as? TMDBError,.unauthorized) }
    }
    func testSearchDecodeNamespacedIDsAndUnknownFields() throws {
        let data = Data(#"{"page":1,"total_pages":2,"results":[{"id":42,"media_type":"movie","title":"Film","release_date":"2020-02-02"},{"id":42,"media_type":"tv","name":"","original_name":"原名"},{"id":42,"media_type":"movie","title":"duplicate"},{"id":2,"media_type":"person","name":"Person"},{"id":3,"media_type":"movie","title":"Adult","adult":true}]}"#.utf8)
        let page = try TMDBSearch.decode(data,status:200,expectedPage:1)
        XCTAssertEqual(page.items.map(\.id),["tmdbMovie:42","tmdbTV:42"]); XCTAssertEqual(page.items.last?.title,"原名"); XCTAssertNil(page.items.last?.year); XCTAssertEqual(page.totalPages,2)
        XCTAssertThrowsError(try TMDBSearch.decode(data,status:200,expectedPage:2))
    }
}

extension LibraryTests {
    func testRankingUsesEndpointIdentityAndRejectsMismatchedRows() throws {
        let request = try TMDBSearch.rankingRequest(.tv, page: 2, token: "fixture")
        XCTAssertEqual(request.url?.path, "/3/tv/top_rated")
        XCTAssertFalse(request.url!.absoluteString.contains("fixture"))
        let data = Data(#"{"page":2,"total_pages":7,"results":[{"id":7,"name":"TV"},{"id":9,"title":"Movie","media_type":"movie"},{"id":10,"name":"Adult","adult":true}]}"#.utf8)
        let rows = try TMDBSearch.decode(data,status:200,expectedPage:2,ranking:.tv)
        XCTAssertEqual(rows.items.map(\.id), ["tmdbTV:7"])
        XCTAssertThrowsError(try TMDBSearch.rankingRequest(.movie,page:501,token:"fixture"))
    }

    func testPersonResponseMustMatchCredit() throws {
        let data = Data(#"{"id":17,"name":"Synthetic","biography":null}"#.utf8)
        XCTAssertNil(try FilmPerson.decode(data, expectedID: 17).biography)
        XCTAssertThrowsError(try FilmPerson.decode(data, expectedID: 18))
        XCTAssertThrowsError(try FilmPerson.decode(Data(#"{"id":17,"name":"A","adult":true}"#.utf8), expectedID: 17))
    }
}
