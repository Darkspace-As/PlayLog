import Foundation
import CSQLite

/// Materialize only validated FilmLog rows. Never install a user-selected SQLite
/// file as the live database or execute SQL obtained from a backup.
public struct FilmRestorePlan {
    public let profile: UUID
    public let inspection: BackupInspection
    let works: [LibraryEntry]
    let seasons: [StoredSeason]
    let events: [WatchEvent]
    let conflicts: [WatchEvent]
    let snapshots: [StateSnapshot]
    let personal: PersonalArchive?

    private struct EventKey: Hashable {
        let source: Source
        let id: String
    }

    public init(bytes: Data, profile: UUID) throws {
        guard !bytes.isEmpty, bytes.count <= FilmBackupInspector.maximumBytes else { throw FilmError.invalid }
        self.profile = profile
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("FilmLog-\(UUID()).sqlite")
        try Task.checkCancellation()
        #if os(iOS)
        try bytes.write(to: file, options: [.withoutOverwriting, .completeFileProtection])
        #else
        try bytes.write(to: file, options: .withoutOverwriting)
        #endif
        defer { try? FileManager.default.removeItem(at: file) }
        let report = try FilmBackupInspector.inspect(url: file)
        inspection = report
        var connection: OpaquePointer?
        guard sqlite3_open_v2(file.path, &connection, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              let db = connection else {
            if let connection { sqlite3_close(connection) }
            throw FilmError.invalid
        }
        defer { sqlite3_close(db) }
        guard sqlite3_exec(db, "PRAGMA trusted_schema=OFF; PRAGMA query_only=ON;", nil, nil, nil) == SQLITE_OK else {
            throw FilmError.invalid
        }

        func rows<T: Decodable>(_ sql: String, _ check: (T, OpaquePointer) throws -> Bool) throws -> [T] {
            var handle: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &handle, nil) == SQLITE_OK, let stmt = handle else { throw FilmError.invalid }
            defer { sqlite3_finalize(stmt) }
            var results: [T] = []
            while true {
                try Task.checkCancellation()
                let status = sqlite3_step(stmt)
                if status == SQLITE_DONE { return results }
                guard status == SQLITE_ROW, sqlite3_column_type(stmt, 0) == SQLITE_BLOB,
                      let ptr = sqlite3_column_blob(stmt, 0) else { throw FilmError.invalid }
                let data = Data(bytes: ptr, count: Int(sqlite3_column_bytes(stmt, 0)))
                let row = try JSONDecoder().decode(T.self, from: data)
                guard try check(row, stmt) else { throw FilmError.invalid }
                results.append(row)
            }
        }
        func text(_ stmt: OpaquePointer, _ column: Int32) throws -> String {
            guard sqlite3_column_type(stmt, column) == SQLITE_TEXT,
                  let chars = sqlite3_column_text(stmt, column) else { throw FilmError.invalid }
            let data = Data(bytes: chars, count: Int(sqlite3_column_bytes(stmt, column)))
            guard let string = String(data: data, encoding: .utf8) else { throw FilmError.invalid }
            return string
        }
        func sourceKey(_ stmt: OpaquePointer) throws -> Source {
            try JSONDecoder().decode(Source.self, from: Data(text(stmt, 1).utf8))
        }

        var workIDs = Set<UUID>(), series = Set<UUID>(), targets = Set<Target>()
        works = try rows("SELECT payload,profile,identity FROM library") { (row: LibraryEntry, s) in
            guard try text(s, 1) == profile.uuidString, row.profile == profile,
                  try text(s, 2) == row.item.id, try row.item.validated() == row.item,
                  workIDs.insert(row.id).inserted else { return false }
            if row.item.isFilm { targets.insert(Target(work: row.id)) }
            if !row.item.isFilm { series.insert(row.id) }
            return true
        }
        var episodeIDs = Set<UUID>(), seasonIDs = Set<UUID>()
        var remoteIDs = [UUID: Set<Int64>]()
        var seasonKeys = [UUID: Set<Int64>]()
        seasons = try rows("SELECT payload,profile,work,number FROM season_catalog") { (row: StoredSeason, s) in
            guard try text(s, 1) == profile.uuidString, row.profile == profile,
                  try text(s, 2) == row.work.uuidString, series.contains(row.work),
                  sqlite3_column_type(s, 3) == SQLITE_INTEGER, sqlite3_column_int64(s, 3) == Int64(row.number),
                  seasonIDs.insert(row.id).inserted, seasonKeys[row.work, default: []].insert(row.remoteID).inserted
            else { return false }
            try RemoteSeason(id: row.remoteID, number: row.number, title: row.title,
                             episodes: row.activeEpisodes.map(\.remote)).validate()
            for episode in row.episodes {
                guard episodeIDs.insert(episode.id).inserted, episode.remote.id > 0,
                      remoteIDs[row.work, default: []].insert(episode.remote.id).inserted else { return false }
                targets.insert(Target(work: row.work, episode: episode.id))
            }
            return true
        }
        func validate(_ row: WatchEvent, _ s: OpaquePointer) throws -> Bool {
            _ = try WatchEvent(source: row.source, externalID: row.externalID, target: row.target,
                               watchedAt: row.watchedAt, observedSeconds: row.observedSeconds, diary: row.diary)
            return try row.source.profile == profile && sourceKey(s) == row.source &&
                text(s, 2) == row.externalID && targets.contains(row.target)
        }
        events = try rows("SELECT payload,source,external_id FROM events", validate)
        let keys = Set(events.map { EventKey(source: $0.source, id: $0.externalID) })
        // SQL keys are text, but the same logical Source has many JSON
        // spellings. They must never collapse into duplicates on re-encoding.
        guard keys.count == events.count else { throw FilmError.invalid }
        conflicts = try rows("SELECT payload,source,external_id FROM conflicts") { (row: WatchEvent, s) in
            try validate(row, s) && keys.contains(EventKey(source: row.source, id: row.externalID))
        }
        guard Set(conflicts).count == conflicts.count else { throw FilmError.invalid }
        let archives: [PersonalArchive] = try rows("SELECT payload,profile FROM personal_archive") { (row: PersonalArchive, s) in
            try row.validate(works: workIDs)
            return try text(s, 1) == profile.uuidString
        }
        guard archives.count <= 1 else { throw FilmError.invalid }
        personal = archives.first
        if report.schemaVersion >= 5 {
            snapshots = try rows("SELECT payload,source,item FROM source_snapshots") { (row: StateSnapshot, s) in
                guard try sourceKey(s) == row.source, row.source.profile == profile,
                      row.source.provider == .jellyfin || row.source.provider == .emby,
                      try text(s, 2) == row.externalItemID, !row.externalItemID.isEmpty,
                      !row.externalItemID.contains("\0"), row.externalItemID.utf8.count <= 1024,
                      row.playCount.map({ $0 >= 0 }) ?? true,
                      row.positionSeconds.map({ $0 >= 0 && $0.isFinite }) ?? true else { return false }
                return targets.contains(row.target)
            }
            guard Set(snapshots.map { EventKey(source: $0.source, id: $0.externalItemID) }).count == snapshots.count
            else { throw FilmError.invalid }
        } else { snapshots = [] }
    }
}
