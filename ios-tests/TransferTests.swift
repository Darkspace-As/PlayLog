import XCTest
@testable import PlayLog

final class TransferTests:XCTestCase {
    let device=UUID()
    func packet(_ rows:[Session]=[],accounts:[BrowserProfile]=[]) -> MobileTransfer {
        MobileTransfer(device:device,accounts:accounts.map(PortableAccount.init),rows:rows,personal:PersonalBundle(profiles:[],shelves:[]))
    }
    func testDuplicateSelectionsAndLocalProductIDsAreRejectedBeforeMerge() throws {
        var account=BrowserProfile(site:.steam,alias:"Steam1",id:UUID())
        let game=Candidate(title:"One",appId:"42",cover:"")
        try account.receive([game,Candidate(title:"Two",appId:"43",cover:"")])
        let good=packet(accounts:[account])
        var raw=try XCTUnwrap(try JSONSerialization.jsonObject(with:good.encode()) as? [String:Any])
        var entries=try XCTUnwrap(raw["accounts"] as? [[String:Any]])
        entries[0]["selected"]=[game.id,game.id]
        raw["accounts"]=entries
        XCTAssertThrowsError(try MobileTransfer.decode(JSONSerialization.data(withJSONObject:raw)))
        account.games=[game,game]
        account.chosenCovers=[game.id]
        let local=try XCTUnwrap(good.accounts.first).local(account)
        XCTAssertTrue(local.pendingArtwork.isEmpty)
        let ledger=AccountLedger.Book(version:1,revision:0,accounts:[account])
        XCTAssertThrowsError(try TransferMerge(good,current:good,book:ledger,previous:nil))
    }

    func testLocalAndDecodedTransferValidationAgree() throws {
        let original=Session(id:"one",title:"Fixture",platform:"Steam",device:"A",start:2,end:9,rev:1)
        try packet([original]).validateLocal()
        var invalid=original
        invalid.cover="http://example.invalid/image"
        for bad in [packet([original,original]),packet([invalid])] {
            XCTAssertThrowsError(try bad.validateLocal())
            XCTAssertThrowsError(try MobileTransfer.decode(bad.encode()))
        }
    }

    func testManualGameExchangeDoesNotEchoRevisionsAndRejectsReplays() throws {
        let other=UUID()
        let row=Session(id:"synthetic",title:"Unchanged",platform:"Steam",device:"A",start:5,end:8,rev:20)
        let original=packet([row])
        let fresh=GameRelay.State()
        let first=try fresh.draft(original)
        let data=try first.encode()
        XCTAssertThrowsError(try MobileTransfer.decode(data))
        XCTAssertThrowsError(try GameRelay.decode(original.encode()))
        let sent=try fresh.advancing(first,owner:device,sending:true)
        let received=try fresh.advancing(GameRelay.decode(data),owner:other,sending:false)
        var local=MobileTransfer(device:other,accounts:[],rows:[row],personal:original.personal)
        local.rows[0].rev=1
        XCTAssertTrue(try received.draft(local).changes.rows.isEmpty)
        local.rows[0].rev=2;local.rows[0].note="return"
        let answer=try received.draft(local)
        let second=try sent.advancing(answer,owner:device,sending:false)
        XCTAssertEqual(second.link?.turn,2)
        XCTAssertEqual(second.link?.partner,other)
        XCTAssertThrowsError(try second.advancing(answer,owner:device,sending:false))
        let (prior,known)=try sent.comparison(answer.changes,current:original)
        let book=AccountLedger.Book(version:1,revision:0,accounts:[])
        let merge=try TransferMerge(answer.changes,current:original,book:book,previous:prior,
                                    reappeared:known,independentRevisions:true)
        XCTAssertEqual(merge.events.first?.note,"return")
        XCTAssertEqual(merge.events.first?.rev,20)
        XCTAssertThrowsError(try received.closing().advancing(first,owner:other,sending:false))
        let changed=String(decoding:data,as:UTF8.self).replacingOccurrences(of:"Unchanged",with:"Unexpected")
        XCTAssertThrowsError(try GameRelay.decode(Data(changed.utf8)))
    }

