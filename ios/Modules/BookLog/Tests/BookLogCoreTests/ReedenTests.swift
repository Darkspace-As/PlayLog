import XCTest
import Foundation
import CZlib
import BookLogSQLite
@testable import BookLogCore

final class ReedenTests:XCTestCase {
    // Deterministic ZIP32 stored-entry fixtures with no real user data.
    private func zip(_ files:[(String,Data)]) -> Data {
        var local=Data(), central=Data()
        func put(_ n:Int,_ bytes:Int,_ d:inout Data){for i in 0..<bytes {d.append(UInt8(truncatingIfNeeded:n>>(8*i)))}}
        for (name,data) in files {
            let path=Data(name.utf8), off=local.count, crc=Int(data.withUnsafeBytes{(p:UnsafeRawBufferPointer) in crc32(0,p.bindMemory(to:UInt8.self).baseAddress,UInt32(data.count))})
            put(0x04034b50,4,&local);for n in [20,0,0,0,0]{put(n,2,&local)};for n in [crc,data.count,data.count]{put(n,4,&local)};put(path.count,2,&local);put(0,2,&local);local.append(path);local.append(data)
            put(0x02014b50,4,&central);for n in [20,20,0,0,0,0]{put(n,2,&central)};for n in [crc,data.count,data.count]{put(n,4,&central)};for n in [path.count,0,0,0,0]{put(n,2,&central)};put(0,4,&central);put(off,4,&central);central.append(path)
        }
        let start=local.count;local.append(central);put(0x06054b50,4,&local);for n in [0,0,files.count,files.count]{put(n,2,&local)};put(central.count,4,&local);put(start,4,&local);put(0,2,&local);return local
    }
    private func epub(path: String = "OPS/book.opf", extra: String = "", encrypted: Bool = false) -> Data {
        let container = """
        <container xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles>
        <rootfile media-type="application/oebps-package+xml" full-path="\(path)"/>
        </rootfiles></container>
        """
        let opf = """
        \(extra)<package xmlns="http://www.idpf.org/2007/opf" xmlns:dc="http://purl.org/dc/elements/1.1/">
        <metadata><dc:title>  小说 &amp; 测试  </dc:title><dc:creator>作者</dc:creator>
        <dc:identifier>urn:uuid:fictional</dc:identifier><dc:identifier>urn:isbn:978-0-00000000-2</dc:identifier>
        <dc:publisher>出版社</dc:publisher></metadata><spine/></package>
        """
        return zip([("mimetype", Data("application/epub+zip".utf8)), ("META-INF/container.xml", Data(container.utf8)),
                    (path, Data(opf.utf8)), (encrypted ? "META-INF/encryption.xml" : "OPS/ignored", Data())])
    }
    func testEPUBPreviewAndAtomicEditionSave() async throws {
        let metadata = try EPUBMetadata.read(epub())
        XCTAssertEqual(metadata.title, "小说 & 测试")
        XCTAssertEqual(metadata.author, "作者")
        XCTAssertEqual(metadata.publisher, "出版社")
        XCTAssertEqual(metadata.isbn, "9780000000002")
        let store = try ReedenStore(path: ":memory:")
        let work = try await store.addEPUB(account: "A", title: metadata.title, author: metadata.author,
                                           publisher: metadata.publisher, isbn: metadata.isbn)
        let matches = try await store.works(account: "A", localOnly: true, query: "9780000000002")
        XCTAssertEqual(matches, [work])
        let editions = try await store.editions(account: "A", workID: work.id)
        XCTAssertEqual(editions.first?.format, "EPUB")
        let rounds = try await store.rounds(account: "A", editionID: XCTUnwrap(editions.first).id)
        XCTAssertTrue(rounds.isEmpty)
        let other = try await store.works(account: "B")
        XCTAssertTrue(other.isEmpty)
        do {
            _ = try await store.addEPUB(account: "A", title: "invalid", author: nil, publisher: "\0", isbn: nil)
            XCTFail("invalid edition accepted")
        } catch PersonalLibraryError.invalid {}
        let works = try await store.works(account: "A")
        XCTAssertEqual(works, [work])
    }
    func testEPUBRejectsUnsupportedContainersAndEntities() {
        XCTAssertThrowsError(try EPUBMetadata.read(epub(path: "../outside.opf")))
        XCTAssertThrowsError(try EPUBMetadata.read(epub(extra: "<!DOCTYPE package>")))
        XCTAssertThrowsError(try EPUBMetadata.read(epub(encrypted: true)))
        XCTAssertThrowsError(try EPUBMetadata.read(backup()))
    }
    func testMonthlyReviewSeparatesSourceFromManualAndRespectsLeapDay() async throws {
        let store = try ReedenStore(path: ":memory:")
        _ = try await store.apply(ReedenBackup.read(backup()), account: "A")
        let work = try await store.createWork(account: "A", title: "Fixture")
        let edition = try await store.createEdition(account: "A", workID: work.id, label: "Edition")
        for day in ["2024-01-31","2024-02-29","2024-03-01","2026-01-01"] {
            let run = try await store.startRound(account: "A", editionID: edition.id, day: day)
            try await store.addManualEntry(account: "A", entry: .init(runID: run.id, day: day, zone: "UTC", seconds: 120))
            try await store.closeRound(account: "A", runID: run.id, day: day, state: .finished)
        }
        let leap = try await store.monthlyReview(account: "A", year: 2024, month: 2)
        XCTAssertNil(leap.source.seconds)
        XCTAssertEqual(leap.manualSeconds, 120)
        XCTAssertEqual(leap.completedRounds, 1)
        XCTAssertEqual(leap.completedRereads, 1)
        let january = try await store.monthlyReview(account: "A", year: 2026, month: 1)
        XCTAssertEqual(january.source.seconds, 3600)
        XCTAssertEqual(january.manualSeconds, 120)
        let other = try await store.monthlyReview(account: "B", year: 2026, month: 1)
        XCTAssertNil(other.manualSeconds)
        XCTAssertNil(other.source.seconds)
        do { _ = try await store.monthlyReview(account: "A", year: 2024, month: 13); XCTFail() }
        catch ReedenError.invalidMetadata {}
    }
    private func backup(seconds:Int=3600,revision:String="2026-01-01 10:00:00",id:String="d1",bookID:String="b1",version:Int=1,duplicate:Bool=false,privateFlag:Int=0,deletedFlag:Int=0,isbn:String?=nil)->Data {
        let edition = isbn.map { "\"isbn\":\"\($0)\"," } ?? ""
        let b="""
        [{"id":"b1","title":"Synthetic book",\(edition)"author":"Synthetic author","update_at":"2026-01-01 10:00:00","word_count":-1,"read_progress":500,"secret":"NEVER_COPY","is_private":\(privateFlag),"is_deleted":\(deletedFlag)}]
        """
        let r="""
        {"id":"\(id)","book_id":"\(bookID)","date":"2026-01-01","read_seconds":\(seconds),"word_count":600,"update_at":"\(revision)"}
        """
        let hour="""
        [{"id":"h1","book_id":"b1","date":"2026-01-01","hour":10,"read_seconds":1200,"word_count":200,"update_at":"2026-01-01 10:00:00"}]
        """
        let notes="""
        [{"id":"n1","book_id":"b1","description":"Synthetic note","type":"highlight","update_at":"2026-01-01T10:00:00.000000 +00:00"}]
        """
        let metadata=zip([("book.json",Data(b.utf8)),("read_record.json",Data(("["+r+(duplicate ? ","+r:"")+"]").utf8)),("read_record_hourly.json",Data(hour.utf8)),("book_notes.json",Data(notes.utf8)),("settings.json",Data("invalid secret file".utf8))]);let manifest=Data("{\"format\":\"reeden_full_backup\",\"version\":\(version)}".utf8)
        return zip([("manifest.json",manifest),("metadata.zip",metadata),("ai_chats.json",Data("ignored".utf8))])
    }
    func testAllowlistAndUnknownWords() throws {
        let p=try ReedenBackup.read(backup());XCTAssertEqual(p.rows.count,4);XCTAssertFalse(p.rows.contains{$0.payload.contains("NEVER_COPY") || $0.table=="settings"});XCTAssertNil(p.rows.first{$0.table=="book"}?.words);XCTAssertEqual(p.rows.first{$0.table=="book"}?.progress,500)
    }
    func testPrivateBookRejectedUntilVisibilityImplemented() {XCTAssertThrowsError(try ReedenBackup.read(backup(privateFlag:1))){XCTAssertEqual($0 as? ReedenError,.unsupportedPrivacyState)}}
    func testUnknownVersion() {XCTAssertThrowsError(try ReedenBackup.read(backup(version:2)))}
    func testDuplicateAndOrphanRejected() {XCTAssertThrowsError(try ReedenBackup.read(backup(duplicate:true)));XCTAssertThrowsError(try ReedenBackup.read(backup(bookID:"missing")))}
    func testCorruptionAndTruncation() {var data=backup();data[43] ^= 1;XCTAssertThrowsError(try ReedenBackup.read(data));XCTAssertThrowsError(try ReedenBackup.read(Data(backup().dropLast(4))))}
    func testDuplicateZIPEntryRejected() {XCTAssertThrowsError(try ReedenBackup.read(zip([("manifest.json",Data()),("manifest.json",Data())])))}
    func testRepeatedImportSeparateGranularityAndNotes() async throws {
        let store=try ReedenStore(path:":memory:"),p=try ReedenBackup.read(backup());let first=try await store.apply(p,account:"a");XCTAssertEqual(first.inserted,4)
        for _ in 0..<10{let r=try await store.apply(p,account:"a");XCTAssertEqual(r.duplicate,4);XCTAssertEqual(r.inserted,0)}
        let s=try await store.summary(account:"a"),other=try await store.summary(account:"b"),notes=try await store.notes(account:"a",bookID:"b1"),days=try await store.days(account:"a",bookID:"b1");XCTAssertEqual(s.seconds,3600);XCTAssertEqual(s.hourlySeconds,1200);XCTAssertNil(other.seconds);XCTAssertEqual(notes.count,1);XCTAssertEqual(days.first?.seconds,3600)
    }
    func testUpdatesConflictsStaleAndLogicalIdentity() async throws {
        let store=try ReedenStore(path:":memory:");_ = try await store.apply(ReedenBackup.read(backup()),account:"a")
        let update=try await store.apply(ReedenBackup.read(backup(seconds:5400,revision:"2026-01-01 11:00:00")),account:"a");XCTAssertEqual(update.updated,1)
        let stale=try await store.apply(ReedenBackup.read(backup()),account:"a");XCTAssertEqual(stale.stale,1)
        let conflict=try await store.apply(ReedenBackup.read(backup(seconds:6000,revision:"2026-01-01 11:00:00")),account:"a");XCTAssertEqual(conflict.conflicts,1)
        let mixed=try await store.apply(ReedenBackup.read(backup(seconds:6000,revision:"2026-01-01T12:00:00.000Z")),account:"a");XCTAssertEqual(mixed.conflicts,1)
        let logical=try await store.apply(ReedenBackup.read(backup(seconds:7000,id:"different")),account:"a");XCTAssertEqual(logical.conflicts,1)
        let s=try await store.summary(account:"a");XCTAssertEqual(s.seconds,5400)
    }
    func testPersistenceAndSafeDiagnostics() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let path=dir.appendingPathComponent("test.sqlite").path
        do{let store=try ReedenStore(path:path);_ = try await store.apply(ReedenBackup.read(backup()),account:"a");try await store.recordFailure(account:"a",code:"PRIVATE_STRING");try await store.recordFailure(account:"a",code:"IMPORT_PARSE_FAILED")}
        let store=try ReedenStore(path:path),s=try await store.summary(account:"a"),logs=try await store.diagnostics(account:"a");XCTAssertEqual(s.books,1);XCTAssertEqual(logs.map(\.code),["IMPORT_PARSE_FAILED","IMPORT_OK"])
    }
}

