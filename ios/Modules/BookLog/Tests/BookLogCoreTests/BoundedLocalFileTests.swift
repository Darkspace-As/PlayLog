import Foundation
import XCTest
@testable import BookLogCore
final class BoundedLocalFileTests:XCTestCase {
    func testChunkedExactReadAndLimit()throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false);defer{try? FileManager.default.removeItem(at:dir)}
        let url=dir.appendingPathComponent("synthetic.red"),data=Data((0..<150_000).map{UInt8(truncatingIfNeeded:$0)});try data.write(to:url)
        XCTAssertEqual(try BoundedLocalFile.read(url,maxBytes:data.count),data)
        XCTAssertThrowsError(try BoundedLocalFile.read(url,maxBytes:data.count-1)){XCTAssertEqual($0 as? ReedenError,.sizeLimit)}
    }
    func testRejectSymlinksDirectoriesAndNonFileURLs()throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true);try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false);defer{try? FileManager.default.removeItem(at:dir)}
        let url=dir.appendingPathComponent("data"),link=dir.appendingPathComponent("link");try Data([1]).write(to:url);try FileManager.default.createSymbolicLink(at:link,withDestinationURL:url)
        for candidate in [dir,link,URL(string:"https://example.invalid/a.red")!] {XCTAssertThrowsError(try BoundedLocalFile.read(candidate,maxBytes:32))}
    }
}
