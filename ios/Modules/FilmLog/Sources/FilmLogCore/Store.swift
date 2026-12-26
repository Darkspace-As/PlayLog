import Foundation
import CSQLite

public enum ImportResult: Equatable { case inserted, repeated, conflict }
// Actor keeps a single SQLite connection and serializes transactions.
public actor FilmStore {
    private let db: OpaquePointer
    private let connectionID = UUID()
    private let archiveURL: URL
    private let encoder: JSONEncoder = { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]; return e }()
    public init(url: URL) throws {
        var handle: OpaquePointer?
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK, let h = handle else { if let handle { sqlite3_close(handle) }; throw FilmError.storage("open") }
        do {
            try Self.exec(h, "PRAGMA foreign_keys=ON; PRAGMA busy_timeout=5000;")
            try Self.exec(h, "PRAGMA trusted_schema=OFF; BEGIN IMMEDIATE;")
            let version = try FilmSchema.validate(h)
            for (index, migration) in FilmSchema.migrations.enumerated().dropFirst(version) {
                for sql in migration { try Self.exec(h, sql) }
                try Self.exec(h, "PRAGMA user_version=\(index + 1)")
            }
            try Self.exec(h, "COMMIT")
        } catch {
            try? Self.exec(h, "ROLLBACK")
            sqlite3_close(h)
            throw error
        }
        db = h
        archiveURL = url
    }
    /// The scheduler must never recreate a missing archive or run migrations.
    package init(cloudDatabaseURL url: URL) throws {
        var handle: OpaquePointer?
        // Read the final path component without following a symlink. Requesting
        // NSURL resource values twice also asks Foundation for volume metadata
        // unrelated to opening this SQLite file.
        guard url.isFileURL, try FileManager.default.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType == .typeRegular,
              sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
              let h = handle else { if let handle { sqlite3_close(handle) }; throw FilmError.invalid }
        do {
            try Self.exec(h, "PRAGMA trusted_schema=OFF; PRAGMA busy_timeout=2000; PRAGMA foreign_keys=ON")
            guard try FilmSchema.validate(h) == FilmSchema.migrations.count else { throw FilmError.invalid }
        } catch {
            sqlite3_close(h)
            throw error
        }
        db = h
        archiveURL = url
    }
    deinit { sqlite3_close(db) }
    private static func exec(_ db: OpaquePointer, _ sql: String) throws { guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { throw FilmError.storage(String(cString: sqlite3_errmsg(db))) } }
    private func statement(_ sql: String, _ body: (OpaquePointer) throws -> Void) throws {
        var s: OpaquePointer?; guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else { throw FilmError.storage("prepare") }; defer { sqlite3_finalize(s) }; try body(s)
    }
    private func bind(_ s: OpaquePointer, _ index: Int32, _ text: String) throws {
        guard sqlite3_bind_text(s,index,text,-1,unsafeBitCast(-1, to: sqlite3_destructor_type.self)) == SQLITE_OK else { throw FilmError.storage("bind text") }
    }
    private func bind(_ s: OpaquePointer, _ index: Int32, _ data: Data) throws {
        let rc = data.withUnsafeBytes { sqlite3_bind_blob(s,index,$0.baseAddress,Int32($0.count),unsafeBitCast(-1,to:sqlite3_destructor_type.self)) }; guard rc == SQLITE_OK else { throw FilmError.storage("bind blob") }
    }
    private func payload(_ s: OpaquePointer) throws -> Data { guard let p = sqlite3_column_blob(s,0) else { throw FilmError.storage("empty payload") }; return Data(bytes:p,count:Int(sqlite3_column_bytes(s,0))) }
    public func ingest(_ events: [WatchEvent]) throws -> [ImportResult] {
        try ingest(events, version: nil)
    }
    private func ingest(_ events: [WatchEvent], version: StoreVersion?,
                        progress: TraktProgressUpdate? = nil) throws -> [ImportResult] {
        try Self.exec(db,"BEGIN IMMEDIATE;")
        do {
            if let version, try storeVersion() != version { throw FilmError.conflict }
            if let progress {
                try Task.checkCancellation()
                guard try traktProgress(profile: progress.location.source.profile) == progress.expected else {
                    throw FilmError.conflict
                }
            }
            var results: [ImportResult] = []
            for event in events {
                // Codable synthesis bypasses initializer validation; revalidate at trust boundary.
                _ = try WatchEvent(source:event.source,externalID:event.externalID,target:event.target,watchedAt:event.watchedAt,observedSeconds:event.observedSeconds,diary:event.diary)
                let source = String(decoding:try encoder.encode(event.source),as:UTF8.self), data = try encoder.encode(event)
                var existing: Data?
                try statement("SELECT payload FROM events WHERE source=? AND external_id=?") { s in
                    try bind(s,1,source); try bind(s,2,event.externalID); let rc = sqlite3_step(s); if rc == SQLITE_ROW { existing = try payload(s) } else if rc != SQLITE_DONE { throw FilmError.storage("read") }
                }
                if existing == data { results.append(.repeated); continue }
                let sql = existing == nil ? "INSERT INTO events VALUES(?,?,?)" : "INSERT OR IGNORE INTO conflicts VALUES(?,?,?)"
                try statement(sql) { s in try bind(s,1,source); try bind(s,2,event.externalID); try bind(s,3,data); guard sqlite3_step(s) == SQLITE_DONE else { throw FilmError.storage("write") } }
                results.append(existing == nil ? .inserted : .conflict)
            }
            try Self.exec(db,"COMMIT;"); return results
        } catch { try? Self.exec(db,"ROLLBACK;"); throw error }
    }
    public func events(profile: UUID) throws -> [WatchEvent] {
        var rows: [WatchEvent] = []
        try statement("SELECT payload FROM events") { s in
            while true { let rc = sqlite3_step(s); if rc == SQLITE_DONE { break }; guard rc == SQLITE_ROW else { throw FilmError.storage("read") }; let e = try JSONDecoder().decode(WatchEvent.self,from:payload(s)); if e.source.profile == profile { rows.append(e) } }
        }; return rows
    }
    public func library(profile: UUID) throws -> [LibraryEntry] {
        try unsortedLibrary(profile: profile).sorted { ($0.updatedAt, $0.id.uuidString) > ($1.updatedAt, $1.id.uuidString) }
    }
    private func unsortedLibrary(profile: UUID) throws -> [LibraryEntry] {
        var rows: [LibraryEntry] = []
        try statement("SELECT payload FROM library WHERE profile=?") { s in
            try bind(s,1,profile.uuidString)
            while true {
                let rc = sqlite3_step(s); if rc == SQLITE_DONE { break }; guard rc == SQLITE_ROW else { throw FilmError.storage("read library") }
                let row = try JSONDecoder().decode(LibraryEntry.self,from:payload(s)); guard row.profile == profile else { throw FilmError.invalid }; rows.append(row)
            }
        }
        return rows
    }
    @discardableResult public func save(item: CatalogItem, status: LibraryStatus, profile: UUID, at date: Date = Date()) throws -> LibraryEntry {
        let item = try item.validated(); guard date.timeIntervalSince1970.isFinite else { throw FilmError.invalid }
        try Self.exec(db,"BEGIN IMMEDIATE;")
        do {
            var previous: LibraryEntry?
            try statement("SELECT payload FROM library WHERE profile=? AND identity=?") { s in
                try bind(s,1,profile.uuidString); try bind(s,2,item.id)
                let rc = sqlite3_step(s); if rc == SQLITE_ROW { previous = try JSONDecoder().decode(LibraryEntry.self,from:payload(s)) } else if rc != SQLITE_DONE { throw FilmError.storage("read library item") }
            }
            if let previous { guard previous.profile == profile, previous.item.id == item.id else { throw FilmError.invalid } }
            // Preserve explicit anime classification when an existing result is added again from search.
            let classified = previous?.item.kind == .anime && item.kind != .anime ? try item.classified(as: .anime) : item
            let entry = LibraryEntry(id: previous?.id ?? UUID(),profile:profile,item:classified,status:status,addedAt:previous?.addedAt ?? date,updatedAt:date)
            let data = try encoder.encode(entry)
            try statement("INSERT INTO library VALUES(?,?,?) ON CONFLICT(profile,identity) DO UPDATE SET payload=excluded.payload") { s in
                try bind(s,1,profile.uuidString); try bind(s,2,item.id); try bind(s,3,data); guard sqlite3_step(s) == SQLITE_DONE else { throw FilmError.storage("save library") }
            }
            try Self.exec(db,"COMMIT;"); return entry
        } catch { try? Self.exec(db,"ROLLBACK;"); throw error }
    }
    public func recordMovieWatch(entryID: UUID, profile: UUID, watchedAt: Date, eventID: UUID = UUID(), observedSeconds: Int? = nil, diary: String? = nil) throws {
        guard watchedAt.timeIntervalSince1970.isFinite, watchedAt <= Date(), let entry = try library(profile:profile).first(where: { $0.id == entryID }), entry.item.isFilm else { throw FilmError.invalid }
        let source = Source(.manual,connection:profile,profile:profile)
        let result = try ingest([WatchEvent(source:source,externalID:eventID.uuidString,target:Target(work:entry.id),watchedAt:watchedAt,observedSeconds:observedSeconds,diary:diary)])
        guard result == [.inserted] || result == [.repeated] else { throw FilmError.conflict }
    }
    /// Summarize exactly the main database being copied, without creating a
    /// temporary file, decoding private notes or touching the pairing ledger.
    package func backupInventory() throws -> FilmBackupInventory {
        try Self.exec(db, "BEGIN")
        defer { try? Self.exec(db, "ROLLBACK") }
        let works = try scalar("SELECT count(*) FROM main.library")
        let pages = try scalar("PRAGMA main.page_count")
        let size = try scalar("PRAGMA main.page_size")
        guard pages > 0, size > 0, pages <= Int64.max / size else { throw FilmError.invalid }
        return try FilmBackupInventory(bytes: pages * size, works: works,
                                       seasons: scalar("SELECT count(*) FROM main.season_catalog"),
                                       events: scalar("SELECT count(*) FROM main.events"),
                                       conflicts: scalar("SELECT count(*) FROM main.conflicts"),
                                       snapshots: scalar("SELECT count(*) FROM main.source_snapshots"),
                                       personal: scalar("SELECT EXISTS(SELECT 1 FROM main.personal_archive)") != 0)
    }

    public func backup(to url: URL) throws {
        try copyBackup(to: url)
    }

    /// Pin a read snapshot before checking the size. Exporting an oversized
    /// archive must not create the plaintext destination, even temporarily.
    package func exportBackup(to url: URL, limit: Int = FilmBackupInspector.maximumBytes) throws {
        try Task.checkCancellation()
        guard limit > 0, limit <= FilmBackupInspector.maximumBytes else { throw FilmError.invalid }
        try Self.exec(db, "BEGIN")
        var copied = false
        do {
            _ = try scalar("SELECT count(*) FROM main.sqlite_master")
            let pages = try scalar("PRAGMA main.page_count"), size = try scalar("PRAGMA main.page_size")
            guard size > 0, pages > 0, pages <= Int64(limit) / size else { throw FilmError.invalid }
            try copyBackup(to: url)
            copied = true
            try Task.checkCancellation()
            try Self.exec(db, "COMMIT")
        } catch {
            try? Self.exec(db, "ROLLBACK")
            if copied { try? FileManager.default.removeItem(at: url) }
            throw error
        }
    }

    private func copyBackup(to url: URL) throws {
        // Destination must be new; reserve atomically. Never overwrite a prior backup.
        #if os(iOS)
        try Data().write(to: url, options: [.withoutOverwriting, .completeFileProtection])
        #else
        try Data().write(to: url, options: .withoutOverwriting)
        #endif
        var dest: OpaquePointer?; var success = false
        defer { if let dest { sqlite3_close(dest) }; if !success { try? FileManager.default.removeItem(at:url) } }
        guard sqlite3_open_v2(url.path,&dest,SQLITE_OPEN_READWRITE,nil) == SQLITE_OK, let dest, let b = sqlite3_backup_init(dest,"main",db,"main") else { throw FilmError.storage("backup init") }
        var rc = SQLITE_OK
        let step: Int32 = sqlite3_get_autocommit(db) == 0 ? 128 : -1
        repeat {
            if Task.isCancelled { break }
            rc = sqlite3_backup_step(b, step)
        } while rc == SQLITE_OK
        let end = sqlite3_backup_finish(b)
        try Task.checkCancellation()
        guard rc == SQLITE_DONE, end == SQLITE_OK else { throw FilmError.storage("backup") }
        success = true
    }
}

