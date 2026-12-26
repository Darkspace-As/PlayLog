import XCTest
@testable import FilmLogCore
final class PersonalArchiveTests: XCTestCase {
    func testValidation() throws {
        let id = UUID()
        var archive = PersonalArchive()
        archive.notes[id] = PersonalNote(rating:8,review:"Fixture",tags:["Sci-fi"])
        archive.collections = [FilmCollection(name:"Favorites",works:[id])]
        try archive.validate(works:[id])
        XCTAssertEqual(archive.tagCounts,["Sci-fi":1])
        XCTAssertThrowsError(try archive.validate(works:[]))
        archive.notes[id]?.rating = 11
        XCTAssertThrowsError(try archive.validate(works:[id]))
    }
    func testPersistenceAndRevisionConflict() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:dir) }
        let url = dir.appendingPathComponent("film.sqlite"), profile = UUID()
        let store = try FilmStore(url:url)
        let entry = try await store.save(item:CatalogItem.manual(title:"Fixture",kind:.movie),status:.completed,profile:profile)
        var archive = try await store.personalArchive(profile:profile)
        let old = archive.revision
        archive.notes[entry.id] = PersonalNote(rating:9,tags:["Drama"])
        try await store.savePersonalArchive(archive,profile:profile,expectedRevision:old)
        let reopened = try FilmStore(url:url)
        let result = try await reopened.personalArchive(profile:profile)
        XCTAssertEqual(result.notes,archive.notes)
        XCTAssertNotEqual(result.revision,old)
        let other = try await reopened.personalArchive(profile:UUID())
        XCTAssertTrue(other.notes.isEmpty)
        do { try await reopened.savePersonalArchive(archive,profile:profile,expectedRevision:old); XCTFail("stale revision") } catch FilmError.conflict {}
    }
}
