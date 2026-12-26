import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum TMDBError: Error, Equatable { case missingToken, invalidQuery, unauthorized, rateLimited, http(Int), invalidResponse }
public struct TMDBPage: Equatable {
    public let items: [CatalogItem]
    public let page: Int
    public let totalPages: Int
}
public enum TMDBSearch {
    public static func request(query: String, page: Int = 1, language: String = "zh-CN", token: String) throws -> URLRequest {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !secret.isEmpty, secret.utf8.count <= 8192, !secret.unicodeScalars.contains(where: { CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) }) else { throw TMDBError.missingToken }
        guard !q.isEmpty, q.utf8.count <= 512, (1...500).contains(page), ["zh-CN", "zh-TW", "en-US", "ja-JP"].contains(language) else { throw TMDBError.invalidQuery }
        var parts = URLComponents(); parts.scheme = "https"; parts.host = "api.themoviedb.org"; parts.path = "/3/search/multi"
        parts.queryItems = [.init(name: "query", value: q), .init(name: "page", value: String(page)), .init(name: "language", value: language), .init(name: "include_adult", value: "false")]
        guard let url = parts.url else { throw TMDBError.invalidQuery }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Bearer " + secret, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }
    private struct Payload: Decodable {
        let page: Int
        let total_pages: Int
        let results: [Row]
    }
    private struct Row: Decodable {
        let id: Int64
        let media_type: String?
        let adult: Bool?
        let title: String?
        let name: String?
        let original_title: String?
        let original_name: String?
        let release_date: String?
        let first_air_date: String?
        let overview: String?
        let poster_path: String?
    }
    public static func decode(_ data: Data, status: Int, expectedPage: Int, ranking: Ranking? = nil) throws -> TMDBPage {
        switch status {
        case 200: break
        case 401, 403: throw TMDBError.unauthorized
        case 429: throw TMDBError.rateLimited
        default: throw TMDBError.http(status)
        }
        guard data.count <= 4_000_000 else { throw TMDBError.invalidResponse }
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        guard payload.page == expectedPage, (1...500).contains(payload.page), payload.total_pages >= 0 else { throw TMDBError.invalidResponse }
        var seen = Set<String>()
        let items = payload.results.compactMap { row -> CatalogItem? in
            guard row.adult != true, row.id > 0 else { return nil }
            let source: CatalogSource
            let title: String?, original: String?, date: String?
            let kind: MediaKind
            if let ranking, let type = row.media_type, type != ranking.rawValue { return nil }
            switch row.media_type ?? ranking?.rawValue {
            case "movie": source = .tmdbMovie; title = row.title; original = row.original_title; date = row.release_date; kind = .movie
            case "tv": source = .tmdbTV; title = row.name; original = row.original_name; date = row.first_air_date; kind = .series
            default: return nil // people and unknown media are not library works
            }
            guard let name = [title, original].compactMap({ $0 }).first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return nil }
            let year = date.flatMap { value -> String? in
                let candidate = String(value.prefix(4)); return candidate.count == 4 && candidate.allSatisfy(\.isASCII) && Int(candidate).map({ (1000...9999).contains($0) }) == true ? candidate : nil
            }
            guard let item = try? CatalogItem(source: source, externalID: String(row.id), title: name, originalTitle: original, year: year, overview: row.overview, posterPath: row.poster_path, kind: kind), seen.insert(item.id).inserted else { return nil }
            return item
        }
        return TMDBPage(items: items, page: payload.page, totalPages: min(payload.total_pages, 500))
    }
    private final class NoRedirect: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
    }
    public static func fetch(query: String, page: Int = 1, language: String = "zh-CN", token: String) async throws -> TMDBPage {
        let request = try request(query: query, page: page, language: language, token: token)
        let (data,status) = try await fetchData(request)
        return try decode(data, status: status, expectedPage: page)
    }
    static func fetchData(_ request: URLRequest) async throws -> (Data, Int) {
        guard request.url?.scheme == "https", request.url?.host == "api.themoviedb.org" else { throw TMDBError.invalidQuery }
        let config = URLSessionConfiguration.ephemeral; config.urlCache = nil; config.httpCookieStorage = nil; config.timeoutIntervalForResource = 30
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse, http.url?.scheme == "https", http.url?.host == "api.themoviedb.org" else { throw TMDBError.invalidResponse }
        return (data, http.statusCode)
    }
}

extension TMDBSearch {
    public static func trendingRequest(token: String) throws -> URLRequest {
        var request = try self.request(query:"validation",token:token)
        var parts = URLComponents(); parts.scheme = "https"; parts.host = "api.themoviedb.org"; parts.path = "/3/trending/all/week"
        parts.queryItems = [.init(name:"language",value:"zh-CN")]; request.url = parts.url
        return request
    }
    public static func trending(token: String) async throws -> TMDBPage {
        let (data,status) = try await fetchData(trendingRequest(token:token)); return try decode(data,status:status,expectedPage:1)
    }
}


extension TMDBSearch {
    public enum Ranking: String { case movie, tv }

    public static func rankingRequest(_ ranking: Ranking, page: Int, token: String) throws -> URLRequest {
        var request = try self.request(query: "validation", page: page, token: token)
        var url = URLComponents()
        url.scheme = "https"
        url.host = "api.themoviedb.org"
        url.path = "/3/\(ranking.rawValue)/top_rated"
        url.queryItems = [.init(name: "language", value: "zh-CN"), .init(name: "page", value: String(page))]
        request.url = url.url
        return request
    }

    public static func topRated(_ ranking: Ranking, page: Int, token: String) async throws -> TMDBPage {
        let (bytes, status) = try await fetchData(rankingRequest(ranking, page: page, token: token))
        return try decode(bytes, status: status, expectedPage: page, ranking: ranking)
    }
}