#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
private actor MockDAV: DAVTransport {
    private var responses:[DAVResponse];private var requests:[URLRequest]=[]
    init(_ responses:[DAVResponse]){self.responses=responses}
    func send(_ request:URLRequest) async throws -> DAVResponse {requests.append(request);guard !responses.isEmpty else{throw BackupSyncError.invalidResponse};return responses.removeFirst()}
    func captured()->[URLRequest]{requests}
}
extension ReedenTests {
    func testPeriodStatisticsShelfSearchAndIntegrity() async throws {
        let store=try ReedenStore(path:":memory:");_ = try await store.apply(ReedenBackup.read(backup()),account:"a")
        let stats=try await store.statistics(account:"a",from:"2026-01-01",to:"2026-01-31");XCTAssertEqual(stats.seconds,3600);XCTAssertEqual(stats.days,1);XCTAssertEqual(stats.hours.first?.hour,10);XCTAssertEqual(stats.hourlySeconds,1200);XCTAssertEqual(stats.ranking.first?.id,"b1")
        let empty=try await store.statistics(account:"a",from:"2026-02-01");XCTAssertNil(empty.seconds);XCTAssertEqual(empty.books,0);XCTAssertTrue(empty.ranking.isEmpty)
        let books=try await store.searchBooks(account:"a",query:"author",filter:.reading,sort:.time);XCTAssertEqual(books.map(\.id),["b1"])
        let other=try await store.searchBooks(account:"other",query:"Synthetic");XCTAssertTrue(other.isEmpty)
        let notes=try await store.notes(account:"a",query:"note");XCTAssertEqual(notes.count,1)
        let emptyNotes=try await store.notes(account:"a",query:"%' OR 1=1");XCTAssertTrue(emptyNotes.isEmpty)
        let report=try await store.integrity(account:"a");XCTAssertTrue(report.healthy);XCTAssertEqual(report.orphanCount,0)
        do{_ = try await store.statistics(account:"a",from:"2026-02-30");XCTFail("invalid date")}catch{XCTAssertEqual(error as? ReedenError,.invalidMetadata)}
    }
    func testSnapshotReopensAndDoesNotCarryReceipt() async throws {
        let store=try ReedenStore(path:":memory:");_ = try await store.apply(ReedenBackup.read(backup()),account:"a",receipt:SyncReceipt(resource:"https://example.invalid/a.red",etag:"\"one\""))
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let snapshot=try await store.exportSnapshot(directory:dir),staged=try await store.stageRecovery(from:snapshot,directory:dir),restored=try ReedenStore(path:staged.path)
        let one=try await store.summary(account:"a"),two=try await restored.summary(account:"a"),receipt=try await restored.receipt(account:"a",resource:"https://example.invalid/a.red");XCTAssertEqual(one,two);XCTAssertNil(receipt)
        _ = try await restored.apply(ReedenBackup.read(backup(seconds:5400,revision:"2026-01-01 11:00:00")),account:"a");let unchanged=try await store.summary(account:"a");XCTAssertEqual(unchanged.seconds,3600)
    }
    func testConditionalSyncAndFailureDoesNotAdvanceCursor() async throws {
        let fake=MockDAV([DAVResponse(status:200,etag:"\"1\"",data:backup()),DAVResponse(status:304,etag:nil,data:Data()),DAVResponse(status:200,etag:"\"bad\"",data:Data("bad".utf8)),DAVResponse(status:200,etag:"\"2\"",data:backup(seconds:5400,revision:"2026-01-01 11:00:00")),DAVResponse(status:200,etag:nil,data:backup(seconds:5400,revision:"2026-01-01 11:00:00"))]);let store=try ReedenStore(path:":memory:"),sync=BackupSynchronizer(store:store,transport:fake),dav=try WebDAVReadOnly(root:URL(string:"https://example.invalid/dav/")!),creds=try DAVCredentials(username:"synthetic",password:"synthetic")
        let scope=UUID();let first=try await sync.synchronize(dav:dav,segments:["test.red"],account:"a",credentials:creds,receiptScope:scope);if case .imported(let r)=first{XCTAssertEqual(r.inserted,4)}else{XCTFail("not imported")}
        let next=try await sync.synchronize(dav:dav,segments:["test.red"],account:"a",credentials:creds,receiptScope:scope);if case .notModified=next{}else{XCTFail("not 304")}
        do{_ = try await sync.synchronize(dav:dav,segments:["test.red"],account:"a",credentials:creds,receiptScope:scope);XCTFail("bad backup") }catch{}
        _ = try await sync.synchronize(dav:dav,segments:["test.red"],account:"a",credentials:creds,receiptScope:scope);_ = try await sync.synchronize(dav:dav,segments:["test.red"],account:"a",credentials:creds,receiptScope:scope)
        let captured=await fake.captured();XCTAssertEqual(captured.map{$0.value(forHTTPHeaderField:"If-None-Match")},[nil,"\"1\"","\"1\"","\"1\"","\"2\""]);XCTAssertNotNil(captured.first?.value(forHTTPHeaderField:"Authorization"));XCTAssertNotNil(captured[1].value(forHTTPHeaderField:"Authorization"));let receipt=try await store.receipt(account:"a",resource:BackupSynchronizer.receiptKey(resource:"https://example.invalid/dav/test.red",scope:scope));XCTAssertNil(receipt);let s=try await store.summary(account:"a");XCTAssertEqual(s.seconds,5400)
    }
    func testUnsolicited304AndWrongResource() async throws {
        let fake=MockDAV([DAVResponse(status:304,etag:nil,data:Data())]),store=try ReedenStore(path:":memory:"),sync=BackupSynchronizer(store:store,transport:fake),dav=try WebDAVReadOnly(root:URL(string:"https://example.invalid/")!)
        do{_ = try await sync.synchronize(dav:dav,segments:["unknown.json"],account:"a");XCTFail("wrong extension")}catch{XCTAssertEqual(error as? BackupSyncError,.unsupportedResource)}
        do{_ = try await sync.synchronize(dav:dav,segments:["unknown.red"],account:"a");XCTFail("304 without cursor")}catch{XCTAssertEqual(error as? BackupSyncError,.unexpectedNotModified)}
        let s=try await store.summary(account:"a");XCTAssertEqual(s.books,0)
    }
    func testConflictDoesNotCacheETag() async throws {
        let fake=MockDAV([DAVResponse(status:200,etag:"\"1\"",data:backup()),DAVResponse(status:200,etag:"\"2\"",data:backup(seconds:7200))]);let store=try ReedenStore(path:":memory:"),sync=BackupSynchronizer(store:store,transport:fake),dav=try WebDAVReadOnly(root:URL(string:"https://example.invalid/")!)
        let scope=UUID();_ = try await sync.synchronize(dav:dav,segments:["a.red"],account:"a",receiptScope:scope);let result=try await sync.synchronize(dav:dav,segments:["a.red"],account:"a",receiptScope:scope);if case .imported(let r)=result{XCTAssertEqual(r.conflicts,1)}else{XCTFail("expected conflict")};let e=try await store.receipt(account:"a",resource:BackupSynchronizer.receiptKey(resource:"https://example.invalid/a.red",scope:scope)),s=try await store.summary(account:"a");XCTAssertNil(e);XCTAssertEqual(s.seconds,3600)
    }
    func testProfileCategoriesTagsAndNovelRelations() async throws {
        let book="""
        [{"id":"b","title":"合成小说","author":"合成作者","category_id":"c","section_num":42,"last_read_section_index":3,"reviews":"[{\\"text\\":\\"合成书评\\"}]","update_at":"2026-01-01 00:00:00"}]
        """
        func table(_ name:String,_ payload:String)->(String,Data){(name+".json",Data(payload.utf8))}
        let rev="\"update_at\":\"2026-01-01 00:00:00\""
        let inner=zip([table("book",book),table("read_record","[]"),table("category","[{\"id\":\"c\",\"name\":\"小说\",\(rev)}]"),table("book_tag","[{\"id\":\"t\",\"name\":\"科幻\",\(rev)}]"),table("book_tag_relation","[{\"id\":\"tr\",\"book_id\":\"b\",\"tag_id\":\"t\",\(rev)}]"),table("book_character","[{\"id\":\"p1\",\"book_id\":\"b\",\"name\":\"甲\",\(rev)},{\"id\":\"p2\",\"book_id\":\"b\",\"name\":\"乙\",\(rev)}]"),table("book_character_relation","[{\"id\":\"r\",\"book_id\":\"b\",\"from_role_id\":\"p1\",\"to_role_id\":\"p2\",\"relation_type\":\"朋友\",\(rev)}]"),table("custom_outline","[{\"id\":\"o\",\"book_id\":\"b\",\"title\":\"第一章\",\"char_offset\":100,\(rev)}]")]);let outer=zip([("manifest.json",Data("{\"format\":\"reeden_full_backup\",\"version\":1}".utf8)),("metadata.zip",inner)])
        let store=try ReedenStore(path:":memory:");_ = try await store.apply(ReedenBackup.read(outer),account:"a")
        let shelves=try await store.shelves(account:"a"),profile=try await store.profile(account:"a",id:"b"),relations=try await store.relations(account:"a",bookID:"b"),chars=try await store.characters(account:"a",bookID:"b"),outline=try await store.outline(account:"a",bookID:"b"),matched=try await store.searchBooks(account:"a",query:"科幻",category:"c")
        XCTAssertEqual(shelves.first?.count,1);XCTAssertEqual(profile?.chapters,42);XCTAssertEqual(profile?.tags,["科幻"]);XCTAssertEqual(profile?.category,"小说");XCTAssertEqual(chars.count,2);XCTAssertEqual(relations.first?.kind,"朋友");XCTAssertEqual(outline.first?.offset,100);XCTAssertEqual(matched.count,1)
    }
    func testAdditiveEnrichmentAndConflict() async throws {
        let p=try ReedenBackup.read(backup()),store=try ReedenStore(path:":memory:");_ = try await store.apply(p,account:"a")
        let original=try XCTUnwrap(p.rows.first{$0.table=="book"});var j=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(original.payload.utf8)) as? [String:Any]);j["reviews"]="synthetic"
        func row(_ dict:[String:Any])throws->SourceRow{SourceRow(table:original.table,id:original.id,revision:original.revision,payload:String(decoding:try JSONSerialization.data(withJSONObject:dict,options:[.sortedKeys]),as:UTF8.self),bookID:original.bookID,day:original.day,hour:original.hour,seconds:original.seconds,words:original.words,title:original.title,author:original.author,progress:original.progress,finish:original.finish)}
        let enriched=try await store.apply(ReedenPreview(rows:[try row(j)]),account:"a");XCTAssertEqual(enriched.updated,1);j["reviews"]="changed";let conflict=try await store.apply(ReedenPreview(rows:[try row(j)]),account:"a");XCTAssertEqual(conflict.conflicts,1)
    }
}

