import XCTest
@testable import BookLogCore

final class ReadingDigestTests: XCTestCase {
    private let tokyo = TimeZone(identifier:"Asia/Tokyo")!
    private let losAngeles = TimeZone(identifier:"America/Los_Angeles")!
    private func date(_ value:String)->Date { ISO8601DateFormatter().date(from:value)! }
    private func tempChannel() throws -> ReadingDigestChannel {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("booklog-digest-test-"+UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        addTeardownBlock { try? FileManager.default.removeItem(at:directory) }
        return ReadingDigestChannel(directory:directory)
    }
    private func digest(at now:Date,zone:TimeZone?=nil) throws->ReadingDigest {
        try ReadingDigest(now:now,zone:zone ?? tokyo,sourceSeconds:1800,sourceWords:1000,sourceBooks:1,manualSeconds:300)
    }
    func testConsentRequiredDisableAndIsolation() throws {
        let channel=try tempChannel(),other=try tempChannel(),now=date("2026-12-24T02:00:00Z"),value=try digest(at:now)
        XCTAssertEqual(channel.status(now:now,zone:tokyo),.disabled)
        XCTAssertThrowsError(try channel.publish(value)){XCTAssertEqual($0 as? ReadingDigestError,.disabled)}
        try channel.enable();XCTAssertTrue(channel.isEnabled());XCTAssertEqual(channel.status(now:now,zone:tokyo),.awaitingRefresh)
        try channel.publish(value);XCTAssertEqual(channel.status(now:now,zone:tokyo),.available(value))
        XCTAssertEqual(other.status(now:now,zone:tokyo),.disabled)
        try channel.disable();XCTAssertFalse(channel.isEnabled());XCTAssertEqual(channel.status(now:now,zone:tokyo),.disabled)
        XCTAssertThrowsError(try channel.publish(value))
        let data=try Data(contentsOf:channel.fileURL),raw=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
        XCTAssertNil(raw["digest"])
    }
    func testExpiryAtMidnightAndClockRollbackAndTravel() throws {
        let channel=try tempChannel(),now=date("2026-12-24T14:55:00Z"),value=try digest(at:now)
        XCTAssertEqual(value.day,"2026-12-24");XCTAssertEqual(value.expiresAt,date("2026-12-24T15:00:00Z"))
        try channel.enable();try channel.publish(value)
        XCTAssertEqual(channel.status(now:now.addingTimeInterval(-1),zone:tokyo),.stale)
        XCTAssertEqual(channel.status(now:now,zone:losAngeles),.stale)
        XCTAssertEqual(channel.status(now:value.expiresAt,zone:tokyo),.stale)
        let daytime=try digest(at:date("2026-12-24T03:00:00Z"))
        XCTAssertEqual(daytime.expiresAt.timeIntervalSince(daytime.generatedAt),ReadingDigest.maximumAge)
        XCTAssertFalse(daytime.isFresh(now:daytime.expiresAt,zone:tokyo))
        // Spring-forward day uses the actual local midnight, not an arbitrary 24-hour interval.
        let dst=try digest(at:date("2026-03-09T06:55:00Z"),zone:losAngeles)
        XCTAssertEqual(dst.day,"2026-03-08");XCTAssertEqual(dst.expiresAt,date("2026-03-09T07:00:00Z"))
    }
    func testInvalidFileVersionSizeSymlinkAndTamperedSnapshot() throws {
        let channel=try tempChannel(),now=date("2026-12-24T03:00:00Z"),value=try digest(at:now)
        try channel.enable();try channel.publish(value)
        let original=try Data(contentsOf:channel.fileURL)
        var obj=try XCTUnwrap(JSONSerialization.jsonObject(with:original) as? [String:Any])
        obj["version"]=99;try JSONSerialization.data(withJSONObject:obj).write(to:channel.fileURL)
        XCTAssertEqual(channel.status(now:now,zone:tokyo),.invalid);XCTAssertFalse(channel.isEnabled())
        obj["version"]=1;var d=try XCTUnwrap(obj["digest"] as? [String:Any]);d["sourceSeconds"] = -1;obj["digest"]=d
        try JSONSerialization.data(withJSONObject:obj).write(to:channel.fileURL)
        XCTAssertEqual(channel.status(now:now,zone:tokyo),.invalid)
        try Data(repeating:0,count:4097).write(to:channel.fileURL)
        XCTAssertEqual(channel.status(now:now,zone:tokyo),.invalid)
        try FileManager.default.removeItem(at:channel.fileURL)
        let target=channel.fileURL.deletingLastPathComponent().appendingPathComponent("other-file")
        try original.write(to:target);try FileManager.default.createSymbolicLink(at:channel.fileURL,withDestinationURL:target)
        XCTAssertEqual(channel.status(now:now,zone:tokyo),.invalid)
    }
    func testSuspendClearsDataWithoutGrantingConsent() throws {
        let channel=try tempChannel(),now=date("2026-12-24T03:00:00Z"),value=try digest(at:now)
        try channel.suspend();XCTAssertEqual(channel.status(now:now,zone:tokyo),.disabled)
        try channel.enable();try channel.publish(value);try channel.suspend()
        XCTAssertTrue(channel.isEnabled());XCTAssertEqual(channel.status(now:now,zone:tokyo),.awaitingRefresh)
        let text=try String(contentsOf:channel.fileURL,encoding:.utf8);XCTAssertFalse(text.contains("sourceSeconds"))
    }
    private func row(_ kind:String,_ id:String,_ book:String?=nil,_ day:String?=nil,_ seconds:Int?=nil,_ words:Int?=nil,_ hour:Int?=nil,_ title:String?=nil) -> SourceRow {
        SourceRow(table:kind,id:id,revision:"2026-12-24 01:00:00",payload:"{}",bookID:book,day:day,hour:hour,seconds:seconds,words:words,title:title,author:title.map{_ in "Private synthetic author"},progress:nil,finish:nil)
    }
    func testSourceDayAndManualZoneIsolationAndNoPrivateFields() async throws {
        let s=try ReedenStore(path:":memory:"),now=date("2026-12-24T03:00:00Z")
        let preview=ReedenPreview(rows:[row("book","b",nil,nil,nil,nil,nil,"Private synthetic title"),row("read_record","d","b","2026-12-24",1800,3000),row("read_record_hourly","h","b","2026-12-24",1200,2500,9),row("read_record","old","b","2026-12-23",500,400)])
        _ = try await s.apply(preview,account:"synthetic-account-a");_ = try await s.apply(preview,account:"synthetic-account-b")
        let w=try await s.createWork(account:"synthetic-account-a",title:"Local private title"),e=try await s.createEdition(account:"synthetic-account-a",workID:w.id,label:"Local private edition"),r=try await s.startRound(account:"synthetic-account-a",editionID:e.id,day:"2026-12-23")
        _ = try await s.addManualEntry(account:"synthetic-account-a",entry:.init(runID:r.id,day:"2026-12-24",zone:"Asia/Tokyo",seconds:900))
        _ = try await s.addManualEntry(account:"synthetic-account-a",entry:.init(runID:r.id,day:"2026-12-24",zone:"America/Los_Angeles",seconds:300))
        let value=try await s.readingDigest(account:"synthetic-account-a",now:now,zone:tokyo)
        XCTAssertEqual(value.sourceSeconds,1800);XCTAssertEqual(value.sourceWords,3000);XCTAssertEqual(value.sourceBooks,1);XCTAssertEqual(value.manualSeconds,900)
        let other=try await s.readingDigest(account:"synthetic-account-b",now:now,zone:tokyo);XCTAssertEqual(other.sourceSeconds,1800);XCTAssertNil(other.manualSeconds)
        let absent=try await s.readingDigest(account:"unconnected",now:now,zone:tokyo);XCTAssertNil(absent.sourceSeconds);XCTAssertNil(absent.sourceBooks);XCTAssertNil(absent.manualSeconds)
        let channel=try tempChannel();try channel.enable();try channel.publish(value)
        let json=try String(contentsOf:channel.fileURL,encoding:.utf8)
        XCTAssertFalse(json.contains("Private"));XCTAssertFalse(json.contains("synthetic-account"));XCTAssertFalse(json.contains("Local private"))
        XCTAssertTrue(value.shortcutText.contains("30 分钟"));XCTAssertTrue(value.shortcutText.contains("15 分钟"))
    }
    func testExplicitZeroDiffersFromMissing() throws {
        let now=date("2026-12-24T03:00:00Z")
        let zero=try ReadingDigest(now:now,zone:tokyo,sourceSeconds:0,sourceWords:0,sourceBooks:0,manualSeconds:nil)
        let unknown=try ReadingDigest(now:now,zone:tokyo,sourceSeconds:nil,sourceWords:nil,sourceBooks:nil,manualSeconds:nil)
        XCTAssertNotEqual(zero,unknown);XCTAssertTrue(zero.shortcutText.contains("0 分钟"));XCTAssertTrue(unknown.shortcutText.contains("暂无来源记录"))
        XCTAssertThrowsError(try ReadingDigest(now:now,zone:tokyo,sourceSeconds:nil,sourceWords:1,sourceBooks:1,manualSeconds:nil))
    }
}

extension ReadingDigestTests {
    func testArchiveSwitchAndBackupDoNotTransferConsent() async throws {
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:directory)}
        let origin=directory.appendingPathComponent("Original.sqlite"),store=try ReedenStore(path:origin.path)
        let now=date("2026-12-24T03:00:00Z"),value=try digest(at:now)
        let channel=ReadingDigestChannel(directory:directory.appendingPathComponent("Automation",isDirectory:true))
        try channel.enable();try channel.publish(value)
        let backup=try await store.exportPortableBackup(directory:directory)
        let coordinator=ArchiveRecoveryCoordinator(location:BookArchiveLocation(original:origin),account:"a")
        let preview=try await coordinator.prepare(from:backup,using:store)
        // Containing app revokes consent before it changes the selected archive.
        try channel.disable();let newID=try await coordinator.activate(previewID:preview.id,using:store)
        XCTAssertNotEqual(newID,"original");XCTAssertEqual(channel.status(now:now,zone:tokyo),.disabled)
        let stagedURL=try BookArchiveLocation(original:origin).databaseURL(id:newID)
        let restoredChannel=ReadingDigestChannel(directory:stagedURL.deletingLastPathComponent().appendingPathComponent("Automation",isDirectory:true))
        XCTAssertEqual(restoredChannel.status(now:now,zone:tokyo),.disabled)
        XCTAssertFalse(FileManager.default.fileExists(atPath:restoredChannel.fileURL.path))
        try await coordinator.switchTo("original");XCTAssertEqual(channel.status(now:now,zone:tokyo),.disabled)
    }
}

