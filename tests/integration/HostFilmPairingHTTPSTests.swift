import Foundation
import XCTest
@testable import FilmLogCore

/// Staged only in the private Linux TLS namespace; never targets a user-configured service.
final class HostFilmPairingHTTPSTests: XCTestCase {
    func testTemporarySessionAndBoundaries() async throws {
        let endpoint = try XCTUnwrap(ProcessInfo.processInfo.environment["FILMLOG_LOOPBACK"])
        let url = try XCTUnwrap(URL(string: endpoint))
        guard url.host == "127.0.0.1", url.scheme == "https", url.port != nil else {
            return XCTFail("Expected a local HTTPS fixture")
        }
        let base = url.appendingPathComponent("fixture")
        let challenge = try await JellyfinQuickConnect.start(base: base)
        XCTAssertEqual(challenge.code, "012345")
        let session = try await JellyfinQuickConnect.signIn(challenge, expected: "")
        let identity = try await session.identify(base: base, expected: "")
        XCTAssertEqual(identity, String(repeating: "a", count: 32))
        let source = Source(.jellyfin, connection: UUID(), profile: UUID())
        let batch = try await session.fetch(source: source, base: base, userID: identity, start: 0, pageLimit: 2)
        XCTAssertEqual(batch.pageCount, 2)
        XCTAssertEqual(batch.total, 2)
        XCTAssertNil(batch.nextStart)
        do {
            _ = try await session.fetch(source: source, base: base,
                                        userID: String(repeating: "b", count: 32), start: 0, pageLimit: 1)
            XCTFail("A different profile cannot reuse a paired session")
        } catch FilmError.conflict {}
        try await session.logout()
        do {
            _ = try await session.identify(base: base, expected: identity)
            XCTFail("Logged-out session accepted")
        } catch SyncReadError.unauthorized {}

        let denied = try await JellyfinQuickConnect.start(base: url.appendingPathComponent("denied"))
        do {
            _ = try await JellyfinQuickConnect.signIn(denied, expected: "")
            XCTFail("Unapproved pairing accepted")
        } catch JellyfinQuickConnect.Failure.notApproved {}
        let wrong = try await JellyfinQuickConnect.start(base: url.appendingPathComponent("wrong"))
        do {
            _ = try await JellyfinQuickConnect.signIn(wrong, expected: String(repeating: "b", count: 32))
            XCTFail("Wrong account accepted")
        } catch SyncReadError.unauthorized {}
        do {
            _ = try await JellyfinQuickConnect.start(base: url.appendingPathComponent("redirect"))
            XCTFail("Redirect followed")
        } catch SyncReadError.response(307) {}
        do {
            _ = try await JellyfinQuickConnect.start(base: url.appendingPathComponent("large"))
            XCTFail("Oversize response accepted")
        } catch FilmHTTP.Limit.exceeded {}
    }
}
