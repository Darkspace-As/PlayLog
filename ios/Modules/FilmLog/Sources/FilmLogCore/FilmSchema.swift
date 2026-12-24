import Foundation
import CSQLite

/// The original v1–5 stores have no application_id. Match the actual DDL
/// before any write, including before interpreting user_version=0 as new.
enum FilmSchema {
    static let migrations = [
        ["CREATE TABLE events (source TEXT NOT NULL, external_id TEXT NOT NULL, payload BLOB NOT NULL, PRIMARY KEY(source,external_id))",
         "CREATE TABLE conflicts (source TEXT NOT NULL, external_id TEXT NOT NULL, payload BLOB NOT NULL, PRIMARY KEY(source,external_id,payload))"],
        ["CREATE TABLE library (profile TEXT NOT NULL, identity TEXT NOT NULL, payload BLOB NOT NULL, PRIMARY KEY(profile,identity))"],
        ["CREATE TABLE season_catalog (profile TEXT NOT NULL, work TEXT NOT NULL, number INTEGER NOT NULL, payload BLOB NOT NULL, PRIMARY KEY(profile,work,number))"],
        ["CREATE TABLE personal_archive (profile TEXT PRIMARY KEY NOT NULL, payload BLOB NOT NULL)"],
        ["CREATE TABLE source_snapshots (source TEXT NOT NULL, item TEXT NOT NULL, payload BLOB NOT NULL, PRIMARY KEY(source,item))"]
    ]

    static func validate(_ db: OpaquePointer) throws -> Int {
        func values(_ sql: String) throws -> [String] {
            var handle: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &handle, nil) == SQLITE_OK, let stmt = handle else {
                throw FilmError.invalid
            }
            defer { sqlite3_finalize(stmt) }
            var result: [String] = []
            while true {
                let rc = sqlite3_step(stmt)
                if rc == SQLITE_DONE { return result }
                guard rc == SQLITE_ROW, let text = sqlite3_column_text(stmt, 0) else { throw FilmError.invalid }
                result.append(String(cString: text))
            }
        }
        guard try values("PRAGMA application_id") == ["0"],
              let raw = try values("PRAGMA user_version").first, let version = Int(raw),
              (0...migrations.count).contains(version) else { throw FilmError.storage("unsupported schema") }
        let schema = try values("SELECT sql FROM sqlite_master WHERE sql IS NOT NULL AND name NOT GLOB 'sqlite_stat[1-4]'")
        let expected = migrations.prefix(version).flatMap { $0 }
        // Fresh and migrated FilmLog databases keep the exact DDL. Retain
        // the existing normalized comparison for older whitespace variants.
        if schema == expected { return version }
        func normalize(_ sql: String) -> String {
            sql.lowercased().split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        }
        guard schema.map(normalize).sorted() == expected.map(normalize).sorted() else {
            throw FilmError.storage("unexpected FilmLog schema")
        }
        return version
    }
}
