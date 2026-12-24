import Foundation
import XCTest
@testable import BookLogCore
import BookLogSQLite

final class RecordEditingTests:XCTestCase {
    func testClosedRoundCorrectionStaleAndDeletion() async throws {
        let s=try ReedenStore(path:":memory:"),w=try await s.createWork(account:"a",title:"Synthetic"),e=try await s.createEdition(account:"a",workID:w.id,label:"EPUB"),r=try await s.startRound(account:"a",editionID:e.id,day:"2026-01-01")
        let original=ManualReadingEntry(id:"entry",runID:r.id,day:"2026-01-02",zone:"UTC",seconds:3600,words:1000,progress:2000)
        _ = try await s.addManualEntry(account:"a",entry:original);try await s.closeRound(account:"a",runID:r.id,day:"2026-01-03",state:.finished)
        let corrected=ManualReadingEntry(id:original.id,runID:r.id,day:"2026-01-03",zone:"UTC",seconds:1800,words:900,progress:3000)
        try await s.editManualEntry(account:"a",expected:original,replacement:corrected)
        do{try await s.deleteManualEntry(account:"a",expected:original);XCTFail("stale") }catch{XCTAssertEqual(error as? RecordEditError,.stale)}
        do{try await s.editManualEntry(account:"a",expected:corrected,replacement:.init(id:original.id,runID:r.id,day:"2026-01-04",zone:"UTC",seconds:1));XCTFail("out of round") }catch{XCTAssertEqual(error as? RecordEditError,.invalid)}
        do{try await s.deleteManualEntry(account:"other",expected:corrected);XCTFail("other account") }catch{XCTAssertEqual(error as? RecordEditError,.missing)}
        let entries=try await s.manualEntries(account:"a",runID:r.id);XCTAssertEqual(entries,[corrected])
        try await s.deleteManualEntry(account:"a",expected:corrected)
        let rounds=try await s.rounds(account:"a",editionID:e.id);XCTAssertEqual(rounds.first?.seconds,0);XCTAssertEqual(rounds.first?.state,.finished)
        let summary=try await s.summary(account:"a");XCTAssertNil(summary.seconds)
    }
    func testCorrectionDailyLimitExcludesOwnDuration() async throws {
        let s=try ReedenStore(path:":memory:"),w=try await s.createWork(account:"a",title:"Synthetic"),e=try await s.createEdition(account:"a",workID:w.id,label:"TXT"),r=try await s.startRound(account:"a",editionID:e.id,day:"2026-01-01")
        let a=ManualReadingEntry(id:"a",runID:r.id,day:"2026-01-01",zone:"UTC",seconds:40000),b=ManualReadingEntry(id:"b",runID:r.id,day:a.day,zone:a.zone,seconds:40000)
        _=try await s.addManualEntry(account:"a",entry:a);_=try await s.addManualEntry(account:"a",entry:b)
        let good=ManualReadingEntry(id:"a",runID:r.id,day:a.day,zone:a.zone,seconds:46400);try await s.editManualEntry(account:"a",expected:a,replacement:good)
        do{try await s.editManualEntry(account:"a",expected:good,replacement:.init(id:"a",runID:r.id,day:a.day,zone:a.zone,seconds:46401));XCTFail("limit") }catch{XCTAssertEqual(error as? RecordEditError,.dayLimit)}
        let total=try await s.manualSeconds(account:"a");XCTAssertEqual(total,86400)
    }
    func testEditLocalWorkEditionAndRejectSourceOwned() async throws {
        let s=try ReedenStore(path:":memory:"),w=try await s.createWork(account:"a",title:"Original"),e=try await s.createEdition(account:"a",workID:w.id,label:"E")
        try await s.editWork(account:"a",expected:w,title:"Updated",author:"Synthetic")
        try await s.editEdition(account:"a",expected:e,label:"Edition 2",format:"EPUB",isbn:nil,publisher:nil)
        do{try await s.editWork(account:"a",expected:w,title:"Stale",author:nil);XCTFail()}catch{XCTAssertEqual(error as? RecordEditError,.stale)}
        let updated=try await s.workByID(account:"a",id:w.id),editions=try await s.editions(account:"a",workID:w.id);XCTAssertEqual(updated?.title,"Updated");XCTAssertEqual(editions.first?.label,"Edition 2")
        let row=SourceRow(table:"book",id:"s",revision:"2026-01-01 00:00:00",payload:"{}",bookID:nil,day:nil,hour:nil,seconds:nil,words:nil,title:"Source",author:nil,progress:nil,finish:nil)
        _=try await s.apply(ReedenPreview(rows:[row]),account:"a");let source=try await s.workForSource(account:"a",sourceBookID:"s");let owned=try XCTUnwrap(source)
        do{try await s.editWork(account:"a",expected:owned,title:"Overwrite",author:nil);XCTFail()}catch{XCTAssertEqual(error as? RecordEditError,.sourceOwned)}
    }
}

