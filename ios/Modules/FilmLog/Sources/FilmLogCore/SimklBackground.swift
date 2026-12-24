import Foundation
import CSQLite

extension SimklCursor {
    public var supportsDelta: Bool { activity.all != nil }

    /// Background work never opens the normal migrating/creating writer.
    /// Check the actual file and the confirmed local witness on both sides
    /// of the remote read. An old archive must be reopened in the foreground.
    public func checkArchive(_ file: URL, account: Int64, profile: UUID) async throws {
        try Task.checkCancellation()
        guard self.account == account, self.profile == profile, supportsDelta, file.isFileURL else {
            throw FilmError.conflict
        }
        try activity.validate()
        let attrs: [FileAttributeKey:Any]
        do { attrs = try FileManager.default.attributesOfItem(atPath: file.path) }
        catch CocoaError.fileReadNoSuchFile { throw FilmError.conflict }
        guard attrs[.type] as? FileAttributeType == .typeRegular,
              (attrs[.systemFileNumber] as? NSNumber)?.uint64Value == archive else { throw FilmError.conflict }
        var handle: OpaquePointer?
        defer { if let handle { sqlite3_close(handle) } }
        guard sqlite3_open_v2(file.path, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
              let db = handle, sqlite3_exec(db, "PRAGMA trusted_schema=OFF; PRAGMA query_only=ON; BEGIN",
                                           nil, nil, nil) == SQLITE_OK,
              try FilmSchema.validate(db) == FilmSchema.migrations.count else { throw FilmError.conflict }
        var query: OpaquePointer?
        defer { if let query { sqlite3_finalize(query) } }
        if let anchor {
            let sql = "SELECT payload,identity FROM library WHERE profile=? AND instr(CAST(payload AS TEXT),?)>0"
            guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK,
                  sqlite3_bind_text(query, 1, profile.uuidString, -1, unsafeBitCast(-1,to:sqlite3_destructor_type.self)) == SQLITE_OK,
                  sqlite3_bind_text(query, 2, anchor.uuidString, -1, unsafeBitCast(-1,to:sqlite3_destructor_type.self)) == SQLITE_OK,
                  sqlite3_step(query) == SQLITE_ROW, let row = sqlite3_column_blob(query, 0),
                  let identity = sqlite3_column_text(query, 1) else { throw FilmError.conflict }
            let bytes = Data(bytes: row, count: Int(sqlite3_column_bytes(query, 0)))
            let saved = try JSONDecoder().decode(LibraryEntry.self, from: bytes)
            guard saved.id == anchor, saved.profile == profile, saved.item.id == String(cString: identity),
                  sqlite3_step(query) == SQLITE_DONE else { throw FilmError.conflict }
        } else {
            let sql = "SELECT 1 FROM library UNION ALL SELECT 1 FROM events UNION ALL SELECT 1 FROM conflicts " +
                "UNION ALL SELECT 1 FROM season_catalog UNION ALL SELECT 1 FROM source_snapshots " +
                "UNION ALL SELECT 1 FROM personal_archive LIMIT 1"
            guard sqlite3_prepare_v2(db, sql, -1, &query, nil) == SQLITE_OK, sqlite3_step(query) == SQLITE_DONE else {
                throw FilmError.conflict
            }
        }
        try Task.checkCancellation()
    }
}

extension SimklBatch {
    private struct Stage: Codable {
        struct Item: Codable {
            let kind: MediaKind
            let key: String
            let name: String
            let year: String?
            let status: LibraryStatus
        }
        let since: String
        let position: SimklActivity
        let items: [Item]
        let skipped: Int
        let parts: Int
        let removals: Bool
    }

    /// Store a small normalized delta inside the existing device-only grant.
    /// Never stage a partial batch. Large results are re-read on demand.
    public func staged(for cursor: SimklCursor) throws -> Data? {
        guard cursor == prior, cursor.account == account, let since = cursor.activity.all else {
            throw FilmError.conflict
        }
        guard received <= 16, items.count <= 16 else { return nil }
        let stage = Stage(since: since, position: position, items: items.map {
            .init(kind: $0.title.kind, key: $0.title.externalID, name: $0.title.title, year: $0.title.year, status: $0.status)
        }, skipped: skipped, parts: parts, removals: removals)
        let data = try JSONEncoder().encode(stage)
        return data.count <= 1_800 ? data : nil
    }

    public static func resume(_ data: Data, cursor: SimklCursor, received: Int) throws -> SimklBatch {
        guard data.count <= 1_800 else { throw FilmError.invalid }
        let stage = try JSONDecoder().decode(Stage.self, from: data)
        try stage.position.validate()
        guard cursor.activity.all == stage.since, stage.position.all != nil, stage.position.all != stage.since,
              (0...16).contains(received), stage.items.count <= 16, received >= stage.items.count,
              received - stage.items.count == stage.skipped, (1...13).contains(stage.parts) else { throw FilmError.invalid }
        var keys = Set<String>()
        let items = try stage.items.map { value -> Mapped in
            let work = try CatalogItem(source: value.kind == .movie ? .tmdbMovie : .tmdbTV,
                                       externalID: value.key, title: value.name, year: value.year, kind: value.kind)
            guard keys.insert(work.id).inserted,
                  value.kind != .movie || (value.status != .watching && value.status != .paused) else {
                throw FilmError.conflict
            }
            return .init(title: work, status: value.status)
        }
        return SimklBatch(account: cursor.account, position: stage.position, prior: cursor, items: items,
                          parts: stage.parts, received: received, skipped: stage.skipped, removals: stage.removals)
    }
}