extension ReedenTests {
    func testStagedRecoveryRejectsCorruptOrForeignDatabase() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let store=try ReedenStore(path:":memory:");_ = try await store.apply(ReedenBackup.read(backup()),account:"a")
        let bad=dir.appendingPathComponent("bad.sqlite");try Data("invalid".utf8).write(to:bad)
        do{_ = try await store.stageRecovery(from:bad,directory:dir);XCTFail("corrupt restore")}catch{}
        let other=dir.appendingPathComponent("other.sqlite");_ = try ReadingStore(path:other.path)
        do{_ = try await store.stageRecovery(from:other,directory:dir);XCTFail("foreign restore")}catch{}
        let summary=try await store.summary(account:"a");XCTAssertEqual(summary.seconds,3600)
    }
    func testV3MigrationPreservesExistingRows() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let url=dir.appendingPathComponent("old.sqlite")
        do{let store=try ReedenStore(path:url.path);_ = try await store.apply(ReedenBackup.read(backup()),account:"a")}
        // Recreate the prior schema exactly by removing only the V4 additions.
        var db:OpaquePointer?;XCTAssertEqual(sqlite3_open(url.path,&db),SQLITE_OK);guard let db else{return};let status=sqlite3_exec(db,"DROP TABLE favorites_v9; DROP TABLE positions_v9; DROP TABLE source_holds_v8; DROP TABLE smart_shelves_v7; DROP TABLE personal_notes_v6; DROP TABLE conflict_decisions_v6; DROP TABLE covers_v5; DROP TABLE manual_entries_v5; DROP TABLE runs_v5; DROP TABLE editions_v5; DROP TABLE works_v5; DROP TABLE sync_receipts; DROP INDEX source_day; PRAGMA user_version=3;",nil,nil,nil);sqlite3_close(db);XCTAssertEqual(status,SQLITE_OK)
        let upgraded=try ReedenStore(path:url.path),summary=try await upgraded.summary(account:"a");XCTAssertEqual(summary.seconds,3600);XCTAssertEqual(summary.books,1)
        let result=try await upgraded.apply(ReedenBackup.read(backup()),account:"a");XCTAssertEqual(result.duplicate,4)
    }
}

extension ReedenTests {
    func testConflictDetailsAndSanitizedSyncCodes() async throws {
        let store=try ReedenStore(path:":memory:");_ = try await store.apply(ReedenBackup.read(backup()),account:"a");_ = try await store.apply(ReedenBackup.read(backup(seconds:4000)),account:"a")
        let c=try await store.conflictDetails(account:"a"),other=try await store.conflictDetails(account:"other");XCTAssertEqual(c.count,1);XCTAssertEqual(c.first?.kind,"read_record");XCTAssertEqual(c.first?.currentRevision,c.first?.receivedRevision);XCTAssertTrue(other.isEmpty)
        XCTAssertEqual(BackupSynchronizer.diagnosticCode(BackupSyncError.httpStatus(401)),"SYNC_AUTH_REQUIRED");XCTAssertEqual(BackupSynchronizer.diagnosticCode(BackupSyncError.redirect),"SYNC_REDIRECT_DENIED");XCTAssertEqual(BackupSynchronizer.diagnosticCode(ReedenError.invalidArchive),"SYNC_FORMAT_INVALID")
    }
}

extension ReedenTests {
    func testImportedWorkProjectionAndManualHistorySurviveRefresh() async throws {
        let s=try ReedenStore(path:":memory:");_ = try await s.apply(ReedenBackup.read(backup()),account:"a")
        let w=try await s.workForSource(account:"a",sourceBookID:"b1"),all=try await s.works(account:"a"),other=try await s.works(account:"b")
        XCTAssertEqual(all.count,1);XCTAssertEqual(w?.id,"source:b1");XCTAssertTrue(other.isEmpty)
        let e=try await s.editions(account:"a",workID:"source:b1");XCTAssertEqual(e.first?.sourceBookID,"b1")
        let r=try await s.startRound(account:"a",editionID:"source:b1",day:"2026-01-01")
        _ = try await s.addManualEntry(account:"a",entry:.init(runID:r.id,day:"2026-01-01",zone:"Asia/Tokyo",seconds:300))
        _ = try await s.apply(ReedenBackup.read(backup(seconds:5400,revision:"2026-01-01 11:00:00")),account:"a")
        let stats=try await s.annualReview(account:"a",year:2026),history=try await s.rounds(account:"a",editionID:"source:b1")
        XCTAssertEqual(stats.statistics.seconds,5400);XCTAssertEqual(stats.manualSeconds,300);XCTAssertEqual(stats.months.first?.seconds,5400);XCTAssertNil(stats.months[1].seconds);XCTAssertEqual(stats.authors.first?.seconds,5400);XCTAssertEqual(history.first?.seconds,300)
    }
    func testV4MigrationBackfillsSourceWithoutChangingTotals() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let url=dir.appendingPathComponent("prior.sqlite");do{let s=try ReedenStore(path:url.path);_ = try await s.apply(ReedenBackup.read(backup()),account:"a")}
        var handle:OpaquePointer?;XCTAssertEqual(sqlite3_open(url.path,&handle),SQLITE_OK);guard let handle else{return};let status=sqlite3_exec(handle,"DROP TABLE favorites_v9; DROP TABLE positions_v9; DROP TABLE source_holds_v8; DROP TABLE smart_shelves_v7; DROP TABLE personal_notes_v6; DROP TABLE conflict_decisions_v6; DROP TABLE covers_v5; DROP TABLE manual_entries_v5; DROP TABLE runs_v5; DROP TABLE editions_v5; DROP TABLE works_v5; PRAGMA user_version=4;",nil,nil,nil);sqlite3_close(handle);XCTAssertEqual(status,SQLITE_OK)
        let s=try ReedenStore(path:url.path),works=try await s.works(account:"a"),summary=try await s.summary(account:"a");XCTAssertEqual(works.first?.sourceBookID,"b1");XCTAssertEqual(summary.seconds,3600)
        let round=try await s.rounds(account:"a",editionID:"source:b1");XCTAssertTrue(round.isEmpty)
    }
}

extension ReedenTests {
    func testConflictKeepAndRepeatDecision() async throws {
        let s=try ReedenStore(path:":memory:");_=try await s.apply(ReedenBackup.read(backup()),account:"a");_=try await s.apply(ReedenBackup.read(backup(seconds:7200)),account:"a")
        let conflicts=try await s.conflictDetails(account:"a"),c=try XCTUnwrap(conflicts.first),review=try await s.reviewConflict(account:"a",id:c.id)
        XCTAssertTrue(review.canResolve);XCTAssertEqual(review.current?.seconds,3600);XCTAssertEqual(review.incoming.seconds,7200)
        try await s.resolveConflict(account:"a",expected:review,choice:.keepCurrent)
        let r=try await s.apply(ReedenBackup.read(backup(seconds:7200)),account:"a"),summary=try await s.summary(account:"a"),audit=try await s.conflictDecisionCount(account:"a"),remaining=try await s.conflictDetails(account:"a")
        XCTAssertEqual(r.previouslyResolved,1);XCTAssertEqual(r.conflicts,0);XCTAssertEqual(summary.seconds,3600);XCTAssertEqual(audit,1);XCTAssertTrue(remaining.isEmpty)
        let changed=try await s.apply(ReedenBackup.read(backup(seconds:7300)),account:"a");XCTAssertEqual(changed.conflicts,1)
    }
    func testConflictAcceptAndOldReplayDoesNotUndo() async throws {
        let s=try ReedenStore(path:":memory:");_=try await s.apply(ReedenBackup.read(backup()),account:"a");_=try await s.apply(ReedenBackup.read(backup(seconds:7200)),account:"a")
        let conflicts=try await s.conflictDetails(account:"a"),review=try await s.reviewConflict(account:"a",id:XCTUnwrap(conflicts.first).id)
        try await s.resolveConflict(account:"a",expected:review,choice:.acceptIncoming)
        let old=try await s.apply(ReedenBackup.read(backup()),account:"a"),summary=try await s.summary(account:"a");XCTAssertEqual(old.previouslyResolved,1);XCTAssertEqual(summary.seconds,7200)
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let snap=try await s.exportSnapshot(directory:dir),staged=try await s.stageRecovery(from:snap,directory:dir),restored=try ReedenStore(path:staged.path),count=try await restored.conflictDecisionCount(account:"a")
        XCTAssertEqual(count,1);let replay=try await restored.apply(ReedenBackup.read(backup()),account:"a");XCTAssertEqual(replay.previouslyResolved,1)
    }
    func testConflictStalePreviewAndLogicalCollisionBlocked() async throws {
        let s=try ReedenStore(path:":memory:");_=try await s.apply(ReedenBackup.read(backup()),account:"a");_=try await s.apply(ReedenBackup.read(backup(seconds:7200)),account:"a")
        let conflicts=try await s.conflictDetails(account:"a"),review=try await s.reviewConflict(account:"a",id:XCTUnwrap(conflicts.first).id)
        _=try await s.apply(ReedenBackup.read(backup(seconds:5400,revision:"2026-01-01 11:00:00")),account:"a")
        do{try await s.resolveConflict(account:"a",expected:review,choice:.acceptIncoming);XCTFail()}catch{XCTAssertEqual(error as? ConflictReviewError,.stale)}
        do{try await s.resolveConflict(account:"b",expected:review,choice:.keepCurrent);XCTFail()}catch{XCTAssertEqual(error as? ConflictReviewError,.missing)}
        _=try await s.apply(ReedenBackup.read(backup(seconds:9000,id:"newID")),account:"a")
        let all=try await s.conflictDetails(account:"a"),collision=try XCTUnwrap(all.first{$0.sourceID=="newID"}),unmatched=try await s.reviewConflict(account:"a",id:collision.id);XCTAssertFalse(unmatched.canResolve)
        let summary=try await s.summary(account:"a");XCTAssertEqual(summary.seconds,5400)
    }
}

