import Foundation
import CSQLite

package enum FilmArchiveCapacity: Error { case exceeded }

package struct FilmBackupInventory {
    package let bytes: Int64
    package let works: Int64
    package let seasons: Int64
    package let events: Int64
    package let conflicts: Int64
    package let snapshots: Int64
    package let personal: Bool

    package var exportable: Bool { bytes > 0 && bytes <= FilmBackupInspector.maximumBytes }
}

public struct BackupInspection: Equatable {
    public let schemaVersion: Int
    public let libraryRows: Int
    public let eventRows: Int
}
public enum FilmBackupInspector {
    package static let maximumBytes = 64_000_000

    static func fits(pageCount: Int64, pageSize: Int64, limit: Int = maximumBytes) -> Bool {
        limit > 0 && limit <= maximumBytes && pageCount > 0 && pageSize > 0 && pageCount <= Int64(limit) / pageSize
    }
    // Read-only inspection, never migrate or replace the live database.
    public static func inspect(url: URL) throws -> BackupInspection {
        let size = try url.resourceValues(forKeys:[.fileSizeKey]).fileSize ?? 0
        guard size > 0, size <= maximumBytes else { throw FilmError.invalid }
        var handle: OpaquePointer?
        guard sqlite3_open_v2(url.path,&handle,SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX,nil) == SQLITE_OK, let db = handle else {
            if let handle { sqlite3_close(handle) }; throw FilmError.invalid
        }
        defer { sqlite3_close(db) }
        func scalar(_ sql: String) throws -> String {
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db,sql,-1,&stmt,nil) == SQLITE_OK, let stmt else { throw FilmError.invalid }
            defer { sqlite3_finalize(stmt) }
            guard sqlite3_step(stmt) == SQLITE_ROW, let value = sqlite3_column_text(stmt,0) else { throw FilmError.invalid }
            let result = String(cString:value)
            guard sqlite3_step(stmt) == SQLITE_DONE else { throw FilmError.invalid }
            return result
        }
        guard sqlite3_exec(db,"PRAGMA trusted_schema=OFF; PRAGMA query_only=ON;",nil,nil,nil) == SQLITE_OK,
              let version = Int(try scalar("PRAGMA user_version")), (4...5).contains(version),
              try FilmSchema.validate(db) == version,
              try scalar("PRAGMA integrity_check(1)") == "ok",
              try scalar("SELECT count(*) FROM sqlite_master WHERE type='table' AND name IN ('events','conflicts','library','season_catalog','personal_archive')") == "5",
              let works = Int(try scalar("SELECT count(*) FROM library")),
              let events = Int(try scalar("SELECT count(*) FROM events")) else { throw FilmError.invalid }
        if version == 5 { guard try scalar("SELECT count(*) FROM sqlite_master WHERE type='table' AND name='source_snapshots'") == "1" else { throw FilmError.invalid } }
        return BackupInspection(schemaVersion:version,libraryRows:works,eventRows:events)
    }
}
