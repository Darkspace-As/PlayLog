import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum SyncReadError: Error { case invalidRequest, unauthorized, rateLimited, response(Int), invalidResponse }
public enum SyncTransport {
    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }
    public static func read(_ request: URLRequest) async throws -> Data {
        guard request.httpMethod == "GET", let url = request.url, url.scheme == "https", url.user == nil, url.password == nil else { throw SyncReadError.invalidRequest }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil; config.httpCookieStorage = nil; config.timeoutIntervalForResource = 30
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
        return data
    }
}
public struct TraktHistoryRow: Decodable {
    public struct Item: Decodable {
        public struct IDs: Decodable { public let trakt: Int64; public let tmdb: Int64? }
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
}
public enum TraktHistorySync {
    public static func preview(_ data: Data, source: Source, movies: [Int64:Target], episodes: [Int64:Target]) throws -> TraktImportPreview {
        guard source.provider == .trakt, data.count <= 8_000_000 else { throw FilmError.invalid }
        let rows = try JSONDecoder().decode([TraktHistoryRow].self,from:data)
        guard rows.count <= 100 else { throw FilmError.invalid }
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
