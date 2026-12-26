import Foundation

public enum FilmError: Error, Equatable { case invalid, conflict, storage(String) }
public enum Provider: String, Codable, CaseIterable { case jellyfin, plex, emby, trakt, simkl, bangumi, manual, file }
public struct Source: Codable, Hashable {
    public let provider: Provider
    public let connection: UUID // local connection identity; distinct server/account
    public let profile: UUID
    public init(_ provider: Provider, connection: UUID, profile: UUID) { self.provider = provider; self.connection = connection; self.profile = profile }
}
public enum MediaKind: String, Codable { case movie, series, anime }
public struct Work: Codable, Hashable {
    public let id: UUID
    public let kind: MediaKind
    public let title: String
    public init(id: UUID = UUID(), kind: MediaKind, title: String) { self.id = id; self.kind = kind; self.title = title }
}
public struct Target: Codable, Hashable {
    public let work: UUID
    public let episode: UUID? // stable local ID, not guessed from episode number
    public init(work: UUID, episode: UUID? = nil) { self.work = work; self.episode = episode }
}
public struct WatchEvent: Codable, Hashable {
    public let source: Source
    public let externalID: String
    public let target: Target
    public let watchedAt: Date?
    public let observedSeconds: Int? // no runtime/position inference
    public let diary: String?
    public init(source: Source, externalID: String, target: Target, watchedAt: Date?, observedSeconds: Int?, diary: String? = nil) throws {
        guard diary.map({ source.provider == .manual && $0.utf8.count <= 32_768 }) ?? true else { throw FilmError.invalid }
        self.diary = diary
        guard !externalID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, externalID.utf8.count <= 1024, !externalID.contains("\0"), observedSeconds.map({ $0 >= 0 }) ?? true, watchedAt.map({ $0.timeIntervalSince1970.isFinite }) ?? true else { throw FilmError.invalid }
        self.source = source; self.externalID = externalID; self.target = target; self.watchedAt = watchedAt; self.observedSeconds = observedSeconds
    }
}
public struct StateSnapshot: Codable, Hashable {
    public let source: Source
    public let externalItemID: String
    public let target: Target
    public let played: Bool?
    public let playCount: Int?
    public let lastPlayed: Date?
    public let positionSeconds: Double?
    public let capturedAt: Date
}
public enum MatchDecision: Equatable { case distinct, review }
public func match(_ a: WatchEvent, _ b: WatchEvent, tolerance: TimeInterval = 120) -> MatchDecision {
    guard a.source.profile == b.source.profile, a.source != b.source, a.target == b.target, let x = a.watchedAt, let y = b.watchedAt, tolerance >= 0, abs(x.timeIntervalSince(y)) <= tolerance else { return .distinct }
    return .review // never automatically merge separate providers or accounts
}
