import Foundation

private func parseDate(_ value: String?) throws -> Date? {
    guard let value else { return nil }
    let fractional = ISO8601DateFormatter(); fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard let date = fractional.date(from: value) ?? ISO8601DateFormatter().date(from: value) else { throw FilmError.invalid }
    return date
}
public enum JellyfinFixtureAdapter {
    private struct DTO: Decodable {
        let ItemId: String?, Played: Bool?, PlayCount: Int?, LastPlayedDate: String?, PlaybackPositionTicks: Int64?
    }
    public static func decode(_ data: Data, source: Source, target: Target, capturedAt: Date) throws -> StateSnapshot {
        guard source.provider == .jellyfin else { throw FilmError.invalid }
        let dto = try JSONDecoder().decode(DTO.self, from: data)
        guard let id = dto.ItemId, !id.isEmpty, dto.PlayCount.map({ $0 >= 0 }) ?? true, dto.PlaybackPositionTicks.map({ $0 >= 0 }) ?? true else { throw FilmError.invalid }
        return StateSnapshot(source: source, externalItemID: id, target: target, played: dto.Played, playCount: dto.PlayCount, lastPlayed: try parseDate(dto.LastPlayedDate), positionSeconds: dto.PlaybackPositionTicks.map { Double($0) / 10_000_000 }, capturedAt: capturedAt)
    }
}
public enum TraktFixtureAdapter {
    private struct DTO: Decodable {
        struct Item: Decodable { struct IDs: Decodable { let trakt: Int64 }; let ids: IDs }
        let id: Int64, watched_at: String?, type: String, movie: Item?, episode: Item?
    }
    // Explicit identity mapping from previously verified provider IDs; unmapped rows fail closed.
    public static func decode(_ data: Data, source: Source, resolve: (String, Int64) -> Target?) throws -> [WatchEvent] {
        guard source.provider == .trakt else { throw FilmError.invalid }
        return try JSONDecoder().decode([DTO].self, from: data).map { dto in
            guard dto.id > 0, let item = dto.type == "movie" ? dto.movie : dto.type == "episode" ? dto.episode : nil, item.ids.trakt > 0, let target = resolve(dto.type, item.ids.trakt), (dto.type == "episode") == (target.episode != nil) else { throw FilmError.invalid }
            return try WatchEvent(source: source, externalID: String(dto.id), target: target, watchedAt: parseDate(dto.watched_at), observedSeconds: nil)
        }
    }
}
