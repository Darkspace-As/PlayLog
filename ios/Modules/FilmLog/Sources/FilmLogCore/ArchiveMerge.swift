import Foundation

struct StoreVersion: Equatable {
    let connection: UUID
    let local: Int64
    let external: Int64
}

/// Only FilmStore can produce a preview. Its rows and source scope are immutable
/// to callers, so confirmation cannot add anything outside the preview.
public struct FilmMergePreview {
    let version: StoreVersion
    let profile: UUID
    public private(set) var works: [LibraryEntry] = []
    public private(set) var seasons: [StoredSeason] = []
    public private(set) var events: [WatchEvent] = []
    public private(set) var conflicts: [WatchEvent] = []
    public private(set) var snapshots: [StateSnapshot] = []
    public private(set) var addedNotes = 0
    public private(set) var addedCollections = 0
    public private(set) var unchanged = 0
    public private(set) var skipped: [Issue: Int] = [:]
    private(set) var personal: PersonalArchive?

    package struct Overlap: Identifiable {
        package let id = UUID()
        package let candidate: WatchEvent
        package let example: WatchEvent
        fileprivate var alternatives: [WatchEvent] = []
    }
    package private(set) var overlaps: [Overlap] = []
    package private(set) var confirmedRewatches = 0

    /// Bind the decision to the immutable preview, never to user-supplied
    /// events. Unselected candidates keep the conservative skip behavior.
    package func includingRewatches(_ selected: Set<UUID>) throws -> Self {
        guard !selected.isEmpty else { return self }
        let choices = overlaps.filter { selected.contains($0.id) }
        guard choices.count == selected.count, confirmedRewatches == 0 else { throw FilmError.conflict }
        var chosen = self
        chosen.overlaps = []
        chosen.confirmedRewatches = choices.count
        var alternatives = 0
        for choice in choices {
            chosen.events.append(choice.candidate)
            chosen.conflicts += choice.alternatives
            alternatives += choice.alternatives.count
        }
        for (key, count) in [(Issue.possibleDuplicate, choices.count), (.history, alternatives)] where count > 0 {
            guard let total = skipped[key], total >= count else { throw FilmError.invalid }
            chosen.skipped[key] = total == count ? nil : total - count
        }
        return chosen
    }
    public var hasChanges: Bool {
        !works.isEmpty || !seasons.isEmpty || !events.isEmpty || !conflicts.isEmpty ||
            !snapshots.isEmpty || personal != nil
    }

    public enum Issue: CaseIterable {
        case work, season, history, possibleDuplicate, serverState, note, collection
    }

    private struct Key: Hashable {
        let source: Source
        let id: String
        init(_ row: WatchEvent) { source = row.source; id = row.externalID }
        init(_ row: StateSnapshot) { source = row.source; id = row.externalItemID }
    }

    init(incoming: FilmRestorePlan, version: StoreVersion, library: [LibraryEntry],
         catalog: [StoredSeason], history: [WatchEvent], pending: [WatchEvent],
         states: [StateSnapshot], archive: PersonalArchive) throws {
        self.version = version
        profile = incoming.profile
        var references = References()
        try mapWorks(incoming.works, against: library, using: &references)
        try mapSeasons(incoming.seasons, against: catalog, using: &references)
        try mapHistory(incoming, against: history, pending: pending, using: references)
        try mapStates(incoming.snapshots, against: states, using: references)
        if let personal = incoming.personal {
            try mapPersonal(personal, against: archive, using: references)
        }
    }

    private struct References {
        var works: [UUID: LibraryEntry] = [:]
        var episodes: [UUID: UUID] = [:]
        var validWorks = Set<UUID>()
        func target(_ value: Target) -> Target? {
            guard let entry = works[value.work] else { return nil }
            if let episode = value.episode {
                guard let id = episodes[episode] else { return nil }
                return Target(work: entry.id, episode: id)
            }
            return entry.item.isFilm ? Target(work: entry.id) : nil
        }
    }