extension ReedenTests {
    func testDAVReceiptScopesCannotCrossConnections() async throws {
        let fake=MockDAV([DAVResponse(status:200,etag:"\"same\"",data:backup()),DAVResponse(status:200,etag:"\"same\"",data:backup()),DAVResponse(status:304,etag:nil,data:Data()),DAVResponse(status:200,etag:"\"same\"",data:backup()),DAVResponse(status:200,etag:"\"same\"",data:backup())]);let store=try ReedenStore(path:":memory:"),sync=BackupSynchronizer(store:store,transport:fake),dav=try WebDAVReadOnly(root:URL(string:"https://example.invalid/dav/")!),a=UUID(),b=UUID()
        _=try await sync.synchronize(dav:dav,segments:["same.red"],account:"a",receiptScope:a)
        _=try await sync.synchronize(dav:dav,segments:["same.red"],account:"a",receiptScope:b)
        _=try await sync.synchronize(dav:dav,segments:["same.red"],account:"a",receiptScope:a)
        _=try await sync.synchronize(dav:dav,segments:["same.red"],account:"a")
        _=try await sync.synchronize(dav:dav,segments:["same.red"],account:"a")
        let requests=await fake.captured();XCTAssertEqual(requests.map{$0.value(forHTTPHeaderField:"If-None-Match")},[nil,nil,"\"same\"",nil,nil])
    }
}


extension ReedenTests {
    func testUnsupportedPrivacyOrDeletionSyncDoesNotMutateArchive() async throws {
        let s=try ReedenStore(path:":memory:"),transport=MockDAV([.init(status:200,etag:"\"v1\"",data:backup()),.init(status:200,etag:"\"v2\"",data:backup(seconds:7200,privateFlag:1)),.init(status:200,etag:"\"v3\"",data:backup(seconds:7200,deletedFlag:1))]),sync=BackupSynchronizer(store:s,transport:transport),dav=try WebDAVReadOnly(root:URL(string:"https://example.invalid/dav/")!),scope=UUID()
        _ = try await sync.synchronize(dav:dav,segments:["test.red"],account:"a",receiptScope:scope)
        let before=try await s.summary(account:"a")
        do{_ = try await sync.synchronize(dav:dav,segments:["test.red"],account:"a",receiptScope:scope);XCTFail("Unsupported source flag accepted")}catch{XCTAssertEqual(error as? ReedenError,.unsupportedPrivacyState)}
        let hold=try await s.sourcePrivacyHold(account:"a");XCTAssertNotNil(hold)
        do{_ = try await sync.synchronize(dav:dav,segments:["test.red"],account:"a",receiptScope:scope);XCTFail("Held source contacted")}catch{XCTAssertEqual(error as? ReedenError,.sourceHeld)}
        let after=try await s.summary(account:"a"),logs=try await s.diagnostics(account:"a"),requests=await transport.captured()
        XCTAssertEqual(before,after);XCTAssertEqual(logs.prefix(2).map(\.code),["SYNC_SOURCE_HELD","SYNC_PRIVACY_UNSUPPORTED"]);XCTAssertEqual(requests.count,2);XCTAssertEqual(requests.last?.value(forHTTPHeaderField:"If-None-Match"),"\"v1\"")
        try await s.acknowledgeSourceHold(account:"a",expected:XCTUnwrap(hold))
        do{_ = try await sync.synchronize(dav:dav,segments:["test.red"],account:"a",receiptScope:scope);XCTFail("Deleted source flag accepted")}catch{XCTAssertEqual(error as? ReedenError,.unsupportedPrivacyState)}
        let final=try await s.summary(account:"a"),last=await transport.captured().last;XCTAssertEqual(before,final);XCTAssertNil(last?.value(forHTTPHeaderField:"If-None-Match"))
    }
}

extension ReedenTests {
    func testTransientRetryUsesSameConditionalRequestAndAppliesOnce() async throws {
        let store = try ReedenStore(path: ":memory:")
        let dav = try WebDAVReadOnly(root: XCTUnwrap(URL(string: "https://example.invalid/dav/")))
        let transport = MockDAV([
            DAVResponse(status: 200, etag: "\"first\"", data: backup()),
            DAVResponse(status: 503, etag: nil, data: Data()),
            DAVResponse(status: 200, etag: "\"next\"", data: backup(seconds: 4000, revision: "2026-01-02 00:00:00"))
        ])
        let sync = BackupSynchronizer(store: store, transport: transport)
        let scope = UUID()
        for _ in 0..<2 {
            _ = try await sync.synchronize(dav: dav, segments: ["manifest.red"], account: "a", receiptScope: scope)
        }
        let requests = await transport.captured()
        XCTAssertEqual(requests.map { $0.value(forHTTPHeaderField: "If-None-Match") }, [nil, "\"first\"", "\"first\""])
        let summary = try await store.summary(account: "a")
        XCTAssertEqual(summary.seconds, 4000)
        let logs = try await store.diagnostics(account: "a")
        XCTAssertEqual(logs.map(\.code), ["SYNC_OK","SYNC_OK"])
    }

