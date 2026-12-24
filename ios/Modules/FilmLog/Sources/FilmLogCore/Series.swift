import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct SeasonSummary: Codable, Hashable, Identifiable {
    public let id: Int64
    public let number: Int
    public let title: String
    public let episodeCount: Int?
}
public struct RemoteEpisode: Codable, Hashable, Identifiable {
    public let id: Int64
    public let number: Int
    public let title: String
    public let airDate: String?
    public let runtimeMinutes: Int?
    public let special: Bool
}
public struct RemoteSeason: Codable, Hashable {
    public let id: Int64
    public let number: Int
    public let title: String
    public let episodes: [RemoteEpisode]
    func validate() throws {
        guard id > 0, (0...10000).contains(number), episodes.count <= 10000,
              Set(episodes.map(\.id)).count == episodes.count,
              Set(episodes.map(\.number)).count == episodes.count,
              episodes.allSatisfy({ $0.id > 0 && (0...100000).contains($0.number) && ($0.runtimeMinutes.map { $0 >= 0 } ?? true) }) else { throw FilmError.invalid }
    }
}
public struct StoredEpisode: Codable, Hashable, Identifiable {
    public let id: UUID
    public let remote: RemoteEpisode
    public let active: Bool
}
public struct StoredSeason: Codable, Hashable, Identifiable {
    public let id: UUID
    public let profile: UUID
    public let work: UUID
    public let remoteID: Int64
    public let number: Int
    public let title: String
    public let updatedAt: Date
    public let episodes: [StoredEpisode]
    public var activeEpisodes: [StoredEpisode] { episodes.filter(\.active).sorted { $0.remote.number < $1.remote.number } }
    public func completedIDs(events: [WatchEvent]) -> Set<UUID> {
        // Current milestone: only explicit manual episode completions are authoritative.
        Set(events.filter { $0.source.profile == profile && $0.source.provider == .manual && $0.target.work == work }.compactMap { $0.target.episode })
    }
    public func progress(events: [WatchEvent]) -> EpisodeProgress {
        let items = activeEpisodes.compactMap { try? Episode(id:$0.id, season:id, number:$0.remote.number, isSpecial:$0.remote.special) }
        return EpisodeProgress(episodes:items,completedIDs:completedIDs(events:events),season:id)
    }
}

public enum TMDBSeries {
    private struct ShowDTO: Decodable {
        struct Row: Decodable { let id: Int64; let season_number: Int; let name: String?; let episode_count: Int? }
        let id: Int64; let seasons: [Row]
    }
    private struct SeasonDTO: Decodable {
        struct Row: Decodable { let id: Int64; let episode_number: Int; let season_number: Int; let name: String?; let air_date: String?; let runtime: Int?; let episode_type: String? }
        let id: Int64; let season_number: Int; let name: String?; let episodes: [Row]
    }
    private static func name(_ value: String?, fallback: String) -> String {
        let trimmed = value?.trimmingCharacters(in:.whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? fallback : trimmed
    }
    private static func check(_ data: Data, status: Int) throws {
        switch status { case 200: break; case 401,403: throw TMDBError.unauthorized; case 429: throw TMDBError.rateLimited; default: throw TMDBError.http(status) }
        guard data.count <= 4_000_000 else { throw TMDBError.invalidResponse }
    }
    public static func request(seriesID: Int64, season: Int? = nil, token: String) throws -> URLRequest {
        guard seriesID > 0, season.map({ (0...10000).contains($0) }) ?? true else { throw TMDBError.invalidQuery }
        var request = try TMDBSearch.request(query:"validation",token:token)
        var parts = URLComponents(); parts.scheme = "https"; parts.host = "api.themoviedb.org"; parts.path = "/3/tv/\(seriesID)" + (season.map { "/season/\($0)" } ?? "")
        parts.queryItems = [.init(name:"language",value:"zh-CN")]; request.url = parts.url
        return request
    }
    public static func decodeSeasons(_ data: Data, status: Int, seriesID: Int64) throws -> [SeasonSummary] {
        try check(data,status:status); let dto = try JSONDecoder().decode(ShowDTO.self,from:data)
        guard dto.id == seriesID, Set(dto.seasons.map(\.id)).count == dto.seasons.count, Set(dto.seasons.map(\.season_number)).count == dto.seasons.count else { throw TMDBError.invalidResponse }
        return try dto.seasons.map { row in
            guard row.id > 0, (0...10000).contains(row.season_number), row.episode_count.map({ $0 >= 0 }) ?? true else { throw TMDBError.invalidResponse }
            return SeasonSummary(id:row.id,number:row.season_number,title:name(row.name,fallback:row.season_number == 0 ? "特别篇" : "第 \(row.season_number) 季"),episodeCount:row.episode_count)
        }.sorted { $0.number < $1.number }
    }
    public static func decodeSeason(_ data: Data, status: Int, number: Int, expectedID: Int64) throws -> RemoteSeason {
        try check(data,status:status); let dto = try JSONDecoder().decode(SeasonDTO.self,from:data)
        guard dto.season_number == number, dto.id == expectedID, dto.episodes.allSatisfy({ $0.season_number == number }) else { throw TMDBError.invalidResponse }
        let episodes = dto.episodes.map { row in RemoteEpisode(id:row.id,number:row.episode_number,title:name(row.name,fallback:"第 \(row.episode_number) 集"),airDate:row.air_date.flatMap { $0.isEmpty ? nil : $0 },runtimeMinutes:row.runtime,special:number == 0 || row.episode_type == "special") }
        let season = RemoteSeason(id:dto.id,number:number,title:name(dto.name,fallback:number == 0 ? "特别篇" : "第 \(number) 季"),episodes:episodes); try season.validate(); return season
    }
    public static func seasons(seriesID: Int64, token: String) async throws -> [SeasonSummary] {
        let (data,status) = try await TMDBSearch.fetchData(request(seriesID:seriesID,token:token)); return try decodeSeasons(data,status:status,seriesID:seriesID)
    }
    public static func season(seriesID: Int64, summary: SeasonSummary, token: String) async throws -> RemoteSeason {
        let (data,status) = try await TMDBSearch.fetchData(request(seriesID:seriesID,season:summary.number,token:token)); return try decodeSeason(data,status:status,number:summary.number,expectedID:summary.id)
    }
}


/// Calendar dates from the cached catalogue, never inferred watch events.
public struct Broadcast: Identifiable, Equatable {
    public var id: UUID { episode.id }
    public let work: UUID
    public let day: String
    public let season: Int
    public let episode: StoredEpisode

    public static func schedule(seasons: [StoredSeason], profile: UUID, followed: Set<UUID>) -> [Broadcast] {
        let parser = DateFormatter()
        parser.calendar = Calendar(identifier: .gregorian)
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(secondsFromGMT: 0)
        parser.dateFormat = "yyyy-MM-dd"
        parser.isLenient = false
        var items: [Broadcast] = []
        for season in seasons where season.profile == profile && followed.contains(season.work) {
            for episode in season.activeEpisodes {
                guard let day = episode.remote.airDate, day.utf8.count == 10,
                      let date = parser.date(from: day), parser.string(from: date) == day else { continue }
                items.append(Broadcast(work: season.work, day: day, season: season.number, episode: episode))
            }
        }
        return items.sorted { ($0.day, $0.work.uuidString, $0.season, $0.episode.remote.number)
                            < ($1.day, $1.work.uuidString, $1.season, $1.episode.remote.number) }
    }
}
