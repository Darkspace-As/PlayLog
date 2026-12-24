import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import BookLogCore
private actor ListingTransport:DAVTransport {
    let response:DAVResponse
    var request:URLRequest?
    init(_ response:DAVResponse){self.response=response}
    func send(_ request:URLRequest) async throws->DAVResponse {self.request=request;return response}
    func recorded()->URLRequest?{request}
}
final class DAVBackupDirectoryTests:XCTestCase {
    private func dav()throws->WebDAVReadOnly {try .init(root:XCTUnwrap(URL(string:"https://example.invalid/dav/")))}
    private func entry(_ href:String,status:Int=200,collection:Bool=false,length:String="123")->String {"<D:response><D:href>\(href)</D:href><D:propstat><D:prop><D:resourcetype>\(collection ? "<D:collection/>":"")</D:resourcetype><D:getcontentlength>\(length)</D:getcontentlength></D:prop><D:status>HTTP/1.1 \(status) OK</D:status></D:propstat></D:response>"}
    private func xml(_ entries:[String])->Data {Data(("<D:multistatus xmlns:D=\"DAV:\">"+entries.joined()+"</D:multistatus>").utf8)}
    func testDirectChildrenOnlyAndDecodeNames()throws {
        let response=xml([entry("/dav/"),entry("/dav/Book%20One.red"),entry("https://example.invalid:443/dav/b.RED"),entry("/dav/folder.red",collection:true),entry("/dav/a.json"),entry("/dav/sub/a.red"),entry("/else/a.red"),entry("https://evil.invalid/dav/a.red"),entry("https://example.invalid:444/dav/a.red"),entry("/dav/a%2Fb.red"),entry("/dav/%252e%252e.red"),entry("/dav/a.red?token=x"),entry("/dav/x.red",status:404)])
        let result=try DAVBackupDirectory.parse(response,dav:dav())
        XCTAssertEqual(result.map(\.name),["Book One.red","b.RED"]);XCTAssertEqual(result.map(\.bytes),[123,123])
    }
    func testRejectDTDWrongNamespaceMalformedAndOversize()throws {
        for data in [Data("<!DOCTYPE x [<!ENTITY x SYSTEM 'file:///etc/passwd'>]><x>&x;</x>".utf8),Data("<multistatus xmlns=\"bad\"/>".utf8),Data("<D:multistatus xmlns:D=\"DAV:\"><D:response>".utf8),xml(["<D:response><D:href><D:x/>/dav/a.red</D:href></D:response>"]),Data(repeating:32,count:DAVBackupDirectory.maxBytes+1)] {XCTAssertThrowsError(try DAVBackupDirectory.parse(data,dav:dav()))}
    }
    func testDuplicateConflictingLengthRejected()throws {
        XCTAssertThrowsError(try DAVBackupDirectory.parse(xml([entry("/dav/a.red"),entry("/dav/a.red",length:"456")]),dav:dav()))
        XCTAssertEqual(try DAVBackupDirectory.parse(xml([entry("/dav/a.red"),entry("/dav/a.red")]),dav:dav()).count,1)
    }
    func testAuthorizedListingOnlyOneReadRequest()async throws {
        let mock=ListingTransport(.init(status:207,etag:nil,data:xml([entry("/dav/a.red")]))),service=DAVBackupDirectory(transport:mock)
        let result=try await service.files(dav:dav(),credentials:try .init(username:"synthetic",password:"test"));XCTAssertEqual(result.map(\.name),["a.red"])
        let request=await mock.recorded();XCTAssertEqual(request?.httpMethod,"PROPFIND");XCTAssertEqual(request?.value(forHTTPHeaderField:"Depth"),"1");XCTAssertEqual(request?.url?.host,"example.invalid");XCTAssertTrue(request?.value(forHTTPHeaderField:"Authorization")?.hasPrefix("Basic ")==true)
    }
    func testRejectNonMultiStatusAndUnsafeRoots()async throws {
        let mock=ListingTransport(.init(status:401,etag:nil,data:Data()));do{_ = try await DAVBackupDirectory(transport:mock).files(dav:dav());XCTFail("expected rejection")}catch{XCTAssertEqual(error as? BackupSyncError,.httpStatus(401))}
        // Real transport must reject unsafe request shapes before opening a connection.
        var put=URLRequest(url:URL(string:"https://example.invalid/dav/a.red")!);put.httpMethod="PUT"
        var infinite=try dav().list();infinite.setValue("infinity",forHTTPHeaderField:"Depth")
        var unsafe=URLRequest(url:URL(string:"https://example.invalid/dav/a.red?secret=x")!);unsafe.httpMethod="GET"
        for request in [put,infinite,unsafe] {do{_ = try await BoundedDAVTransport().send(request);XCTFail("request must be rejected locally")}catch{XCTAssertEqual(error as? BackupSyncError,.unsupportedResource)}}
        for s in ["https://example.invalid/dav/%2e%2e/","https://example.invalid/dav/%2f/","https://example.invalid/dav//","https://example.invalid/dav/%252f/"] {XCTAssertThrowsError(try WebDAVReadOnly(root:XCTUnwrap(URL(string:s))))}
    }
}
