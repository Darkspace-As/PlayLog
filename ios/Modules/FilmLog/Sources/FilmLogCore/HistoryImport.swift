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
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("FilmLog/0.1 (https://github.com/Darkspace-As/PlayLog)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        return request
    }
}

extension HistoryImport {
    public static func decodeCSV(_ data: Data, source: Source, allowedTargets: Set<Target>) throws -> [WatchEvent] {
        guard source.provider == .file, data.count <= 8_000_000, let text = String(data:data,encoding:.utf8) else { throw FilmError.invalid }
        var rows: [[String]] = [], row: [String] = [], field = ""
        var quoted = false, closed = false
        let chars = Array(text.unicodeScalars)
        var i = 0
        func finishField() { row.append(field); field = ""; closed = false }
        func finishRow() throws {
            finishField()
            guard row.count == 5, rows.count < 50001 else { throw FilmError.invalid }
            rows.append(row); row = []
        }
        while i < chars.count {
            let c = chars[i]
            if quoted {
                if c == "\"" {
                    if i+1 < chars.count && chars[i+1] == "\"" { field.append("\""); i += 1 }
                    else { quoted = false; closed = true }
                } else { field.unicodeScalars.append(c) }
            } else if c == "," { finishField(); guard row.count < 5 else { throw FilmError.invalid } }
            else if c == "\n" || c == "\r" {
                if c == "\r", i+1 < chars.count, chars[i+1] == "\n" { i += 1 }
                try finishRow()
            } else if c == "\"" && field.isEmpty && !closed { quoted = true }
            else { guard !closed, c != "\"" else { throw FilmError.invalid }; field.unicodeScalars.append(c) }
            i += 1
        }
        guard !quoted else { throw FilmError.invalid }
        if !row.isEmpty || !field.isEmpty || closed { try finishRow() }
        guard rows.first == ["externalID","work","episode","watchedAt","observedSeconds"] else { throw FilmError.invalid }
        let iso = ISO8601DateFormatter()
        return try rows.dropFirst().map { row in
            guard let work = UUID(uuidString:row[1]) else { throw FilmError.invalid }
            let episode = UUID(uuidString:row[2]), date = iso.date(from:row[3]), seconds = Int(row[4])
            guard (row[2].isEmpty || episode != nil), (row[3].isEmpty || date != nil), (row[4].isEmpty || seconds != nil) else { throw FilmError.invalid }
            let target = Target(work:work,episode:episode)
            guard allowedTargets.contains(target) else { throw FilmError.invalid }
            return try WatchEvent(source:source,externalID:row[0],target:target,watchedAt:date,observedSeconds:seconds)
        }
    }
}