extension FilmStore {
    public func seasons(work: UUID, profile: UUID) throws -> [StoredSeason] {
        var rows: [StoredSeason] = []
        try statement("SELECT payload FROM season_catalog WHERE profile=? AND work=? ORDER BY number") { s in
            try bind(s,1,profile.uuidString); try bind(s,2,work.uuidString)
            while true {
                let rc = sqlite3_step(s); if rc == SQLITE_DONE { break }; guard rc == SQLITE_ROW else { throw FilmError.storage("season read") }
                let row = try JSONDecoder().decode(StoredSeason.self,from:payload(s)); guard row.profile == profile, row.work == work else { throw FilmError.invalid }; rows.append(row)
            }
        }; return rows
    }
    @discardableResult public func cacheSeason(_ remote: RemoteSeason, work: UUID, profile: UUID, seriesID: Int64, at date: Date = Date()) throws -> StoredSeason {
        try remote.validate(); guard date.timeIntervalSince1970.isFinite else { throw FilmError.invalid }
        try Self.exec(db,"BEGIN IMMEDIATE;")
        do {
            guard let entry = try library(profile:profile).first(where:{ $0.id == work }), entry.item.source == .tmdbTV, entry.item.externalID == String(seriesID) else { throw FilmError.invalid }
            let all = try seasons(work:work,profile:profile), old = all.first { $0.number == remote.number }
            if let old { guard old.remoteID == remote.id, old.updatedAt <= date else { throw FilmError.conflict } }
            let ids = Set(remote.episodes.map(\.id))
            guard !all.contains(where:{ $0.number != remote.number && ($0.remoteID == remote.id || $0.episodes.contains(where:{ ids.contains($0.remote.id) })) }) else { throw FilmError.conflict }
            let oldEpisodes = old?.episodes ?? []
            guard Set(oldEpisodes.map { $0.remote.id }).count == oldEpisodes.count else { throw FilmError.invalid }
            let previous = Dictionary(uniqueKeysWithValues:oldEpisodes.map { ($0.remote.id,$0) })
            var episodes = remote.episodes.map { StoredEpisode(id:previous[$0.id]?.id ?? UUID(),remote:$0,active:true) }
            // Omitted episodes remain addressable for history; not counted as current catalog entries.
            episodes += (old?.episodes ?? []).filter { !ids.contains($0.remote.id) }.map { StoredEpisode(id:$0.id,remote:$0.remote,active:false) }
            let row = StoredSeason(id:old?.id ?? UUID(),profile:profile,work:work,remoteID:remote.id,number:remote.number,title:remote.title,updatedAt:date,episodes:episodes)
            try writeSeason(row)
            try Self.exec(db,"COMMIT;"); return row
        } catch { try? Self.exec(db,"ROLLBACK;"); throw error }
    }
    private func writeSeason(_ row: StoredSeason) throws {
        let data = try encoder.encode(row)
        try statement("INSERT INTO season_catalog VALUES(?,?,?,?) ON CONFLICT(profile,work,number) DO UPDATE SET payload=excluded.payload") { s in
            try bind(s,1,row.profile.uuidString); try bind(s,2,row.work.uuidString)
            guard sqlite3_bind_int(s,3,Int32(row.number)) == SQLITE_OK else { throw FilmError.storage("season bind") }
            try bind(s,4,data); guard sqlite3_step(s) == SQLITE_DONE else { throw FilmError.storage("season write") }
        }
    }

    // A local work's season/episode keys are meaningful only inside that
    // work. They are deliberately excluded from all provider ID lookups.
    public func addLocalEpisode(work: UUID, profile: UUID, season: Int, number: Int, title: String,
                                airDate: String? = nil) throws {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard (0...10_000).contains(season), (1...100_000).contains(number),
              airDate.map(BroadcastDay.isValid) ?? true,
              name.utf8.count <= 2048, !name.contains("\0") else { throw FilmError.invalid }
        try Self.exec(db, "BEGIN IMMEDIATE")
        do {
            guard let entry = try library(profile: profile).first(where: { $0.id == work }),
                  entry.item.source == .manual, !entry.item.isFilm else { throw FilmError.invalid }
            let old = try seasons(work: work, profile: profile).first { $0.number == season }
            var episodes = old?.episodes ?? []
            guard episodes.count < 10_000, !episodes.contains(where: { $0.remote.number == number }) else {
                throw FilmError.conflict
            }
            let episode = RemoteEpisode(id: Int64(season * 100_001 + number), number: number,
                                        title: name.isEmpty ? "第 \(number) 集" : name,
                                        airDate: airDate, runtimeMinutes: nil, special: season == 0)
            episodes.append(StoredEpisode(id: UUID(), remote: episode, active: true))
            let row = StoredSeason(id: old?.id ?? UUID(), profile: profile, work: work,
                                   remoteID: Int64(season + 1), number: season,
                                   title: season == 0 ? "特别篇" : "第 \(season) 季",
                                   updatedAt: Date(), episodes: episodes)
            try writeSeason(row)
            try Self.exec(db, "COMMIT")
        } catch { try? Self.exec(db, "ROLLBACK"); throw error }
    }

    @discardableResult
    public func updateLocalAirDate(work: UUID, profile: UUID, expected: StoredEpisode,
                                   airDate: String?) throws -> StoredEpisode {
        guard expected.active, airDate.map(BroadcastDay.isValid) ?? true else { throw FilmError.invalid }
        try Self.exec(db, "BEGIN IMMEDIATE")
        do {
            guard let entry = try library(profile: profile).first(where: { $0.id == work }),
                  entry.item.source == .manual, !entry.item.isFilm else { throw FilmError.invalid }
            let matches = try seasons(work: work, profile: profile).filter { season in
                season.episodes.contains { $0.id == expected.id }
            }
            guard matches.count == 1, let season = matches.first,
                  let index = season.episodes.firstIndex(of: expected) else { throw FilmError.conflict }
            let previous = expected.remote
            let remote = RemoteEpisode(id: previous.id, number: previous.number, title: previous.title,
                                        airDate: airDate, runtimeMinutes: previous.runtimeMinutes, special: previous.special)
            let updated = StoredEpisode(id: expected.id, remote: remote, active: true)
            var episodes = season.episodes
            episodes[index] = updated
            try writeSeason(StoredSeason(id: season.id, profile: profile, work: work, remoteID: season.remoteID,
                                         number: season.number, title: season.title, updatedAt: Date(), episodes: episodes))
            try Self.exec(db, "COMMIT")
            return updated
        } catch { try? Self.exec(db, "ROLLBACK"); throw error }
    }

