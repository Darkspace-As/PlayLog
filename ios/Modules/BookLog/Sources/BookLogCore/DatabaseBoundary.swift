import Foundation
import BookLogSQLite

/// user_version is shared by unrelated schemas. Verify the complete schema
/// before changing journal mode or running even the first version migration.
enum DatabaseBoundary {
    enum Kind { case reeden, synthetic }
    private struct Object: Equatable {
        let type: String
        let name: String
        let table: String
        let sql: String?
    }

    static func open(_ path: String, as kind: Kind, existingOnly: Bool = false) throws -> OpaquePointer {
        guard !path.isEmpty, !path.contains("\0") else { throw ReedenError.database }
        if path != ":memory:" {
            let url = URL(fileURLWithPath: path)
            guard (try? FileManager.default.destinationOfSymbolicLink(atPath: path)) == nil else {
                throw ReedenError.database
            }
            if FileManager.default.fileExists(atPath: path) {
                guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                    throw ReedenError.database
                }
                let reader = try connect(path, flags: SQLITE_OPEN_READONLY)
                defer { sqlite3_close(reader) }
                let version = try validate(reader, as: kind)
                if existingOnly && version != 9 { throw ReedenError.database }
            } else if existingOnly { throw ReedenError.database }
        }
        return try connect(path, flags: existingOnly ? SQLITE_OPEN_READWRITE : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
    }

    /// A scheduler must never initialize or migrate an archive. The foreground
    /// must have created and verified it and resolved every source privacy hold.
    static func backgroundEligible(_ url: URL) throws -> Bool {
        let reader = try connect(url.path, flags: SQLITE_OPEN_READONLY)
        defer { sqlite3_close(reader) }
        return try validate(reader, as: .reeden) == 9 &&
            integer(reader, "SELECT EXISTS(SELECT 1 FROM source_holds_v8)") == 0
    }

    static func hasReceipt(_ url: URL, account: String, resource: String) throws -> Bool {
        let reader = try connect(url.path, flags: SQLITE_OPEN_READONLY)
        defer { sqlite3_close(reader) }
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        let sql = "SELECT 1 FROM sync_receipts WHERE account=? AND resource=?"
        guard try validate(reader, as: .reeden) == 9,
              sqlite3_prepare_v2(reader, sql, -1, &statement, nil) == SQLITE_OK,
              sqlite3_bind_text(statement, 1, account, -1, copy) == SQLITE_OK,
              sqlite3_bind_text(statement, 2, resource, -1, copy) == SQLITE_OK else { throw ReedenError.database }
        switch sqlite3_step(statement) {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        default: throw ReedenError.database
        }
    }

    /// Read the existing local pairing without running migrations, changing the
    /// journal mode, or creating a receipt for an unpaired archive.
    static func cloudCursor(_ url: URL) throws -> ExchangeCursor {
        let reader = try connect(url.path, flags: SQLITE_OPEN_READONLY)
        defer { sqlite3_close(reader) }
        let query = "SELECT etag FROM sync_receipts WHERE account=? AND resource=?"
        var statement: OpaquePointer?
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        defer { sqlite3_finalize(statement) }
        guard sqlite3_exec(reader, "BEGIN", nil, nil, nil) == SQLITE_OK,
              try validate(reader, as: .reeden) == 9,
              try integer(reader, "SELECT EXISTS(SELECT 1 FROM source_holds_v8)") == 0,
              sqlite3_prepare_v2(reader, query, -1, &statement, nil) == SQLITE_OK,
              sqlite3_bind_text(statement, 1, BookCloudLease.account, -1, copy) == SQLITE_OK,
              sqlite3_bind_text(statement, 2, ExchangeCursor.resource, -1, copy) == SQLITE_OK,
              sqlite3_step(statement) == SQLITE_ROW, let bytes = sqlite3_column_text(statement, 0)
        else { throw BookExchangeError.unavailable }
        let count = Int(sqlite3_column_bytes(statement, 0))
        guard count > 0, count <= BookExchangeFile.maximumBytes,
              let cursor = try? JSONDecoder().decode(ExchangeCursor.self, from: Data(bytes: bytes, count: count)),
              (2...1_000_000).contains(cursor.turn), cursor.stamps.count <= BookExchangeFile.maximumRows
        else { throw BookExchangeError.wrongPair }
        return cursor
    }

    private static func connect(_ path: String, flags: Int32) throws -> OpaquePointer {
        var handle: OpaquePointer?
        guard sqlite3_open_v2(path, &handle, flags | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK,
              let db = handle, sqlite3_exec(db, "PRAGMA trusted_schema=OFF;", nil, nil, nil) == SQLITE_OK else {
            if let handle { sqlite3_close(handle) }
            throw ReedenError.database
        }
        return db
    }

    private static func integer(_ db: OpaquePointer, _ query: String) throws -> Int {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else { throw ReedenError.database }
        defer { sqlite3_finalize(statement) }
        guard sqlite3_step(statement) == SQLITE_ROW else { throw ReedenError.database }
        return Int(sqlite3_column_int(statement, 0))
    }

    private static func objects(_ db: OpaquePointer) throws -> [Object] {
        var statement: OpaquePointer?
        let query = "SELECT type,name,tbl_name,sql FROM sqlite_master ORDER BY type,name"
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else { throw ReedenError.database }
        defer { sqlite3_finalize(statement) }
        func column(_ i: Int32) throws -> String {
            guard let bytes = sqlite3_column_text(statement, i),
                  let value = String(bytes: UnsafeBufferPointer(start: bytes, count: Int(sqlite3_column_bytes(statement, i))), encoding: .utf8), !value.contains("\0") else { throw ReedenError.database }
            return value
        }
        var result = [Object]()
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_DONE: return result
            case SQLITE_ROW:
                guard result.count < 128 else { throw ReedenError.database }
                result.append(try Object(type: column(0), name: column(1), table: column(2),
                                         sql: sqlite3_column_type(statement, 3) == SQLITE_NULL ? nil : column(3)))
            default: throw ReedenError.database
            }
        }
    }

    /// Generate trusted reference schemas from the same migration SQL, never from user files.
    private static func reference(_ kind: Kind) throws -> [Object] {
        let memory = try connect(":memory:", flags: SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        defer { sqlite3_close(memory) }
        switch kind {
        case .reeden: try ReedenStore.migrate(memory, from: 0)
        case .synthetic:
            guard sqlite3_exec(memory, ReadingStore.schema, nil, nil, nil) == SQLITE_OK else { throw ReedenError.database }
        }
        return try objects(memory)
    }
    private static let reeden = try? reference(.reeden)
    private static let synthetic = try? reference(.synthetic)

    static func validate(_ db: OpaquePointer, as kind: Kind) throws -> Int {
        guard try integer(db, "PRAGMA application_id") == 0 else { throw ReedenError.database }
        let version = try integer(db, "PRAGMA user_version")
        let actual = try objects(db)
        switch (kind, version) {
        case (_, 0):
            guard actual.isEmpty else { throw ReedenError.database }
        case (.synthetic, 1):
            guard let expected = synthetic, actual == expected else { throw ReedenError.database }
        case (.reeden, 3...9):
            guard let schema = reeden else { throw ReedenError.database }
            let expected = schema.filter { object in
                if version < 4 && (object.table == "sync_receipts" || object.name == "source_day") { return false }
                return !(5...9).contains { $0 > version && object.table.hasSuffix("_v\($0)") }
            }
            guard actual == expected else { throw ReedenError.database }
        default: throw ReedenError.database
        }
        return version
    }
}
