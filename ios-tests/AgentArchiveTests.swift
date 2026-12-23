import XCTest
@testable import PlayLog

final class AgentArchiveTests:XCTestCase {
    private struct EncodedFixture:Decodable {let base64:String}
    private func fixture(_ label:String,root:URL) throws -> (URL,AgentReady) {
        let bundle=Bundle(for:AgentArchiveTests.self)
        let zipResource=try XCTUnwrap(bundle.url(forResource:"agent-"+label+".zip",withExtension:"json"))
        let encoded=try JSONDecoder().decode(EncodedFixture.self,from:Data(contentsOf:zipResource))
        let bytes=try XCTUnwrap(Data(base64Encoded:encoded.base64))
        let markerURL=try XCTUnwrap(bundle.url(forResource:"agent-"+label+".ready",withExtension:"json"))
        let marker=try AgentReady.parse(Data(contentsOf:markerURL))
        let path=root.appending(path:marker.filename)
        try bytes.write(to:path)
        return (path,marker)
    }
    func testRealProducerZipReadyAndExactDelta() async throws {
        let temp=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString,directoryHint:.isDirectory)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:temp)}
        let (full,ready)=try fixture("full",root:temp)
        let (delta,_)=try fixture("delta",root:temp)
        let zip=try AgentZIP(full)
        let manifest=try AgentCore().manifest(String(decoding:zip.json("manifest.json"),as:UTF8.self))
        let (digest,length)=try AgentZIP.hashFile(full)
        try ready.verify(manifest,sha:digest,bytes:length)
        let vault=AgentVault(root:temp.appending(path:"vault"))
        do {
            let unexpected=try await vault.prepareFile(delta)
            await vault.discard(unexpected)
            XCTFail("Delta without baseline accepted")
        } catch {}
        let preview=try await vault.prepareFile(full)
        XCTAssertEqual(preview.summary.sessions,1)
        XCTAssertEqual(preview.summary.saves,1)
        let before=try await vault.read()
        XCTAssertTrue(before.devices.isEmpty,"Preview never publishes")
        let first=try await vault.commit(preview)
        let firstArchive=try XCTUnwrap(first.devices[ready.device_id])
        XCTAssertEqual(firstArchive.sessions.count,1)
        XCTAssertTrue(firstArchive.assets.values.contains{$0.row.kind=="screenshot" && $0.row.thumbnail != nil && $0.row.object != nil})
        let p2=try await vault.prepareFile(delta)
        let second=try await vault.commit(p2)
        let device=try XCTUnwrap(second.devices[ready.device_id])
        XCTAssertEqual(device.sessions.count,2)
        XCTAssertEqual(device.sessions.values.reduce(Int64(0)){$0+$1.row.observed_run_ms},91001)
        XCTAssertEqual(device.save_versions.count,1)
        let repeatPreview=try await vault.prepareFile(full)
        XCTAssertTrue(repeatPreview.summary.duplicate)
        let repeated=try await vault.commit(repeatPreview)
        XCTAssertEqual(repeated.receipts.count,2)
        XCTAssertEqual(repeated.devices[ready.device_id]?.sessions.count,2)
        let game=try XCTUnwrap(device.gameList.first)
        let projection=try await MainActor.run {
            try AgentProjection.plan(device:ready.device_id,game:game,archive:device,existing:[],receipts:[])
        }
        XCTAssertEqual(projection.count,1,"Discontinuous 31001 ms never converted to fake wall time")
        XCTAssertEqual(projection.first.map{$0.end-$0.start},60)
        let again=try await MainActor.run {
            try AgentProjection.plan(device:ready.device_id,game:game,archive:device,existing:[],receipts:Set(projection.map(\.id)))
        }
        XCTAssertTrue(again.isEmpty)
    }
    func testMalformedZIPAndStalePreviewDoNotPublish() async throws {
        let temp=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString,directoryHint:.isDirectory)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:temp)}
        let (full,_)=try fixture("full",root:temp)
        let vault=AgentVault(root:temp.appending(path:"vault"))
        var bytes=try Data(contentsOf:full)
        bytes.append(0)
        let malformed=temp.appending(path:"malformed.zip")
        try bytes.write(to:malformed)
        XCTAssertThrowsError(try AgentZIP(malformed))
        let a=try await vault.prepareFile(full),b=try await vault.prepareFile(full)
        _=try await vault.commit(a)
        do {
            _=try await vault.commit(b)
            XCTFail("Stale preview accepted")
        } catch AgentImportError.stale {}
        await vault.discard(b)
        let current=try await vault.read()
        XCTAssertEqual(current.receipts.count,1)
    }
    func testMetadataJSONThenZIPKeepsSourcesAndPayload() async throws {
        let temp=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString,directoryHint:.isDirectory)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:temp)}
        let (full,ready)=try fixture("full",root:temp)
        let resource=try XCTUnwrap(Bundle(for:AgentArchiveTests.self).url(forResource:"agent-metadata",withExtension:"json"))
        let file=temp.appending(path:"metadata.json")
        try FileManager.default.copyItem(at:resource,to:file)
        let vault=AgentVault(root:temp.appending(path:"vault"))
        let json=try await vault.prepareFile(file)
        XCTAssertEqual(json.transport,"json")
        let first=try await vault.commit(json)
        XCTAssertEqual(first.devices[ready.device_id]?.sessions.count,2)
        let media=try XCTUnwrap(first.devices[ready.device_id]?.assets.values.first(where:{$0.row.kind=="screenshot"})?.row)
        XCTAssertNil(media.object)
        let p=try await vault.prepareFile(full)
        let mixed=try await vault.commit(p)
        XCTAssertEqual(mixed.devices[ready.device_id]?.sessions.count,2)
        XCTAssertNotNil(mixed.devices[ready.device_id]?.assets.values.first(where:{$0.row.kind=="screenshot"})?.row.object)
    }
    func testMarkerMustMatchAndNoUnsafeNames() throws {
        let temp=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString,directoryHint:.isDirectory)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:temp)}
        let (full,ready)=try fixture("full",root:temp)
        let m=try AgentCore().manifest(String(decoding:AgentZIP(full).json("manifest.json"),as:UTF8.self))
        XCTAssertThrowsError(try ready.verify(m,sha:String(repeating:"0",count:64),bytes:ready.bytes))
        XCTAssertFalse(agentEntryName("../manifest.json"))
        XCTAssertFalse(agentEntryName("objects/../../private"))
        XCTAssertFalse(agentEntryName("C:\\private\\file.png"))
    }
}