    public func allSeasons(profile: UUID) throws -> [StoredSeason] {
        var rows: [StoredSeason] = []
        try statement("SELECT payload FROM season_catalog WHERE profile=?") { stmt in
            try bind(stmt, 1, profile.uuidString)
            while true {
                let rc = sqlite3_step(stmt)
                if rc == SQLITE_DONE { break }
                guard rc == SQLITE_ROW else { throw FilmError.storage("season read") }
                let season = try JSONDecoder().decode(StoredSeason.self, from: payload(stmt))
                guard season.profile == profile else { throw FilmError.invalid }
                rows.append(season)
            }
        }
        return rows
    }

    public func recordEpisodeWatch(work: UUID, episode: UUID, profile: UUID, watchedAt: Date, eventID: UUID = UUID(), observedSeconds: Int? = nil, diary: String? = nil) throws {
        guard watchedAt.timeIntervalSince1970.isFinite, watchedAt <= Date(), try seasons(work:work,profile:profile).contains(where:{ $0.activeEpisodes.contains(where:{ $0.id == episode }) }) else { throw FilmError.invalid }
        let source = Source(.manual,connection:profile,profile:profile)
        let result = try ingest([WatchEvent(source:source,externalID:eventID.uuidString,target:Target(work:work,episode:episode),watchedAt:watchedAt,observedSeconds:observedSeconds,diary:diary)])
        guard result == [.inserted] || result == [.repeated] else { throw FilmError.conflict }
    }
}

extension FilmStore {
    public func personalArchive(profile: UUID) throws -> PersonalArchive {
        var result = PersonalArchive()
        try statement("SELECT payload FROM personal_archive WHERE profile=?") { s in
            try bind(s,1,profile.uuidString)
            let rc = sqlite3_step(s)
            if rc == SQLITE_ROW { result = try JSONDecoder().decode(PersonalArchive.self,from:payload(s)) }
            else if rc != SQLITE_DONE { throw FilmError.storage("archive read") }
        }
        return result
    }
    public func savePersonalArchive(_ archive: PersonalArchive, profile: UUID, expectedRevision: UUID) throws {
        try Self.exec(db,"BEGIN IMMEDIATE;")
        do {
            let previous = try personalArchive(profile:profile)
            guard previous.revision == expectedRevision else { throw FilmError.conflict }
            try archive.validate(works:Set(try library(profile:profile).map { $0.id }))
            var next = archive; next.revision = UUID()
            let data = try encoder.encode(next)
            try statement("INSERT INTO personal_archive VALUES(?,?) ON CONFLICT(profile) DO UPDATE SET payload=excluded.payload") { s in
                try bind(s,1,profile.uuidString); try bind(s,2,data)
                guard sqlite3_step(s) == SQLITE_DONE else { throw FilmError.storage("archive write") }
            }
            try Self.exec(db,"COMMIT;")
        } catch { try? Self.exec(db,"ROLLBACK;"); throw error }
    }
}

extension FilmStore {
    public func importHistoryJSON(_ data: Data, profile: UUID, connection: UUID, csv: Bool = false) throws -> [ImportResult] {
        var targets = Set<Target>()
        for entry in try library(profile:profile) {
            if entry.item.isFilm { targets.insert(Target(work:entry.id)) }
            for season in try seasons(work:entry.id,profile:profile) {
                for episode in season.episodes { targets.insert(Target(work:entry.id,episode:episode.id)) }
            }
        }
        let source = Source(.file,connection:connection,profile:profile)
        return try ingest(csv ? HistoryImport.decodeCSV(data,source:source,allowedTargets:targets) : HistoryImport.decodeJSON(data,source:source,allowedTargets:targets))
    }
}

extension FilmStore {
    private func providerTargets(profile: UUID) throws -> (movies: [Int64:Target], episodes: [Int64:Target]) {
        var movies: [Int64:Target] = [:], episodes: [Int64:Target] = [:], ambiguous = Set<Int64>()
        for entry in try library(profile:profile) {
            if entry.item.source == .tmdbMovie, let id = Int64(entry.item.externalID) { movies[id] = Target(work:entry.id) }
            guard entry.item.source == .tmdbTV else { continue }
            for season in try seasons(work:entry.id,profile:profile) {
                for episode in season.episodes {
                    let id = episode.remote.id, target = Target(work:entry.id,episode:episode.id)
                    if let old = episodes[id], old != target { ambiguous.insert(id) }
                    episodes[id] = target
                }
            }
        }
        for id in ambiguous { episodes.removeValue(forKey:id) }
        return (movies, episodes)
    }
    public func previewTraktHistory(_ batch: TraktHistorySync.Batch) throws -> TraktSelection {
        let profile = batch.source.profile
        try Self.exec(db, "BEGIN")
        do {
            let version = try storeVersion()
            if let progress = batch.progress, try traktProgress(profile: profile) != progress.expected {
                throw FilmError.conflict
            }
            let targets = try providerTargets(profile: profile)
            let preview = try TraktHistorySync.preview(batch.rows, source: batch.source,
                                                       movies: targets.movies, episodes: targets.episodes)
            let review = preview.needsReview(against: try events(profile: profile))
            try Self.exec(db, "COMMIT")
            return TraktSelection(batch: batch, preview: preview, review: review, version: version)
        } catch {
            try? Self.exec(db, "ROLLBACK")
            throw error
        }
    }

    public func importTraktHistory(_ selection: TraktSelection, profile: UUID, confirmOverlap: Bool) throws -> [ImportResult] {
        guard !selection.batch.tracksProgress, selection.batch.source.profile == profile, !selection.preview.events.isEmpty,
              selection.review.isEmpty || confirmOverlap else { throw FilmError.invalid }
        return try ingest(selection.preview.events, version: selection.version)
    }

    public func previewTraktHistory(_ data: Data, profile: UUID, connection: UUID) throws -> TraktImportPreview {
        let (movies, episodes) = try providerTargets(profile: profile)
        return try TraktHistorySync.preview(data,source:Source(.trakt,connection:connection,profile:profile),movies:movies,episodes:episodes)
    }
    public func importTraktHistory(_ data: Data, profile: UUID, connection: UUID, expected: [WatchEvent]? = nil) throws -> [ImportResult] {
        let preview = try previewTraktHistory(data,profile:profile,connection:connection)
        if let expected, expected != preview.events { throw FilmError.conflict }
        return try ingest(preview.events)
    }
}

extension FilmStore {
    public func previewServerSnapshots(_ data: Data, source: Source, capturedAt: Date) throws -> ServerSnapshotReader.Preview {
        let (movies, episodes) = try providerTargets(profile: source.profile)
        return try ServerSnapshotReader.decode(data, source: source, movies: movies, episodes: episodes, capturedAt: capturedAt)
    }

    public func serverSnapshots(profile: UUID) throws -> [StateSnapshot] {
        var result: [StateSnapshot] = []
        try statement("SELECT payload FROM source_snapshots") { stmt in
            while true {
                let rc = sqlite3_step(stmt)
                if rc == SQLITE_DONE { break }
                guard rc == SQLITE_ROW else { throw FilmError.storage("snapshot read") }
                let row = try JSONDecoder().decode(StateSnapshot.self, from: payload(stmt))
                if row.source.profile == profile { result.append(row) }
            }
        }
        return result.sorted { $0.capturedAt > $1.capturedAt }
    }

    public func saveServerSnapshots(_ data: Data, source: Source, capturedAt: Date, expected: [StateSnapshot]? = nil) throws -> ServerSnapshotReader.Preview {
        try commitSnapshots(source: source, expected: expected) {
            try previewServerSnapshots(data, source: source, capturedAt: capturedAt)
        }
    }

    public func previewServerSnapshots(_ batch: ServerSnapshotReader.Batch) throws -> ServerSnapshotReader.Preview {
        let targets = try providerTargets(profile: batch.source.profile)
        return try batch.preview(movies: targets.movies, episodes: targets.episodes)
    }

    public func saveServerSnapshots(_ batch: ServerSnapshotReader.Batch, expected: [StateSnapshot]) throws -> ServerSnapshotReader.Preview {
        try commitSnapshots(source: batch.source, expected: expected) { try previewServerSnapshots(batch) }
    }

    private func commitSnapshots(source: Source, expected: [StateSnapshot]?,
                                 resolve: () throws -> ServerSnapshotReader.Preview) throws -> ServerSnapshotReader.Preview {
        try Self.exec(db,"BEGIN IMMEDIATE;")
        do {
            let preview = try resolve()
            if let expected, expected != preview.snapshots { throw FilmError.conflict }
            let key = String(decoding:try encoder.encode(source),as:UTF8.self)
            for snapshot in preview.snapshots {
                var previous: StateSnapshot?
                try statement("SELECT payload FROM source_snapshots WHERE source=? AND item=?") { stmt in
                    try bind(stmt,1,key); try bind(stmt,2,snapshot.externalItemID)
                    let rc = sqlite3_step(stmt)
                    if rc == SQLITE_ROW { previous = try JSONDecoder().decode(StateSnapshot.self,from:payload(stmt)) }
                    else if rc != SQLITE_DONE { throw FilmError.storage("snapshot read") }
                }
                if let previous {
                    guard previous.target == snapshot.target else { throw FilmError.conflict }
                    if previous.capturedAt > snapshot.capturedAt { continue }
                    if previous.capturedAt == snapshot.capturedAt && previous != snapshot { throw FilmError.conflict }
                }
                let bytes = try encoder.encode(snapshot)
                try statement("INSERT INTO source_snapshots VALUES(?,?,?) ON CONFLICT(source,item) DO UPDATE SET payload=excluded.payload") { stmt in
                    try bind(stmt,1,key); try bind(stmt,2,snapshot.externalItemID); try bind(stmt,3,bytes)
                    guard sqlite3_step(stmt) == SQLITE_DONE else { throw FilmError.storage("snapshot write") }
                }
            }
            try Self.exec(db,"COMMIT;"); return preview
        } catch { try? Self.exec(db,"ROLLBACK;"); throw error }
    }
    public func serverSnapshots(source: Source) throws -> [StateSnapshot] {
        var rows: [StateSnapshot] = []
        let key = String(decoding:try encoder.encode(source),as:UTF8.self)
        try statement("SELECT payload FROM source_snapshots WHERE source=?") { stmt in
            try bind(stmt,1,key)
            while true {
                let rc = sqlite3_step(stmt); if rc == SQLITE_DONE { break }
                guard rc == SQLITE_ROW else { throw FilmError.storage("snapshot read") }
                let row = try JSONDecoder().decode(StateSnapshot.self,from:payload(stmt))
                guard row.source == source else { throw FilmError.invalid }; rows.append(row)
            }
        }
        return rows
    }
}

