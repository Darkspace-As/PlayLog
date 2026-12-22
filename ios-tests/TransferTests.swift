import XCTest
@testable import PlayLog

final class TransferTests:XCTestCase {
    let device=UUID()
    func packet(_ rows:[Session]=[],accounts:[BrowserProfile]=[]) -> MobileTransfer {
        MobileTransfer(device:device,accounts:accounts.map(PortableAccount.init),rows:rows,personal:PersonalBundle(profiles:[],shelves:[]))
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
