import XCTest
@testable import FilmLogCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class JellyfinQuickConnectTests: XCTestCase {
    typealias Pair = JellyfinQuickConnect
    private let base = URL(string: "https://Host.invalid:443/prefix/")!
    private let device = UUID().uuidString
    private let account = UUID().uuidString
    private let date = Date(timeIntervalSince1970: 100)
    private let secret = String(repeating: "A1", count: 32)
    private var fixture: String {
        """
        {"Authenticated":false,"Secret":"\(secret)","Code":"456789","DeviceId":"\(device)"}
        """
    }
    private var login: String {
        """
        {"User":{"Id":"\(account)"},"SessionInfo":{"DeviceId":"\(device)"},"AccessToken":"synthetic-session"}
        """
    }
    private func challenge() throws -> Pair.Challenge {
        try Pair.challenge(Data(fixture.utf8), base: base, device: device, started: date)
    }

    func testCredentialsOnlyInPostBodyOrHeaderAndLegacyIdentityUnchanged() throws {
        let initial = try Pair.initiate(base: base, device: device)
        XCTAssertEqual(initial.httpMethod, "POST")
        XCTAssertEqual(initial.url?.path, "/prefix/QuickConnect/Initiate")
        XCTAssertNil(initial.httpBody)
        let initialHeader = try XCTUnwrap(initial.value(forHTTPHeaderField: "Authorization"))
        XCTAssertTrue(initialHeader.contains(device))
        XCTAssertFalse(initialHeader.contains("Token="))
        let code = try challenge()
        XCTAssertEqual(code.code, "456789")
        let query = try Pair.exchange(code, now: date)
        XCTAssertEqual(query.httpMethod, "POST")
        XCTAssertEqual(query.url?.path, "/prefix/Users/AuthenticateWithQuickConnect")
        XCTAssertEqual(query.value(forHTTPHeaderField: "Authorization"), initialHeader)
        XCTAssertEqual(try JSONDecoder().decode([String:String].self, from: XCTUnwrap(query.httpBody)), ["Secret":secret])
        let session = try Pair.session(Data(login.utf8), challenge: code)
        let logout = try session.logoutRequest()
        XCTAssertEqual(logout.httpMethod, "POST")
        XCTAssertEqual(logout.url?.path, "/prefix/Sessions/Logout")
        XCTAssertEqual(logout.value(forHTTPHeaderField: "Authorization"), "MediaBrowser Token=\"synthetic-session\"")
        for request in [initial, query, logout] {
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.host?.lowercased(), "host.invalid")
            XCTAssertNil(url.query)
            XCTAssertFalse(url.absoluteString.contains(secret))
            XCTAssertFalse(url.absoluteString.contains("synthetic-session"))
        }
        let key = try ServerSnapshotReader.sourceIdentity(provider: .jellyfin, base: base, userID: account)
        XCTAssertEqual(key, "https://host.invalid/prefix/Users/\(account)/Items")
    }

    func testRejectUntrustedEndpointsAndMismatchedChallenge() throws {
        for address in ["http://fixture.invalid", "https://a@fixture.invalid", "https://fixture.invalid?token=example",
                        "https://fixture.invalid/#bad", "https://fixture.invalid/%2E%2E/preview", "https://fixture.invalid:0"] {
            let url = try XCTUnwrap(URL(string: address))
            XCTAssertFalse(Pair.validBase(url))
            XCTAssertThrowsError(try Pair.initiate(base: url, device: device))
        }
        for (old,new) in [(device,UUID().uuidString), ("456789","000"), ("false","true"), (secret,"bad")] {
            let bad = Data(fixture.replacingOccurrences(of: old, with: new).utf8)
            XCTAssertThrowsError(try Pair.challenge(bad, base: base, device: device, started: date))
        }
        let code = try challenge()
        XCTAssertThrowsError(try Pair.exchange(code, now: date.addingTimeInterval(600)))
    }

    func testLoginAndCurrentUserCheckedAgainstPairedDeviceAndLegacyAccount() throws {
        let code = try challenge()
        for (old,new) in [(device, UUID().uuidString), (account,"bad"), ("synthetic-session","bad value")] {
            let bad = Data(login.replacingOccurrences(of: old, with: new).utf8)
            XCTAssertThrowsError(try Pair.session(bad, challenge: code))
        }
        let value = try Pair.session(Data(login.utf8), challenge: code)
        let me = Data("{\"Id\":\"\(account)\"}".utf8)
        let other = Data("{\"Id\":\"\(UUID().uuidString)\"}".utf8)
        XCTAssertEqual(try value.verified(me, expected: account), account)
        XCTAssertEqual(try value.verified(me, expected: ""), account.lowercased().replacingOccurrences(of: "-", with: ""))
        XCTAssertThrowsError(try value.verified(other, expected: ""))
        XCTAssertThrowsError(try value.verified(me, expected: UUID().uuidString))
    }

    func testServerRefusalAndExpiredCodeCannotCreateALocalSession() async throws {
        let code = try challenge()
        for status in [400, 401, 403, 404] {
            do {
                _ = try await Pair.complete(code, expected: "", now: { self.date }, send: { request in
                    let response = HTTPURLResponse(url: try XCTUnwrap(request.url), statusCode: status, httpVersion: nil, headerFields: nil)!
                    return (Data(self.login.utf8), response)
                }, cleanup: { _ in XCTFail("refused credentials were never trusted") })
                XCTFail("server refusal")
            } catch Pair.Failure.notApproved {}
        }
        do {
            _ = try await Pair.complete(code, expected: "", now: { code.expires },
                send: { _ in XCTFail("expired"); throw FilmError.invalid },
                cleanup: { _ in XCTFail("no session") })
            XCTFail("expired code")
        } catch Pair.Failure.expired {}
    }

    func testMalformedLegacyUserIDRejectedWithoutAuthentication() async throws {
        XCTAssertTrue(Pair.validExpectedAccount(""))
        XCTAssertTrue(Pair.validExpectedAccount(account))
        XCTAssertFalse(Pair.validExpectedAccount("some user"))
        let code = try challenge()
        do {
            _ = try await Pair.complete(code, expected: "some user", now: { self.date },
                send: { _ in XCTFail("invalid account must never reach exchange"); throw FilmError.invalid },
                cleanup: { _ in XCTFail("no session") })
            XCTFail("malformed account")
        } catch FilmError.invalid {}
    }

    func testLateOrWrongAccountTriggersLogoutAndReportsCleanupFailure() async throws {
        let code = try challenge()
        for variant in 0...2 {
            var now = date, logoutCount = 0
            do {
                _ = try await Pair.complete(code, expected: variant == 0 ? "" : UUID().uuidString,
                    now: { now }, send: { request in
                        if variant == 0 { now = code.expires }
                        let response = HTTPURLResponse(url: try XCTUnwrap(request.url), statusCode: 200, httpVersion: nil, headerFields: nil)!
                        return (Data(self.login.utf8), response)
                    }, cleanup: { value in
                        logoutCount += 1
                        XCTAssertEqual(try value.logoutRequest().url?.path, "/prefix/Sessions/Logout")
                        if variant == 2 { throw SyncReadError.unauthorized }
                    })
                XCTFail("cannot authorize")
            } catch Pair.Failure.expired { XCTAssertEqual(variant, 0) }
            catch SyncReadError.unauthorized { XCTAssertEqual(variant, 1) }
            catch Pair.Failure.logoutUnconfirmed { XCTAssertEqual(variant, 2) }
            XCTAssertEqual(logoutCount, 1)
        }
    }

    func testRefuseCrossServerOrProviderReuseBeforeIssuingRequest() async throws {
        let value = try Pair.session(Data(login.utf8), challenge: challenge())
        let foreign = URL(string: "https://other.invalid")!
        do {
            _ = try await value.identify(base: foreign, expected: "")
            XCTFail("cannot forward credentials")
        } catch FilmError.conflict {}
        for (provider, url, identity) in [(Provider.emby,base,account),(.jellyfin,foreign,account),
                                         (.jellyfin,base,UUID().uuidString)] {
            let source = Source(provider, connection: UUID(), profile: UUID())
            do {
                _ = try await value.fetch(source: source, base: url, userID: identity, start: 0, pageLimit: 1)
                XCTFail("foreign source")
            } catch FilmError.conflict {}
        }
    }
}