extension FilmStore {
    public func hasArchiveData() throws -> Bool {
        for table in ["library", "events", "conflicts", "season_catalog", "personal_archive", "source_snapshots"] {
            var found = false
            try statement("SELECT 1 FROM \(table) LIMIT 1") { stmt in
                let result = sqlite3_step(stmt)
                guard result == SQLITE_DONE || result == SQLITE_ROW else { throw FilmError.storage("check archive") }
                found = result == SQLITE_ROW
            }
            if found { return true }
        }
        return false
    }

    /// Re-check every table under a writer lock. A concurrent insert, stale
    /// preview or failed row must leave every existing profile untouched.
    public func restoreIntoEmptyArchive(_ plan: FilmRestorePlan, profile: UUID) throws {
        try restoreIntoEmptyArchive(plan, profile: profile, limit: FilmBackupInspector.maximumBytes)
    }

    func restoreIntoEmptyArchive(_ plan: FilmRestorePlan, profile: UUID, limit: Int) throws {
        try Task.checkCancellation()
        guard plan.profile == profile else { throw FilmError.invalid }
        let attached = FileManager.default.fileExists(atPath: cloudURL.path)
        if attached { try attachCloud(create: false) }
        defer { if attached { try? Self.exec(db, "DETACH DATABASE filmcloud") } }
        try Self.exec(db, "BEGIN IMMEDIATE")
        do {
            guard try !hasArchiveData() else { throw FilmError.conflict }
            // Empty archives can already have an active pairing. Require explicit
            // unpairing before importing another user's archive into this inode.
            if attached {
                guard try readCloud()?.peer == nil else { throw FilmError.conflict }
            } else if FileManager.default.fileExists(atPath: cloudURL.path) { throw FilmError.conflict }
            try insertValidatedRows(profile: profile, works: plan.works, seasons: plan.seasons,
                                    events: plan.events, conflicts: plan.conflicts,
                                    snapshots: plan.snapshots, personal: plan.personal, merging: false)
            try checkRestorableSize(limit: limit)
            try Task.checkCancellation()
            // An empty scan or explicitly skipped page can have a bookmark
            // even when all six archive tables are empty. Invalidate it under
            // this same writer lock before making the restored rows visible.
            var local = try traktProgress(profile: profile).file
            if !local.entries.isEmpty {
                local.entries = []
                try writeProgress(local)
            }
            try Self.exec(db, "COMMIT")
        } catch {
            try? Self.exec(db, "ROLLBACK")
            throw error
        }
    }
}

extension FilmStore {
    private func insertValidatedRows(profile: UUID, works: [LibraryEntry], seasons: [StoredSeason],
                                     events: [WatchEvent], conflicts: [WatchEvent], snapshots: [StateSnapshot],
                                     personal: PersonalArchive?, merging: Bool) throws {
        func insert<T: Encodable>(_ sql: String, _ keys: [String], _ row: T) throws {
            try Task.checkCancellation()
            try statement(sql) { stmt in
                for (index, key) in keys.enumerated() { try bind(stmt, Int32(index + 1), key) }
                try bind(stmt, Int32(keys.count + 1), encoder.encode(row))
                guard sqlite3_step(stmt) == SQLITE_DONE else { throw FilmError.storage("restore") }
            }
        }
        func source(_ value: Source) throws -> String {
            String(decoding: try encoder.encode(value), as: UTF8.self)
        }
        for work in works {
            try insert("INSERT INTO library VALUES(?,?,?)", [profile.uuidString, work.item.id], work)
        }
        for season in seasons {
            try insert("INSERT INTO season_catalog VALUES(?,?,?,?)",
                       [profile.uuidString, season.work.uuidString, String(season.number)], season)
        }
        for event in events {
            try insert("INSERT INTO events VALUES(?,?,?)", [source(event.source), event.externalID], event)
        }
        for event in conflicts {
            try insert("INSERT INTO conflicts VALUES(?,?,?)", [source(event.source), event.externalID], event)
        }
        for snapshot in snapshots {
            try insert("INSERT INTO source_snapshots VALUES(?,?,?)",
                       [source(snapshot.source), snapshot.externalItemID], snapshot)
        }
        if let personal {
            // A merge starts with the exact local aggregate, adds missing keys
            // only and checks the database revision before this statement.
            let suffix = merging ? " ON CONFLICT(profile) DO UPDATE SET payload=excluded.payload" : ""
            try insert("INSERT INTO personal_archive VALUES(?,?)" + suffix, [profile.uuidString], personal)
        }
    }

    public func historyConflicts(profile: UUID) throws -> [WatchEvent] {
        var rows: [WatchEvent] = []
        try statement("SELECT payload FROM conflicts") { s in
            while true {
                let result = sqlite3_step(s)
                if result == SQLITE_DONE { break }
                guard result == SQLITE_ROW else { throw FilmError.storage("read conflicts") }
                let event = try JSONDecoder().decode(WatchEvent.self, from: payload(s))
                if event.source.profile == profile { rows.append(event) }
            }
        }
        return rows
    }

    private func scalar(_ sql: String) throws -> Int64 {
        var value: Int64 = 0
        try statement(sql) { s in
            guard sqlite3_step(s) == SQLITE_ROW else { throw FilmError.storage("read archive metadata") }
            value = sqlite3_column_int64(s, 0)
        }
        return value
    }

    // data_version is connection-relative and observes other writers.
    // total_changes() covers commits through this actor's own connection.
    private func storeVersion() throws -> StoreVersion {
        return try StoreVersion(connection: connectionID, local: scalar("SELECT total_changes()"),
                                external: scalar("PRAGMA data_version"))
    }

    public func previewMerge(_ plan: FilmRestorePlan, profile: UUID) throws -> FilmMergePreview {
        guard plan.profile == profile else { throw FilmError.invalid }
        try Self.exec(db, "BEGIN")
        do {
            let preview = try FilmMergePreview(incoming: plan, version: storeVersion(),
                                                library: library(profile: profile), catalog: allSeasons(profile: profile),
                                                history: events(profile: profile), pending: historyConflicts(profile: profile),
                                                states: serverSnapshots(profile: profile), archive: personalArchive(profile: profile))
            try Self.exec(db, "COMMIT")
            return preview
        } catch {
            try? Self.exec(db, "ROLLBACK")
            throw error
        }
    }

    private func checkRestorableSize(limit: Int) throws {
        let pages = try scalar("PRAGMA main.page_count")
        let size = try scalar("PRAGMA main.page_size")
        guard FilmBackupInspector.fits(pageCount: pages, pageSize: size, limit: limit) else {
            throw FilmArchiveCapacity.exceeded
        }
    }

    public func commitMerge(_ preview: FilmMergePreview, profile: UUID) throws {
        try commitMerge(preview, profile: profile, limit: FilmBackupInspector.maximumBytes)
    }

    func commitMerge(_ preview: FilmMergePreview, profile: UUID, limit: Int) throws {
        try Task.checkCancellation()
        guard preview.profile == profile, preview.hasChanges else { throw FilmError.invalid }
        try Self.exec(db, "BEGIN IMMEDIATE")
        do {
            guard try storeVersion() == preview.version else { throw FilmError.conflict }
            try insertValidatedRows(profile: profile, works: preview.works, seasons: preview.seasons,
                                    events: preview.events, conflicts: preview.conflicts,
                                    snapshots: preview.snapshots, personal: preview.personal, merging: true)
            try checkRestorableSize(limit: limit)
            try Task.checkCancellation()
            try Self.exec(db, "COMMIT")
        } catch {
            try? Self.exec(db, "ROLLBACK")
            throw error
        }
    }
}