    private mutating func mapWorks(_ incoming: [LibraryEntry], against local: [LibraryEntry],
                                   using refs: inout References) throws {
        var identities: [String: LibraryEntry] = [:]
        for entry in local {
            guard refs.validWorks.insert(entry.id).inserted, identities[entry.item.id] == nil else {
                throw FilmError.invalid
            }
            identities[entry.item.id] = entry
        }
        for entry in incoming {
            if let existing = identities[entry.item.id] {
                guard existing.item.isFilm == entry.item.isFilm,
                      existing.id == entry.id || !refs.validWorks.contains(entry.id) else {
                    skipped[.work, default: 0] += 1
                    continue
                }
                refs.works[entry.id] = existing
                if existing.item == entry.item && existing.status == entry.status { unchanged += 1 }
                else { skipped[.work, default: 0] += 1 }
            } else if refs.validWorks.insert(entry.id).inserted {
                refs.works[entry.id] = entry
                works.append(entry)
            } else { skipped[.work, default: 0] += 1 }
        }
    }

    private mutating func mapSeasons(_ incoming: [StoredSeason], against local: [StoredSeason],
                                     using refs: inout References) throws {
        var existing: [UUID: [Int: StoredSeason]] = [:]
        var seasonIDs = Set<UUID>(), episodeIDs = Set<UUID>()
        var remoteSeasons: [UUID: Set<Int64>] = [:], remoteEpisodes: [UUID: Set<Int64>] = [:]
        for row in local {
            guard seasonIDs.insert(row.id).inserted, existing[row.work]?[row.number] == nil else { throw FilmError.invalid }
            existing[row.work, default: [:]][row.number] = row
            remoteSeasons[row.work, default: []].insert(row.remoteID)
            for item in row.episodes {
                guard episodeIDs.insert(item.id).inserted,
                      remoteEpisodes[row.work, default: []].insert(item.remote.id).inserted else { throw FilmError.invalid }
            }
        }
        for row in incoming {
            guard let entry = refs.works[row.work] else { skipped[.season, default: 0] += 1; continue }
            let work = entry.id
            if let saved = existing[work]?[row.number] {
                guard saved.remoteID == row.remoteID,
                      saved.id == row.id || !seasonIDs.contains(row.id) else {
                    skipped[.season, default: 0] += 1
                    continue
                }
                // Local episode numbers are not cross-device identities.
                let byRemote = Dictionary(uniqueKeysWithValues: saved.episodes.map { ($0.remote.id, $0.id) })
                for episode in row.episodes {
                    guard let id = byRemote[episode.remote.id],
                          id == episode.id || (entry.item.source == .tmdbTV && !episodeIDs.contains(episode.id)) else { continue }
                    refs.episodes[episode.id] = id
                }
                if saved == row { unchanged += 1 } else { skipped[.season, default: 0] += 1 }
                continue
            }
            guard !seasonIDs.contains(row.id), remoteSeasons[work]?.contains(row.remoteID) != true,
                  row.episodes.allSatisfy({ !episodeIDs.contains($0.id) && remoteEpisodes[work]?.contains($0.remote.id) != true }) else {
                skipped[.season, default: 0] += 1
                continue
            }
            seasonIDs.insert(row.id)
            remoteSeasons[work, default: []].insert(row.remoteID)
            for item in row.episodes {
                refs.episodes[item.id] = item.id
                episodeIDs.insert(item.id)
                remoteEpisodes[work, default: []].insert(item.remote.id)
            }
            seasons.append(StoredSeason(id: row.id, profile: profile, work: work, remoteID: row.remoteID,
                                        number: row.number, title: row.title, updatedAt: row.updatedAt, episodes: row.episodes))
        }
    }

    private mutating func mapHistory(_ incoming: FilmRestorePlan, against local: [WatchEvent],
                                     pending: [WatchEvent], using refs: References) throws {
        var saved: [Key: WatchEvent] = [:]
        for row in local {
            guard saved.updateValue(row, forKey: Key(row)) == nil else { throw FilmError.invalid }
        }
        var preserved = Set(pending)
        let byTarget = Dictionary(grouping: local, by: \.target).mapValues(OverlapIndex.init)
        func translated(_ row: WatchEvent) throws -> WatchEvent? {
            guard let target = refs.target(row.target) else { return nil }
            return try WatchEvent(source: row.source, externalID: row.externalID, target: target,
                                  watchedAt: row.watchedAt, observedSeconds: row.observedSeconds, diary: row.diary)
        }
        var overlapIndices: [Key: Int] = [:]
        for row in incoming.events {
            try Task.checkCancellation()
            guard let candidate = try translated(row) else { skipped[.history, default: 0] += 1; continue }
            if let original = saved[Key(row)] {
                if original != candidate && preserved.insert(candidate).inserted { conflicts.append(candidate) }
                else { unchanged += 1 }
            } else if let example = byTarget[candidate.target]?.example(candidate) {
                overlapIndices[Key(row)] = overlaps.count
                overlaps.append(Overlap(candidate: candidate, example: example))
                skipped[.possibleDuplicate, default: 0] += 1
            } else {
                saved[Key(row)] = candidate
                events.append(candidate)
            }
        }
        for row in incoming.conflicts {
            try Task.checkCancellation()
            guard let candidate = try translated(row) else { skipped[.history, default: 0] += 1; continue }
            if let index = overlapIndices[Key(row)] {
                if candidate != overlaps[index].candidate && preserved.insert(candidate).inserted {
                    overlaps[index].alternatives.append(candidate)
                    skipped[.history, default: 0] += 1
                } else { unchanged += 1 }
                continue
            }
            guard let original = saved[Key(row)] else { skipped[.history, default: 0] += 1; continue }
            if original != candidate && preserved.insert(candidate).inserted { conflicts.append(candidate) }
            else { unchanged += 1 }
        }
    }

