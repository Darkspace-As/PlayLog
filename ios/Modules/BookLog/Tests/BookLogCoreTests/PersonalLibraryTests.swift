import XCTest
@testable import BookLogCore
import BookLogSQLite

final class PersonalLibraryTests:XCTestCase {
    func testWorkEditionRoundHistoryAndIndependentTotals() async throws {
        let s=try ReedenStore(path:":memory:")
        let work=try await s.createWork(account:"a",title:"Synthetic work",author:"Author")
        let other=try await s.createWork(account:"a",title:"Synthetic work",author:"Different author")
        XCTAssertNotEqual(work.id,other.id)
        let e=try await s.createEdition(account:"a",workID:work.id,label:"Edition 1",format:"EPUB",isbn:"9780000000002")
        _ = try await s.createEdition(account:"a",workID:work.id,label:"Edition 2",format:"TXT")
        let editions=try await s.editions(account:"a",workID:work.id);XCTAssertEqual(editions.count,2)
        let r=try await s.startRound(account:"a",editionID:e.id,day:"2026-01-01")
        let entry=ManualReadingEntry(id:"synthetic-entry",runID:r.id,day:"2026-01-02",zone:"Asia/Tokyo",seconds:1800,words:1200,progress:2500)
        let first=try await s.addManualEntry(account:"a",entry:entry),repeatResult=try await s.addManualEntry(account:"a",entry:entry);XCTAssertTrue(first);XCTAssertFalse(repeatResult)
        try await s.closeRound(account:"a",runID:r.id,day:"2026-01-03",state:.finished)
        let reread=try await s.startRound(account:"a",editionID:e.id,day:"2026-02-01")
        XCTAssertEqual(reread.number,2);XCTAssertEqual(reread.seconds,0)
        let rounds=try await s.rounds(account:"a",editionID:e.id),summary=try await s.summary(account:"a"),manual=try await s.manualSeconds(account:"a"),entries=try await s.manualEntries(account:"a",runID:r.id)
        XCTAssertEqual(rounds.map(\.number),[2,1]);XCTAssertEqual(rounds.last?.state,.finished);XCTAssertEqual(rounds.last?.seconds,1800);XCTAssertEqual(entries,[entry]);XCTAssertNil(summary.seconds);XCTAssertEqual(manual,1800)
    }
    func testInvalidAndCrossAccountEntriesRejected() async throws {
        let s=try ReedenStore(path:":memory:"),w=try await s.createWork(account:"a",title:"Synthetic"),e=try await s.createEdition(account:"a",workID:w.id,label:"E"),r=try await s.startRound(account:"a",editionID:e.id,day:"2026-01-01")
        do{_ = try await s.startRound(account:"a",editionID:e.id,day:"2026-01-02");XCTFail()}catch{XCTAssertEqual(error as? PersonalLibraryError,.activeRound)}
        let a=ManualReadingEntry(id:"1",runID:r.id,day:"2026-01-01",zone:"Asia/Tokyo",seconds:40000)
        _ = try await s.addManualEntry(account:"a",entry:a)
        do{_ = try await s.addManualEntry(account:"b",entry:a);XCTFail()}catch{XCTAssertEqual(error as? PersonalLibraryError,.missing)}
        do{_ = try await s.addManualEntry(account:"a",entry:.init(id:"1",runID:r.id,day:a.day,zone:a.zone,seconds:300));XCTFail()}catch{XCTAssertEqual(error as? PersonalLibraryError,.duplicateConflict)}
        do{_ = try await s.addManualEntry(account:"a",entry:.init(runID:r.id,day:a.day,zone:a.zone,seconds:50000));XCTFail()}catch{XCTAssertEqual(error as? PersonalLibraryError,.overlappingDay)}
        do{_ = try await s.addManualEntry(account:"a",entry:.init(runID:r.id,day:"2026-02-30",zone:a.zone,seconds:1));XCTFail()}catch{XCTAssertEqual(error as? PersonalLibraryError,.invalid)}
        try await s.closeRound(account:"a",runID:r.id,day:"2026-01-01",state:.abandoned)
        do{_ = try await s.addManualEntry(account:"a",entry:.init(runID:r.id,day:a.day,zone:a.zone,seconds:1));XCTFail()}catch{XCTAssertEqual(error as? PersonalLibraryError,.closedRound)}
        let other=try await s.works(account:"b");XCTAssertTrue(other.isEmpty)
    }
    func testV5SnapshotPersistsManualAndVersions() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let s=try ReedenStore(path:dir.appendingPathComponent("live.sqlite").path),w=try await s.createWork(account:"a",title:"Synthetic"),e=try await s.createEdition(account:"a",workID:w.id,label:"E"),r=try await s.startRound(account:"a",editionID:e.id,day:"2026-01-01")
        _ = try await s.addManualEntry(account:"a",entry:.init(runID:r.id,day:"2026-01-01",zone:"UTC",seconds:720))
        let snap=try await s.exportSnapshot(directory:dir),staged=try await s.stageRecovery(from:snap,directory:dir),restored=try ReedenStore(path:staged.path)
        let history=try await restored.rounds(account:"a",editionID:e.id),manual=try await restored.manualSeconds(account:"a");XCTAssertEqual(history.first?.seconds,720);XCTAssertEqual(manual,720)
        let year=try await restored.annualReview(account:"a",year:2026);XCTAssertEqual(year.manualSeconds,720);XCTAssertNil(year.statistics.seconds);XCTAssertNil(year.wordsPerMinute);XCTAssertEqual(year.months.count,12);XCTAssertNil(year.months.first?.seconds)
    }
}