extension FilmStore {
    /// Explicit, reversible choice of the counted version. Both complete
    /// payloads stay in SQLite. Never manufacture a second watch event.
    public func preferConflict(_ candidate: WatchEvent, over current: WatchEvent, profile: UUID) throws {
        guard candidate.source.profile == profile, candidate.source == current.source,
              candidate.externalID == current.externalID, candidate != current else { throw FilmError.invalid }
        let key = String(decoding: try encoder.encode(current.source), as: UTF8.self)
        let external = current.externalID
        try Self.exec(db, "BEGIN IMMEDIATE")
        do {
            let entries = try library(profile: profile)
            for event in [current, candidate] {
                _ = try WatchEvent(source: event.source, externalID: external, target: event.target,
                                   watchedAt: event.watchedAt, observedSeconds: event.observedSeconds, diary: event.diary)
                guard let entry = entries.first(where: { $0.id == event.target.work }) else { throw FilmError.invalid }
                if let episode = event.target.episode {
                    guard !entry.item.isFilm, try seasons(work: entry.id, profile: profile).contains(where: {
                        $0.episodes.contains { $0.id == episode }
                    }) else { throw FilmError.invalid }
                } else if !entry.item.isFilm { throw FilmError.invalid }
            }
            func originalBytes(_ query: String, _ expected: WatchEvent) throws -> Data {
                var result: Data?
                try statement(query) { stmt in
                    try bind(stmt, 1, key)
                    try bind(stmt, 2, external)
                    while true {
                        let code = sqlite3_step(stmt)
                        if code == SQLITE_DONE { break }
                        guard code == SQLITE_ROW else { throw FilmError.storage("read conflict") }
                        let bytes = try payload(stmt)
                        guard try JSONDecoder().decode(WatchEvent.self, from: bytes) == expected else { continue }
                        guard result == nil else { throw FilmError.conflict }
                        result = bytes
                    }
                }
                guard let result else { throw FilmError.conflict }
                return result
            }
            let previous = try originalBytes("SELECT payload FROM events WHERE source=? AND external_id=?", current)
            let chosen = try originalBytes("SELECT payload FROM conflicts WHERE source=? AND external_id=?", candidate)
            func replace(_ query: String, _ from: Data, _ to: Data) throws {
                try statement(query) { stmt in
                    try bind(stmt, 1, to)
                    try bind(stmt, 2, key)
                    try bind(stmt, 3, external)
                    try bind(stmt, 4, from)
                    guard sqlite3_step(stmt) == SQLITE_DONE, sqlite3_changes(db) == 1 else {
                        throw FilmError.storage("choose history version")
                    }
                }
            }
            try replace("UPDATE events SET payload=? WHERE source=? AND external_id=? AND payload=?", previous, chosen)
            try replace("UPDATE conflicts SET payload=? WHERE source=? AND external_id=? AND payload=?", chosen, previous)
            try Self.exec(db, "COMMIT")
        } catch { try? Self.exec(db, "ROLLBACK"); throw error }
    }
}


extension FilmStore {
    private func progressURL(profile: UUID) -> URL {
        archiveURL.appendingPathExtension("trakt-\(profile.uuidString).json")
    }

    /// This sidecar never enters a FilmLog database snapshot. A replacement
    /// database at the same path must not silently inherit an old cursor.
    public func traktProgress(profile: UUID) throws -> TraktProgressBook {
        let files = FileManager.default
        let attributes = try files.attributesOfItem(atPath: archiveURL.path)
        guard let number = attributes[.systemFileNumber] as? NSNumber else { throw FilmError.invalid }
        let archive = number.uint64Value
        let url = progressURL(profile: profile)
        let attrs: [FileAttributeKey:Any]
        do { attrs = try files.attributesOfItem(atPath: url.path) }
        catch CocoaError.fileReadNoSuchFile {
            return TraktProgressBook(file: .init(profile: profile, archive: archive, entries: []))
        }
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              let size = attrs[.size] as? NSNumber, size.intValue <= 2_000_000 else { throw FilmError.invalid }
        let file = try JSONDecoder().decode(TraktProgressBook.File.self, from: Data(contentsOf: url))
        guard file.format == "FilmLog.Trakt.1", file.profile == profile, file.revision != nil,
              file.entries.count <= 64, Set(file.entries.map(\.id)).count == file.entries.count else {
            throw FilmError.invalid
        }
        for row in file.entries {
            guard row.source.profile == profile else { throw FilmError.invalid }
            try row.validate()
        }
        if file.archive != archive {
            // Return no previous locations. Keep the old generation as a
            // guard until the user explicitly confirms another scan.
            return TraktProgressBook(file: .init(profile: profile, archive: archive, revision: file.revision, entries: []))
        }
        return TraktProgressBook(file: file)
    }

    // Called only while the archive's BEGIN IMMEDIATE writer lock is held.
    private func writeProgress(_ next: TraktProgressBook.File) throws {
        var file = next
        guard file.entries.count <= 64 else { throw FilmError.invalid }
        file.revision = UUID()
        let data = try encoder.encode(file)
        guard data.count <= 2_000_000 else { throw FilmError.invalid }
        let path = progressURL(profile: file.profile)
        #if os(iOS)
        var url = path
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try url.setResourceValues(flags)
        #else
        try data.write(to: path, options: [.atomic])
        #endif
    }

    private func replaceProgress(_ expected: TraktProgressBook, source: Source, location: TraktProgress?,
                                 version: StoreVersion? = nil) throws {
        guard expected.file.profile == source.profile, source.provider == .trakt else { throw FilmError.invalid }
        // Serialize sidecar writers across FilmStore instances on this archive.
        try Self.exec(db, "BEGIN IMMEDIATE")
        do {
            if let version, try storeVersion().external != version.external { throw FilmError.conflict }
            guard try traktProgress(profile: source.profile) == expected else { throw FilmError.conflict }
            var file = expected.file
            file.entries.removeAll { $0.source == source }
            if let location {
                guard location.source == source else { throw FilmError.invalid }
                try location.validate()
                file.entries.append(location)
            }
            try writeProgress(file)
            try Self.exec(db, "COMMIT")
        } catch { try? Self.exec(db, "ROLLBACK"); throw error }
    }

    public func forgetTraktProgress(_ source: Source, expected: TraktProgressBook) throws {
        guard expected.entries.contains(where: { $0.source == source }) else { throw FilmError.invalid }
        try replaceProgress(expected, source: source, location: nil)
    }

    /// Main history commits first. Interruption before the second atomic
    /// write is safe: a retry replays the same provider IDs idempotently.
    public func commitTrackedTrakt(_ selection: TraktSelection, profile: UUID,
                                  confirmOverlap: Bool, allowSkipping: Bool) throws -> TraktCommit {
        guard let progress = selection.batch.progress, selection.batch.source.profile == profile,
              progress.location.source == selection.batch.source, selection.review.isEmpty || confirmOverlap,
              selection.preview.unmatched == 0 || allowSkipping else { throw FilmError.invalid }
        let location = progress.location
        let next = TraktProgress(source: location.source, checkedAt: location.checkedAt,
                                 skipped: location.skipped + selection.preview.unmatched, page: location.page,
                                 activity: location.activity, boundary: location.boundary, pagination: location.pagination)
        try next.validate()
        let results = try ingest(selection.preview.events, version: selection.version, progress: progress)
        do {
            try replaceProgress(progress.expected, source: next.source, location: next, version: selection.version)
            return TraktCommit(results: results, savedProgress: next)
        } catch {
            return TraktCommit(results: results, savedProgress: nil)
        }
    }
}


extension FilmStore {
    private func simklArchiveID() throws -> UInt64 {
        let attrs = try FileManager.default.attributesOfItem(atPath: archiveURL.path)
        guard let id = attrs[.systemFileNumber] as? NSNumber else { throw FilmError.invalid }
        return id.uint64Value
    }

    /// A keychain session may outlive an archive. A missing local witness
    /// requires a fresh, deliberate scan rather than skipping older works.
    public func checkSimklCursor(_ cursor: SimklCursor, account: Int64, profile: UUID) throws {
        guard cursor.account == account, cursor.profile == profile,
              try cursor.archive == simklArchiveID() else { throw FilmError.conflict }
        if let anchor = cursor.anchor {
            guard try library(profile: profile).contains(where: { $0.id == anchor }) else { throw FilmError.conflict }
        } else if try hasArchiveData() { throw FilmError.conflict }
    }

    public func previewSimkl(_ batch: SimklBatch, profile: UUID) throws -> SimklPreview {
        try Self.exec(db, "BEGIN")
        do {
            if let prior = batch.prior { try checkSimklCursor(prior, account: batch.account, profile: profile) }
            let version = try storeVersion()
            let current = try library(profile: profile)
            var byID = [String:LibraryEntry]()
            for entry in current {
                guard byID.updateValue(entry, forKey: entry.item.id) == nil else { throw FilmError.invalid }
            }
            let now = Date()
            var additions = [LibraryEntry](), changes = [LibraryEntry]()
            var originals = [UUID:LibraryStatus]()
            for row in batch.items {
                let item = try row.title.validated()
                if let existing = byID[item.id] {
                    if existing.status != row.status {
                        originals[existing.id] = existing.status
                        changes.append(LibraryEntry(id: existing.id, profile: profile, item: existing.item, status: row.status,
                                                    addedAt: existing.addedAt, updatedAt: now))
                    }
                } else {
                    additions.append(LibraryEntry(id: UUID(), profile: profile, item: item, status: row.status,
                                                  addedAt: now, updatedAt: now))
                }
            }
            try Self.exec(db, "COMMIT")
            return SimklPreview(originalStatuses: originals, batch: batch, additions: additions, changes: changes,
                                existing: batch.items.count - additions.count, version: version, profile: profile)
        } catch { try? Self.exec(db, "ROLLBACK"); throw error }
    }

