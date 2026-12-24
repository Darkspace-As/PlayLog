import XCTest
@testable import FilmLogCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class SimklPollingTests: XCTestCase {
    let start = Date(timeIntervalSince1970: 12_345)
    let device = #"{"device_code":"fixture-private","user_code":"TEST-1234","verification_uri":"https://simkl.com/pin","expires_in":900,"interval":5}"#
    let token = #"{"access_token":"fixture","refresh_token":"other","token_type":"Bearer","expires_in":3600,"scope":"media:read"}"#

    func testTimeoutDoublesPollSpacingWithNoReplayOfOtherRequests() async throws {
        let pending = try SimklOAuth.device(Data(device.utf8), clientID: "test", now: start)
        var now = start, waits = [Int]()
        _ = try await SimklOAuth.poll(pending, now: { now }, wait: { delay in
            waits.append(delay)
            now.addTimeInterval(TimeInterval(delay))
        }, send: { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "Cache-Control"), "no-store")
            XCTAssertFalse(request.httpShouldHandleCookies)
            if waits.count <= 2 { throw URLError(.timedOut) }
            if waits.count == 3 { return (Data(#"{"error":"slow_down"}"#.utf8), 400) }
            return (Data(self.token.utf8), 200)
        })
        XCTAssertEqual(waits, [5,10,20,25])
        var calls = 0
        do {
            _ = try await SimklOAuth.poll(pending, now: { now }, wait: { _ in }, send: { _ in
                calls += 1
                throw URLError(.notConnectedToInternet)
            })
            XCTFail()
        } catch let error as URLError { XCTAssertEqual(error.code, .notConnectedToInternet) }
        XCTAssertEqual(calls, 1)
    }

    func testTimeoutBudgetSurvivesAStoppedClock() async throws {
        let pending = try SimklOAuth.device(Data(device.utf8), clientID: "test", now: start)
        var seconds = 0
        do {
            _ = try await SimklOAuth.poll(pending, now: { self.start }, wait: { delay in
                seconds += delay
                if seconds > 900 { throw SimklFailure.invalid }
            }, send: { _ in throw URLError(.timedOut) })
            XCTFail()
        } catch SimklFailure.expired {}
        XCTAssertEqual(seconds, 900)
    }

    func testRevokedDuringRequestDiscardsGrant() async throws {
        let pending = try SimklOAuth.device(Data(device.utf8), clientID: "test", now: start)
        var granted = true, discarded = 0
        do {
            _ = try await SimklOAuth.poll(pending, now: { self.start }, wait: { _ in },
                canPoll: { granted }, discardUnusable: { _ in discarded += 1 }, send: { _ in
                    granted = false
                    return (Data(self.token.utf8), 200)
                })
            XCTFail()
        } catch is CancellationError {}
        XCTAssertEqual(discarded, 1)
    }

    func testAmbiguousRepliesFailBeforeCredentialsAreUsed() throws {
        func extend(_ name: String) -> Data { Data((token.dropLast() + "," + name + "}").utf8) }
        for field in [#""scope":"media:read""#, #""\u0073cope":"media:write""#,
                      #""access_token":"second""#, #""error":"access_denied""#] {
            XCTAssertThrowsError(try SimklOAuth.token(extend(field), clientID: "test", now: start))
        }
        let details = extend(#""extra":{"escaped":"a:b\"","items":[{"x":1}]}"#)
        XCTAssertNoThrow(try SimklOAuth.token(details, clientID: "test", now: start))
        let double = device.replacingOccurrences(of: "\"interval\":5", with: "\"interval\":5,\"interval\":9")
        XCTAssertThrowsError(try SimklOAuth.device(Data(double.utf8), clientID: "test", now: start))
    }

    func testDeniedCallbackDescriptionsCannotTurnIntoAnApproval() throws {
        let base = SimklOAuth.redirect + "?state=s&iss=https%3A%2F%2Fsimkl.com&error=access_denied"
        for (suffix, expected) in [("&error_description=untrusted", SimklFailure.denied),
                                    ("&code=ambiguous", .invalid), ("&state=s", .invalid)] {
            let url = try XCTUnwrap(URL(string: base + suffix))
            XCTAssertThrowsError(try SimklOAuth.received(url, state: "s")) {
                XCTAssertEqual($0 as? SimklFailure, expected)
            }
        }
    }
}