    func testLegacyCloudPairRequiresUnchangedKnownParents() throws {
        var account=BrowserProfile(site:.steam,alias:"Steam1",id:UUID())
        try account.receive([Candidate(title:"One",appId:"42",cover:"")])
        let original=packet(accounts:[account])
        var index=GameRelay.Index()
        _=try index.filter(original,changed:true)
        try index.verifyCoverage(original,legacy:true)
        let children=try XCTUnwrap(GameRelay.CloudReceipt.manualMembers(original))
        XCTAssertEqual(children.count,1)
        account.games=[];account.selectedIDs=[]
        let missing=packet(accounts:[account])
        XCTAssertThrowsError(try index.verifyCoverage(missing,legacy:true))
        XCTAssertFalse(try GameRelay.CloudReceipt.members(missing).isSuperset(of:children))
        account.nickname="Owner"
        try account.receive([Candidate(title:"One",appId:"42",cover:"")])
        let renamed=packet(accounts:[account])
        try index.verifyCoverage(renamed,legacy:false)
        XCTAssertTrue(try GameRelay.CloudReceipt.members(renamed).isSuperset(of:children))
    }

    func testCloudBindingRequiresReciprocalPairAndPinsOneOutbox() throws {
        let other=UUID(),empty=GameRelay.State()
        let intro=try empty.draft(packet())
        let sender=try empty.advancing(intro,owner:device,sending:true)
        let receiver=try empty.advancing(intro,owner:other,sending:false)
        XCTAssertThrowsError(try XCTUnwrap(sender.link).binding())
        XCTAssertThrowsError(try XCTUnwrap(receiver.link).binding())
        let remote=MobileTransfer(device:other,accounts:[],rows:[],personal:packet().personal)
        let response=try receiver.draft(remote)
        let ready=try sender.advancing(response,owner:device,sending:false)
        let paired=try XCTUnwrap(ready.link)
        let token=try paired.binding(),alternate=try paired.binding()
        XCTAssertNotEqual(token,alternate)
        XCTAssertTrue(try paired.accepts(token))
        let update=try ready.draft(packet())
        var staged=try ready.advancing(update,owner:device,sending:true)
        XCTAssertFalse(try XCTUnwrap(staged.link).accepts(token))
        let receipt=try GameRelay.CloudReceipt(binding:token,expected:nil,local:packet())
        staged.link?.cloud=receipt
        try staged.validate(owner:device)
        let next=try XCTUnwrap(staged.link)
        XCTAssertTrue(try next.accepts(token))
        XCTAssertFalse(try next.accepts(alternate))
        XCTAssertFalse(receipt.matches(try next.binding()))
        XCTAssertFalse(try GameRelay.bytes(staged).contains(token.base64EncodedData()))
    }