extension PersonalLibraryTests {
    func testRecoveryActivationKeepsOriginalAndRejectsWrongPreview() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let originalURL=dir.appendingPathComponent("original.sqlite"),original=try ReedenStore(path:originalURL.path)
        _ = try await original.createWork(account:"a",title:"Original synthetic")
        let other=try ReedenStore(path:":memory:");_ = try await other.createWork(account:"a",title:"Recovered synthetic")
        let backup=try await other.exportSnapshot(directory:dir),location=BookArchiveLocation(original:originalURL),coordinator=ArchiveRecoveryCoordinator(location:location,account:"a")
        let preview=try await coordinator.prepare(from:backup,using:original);XCTAssertEqual(preview.personalWorks,1);XCTAssertEqual(try location.activeID(),"original")
        do{_ = try await coordinator.activate(previewID:UUID(),using:original);XCTFail()}catch{XCTAssertEqual(error as? ArchiveRecoveryError,.invalidSelection)}
        let chosen=try await coordinator.activate(previewID:preview.id,using:original);XCTAssertEqual(try location.activeID(),chosen);XCTAssertEqual(try location.choices().count,2)
        let selected=try ReedenStore(path:location.activeURL().path),items=try await selected.works(account:"a"),unchanged=try await original.works(account:"a")
        XCTAssertEqual(items.first?.title,"Recovered synthetic");XCTAssertEqual(unchanged.first?.title,"Original synthetic")
        try await coordinator.switchTo("original");XCTAssertEqual(try location.activeURL(),originalURL)
        try await coordinator.switchTo(chosen);XCTAssertEqual(try location.activeID(),chosen)
        do{try await coordinator.switchTo("../original.sqlite");XCTFail()}catch{XCTAssertEqual(error as? ArchiveRecoveryError,.invalidSelection)}
    }
    func testRecoveryAcceptsV4AndRejectsBrokenForeignKey() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let s=try ReedenStore(path:":memory:"),w=try await s.createWork(account:"a",title:"Synthetic"),e=try await s.createEdition(account:"a",workID:w.id,label:"E")
        let v4=try await s.exportSnapshot(directory:dir);var db:OpaquePointer?;XCTAssertEqual(sqlite3_open(v4.path,&db),SQLITE_OK);guard let db else{return};XCTAssertEqual(sqlite3_exec(db,"DROP TABLE favorites_v9; DROP TABLE positions_v9; DROP TABLE source_holds_v8; DROP TABLE smart_shelves_v7; DROP TABLE personal_notes_v6; DROP TABLE conflict_decisions_v6; DROP TABLE covers_v5; DROP TABLE manual_entries_v5; DROP TABLE runs_v5; DROP TABLE editions_v5; DROP TABLE works_v5; PRAGMA user_version=4;",nil,nil,nil),SQLITE_OK);sqlite3_close(db)
        let staged=try await s.stageRecovery(from:v4,directory:dir),migrated=try ReedenStore(path:staged.path),empty=try await migrated.works(account:"a");XCTAssertTrue(empty.isEmpty)
        let broken=try await s.exportSnapshot(directory:dir);var b:OpaquePointer?;XCTAssertEqual(sqlite3_open(broken.path,&b),SQLITE_OK);guard let b else{return};XCTAssertEqual(sqlite3_exec(b,"PRAGMA foreign_keys=OFF; UPDATE editions_v5 SET work_id='missing';",nil,nil,nil),SQLITE_OK);sqlite3_close(b)
        do{_ = try await s.stageRecovery(from:broken,directory:dir);XCTFail()}catch{}
        let editions=try await s.editions(account:"a",workID:w.id);XCTAssertEqual(editions.first?.id,e.id)
    }
}