    func testRetryBoundAndPrivacyChangeDuringBackoff() async throws {
        let dav = try WebDAVReadOnly(root: XCTUnwrap(URL(string: "https://example.invalid/dav/")))
        let busy = DAVResponse(status: 502, etag: nil, data: Data())
        let transport = MockDAV([busy,busy,busy])
        let store = try ReedenStore(path: ":memory:")
        let sync = BackupSynchronizer(store: store, transport: transport)
        do {
            _ = try await sync.synchronize(dav: dav, segments: ["a.red"], account: "a")
            XCTFail("failed request must not produce a result")
        } catch BackupSyncError.httpStatus(502) {}
        let sent = await transport.captured()
        XCTAssertEqual(sent.count, 2)
        let task = Task { try await sync.synchronize(dav: dav, segments: ["a.red"], account: "a") }
        for _ in 0..<100 {
            if await transport.captured().count >= 3 { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        try await store.recordFailure(account: "a", code: "IMPORT_PRIVACY_UNSUPPORTED")
        do { _ = try await task.value; XCTFail("must stop before retry") }
        catch ReedenError.sourceHeld {}
        let all = await transport.captured()
        XCTAssertEqual(all.count, 3)
    }

    func testRetryNeverRepeatsOfflineAuthRateLimitsOrMalformedData() {
        for error in [BackupSyncError.httpStatus(401), .httpStatus(403), .httpStatus(429), .redirect, .invalidResponse, .limit] {
            XCTAssertFalse(BackupSynchronizer.canRetry(error))
        }
        XCTAssertFalse(BackupSynchronizer.canRetry(URLError(.notConnectedToInternet)))
        XCTAssertFalse(BackupSynchronizer.canRetry(URLError(.serverCertificateUntrusted)))
        XCTAssertTrue(BackupSynchronizer.canRetry(URLError(.timedOut)))
        XCTAssertTrue(BackupSynchronizer.canRetry(URLError(.networkConnectionLost)))
        XCTAssertEqual(BackupSynchronizer.diagnosticCode(URLError(.notConnectedToInternet)), "SYNC_OFFLINE")
    }

    func testNoteReviewRequiresSameLocatorAndUnheldArchive() async throws {
        let store = try ReedenStore(path: ":memory:")
        _ = try await store.apply(ReedenBackup.read(backup()), account: "a")
        func incoming(_ text: String, section: String = "") throws -> ReedenPreview {
            let json = """
            {"id":"n1","book_id":"b1","description":"\(text)","type":"highlight","update_at":"2026-01-01T10:00:00.000000 +00:00"\(section)}
            """
            return ReedenPreview(rows: [try ReedenBackup.decodeRow(table: "book_notes", payload: Data(json.utf8))])
        }
        _ = try await store.apply(incoming("Selected"), account: "a")
        let conflicts = try await store.conflictDetails(account: "a")
        let id = try XCTUnwrap(conflicts.first?.id)
        let review = try await store.reviewConflict(account: "a", id: id)
        XCTAssertTrue(review.canResolve)
        XCTAssertEqual(review.bookTitle, "Synthetic book")
        XCTAssertEqual(review.current?.excerpt, "Synthetic note")
        XCTAssertEqual(review.incoming.excerpt, "Selected")
        try await store.resolveConflict(account: "a", expected: review, choice: .acceptIncoming)
        let notes = try await store.notes(account: "a")
        XCTAssertEqual(notes.first?.text, "Selected")
        _ = try await store.apply(incoming("Moved", section: ",\"paragraph_index\":3"), account: "a")
        let moved = try await store.conflictDetails(account: "a")
        let changed = try await store.reviewConflict(account: "a", id: XCTUnwrap(moved.first?.id))
        XCTAssertFalse(changed.canResolve)
        try await store.recordFailure(account: "a", code: "SYNC_PRIVACY_UNSUPPORTED")
        do { _ = try await store.reviewConflict(account: "a", id: changed.id); XCTFail() }
        catch ReedenError.sourceHeld {}
        do { try await store.resolveConflict(account: "a", expected: changed, choice: .keepCurrent); XCTFail() }
        catch ReedenError.sourceHeld {}
    }

    func testOlderReviewedConflictCanOnlyBeDismissedByKeepingNewerRecord() async throws {
        let store = try ReedenStore(path: ":memory:")
        _ = try await store.apply(ReedenBackup.read(backup()), account: "a")
        _ = try await store.apply(ReedenBackup.read(backup(seconds: 4000)), account: "a")
        _ = try await store.apply(ReedenBackup.read(backup(seconds: 8000, revision: "2026-01-02 00:00:00")), account: "a")
        let items = try await store.conflictDetails(account: "a")
        let review = try await store.reviewConflict(account: "a", id: XCTUnwrap(items.first?.id))
        XCTAssertTrue(review.canKeepCurrent)
        XCTAssertFalse(review.canResolve)
        do { try await store.resolveConflict(account: "a", expected: review, choice: .acceptIncoming); XCTFail() }
        catch ConflictReviewError.unmatched {}
        try await store.resolveConflict(account: "a", expected: review, choice: .keepCurrent)
        let summary = try await store.summary(account: "a")
        XCTAssertEqual(summary.seconds, 8000)
        let remaining = try await store.conflictDetails(account: "a")
        XCTAssertTrue(remaining.isEmpty)
    }
}

private struct InterleavingTransport: DAVTransport {
    let response: DAVResponse
    let perform: @Sendable () async throws -> Void
    func send(_ request: URLRequest) async throws -> DAVResponse {
        try await perform()
        return response
    }
}

private final class SyncEvents: @unchecked Sendable {
    private let lock = NSLock()
    private var values = [BackupSyncProgress]()
    func record(_ event: BackupSyncProgress) {
        lock.lock()
        defer { lock.unlock() }
        values.append(event)
    }
    var events: [BackupSyncProgress] {
        lock.lock()
        defer { lock.unlock() }
        return values
    }
}

extension ReedenTests {
    func testPreviewIsReadOnlyBoundToStoreAndCannotBeReplayed() async throws {
        let first = try ReedenStore(path: ":memory:")
        let second = try ReedenStore(path: ":memory:")
        let preview = try ReedenBackup.read(backup())
        let plan = try await first.prepareImport(preview, account: "A")
        XCTAssertEqual(plan.result.inserted, 4)
        XCTAssertFalse(plan.separateLibrary)
        let untouched = try await first.summary(account: "A")
        XCTAssertEqual(untouched.books, 0)
        do { _ = try await second.commitImport(plan, account: "A"); XCTFail() }
        catch ReedenError.stalePlan {}
        do { _ = try await first.commitImport(plan, account: "B"); XCTFail() }
        catch ReedenError.stalePlan {}
        let applied = try await first.commitImport(plan, account: "A")
        XCTAssertEqual(applied, plan.result)
        do { _ = try await first.commitImport(plan, account: "A"); XCTFail() }
        catch ReedenError.stalePlan {}
        let repeatPlan = try await first.prepareImport(preview, account: "A")
        XCTAssertEqual(repeatPlan.result.duplicate, 4)
        let correction = try await first.prepareImport(ReedenBackup.read(backup(seconds: 100,
            revision: "2026-01-02 10:00:00")), account: "A")
        XCTAssertEqual(correction.result.updated, 1)
        XCTAssertEqual(correction.result.duplicate, 3)
        let ambiguous = try await first.prepareImport(ReedenBackup.read(backup(seconds: 200)), account: "A")
        XCTAssertEqual(ambiguous.result.conflicts, 1)
        let conflicts = try await first.pendingConflicts(account: "A")
        XCTAssertEqual(conflicts, 0)
    }

    func testAnotherConnectionInvalidatesPendingPreview() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let path = folder.appendingPathComponent("test.sqlite").path
        let left = try ReedenStore(path: path), right = try ReedenStore(path: path)
        let plan = try await left.prepareImport(ReedenBackup.read(backup()), account: "A")
        _ = try await right.apply(ReedenBackup.read(backup(seconds: 90)), account: "A")
        do { _ = try await left.commitImport(plan, account: "A"); XCTFail() }
        catch ReedenError.stalePlan {}
        let summary = try await left.summary(account: "A")
        let conflicts = try await left.pendingConflicts(account: "A")
        XCTAssertEqual(summary.seconds, 90)
        XCTAssertEqual(conflicts, 0)
    }

    func testDownloadProgressAndForcedCancellationBeforeCommit() async throws {
        let store = try ReedenStore(path: ":memory:")
        let events = SyncEvents()
        let dav = try WebDAVReadOnly(root: XCTUnwrap(URL(string: "https://example.invalid/dav/")))
        let transfer = MockDAV([.init(status: 200, etag: "\"one\"", data: backup())])
        let sync = BackupSynchronizer(store: store, transport: transfer)
        let scope = UUID()
        let task = Task {
            try await sync.synchronize(dav: dav, segments: ["a.red"], account: "A", receiptScope: scope) { stage in
                events.record(stage)
                if case .applying(let count, let total) = stage, count == total {
                    withUnsafeCurrentTask { $0?.cancel() }
                }
            }
        }
        do { _ = try await task.value; XCTFail() }
        catch is CancellationError {}
        XCTAssertEqual(events.events, [.checking, .downloading(attempt: 1, bytes: 0, expected: nil), .decoding,
                                       .applying(processed: 0, total: 4), .applying(processed: 4, total: 4)])
        let summary = try await store.summary(account: "A")
        let receipt = try await store.receipt(account: "A",
            resource: BackupSynchronizer.receiptKey(resource: "https://example.invalid/dav/a.red", scope: scope))
        XCTAssertEqual(summary.books, 0)
        XCTAssertNil(receipt)
    }

    func testDisjointRemoteArchiveRollsBackAndLocalImportRequiresConfirmation() async throws {
        let store = try ReedenStore(path: ":memory:")
        let old = try ReedenBackup.decodeRow(table: "book", payload:
            Data(#"{"id":"other","title":"Previous","update_at":"2026-01-01 10:00:00"}"#.utf8))
        _ = try await store.apply(.init(rows: [old]), account: "A")
        let dav = try WebDAVReadOnly(root: XCTUnwrap(URL(string: "https://example.invalid/dav/")))
        let sync = BackupSynchronizer(store: store, transport: MockDAV([.init(status: 200, etag: "\"v1\"", data: backup())]))
        do { _ = try await sync.synchronize(dav: dav, segments: ["a.red"], account: "A", receiptScope: UUID()); XCTFail() }
        catch BackupSyncError.unrelatedLibrary {}
        let logs = try await store.diagnostics(account: "A")
        XCTAssertEqual(logs.first?.code, "SYNC_LIBRARY_MISMATCH")
        let plan = try await store.prepareImport(ReedenBackup.read(backup()), account: "A")
        XCTAssertTrue(plan.separateLibrary)
        do { _ = try await store.commitImport(plan, account: "A"); XCTFail() }
        catch ReedenError.stalePlan {}
        let before = try await store.books(account: "A")
        XCTAssertEqual(before.map(\.id), ["other"])
        let outcome = try await store.commitImport(plan, account: "A", confirmSeparateLibrary: true)
        XCTAssertEqual(outcome.inserted, 4)
    }

    func testLateResponseCannotOverrideAnInterveningChangeOrAcknowledgement() async throws {
        for status in [200, 304] {
            let store = try ReedenStore(path: ":memory:")
            let dav = try WebDAVReadOnly(root: XCTUnwrap(URL(string: "https://example.invalid/dav/")))
            let first = BackupSynchronizer(store: store, transport:
                MockDAV([.init(status: 200, etag: "\"one\"", data: backup())]))
            let scope = UUID()
            _ = try await first.synchronize(dav: dav, segments: ["a.red"], account: "A", receiptScope: scope)
            let local = try ReedenBackup.read(backup(seconds: 4000, revision: "2026-01-02 10:00:00"))
            let response = DAVResponse(status: status, etag: status == 304 ? "\"one\"" : "\"two\"",
                data: status == 304 ? Data() : backup(seconds: 5100, revision: "2026-01-03 10:00:00"))
            let transport = InterleavingTransport(response: response) {
                _ = try await store.apply(local, account: "A")
            }
            let second = BackupSynchronizer(store: store, transport: transport)
            do { _ = try await second.synchronize(dav: dav, segments: ["a.red"], account: "A", receiptScope: scope); XCTFail() }
            catch ReedenError.stalePlan {}
            let logs = try await store.diagnostics(account: "A")
            let result = try await store.summary(account: "A")
            let receipt = try await store.receipt(account: "A",
                resource: BackupSynchronizer.receiptKey(resource: "https://example.invalid/dav/a.red", scope: scope))
            XCTAssertEqual(logs.first?.code, "SYNC_STALE_PLAN")
            XCTAssertEqual(result.seconds, 4000)
            XCTAssertNil(receipt)
        }
    }
}

extension ReedenTests {
    func testFullRecheckIgnoresETagAndKeepsReceiptOnFailure() async throws {
        let store = try ReedenStore(path: ":memory:")
        let dav = try WebDAVReadOnly(root: XCTUnwrap(URL(string: "https://example.invalid/dav/")))
        let fake = MockDAV([.init(status: 200, etag: "\"v1\"", data: backup()),
                            .init(status: 304, etag: nil, data: Data()),
                            .init(status: 304, etag: nil, data: Data()),
                            .init(status: 200, etag: "\"v1\"", data: backup(seconds: 2700, revision: "2026-01-02 11:00:00"))])
        let sync = BackupSynchronizer(store: store, transport: fake)
        let scope = UUID()
        for index in 0...3 {
            do {
                _ = try await sync.synchronize(dav: dav, segments: ["a.red"], account: "A", receiptScope: scope,
                                               forceDownload: index == 1 || index == 3)
                XCTAssertNotEqual(index, 1)
            } catch BackupSyncError.unexpectedNotModified {
                XCTAssertEqual(index, 1)
            }
        }
        let requests = await fake.captured()
        XCTAssertEqual(requests.map { $0.value(forHTTPHeaderField: "If-None-Match") }, [nil, nil, "\"v1\"", nil])
        let result = try await store.summary(account: "A")
        XCTAssertEqual(result.seconds, 2700)
    }

    func testReusedBookIDCannotMoveRemoteTimeOntoAnotherISBN() async throws {
        let store = try ReedenStore(path: ":memory:")
        let dav = try WebDAVReadOnly(root: XCTUnwrap(URL(string: "https://example.invalid/dav/")))
        let fake = MockDAV([.init(status: 200, etag: "\"v1\"", data: backup(isbn: "9780306406157")),
                            .init(status: 200, etag: "\"v2\"", data:
                                backup(seconds: 500, revision: "2026-01-02 11:00:00", isbn: "9780140328721"))])
        let sync = BackupSynchronizer(store: store, transport: fake)
        let scope = UUID()
        _ = try await sync.synchronize(dav: dav, segments: ["a.red"], account: "A", receiptScope: scope)
        do { _ = try await sync.synchronize(dav: dav, segments: ["a.red"], account: "A", receiptScope: scope); XCTFail() }
        catch BackupSyncError.unrelatedLibrary {}
        let local = try ReedenBackup.read(backup(seconds: 500, revision: "2026-01-02 11:00:00", isbn: "9780140328721"))
        do { _ = try await store.prepareImport(local, account: "A"); XCTFail() }
        catch BackupSyncError.unrelatedLibrary {}
        do { _ = try await store.apply(local, account: "A"); XCTFail() }
        catch BackupSyncError.unrelatedLibrary {}
        let result = try await store.summary(account: "A")
        XCTAssertEqual(result.seconds, 3600)
    }

    func testReceiptKeyDoesNotPersistEndpointAndRemainsScoped() {
        let scope = UUID()
        let resource = "https://example.invalid/SyntheticUser/private.red"
        let key = BackupSynchronizer.receiptKey(resource: resource, scope: scope)
        for part in ["example.invalid", "SyntheticUser", "private.red"] {
            XCTAssertFalse(key.contains(part))
        }
        XCTAssertEqual(BackupSynchronizer.receiptKey(resource: resource, scope: scope), key)
        XCTAssertNotEqual(BackupSynchronizer.receiptKey(resource: resource, scope: UUID()), key)
        XCTAssertNotEqual(BackupSynchronizer.receiptKey(resource: resource + "2", scope: scope), key)
    }
}

@MainActor private final class BackgroundFixture {
    let root: URL
    let location: BookArchiveLocation
    let store: ReedenStore
    let session: BookArchiveSession
    let channel: ReadingDigestChannel
    let account = "reeden.local-import"
    var connection: DAVConnectionSettings?
    var locked = false
    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        location = .init(original: root.appendingPathComponent("test.sqlite"))
        store = try ReedenStore(path: location.original.path)
        session = BookArchiveSession.shared(for: location)
        channel = ReadingDigestChannel(directory: root.appendingPathComponent("Automation"))
        connection = try DAVConnectionSettings(root: "https://example.invalid/dav/", path: "example.red",
                                               user: "", password: "", autoRefresh: false)
    }
    func cleanup() { try? FileManager.default.removeItem(at: root) }
    func allow(_ enabled: Bool = true) throws {
        connection = try connection?.settingBackgroundRefresh(enabled, location: location)
    }
    var load: BookBackgroundWorker.Load {
        { [self] archive in
            if locked { throw ArchiveRecoveryError.busy }
            return archive == "original" ? connection : nil
        }
    }
    var allowed: Bool? { BookBackgroundWorker.authorization(location: location, load: load) }
    func run(_ transport: any DAVTransport, deadline: Duration = .seconds(3)) async -> BookBackgroundWorker.Outcome {
        await BookBackgroundWorker.run(location: location, digest: channel, load: load, transport: transport,
                                       deadline: deadline)
    }
}

extension ReedenTests {
    @MainActor func testBackgroundOptInIsPerConnectionFileAndConsentCycle() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        let initial = try XCTUnwrap(env.connection)
        XCTAssertEqual(env.allowed, false)
        try env.allow()
        let allowed = try XCTUnwrap(env.connection)
        XCTAssertEqual(env.allowed, true)
        XCTAssertFalse(allowed.autoRefresh)
        let data = try JSONEncoder().encode(allowed)
        let decoded = try JSONDecoder().decode(DAVConnectionSettings.self, from: data).validated()
        XCTAssertEqual(decoded, allowed)
        XCTAssertTrue(try decoded.allowsBackgroundRefresh(at: env.location))
        let alternate = try DAVConnectionSettings(root: allowed.root, path: "other.red", user: "", password: "",
                                                  autoRefresh: true).retainingScope(from: allowed)
        XCTAssertFalse(try alternate.allowsBackgroundRefresh(at: env.location))
        let changed = try DAVConnectionSettings(root: allowed.root, path: allowed.path, user: "", password: "",
                                                autoRefresh: true).retainingScope(from: allowed)
        XCTAssertTrue(try changed.allowsBackgroundRefresh(at: env.location))
        let other = try BackgroundFixture()
        defer { other.cleanup() }
        XCTAssertFalse(try changed.allowsBackgroundRefresh(at: other.location))
        try env.allow(false)
        XCTAssertEqual(env.connection, initial)
        try env.allow()
        XCTAssertNotEqual(env.connection?.backgroundGrant, allowed.backgroundGrant)
        let coordinator = ArchiveRecoveryCoordinator(location: env.location, account: env.account)
        _ = try await coordinator.createEmptyArchive()
        XCTAssertFalse(try allowed.allowsBackgroundRefresh(at: env.location))
        XCTAssertEqual(env.allowed, false)
    }

    @MainActor func testBackgroundMissingLockedAndHeldSourcesDoNotDownload() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        let fake = MockDAV([])
        let first = await env.run(fake)
        XCTAssertEqual(first, .skipped)
        try env.allow()
        env.locked = true
        XCTAssertNil(env.allowed)
        let locked = await env.run(fake)
        XCTAssertEqual(locked, .unavailable)
        env.locked = false
        try env.channel.enable()
        try await env.store.holdSource(account: env.account)
        XCTAssertEqual(env.allowed, false)
        let held = await env.run(fake)
        XCTAssertEqual(held, .skipped)
        XCTAssertEqual(env.channel.status(), .disabled)
        let captured = await fake.captured()
        XCTAssertTrue(captured.isEmpty)
        let missing = env.root.appendingPathComponent("missing.sqlite")
        XCTAssertThrowsError(try ReedenStore(path: missing.path, existingOnly: true))
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))
    }

    @MainActor func testBackgroundAndForegroundShareReceiptsGateAndDigest() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        try env.allow()
        try env.channel.enable()
        let fake = MockDAV([.init(status: 200, etag: "\"version\"", data: backup()),
                            .init(status: 304, etag: "\"version\"", data: Data()),
                            .init(status: 304, etag: "\"version\"", data: Data())])
        let first = await env.run(fake)
        XCTAssertEqual(first, .updated)
        guard case .available = env.channel.status() else { XCTFail("Digest missing"); return }
        let repeated = await env.run(fake)
        XCTAssertEqual(repeated, .skipped)
        let settings = try XCTUnwrap(env.connection)
        let normal = BackupSynchronizer(store: env.store, transport: fake)
        let dav = try WebDAVReadOnly(root: XCTUnwrap(URL(string: settings.root)))
        _ = try await normal.synchronize(dav: dav, segments: [settings.path], account: env.account,
                                         receiptScope: settings.receiptScope)
        try env.session.connectionChanged(window: env.session.generation, archive: "original")
        let next = await env.run(fake)
        XCTAssertEqual(next, .unchanged)
        let requests = await fake.captured()
        XCTAssertEqual(requests.map { $0.value(forHTTPHeaderField: "If-None-Match") }, [nil, "\"version\"", "\"version\""])
        let summary = try await env.store.summary(account: env.account)
        XCTAssertEqual(summary.seconds, 3600)
        let logs = try await env.store.diagnostics(account: env.account)
        XCTAssertEqual(logs.prefix(3).map(\.code), ["SYNC_BACKGROUND_NOT_MODIFIED","SYNC_NOT_MODIFIED","SYNC_BACKGROUND_OK"])
    }

    @MainActor func testBackgroundRevokedThenReauthorizedCannotCommitLateResponse() async throws {
        for status in [200, 304] {
            let env = try BackgroundFixture()
            defer { env.cleanup() }
            try env.allow()
            let first = await env.run(MockDAV([.init(status: 200, etag: "\"one\"", data: backup())]))
            XCTAssertEqual(first, .updated)
            try env.session.connectionChanged(window: env.session.generation, archive: "original")
            let response = DAVResponse(status: status, etag: status == 304 ? "\"one\"" : "\"two\"",
                data: status == 304 ? Data() : backup(seconds: 900, revision: "2026-02-01 11:00:00"))
            let fake = InterleavingTransport(response: response) {
                try await MainActor.run {
                    try env.allow(false)
                    try env.allow()
                }
            }
            let outcome = await env.run(fake)
            XCTAssertEqual(outcome, .cancelled)
            let summary = try await env.store.summary(account: env.account)
            XCTAssertEqual(summary.seconds, 3600)
            let logs = try await env.store.diagnostics(account: env.account)
            XCTAssertEqual(logs.first?.code, "SYNC_CANCELLED")
        }
    }

    @MainActor func testBackgroundCannotRaceOrCancelActiveManualTransfer() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        try env.allow()
        let fake = MockDAV([])
        let started = expectation(description: "manual in progress")
        let manual = Task {
            try await env.session.synchronize(window: env.session.generation, archive: "original", owner: UUID(),
                                              automatic: false, saved: true) {
                started.fulfill()
                try await Task.sleep(for: .milliseconds(250))
                return .notModified
            }
        }
        await fulfillment(of: [started], timeout: 2)
        let skipped = await env.run(fake)
        XCTAssertEqual(skipped, .skipped)
        env.session.stopBackgroundRefresh()
        let outcome = try await manual.value
        XCTAssertNotNil(outcome)
        let requests = await fake.captured()
        XCTAssertTrue(requests.isEmpty)
    }

    @MainActor func testBackgroundTimeoutHostAndConsentCancellationProtectImport() async throws {
        for mode in 0...2 {
            let env = try BackgroundFixture()
            defer { env.cleanup() }
            try env.allow()
            try env.channel.enable()
            let digest = try ReadingDigest(now: Date(), zone: .current, sourceSeconds: nil,
                                           sourceWords: nil, sourceBooks: nil, manualSeconds: nil)
            try env.channel.publish(digest)
            let started = expectation(description: "background \(mode)")
            let fake = InterleavingTransport(response: .init(status: 200, etag: "\"one\"", data: backup())) {
                started.fulfill()
                // Even a transport ignoring cancellation cannot commit a late response.
                try? await Task.sleep(for: .seconds(2))
            }
            let run = Task { await env.run(fake, deadline: mode == 0 ? .milliseconds(150) : .seconds(3)) }
            await fulfillment(of: [started], timeout: 2)
            if mode == 1 { run.cancel() }
            if mode == 2 { env.session.stopBackgroundRefresh() }
            let result = await run.value
            XCTAssertEqual(result, .cancelled)
            XCTAssertEqual(env.channel.status(now: digest.generatedAt), .available(digest))
            let summary = try await env.store.summary(account: env.account)
            XCTAssertEqual(summary.books, 0)
        }
    }

    @MainActor func testBackgroundRejectsPrivateBackupStopsDigestAndInvalidatesWindows() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        try env.allow()
        try env.channel.enable()
        let before = env.session.generation
        let fake = MockDAV([.init(status: 200, etag: "\"first\"", data: backup(privateFlag: 1))])
        let outcome = await env.run(fake)
        XCTAssertEqual(outcome, .failed)
        XCTAssertEqual(env.channel.status(), .disabled)
        XCTAssertNotEqual(env.session.generation, before)
        XCTAssertEqual(env.allowed, false)
        let hold = try await env.store.sourcePrivacyHold(account: env.account)
        XCTAssertNotNil(hold)
    }

    @MainActor func testBackgroundBudgetLimitsAndNoRetryForServerFailure() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        try env.allow()
        let oversized = zip([("manifest.json", Data(repeating: 65, count: 65_537))])
        let fake = MockDAV([.init(status: 503, etag: nil, data: Data()),
                            .init(status: 200, etag: "\"one\"", data: oversized)])
        let failure = await env.run(fake)
        XCTAssertEqual(failure, .failed)
        let requests = await fake.captured()
        XCTAssertEqual(requests.count, 1)
        try env.session.connectionChanged(window: env.session.generation, archive: "original")
        let limited = await env.run(fake)
        XCTAssertEqual(limited, .failed)
        let logs = try await env.store.diagnostics(account: env.account)
        XCTAssertEqual(logs.prefix(2).map(\.code), ["SYNC_BACKGROUND_LIMIT", "SYNC_SERVER_ERROR"])
    }
}

