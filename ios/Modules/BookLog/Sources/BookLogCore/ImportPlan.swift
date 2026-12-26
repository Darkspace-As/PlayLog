import Foundation

struct ImportCheckpoint: Sendable, Equatable {
    let account: String
    let session: UUID
    let version: Int
    let changes: Int32
}

/// Read-only comparison owned by the originating store. No authorization,
/// archive location or account identifiers are exposed to the UI.
public struct ReedenImportPlan: Sendable, Identifiable {
    public let id = UUID()
    let preview: ReedenPreview
    let checkpoint: ImportCheckpoint
    public let result: ReedenImportResult
    public let separateLibrary: Bool
    public var counts: [String:Int] { preview.counts }
    public var rowCount: Int { preview.rows.count }
}

/// Contains only aggregate progress. Never expose file names, URLs or row data.
public enum BackupSyncProgress: Sendable, Equatable {
    case checking
    case downloading(attempt: Int, bytes: Int, expected: Int?)
    case retrying
    case decoding
    case applying(processed: Int, total: Int)
}

extension ReedenStore {
    /// Pause only the rejected saved connection. A delayed denial cannot
    /// replace newer credentials, confirmations or records.
    func pauseDeniedConnection(account: String, key: String, expected: ImportCheckpoint,
                               check: @Sendable () throws -> Void) throws {
        try exec("BEGIN IMMEDIATE")
        do {
            guard try importCheckpoint(account: account) == expected else { throw ReedenError.stalePlan }
            try exec("INSERT OR IGNORE INTO sync_receipts(account,resource,etag) VALUES(?,?,'denied')", [account,key])
            try check()
            try Task.checkCancellation()
            try exec("COMMIT")
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    func clearDeniedConnection(_ key: String?, account: String) throws {
        if let key {
            try exec("DELETE FROM sync_receipts WHERE account=? AND resource=? AND etag='denied'", [account,key])
        }
    }

    func acceptNotModified(account: String, key: String, etag: String, expected: ImportCheckpoint,
                           background: Bool = false, commitCheck: (@Sendable () throws -> Void)? = nil,
                           clearPause: String? = nil) throws {
        try exec("BEGIN IMMEDIATE")
        do {
            try Task.checkCancellation()
            guard try importCheckpoint(account: account) == expected,
                  try receipt(account: account, resource: key) == etag
            else { throw ReedenError.stalePlan }
            try clearDeniedConnection(clearPause, account: account)
            try recordFailure(account: account, code: background ? "SYNC_BACKGROUND_NOT_MODIFIED" : "SYNC_NOT_MODIFIED")
            try commitCheck?()
            try Task.checkCancellation()
            try exec("COMMIT")
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }
}