    public func commitSimkl(_ preview: SimklPreview, profile: UUID, account: Int64,
                            selectedChanges: Set<UUID>, allowSkipping: Bool) throws -> SimklCursor {
        guard profile == preview.profile, account == preview.batch.account,
              preview.batch.skipped == 0 || allowSkipping,
              selectedChanges.isSubset(of: Set(preview.changes.map(\.id))) else { throw FilmError.invalid }
        try Self.exec(db, "BEGIN IMMEDIATE")
        do {
            try Task.checkCancellation()
            guard try storeVersion() == preview.version else { throw FilmError.conflict }
            try insertValidatedRows(profile: profile, works: preview.additions, seasons: [], events: [],
                                    conflicts: [], snapshots: [], personal: nil, merging: true)
            for row in preview.changes where selectedChanges.contains(row.id) {
                try statement("UPDATE library SET payload=? WHERE profile=? AND identity=?") { stmt in
                    try bind(stmt, 1, encoder.encode(row))
                    try bind(stmt, 2, profile.uuidString)
                    try bind(stmt, 3, row.item.id)
                    guard sqlite3_step(stmt) == SQLITE_DONE, sqlite3_changes(db) == 1 else { throw FilmError.conflict }
                }
            }
            // A split pull can be larger than a single service response.
            // Keep the resulting SQLite snapshot within the restore reader's
            // existing size limit. Check uncommitted pages under the write lock.
            if !preview.additions.isEmpty || !selectedChanges.isEmpty {
                guard try FilmBackupInspector.fits(pageCount: scalar("PRAGMA page_count"),
                                                    pageSize: scalar("PRAGMA page_size")) else {
                    throw SimklFailure.archiveTooLarge
                }
            }
            let anchor = try library(profile: profile).last?.id
            let archive = try simklArchiveID()
            try Task.checkCancellation()
            try Self.exec(db, "COMMIT")
            return SimklCursor(profile: profile, account: account, activity: preview.batch.position,
                               archive: archive, anchor: anchor)
        } catch { try? Self.exec(db, "ROLLBACK"); throw error }
    }
}

// MARK: - Two-device exchange
extension FilmStore {
    private var cloudURL: URL { archiveURL.appendingPathExtension("cloud.sqlite") }