extension ReedenTests {
    @MainActor func testBackgroundLockDuringDownloadPreventsWrites() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        try env.allow()
        let blocked = InterleavingTransport(response: .init(status: 200, etag: "\"one\"", data: backup())) {
            await MainActor.run { env.locked = true }
        }
        let result = await env.run(blocked)
        XCTAssertEqual(result, .unavailable)
        let summary = try await env.store.summary(account: env.account)
        XCTAssertEqual(summary.books, 0)
        env.locked = false
        XCTAssertEqual(env.allowed, true)
    }

    @MainActor func testBackgroundRollbackAtCommitForImportAnd304() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        try env.allow()
        let settings = try XCTUnwrap(env.connection)
        let dav = try WebDAVReadOnly(root: XCTUnwrap(URL(string: settings.root)))
        let first = await env.run(MockDAV([.init(status: 200, etag: "\"one\"", data: backup())]))
        XCTAssertEqual(first, .updated)
        let fake = MockDAV([.init(status: 200, etag: "\"two\"",
                                  data: backup(seconds: 5000, revision: "2026-02-01 10:00:00")),
                            .init(status: 304, etag: "\"one\"", data: Data())])
        let sync = BackupSynchronizer(store: env.store, transport: fake)
        for _ in 0...1 {
            do {
                _ = try await sync.synchronizeChecked(dav: dav, segments: [settings.path], account: env.account,
                    credentials: nil, receiptScope: settings.receiptScope, forceDownload: false, progress: nil,
                    backgroundCheck: {}, commitCheck: { throw CancellationError() })
                XCTFail("Stale file accepted")
            } catch is CancellationError {}
        }
        let requests = await fake.captured()
        XCTAssertEqual(requests.map { $0.value(forHTTPHeaderField: "If-None-Match") }, ["\"one\"", "\"one\""])
        let logs = try await env.store.diagnostics(account: env.account)
        XCTAssertEqual(logs.map(\.code), ["SYNC_CANCELLED", "SYNC_CANCELLED", "SYNC_BACKGROUND_OK"])
        let summary = try await env.store.summary(account: env.account)
        XCTAssertEqual(summary.seconds, 3600)
    }

    @MainActor func testBackgroundSelectionChangeAtRemoteBoundaryDoesNotTouchEitherArchive() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        try env.allow()
        let location = env.location, account = env.account
        let coordinator = ArchiveRecoveryCoordinator(location: location, account: account)
        let fake = InterleavingTransport(response: .init(status: 200, etag: "\"one\"", data: backup())) {
            _ = try await coordinator.createEmptyArchive()
        }
        let result = await env.run(fake)
        XCTAssertEqual(result, .cancelled)
        XCTAssertEqual(env.allowed, false)
        let before = try await env.store.summary(account: account)
        let restored = try ReedenStore(path: location.activeURL().path, existingOnly: true)
        let after = try await restored.summary(account: account)
        XCTAssertEqual(before.books, 0)
        XCTAssertEqual(after.books, 0)
    }

    @MainActor func testBackgroundIncrementConflictCorrectionAndOlderRevision() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        try env.allow()
        let updated = backup(seconds: 2200, revision: "2026-02-01 12:00:00")
        let conflict = backup(seconds: 2300, revision: "2026-02-01 12:00:00")
        let older = backup(seconds: 900, revision: "2026-01-02 12:00:00")
        let mock = MockDAV([backup(), updated, conflict, older].enumerated().map {
            .init(status: 200, etag: "\"v\($0.offset)\"", data: $0.element)
        })
        for (index, expected) in [3600, 2200, 2200, 2200].enumerated() {
            try env.session.connectionChanged(window: env.session.generation, archive: "original")
            let result = await env.run(mock)
            XCTAssertEqual(result, index == 3 ? .unchanged : .updated)
            let summary = try await env.store.summary(account: env.account)
            XCTAssertEqual(summary.seconds, expected)
            XCTAssertEqual(summary.books, 1)
        }
        let logs = try await env.store.diagnostics(account: env.account)
        XCTAssertEqual(logs.map(\.updated), [0, 0, 1, 0])
        let pending = try await env.store.pendingConflicts(account: env.account)
        XCTAssertEqual(pending, 1)
        let requests = await mock.captured()
        XCTAssertEqual(requests.map { $0.value(forHTTPHeaderField: "If-None-Match") }, [nil, "\"v0\"", "\"v1\"", nil])
    }
}

