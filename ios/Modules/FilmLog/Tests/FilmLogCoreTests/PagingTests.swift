import XCTest
@testable import FilmLogCore

final class PagingTests: XCTestCase {
    private let source = Source(.jellyfin, connection: UUID(), profile: UUID())

    private func page(_ id: String, _ tmdb: Int, offset: Int, total: Int? = nil) -> Data {
        let count = total.map { ",\"TotalRecordCount\":\($0)" } ?? ""
        return Data("""
        {"Items":[{"Id":"\(id)","Type":"Movie","ProviderIds":{"Tmdb":"\(tmdb)"},"UserData":{"Played":true}}],"StartIndex":\(offset)\(count)}
        """.utf8)
    }

    func testShortPageUnknownTotalAndUnmatchedOffsets() async throws {
        var offsets = [Int]()
        let batch = try await ServerSnapshotReader.readBatch(source: source, start: 7, pageLimit: 3) { offset in
            offsets.append(offset)
            return self.page(String(offset), offset, offset: offset)
        }
        let target = Target(work: UUID())
        let preview = try batch.preview(movies: [8:target], episodes: [:])
        XCTAssertEqual(offsets, [7,8,9])
        XCTAssertEqual(batch.pageCount, 3)
        XCTAssertEqual(batch.nextStart, 10)
        XCTAssertNil(batch.total)
        XCTAssertEqual(preview.unmatched, 2)
        XCTAssertEqual(preview.received, 3)
        XCTAssertEqual(preview.snapshots.map(\.source), [source])
        let tail = try await ServerSnapshotReader.readBatch(source: source, start: 10, pageLimit: 3) { _ in
            Data(#"{"Items":[]}"#.utf8)
        }
        XCTAssertNil(tail.nextStart)
        XCTAssertNil(tail.total)
    }

    func testInconsistentPagesRejectWholeSelection() async throws {
        let first = page("a", 1, offset: 0, total: 3)
        for bad in [page("a", 1, offset: 1, total: 3), page("b", 2, offset: 0, total: 3),
                    page("b", 2, offset: 1, total: 4), Data(#"{"Items":[],"TotalRecordCount":3}"#.utf8)] {
            do {
                _ = try await ServerSnapshotReader.readBatch(source: source, start: 0, pageLimit: 2) { offset in
                    offset == 0 ? first : bad
                }
                XCTFail("must reject duplicate, wrong offset, changed total or gap")
            } catch FilmError.conflict {}
        }
        for count in [0, 11] {
            do {
                _ = try await ServerSnapshotReader.readBatch(source: source, start: 0, pageLimit: count) { _ in
                    XCTFail("must not issue request"); return first
                }
                XCTFail("illegal page count")
            } catch FilmError.invalid {}
        }
    }

    func testRetryAndAtomicCommitAcrossPages() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let db = try FilmStore(url: file)
        for id in ["1", "2"] {
            try await db.save(item: CatalogItem(source:.tmdbMovie, externalID:id, title:"Fixture",kind:.movie),
                              status:.watching,profile:source.profile)
        }
        let first = page("a", 1, offset: 0, total: 2)
        let second = page("b", 2, offset: 1, total: 2)
        do {
            _ = try await ServerSnapshotReader.readBatch(source: source, start: 0, pageLimit: 4) { offset in
                guard offset == 0 else { throw SyncReadError.rateLimited }
                return first
            }
            XCTFail("no incomplete preview")
        } catch SyncReadError.rateLimited {}
        let batch = try await ServerSnapshotReader.readBatch(source: source, start: 0, pageLimit: 4) { offset in
            offset == 0 ? first : second
        }
        XCTAssertEqual(batch.pageCount, 2)
        XCTAssertNil(batch.nextStart)
        let preview = try await db.previewServerSnapshots(batch)
        let empty = try await db.serverSnapshots(source: source)
        XCTAssertTrue(empty.isEmpty)
        do {
            _ = try await db.saveServerSnapshots(batch, expected: Array(preview.snapshots.prefix(1)))
            XCTFail("unconfirmed second page")
        } catch FilmError.conflict {}
        // Make the second page conflict after the first insert. Neither insert
        // may survive rollback. The pre-existing different mapping must remain.
        _ = try await db.saveServerSnapshots(page("b", 1, offset: 0), source:source, capturedAt:Date(timeIntervalSince1970: 1))
        do {
            _ = try await db.saveServerSnapshots(batch, expected: preview.snapshots)
            XCTFail("source identity moved to different work")
        } catch FilmError.conflict {}
        let rows = try await db.serverSnapshots(source: source)
        XCTAssertEqual(rows.map(\.externalItemID), ["b"])
        let other = Source(.emby, connection: UUID(), profile: source.profile)
        let emby = try await ServerSnapshotReader.readBatch(source: other, start: 0, pageLimit: 2) { offset in
            offset == 0 ? first : second
        }
        let matches = try await db.previewServerSnapshots(emby)
        _ = try await db.saveServerSnapshots(emby, expected: matches.snapshots)
        _ = try await db.saveServerSnapshots(emby, expected: matches.snapshots)
        let saved = try await db.serverSnapshots(source: other)
        XCTAssertEqual(Set(saved), Set(matches.snapshots))
        let events = try await db.events(profile: source.profile)
        XCTAssertTrue(events.isEmpty)
    }
}

extension PagingTests {
    func testCancellationAndAbsentPlayStateCannotCommitPartialData() async throws {
        let missing = Data(#"{"Items":[{"Id":"a","Type":"Movie","ProviderIds":{"Tmdb":"1"},"UserData":{}}]}"#.utf8)
        let batch = try await ServerSnapshotReader.readBatch(source: source, start: 0, pageLimit: 1) { _ in missing }
        let preview = try batch.preview(movies: [1:Target(work: UUID())], episodes: [:])
        XCTAssertEqual(preview.unmatched, 1)
        XCTAssertTrue(preview.snapshots.isEmpty)
        let active = source
        let operation = Task {
            try await ServerSnapshotReader.readBatch(source: active, start: 0, pageLimit: 2) { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return missing
            }
        }
        do { _ = try await operation.value; XCTFail("cancelled selection") }
        catch is CancellationError {}
    }
}
