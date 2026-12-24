import Foundation

/// Portable identities are catalog IDs and per-work episode IDs. Device-local
/// UUIDs stay stable even when the two devices added the same TMDB title.
struct FilmCloudShelf {
    static let profile = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    static let source = Source(.manual, connection: profile, profile: profile)
    var rows = [String: FilmCloudRow]()
    var works = [String: LibraryEntry]()
    var seasons = [UUID: [Int: StoredSeason]]()
    private var episodeIDs = [UUID: [Int64: UUID]]()
    private var ids = [UUID: String]()
    private var refs = [UUID: (UUID, Int64)]()
    var personal: PersonalArchive
    var dirtyWorks = [LibraryEntry]()
    var dirtySeasons = [UUID: StoredSeason]()
    var dirtyEvents = [WatchEvent]()
    var dirtyPersonal = false
    private(set) var changedSiblingMetadata = false
    var changed: Bool { dirtyPersonal || !dirtyWorks.isEmpty || !dirtySeasons.isEmpty || !dirtyEvents.isEmpty }

    init(works: [LibraryEntry], seasons: [StoredSeason], personal: PersonalArchive, events: [WatchEvent]) throws {
        self.personal = personal
        for entry in works {
            guard ids[entry.id] == nil, entry.profile == Self.profile, self.works[entry.item.id] == nil,
                  try entry.item.validated() == entry.item else { throw FilmError.invalid }
            self.works[entry.item.id] = entry
            ids[entry.id] = entry.item.id
            try add(.work(entry.item, entry.status))
        }
        for season in seasons {
            guard let work = ids[season.work], season.profile == Self.profile else { throw FilmError.invalid }
            self.seasons[season.work, default: [:]][season.number] = season
            for ep in season.episodes {
                guard refs[ep.id] == nil else { throw FilmError.invalid }
                refs[ep.id] = (season.work, ep.remote.id)
                episodeIDs[season.work, default: [:]][ep.remote.id] = ep.id
                try add(.episode(work: work, season: season.number, seasonID: season.remoteID,
                                 title: season.title, item: ep.remote, active: ep.active))
            }
        }
        for event in events where event.source == Self.source {
            try add(portable(event))
        }
        try personal.validate(works: Set(ids.keys))
        for (id, value) in personal.notes {
            guard let key = ids[id] else { throw FilmError.invalid }
            try add(.note(work: key, value: value))
        }
        for list in personal.collections {
            try add(.collection(id: list.id, name: list.name, works: list.works.compactMap { ids[$0] }))
        }
    }

    func portable(_ event: WatchEvent) throws -> FilmCloudRow {
        guard event.source == Self.source, let work = ids[event.target.work],
              let id = UUID(uuidString: event.externalID), id.uuidString == event.externalID
        else { throw FilmError.invalid }
        var episode: Int64?
        if let key = event.target.episode {
            guard let pair = refs[key], pair.0 == event.target.work else { throw FilmError.invalid }
            episode = pair.1
        }
        return .watch(id: id, work: work, episode: episode, date: event.watchedAt,
                      seconds: event.observedSeconds, diary: event.diary)
    }

    private mutating func add(_ row: FilmCloudRow) throws {
        guard rows.updateValue(row, forKey: row.key) == nil else { throw FilmError.invalid }
    }

    private func entry(_ key: String) throws -> LibraryEntry {
        guard let work = works[key] else { throw FilmError.invalid }
        return work
    }

    mutating func apply(_ row: FilmCloudRow) throws {
        switch row {
        case let .work(item, status):
            let old = works[item.id]
            guard try item.validated() == item,
                  old == nil || old?.item.isFilm == item.isFilm else { throw FilmError.invalid }
            let now = Date()
            let new = LibraryEntry(id: old?.id ?? UUID(), profile: Self.profile, item: item, status: status,
                                   addedAt: old?.addedAt ?? now, updatedAt: now)
            works[item.id] = new
            dirtyWorks.append(new)
        case let .episode(work, number, seasonID, title, item, active):
            let work = try entry(work)
            guard !work.item.isFilm, (0...10_000).contains(number), (0...100_000).contains(item.number),
                  seasonID > 0, item.id > 0, item.runtimeMinutes.map({ $0 >= 0 }) ?? true else { throw FilmError.invalid }
            if work.item.source == .manual {
                guard item.number > 0, seasonID == Int64(number + 1),
                      item.id == Int64(number * 100_001 + item.number), item.special == (number == 0),
                      item.airDate.map(BroadcastDay.isValid) ?? true else { throw FilmError.invalid }
            }
            let season = seasons[work.id]?[number]
            let old = episodeIDs[work.id]?[item.id]
            guard season == nil || season?.remoteID == seasonID,
                  old == nil || season?.episodes.contains(where: { $0.id == old }) == true,
                  seasons[work.id]?.values.contains(where: { $0.number != number && $0.remoteID == seasonID }) != true
            else { throw FilmError.conflict }
            // A season title is represented on each portable episode. A
            // rename can therefore invalidate already enumerated siblings.
            if let season, season.title != title { changedSiblingMetadata = true }
            let episode = StoredEpisode(id: old ?? UUID(), remote: item, active: active)
            var episodes = season?.episodes ?? []
            if let index = episodes.firstIndex(where: { $0.id == old }) { episodes[index] = episode }
            else { episodes.append(episode) }
            let new = StoredSeason(id: season?.id ?? UUID(), profile: Self.profile, work: work.id,
                                   remoteID: seasonID, number: number, title: title, updatedAt: Date(), episodes: episodes)
            seasons[work.id, default: [:]][number] = new
            episodeIDs[work.id, default: [:]][item.id] = episode.id
            dirtySeasons[new.id] = new
        case let .note(work, value):
            personal.notes[try entry(work).id] = value
            dirtyPersonal = true
        case let .collection(id, name, items):
            let list = FilmCollection(id: id, name: name, works: try items.map { try entry($0).id })
            if let index = personal.collections.firstIndex(where: { $0.id == id }) { personal.collections[index] = list }
            else { personal.collections.append(list) }
            dirtyPersonal = true
        case let .watch(id, work, episode, date, seconds, diary):
            let work = try entry(work)
            let episodeID = episode.flatMap { episodeIDs[work.id]?[$0] }
            guard (episode == nil) == work.item.isFilm, (episodeID == nil) == (episode == nil),
                  date.map({ $0 <= Date() }) ?? true else { throw FilmError.invalid }
            let event = try WatchEvent(source: Self.source, externalID: id.uuidString,
                                       target: Target(work: work.id, episode: episodeID),
                                       watchedAt: date, observedSeconds: seconds, diary: diary)
            dirtyEvents.append(event)
        }
        rows[row.key] = row
    }
}
