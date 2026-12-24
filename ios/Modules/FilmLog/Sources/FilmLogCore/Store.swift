import Foundation
import CSQLite

public enum ImportResult: Equatable { case inserted, repeated, conflict }
// Actor keeps a single SQLite connection and serializes transactions.
public actor FilmStore {
    private let db: OpaquePointer
    private let encoder: JSONEncoder = { let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]; return e }()
    public init(url: URL) throws {
        var handle: OpaquePointer?
        guard sqlite3_open_v2(url.path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK, let h = handle else { if let handle { sqlite3_close(handle) }; throw FilmError.storage("open") }
        do {
            try Self.exec(h, "PRAGMA foreign_keys=ON; PRAGMA busy_timeout=5000;")
            var s: OpaquePointer?
            guard sqlite3_prepare_v2(h, "PRAGMA user_version", -1, &s, nil) == SQLITE_OK else { throw FilmError.storage("version") }
            let rc = sqlite3_step(s); let v = sqlite3_column_int(s, 0); sqlite3_finalize(s)
            guard rc == SQLITE_ROW, (0...2).contains(v) else { throw FilmError.storage("unsupported schema") }
            if v == 0 { try Self.exec(h, "BEGIN IMMEDIATE; CREATE TABLE events (source TEXT NOT NULL, external_id TEXT NOT NULL, payload BLOB NOT NULL, PRIMARY KEY(source,external_id)); CREATE TABLE conflicts (source TEXT NOT NULL, external_id TEXT NOT NULL, payload BLOB NOT NULL, PRIMARY KEY(source,external_id,payload)); PRAGMA user_version=1; COMMIT;") }
            if v < 2 { try Self.exec(h, "BEGIN IMMEDIATE; CREATE TABLE library (profile TEXT NOT NULL, identity TEXT NOT NULL, payload BLOB NOT NULL, PRIMARY KEY(profile,identity)); PRAGMA user_version=2; COMMIT;") }
        } catch { sqlite3_close(h); throw error }
        db = h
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
        try Self.exec(db,"BEGIN IMMEDIATE;")
        do {
            var results: [ImportResult] = []
            for event in events {
                // Codable synthesis bypasses initializer validation; revalidate at trust boundary.
                _ = try WatchEvent(source:event.source,externalID:event.externalID,target:event.target,watchedAt:event.watchedAt,observedSeconds:event.observedSeconds)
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
        var rows: [LibraryEntry] = []
        try statement("SELECT payload FROM library WHERE profile=?") { s in
            try bind(s,1,profile.uuidString)
            while true {
                let rc = sqlite3_step(s); if rc == SQLITE_DONE { break }; guard rc == SQLITE_ROW else { throw FilmError.storage("read library") }
                let row = try JSONDecoder().decode(LibraryEntry.self,from:payload(s)); guard row.profile == profile else { throw FilmError.invalid }; rows.append(row)
            }
        }
        return rows.sorted { ($0.updatedAt, $0.id.uuidString) > ($1.updatedAt, $1.id.uuidString) }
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
    public func recordMovieWatch(entryID: UUID, profile: UUID, watchedAt: Date, eventID: UUID = UUID()) throws {
        guard watchedAt.timeIntervalSince1970.isFinite, watchedAt <= Date(), let entry = try library(profile:profile).first(where: { $0.id == entryID }), entry.item.isFilm else { throw FilmError.invalid }
        let source = Source(.manual,connection:profile,profile:profile)
        let result = try ingest([WatchEvent(source:source,externalID:eventID.uuidString,target:Target(work:entry.id),watchedAt:watchedAt,observedSeconds:nil)])
        guard result == [.inserted] || result == [.repeated] else { throw FilmError.conflict }
    }
    public func backup(to url: URL) throws {
        // Destination must be new; reserve atomically. Never overwrite a prior backup.
        try Data().write(to:url,options:.withoutOverwriting)
        var dest: OpaquePointer?; var success = false
        defer { if let dest { sqlite3_close(dest) }; if !success { try? FileManager.default.removeItem(at:url) } }
        guard sqlite3_open_v2(url.path,&dest,SQLITE_OPEN_READWRITE,nil) == SQLITE_OK, let dest, let b = sqlite3_backup_init(dest,"main",db,"main") else { throw FilmError.storage("backup init") }
        let rc = sqlite3_backup_step(b,-1), end = sqlite3_backup_finish(b)
        guard rc == SQLITE_DONE, end == SQLITE_OK else { throw FilmError.storage("backup") }; success = true
    }
}
