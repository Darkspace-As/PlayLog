import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import BookLogCore

// Opt-in against the synthetic local TLS server in Tools/verify_dav_loopback.py.
// No internet, real credentials, certificate exceptions, or global trust changes.
final class LiveDAVLoopbackTests: XCTestCase {
    func testActualHTTPSDirectoryConditionalImportAndTransportGuards() async throws {
        guard let root=ProcessInfo.processInfo.environment["BOOKLOG_DAV_TEST_ROOT"],let url=URL(string:root),url.host=="127.0.0.1" else {throw XCTSkip("local TLS test not enabled")}
        let dav=try WebDAVReadOnly(root:url),creds=try DAVCredentials(username:"synthetic",password:"synthetic")
        let listing=try await DAVBackupDirectory().files(dav:dav,credentials:creds)
        XCTAssertEqual(listing.map(\.name),["fixture.red"])
        let store=try ReedenStore(path:":memory:"),sync=BackupSynchronizer(store:store),scope=UUID()
        let first=try await sync.synchronize(dav:dav,segments:["fixture.red"],account:"test",credentials:creds,receiptScope:scope)
        if case .imported(let result)=first {XCTAssertGreaterThan(result.inserted,0)} else{XCTFail("first request did not import")}
        let again=try await sync.synchronize(dav:dav,segments:["fixture.red"],account:"test",credentials:creds,receiptScope:scope)
        if case .notModified=again {} else{XCTFail("expected real 304 response")}
        let summary=try await store.summary(account:"test");XCTAssertEqual(summary.books,1);XCTAssertEqual(summary.seconds,3600)
        for (path,expected) in [("redirect.red",BackupSyncError.redirect),("auth.red",.httpStatus(401)),("large.red",.limit)] {
            var req=try dav.download(segments:[path]);creds.authorize(&req)
            do {_=try await BoundedDAVTransport(maxBytes:2048).send(req);XCTFail("unexpected successful transport")}
            catch {XCTAssertEqual(error as? BackupSyncError,expected)}
        }
    }
}