    func testManualRelayResendAndStaleWriteProtection() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:root)}
        let store=GameRelay.Store(url:root.appendingPathComponent("relay.json"))
        let start=try store.read(owner:device)
        let first=try start.draft(packet())
        let issued=try start.advancing(first,owner:device,sending:true)
        try store.commit(issued,replacing:start,owner:device)
        let next=try store.read(owner:device)
        XCTAssertEqual(try next.draft(packet()).encode(),try first.encode())
        XCTAssertThrowsError(try store.commit(issued,replacing:start,owner:device))
        XCTAssertThrowsError(try store.read(owner:UUID()))
        try store.commit(next.closing(),replacing:next,owner:device)
        XCTAssertNil(try store.read(owner:device).link)
        try FileManager.default.removeItem(at:store.url)
        XCTAssertThrowsError(try store.read(owner:device))
    }

    func testPairedCheckpointDoesNotResurrectAnOmittedRecord() throws {
        let row=Session(id:"old",title:"Retained",platform:"Steam",device:"A",start:4,end:6,rev:3)
        var sibling=row;sibling.id="new"
        let first=packet([row]),missing=packet(),later=packet([row,sibling])
        let hash=TransferFolder.fingerprint
        let previous=try PeerCheckpoint(digest:hash(first.encode()))
        let gap=try previous.advancing(from:first,to:missing,digest:hash(missing.encode()),hash:hash).0
        XCTAssertThrowsError(try gap.advancing(from:missing,to:first,digest:hash(first.encode()),hash:hash))
        let (_,restored)=try gap.advancing(from:missing,to:later,digest:hash(later.encode()),hash:hash)
        let book=AccountLedger.Book(version:1,revision:0,accounts:[])
        let merge=try TransferMerge(later,current:packet(),book:book,previous:missing,reappeared:restored)
        XCTAssertEqual(merge.events.map(\.id),["new"])
        XCTAssertEqual(merge.conflicts.count,1)
    }

    func testPreparedJournalUsesLocalOrderingAndRejectsDeletes() throws {
        let row=Session(id:"b",title:"Synthetic",platform:"Steam",device:"local",start:100,end:110,rev:3)
        let input=GameJournalUpdate.Source(rows:[row],bytes:try JSONEncoder().encode([row]))
        var added=row;added.id="a";added.rev=0
        var updated=row;updated.note="A"
        let result=try GameJournalUpdate.prepare([updated,added],source:input)
        XCTAssertEqual(result.rows.map(\.id),["a","b"])
        XCTAssertEqual(result.rows.map(\.rev),[1,4])
        XCTAssertEqual(try JSONDecoder().decode([Session].self,from:result.write.bytes),result.rows)
        updated.deleted=true
        XCTAssertThrowsError(try GameJournalUpdate.prepare([updated],source:input))
        XCTAssertThrowsError(try GameJournalUpdate.prepare([added,added],source:input))
    }

    func testReservationPreservesProgressWhenJournalRunsOutOfSpace() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:root)}
        let store=ReceptionStore(url:root.appendingPathComponent("receipt.json"))
        let input=PendingReception(packet:packet(),folderID:nil,paired:false,transaction:UUID())
        var cursor=try store.begin(input)
        try store.perform(&cursor,step:.accounts) {}
        XCTAssertThrowsError(try store.perform(&cursor,step:.journal) {throw CocoaError(.fileWriteOutOfSpace)})
        XCTAssertEqual(try store.read()?.through,.accounts)
        XCTAssertNil(try store.read()?.uncertain)
        let original=try Data(contentsOf:store.url)
        XCTAssertThrowsError(try store.perform(&cursor,step:.journal) {
            try Data([0]).write(to:store.url,options:.atomic)
        })
        try original.write(to:store.url,options:.atomic)
        let pending=try XCTUnwrap(store.read())
        XCTAssertEqual(pending.uncertain,.journal)
        XCTAssertEqual(pending.through,.accounts)
        var reviewed=try store.begin(pending)
        try store.preserveReviewedStore(&reviewed)
        XCTAssertEqual(try store.read()?.through,.journal)
        XCTAssertNil(try store.read()?.uncertain)
        try store.complete(reviewed)
    }

    func testPreparedReceiptRejectsLateChangesAndStaleProgress() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:root)}
        let store=ReceptionStore(url:root.appendingPathComponent("receipt.json"))
        var cursor=try ReceptionStore.prepare(PendingReception(packet:packet(),folderID:nil,paired:false,transaction:UUID()))
        try store.start(cursor)
        var stale=cursor
        try store.markCommitted(&cursor,through:.journal)
        XCTAssertThrowsError(try store.markCommitted(&stale,through:.personal))
        XCTAssertThrowsError(try store.complete(stale))
        let bytes=try Data(contentsOf:store.url)
        var changed=bytes;changed[bytes.count-1] ^= 1
        try changed.write(to:store.url,options:.atomic)
        XCTAssertThrowsError(try store.complete(cursor))
        XCTAssertEqual(try Data(contentsOf:store.url),changed)
    }

    func testRevokedPendingCannotSilentlyReauthorize() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:root)}
        let store=ReceptionStore(url:root.appendingPathComponent("pending.json"))
        let item=PendingReception(packet:packet(),folderID:"folder",paired:true,transaction:UUID())
        try store.begin(item)
        var another=item;another.transaction=UUID()
        XCTAssertThrowsError(try store.complete(expected:another))
        XCTAssertFalse(item.mayResume(enabled:true,folder:"folder",authorization:UUID()))
        XCTAssertTrue(try XCTUnwrap(store.read()).matches(item))
        let advanced=try store.advance(item,through:.journal)
        XCTAssertThrowsError(try store.complete(expected:item))
        XCTAssertEqual(try store.read()?.through,.journal)
        try store.complete(expected:advanced)
        XCTAssertNil(try store.read())
    }

    func testStaleRecoveryDialogCannotDiscardLaterReception() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:root)}
        let store=ReceptionStore(url:root.appendingPathComponent("pending.json"))
        let first=PendingReception(packet:packet(),folderID:"first",paired:true)
        let second=PendingReception(packet:packet(),folderID:"second",paired:true)
        try store.begin(first)
        try store.complete(expected:first)
        try store.begin(second)
        XCTAssertThrowsError(try store.complete(expected:first))
        XCTAssertEqual(try store.read()?.folderID,"second")
        try store.complete(expected:second)
        XCTAssertNil(try store.read())
    }

    func testCancelledExchangeCannotPublishANewFile() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:root)}
        let operation=TransferOperation()
        operation.cancel()
        XCTAssertThrowsError(try TransferFolder.exchange(in:root,packet:packet(),operation:operation)) {
            XCTAssertTrue($0 is CancellationError)
        }
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath:root.path).isEmpty)
    }

    func testIdenticalOutgoingFileDoesNotResetAnUnreadableReceipt() throws {
        let fm=FileManager.default
        let root=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:root)}
        let marker=OutgoingReceipt(url:root.appendingPathComponent("marker.json"),device:device)
        let outgoing=packet()
        let digest=try TransferFolder.exchange(in:root,packet:outgoing,receipt:marker).2
        let invalid=Data("broken".utf8)
        try invalid.write(to:marker.url)
        XCTAssertThrowsError(try TransferFolder.exchange(in:root,packet:outgoing,previous:digest,receipt:marker))
        XCTAssertEqual(try Data(contentsOf:marker.url),invalid)
        XCTAssertEqual(try Data(contentsOf:root.appendingPathComponent(outgoing.fileName)),try outgoing.encode())
    }

    func testNoLoginTransfer() throws {
        var p=BrowserProfile(site:.steam,alias:"Steam1",id:UUID())
        p.automatic=true;p.issue="private notice";p.nickname="One"
        try p.receive([Candidate(title:"Test",appId:"1",cover:"",minutes:3)])
        let data=try packet(accounts:[p]).encode()
        let text=String(decoding:data,as:UTF8.self)
        XCTAssertFalse(text.contains(p.id.uuidString))
        XCTAssertFalse(text.contains("automatic"))
        let received=try MobileTransfer.decode(data)
        let restored=received.accounts[0].local()
        XCTAssertNotEqual(restored.id,p.id)
        XCTAssertEqual(restored.automatic,false)
        XCTAssertEqual(PortableAccount(restored),PortableAccount(p))
        let book=AccountLedger.Book(version:1,revision:0,accounts:[BrowserProfile(site:.steam,alias:"Steam1",id:UUID())])
        let merge=try TransferMerge(received,current:packet(accounts:book.accounts),book:book,previous:nil)
        XCTAssertEqual(merge.changedAccounts,0)
        XCTAssertEqual(merge.conflicts.count,1)
    }
    func testPeerUpdatesAndConflicts() throws {
        let old=Session(id:"row-1",title:"Before",platform:"Steam",device:"A",start:1,end:20,rev:1)
        var changed=old;changed.title="New";changed.rev=2
        let book=AccountLedger.Book(version:1,revision:0,accounts:[])
        let safe=try TransferMerge(packet([changed]),current:packet([old]),book:book,previous:packet([old]))
        XCTAssertEqual(safe.events.first?.title,"New")
        var modified=old;modified.note="Keep"
        let conflict=try TransferMerge(packet([changed]),current:packet([modified]),book:book,previous:packet([old]))
        XCTAssertTrue(conflict.events.isEmpty)
        XCTAssertEqual(conflict.conflicts.count,1)
        XCTAssertThrowsError(try MobileTransfer.decode(packet([old,old]).encode()))
        XCTAssertThrowsError(try MobileTransfer.decode(Data("{}".utf8)))
    }
}

