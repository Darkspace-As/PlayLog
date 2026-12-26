import XCTest
@testable import FilmLogCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

private final class FilmFixtureProtocol: URLProtocol {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        guard let url = request.url, let client else { return }
        if url.path == "/hang" { return }
        let headers = url.path == "/declared" ? ["Content-Length":"120000"] : [:]
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers)!
        client.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for _ in 0..<3 { client.urlProtocol(self, didLoad: Data([1,2,3])) }
        client.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

final class FilmHTTPTests: XCTestCase {
    private static func request(_ path: String, maximum: Int) async throws -> FilmHTTP.Reply {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [FilmFixtureProtocol.self]
        return try await FilmHTTP.send(URLRequest(url: URL(string: "https://fixture.invalid/" + path)!),
                                       maximum: maximum, configuration: config)
    }

    func testUnknownLengthAndOversizedChunksCannotGrowPastLimit() throws {
        var body = FilmHTTP.Buffer(maximum: 4)
        try body.validate(-1)
        try body.validate(4)
        XCTAssertThrowsError(try body.validate(5))
        try body.append(Data([1,2]))
        try body.append(Data([3,4]))
        XCTAssertThrowsError(try body.append(Data([5])))
        XCTAssertEqual(body.data, Data([1,2,3,4]))
    }

    func testSerialDelegateDeliversOnceAndRejectsExcessBytes() async throws {
        let complete = try await Self.request("small", maximum: 9)
        XCTAssertEqual(complete.data.count, 9)
        for path in ["declared", "streamed"] {
            do {
                _ = try await Self.request(path, maximum: path == "declared" ? 100 : 8)
                XCTFail("oversized response")
            } catch FilmHTTP.Limit.exceeded {}
        }
    }

    func testBothImmediateAndInFlightCancellationStopTransfer() async throws {
        for delay: UInt64 in [0, 30_000_000] {
            let request = Task { try await Self.request("hang", maximum: 20) }
            try await Task.sleep(nanoseconds: delay)
            request.cancel()
            do {
                _ = try await request.value
                XCTFail("cancelled")
            } catch is CancellationError {}
        }
    }
}
