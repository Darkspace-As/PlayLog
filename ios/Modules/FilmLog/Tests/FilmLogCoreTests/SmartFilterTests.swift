import XCTest
@testable import FilmLogCore
final class SmartFilterTests: XCTestCase {
    func testCombinedFiltersAndUnknownRating() throws {
        let p = UUID(), other = UUID(), now = Date()
        let a = LibraryEntry(id:UUID(),profile:p,item:try .manual(title:"A",kind:.movie),status:.completed,addedAt:now,updatedAt:now)
        let b = LibraryEntry(id:UUID(),profile:p,item:try .manual(title:"B",kind:.movie),status:.completed,addedAt:now,updatedAt:now)
        let c = LibraryEntry(id:UUID(),profile:other,item:try .manual(title:"C",kind:.movie),status:.completed,addedAt:now,updatedAt:now)
        var archive = PersonalArchive()
        archive.notes[a.id] = PersonalNote(rating:9,tags:["Drama"])
        archive.notes[c.id] = PersonalNote(rating:10,tags:["Drama"])
        XCTAssertEqual(SmartFilmFilter(kind:.movie,status:.completed,minimumRating:8,tag:"Drama").results(entries:[a,b,c],archive:archive,profile:p),[a])
        XCTAssertEqual(SmartFilmFilter().results(entries:[a,b,c],archive:archive,profile:p),[a,b])
    }
}

extension SmartFilterTests {
    func testLibraryFiltersOriginalTitlesAndKeepsUnratedLast() throws {
        let p = UUID(), now = Date()
        func make(_ id: String, _ profile: UUID) throws -> LibraryEntry {
            LibraryEntry(id: UUID(), profile: profile, item: try CatalogItem(source: .tmdbTV, externalID: id,
                         title: "Fixture", originalTitle: "Original", kind: .anime), status: .watching, addedAt: now, updatedAt: now)
        }
        let a = try make("1", p), b = try make("2", p), c = try make("3", UUID())
        var archive = PersonalArchive()
        archive.notes[b.id] = PersonalNote(rating: 9)
        let result = LibraryOrder.rating.shelf([a,b,c], profile: p, archive: archive, status: .watching, kind: .anime, query: "  original ")
        XCTAssertEqual(result, [b,a])
        XCTAssertTrue(LibraryOrder.title.shelf([a], profile: p, archive: archive, status: .watching, kind: .movie, query: "").isEmpty)
    }
}
