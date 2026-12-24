import Foundation
import XCTest
@testable import BookLogCore
final class WebDAVTests: XCTestCase {
    func testOnlyReadMethodsAndConditionalGet() throws {
        let d = try WebDAVReadOnly(root: XCTUnwrap(URL(string:"https://example.invalid/dav/")))
        XCTAssertEqual(d.list().httpMethod,"PROPFIND"); XCTAssertEqual(d.list().value(forHTTPHeaderField:"Depth"),"1")
        let get = try d.download(segments:["metadata","test book.json"],etag:"\"v1\"")
        XCTAssertEqual(get.httpMethod,"GET"); XCTAssertEqual(get.value(forHTTPHeaderField:"If-None-Match"),"\"v1\""); XCTAssertEqual(get.url?.host,"example.invalid"); XCTAssertEqual(get.url?.path,"/dav/metadata/test book.json")
    }
    func testRejectUnsafePaths() throws {
        let d = try WebDAVReadOnly(root:XCTUnwrap(URL(string:"https://example.invalid/dav/")))
        for path in [[".."],["/else"],["%2e%2e"],["a\\b"],["a\n"],[]] { XCTAssertThrowsError(try d.download(segments:path)) }
        XCTAssertThrowsError(try d.download(segments:["valid"],etag:"x\r\ny"))
    }
    func testRejectUnsafeEndpoints() throws {
        for input in ["http://example.invalid/dav/","https://user:pass@example.invalid/dav/","https://example.invalid/dav/?key=secret","https://example.invalid/dav"] { XCTAssertThrowsError(try WebDAVReadOnly(root:XCTUnwrap(URL(string:input)))) }
    }
}

extension WebDAVTests {
    func testForegroundGateRequiresConsentAndScopesArchive() {
        var gate=ForegroundSyncGate(minimumInterval:60),now=Date(timeIntervalSince1970:1000)
        XCTAssertFalse(gate.begin(archive:"a",enabled:false,now:now))
        XCTAssertTrue(gate.begin(archive:"a",enabled:true,now:now))
        now=now.addingTimeInterval(10);XCTAssertFalse(gate.begin(archive:"a",enabled:true,now:now));XCTAssertTrue(gate.begin(archive:"b",enabled:true,now:now))
        gate.forget(archive:"a");XCTAssertTrue(gate.begin(archive:"a",enabled:true,now:now))
        now=now.addingTimeInterval(60);XCTAssertTrue(gate.begin(archive:"a",enabled:true,now:now))
    }
    func testSavedConnectionOnlyAcceptsExplicitHTTPSBackup() throws {
        let config=try DAVConnectionSettings(root:"https://example.invalid/dav/",path:"backups/test.red",user:"synthetic",password:"synthetic",autoRefresh:true)
        let round=try JSONDecoder().decode(DAVConnectionSettings.self,from:JSONEncoder().encode(config));XCTAssertEqual(try round.validated(),config)
        XCTAssertThrowsError(try DAVConnectionSettings(root:"http://example.invalid/dav/",path:"test.red",user:"",password:"",autoRefresh:true))
        XCTAssertThrowsError(try DAVConnectionSettings(root:"https://example.invalid/dav/",path:"../test.red",user:"",password:"",autoRefresh:true))
        XCTAssertThrowsError(try DAVConnectionSettings(root:"https://example.invalid/dav/",path:"data.json",user:"",password:"",autoRefresh:true))
        XCTAssertThrowsError(try DAVConnectionSettings(root:"https://example.invalid/dav/",path:"test.red",user:"",password:"secret",autoRefresh:true))
    }
}

extension WebDAVTests {
    func testLegacyConnectionGetsFreshScopeAndNewScopePersists() throws {
        let old=Data("{\"root\":\"https://example.invalid/dav/\",\"path\":\"test.red\",\"user\":\"\",\"password\":\"\",\"autoRefresh\":true}".utf8)
        let a=try JSONDecoder().decode(DAVConnectionSettings.self,from:old),b=try JSONDecoder().decode(DAVConnectionSettings.self,from:old)
        XCTAssertNotEqual(a.receiptScope,b.receiptScope)
        let round=try JSONDecoder().decode(DAVConnectionSettings.self,from:JSONEncoder().encode(a));XCTAssertEqual(round.receiptScope,a.receiptScope);XCTAssertEqual(try round.validated(),a)
    }
}

extension WebDAVTests {
    func testRetainScopeOnlyForUnchangedAuthorizationAndObject()throws {
        let old=try DAVConnectionSettings(root:"https://example.invalid/dav/",path:"one.red",user:"synthetic",password:"a",autoRefresh:false)
        let same=try DAVConnectionSettings(root:old.root,path:old.path,user:old.user,password:old.password,autoRefresh:true)
        let retained=try same.retainingScope(from:old);XCTAssertEqual(retained.receiptScope,old.receiptScope);XCTAssertTrue(retained.autoRefresh)
        for change in [try DAVConnectionSettings(root:"https://other.invalid/dav/",path:old.path,user:old.user,password:old.password,autoRefresh:false),try DAVConnectionSettings(root:old.root,path:"two.red",user:old.user,password:old.password,autoRefresh:false),try DAVConnectionSettings(root:old.root,path:old.path,user:"different",password:old.password,autoRefresh:false),try DAVConnectionSettings(root:old.root,path:old.path,user:old.user,password:"b",autoRefresh:false)] {XCTAssertNotEqual(try change.retainingScope(from:old).receiptScope,old.receiptScope)}
        XCTAssertNotEqual(try same.retainingScope(from:nil).receiptScope,old.receiptScope)
    }
}

extension WebDAVTests {
    func testContinuousChecksNeedExplicitConsentAndActiveHost() throws {
        let legacy = Data(#"{"root":"https://example.invalid/","path":"file.red","user":"","password":"","autoRefresh":true}"#.utf8)
        let initial = try JSONDecoder().decode(DAVConnectionSettings.self, from: legacy)
        XCTAssertTrue(initial.permitsAutomaticRefresh(hostAllowed: true, active: true, periodic: false))
        XCTAssertFalse(initial.permitsAutomaticRefresh(hostAllowed: true, active: true, periodic: true))
        let enabled = try DAVConnectionSettings(root: initial.root, path: initial.path, user: "", password: "",
                                                autoRefresh: true, refreshWhileOpen: true)
        let decoded = try JSONDecoder().decode(DAVConnectionSettings.self, from: JSONEncoder().encode(enabled))
        XCTAssertTrue(decoded.permitsAutomaticRefresh(hostAllowed: true, active: true, periodic: true))
        for periodic in [true, false] {
            XCTAssertFalse(decoded.permitsAutomaticRefresh(hostAllowed: false, active: true, periodic: periodic))
            XCTAssertFalse(decoded.permitsAutomaticRefresh(hostAllowed: true, active: false, periodic: periodic))
        }
        let disabled = try DAVConnectionSettings(root: initial.root, path: initial.path, user: "", password: "",
                                                 autoRefresh: false, refreshWhileOpen: true)
        XCTAssertFalse(disabled.refreshWhileOpen)
    }
}
