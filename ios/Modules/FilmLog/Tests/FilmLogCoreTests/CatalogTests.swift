import XCTest
@testable import FilmLogCore
final class CatalogTests: XCTestCase {
    func testProgressDoesNotCountSpecialsDuplicatesOrOtherSeasons() throws {
        let s = UUID(), other = UUID()
        let a = try Episode(season:s,number:1), b = try Episode(season:s,number:2)
        let special = try Episode(season:s,number:1,isSpecial:true), unrelated = try Episode(season:other,number:1)
        let result = EpisodeProgress(episodes:[b,a,a,special,unrelated],completedIDs:[a.id,special.id,unrelated.id],season:s)
        XCTAssertEqual(result.total,2); XCTAssertEqual(result.completed,1); XCTAssertEqual(result.next,b.id)
    }
    func testInvalidNumbersAndEmptySeason() throws {
        XCTAssertThrowsError(try Episode(season:UUID(),number:-1))
        XCTAssertThrowsError(try Season(work:UUID(),number:-1))
        let result = EpisodeProgress(episodes:[],completedIDs:[],season:UUID())
        XCTAssertEqual(result.total,0); XCTAssertNil(result.next)
    }
}
