import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum SyncReadError: Error { case invalidRequest, unauthorized, rateLimited, response(Int), invalidResponse }
public enum SyncTransport {
    final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }
    public static func read(_ request: URLRequest) async throws -> Data {
        try await response(request).data
    }

    static func response(_ request: URLRequest) async throws -> (data: Data, http: HTTPURLResponse) {
        guard request.httpMethod == "GET", let url = request.url, url.scheme == "https", url.user == nil, url.password == nil else { throw SyncReadError.invalidRequest }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil; config.httpCookieStorage = nil; config.urlCredentialStorage = nil; config.timeoutIntervalForResource = 30
        let session = URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        defer { session.finishTasksAndInvalidate() }
        let (data,response) = try await session.data(for:request)
        guard let http = response as? HTTPURLResponse, http.url == url else { throw SyncReadError.invalidResponse }
        switch http.statusCode {
        case 200: break
        case 401,403: throw SyncReadError.unauthorized
        case 429: throw SyncReadError.rateLimited
        default: throw SyncReadError.response(http.statusCode)
        }
        guard data.count <= 8_000_000 else { throw SyncReadError.invalidResponse }
        return (data, http)
    }
}
public struct TraktHistoryRow: Codable, Equatable {
    public struct Item: Codable, Equatable {
        public struct IDs: Codable, Equatable { public let trakt: Int64; public let tmdb: Int64? }
        public let ids: IDs
    }
    public let id: Int64
    public let watched_at: String?
    public let type: String
    public let movie: Item?
    public let episode: Item?
}
public struct TraktImportPreview {
    public let events: [WatchEvent]
    public let unmatched: Int
    public let received: Int

    /// Existing clients used caller-entered connection IDs. Flag possible
    /// duplicate imports after account binding, but never fold genuine rewatches.
    public func needsReview(against existing: [WatchEvent]) -> [WatchEvent] {
        let byTarget = Dictionary(grouping: existing, by: \.target)
        return events.filter { event in
            (byTarget[event.target] ?? []).contains { previous in
                guard previous.source.profile == event.source.profile,
                      previous.source != event.source else { return false }
                return (previous.source.provider == .trakt && previous.externalID == event.externalID)
                    || match(previous, event) == .review
            }
        }
    }
}
public enum TraktHistorySync {
    private struct Settings: Decodable {
        struct Account: Decodable {
            struct Identity: Decodable { let uuid: String }
            let ids: Identity
        }
        let user: Account
    }
    public static func userIdentity(_ data: Data) throws -> String {
        let key = try JSONDecoder().decode(Settings.self, from: data).user.ids.uuid
        guard (1...256).contains(key.utf8.count), key.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95
        }) else { throw FilmError.invalid }
        return key
    }
    public static func identity(token: String, clientID: String) async throws -> String {
        var request = try TraktReadRequest.history(page: 1, token: token, clientID: clientID)
        request.url = URL(string: "https://api.trakt.tv/users/settings")
        return try userIdentity(await SyncTransport.read(request))
    }
    public static func preview(_ data: Data, source: Source, movies: [Int64:Target], episodes: [Int64:Target]) throws -> TraktImportPreview {
        guard source.provider == .trakt, data.count <= 8_000_000 else { throw FilmError.invalid }
        let rows = try JSONDecoder().decode([TraktHistoryRow].self,from:data)
        guard rows.count <= 100 else { throw FilmError.invalid }
        return try preview(rows, source: source, movies: movies, episodes: episodes)
    }
    static func preview(_ rows: [TraktHistoryRow], source: Source, movies: [Int64:Target], episodes: [Int64:Target]) throws -> TraktImportPreview {
        var events: [WatchEvent] = [], unmatched = 0
        let iso = ISO8601DateFormatter(), fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        for row in rows {
            guard row.id > 0 else { throw FilmError.invalid }
            let target: Target?
            switch row.type {
            case "movie": target = row.movie?.ids.tmdb.flatMap { movies[$0] }
            case "episode": target = row.episode?.ids.tmdb.flatMap { episodes[$0] }
            default: target = nil
            }
            guard let target, (row.type == "episode") == (target.episode != nil) else { unmatched += 1; continue }
            let date = row.watched_at.flatMap { fractional.date(from:$0) ?? iso.date(from:$0) }
            guard row.watched_at == nil || date != nil else { throw FilmError.invalid }
            events.append(try WatchEvent(source:source,externalID:String(row.id),target:target,watchedAt:date,observedSeconds:nil))
        }
        return TraktImportPreview(events:events,unmatched:unmatched,received:rows.count)
    }
    public static func fetch(page: Int, token: String, clientID: String) async throws -> Data {
        try await SyncTransport.read(TraktReadRequest.history(page:page,token:token,clientID:clientID))
    }
}