extension RecordEditingTests {
    func testPersonalNotesSearchEditDeleteAndRecovery() async throws {
        let s=try ReedenStore(path:":memory:"),w=try await s.createWork(account:"a",title:"Synthetic"),note=try await s.createPersonalNote(account:"a",workID:w.id,kind:.quote,title:"Synthetic quote",body:"中文测试")
        let found=try await s.personalNotes(account:"a",query:"中文"),other=try await s.personalNotes(account:"b"),source=try await s.notes(account:"a");XCTAssertEqual(found,[note]);XCTAssertTrue(other.isEmpty);XCTAssertTrue(source.isEmpty)
        try await s.updatePersonalNote(account:"a",expected:note,kind:.review,title:"Edited",body:"Updated")
        do{try await s.deletePersonalNote(account:"a",expected:note);XCTFail()}catch{XCTAssertEqual(error as? RecordEditError,.stale)}
        let read=try await s.personalNote(account:"a",id:note.id),updated=try XCTUnwrap(read);XCTAssertEqual(updated.revision,2);XCTAssertEqual(updated.kind,.review)
        do{_ = try await s.createPersonalNote(account:"b",workID:w.id,kind:.note,title:"Cross account",body:"Not allowed");XCTFail()}catch{XCTAssertEqual(error as? RecordEditError,.missing)}
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let snapshot=try await s.exportSnapshot(directory:dir),staged=try await s.stageRecovery(from:snapshot,directory:dir),restored=try ReedenStore(path:staged.path),restoredNote=try await restored.personalNote(account:"a",id:note.id);XCTAssertEqual(restoredNote,updated)
        try await restored.deletePersonalNote(account:"a",expected:updated);let none=try await restored.personalNote(account:"a",id:note.id);XCTAssertNil(none)
    }
}

extension RecordEditingTests {
    func testV5SnapshotUpgradePreservesHistory() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let s=try ReedenStore(path:":memory:"),w=try await s.createWork(account:"a",title:"Synthetic"),e=try await s.createEdition(account:"a",workID:w.id,label:"EPUB"),r=try await s.startRound(account:"a",editionID:e.id,day:"2026-01-01")
        _=try await s.addManualEntry(account:"a",entry:.init(runID:r.id,day:"2026-01-02",zone:"UTC",seconds:1200));let snapshot=try await s.exportSnapshot(directory:dir)
        var db:OpaquePointer?;XCTAssertEqual(sqlite3_open(snapshot.path,&db),SQLITE_OK);guard let db else{return};let result=sqlite3_exec(db,"DROP TABLE favorites_v9; DROP TABLE positions_v9; DROP TABLE source_holds_v8; DROP TABLE smart_shelves_v7; DROP TABLE personal_notes_v6; DROP TABLE conflict_decisions_v6; PRAGMA user_version=5;",nil,nil,nil);sqlite3_close(db);XCTAssertEqual(result,SQLITE_OK)
        let staged=try await s.stageRecovery(from:snapshot,directory:dir),restored=try ReedenStore(path:staged.path),history=try await restored.manualSeconds(account:"a");XCTAssertEqual(history,1200)
        let n=try await restored.createPersonalNote(account:"a",workID:w.id,kind:.note,title:"After migration",body:"Synthetic");XCTAssertEqual(n.revision,1)
    }
    func testCancelledImportDoesNotCommit() async throws {
        let s=try ReedenStore(path:":memory:")
        let row=SourceRow(table:"book",id:"s",revision:"2026-01-01 00:00:00",payload:"{}",bookID:nil,day:nil,hour:nil,seconds:nil,words:nil,title:"Synthetic",author:nil,progress:nil,finish:nil)
        let t=Task { () throws -> ReedenImportResult in
            withUnsafeCurrentTask{$0?.cancel()}
            return try await s.apply(ReedenPreview(rows:[row]),account:"a")
        }
        do{_=try await t.value;XCTFail()}catch{XCTAssertTrue(error is CancellationError)}
        let summary=try await s.summary(account:"a");XCTAssertEqual(summary.books,0)
    }
}
