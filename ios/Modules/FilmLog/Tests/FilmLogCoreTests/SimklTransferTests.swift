import XCTest
@testable import FilmLogCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

final class SimklTransferTests: XCTestCase {
    private let profile = UUID()
    private let prior = "2026-05-03T12:00:00.120Z"
    private let date = "2026-05-03T12:01:00.000Z"

    private func activity(_ timestamp: String) -> Data {
        Data("""
        {"all":"\(timestamp)","movies":{"completed":"\(timestamp)"},"tv_shows":{},"anime":{}}
        """.utf8)
    }

    func testSplitOnlyForDocumentedSizeErrorAndLibraryEndpoint() throws {
        let query = try SimklSync.request(endpoint: .state(.movies,"completed"), token: "mock", clientID: "test", since: prior)
        let url = try XCTUnwrap(query.url)
        XCTAssertEqual(url.path, "/sync/all-items/movies/completed")
        let params = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        XCTAssertEqual(params.first { $0.name == "date_from" }?.value, prior)
        XCTAssertThrowsError(try SimklSync.request(endpoint: .state(.movies,"watching"), token: "mock", clientID: "test"))
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 400, httpVersion: nil, headerFields: nil))
        let tooBig = Data(#"{"code":400,"error":"max_items","message":"over"}"#.utf8)
        XCTAssertThrowsError(try SimklSync.checked((tooBig,response), endpoint: .items)) { error in
            XCTAssertEqual(error as? SimklFailure, .tooLarge)
        }
        for (raw, path) in [(tooBig,SimklSync.Endpoint.account), (Data("{}".utf8),.items)] {
            XCTAssertThrowsError(try SimklSync.checked((raw,response), endpoint: path)) { error in
                guard case SyncReadError.response(400) = error else { return XCTFail("unexpected retry") }
            }
        }
    }

    func testSplitEveryTypeAndStatusPreservesExactDateAndAllRows() async throws {
        let activity = try SimklSync.decodeActivity(self.activity(prior))
        let cursor = SimklCursor(profile: profile, account: 2, activity: activity, archive: 12, anchor: nil)
        var paths = Set<String>(), activityChecks = 0
        let choice = try await SimklSync.read(account: 2, profile: profile, cursor: cursor) { endpoint, since in
            if endpoint == .activity {
                XCTAssertNil(since)
                activityChecks += 1
                return self.activity(self.date)
            }
            XCTAssertEqual(since, self.prior)
            XCTAssertTrue(paths.insert(endpoint.path).inserted)
            guard case .state(let type, let status) = endpoint else { throw SimklFailure.tooLarge }
            let key = type == .movies ? "movie" : "show"
            let id = paths.count
            return Data("""
            {"\(type.rawValue)":[{"status":"\(status)","anime_type":"tv","\(key)":{"title":"Fixture","ids":{"simkl":\(id),"tmdb":"\(id)"}}}]}
            """.utf8)
        }
        guard case .review(let result) = choice else { return XCTFail("expected pending review") }
        XCTAssertEqual(activityChecks, 2)
        XCTAssertEqual(paths.count, 17)
        XCTAssertEqual(result.parts, 13)
        XCTAssertEqual(result.items.count, 13)
        XCTAssertEqual(result.skipped, 0)
        XCTAssertEqual(result.prior, cursor)
        XCTAssertFalse(paths.contains("/sync/all-items/movies/hold"))
        XCTAssertFalse(paths.contains("/sync/all-items/movies/watching"))
    }

    func testPartialReadFailureStopsRemainingSegmentsAndKeepsOldSnapshot() async throws {
        var calls = [String]()
        do {
            _ = try await SimklSync.read(account: 1, profile: profile, cursor: nil) { endpoint, _ in
                calls.append(endpoint.path)
                switch endpoint {
                case .activity: return self.activity(self.date)
                case .items: throw SimklFailure.tooLarge
                case .category(.movies): return Data(#"{"movies":[]}"#.utf8)
                default: throw SyncReadError.rateLimited
                }
            }
            XCTFail("partial success")
        } catch SyncReadError.rateLimited {}
        XCTAssertEqual(calls, ["/sync/activities", "/sync/all-items", "/sync/all-items/movies", "/sync/all-items/shows"])
    }

    func testChangedActivityOrMisroutedResponseCannotCreateReview() async throws {
        for scenario in 0...2 {
            var activityChecks = 0
            do {
                _ = try await SimklSync.read(account: 1, profile: profile, cursor: nil) { endpoint, _ in
                    switch endpoint {
                    case .activity:
                        activityChecks += 1
                        return self.activity(activityChecks == 1 ? self.prior : self.date)
                    case .items: throw SimklFailure.tooLarge
                    case .category(.movies) where scenario == 1: return Data(#"{"shows":[]}"#.utf8)
                    case .category(.shows) where scenario == 2: throw SimklFailure.tooLarge
                    case .state(.shows, _) where scenario == 2:
                        return Data(#"{"shows":[{"status":"hold"}]}"#.utf8)
                    default: return Data("{}".utf8)
                    }
                }
                XCTFail("inconsistent responses")
            } catch FilmError.conflict {}
        }
    }

    func testSingleOversizedBucketCannotLoop() async throws {
        var count = 0
        do {
            _ = try await SimklSync.read(account: 1, profile: profile, cursor: nil) { endpoint, _ in
                if endpoint == .activity { return self.activity(self.date) }
                count += 1
                throw SimklFailure.tooLarge
            }
            XCTFail("unbounded pull")
        } catch SimklFailure.tooLarge {}
        XCTAssertEqual(count, 3)
    }
}
