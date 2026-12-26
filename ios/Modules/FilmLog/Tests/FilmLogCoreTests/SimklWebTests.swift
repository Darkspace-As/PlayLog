import XCTest
@testable import FilmLogCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(CryptoKit)
import CryptoKit
#endif

final class SimklWebTests: XCTestCase {
    private let redirect = "app.darkspace.filmlog://auth/simkl"
    private let approved = "iss=https%3A%2F%2Fsimkl.com&state=expected&code=synthetic"
    private let digest = Data([15,0,115,133,182,249,212,183,238,178,116,134,5,175,225,169,
                               132,160,163,191,163,240,20,208,158,42,120,76,233,229,205,26])
    private let reply = #"{"access_token":"synthetic","refresh_token":"synthetic-other","token_type":"Bearer","expires_in":604800,"scope":"media:read"}"#

    func testExactCallbackRejectsWrongIssuerRouteAmbiguousAndForeignState() throws {
        let location = redirect + "?" + approved
        XCTAssertEqual(try SimklOAuth.received(XCTUnwrap(URL(string: location)), state: "expected"), "synthetic")
        var malformed = [location + "#fragment", location + "&state=expected", location + "&error=denied",
                         location + "&code=second", location + "&iss=https%3A%2F%2Fsimkl.com"]
        for (old,new) in [("auth/", "auth.evil/"), ("auth/", "a@auth/"), ("/simkl?", "/simkl/?"),
                          ("/simkl?", "/%73imkl?"), ("state=expected","state=unexpected"), ("expected",""),
                          ("simkl.com","simkl.com.evil"),("simkl.com","simkl.com%2F"),("iss=","missing="),
                          ("synthetic",""),("synthetic","a%0Db"),("code=synthetic","%73tate=expected")] {
            malformed.append(location.replacingOccurrences(of: old, with: new))
        }
        for path in malformed {
            XCTAssertThrowsError(try SimklOAuth.received(XCTUnwrap(URL(string: path)), state: "expected"))
        }
    }

    func testDeniedResponseAlsoRequiresIssuerAndState() throws {
        for problem in ["access_denied","new_error"] {
            let query = approved.replacingOccurrences(of: "code=synthetic", with: "error=" + problem)
            let callback = try XCTUnwrap(URL(string: redirect + "?" + query))
            XCTAssertThrowsError(try SimklOAuth.received(callback, state: "expected")) {
                XCTAssertEqual($0 as? SimklFailure, .denied)
            }
            XCTAssertThrowsError(try SimklOAuth.received(callback, state: "foreign")) {
                XCTAssertEqual($0 as? SimklFailure, .invalid)
            }
        }
    }

    func testBrowserURLAndOneTimePostUseSeparateVerifierAndState() async throws {
        var entropy = [Data(repeating: 0, count: 32), Data(repeating: 1, count: 32)]
        let verifier = String(repeating: "A", count: 43)
        var submissions = 0
        _ = try await SimklOAuth.browser(clientID: "test", nonce: { entropy.removeFirst() }, digest: { input in
            XCTAssertEqual(input, Data(verifier.utf8))
            #if canImport(CryptoKit)
            XCTAssertEqual(Data(SHA256.hash(data: input)), self.digest)
            #endif
            return self.digest
        }, now: Date.init, present: { url in
            XCTAssertEqual(url.host, "simkl.com")
            XCTAssertEqual(url.path, "/oauth2/authorize")
            XCTAssertFalse(url.absoluteString.contains(verifier))
            let params = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            let fields = Dictionary(uniqueKeysWithValues: params.map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(fields["code_challenge_method"], "S256")
            XCTAssertEqual(fields["code_challenge"], "DwBzhbb51LfusnSGBa_hqYSgo7-j8BTQnip4TOnlzRo")
            XCTAssertEqual(fields["redirect_uri"], self.redirect)
            XCTAssertEqual(fields["scope"], "media:read")
            XCTAssertEqual(fields["response_type"], "code")
            let state = try XCTUnwrap(fields["state"])
            XCTAssertEqual(state.count, 43)
            return try XCTUnwrap(URL(string: self.redirect + "?" + self.approved.replacingOccurrences(of: "expected", with: state)))
        }, submit: { request in
            submissions += 1
            XCTAssertEqual(request.url?.absoluteString, "https://api.simkl.com/oauth2/token")
            XCTAssertEqual(request.httpMethod, "POST")
            let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
            XCTAssertTrue(body.contains("code_verifier=" + verifier))
            XCTAssertTrue(body.contains("code=synthetic"))
            XCTAssertTrue(body.contains("grant_type=authorization_code"))
            XCTAssertTrue(body.contains("redirect_uri=app.darkspace.filmlog%3A%2F%2Fauth%2Fsimkl"))
            XCTAssertFalse(body.contains("client_secret"))
            return (Data(self.reply.utf8), 200)
        }, discard: { _ in XCTFail("unexpected rollback") })
        XCTAssertEqual(submissions, 1)
    }

    @MainActor func testCancelledInvalidExpiredAndBroaderResponsesNeverConnect() async throws {
        for mode in 0...4 {
            var entropy = [Data(repeating: 0, count: 32), Data(repeating: 1, count: 32)]
            var time = Date(), cleanups = 0, posts = 0
            do {
                _ = try await SimklOAuth.browser(clientID: "test", nonce: { entropy.removeFirst() },
                    digest: { _ in self.digest }, now: { time }, present: { _ in
                        if mode == 0 { throw CancellationError() }
                        if mode == 1 { time.addTimeInterval(601) }
                        let state = mode == 2 ? "foreign" : SimklOAuth.base64URL(Data(repeating: 1, count: 32))
                        let path = self.redirect + "?" + self.approved.replacingOccurrences(of: "expected", with: state)
                        return try XCTUnwrap(URL(string: path))
                    }, submit: { _ in
                        posts += 1
                        if mode == 3 { time.addTimeInterval(601) }
                        let data = mode == 4 ? self.reply.replacingOccurrences(of: "media:read", with: "media:write") : self.reply
                        return (Data(data.utf8),200)
                    }, discard: { _ in cleanups += 1 })
                XCTFail("must not accept an unsafe grant")
            } catch is CancellationError { XCTAssertEqual(mode, 0) }
            catch SimklFailure.expired { XCTAssertTrue([1,3].contains(mode)) }
            catch SimklFailure.invalid { XCTAssertEqual(mode, 2) }
            catch SimklFailure.scope { XCTAssertEqual(mode, 4) }
            XCTAssertEqual(posts, mode >= 3 ? 1 : 0)
            XCTAssertEqual(cleanups, posts)
        }
    }
}
