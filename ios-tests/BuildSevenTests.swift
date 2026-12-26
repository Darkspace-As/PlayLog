import XCTest
@testable import PlayLog

final class BuildSevenTests:XCTestCase {
    func testPartialRefreshDoesNotReplayRetainedGamesOrMissingMinutes() throws {
        var account=BrowserProfile(site:.steam,alias:"Steam1",id:UUID())
        let owner="id/example"
        let prior=(1...3).map {Candidate(title:"Game "+String($0),appId:String($0),cover:"",minutes:20)}
        try account.receive(prior,owner:owner)
        let saved=account.additions(existing:[]).map { row -> Session in
            var copy=row
            copy.minutes=120
            return copy
        }
        account.selectedIDs=["1","2"]
        let partial=try AccountReading(account,rows:[
            Candidate(title:"Game 1",appId:"1",cover:""),
            Candidate(title:"Game 3",appId:"3",cover:"",minutes:180),
            Candidate(title:"Game 4",appId:"4",cover:"",minutes:30)
        ],owner:owner,name:nil)
        XCTAssertTrue(partial.updates(existing:saved).isEmpty)
        XCTAssertEqual(partial.profile.library.count,4)
        XCTAssertEqual(partial.profile.checked,Set(["1","2","4"]))
        XCTAssertThrowsError(try AccountReading(account,rows:prior,owner:"id/other",name:nil))
        XCTAssertThrowsError(try AccountReading(account,rows:[],owner:owner,name:nil))
        let fresh=try AccountReading(account,rows:[Candidate(title:"Game 1",appId:"1",cover:"",minutes:130)],owner:owner,name:nil)
        let changed=fresh.updates(existing:saved)
        XCTAssertEqual(changed.count,1)
        XCTAssertEqual(changed.first?.minutes,130)
        XCTAssertEqual(changed.first?.id,saved.first?.id)
    }

    private func packet(_ rev:Int)->MobileTransfer {
        let game=Session(id:"event",title:"Game",platform:"GOG",device:"PC",start:1,end:20,rev:rev)
        return MobileTransfer(device:UUID(),accounts:[],rows:[game],personal:PersonalBundle(profiles:[],shelves:[]))
    }

    func testValidExternalModificationOfOwnFileIsPreserved() throws {
        let fm=FileManager.default
        let root=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:true)
        defer {try? fm.removeItem(at:root)}
        var a=packet(1)
        let first=try TransferFolder.exchange(in:root,packet:a).2
        a.rows[0].rev=2
        a.rows[0].note="Local"
        let second=try TransferFolder.exchange(in:root,packet:a,previous:first).2
        XCTAssertNotEqual(first,second)
        let url=root.appendingPathComponent(a.fileName)
        var other=a
        other.rows[0].note="Edited elsewhere"
        let bytes=try other.encode()
        try bytes.write(to:url)
        XCTAssertThrowsError(try TransferFolder.exchange(in:root,packet:a,previous:second))
        XCTAssertEqual(try Data(contentsOf:url),bytes)
        XCTAssertThrowsError(try TransferFolder.exchange(in:root,packet:a))
        XCTAssertEqual(try Data(contentsOf:url),bytes)
    }

    func testDelayedPeerFileCannotRollBackAcceptedRevision() throws {
        let saved=packet(4)
        var delayed=saved
        delayed.rows[0].rev=2
        delayed.rows[0].note="Old"
        let book=AccountLedger.Book(version:1,revision:0,accounts:[])
        XCTAssertThrowsError(try TransferMerge(delayed,current:saved,book:book,previous:saved))
        delayed.rows[0].rev = saved.rows[0].rev
        XCTAssertThrowsError(try TransferMerge(delayed,current:saved,book:book,previous:saved))
        let unchanged=try TransferMerge(saved,current:saved,book:book,previous:saved)
        XCTAssertTrue(unchanged.events.isEmpty)
    }

    func testTransferredIdentityCannotReappearWithAnotherAlias() throws {
        let first=BrowserProfile(site:.steam,alias:"Steam1",id:UUID())
        var other=BrowserProfile(site:.steam,alias:"Steam2",id:UUID())
        other.transferID=PortableAccount(first).uid
        let book=AccountLedger.Book(version:1,revision:0,accounts:[first])
        var current=packet(1),incoming=packet(1)
        current.accounts=[PortableAccount(first)]
        incoming.accounts=[PortableAccount(other)]
        let merged=try TransferMerge(incoming,current:current,book:book,previous:nil)
        XCTAssertEqual(merged.changedAccounts,0)
        XCTAssertEqual(merged.conflicts.count,1)
    }
}

extension BuildSevenTests {
    func testInterruptedOutgoingReplacementAcceptsOnlyKnownVersions() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        var peer = packet(1)
        let marker = OutgoingReceipt(url: root.appendingPathComponent("receipt.json"), device: peer.device)
        let target = root.appendingPathComponent(peer.fileName)
        let first = try TransferFolder.exchange(in: root, packet: peer).2
        peer.rows[0].rev = 2
        let intended = try peer.encode()
        let second = TransferFolder.fingerprint(intended)
        try marker.stage(previous: first, intended: second)
        XCTAssertTrue(try marker.permits(first, legacy: nil))
        XCTAssertTrue(try marker.permits(second, legacy: first))
        XCTAssertFalse(try marker.permits(nil, legacy: first))
        try intended.write(to: target, options: .atomic)
        // Receipt update never happened and the journal has since changed.
        peer.rows[0].rev = 3
        let third = try TransferFolder.exchange(in: root, packet: peer, previous: first, receipt: marker).2
        XCTAssertTrue(try marker.permits(third, legacy: first))
        XCTAssertFalse(try marker.permits(first, legacy: first))
        XCTAssertFalse(try marker.permits(second, legacy: first))
        try intended.write(to: target, options: .atomic)
        XCTAssertThrowsError(try TransferFolder.exchange(in: root, packet: peer, previous: second, receipt: marker))
        XCTAssertEqual(try Data(contentsOf: target), intended)
        try Data("invalid".utf8).write(to: marker.url)
        XCTAssertThrowsError(try TransferFolder.exchange(in: root, packet: peer, previous: second, receipt: marker))
        XCTAssertEqual(try Data(contentsOf: target), intended)
    }

    func testPairedFileCannotReassignAnExistingLibraryProduct() throws {
        var old = packet(1)
        old.rows[0].kind = "library"
        old.rows[0].appId = "10"
        var peer = old
        peer.rows[0].rev = 2
        peer.rows[0].appId = "20"
        let book = AccountLedger.Book(version: 1, revision: 0, accounts: [])
        let changed = try TransferMerge(peer, current: old, book: book, previous: old)
        XCTAssertTrue(changed.events.isEmpty)
        XCTAssertEqual(changed.conflicts.count, 1)
        peer.rows[0].appId = "10"
        peer.rows[0].minutes = 90
        let metadata = try TransferMerge(peer, current: old, book: book, previous: old)
        XCTAssertEqual(metadata.events.first?.minutes, 90)
        XCTAssertTrue(metadata.conflicts.isEmpty)
    }
}
