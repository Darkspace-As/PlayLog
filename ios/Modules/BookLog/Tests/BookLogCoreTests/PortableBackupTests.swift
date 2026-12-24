import XCTest
@testable import BookLogCore

final class PortableBackupTests:XCTestCase {
    func testPortableBackupRoundTripAndReceiptsExcluded() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let original=try ReedenStore(path:dir.appendingPathComponent("live.sqlite").path),other=try ReedenStore(path:":memory:")
        _ = try await original.createWork(account:"a",title:"Original synthetic")
        let work=try await other.createWork(account:"a",title:"Recovered synthetic")
        _ = try await other.createPersonalNote(account:"a",workID:work.id,kind:.note,title:"Local note",body:"Synthetic content")
        _ = try await other.saveSmartShelf(account:"a",name:"Rule",query:"synthetic",filter:.all,sort:.title)
        _ = try await other.apply(ReedenPreview(rows:[]),account:"a",receipt:SyncReceipt(resource:"private-resource",etag:"private-etag"))
        let archive=try await other.exportPortableBackup(directory:dir);XCTAssertEqual(archive.pathExtension,"booklogbackup");XCTAssertTrue(try PortableBackup.isPackage(archive))
        let coordinator=ArchiveRecoveryCoordinator(location:BookArchiveLocation(original:dir.appendingPathComponent("live.sqlite")),account:"a")
        let preview=try await coordinator.prepare(from:archive,using:original);XCTAssertEqual(preview.personalWorks,1)
        let id=try await coordinator.activate(previewID:preview.id,using:original),location=BookArchiveLocation(original:dir.appendingPathComponent("live.sqlite"));XCTAssertEqual(try location.activeID(),id)
        let restored=try ReedenStore(path:location.activeURL().path),shelves=try await restored.smartShelves(account:"a"),notes=try await restored.personalNotes(account:"a",workID:work.id),receipt=try await restored.receipt(account:"a",resource:"private-resource"),unchanged=try await original.works(account:"a")
        XCTAssertEqual(shelves.count,1);XCTAssertEqual(notes.count,1);XCTAssertNil(receipt);XCTAssertEqual(unchanged.first?.title,"Original synthetic")
    }
    func testCorruptionTruncationTrailingDataAndFalseMagicRejected() async throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true);defer{try? FileManager.default.removeItem(at:dir)}
        let s=try ReedenStore(path:":memory:"),package=try await s.exportPortableBackup(directory:dir),original=try Data(contentsOf:package),bad=dir.appendingPathComponent("bad.booklogbackup")
        var corrupt=original;corrupt[corrupt.count-1] ^= 0x80;var extra=original;extra.append(0);var falseMagic=original;falseMagic[0]=0
        for variant in [corrupt,Data(original.dropLast()),extra,falseMagic] {try variant.write(to:bad);XCTAssertThrowsError(try PortableBackup.unpack(bad,directory:dir))}
        let names=try FileManager.default.contentsOfDirectory(atPath:dir.path);XCTAssertEqual(names.count,2) // original package directory and bad file only
    }
}