extension ReadingDigestTests {
    func testUnexpectedPrivateFieldsAreRejectedAndReenableClearsOldValues() throws {
        let channel=try tempChannel(),now=date("2026-12-24T03:00:00Z"),value=try digest(at:now)
        try channel.enable();try channel.publish(value)
        let bytes=try Data(contentsOf:channel.fileURL)
        var envelope=try XCTUnwrap(JSONSerialization.jsonObject(with:bytes) as? [String:Any])
        var fields=try XCTUnwrap(envelope["digest"] as? [String:Any]);fields["title"]="SYNTHETIC PRIVATE"
        envelope["digest"]=fields;try JSONSerialization.data(withJSONObject:envelope).write(to:channel.fileURL)
        XCTAssertEqual(channel.status(now:now,zone:tokyo),.invalid);XCTAssertFalse(channel.isEnabled())
        try bytes.write(to:channel.fileURL);envelope=try XCTUnwrap(JSONSerialization.jsonObject(with:bytes) as? [String:Any]);envelope["account"]="synthetic"
        try JSONSerialization.data(withJSONObject:envelope).write(to:channel.fileURL);XCTAssertEqual(channel.status(now:now,zone:tokyo),.invalid)
        try channel.enable();XCTAssertEqual(channel.status(now:now,zone:tokyo),.awaitingRefresh)
        XCTAssertFalse(try String(contentsOf:channel.fileURL,encoding:.utf8).contains("SYNTHETIC PRIVATE"))
    }
}