extension ReedenTests {
    func testBackgroundRowBudgetEnforcedBeforeRowProjection() throws {
        let rows = (0...50_000).map {
            #"{"id":"\#($0)","title":"B","update_at":"2026-01-01 10:00:00"}"#
        }
        let books = Data(("[" + rows.joined(separator: ",") + "]").utf8)
        let tables = zip([("book.json", books), ("read_record.json", Data("[]".utf8))])
        let package = zip([("manifest.json", Data(#"{"format":"reeden_full_backup","version":1}"#.utf8)),
                           ("metadata.zip", tables)])
        XCTAssertLessThan(package.count, BookBackgroundWorker.maxBytes)
        XCTAssertThrowsError(try ReedenBackup.read(package, background: true)) { error in
            XCTAssertEqual(error as? ReedenError, .sizeLimit)
        }
    }
}


private final class TestConsent: @unchecked Sendable {
    let lock = NSLock()
    private var item: DAVConnectionSettings?
    init(_ item: DAVConnectionSettings?) { self.item = item }
    func replace(_ newValue: DAVConnectionSettings?) {
        lock.lock()
        defer { lock.unlock() }
        item = newValue
    }
    func read() -> DAVConnectionSettings? {
        lock.lock()
        defer { lock.unlock() }
        return item
    }
}

extension ReedenTests {
    @MainActor func testForegroundConsentRequiresExplicitFileBindingAndOldConnectionsRemainManual() async throws {
        let a = try BackgroundFixture(), b = try BackgroundFixture()
        defer { a.cleanup(); b.cleanup() }
        let initial = try XCTUnwrap(a.connection)
        let old = try DAVConnectionSettings(root: initial.root, path: initial.path, user: "", password: "",
                                            autoRefresh: true, refreshWhileOpen: true)
        let restored = try JSONDecoder().decode(DAVConnectionSettings.self, from: JSONEncoder().encode(old))
        XCTAssertFalse(try restored.allowsForegroundRefresh(at: a.location))
        let enabled = try old.settingForegroundRefresh(true, whileOpen: true, location: a.location)
        let current = try JSONDecoder().decode(DAVConnectionSettings.self, from: JSONEncoder().encode(enabled)).validated()
        XCTAssertTrue(try current.allowsForegroundRefresh(at: a.location))
        XCTAssertFalse(try current.allowsForegroundRefresh(at: b.location))
        XCTAssertFalse(try current.allowsBackgroundRefresh(at: a.location))
        let fake = MockDAV([.init(status: 200, etag: nil, data: backup())])
        for item in [restored, current] {
            let client = BackupSynchronizer(store: b.store, transport: fake)
            do {
                _ = try await client.synchronizeForeground(item, location: a.location, account: b.account, load: { _ in item })
                XCTFail("Unauthorized read")
            } catch is CancellationError {}
        }
        let requests = await fake.captured()
        XCTAssertTrue(requests.isEmpty)
        let client = BackupSynchronizer(store: a.store, transport: fake)
        _ = try await client.synchronize(dav: WebDAVReadOnly(root: XCTUnwrap(URL(string: restored.root))),
                                         segments: [restored.path], account: a.account, receiptScope: restored.receiptScope)
        let summary = try await a.store.summary(account: a.account)
        XCTAssertEqual(summary.seconds, 3600)
    }

    @MainActor func testForegroundRevocationDuringWriteOrRetryCannotCommitStaleContent() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        let cfg = try XCTUnwrap(env.connection).settingForegroundRefresh(true, whileOpen: true, location: env.location)
        let fresh = try cfg.settingForegroundRefresh(true, whileOpen: true, location: env.location)
        XCTAssertNotEqual(cfg.foregroundGrant, fresh.foregroundGrant)
        let live = TestConsent(cfg)
        let fake = MockDAV([.init(status: 200, etag: "\"first\"", data: backup()),
                            .init(status: 200, etag: "\"second\"", data: backup(seconds: 6300, revision: "2026-02-01 12:00:00")),
                            .init(status: 503, etag: nil, data: Data()),
                            .init(status: 304, etag: "\"first\"", data: Data())])
        let sync = BackupSynchronizer(store: env.store, transport: fake)
        _ = try await sync.synchronizeForeground(cfg, location: env.location, account: env.account, load: { _ in live.read() })
        do {
            _ = try await sync.synchronizeForeground(cfg, location: env.location, account: env.account,
                load: { _ in live.read() }, progress: { progress in
                    if case .applying = progress { live.replace(fresh) }
                })
            XCTFail("Accepted revoked grant during import")
        } catch is CancellationError {}
        do {
            _ = try await sync.synchronizeForeground(fresh, location: env.location, account: env.account,
                load: { _ in live.read() }, progress: { progress in
                    if case .retrying = progress { live.replace(nil) }
                })
            XCTFail("Retried after revocation")
        } catch is CancellationError {}
        let summary = try await env.store.summary(account: env.account)
        XCTAssertEqual(summary.seconds, 3600)
        let requests = await fake.captured()
        XCTAssertEqual(requests.count, 3)
        XCTAssertEqual(requests.last?.value(forHTTPHeaderField: "If-None-Match"), "\"first\"")
    }

    @MainActor func testBackgroundReloadAtCommitRejectsNewCredentialCycleFor200And304() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        try env.allow()
        let first = await env.run(MockDAV([.init(status: 200, etag: "\"one\"", data: backup())]))
        XCTAssertEqual(first, .updated)
        let cfg = try XCTUnwrap(env.connection)
        let fresh = try cfg.settingBackgroundRefresh(true, location: env.location)
        for status in [200, 304] {
            try env.session.connectionChanged(window: env.session.generation, archive: "original")
            let response = DAVResponse(status: status, etag: status == 304 ? "\"one\"" : "\"two\"",
                data: status == 304 ? Data() : backup(seconds: 900, revision: "2026-02-01 11:00:00"))
            let result = await BookBackgroundWorker.run(location: env.location, digest: env.channel, load: env.load,
                transport: MockDAV([response]), deadline: .seconds(4), commitLoad: { _ in fresh })
            XCTAssertEqual(result, .cancelled)
            let summary = try await env.store.summary(account: env.account)
            XCTAssertEqual(summary.seconds, 3600)
            let logs = try await env.store.diagnostics(account: env.account)
            XCTAssertEqual(logs.first?.code, "SYNC_CANCELLED")
        }
    }
}


