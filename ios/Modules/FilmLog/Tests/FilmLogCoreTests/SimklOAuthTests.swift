import XCTest
@testable import FilmLogCore

final class SimklOAuthTests: XCTestCase {
    private let device = Data(#"{"device_code":"private/value+1","user_code":"FAKE-1234","verification_uri":"https://simkl.com/pin","verification_uri_complete":"https://simkl.com/pin?user_code=FAKE-1234","expires_in":900,"interval":5}"#.utf8)
    private let tokens = Data(#"{"access_token":"fixture-access","refresh_token":"fixture-refresh","token_type":"Bearer","expires_in":604800,"scope":"media:read"}"#.utf8)
    private let date = Date(timeIntervalSince1970: 1000)

    func testDeviceFormIsReadOnlyWithNoSecretOrCredentialInURL() throws {
        let setup = try SimklOAuth.startRequest(clientID: "fixture")
        XCTAssertEqual(setup.url?.absoluteString, "https://api.simkl.com/oauth2/device")
        XCTAssertEqual(setup.httpMethod, "POST")
        XCTAssertEqual(String(decoding: try XCTUnwrap(setup.httpBody), as: UTF8.self), "client_id=fixture&scope=media%3Aread")
        let code = try SimklOAuth.device(device, clientID: "fixture", now: date)
        XCTAssertEqual(code.approval.absoluteString, "https://simkl.com/pin?user_code=FAKE-1234")
        XCTAssertEqual(code.expires.timeIntervalSince(date), 900)
        let poll = try SimklOAuth.pollRequest(code)
        XCTAssertEqual(poll.url?.absoluteString, "https://api.simkl.com/oauth2/token")
        let form = String(decoding: try XCTUnwrap(poll.httpBody), as: UTF8.self)
        XCTAssertTrue(form.contains("device_code=private%2Fvalue%2B1"))
        XCTAssertTrue(form.contains("grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Adevice_code"))
        XCTAssertFalse(form.contains("client_secret"))
        XCTAssertThrowsError(try SimklOAuth.startRequest(clientID: "bad value"))
    }

    func testRejectUnexpectedApprovalHostCodeIntervalAndScope() throws {
        for pair in [("simkl.com","example.invalid"), ("FAKE-1234", "bad"), ("\"interval\":5","\"interval\":0"),
                     ("\"expires_in\":900","\"expires_in\":901"), ("?user_code=", "?other=")] {
            let bad = Data(String(decoding: device, as: UTF8.self).replacingOccurrences(of: pair.0, with: pair.1).utf8)
            XCTAssertThrowsError(try SimklOAuth.device(bad, clientID: "fixture", now: date))
        }
        for pair in [("media:read","media:read media:write"),("Bearer","Other"),("fixture-access","fixture-refresh"),
                     ("fixture-refresh",""),("604800","0")] {
            let bad = Data(String(decoding: tokens, as: UTF8.self).replacingOccurrences(of: pair.0, with: pair.1).utf8)
            XCTAssertThrowsError(try SimklOAuth.token(bad, clientID: "fixture", now: date))
        }
    }

    func testPendingSlowDownAndRefreshAndRevoke() async throws {
        var time = date, waits = [Int]()
        let code = try SimklOAuth.device(device, clientID: "fixture", now: date)
        var responses = [(Data(#"{"error":"authorization_pending"}"#.utf8),400),
                         (Data(#"{"error":"slow_down"}"#.utf8),400), (tokens,200)]
        let grant = try await SimklOAuth.poll(code, now: { time }, wait: { seconds in
            waits.append(seconds)
            time.addTimeInterval(TimeInterval(seconds))
        }, send: { _ in responses.removeFirst() })
        XCTAssertEqual(waits, [5,5,10])
        XCTAssertEqual(grant.expires.timeIntervalSince(time), 604800)
        let refresh = try SimklOAuth.refreshRequest(grant)
        XCTAssertEqual(refresh.url?.path, "/oauth2/token")
        let form = String(decoding: try XCTUnwrap(refresh.httpBody), as: UTF8.self)
        XCTAssertTrue(form.contains("grant_type=refresh_token"))
        XCTAssertFalse(form.contains("fixture-access"))
        let revoke = try SimklOAuth.revokeRequest(grant)
        XCTAssertEqual(revoke.url?.absoluteString, "https://api.simkl.com/oauth2/revoke")
        XCTAssertEqual(String(decoding: try XCTUnwrap(revoke.httpBody), as: UTF8.self), "client_id=fixture&token=fixture-refresh")
    }

    func testHostPauseSkipsPollingUntilVisibleOrExpired() async throws {
        var time = date, waits = [Int](), requests = 0
        let code = try SimklOAuth.device(device, clientID: "fixture", now: date)
        _ = try await SimklOAuth.poll(code, now: { time }, wait: { seconds in
            waits.append(seconds)
            time.addTimeInterval(TimeInterval(seconds))
        }, canPoll: { waits.count >= 3 }, send: { _ in
            requests += 1
            return (self.tokens, 200)
        })
        XCTAssertEqual(requests, 1)
        XCTAssertEqual(waits, [5,5,5])
        do {
            _ = try await SimklOAuth.poll(code, now: { time }, wait: { seconds in
                time.addTimeInterval(TimeInterval(seconds))
            }, canPoll: { false }, send: { _ in XCTFail("must not poll when hidden"); throw FilmError.invalid })
            XCTFail("hidden code cannot be authorized")
        } catch SimklFailure.expired {}
    }

    func testLateSuccessfulReplyIsDiscardedAndNeverReturned() async throws {
        var time = date, discarded = 0
        let code = try SimklOAuth.device(device, clientID: "fixture", now: date)
        do {
            _ = try await SimklOAuth.poll(code, now: { time }, wait: { _ in },
                discardLate: { _ in discarded += 1 }, send: { _ in
                    time.addTimeInterval(901)
                    return (self.tokens, 200)
                })
            XCTFail("late grant")
        } catch SimklFailure.expired {}
        XCTAssertEqual(discarded, 1)
    }

    func testDeadlineClientFailureAndCancellationStopPolling() async throws {
        var time = date
        let code = try SimklOAuth.device(device, clientID: "fixture", now: date)
        do {
            _ = try await SimklOAuth.poll(code, now: { time }, wait: { _ in time.addTimeInterval(901) },
                                           send: { _ in XCTFail("expired"); throw FilmError.invalid })
            XCTFail("expected timeout")
        } catch SimklFailure.expired {}
        do {
            _ = try await SimklOAuth.poll(code, now: { self.date }, wait: { _ in },
                send: { _ in (Data(#"{"error":"invalid_client"}"#.utf8),401) })
            XCTFail("expected rejected client")
        } catch SimklFailure.client {}
        do {
            _ = try await SimklOAuth.poll(code, now: { self.date }, wait: { _ in throw CancellationError() },
                send: { _ in XCTFail("cancelled"); throw FilmError.invalid })
            XCTFail("expected cancellation")
        } catch is CancellationError {}
    }
}