extension TransferTests {
    func testAndroidPacket() throws {
        let url=try XCTUnwrap(Bundle(for:TransferTests.self).url(forResource:"android-packet",withExtension:"json"))
        let packet=try MobileTransfer.decode(Data(contentsOf:url))
        XCTAssertEqual(packet.accounts.first?.games.first?.minutes,30)
        XCTAssertEqual(packet.rows.count,2)
        XCTAssertEqual(packet.rows.first(where:{$0.id=="test"})?.rev,1)
        XCTAssertEqual(packet.accounts.first?.local().nickname,"游戏")
    }
}

extension TransferTests {
    func testInterruptedReceptionIsRetainedAndMergeCanResume() throws {
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:root)}
        let store=ReceptionStore(url:root.appendingPathComponent("pending.json"))
        let ledger=AccountLedger(scope:"local",directory:root)
        let empty=try ledger.load()
        var profile=BrowserProfile(site:.steam,alias:"Steam1",id:UUID())
        try profile.receive([Candidate(title:"Game",appId:"620",cover:"",minutes:20)])
        let incoming=packet(profile.additions(existing:[]).map {var row=$0;row.rev=1;return row},accounts:[profile])
        let initial=MobileTransfer(device:UUID(),accounts:[],rows:[],personal:incoming.personal)
        try store.begin(PendingReception(packet:incoming,folderID:"test",paired:true))
        let first=try TransferMerge(incoming,current:initial,book:empty,previous:nil)
        XCTAssertEqual(first.changedAccounts,1)
        XCTAssertEqual(first.events.count,1)
        _=try ledger.commit(first.profiles,at:empty.revision)
        // Simulate process exit after writing only the accounts. Reopen the
        // persisted source and the account ledger in a new store instance.
        var local=initial
        let book=try ledger.read()
        local.accounts=book.accounts.map(PortableAccount.init)
        let receipt=try XCTUnwrap(ReceptionStore(url:store.url).read())
        XCTAssertEqual(try receipt.packet.encode(),try incoming.encode())
        XCTAssertThrowsError(try store.begin(PendingReception(packet:packet(),folderID:nil,paired:false)))
        let replay=try TransferMerge(receipt.packet,current:local,book:book,previous:nil)
        XCTAssertEqual(replay.changedAccounts,0)
        XCTAssertEqual(replay.events.count,1)
        var saved=replay.events[0];saved.rev=1
        local.rows=[saved]
        let repeated=try TransferMerge(receipt.packet,current:local,book:book,previous:nil)
        XCTAssertTrue(repeated.events.isEmpty)
        try store.complete()
        XCTAssertNil(try store.read())
    }

    func testRecoveryPreservesAnIndependentEditAndAlternateLibraryID() throws {
        var game=Session(id:"local-book",title:"Original",platform:"GOG",device:"导入",start:0,end:0,rev:1,account:"GOG1",kind:"library",appId:"620")
        let incoming=packet([game])
        game.title="Local edit";game.id="different-book"
        var local=packet([game])
        let book=AccountLedger.Book(version:1,revision:0,accounts:[])
        let plan=try TransferMerge(incoming,current:local,book:book,previous:nil)
        XCTAssertTrue(plan.events.isEmpty)
        XCTAssertEqual(plan.conflicts.count,1)
        game.account="GOG2"
        local.rows=[game]
        XCTAssertEqual(try TransferMerge(incoming,current:local,book:book,previous:nil).events.count,1)
    }
}