extension ReedenTests {
    @MainActor func testCellularOptOutAppliesToForegroundAndBackgroundButNotExplicitRead() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        try env.allow()
        let original = try XCTUnwrap(env.connection)
        XCTAssertTrue(original.allowsCellularForAutomatic)
        let limited = try original.settingAutomaticCellularAccess(false)
            .settingForegroundRefresh(true, whileOpen: true, location: env.location)
        let settings = try JSONDecoder().decode(DAVConnectionSettings.self, from: JSONEncoder().encode(limited)).validated()
        XCTAssertFalse(settings.allowsCellularForAutomatic)
        XCTAssertTrue(try settings.allowsForegroundRefresh(at: env.location))
        XCTAssertTrue(try settings.allowsBackgroundRefresh(at: env.location))
        env.connection = settings
        let transfers = MockDAV([.init(status: 200, etag: "\"one\"", data: backup()),
                                 .init(status: 304, etag: "\"one\"", data: Data()),
                                 .init(status: 200, etag: "\"one\"", data: backup())])
        let background = await env.run(transfers)
        XCTAssertEqual(background, .updated)
        let client = BackupSynchronizer(store: env.store, transport: transfers)
        _ = try await client.synchronizeForeground(settings, location: env.location, account: env.account,
                                                   load: { _ in settings })
        _ = try await client.synchronizeSaved(settings, location: env.location, account: env.account,
                                              automatic: false, forceDownload: true, load: { _ in settings })
        let captured = await transfers.captured()
        XCTAssertEqual(captured.map(\.allowsCellularAccess), [false, false, true])
        XCTAssertEqual(captured.map { $0.value(forHTTPHeaderField: "If-None-Match") }, [nil, "\"one\"", nil])
    }

    @MainActor func testSavedManualRefreshRevokedMidWriteCannotReplaceCacheOrRecords() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        let settings = try XCTUnwrap(env.connection)
        let replacement = try settings.retainingScope(from: nil)
        let live = TestConsent(settings)
        let transfers = MockDAV([.init(status: 200, etag: "\"one\"", data: backup()),
                                 .init(status: 200, etag: "\"two\"", data: backup(seconds: 4700, revision: "2026-02-01 10:00:00")),
                                 .init(status: 304, etag: "\"one\"", data: Data())])
        let client = BackupSynchronizer(store: env.store, transport: transfers)
        _ = try await client.synchronizeSaved(settings, location: env.location, account: env.account,
                                              automatic: false, forceDownload: false, load: { _ in live.read() })
        do {
            _ = try await client.synchronizeSaved(settings, location: env.location, account: env.account,
                automatic: false, forceDownload: true, load: { _ in live.read() }, progress: { progress in
                    if case .applying = progress { live.replace(replacement) }
                })
            XCTFail("A fresh authorization must not revive an earlier manual read")
        } catch is CancellationError {}
        let summary = try await env.store.summary(account: env.account)
        XCTAssertEqual(summary.seconds, 3600)
        _ = try await client.synchronizeSaved(settings, location: env.location, account: env.account,
                                              automatic: false, forceDownload: false, load: { _ in settings })
        let captured = await transfers.captured()
        XCTAssertEqual(captured.map { $0.value(forHTTPHeaderField: "If-None-Match") }, [nil, nil, "\"one\""])
    }

    @MainActor func testChangingNetworkPolicyStopsPendingAutomaticReadBeforeCommit() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        let settings = try XCTUnwrap(env.connection).settingForegroundRefresh(true, whileOpen: false, location: env.location)
        let live = TestConsent(settings)
        let transfers = MockDAV([.init(status: 200, etag: "\"one\"", data: backup())])
        let client = BackupSynchronizer(store: env.store, transport: transfers)
        do {
            _ = try await client.synchronizeForeground(settings, location: env.location, account: env.account,
                load: { _ in live.read() }, progress: { progress in
                    if case .applying = progress { live.replace(settings.settingAutomaticCellularAccess(false)) }
                })
            XCTFail("Old cellular permission accepted")
        } catch is CancellationError {}
        let summary = try await env.store.summary(account: env.account)
        XCTAssertEqual(summary.books, 0)
    }
}

extension ReedenTests {
    @MainActor func testBackgroundDenialSurvivesRestartAndExplicitValidManualCheckResumesOnlyExistingConsent() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        try env.allow()
        let settings = try XCTUnwrap(env.connection).settingForegroundRefresh(true, whileOpen: true, location: env.location)
        env.connection = settings
        let network = MockDAV([.init(status: 401, etag: nil, data: Data()),
                               .init(status: 200, etag: "\"ok\"", data: backup())])
        let denied = await env.run(network)
        XCTAssertEqual(denied, .failed)
        XCTAssertEqual(env.allowed, false)
        XCTAssertTrue(try settings.automaticAccessPaused(at: env.location))
        XCTAssertFalse(try settings.automaticAccessPaused(at: env.location, account: "other"))
        XCTAssertTrue(try settings.allowsBackgroundRefresh(at: env.location))
        let different = try DAVConnectionSettings(root: settings.root, path: settings.path, user: "", password: "", autoRefresh: false)
        XCTAssertFalse(try different.automaticAccessPaused(at: env.location))
        try env.session.connectionChanged(window: env.session.generation, archive: "original")
        let skipped = await env.run(network)
        XCTAssertEqual(skipped, .skipped)
        let reopened = try ReedenStore(path: env.location.original.path)
        let client = BackupSynchronizer(store: reopened, transport: network)
        do {
            _ = try await client.synchronizeForeground(settings, location: env.location, account: env.account, load: { _ in settings })
            XCTFail("Paused server was contacted")
        } catch is CancellationError {}
        let attempts = await network.captured()
        XCTAssertEqual(attempts.count, 1)
        _ = try await client.synchronizeSaved(settings, location: env.location, account: env.account, automatic: false,
                                              forceDownload: false, load: { _ in settings })
        XCTAssertFalse(try settings.automaticAccessPaused(at: env.location))
        XCTAssertEqual(env.allowed, true)
        XCTAssertEqual(settings, env.connection)
        let requests = await network.captured()
        XCTAssertEqual(requests.count, 2)
    }

    @MainActor func testManualRevalidationRequiresCorrect304AndDoesNotGrantAutomaticAccess() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        let settings = try XCTUnwrap(env.connection)
        let network = MockDAV([.init(status: 200, etag: "\"ok\"", data: backup()),
                               .init(status: 403, etag: nil, data: Data()),
                               .init(status: 304, etag: "\"wrong\"", data: Data()),
                               .init(status: 304, etag: "\"ok\"", data: Data())])
        let client = BackupSynchronizer(store: env.store, transport: network)
        func read() async throws {
            _ = try await client.synchronizeSaved(settings, location: env.location, account: env.account,
                                                  automatic: false, forceDownload: false, load: { _ in settings })
        }
        try await read()
        do { try await read(); XCTFail() } catch BackupSyncError.httpStatus(403) {}
        XCTAssertTrue(try settings.automaticAccessPaused(at: env.location))
        do { try await read(); XCTFail() } catch BackupSyncError.unexpectedNotModified {}
        XCTAssertTrue(try settings.automaticAccessPaused(at: env.location))
        try await read()
        XCTAssertFalse(try settings.automaticAccessPaused(at: env.location))
        XCTAssertEqual(env.allowed, false)
        XCTAssertFalse(try settings.allowsForegroundRefresh(at: env.location))
        let summary = try await env.store.summary(account: env.account)
        XCTAssertEqual(summary.seconds, 3600)
    }

    @MainActor func testRevokedOrTransientErrorNeverPausesReplacementAuthorization() async throws {
        let env = try BackgroundFixture()
        defer { env.cleanup() }
        try env.allow()
        let cfg = try XCTUnwrap(env.connection)
        let fresh = try cfg.settingBackgroundRefresh(true, location: env.location)
        let late = await BookBackgroundWorker.run(location: env.location, digest: env.channel, load: env.load,
            transport: MockDAV([.init(status: 403, etag: nil, data: Data())]), deadline: .seconds(4),
            commitLoad: { _ in fresh })
        XCTAssertEqual(late, .cancelled)
        XCTAssertFalse(try cfg.automaticAccessPaused(at: env.location))
        try env.session.connectionChanged(window: env.session.generation, archive: "original")
        let failed = await env.run(MockDAV([.init(status: 503, etag: nil, data: Data())]))
        XCTAssertEqual(failed, .failed)
        XCTAssertFalse(try cfg.automaticAccessPaused(at: env.location))
        XCTAssertEqual(env.allowed, true)
    }
}
