import Foundation

// An observed unsupported visibility/deletion state is not proof of a deletion.
// Keep the old archive intact and hold the whole source until explicitly reviewed.
enum SourcePrivacySchema {
    static let ddl = """
    CREATE TABLE source_holds_v8(account TEXT NOT NULL PRIMARY KEY,token TEXT NOT NULL);
    INSERT INTO source_holds_v8(account,token)
      SELECT DISTINCT account,lower(hex(randomblob(16))) FROM diagnostics
      WHERE code IN ('IMPORT_PRIVACY_UNSUPPORTED','SYNC_PRIVACY_UNSUPPORTED');
    DELETE FROM sync_receipts WHERE account IN (SELECT account FROM source_holds_v8);
    """
}
public struct SourcePrivacyHold: Sendable, Equatable {
    public let token: String
}
extension ReedenStore {
    public func sourcePrivacyHold(account: String) throws -> SourcePrivacyHold? {
        try rows("SELECT token FROM source_holds_v8 WHERE account=?", [account]) { s in
            guard let token=str(s,0),!token.isEmpty else {throw ReedenError.database}
            return SourcePrivacyHold(token:token)
        }.first
    }
    public func requireSourceAvailable(account: String) throws {
        guard try sourcePrivacyHold(account:account)==nil else {throw ReedenError.sourceHeld}
    }
    private func clearHeldConnections(_ account: String) throws {
        // An invalid live cursor must not prevent the source privacy hold.
        if let cursor = try? exchangeCursor(account),
           let retired = try? ExchangeCursor.retired(cursor.pair) {
            try exec("INSERT OR IGNORE INTO sync_receipts(account,resource,etag) VALUES(?,?,?)",
                     [account, retired, "retired"])
        }
        try exec("DELETE FROM sync_receipts WHERE account=? AND substr(resource,1,length(?))<>?",
                 [account, ExchangeCursor.retiredPrefix, ExchangeCursor.retiredPrefix])
    }

    // Commit the hold and invalidate conditional requests together, independent of
    // the bounded diagnostic log. Even a clean older snapshot cannot release it.
    func holdSource(account: String) throws {
        guard !account.isEmpty,account.utf8.count<=512,!account.contains("\0") else{throw ReedenError.invalidMetadata}
        try exec("BEGIN IMMEDIATE")
        do {
            try exec("INSERT INTO source_holds_v8 VALUES(?,?) ON CONFLICT(account) DO UPDATE SET token=excluded.token",[account,UUID().uuidString])
            try clearHeldConnections(account)
            try exec("COMMIT")
        } catch {try? exec("ROLLBACK");throw error}
    }
    /// Explicit local review only. Does not certify visibility at the source.
    /// The host must revoke any saved connection and summary consent beforehand.
    public func acknowledgeSourceHold(account: String, expected: SourcePrivacyHold) throws {
        try exec("BEGIN IMMEDIATE")
        do {
            guard try sourcePrivacyHold(account: account) == expected else { throw ReedenError.stalePlan }
            try clearHeldConnections(account)
            try exec("DELETE FROM source_holds_v8 WHERE account=? AND token=?",[account,expected.token]);try exec("COMMIT")
        }catch{try? exec("ROLLBACK");throw error}
    }
}