extension TransferTests {
    func testNativeAndroidRecordingPacket() throws {
        let url=try XCTUnwrap(Bundle(for:TransferTests.self).url(forResource:"android-recorded-packet",withExtension:"json"))
        let packet=try MobileTransfer.decode(Data(contentsOf:url))
        let row=try XCTUnwrap(packet.rows.first{$0.device=="Android" && $0.appId=="620" && $0.countsAsPlay})
        XCTAssertEqual(row.platform,"Steam")
        XCTAssertEqual(row.account,"Steam1")
        XCTAssertEqual(row.title,"Sample")
        XCTAssertEqual(row.cover,"https://shared.fastly.steamstatic.com/store_item_assets/steam/apps/620/header.jpg")
        let current=MobileTransfer(device:UUID(),accounts:[],rows:[],personal:PersonalBundle(profiles:[],shelves:[]))
        let book=AccountLedger.Book(version:1,revision:0,accounts:[])
        let merged=try TransferMerge(packet,current:current,book:book,previous:nil)
        XCTAssertTrue(merged.events.contains{$0.id==row.id && $0.cover==row.cover && $0.account==row.account})
        let local=merged.profiles.filter{$0.alias=="Steam2"}
        XCTAssertEqual(Set(local.map(\.site)),Set([.steam,.gog]))
        XCTAssertTrue(local.allSatisfy{$0.externalID==nil && $0.lastRead==nil && $0.library.isEmpty})

    }
}