    private func attachCloud(create: Bool) throws {
        var url = cloudURL
        if create && !FileManager.default.fileExists(atPath: url.path) {
            try Data().write(to: url, options: .withoutOverwriting)
        }
        let attrs = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              (attrs[.referenceCount] as? NSNumber)?.intValue == 1,
              (attrs[.systemFileNumber] as? NSNumber)?.uint64Value != (try simklArchiveID())
        else { throw FilmError.invalid }
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: url.path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        #endif
        try statement("ATTACH DATABASE ? AS filmcloud") { stmt in
            try bind(stmt, 1, url.path)
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw FilmError.storage("attach pairing") }
        }
        do {
            // The rollback journal coordinates both files. Never silently
            // switch WAL databases to a different journal configuration.
            for name in ["main", "filmcloud"] {
                try statement("PRAGMA \(name).journal_mode") { stmt in
                    guard sqlite3_step(stmt) == SQLITE_ROW, let text = sqlite3_column_text(stmt, 0),
                          ["persist", "truncate", "delete"].contains(String(cString: text))
                    else { throw FilmError.conflict }
                }
            }
            try Self.exec(db, "PRAGMA filmcloud.secure_delete=ON")
        } catch { try? Self.exec(db, "DETACH DATABASE filmcloud"); throw error }
    }

    private static let cloudPairing = "pairing(k INTEGER PRIMARY KEY CHECK(k=1),payload BLOB NOT NULL)"
    private static let cloudLedger = "baseline(identity TEXT PRIMARY KEY NOT NULL,payload BLOB NOT NULL) WITHOUT ROWID"

    private func cloudSchema() throws -> Int64 {
        let version = try scalar("PRAGMA filmcloud.user_version")
        guard version == 0 || version == 2, try scalar("PRAGMA filmcloud.application_id") == 0
        else { throw FilmError.invalid }
        var actual = Set<String>()
        try statement("SELECT sql FROM filmcloud.sqlite_master") { stmt in
            while true {
                let rc = sqlite3_step(stmt)
                if rc == SQLITE_DONE { break }
                guard rc == SQLITE_ROW, let sql = sqlite3_column_text(stmt, 0),
                      actual.insert(String(cString: sql)).inserted else { throw FilmError.invalid }
            }
        }
        if version == 0 && actual.isEmpty { return -1 }
        var expected: Set<String> = ["CREATE TABLE " + Self.cloudPairing]
        if version == 2 { expected.insert("CREATE TABLE " + Self.cloudLedger) }
        guard actual == expected else { throw FilmError.invalid }
        return version
    }

    private func readCloud() throws -> FilmCloudState? {
        let version = try cloudSchema()
        guard version != -1 else { return nil }
        var result: FilmCloudState?
        try statement("SELECT payload FROM filmcloud.pairing WHERE k=1") { stmt in
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE && version == 0 { return }
            guard rc == SQLITE_ROW, sqlite3_column_type(stmt, 0) == SQLITE_BLOB,
                  sqlite3_column_bytes(stmt, 0) <= 128_000_000 else { throw FilmError.invalid }
            let bytes = try payload(stmt)
            if version == 2 {
                let control = try JSONDecoder().decode(FilmCloudControl.self, from: bytes)
                guard control.state.agreed.isEmpty else { throw FilmError.invalid }
                result = control.state
            } else {
                var legacy = try JSONDecoder().decode(FilmCloudState.self, from: bytes)
                legacy.checkpoint = nil
                legacy.continuation = nil
                result = legacy
            }
        }
        if let state = result {
            guard (0..<Int.max).contains(state.sent), (0..<Int.max).contains(state.received),
                  state.peer != state.local, state.head?.count ?? 0 <= FilmCloudFrame.limit,
                  state.pending?.bytes.count ?? 0 <= FilmCloudFrame.limit,
                  (state.earlier?.count ?? 0) <= 9,
                  state.conflicts.allSatisfy({ $0.key == $0.value.key })
            else { throw FilmError.invalid }
        }
        return result
    }

    // Use the SQLite VFS handle. Reopening the same inode through FileHandle
    // and closing it could invalidate SQLite's POSIX locks.
    private func cloudStamp() -> FilmCloudStamp? {
        var file: UnsafeMutablePointer<sqlite3_file>?
        guard sqlite3_file_control(db, "main", SQLITE_FCNTL_FILE_POINTER, &file) == SQLITE_OK,
              let file, let read = file.pointee.pMethods?.pointee.xRead else { return nil }
        var header = Data(count: 100)
        let rc = header.withUnsafeMutableBytes { read(file, $0.baseAddress, 100, 0) }
        guard rc == SQLITE_OK, header.starts(with: "SQLite format 3\0".utf8),
              header[18] == 1, header[19] == 1, header[24..<28] == header[92..<96],
              let attrs = try? FileManager.default.attributesOfItem(atPath: archiveURL.path),
              let size = attrs[.size] as? NSNumber, let time = attrs[.modificationDate] as? Date
        else { return nil }
        return FilmCloudStamp(header: header, size: size.uint64Value, modified: time)
    }

    private func saveCloud(_ state: inout FilmCloudState, reset: Bool) throws {
        if reset { try Self.exec(db, "DELETE FROM filmcloud.baseline") }
        if !state.agreed.isEmpty {
            try statement("INSERT INTO filmcloud.baseline VALUES(?,?) ON CONFLICT(identity) DO UPDATE SET payload=excluded.payload") { stmt in
                for (key, row) in state.agreed {
                    try Task.checkCancellation()
                    guard key == row.key, sqlite3_reset(stmt) == SQLITE_OK else { throw FilmError.invalid }
                    try bind(stmt, 1, key)
                    try bind(stmt, 2, FilmCloudState.data(row))
                    guard sqlite3_step(stmt) == SQLITE_DONE else { throw FilmError.storage("cloud baseline") }
                }
            }
            state.agreed.removeAll()
        }
        // A versioned envelope makes older clients fail closed rather than
        // mistaking an indexed ledger for an empty acknowledgement map.
        let data = try FilmCloudState.data(FilmCloudControl(state: state))
        guard data.count <= 128_000_000 else { throw FilmError.invalid }
        try statement("INSERT INTO filmcloud.pairing VALUES(1,?) ON CONFLICT(k) DO UPDATE SET payload=excluded.payload") { stmt in
            try bind(stmt, 1, data)
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw FilmError.storage("write pairing") }
        }
        let pages = try scalar("PRAGMA filmcloud.page_count")
        let pageSize = try scalar("PRAGMA filmcloud.page_size")
        guard pageSize > 0, pages <= 192_000_000 / pageSize else { throw FilmError.invalid }
    }

    private func cloudTransaction<T>(create: Bool = false, save: Bool = true,
                                     authorize: @Sendable () throws -> Void = {},
                                     afterCommit: (UUID?) -> Void = { _ in },
                                     _ body: (inout FilmCloudState) throws -> T) throws -> T {
        try Task.checkCancellation()
        try authorize()
        try attachCloud(create: create)
        defer { try? Self.exec(db, "DETACH DATABASE filmcloud") }
        try Self.exec(db, "BEGIN IMMEDIATE")
        do {
            let archive = try simklArchiveID()
            let saved = try readCloud()
            guard create || saved != nil else { throw FilmError.conflict }
            var state = saved ?? FilmCloudState(archive: archive)
            guard state.archive == archive else { throw FilmError.conflict }
            let upgrade = try save && scalar("PRAGMA filmcloud.user_version") == 0
            if upgrade {
                try Self.exec(db, "CREATE TABLE IF NOT EXISTS filmcloud." + Self.cloudPairing)
                try Self.exec(db, "CREATE TABLE filmcloud." + Self.cloudLedger)
                try Self.exec(db, "PRAGMA filmcloud.user_version=2")
            }
            let priorChanges = sqlite3_total_changes(db)
            let result = try body(&state)
            let changed = save && (upgrade || state != saved)
            if changed {
                state.revision = UUID()
                try saveCloud(&state, reset: saved?.local != state.local)
            }
            guard try simklArchiveID() == archive else { throw FilmError.conflict }
            try Task.checkCancellation()
            try authorize()
            // An immediate transaction spans two rollback-journal databases.
            // Even an empty COMMIT can sync a super-journal. End verified
            // no-ops by releasing both locks without publishing anything.
            if !changed {
                guard priorChanges == sqlite3_total_changes(db) else { throw FilmError.invalid }
                try Self.exec(db, "ROLLBACK")
            } else {
                try Self.exec(db, "COMMIT")
                afterCommit(state.revision)
            }
            return result
        } catch { try? Self.exec(db, "ROLLBACK"); throw error }
    }

    private func manualEvent(_ stmt: OpaquePointer, decoder: JSONDecoder) throws -> WatchEvent {
        guard let id = sqlite3_column_text(stmt, 1) else { throw FilmError.invalid }
        let event = try decoder.decode(WatchEvent.self, from: payload(stmt))
        guard event.source == FilmCloudShelf.source, event.externalID == String(cString: id)
        else { throw FilmError.invalid }
        return event
    }

    private func cloudEntry(_ stmt: OpaquePointer, decoder: JSONDecoder) throws -> LibraryEntry {
        let entry = try decoder.decode(LibraryEntry.self, from: payload(stmt))
        guard let id = sqlite3_column_text(stmt, 1), entry.profile == FilmCloudShelf.profile,
              entry.item.id == String(cString: id), try entry.item.validated() == entry.item
        else { throw FilmError.invalid }
        return entry
    }

    /// An inbound page only needs its referenced works and the matching
    /// manual history keys. Notes and lists require the whole local aggregate.
    private func cloudShelf(targeting records: [FilmCloudRow]? = nil,
                            includeEvents: Bool = true) throws -> FilmCloudShelf {
        let profile = FilmCloudShelf.profile
        var workKeys = Set<String>(), eventKeys = Set<String>()
        var personal = records == nil
        var episode = records == nil
        for row in records ?? [] {
            switch row {
            case let .work(item, _): workKeys.insert(item.id)
            case let .episode(work, _, _, _, _, _): workKeys.insert(work); episode = true
            case let .watch(id, work, remote, _, _, _):
                workKeys.insert(work)
                eventKeys.insert(id.uuidString)
                if remote != nil { episode = true }
            case .note, .collection: personal = true
            }
        }
        let decoder = JSONDecoder()
        var manual = [WatchEvent]()
        let source = String(decoding: try encoder.encode(FilmCloudShelf.source), as: UTF8.self)
        func placeholders(_ count: Int) -> String { Array(repeating: "?", count: count).joined(separator: ",") }
        if includeEvents && (records == nil || !eventKeys.isEmpty) {
            let ids = eventKeys.count <= 256 ? Array(eventKeys) : []
            let suffix = ids.isEmpty ? "" : " AND external_id IN (\(placeholders(ids.count)))"
            try statement("SELECT payload,external_id FROM events WHERE source=?" + suffix) { stmt in
                try bind(stmt, 1, source)
                for (i, id) in ids.enumerated() { try bind(stmt, Int32(i + 2), id) }
                while true {
                    try Task.checkCancellation()
                    let rc = sqlite3_step(stmt)
                    if rc == SQLITE_DONE { break }
                    guard rc == SQLITE_ROW else { throw FilmError.invalid }
                    let event = try manualEvent(stmt, decoder: decoder)
                    if event.target.episode != nil { episode = true }
                    manual.append(event)
                }
            }
        }
        var entries: [LibraryEntry] = []
        var scoped = !personal && !workKeys.isEmpty && workKeys.count <= 256
        if scoped {
            let ids = Array(workKeys)
            try statement("SELECT payload,identity FROM library WHERE profile=? AND identity IN (\(placeholders(ids.count)))") { stmt in
                try bind(stmt, 1, profile.uuidString)
                for (i, id) in ids.enumerated() { try bind(stmt, Int32(i + 2), id) }
                while true {
                    try Task.checkCancellation()
                    let rc = sqlite3_step(stmt)
                    if rc == SQLITE_DONE { break }
                    guard rc == SQLITE_ROW else { throw FilmError.invalid }
                    entries.append(try cloudEntry(stmt, decoder: decoder))
                }
            }
            // A local event with the same UUID may target a different work.
            // Keep that version available for review instead of guessing.
            let found = Set(entries.map(\.id))
            if manual.contains(where: { !found.contains($0.target.work) }) { scoped = false }
        }
        if !scoped { entries = try unsortedLibrary(profile: profile) }
        var seasons: [StoredSeason] = []
        if episode {
            if scoped {
                for entry in entries {
                    try Task.checkCancellation()
                    seasons += try self.seasons(work: entry.id, profile: profile)
                }
            } else { seasons = try allSeasons(profile: profile) }
        }
        return try FilmCloudShelf(works: entries, seasons: seasons,
                                  personal: personal ? personalArchive(profile: profile) : PersonalArchive(),
                                  events: manual)
    }

    /// Iterate in the same byte order as FilmCloudRow.key. The two largest
    /// tables use indexed range seeks. Do not accumulate or sort all watches.
    private func scanCloud(after: String?, emit: (FilmCloudRow) throws -> Bool) throws {
        let low = after ?? ""
        let profile = FilmCloudShelf.profile
        let decoder = JSONDecoder()
        var stop = false
        if low < "1:" {
            let bound = low.hasPrefix("0:") ? String(low.dropFirst(2)) : ""
            try statement("SELECT payload,identity FROM library WHERE profile=? AND identity>? ORDER BY identity") { stmt in
                try bind(stmt, 1, profile.uuidString)
                try bind(stmt, 2, bound)
                while true {
                    try Task.checkCancellation()
                    let rc = sqlite3_step(stmt)
                    if rc == SQLITE_DONE { break }
                    guard rc == SQLITE_ROW else { throw FilmError.invalid }
                    let entry = try cloudEntry(stmt, decoder: decoder)
                    if try !emit(.work(entry.item, entry.status)) { stop = true; break }
                }
            }
            if stop { return }
        }
        let source = String(decoding: try encoder.encode(FilmCloudShelf.source), as: UTF8.self)
        var related = false
        try statement("""
            SELECT EXISTS(SELECT 1 FROM personal_archive WHERE profile=?)
                OR EXISTS(SELECT 1 FROM season_catalog WHERE profile=?)
                OR EXISTS(SELECT 1 FROM events WHERE source=?)
            """) { stmt in
            try bind(stmt, 1, profile.uuidString)
            try bind(stmt, 2, profile.uuidString)
            try bind(stmt, 3, source)
            guard sqlite3_step(stmt) == SQLITE_ROW else { throw FilmError.invalid }
            related = sqlite3_column_int(stmt, 0) != 0
        }
        guard related else { return }
        let shelf = try cloudShelf(includeEvents: false)
        let keys = shelf.rows.keys.filter { $0 > low && $0 >= "1:" }.sorted()
        for key in keys where key < "3:" {
            if let row = shelf.rows[key], try !emit(row) { return }
        }
        if low < "4:" {
            let bound = low.hasPrefix("3:") ? String(low.dropFirst(2)) : ""
            try statement("SELECT payload,external_id FROM events WHERE source=? AND external_id>? ORDER BY external_id") { stmt in
                try bind(stmt, 1, source)
                try bind(stmt, 2, bound)
                while true {
                    try Task.checkCancellation()
                    let rc = sqlite3_step(stmt)
                    if rc == SQLITE_DONE { break }
                    guard rc == SQLITE_ROW else { throw FilmError.invalid }
                    let event = try manualEvent(stmt, decoder: decoder)
                    if try !emit(shelf.portable(event)) { stop = true; break }
                }
            }
            if stop { return }
        }
        for key in keys where key >= "4:" {
            if let row = shelf.rows[key], try !emit(row) { return }
        }
    }

    private func writeCloudShelf(_ shelf: FilmCloudShelf) throws {
        guard shelf.changed else { return }
        let profile = FilmCloudShelf.profile
        func upsert<T: Encodable>(_ table: String, _ index: String, _ first: String, _ second: String, _ value: T) throws {
            try statement("INSERT INTO \(table) VALUES(?,?,?) ON CONFLICT(\(index)) DO UPDATE SET payload=excluded.payload") { stmt in
                try bind(stmt, 1, first)
                try bind(stmt, 2, second)
                try bind(stmt, 3, encoder.encode(value))
                guard sqlite3_step(stmt) == SQLITE_DONE else { throw FilmError.storage("cloud row") }
            }
        }
        for row in shelf.dirtyWorks {
            try upsert("library", "profile,identity", profile.uuidString, row.item.id, row)
        }
        for season in shelf.dirtySeasons.values {
            try RemoteSeason(id: season.remoteID, number: season.number, title: season.title,
                             episodes: season.activeEpisodes.map(\.remote)).validate()
            try writeSeason(season)
        }
        for event in shelf.dirtyEvents {
            let source = String(decoding: try encoder.encode(event.source), as: UTF8.self)
            try upsert("events", "source,external_id", source, event.externalID, event)
        }
        if shelf.dirtyPersonal {
            var personal = shelf.personal
            try personal.validate(works: Set(shelf.works.values.map(\.id)))
            personal.revision = UUID()
            try insertValidatedRows(profile: profile, works: [], seasons: [], events: [], conflicts: [],
                                    snapshots: [], personal: personal, merging: true)
        }
        guard try FilmBackupInspector.fits(pageCount: scalar("PRAGMA main.page_count"),
                                          pageSize: scalar("PRAGMA main.page_size")) else { throw FilmError.invalid }
    }

    package func prepareCloud() throws -> String {
        try cloudTransaction(create: true) { $0.local.uuidString }
    }

    package func pairCloud(peer: UUID, expected: UUID? = nil) throws {
        try cloudTransaction { state in
            guard state.peer == nil, state.local != peer,
                  expected == nil || expected == state.local else { throw FilmError.conflict }
            state.peer = peer
        }
    }

    package func unpairCloud(localID: UUID, expected: FilmCloudStatus? = nil) throws {
        try cloudTransaction { state in
            guard state.local == localID else { throw FilmError.conflict }
            if let expected {
                guard expected.local == localID, expected.peer == state.peer, expected.revision == state.revision,
                      expected.sent == state.sent, expected.received == state.received,
                      expected.waiting == (state.pending != nil),
                      expected.conflicts.count == state.conflicts.count,
                      expected.conflicts.allSatisfy({ state.conflicts[$0.id] == $0.remote })
                else { throw FilmError.conflict }
            }
            state = FilmCloudState(archive: state.archive)
        }
    }

    package func cloudBinding() throws -> Data {
        try cloudTransaction { state in
            state.nonce = UUID()
            return try state.binding()
        }
    }

    package func cloudValid(binding: Data, outgoing: Data? = nil) throws -> Bool {
        try cloudTransaction(save: false) { state in
            guard try state.binding() == binding else { return false }
            guard let outgoing else { return true }
            guard let pending = state.pending, pending.nonce == state.nonce, pending.bytes == outgoing,
                  !pending.observed else { return false }
            _ = try state.verifiedPending(pending)
            return true
        }
    }

    private func hasCloudFile() throws -> Bool {
        guard FileManager.default.fileExists(atPath: cloudURL.path) else { return false }
        let attrs = try FileManager.default.attributesOfItem(atPath: cloudURL.path)
        guard attrs[.type] as? FileAttributeType == .typeRegular, let size = attrs[.size] as? NSNumber else {
            throw FilmError.invalid
        }
        return size.uint64Value > 0
    }

    package func pairedForCloud() throws -> Bool {
        guard try hasCloudFile() else { return false }
        return try cloudTransaction(save: false) { $0.peer != nil }
    }

    package func cloudConflictCount() throws -> Int {
        guard try hasCloudFile() else { return 0 }
        return try cloudTransaction(save: false) { state in
            state.peer == nil ? 0 : state.conflicts.count
        }
    }

    package func cloudStatus() throws -> FilmCloudStatus? {
        guard try hasCloudFile() else { return nil }
        return try cloudTransaction(save: false) { state in
            let needed = Array(state.conflicts.values) + [state.previous].compactMap { $0 } + (state.earlier ?? [])
            let shelf = needed.isEmpty ? nil : try cloudShelf(targeting: needed)
            let rows = shelf?.rows ?? [:]
            let titles = shelf?.works.mapValues { $0.item.title } ?? [:]
            let history = [state.previous].compactMap { $0 } + (state.earlier ?? [])
            let alternate = history.compactMap { row -> FilmCloudConflict? in
                guard let current = rows[row.key], current != row, state.conflicts[row.key] == nil else { return nil }
                return FilmCloudConflict(id: row.key, localID: state.local, revision: state.revision, local: current, remote: row, previous: true)
            }
            let conflicts = state.conflicts.values.sorted { $0.key < $1.key }.map {
                FilmCloudConflict(id: $0.key, localID: state.local, revision: state.revision, local: rows[$0.key], remote: $0)
            }
            return FilmCloudStatus(local: state.local, peer: state.peer, conflicts: conflicts,
                                   previous: alternate.first, earlier: Array(alternate.dropFirst()), revision: state.revision,
                                   observed: state.pending?.observed == true,
                                   more: state.continuation != nil,
                                   requiresOriginalDirectory: state.pending.map { $0.nonce != state.nonce } ?? false,
                                   titles: titles, sent: state.sent,
                                   received: state.received, waiting: state.pending != nil,
                                   pendingBytes: state.pending?.bytes.count ?? 0,
                                   recoveryCount: history.count,
                                   recoveryBytes: try history.reduce(0) { try $0 + FilmCloudState.data($1).count })
        }
    }

    private func planCloudChoice(_ conflict: FilmCloudConflict, acceptRemote: Bool,
                                 state: inout FilmCloudState) throws -> (FilmCloudDecision, FilmCloudShelf) {
        guard state.local == conflict.localID, state.revision == conflict.revision,
              conflict.id == conflict.remote.key else { throw FilmError.conflict }
        var shelf = try cloudShelf(targeting: [conflict.remote])
        guard shelf.rows[conflict.id] == conflict.local else { throw FilmError.conflict }
        if conflict.previous {
            guard acceptRemote, state.previous == conflict.remote || state.earlier?.contains(conflict.remote) == true,
                  state.conflicts[conflict.id] == nil else { throw FilmError.conflict }
        } else {
            guard state.conflicts[conflict.id] == conflict.remote else { throw FilmError.conflict }
        }
        let identical = conflict.local == conflict.remote
        var siblings = 0
        if acceptRemote && !identical {
            try shelf.apply(conflict.remote)
            if shelf.changedSiblingMetadata, let season = shelf.dirtySeasons.values.first {
                siblings = max(0, season.episodes.count - 1)
            }
            if shelf.dirtyPersonal {
                try shelf.personal.validate(works: Set(shelf.works.values.map(\.id)))
            }
        }
        let old = [state.previous].compactMap { $0 } + (state.earlier ?? [])
        if !identical { try state.remember(acceptRemote ? conflict.local : conflict.remote) }
        let kept = [state.previous].compactMap { $0 } + (state.earlier ?? [])
        let selected = acceptRemote ? conflict.remote : conflict.local
        let retired = old.filter { $0 != selected && !kept.contains($0) }
        state.checkpoint = nil
        state.continuation = nil
        state.conflicts[conflict.id] = nil
        return (FilmCloudDecision(item: conflict, acceptRemote: acceptRemote,
                                  retired: retired, siblingCount: siblings), shelf)
    }

    package func reviewCloud(_ conflict: FilmCloudConflict, acceptRemote: Bool) throws -> FilmCloudDecision {
        try cloudTransaction(save: false) { state in
            var preview = state
            return try planCloudChoice(conflict, acceptRemote: acceptRemote, state: &preview).0
        }
    }

    package func resolveCloud(_ decision: FilmCloudDecision) throws {
        try cloudTransaction { state in
            let (current, shelf) = try planCloudChoice(decision.item, acceptRemote: decision.acceptRemote,
                                                       state: &state)
            guard current == decision else { throw FilmError.conflict }
            if current.acceptRemote && shelf.changed { try writeCloudShelf(shelf) }
        }
    }

    /// A committed inbound write changes the main file header. Recheck the
    /// same connection's data_version under a new read lock before retaining
    /// the new stamp. A race, interruption or failed read simply loses a hint.
    private func witnessCloudWrite(revision: UUID, priorVersion: Int64) {
        guard !Task.isCancelled, sqlite3_exec(db, "BEGIN", nil, nil, nil) == SQLITE_OK else { return }
        defer { try? Self.exec(db, "ROLLBACK") }
        guard (try? scalar("SELECT count(*) FROM main.sqlite_master")) != nil,
              (try? scalar("PRAGMA main.data_version")) == priorVersion,
              let stamp = cloudStamp() else { return }
        FilmCloudWitness.shared.record(revision, stamp: stamp)
    }

    package func cloudStep(binding: Data, incoming: Data?,
                           authorize: @Sendable () throws -> Void) throws -> (Data?, Bool, Bool) {
        var priorVersion: Int64?
        return try cloudTransaction(authorize: authorize, afterCommit: { revision in
            if let priorVersion, let revision { witnessCloudWrite(revision: revision, priorVersion: priorVersion) }
        }) { state in
            guard try state.binding() == binding else { throw FilmError.conflict }
            // Keep the same grant, archive, schema and cancellation checks as
            // a write. No SQL needs preparing for an already observed upload.
            if let waiting = state.pending, waiting.observed, let incoming, incoming == waiting.bytes {
                return (nil, false, false)
            }
            let stamp = cloudStamp()
            if state.pending == nil, state.continuation == nil, let stamp,
               state.checkpoint == stamp, let incoming, incoming == state.head {
                return (nil, false, false)
            }
            let previous = state
            let version = try scalar("PRAGMA main.data_version")
            let covered = FilmCloudWitness.shared.contains(state.revision, stamp: stamp)
            var output: Data?
            var changed = false
            try statement("SELECT payload FROM filmcloud.baseline WHERE identity=?") { stmt in
                let decoder = JSONDecoder()
                let (packet, witness) = try state.step(incoming: incoming, stamp: stamp, verifiedAfterCommit: covered,
                    load: { try cloudShelf(targeting: $0) },
                    persist: { try writeCloudShelf($0); changed = true },
                    scan: scanCloud) { key in
                    guard sqlite3_reset(stmt) == SQLITE_OK else { throw FilmError.invalid }
                    try bind(stmt, 1, key)
                    let rc = sqlite3_step(stmt)
                    if rc == SQLITE_DONE { return nil }
                    guard rc == SQLITE_ROW, sqlite3_column_bytes(stmt, 0) <= FilmCloudFrame.limit else {
                        throw FilmError.invalid
                    }
                    let row = try decoder.decode(FilmCloudRow.self, from: payload(stmt))
                    guard row.key == key else { throw FilmError.invalid }
                    return row
                }
                output = packet
                if witness { priorVersion = version }
            }
            return (output, changed, state != previous)
        }
    }
}
