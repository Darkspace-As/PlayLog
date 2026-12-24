import Foundation
import BookLogSQLite

// This is BookLog's synthetic exchange format, NOT a Reeden schema.
public struct DailySnapshot: Codable, Equatable, Sendable {
    public let account: String
    public let bookID: String
    public let title: String
    public let day: String
    public let timeZone: String
    public let seconds: Int
    public let revision: Int
    public init(account: String, bookID: String, title: String, day: String, timeZone: String, seconds: Int, revision: Int) {
        self.account = account; self.bookID = bookID; self.title = title; self.day = day; self.timeZone = timeZone; self.seconds = seconds; self.revision = revision
    }
}
public struct SnapshotBatch: Codable, Sendable {
    public let format: String
    public let records: [DailySnapshot]
    public init(records: [DailySnapshot]) { format = "booklog.synthetic.v1"; self.records = records }
}
public enum ImportOutcome: String, Sendable { case inserted, updated, duplicate, stale, conflict }
public enum StoreError: Error { case database(String), invalidRecord, unsupportedFormat }
public actor ReadingStore {
    private let db: OpaquePointer
    private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    public init(path: String) throws {
        var handle: OpaquePointer?
        let status = sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil)
        guard status == SQLITE_OK, let handle else { if let handle { sqlite3_close(handle) }; throw StoreError.database("open failed") }
        do {
            func exec(_ sql: String) throws { guard sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK else { throw StoreError.database(String(cString: sqlite3_errmsg(handle))) } }
            try exec("PRAGMA foreign_keys=ON; PRAGMA busy_timeout=3000; PRAGMA journal_mode=WAL;")
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(handle, "PRAGMA user_version", -1, &stmt, nil) == SQLITE_OK else { throw StoreError.database("version query failed") }
            let version: Int32
            if sqlite3_step(stmt) == SQLITE_ROW { version = sqlite3_column_int(stmt, 0) } else { sqlite3_finalize(stmt); throw StoreError.database("version read failed") }
            sqlite3_finalize(stmt)
            guard version <= 1 else { throw StoreError.database("unsupported newer database") }
            if version == 0 {
                try exec("""
                BEGIN IMMEDIATE;
                CREATE TABLE books(account TEXT NOT NULL, book_id TEXT NOT NULL, title TEXT NOT NULL, PRIMARY KEY(account,book_id));
                CREATE TABLE daily(account TEXT NOT NULL, book_id TEXT NOT NULL, day TEXT NOT NULL, zone TEXT NOT NULL, seconds INTEGER NOT NULL CHECK(seconds>=0), revision INTEGER NOT NULL CHECK(revision>=0), PRIMARY KEY(account,book_id,day,zone), FOREIGN KEY(account,book_id) REFERENCES books(account,book_id));
                CREATE TABLE raw_events(account TEXT NOT NULL, book_id TEXT NOT NULL, day TEXT NOT NULL, zone TEXT NOT NULL, revision INTEGER NOT NULL, payload TEXT NOT NULL, outcome TEXT NOT NULL, UNIQUE(account,book_id,day,zone,revision,payload));
                PRAGMA user_version=1;
                COMMIT;
                """)
            }
        } catch { sqlite3_close(handle); throw error }
        db = handle
    }
    deinit { sqlite3_close(db) }
    private func execute(_ sql: String, _ args: [String] = []) throws {
        try statement(sql,args) { s in guard sqlite3_step(s) == SQLITE_DONE else { throw failure() } }
    }
    private func failure() -> StoreError { .database(String(cString: sqlite3_errmsg(db))) }
    private func statement<T>(_ sql: String, _ args: [String], _ body: (OpaquePointer) throws -> T) throws -> T {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else { throw failure() }
        defer { sqlite3_finalize(s) }
        for (i,arg) in args.enumerated() { guard sqlite3_bind_text(s, Int32(i+1), arg, -1, transient) == SQLITE_OK else { throw failure() } }
        return try body(s)
    }
    private func current(_ key: [String]) throws -> (Int,Int)? {
        try statement("SELECT revision,seconds FROM daily WHERE account=? AND book_id=? AND day=? AND zone=?",key) { s in
            switch sqlite3_step(s) { case SQLITE_ROW: return (Int(sqlite3_column_int64(s,0)),Int(sqlite3_column_int64(s,1))); case SQLITE_DONE: return nil; default: throw failure() }
        }
    }
    private func validate(_ r: DailySnapshot) throws {
        guard !r.account.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !r.bookID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !r.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, [r.account,r.bookID,r.title].allSatisfy({$0.utf8.count <= 4096 && !$0.contains("\u{0}")}), r.seconds >= 0, r.seconds <= 172800, r.revision >= 0, let zone = TimeZone(identifier: r.timeZone) else { throw StoreError.invalidRecord }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.calendar = Calendar(identifier: .gregorian); f.timeZone = zone; f.dateFormat = "yyyy-MM-dd"; f.isLenient = false
        guard r.day.utf8.count == 10, let date = f.date(from:r.day), f.string(from:date) == r.day else { throw StoreError.invalidRecord }
    }
    public func importJSON(_ data: Data) throws -> [ImportOutcome] {
        guard data.count <= 8_000_000 else { throw StoreError.invalidRecord }
        return try importBatch(JSONDecoder().decode(SnapshotBatch.self, from:data))
    }
    public func importBatch(_ batch: SnapshotBatch) throws -> [ImportOutcome] {
        guard batch.format == "booklog.synthetic.v1" else { throw StoreError.unsupportedFormat }
        guard batch.records.count <= 10_000 else { throw StoreError.invalidRecord }
        try execute("BEGIN IMMEDIATE")
        do {
            var results: [ImportOutcome] = []
            for r in batch.records {
                try validate(r)
                let key = [r.account,r.bookID,r.day,r.timeZone]
                let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
                let payload = String(decoding: try encoder.encode(r), as: UTF8.self)
                let rawKey = key + [String(r.revision),payload]
                let seen = try statement("SELECT 1 FROM raw_events WHERE account=? AND book_id=? AND day=? AND zone=? AND revision=? AND payload=?",rawKey) { s -> Bool in
                    switch sqlite3_step(s) { case SQLITE_ROW: return true; case SQLITE_DONE: return false; default: throw failure() }
                }
                if seen { results.append(.duplicate); continue }
                let old = try current(key)
                let outcome: ImportOutcome
                if let old {
                    if r.revision < old.0 { outcome = .stale }
                    else if r.revision == old.0 { outcome = .conflict }
                    else { outcome = .updated }
                } else { outcome = .inserted }
                if outcome == .inserted || outcome == .updated {
                    // Source title is initially retained; future metadata reconciliation is separate.
                    try execute("INSERT OR IGNORE INTO books(account,book_id,title) VALUES(?,?,?)",[r.account,r.bookID,r.title])
                    try execute("INSERT INTO daily(account,book_id,day,zone,seconds,revision) VALUES(?,?,?,?,?,?) ON CONFLICT(account,book_id,day,zone) DO UPDATE SET seconds=excluded.seconds,revision=excluded.revision",key + [String(r.seconds),String(r.revision)])
                }
                try execute("INSERT INTO raw_events(account,book_id,day,zone,revision,payload,outcome) VALUES(?,?,?,?,?,?,?)",rawKey + [outcome.rawValue])
                results.append(outcome)
            }
            try execute("COMMIT"); return results
        } catch { try? execute("ROLLBACK"); throw error }
    }
    // No cross-account or cross-zone summation: these may represent overlapping data.
    public func totalSeconds(account: String, day: String, timeZone: String) throws -> Int? {
        try statement("SELECT SUM(seconds) FROM daily WHERE account=? AND day=? AND zone=?",[account,day,timeZone]) { s in
            guard sqlite3_step(s) == SQLITE_ROW else { throw failure() }
            return sqlite3_column_type(s,0) == SQLITE_NULL ? nil : Int(sqlite3_column_int64(s,0))
        }
    }
    public func rawCount() throws -> Int {
        try statement("SELECT COUNT(*) FROM raw_events",[]) { s in guard sqlite3_step(s) == SQLITE_ROW else { throw failure() }; return Int(sqlite3_column_int64(s,0)) }
    }
}
