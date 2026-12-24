import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum PlexHistoryReader {
    public static func request(base: URL, token: String, start: Int = 0) throws -> URLRequest {
        guard var parts = URLComponents(url:base,resolvingAgainstBaseURL:false), parts.scheme == "https", parts.host != nil, parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil, (0...1000000).contains(start), !token.isEmpty, token.utf8.count <= 8192, !token.unicodeScalars.contains(where:{ CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) }) else { throw FilmError.invalid }
        parts.path = (parts.path.hasSuffix("/") ? String(parts.path.dropLast()) : parts.path) + "/status/sessions/history/all"
        parts.queryItems = [.init(name:"X-Plex-Container-Start",value:String(start)),.init(name:"X-Plex-Container-Size",value:"100")]
        guard let url = parts.url else { throw FilmError.invalid }
        var request = URLRequest(url:url,timeoutInterval:20)
        request.setValue(token,forHTTPHeaderField:"X-Plex-Token")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        return request
    }
    public struct Row: Decodable {
        public let historyKey: String?
        public let ratingKey: String?
        public let title: String?
        public let viewedAt: Int64?
        public let accountID: Int64?
    }
    private struct Envelope: Decodable {
        struct Container: Decodable { let Metadata: [Row]?; let totalSize: Int? }
        let MediaContainer: Container
    }
    public static func decode(_ data: Data) throws -> [Row] {
        guard data.count <= 8_000_000 else { throw FilmError.invalid }
        let rows = try JSONDecoder().decode(Envelope.self,from:data).MediaContainer.Metadata ?? []
        guard rows.count <= 100 else { throw FilmError.invalid }; return rows
    }
    public static func fetch(base: URL, token: String, start: Int) async throws -> [Row] {
        try decode(await SyncTransport.read(request(base:base,token:token,start:start)))
    }
}
public enum SimklReader {
    public static func request(token: String, clientID: String) throws -> URLRequest {
        guard [token,clientID].allSatisfy({ !$0.isEmpty && $0.utf8.count <= 8192 && !$0.unicodeScalars.contains(where:{ CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) }) }) else { throw FilmError.invalid }
        return try SimklSync.request(endpoint: .items, token: token, clientID: clientID)
    }
    public struct Title: Decodable {
        public struct IDs: Decodable { let simkl: Int64?; let tmdb: String? }
        let ids: IDs?
        let title: String?
        let year: Int?
    }
    public struct Item: Decodable {
        let movie: Title?
        let show: Title?
        let anime_type: String?
        public let status: String?
        public let watched_episodes_count: Int?
        public let last_watched_at: String?
        public let user_rating: Int?
    }
    public struct Library: Decodable {
        public let movies: [Item]?
        public let shows: [Item]?
        public let anime: [Item]?
    }
    public static func decode(_ data: Data) throws -> Library {
        guard data.count <= 8_000_000 else { throw FilmError.invalid }
        return try JSONDecoder().decode(Library.self,from:data)
    }
    public static func fetch(token: String, clientID: String) async throws -> Library {
        let bytes = try await SimklSync.download(.activity, token: token, clientID: clientID)
        let activity = try SimklSync.decodeActivity(bytes)
        return try await SimklSync.pull(since: nil, activity: activity) { endpoint, _ in
            try await SimklSync.download(endpoint, token: token, clientID: clientID)
        }.library
    }
}
