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
    func testUnbackedCursorBlocksIncrementalPreviewWithoutChangingIndex() async throws {
        let temp=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:temp)}
        let (full,ready)=try fixture("full",root:temp)
        let (delta,_)=try fixture("delta",root:temp)
        let root=temp.appendingPathComponent("vault")
        let vault=AgentVault(root:root)
        let first=try await vault.prepareFile(full)
        _=try await vault.commit(first)
        let index=root.appendingPathComponent("index.json")
        let original=try Data(contentsOf:index)
        var changed=try XCTUnwrap(try JSONSerialization.jsonObject(with:original) as? [String:Any])
        changed["cursors"]=[ready.device_id+":"+ready.scope_sha256:ready.through_cursor+1]
        let bad=try JSONSerialization.data(withJSONObject:changed)
        try bad.write(to:index)
        do {
            let rejected=try await vault.prepareFile(delta)
            await vault.discard(rejected)
            XCTFail("Incremental preview accepted a cursor not backed by a receipt")
        } catch AgentImportError.invalid(_) {}
        XCTAssertEqual(try Data(contentsOf:index),bad)
        try original.write(to:index)
        let repaired=try await vault.prepareFile(delta)
        await vault.discard(repaired)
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

    func testFolderOrderGapAndDuplicates() throws {
        let temp=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString,directoryHint:.isDirectory)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:temp)}
        let (_,full)=try fixture("full",root:temp)
        let (_,delta)=try fixture("delta",root:temp)
        let base=AgentFolderItem(relative:"a",ready:full)
        let next=AgentFolderItem(relative:"b",ready:delta)
        let copy=AgentFolderItem(relative:"c",ready:full)
        let listed=AgentFolderListing([next,copy,base],pending:0)
        XCTAssertEqual(listed.items.map{ $0.packageKey },[base.packageKey,next.packageKey])
        XCTAssertEqual(listed.duplicates,1)
        let grouped=try XCTUnwrap(listed.items.first)
        let fallback=try grouped.verifiedSource(read:{(temp.appendingPathComponent($0),full)},
                                               exists:{$0.lastPathComponent=="c"})
        XCTAssertEqual(fallback.0.lastPathComponent,"c")
        XCTAssertThrowsError(try grouped.verifiedSource(read:{(temp.appendingPathComponent($0),$0=="c" ? delta:full)},
                                                       exists:{_ in true}))
        XCTAssertEqual(AgentFolderReceiptState.resolve(nil,marker:delta),.needsHistory)
        XCTAssertEqual(AgentFolderReceiptState.resolve(nil,marker:delta,cursor:full.through_cursor),.new)
        let changed=AgentReady(format:full.format,device_id:full.device_id,package_id:full.package_id,
                               filename:full.filename,sha256:delta.sha256,bytes:full.bytes,scope_sha256:full.scope_sha256,
                               from_cursor:full.from_cursor,through_cursor:full.through_cursor)
        let bad=AgentFolderListing([base,AgentFolderItem(relative:"other",ready:changed),next],pending:0)
        XCTAssertEqual(bad.conflicts,1)
        XCTAssertEqual(bad.items.map{$0.packageKey},[next.packageKey])
    }

    func testFolderReceiptDistinguishesJSONAndZIP() throws {
        let temp=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString,directoryHint:.isDirectory)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:temp)}
        let (_,marker)=try fixture("full",root:temp)
        let meta=AgentReceipt(sha256:nil,json_sha256:String(repeating:"1",count:64),cursor:marker.through_cursor,scope:marker.scope_sha256)
        let zip=AgentReceipt(sha256:marker.sha256,json_sha256:nil,cursor:marker.through_cursor,scope:marker.scope_sha256)
        let wrong=AgentReceipt(sha256:String(repeating:"0",count:64),json_sha256:nil,cursor:marker.through_cursor,scope:marker.scope_sha256)
        let wrongScope=AgentReceipt(sha256:nil,json_sha256:String(repeating:"1",count:64),cursor:marker.through_cursor,scope:String(repeating:"f",count:64))
        XCTAssertEqual(AgentFolderReceiptState.resolve(nil,marker:marker),.new)
        XCTAssertEqual(AgentFolderReceiptState.resolve(meta,marker:marker),.metadataOnly)
        XCTAssertEqual(AgentFolderReceiptState.resolve(zip,marker:marker),.received)
        XCTAssertEqual(AgentFolderReceiptState.resolve(wrong,marker:marker),.conflict)
        XCTAssertEqual(AgentFolderReceiptState.resolve(wrongScope,marker:marker),.conflict)
    }

    func testVaultBackupInspectionAndMissingObjectRepair() async throws {
        let temp=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString,directoryHint:.isDirectory)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:temp)}
        let (full,_)=try fixture("full",root:temp)
        let root=temp.appending(path:"vault"),vault=AgentVault(root:root)
        let preview=try await vault.prepareFile(full)
        let index=try await vault.commit(preview)
        let refs=try AgentVaultInventory(index).references
        XCTAssertFalse(refs.isEmpty)
        let original=try Data(contentsOf:root.appending(path:"index.json"))
        let first=try await vault.audit()
        XCTAssertEqual(first.verified,refs.count)
        XCTAssertTrue(first.complete)
        let name=try await vault.exportBackup(to:temp)
        let folder=temp.appending(path:name)
        XCTAssertEqual(try Data(contentsOf:folder.appending(path:"index.json")),original)
        let manifest=try JSONDecoder().decode(AgentBackupManifest.self,from:Data(contentsOf:folder.appending(path:"backup.json")))
        XCTAssertEqual(Set(manifest.objects.map(\.digest)),Set(refs.keys))
        let digest=try XCTUnwrap(refs.keys.sorted().first)
        let object=try XCTUnwrap(vault.objectURL(digest))
        let payload=try Data(contentsOf:object)
        try FileManager.default.removeItem(at:object)
        let audit=try await vault.audit()
        XCTAssertEqual(audit.missing,1)
        XCTAssertFalse(audit.complete)
        let inspection=try await vault.inspectBackup(folder)
        XCTAssertTrue(inspection.matchesLocal)
        XCTAssertEqual(inspection.missingLocal,1)
        let repaired=try await vault.repairBackup(folder,expected:inspection)
        XCTAssertEqual(repaired,1)
        XCTAssertEqual(try Data(contentsOf:object),payload)
        XCTAssertEqual(try Data(contentsOf:root.appending(path:"index.json")),original)
        let final=try await vault.audit()
        XCTAssertTrue(final.complete)
        // Corruption is not classified as missing and must never be overwritten.
        let bad=Data("corrupt".utf8)
        try bad.write(to:object)
        let invalid=try await vault.audit()
        XCTAssertEqual(invalid.invalid,1)
        let corrupt=try await vault.inspectBackup(folder)
        XCTAssertEqual(corrupt.missingLocal,0)
        let noChange=try await vault.repairBackup(folder,expected:corrupt)
        XCTAssertEqual(noChange,0)
        XCTAssertEqual(try Data(contentsOf:object),bad)
        // Another vault can inspect but cannot install this foreign index.
        let foreign=AgentVault(root:temp.appending(path:"other-vault"))
        let outside=try await foreign.inspectBackup(folder)
        XCTAssertFalse(outside.matchesLocal)
        do {
            _=try await foreign.repairBackup(folder,expected:outside)
            XCTFail("Foreign ledger accepted")
        }catch AgentImportError.stale {}
        let foreignIndex=try await foreign.read()
        XCTAssertTrue(foreignIndex.devices.isEmpty)
    }

    func testVaultBackupRejectsChangedFilesAndStaleIndex() async throws {
        let temp=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString,directoryHint:.isDirectory)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:temp)}
        let (full,_)=try fixture("full",root:temp)
        let (delta,_)=try fixture("delta",root:temp)
        let root=temp.appending(path:"vault"),vault=AgentVault(root:root)
        let p=try await vault.prepareFile(full)
        _=try await vault.commit(p)
        let folder=temp.appending(path:try await vault.exportBackup(to:temp))
        let inspected=try await vault.inspectBackup(folder)
        let entry=try XCTUnwrap(inspected.manifest.objects.first)
        let file=folder.appending(path:"objects").appending(path:entry.digest)
        let before=try Data(contentsOf:file)
        let local=try XCTUnwrap(vault.objectURL(entry.digest))
        try FileManager.default.removeItem(at:local)
        try Data("tampered".utf8).write(to:file)
        do {
            _=try await vault.repairBackup(folder,expected:inspected)
            XCTFail("Corrupt backup accepted")
        }catch {}
        XCTAssertFalse(FileManager.default.fileExists(atPath:local.path))
        try before.write(to:file)
        let repaired=try await vault.repairBackup(folder,expected:inspected)
        XCTAssertEqual(repaired,1)
        let next=try await vault.prepareFile(delta)
        _=try await vault.commit(next)
        do {
            _=try await vault.repairBackup(folder,expected:inspected)
            XCTFail("Stale local index accepted")
        }catch AgentImportError.stale {}
        let latest=try await vault.read()
        XCTAssertEqual(latest.receipts.count,2)
    }


    func testBackupManifestRejectsMissingDuplicateAndOversizedObjects() throws {
        let a=String(repeating:"a",count:64),b=String(repeating:"b",count:64)
        let refs=[a:AgentObjectReference(digest:a,bytes:24,limit:1024*1024*1024),
                  b:AgentObjectReference(digest:b,bytes:nil,limit:524288)]
        let objects=[AgentBackupObject(digest:a,bytes:24),AgentBackupObject(digest:b,bytes:10)]
        let valid=AgentBackupManifest(indexSHA:a,indexBytes:100,objects:objects)
        XCTAssertNoThrow(try valid.validated(references:refs))
        XCTAssertEqual(valid.totalBytes,134)
        XCTAssertEqual(try JSONDecoder().decode(AgentBackupManifest.self,from:JSONEncoder().encode(valid)),valid)
        XCTAssertThrowsError(try AgentBackupManifest(indexSHA:a,indexBytes:100,objects:[objects[0]]).validated(references:refs))
        XCTAssertThrowsError(try AgentBackupManifest(indexSHA:a,indexBytes:100,objects:objects+[objects[0]]).validated(references:refs))
        XCTAssertThrowsError(try AgentBackupManifest(indexSHA:a,indexBytes:100,objects:[AgentBackupObject(digest:a,bytes:25),objects[1]]).validated(references:refs))
        XCTAssertThrowsError(try AgentBackupManifest(indexSHA:a,indexBytes:100,objects:[objects[0],AgentBackupObject(digest:b,bytes:524289)]).validated(references:refs))
        XCTAssertThrowsError(try AgentBackupManifest(indexSHA:"../index.json",indexBytes:100,objects:objects).validated(references:refs))
        var future=valid;future.version=2
        XCTAssertThrowsError(try future.validated(references:refs))
        let large=Dictionary(uniqueKeysWithValues:(0..<9).map{n in
            let digest=String(format:"%064x",n)
            return (digest,AgentObjectReference(digest:digest,bytes:1073741824,limit:1073741824))
        })
        XCTAssertThrowsError(try AgentBackupManifest(indexSHA:a,indexBytes:100,objects:large.keys.map{AgentBackupObject(digest:$0,bytes:1073741824)}).validated(references:large))
    }


    func testEmptyVaultRestorePreservesLedgerAndReceipts() async throws {
        let temp=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString,directoryHint:.isDirectory)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:temp)}
        let (full,ready)=try fixture("full",root:temp)
        let (delta,_)=try fixture("delta",root:temp)
        let sourceRoot=temp.appending(path:"source"),source=AgentVault(root:sourceRoot)
        let fullPreview=try await source.prepareFile(full)
        _=try await source.commit(fullPreview)
        let deltaPreview=try await source.prepareFile(delta)
        _=try await source.commit(deltaPreview)
        let name=try await source.exportBackup(to:temp)
        let folder=temp.appending(path:name)
        let targetRoot=temp.appending(path:"target"),target=AgentVault(root:targetRoot)
        let inspection=try await target.inspectBackup(folder)
        XCTAssertTrue(inspection.canRestore)
        XCTAssertFalse(inspection.matchesLocal)
        XCTAssertEqual(inspection.sessions,2)
        XCTAssertEqual(inspection.receipts,2)
        let before=try await target.read()
        XCTAssertTrue(before.devices.isEmpty)
        let restored=try await target.restoreBackup(folder,expected:inspection)
        XCTAssertEqual(restored.devices[ready.device_id]?.sessions.count,2)
        XCTAssertEqual(restored.receipts.count,2)
        XCTAssertEqual(try Data(contentsOf:sourceRoot.appending(path:"index.json")),try Data(contentsOf:targetRoot.appending(path:"index.json")))
        let audit=try await target.audit()
        XCTAssertTrue(audit.complete)
        let repeated=try await target.prepareFile(delta)
        XCTAssertTrue(repeated.summary.duplicate)
        _=try await target.commit(repeated)
        do {
            _=try await target.restoreBackup(folder,expected:inspection)
            XCTFail("Existing index was replaced")
        }catch AgentImportError.stale {}
    }

    func testEmptyVaultRestoreRejectsChangedPayloadAndExistingIndex() async throws {
        let temp=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString,directoryHint:.isDirectory)
        try FileManager.default.createDirectory(at:temp,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:temp)}
        let (full,_)=try fixture("full",root:temp)
        let source=AgentVault(root:temp.appending(path:"source"))
        let p=try await source.prepareFile(full)
        _=try await source.commit(p)
        let folder=temp.appending(path:try await source.exportBackup(to:temp))
        let root=temp.appending(path:"target"),target=AgentVault(root:root)
        let inspected=try await target.inspectBackup(folder)
        let object=try XCTUnwrap(inspected.manifest.objects.first)
        let file=folder.appending(path:"objects").appending(path:object.digest)
        let bytes=try Data(contentsOf:file)
        try Data("tampered".utf8).write(to:file)
        do {
            _=try await target.restoreBackup(folder,expected:inspected)
            XCTFail("Altered payload was accepted")
        }catch {}
        XCTAssertFalse(FileManager.default.fileExists(atPath:root.appending(path:"index.json").path))
        try bytes.write(to:file)
        let p2=try await target.prepareFile(full)
        _=try await target.commit(p2)
        let original=try Data(contentsOf:root.appending(path:"index.json"))
        do {
            _=try await target.restoreBackup(folder,expected:inspected)
            XCTFail("Existing index was overwritten")
        }catch AgentImportError.stale {}
        XCTAssertEqual(try Data(contentsOf:root.appending(path:"index.json")),original)
    }


    func testProjectionReceiptBackupLegacyFormatAndAppendOnlyRestore() throws {
        let root=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString,directoryHint:.isDirectory)
        defer {try? FileManager.default.removeItem(at:root)}
        let store=ProjectionReceiptStore(url:root.appending(path:"receipts.json"))
        let a="agent-"+String(repeating:"a",count:64),b="agent-"+String(repeating:"b",count:64)
        XCTAssertTrue(try store.read().isEmpty)
        XCTAssertEqual(try store.append([a]),1)
        XCTAssertEqual(try JSONDecoder().decode([String].self,from:Data(contentsOf:store.url)),[a])
        let baseline=try store.read()
        let packet=try ProjectionReceiptBackup.decode(ProjectionReceiptBackup.make([a,b]).encode())
        XCTAssertEqual(packet.ids,[a,b])
        XCTAssertEqual(try store.append(Set(packet.ids),expected:baseline),1)
        XCTAssertEqual(try store.append(Set(packet.ids)),0)
        XCTAssertThrowsError(try store.append([],expected:baseline))
        XCTAssertEqual(try store.read(),[a,b])
        let bad=Data("invalid".utf8)
        try bad.write(to:store.url)
        XCTAssertThrowsError(try store.append([a]))
        XCTAssertEqual(try Data(contentsOf:store.url),bad)
    }

    func testProjectionReceiptValidationAndDeletionEvidence() throws {
        let root=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString,directoryHint:.isDirectory)
        defer {try? FileManager.default.removeItem(at:root)}
        let store=ProjectionReceiptStore(url:root.appending(path:"receipts.json"))
        let a="agent-"+String(repeating:"a",count:64),b="agent-"+String(repeating:"b",count:64)
        let row=Session(id:a,title:"Fixture",platform:"Steam",device:"PC",start:1,end:2,rev:1)
        var removed=row;removed.deleted=true
        var absent=removed;absent.id=b
        try store.rememberRemoved([removed,absent],existing:[row])
        XCTAssertEqual(try store.read(),[a])
        XCTAssertEqual(try store.snapshot(existing:[]),[a])
        XCTAssertThrowsError(try ProjectionReceiptBackup.checked([a,a]))
        XCTAssertThrowsError(try ProjectionReceiptBackup.checked(["agent-"+String(repeating:"A",count:64)]))
        XCTAssertThrowsError(try ProjectionReceiptBackup.checked(["manual-row"]))
        XCTAssertThrowsError(try ProjectionReceiptBackup.decode(Data(repeating:0,count:ProjectionReceiptBackup.limit+1)))
        var future=try ProjectionReceiptBackup.make([a]);future.version=2
        XCTAssertThrowsError(try ProjectionReceiptBackup.decode(JSONEncoder().encode(future)))
        let wire=try JSONSerialization.jsonObject(with:ProjectionReceiptBackup.make([a]).encode()) as! [String:Any]
        var extra=wire;extra["rows"]=[]
        XCTAssertThrowsError(try ProjectionReceiptBackup.decode(JSONSerialization.data(withJSONObject:extra)))
    }

    func testRestoredProjectionReceiptBlocksPCReprojectionNotExplicitMobileImport() async throws {
        let root=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString,directoryHint:.isDirectory)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:root)}
        let (full,ready)=try fixture("full",root:root)
        let vault=AgentVault(root:root.appending(path:"vault"))
        let preview=try await vault.prepareFile(full)
        let index=try await vault.commit(preview)
        let archive=try XCTUnwrap(index.devices[ready.device_id])
        let game=try XCTUnwrap(archive.gameList.first)
        let rows=try await MainActor.run {
            try AgentProjection.plan(device:ready.device_id,game:game,archive:archive,existing:[],receipts:[])
        }
        XCTAssertFalse(rows.isEmpty)
        let store=ProjectionReceiptStore(url:root.appending(path:"receipts.json"))
        let packet=try ProjectionReceiptBackup.decode(ProjectionReceiptBackup.make(Set(rows.map(\.id))).encode())
        try store.append(Set(packet.ids))
        let known=try store.read()
        let repeated=try await MainActor.run {
            try AgentProjection.plan(device:ready.device_id,game:game,archive:archive,existing:[],receipts:known)
        }
        XCTAssertTrue(repeated.isEmpty)
        // Receipt-only restore never acts like a deletion instruction. A
        // separate explicit mobile restore may still recover actual rows.
        let device=UUID()
        let personal=PersonalBundle(profiles:[],shelves:[])
        let incoming=MobileTransfer(device:device,accounts:[],rows:rows.map{var row=$0;row.rev=1;return row},personal:personal)
        let current=MobileTransfer(device:UUID(),accounts:[],rows:[],personal:personal)
        let book=AccountLedger.Book(version:1,revision:0,accounts:[])
        let merge=try TransferMerge(incoming,current:current,book:book,previous:nil)
        XCTAssertEqual(Set(merge.events.map(\.id)),known)
    }


    func testProjectionReceiptBoundsAndSymlinkProtection() throws {
        let root=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString,directoryHint:.isDirectory)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:root)}
        let ids=Set((0..<ProjectionReceiptBackup.maxIDs).map{"agent-"+String(format:"%064x",$0)})
        let data=try ProjectionReceiptBackup.make(ids).encode()
        XCTAssertEqual(try ProjectionReceiptBackup.decode(data).ids.count,ProjectionReceiptBackup.maxIDs)
        XCTAssertThrowsError(try ProjectionReceiptBackup.combined(ids,["agent-"+String(repeating:"a",count:64)]))
        let store=ProjectionReceiptStore(url:root.appending(path:"receipts.json"))
        let missing=root.appending(path:"missing.json")
        try FileManager.default.createSymbolicLink(at:store.url,withDestinationURL:missing)
        XCTAssertThrowsError(try store.append(["agent-"+String(repeating:"b",count:64)]))
        let attributes=try FileManager.default.attributesOfItem(atPath:store.url.path)
        XCTAssertEqual(attributes[.type] as? FileAttributeType,.typeSymbolicLink)
        XCTAssertFalse(FileManager.default.fileExists(atPath:missing.path))
    }

}
