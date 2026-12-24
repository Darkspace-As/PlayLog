import Foundation

public enum LibraryStatus: String, Codable, CaseIterable { case planned, watching, completed, paused, dropped }
public struct Season: Codable, Hashable {
    public let id: UUID
    public let work: UUID
    public let number: Int
    public init(id: UUID = UUID(), work: UUID, number: Int) throws {
        guard number >= 0 else { throw FilmError.invalid }
        self.id = id; self.work = work; self.number = number
    }
}
public struct Episode: Codable, Hashable {
    public let id: UUID
    public let season: UUID
    public let number: Int
    public let isSpecial: Bool
    public init(id: UUID = UUID(), season: UUID, number: Int, isSpecial: Bool = false) throws {
        guard number >= 0 else { throw FilmError.invalid }
        self.id = id; self.season = season; self.number = number; self.isSpecial = isSpecial
    }
}
public struct EpisodeProgress: Equatable {
    public let completed: Int
    public let total: Int
    public let next: UUID?
    // Only explicit completed episode identities count; repeats and specials do not inflate regular progress.
    public init(episodes: [Episode], completedIDs: Set<UUID>, season: UUID) {
        var seen = Set<UUID>()
        let regular = episodes.filter { $0.season == season && !$0.isSpecial && seen.insert($0.id).inserted }
            .sorted { ($0.number, $0.id.uuidString) < ($1.number, $1.id.uuidString) }
        total = regular.count
        completed = regular.filter { completedIDs.contains($0.id) }.count
        next = regular.first { !completedIDs.contains($0.id) }?.id
    }
}
