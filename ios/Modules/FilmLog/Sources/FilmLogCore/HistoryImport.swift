import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
public enum HistoryImport {
    public struct Row: Codable {
        public let externalID: String
        public let work: UUID
        public let episode: UUID?
        public let watchedAt: Date?
        public let observedSeconds: Int?
    }
    public static func decodeJSON(_ data: Data, source: Source, allowedTargets: Set<Target>) throws -> [WatchEvent] {
        guard source.provider == .file, data.count <= 8_000_000 else { throw FilmError.invalid }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        let rows = try decoder.decode([Row].self,from:data)
        guard rows.count <= 50000 else { throw FilmError.invalid }
        return try rows.map { row in
            let target = Target(work:row.work,episode:row.episode)
            guard allowedTargets.contains(target) else { throw FilmError.invalid }
            return try WatchEvent(source:source,externalID:row.externalID,target:target,watchedAt:row.watchedAt,observedSeconds:row.observedSeconds)
        }
    }
}
public enum TraktReadRequest {
    public static func history(page: Int, token: String, clientID: String) throws -> URLRequest {
        func valid(_ value: String) -> Bool {
            !value.isEmpty && value.utf8.count <= 8192 && !value.unicodeScalars.contains { CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) }
        }
        guard (1...10000).contains(page), valid(token), valid(clientID) else { throw FilmError.invalid }
        var parts = URLComponents(); parts.scheme = "https"; parts.host = "api.trakt.tv"; parts.path = "/sync/history"
        parts.queryItems = [.init(name:"page",value:String(page)),.init(name:"limit",value:"100")]
        guard let url = parts.url else { throw FilmError.invalid }
        var request = URLRequest(url:url,timeoutInterval:20)
        request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization")
        request.setValue(clientID,forHTTPHeaderField:"trakt-api-key")
        request.setValue("2",forHTTPHeaderField:"trakt-api-version")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        return request
    }
}
