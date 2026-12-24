import XCTest
@testable import BookLogCore
final class ReadingStoreTests: XCTestCase {
    func row(_ seconds: Int = 3600, _ rev: Int = 1, account: String = "synthetic-a", book: String = "b1", day: String = "2026-12-24", zone: String = "Asia/Tokyo") -> DailySnapshot { .init(account:account,bookID:book,title:"Test novel",day:day,timeZone:zone,seconds:seconds,revision:rev) }
    func testDuplicateTenTimes() async throws {
        let s = try ReadingStore(path:":memory:"); let b = SnapshotBatch(records:[row()]); let first = try await s.importBatch(b); XCTAssertEqual(first,[.inserted])
        for _ in 0..<10 { let r = try await s.importBatch(b); XCTAssertEqual(r,[.duplicate]) }
        let total = try await s.totalSeconds(account:"synthetic-a",day:"2026-12-24",timeZone:"Asia/Tokyo"); XCTAssertEqual(total,3600)
        let n = try await s.rawCount(); XCTAssertEqual(n,1)
    }
    func testNewRevisionReplacesAndCanCorrectDownward() async throws {
        let s = try ReadingStore(path:":memory:"); _ = try await s.importBatch(.init(records:[row()])); let r = try await s.importBatch(.init(records:[row(5400,2),row(1200,3)])); XCTAssertEqual(r,[.updated,.updated]); let total = try await s.totalSeconds(account:"synthetic-a",day:"2026-12-24",timeZone:"Asia/Tokyo"); XCTAssertEqual(total,1200)
    }
    func testStaleAndConflictingRetained() async throws {
        let s = try ReadingStore(path:":memory:"); _ = try await s.importBatch(.init(records:[row(5400,2)])); let r = try await s.importBatch(.init(records:[row(3600,1),row(6000,2)])); XCTAssertEqual(r,[.stale,.conflict]); let total = try await s.totalSeconds(account:"synthetic-a",day:"2026-12-24",timeZone:"Asia/Tokyo"); XCTAssertEqual(total,5400); let n = try await s.rawCount(); XCTAssertEqual(n,3)
    }
    func testAtomicRollback() async throws {
        let s = try ReadingStore(path:":memory:"); do { _ = try await s.importBatch(.init(records:[row(),row(-1,2)])); XCTFail("expected validation") } catch {} ; let n = try await s.rawCount(); XCTAssertEqual(n,0); let t = try await s.totalSeconds(account:"synthetic-a",day:"2026-12-24",timeZone:"Asia/Tokyo"); XCTAssertNil(t)
    }
    func testAccountZoneAndBookIsolation() async throws {
        let s = try ReadingStore(path:":memory:"); _ = try await s.importBatch(.init(records:[row(),row(600,1,book:"b2"),row(900,1,account:"other"),row(300,1,zone:"UTC")])); let a = try await s.totalSeconds(account:"synthetic-a",day:"2026-12-24",timeZone:"Asia/Tokyo"); XCTAssertEqual(a,4200); let b = try await s.totalSeconds(account:"other",day:"2026-12-24",timeZone:"Asia/Tokyo"); XCTAssertEqual(b,900); let c = try await s.totalSeconds(account:"synthetic-a",day:"2026-12-24",timeZone:"UTC"); XCTAssertEqual(c,300)
    }
    func testUnknownNotZero() async throws {
        let s = try ReadingStore(path:":memory:"); let a = try await s.totalSeconds(account:"synthetic-a",day:"2026-12-24",timeZone:"Asia/Tokyo"); XCTAssertNil(a); _ = try await s.importBatch(.init(records:[row(0)])); let b = try await s.totalSeconds(account:"synthetic-a",day:"2026-12-24",timeZone:"Asia/Tokyo"); XCTAssertEqual(b,0)
    }
    func testPersistence() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString); try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true); defer { try? FileManager.default.removeItem(at:dir) }; let path = dir.appendingPathComponent("booklog.sqlite").path
        do { let s = try ReadingStore(path:path); _ = try await s.importBatch(.init(records:[row()])) }; let reopened = try ReadingStore(path:path); let a = try await reopened.totalSeconds(account:"synthetic-a",day:"2026-12-24",timeZone:"Asia/Tokyo"); XCTAssertEqual(a,3600)
    }
    func testRejectInvalidDateAndForeignFormat() async throws {
        let s = try ReadingStore(path:":memory:"); do { _ = try await s.importBatch(.init(records:[row(day:"2026-02-30")])); XCTFail("date") } catch {}; do { _ = try await s.importJSON(Data("{\"format\":\"unknown\",\"records\":[]}".utf8)); XCTFail("format") } catch {}; let n = try await s.rawCount(); XCTAssertEqual(n,0)
    }
    func testJSONRoundtrip() async throws {
        let s = try ReadingStore(path:":memory:"); let data = try JSONEncoder().encode(SnapshotBatch(records:[row()])); let r = try await s.importJSON(data); XCTAssertEqual(r,[.inserted])
    }
}