extension PersonalLibraryTests {
    func testCoverBytesAreBoundedScopedAndIncludedInSnapshot() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let s=try ReedenStore(path:":memory:"),w=try await s.createWork(account:"a",title:"Synthetic cover")
        // Structural byte fixture only; actual JPEG decode belongs to Apple ImageIO tests.
        let jpeg=Data([0xff,0xd8,1,2,3,0xff,0xd9]);try await s.setCover(account:"a",workID:w.id,jpeg:jpeg)
        do{try await s.setCover(account:"a",workID:w.id,jpeg:Data([1,2,3,4]));XCTFail()}catch{XCTAssertEqual(error as? PersonalLibraryError,.invalid)}
        do{try await s.setCover(account:"b",workID:w.id,jpeg:jpeg);XCTFail()}catch{XCTAssertEqual(error as? PersonalLibraryError,.missing)}
        let snapshot=try await s.exportSnapshot(directory:dir),staged=try await s.stageRecovery(from:snapshot,directory:dir),r=try ReedenStore(path:staged.path)
        let saved=try await r.cover(account:"a",workID:w.id),other=try await r.cover(account:"b",workID:w.id);XCTAssertEqual(saved,jpeg);XCTAssertNil(other)
        try await r.removeCover(account:"a",workID:w.id);let removed=try await r.cover(account:"a",workID:w.id);XCTAssertNil(removed)
    }
}

extension PersonalLibraryTests {
    func testAnnualReportUsesPairedWordTimeAndDeduplicatesTagLinks() async throws {
        let s=try ReedenStore(path:":memory:")
        func row(_ kind:String,_ id:String,_ book:String?=nil,_ day:String?=nil,_ seconds:Int?=nil,_ words:Int?=nil,_ payload:String="{}",_ title:String?=nil)->SourceRow {SourceRow(table:kind,id:id,revision:"2026-01-01 10:00:00",payload:payload,bookID:book,day:day,hour:nil,seconds:seconds,words:words,title:title,author:title.map{_ in "Synthetic author"},progress:nil,finish:nil)}
        let p=ReedenPreview(rows:[row("book","b",nil,nil,nil,nil,"{}","Synthetic"),row("read_record","d1","b","2026-01-01",600,300),row("read_record","d2","b","2026-02-01",600,nil),row("book_tag","t1",nil,nil,nil,nil,"{\"name\":\"Tag A\"}"),row("book_tag","t2",nil,nil,nil,nil,"{\"name\":\"Tag B\"}"),row("book_tag_relation","r1","b",nil,nil,nil,"{\"tag_id\":\"t1\"}"),row("book_tag_relation","r2","b",nil,nil,nil,"{\"tag_id\":\"t1\"}"),row("book_tag_relation","r3","b",nil,nil,nil,"{\"tag_id\":\"t2\"}")]);_ = try await s.apply(p,account:"a")
        let r=try await s.annualReview(account:"a",year:2026);XCTAssertEqual(r.statistics.seconds,1200);XCTAssertEqual(r.pairedSeconds,600);XCTAssertEqual(r.wordsPerMinute,30);XCTAssertEqual(r.tags.map(\.seconds),[1200,1200]);XCTAssertEqual(r.months[1].seconds,600);XCTAssertNil(r.months[2].seconds)
    }
}
