import Foundation
import XCTest
import BookLogSQLite
@testable import BookLogCore

final class SourcePrivacyTests: XCTestCase {
    private func fixture() throws -> ReedenPreview {
        let row = try ReedenBackup.decodeRow(table:"book",payload:Data("{\"id\":\"synthetic\",\"title\":\"Synthetic\",\"update_at\":\"2026-01-01 00:00:00\"}".utf8))
        return ReedenPreview(rows:[row])
    }
    func testHoldSurvivesReopenAndLogRotationAndIsolatesAccounts() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let path=dir.appendingPathComponent("BookLog.sqlite").path,p=try fixture()
        do {
            let s=try ReedenStore(path:path);_ = try await s.apply(p,account:"a");_ = try await s.apply(p,account:"b")
            try await s.recordFailure(account:"a",code:"IMPORT_PRIVACY_UNSUPPORTED")
            for _ in 0..<105 {try await s.recordFailure(account:"a",code:"IMPORT_READ_FAILED")}
            let logs=try await s.diagnostics(account:"a");XCTAssertFalse(logs.contains{$0.code=="IMPORT_PRIVACY_UNSUPPORTED"})
        }
        let s=try ReedenStore(path:path),hold=try await s.sourcePrivacyHold(account:"a"),other=try await s.sourcePrivacyHold(account:"b")
        XCTAssertNotNil(hold);XCTAssertNil(other)
        do{_ = try await s.apply(p,account:"a");XCTFail("hold bypassed")}catch{XCTAssertEqual(error as? ReedenError,.sourceHeld)}
        do{_ = try await s.readingDigest(account:"a");XCTFail("held digest disclosed")}catch{XCTAssertEqual(error as? ReedenError,.sourceHeld)}
        let otherResult=try await s.apply(p,account:"b");XCTAssertEqual(otherResult.duplicate,1)
        let saved=try await s.summary(account:"a");XCTAssertEqual(saved.books,1)
    }
    func testOldAcknowledgementCannotClearNewHold() async throws {
        let s=try ReedenStore(path:":memory:")
        try await s.recordFailure(account:"a",code:"SYNC_PRIVACY_UNSUPPORTED")
        let oldValue=try await s.sourcePrivacyHold(account:"a"),old=try XCTUnwrap(oldValue)
        try await s.recordFailure(account:"a",code:"IMPORT_PRIVACY_UNSUPPORTED")
        let newValue=try await s.sourcePrivacyHold(account:"a"),new=try XCTUnwrap(newValue)
        XCTAssertNotEqual(old,new)
        do{try await s.acknowledgeSourceHold(account:"a",expected:old);XCTFail("old acknowledgement accepted")}catch{XCTAssertEqual(error as? ReedenError,.stalePlan)}
        try await s.acknowledgeSourceHold(account:"a",expected:new)
        let cleared=try await s.sourcePrivacyHold(account:"a");XCTAssertNil(cleared)
        _ = try await s.apply(fixture(),account:"a")
    }
    func testHeldSnapshotPreservesGateAndV7MigrationReinstatesHistoricalHold() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let s=try ReedenStore(path:":memory:");_ = try await s.apply(fixture(),account:"a")
        try await s.recordFailure(account:"a",code:"SYNC_PRIVACY_UNSUPPORTED")
        let snapshot=try await s.exportSnapshot(directory:dir),staged=try await s.stageRecovery(from:snapshot,directory:dir),restored=try ReedenStore(path:staged.path)
        let restoredHold=try await restored.sourcePrivacyHold(account:"a");XCTAssertNotNil(restoredHold)
        var h:OpaquePointer?;XCTAssertEqual(sqlite3_open(snapshot.path,&h),SQLITE_OK);let db=try XCTUnwrap(h)
        let rc=sqlite3_exec(db,"DROP TABLE favorites_v9; DROP TABLE positions_v9; DROP TABLE source_holds_v8; PRAGMA user_version=7;",nil,nil,nil);sqlite3_close(db);XCTAssertEqual(rc,SQLITE_OK)
        let legacy=try await s.stageRecovery(from:snapshot,directory:dir),migrated=try ReedenStore(path:legacy.path)
        let migratedHold=try await migrated.sourcePrivacyHold(account:"a");XCTAssertNotNil(migratedHold)
        let summary=try await migrated.summary(account:"a");XCTAssertEqual(summary.books,1)
    }
    func testHeldRecoveryHidesPreviewAndNewArchivePreservesOriginal() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let location=BookArchiveLocation(original:dir.appendingPathComponent("original.sqlite")),s=try ReedenStore(path:location.original.path)
        _ = try await s.apply(fixture(),account:"a");try await s.recordFailure(account:"a",code:"IMPORT_PRIVACY_UNSUPPORTED")
        let coordinator=ArchiveRecoveryCoordinator(location:location,account:"a"),snapshot=try await s.exportSnapshot(directory:dir)
        let preview=try await coordinator.prepare(from:snapshot,using:s)
        XCTAssertTrue(preview.privacyHeld);XCTAssertNil(preview.sourceBooks);XCTAssertNil(preview.notes);XCTAssertNil(preview.personalWorks)
        await coordinator.cancel()
        let newID=try await coordinator.createEmptyArchive(),new=try ReedenStore(path:location.activeURL().path)
        XCTAssertEqual(try location.activeID(),newID);let empty=try await new.summary(account:"a"),noHold=try await new.sourcePrivacyHold(account:"a")
        XCTAssertEqual(empty.books,0);XCTAssertNil(noHold)
        try await coordinator.switchTo("original");let old=try ReedenStore(path:location.activeURL().path),hold=try await old.sourcePrivacyHold(account:"a"),preserved=try await old.summary(account:"a")
        XCTAssertNotNil(hold);XCTAssertEqual(preserved.books,1)
    }

}