    private mutating func mapStates(_ incoming: [StateSnapshot], against local: [StateSnapshot],
                                    using refs: References) throws {
        var existing: [Key: StateSnapshot] = [:]
        for state in local {
            guard existing.updateValue(state, forKey: Key(state)) == nil else { throw FilmError.invalid }
        }
        for state in incoming {
            guard let target = refs.target(state.target) else { skipped[.serverState, default: 0] += 1; continue }
            let value = StateSnapshot(source: state.source, externalItemID: state.externalItemID, target: target,
                                      played: state.played, playCount: state.playCount, lastPlayed: state.lastPlayed,
                                      positionSeconds: state.positionSeconds, capturedAt: state.capturedAt)
            if let old = existing[Key(state)] {
                if old == value { unchanged += 1 } else { skipped[.serverState, default: 0] += 1 }
            } else {
                existing[Key(state)] = value
                snapshots.append(value)
            }
        }
    }

    private mutating func mapPersonal(_ incoming: PersonalArchive, against local: PersonalArchive,
                                      using refs: References) throws {
        var next = local
        for (work, note) in incoming.notes {
            guard let key = refs.works[work]?.id else { skipped[.note, default: 0] += 1; continue }
            if let current = next.notes[key] {
                if current == note { unchanged += 1 } else { skipped[.note, default: 0] += 1 }
            } else {
                next.notes[key] = note
                addedNotes += 1
            }
        }
        for var collection in incoming.collections {
            let mapped = collection.works.compactMap { refs.works[$0]?.id }
            guard mapped.count == collection.works.count else { skipped[.collection, default: 0] += 1; continue }
            collection.works = mapped
            if let current = local.collections.first(where: { $0.id == collection.id }) {
                if current == collection { unchanged += 1 } else { skipped[.collection, default: 0] += 1 }
            } else {
                next.collections.append(collection)
                addedCollections += 1
            }
        }
        if addedNotes + addedCollections > 0 {
            try next.validate(works: refs.validWorks)
            next.revision = UUID()
            personal = next
        }
    }
}


/// Bulk imports may have thousands of events for one show. Locate the
/// beginning of the date window once and skip contiguous same-account rows.
/// Both sides are already scoped to the same work, episode and profile.
private struct OverlapIndex {
    private struct Point {
        let date: Date
        let event: WatchEvent
        var source: Source { event.source }
        var nextSource: Int
    }
    private let points: [Point]

    init(_ events: [WatchEvent]) {
        var values = events.compactMap { event in
            event.watchedAt.map { Point(date: $0, event: event, nextSource: 0) }
        }.sorted { $0.date < $1.date }
        for i in values.indices.reversed() {
            let next = i + 1
            let same = next < values.count && values[next].source == values[i].source
            let jump = same ? values[next].nextSource : next
            values[i].nextSource = jump
        }
        points = values
    }

    func example(_ event: WatchEvent) -> WatchEvent? {
        guard let date = event.watchedAt else { return nil }
        var lower = 0, upper = points.count
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if date.timeIntervalSince(points[middle].date) > 120 { lower = middle + 1 }
            else { upper = middle }
        }
        guard lower < points.count else { return nil }
        let index = points[lower].source == event.source ? points[lower].nextSource : lower
        guard index < points.count, abs(date.timeIntervalSince(points[index].date)) <= 120 else { return nil }
        return points[index].event
    }
}
