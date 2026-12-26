import Foundation

/// Local receipt only. The picker may write a file even if the process stops
/// before its success callback. No password, body or path is persisted here.
public struct PendingBookExchange: Codable, Equatable, Sendable, Identifiable {
    static let resource = "booklog:pending-save:1"
    public let id: UUID
    public let turn: Int
    let previous: UUID?
    let envelopeStamp: String
    let packetStamp: String

    public func matchesFile(_ data: Data) throws -> Bool {
        guard !data.isEmpty, data.count <= BookExchangeFile.maximumBytes + 80 else { return false }
        return try BookExchangeFile.fingerprint(data) == envelopeStamp
    }
}

extension ReedenStore {
    func stagedExchange(_ account: String) throws -> PendingBookExchange? {
        guard let text = try receipt(account: account, resource: PendingBookExchange.resource) else { return nil }
        guard text.utf8.count < 1024,
              let value = try? JSONDecoder().decode(PendingBookExchange.self, from: Data(text.utf8)),
              (1...1_000_000).contains(value.turn), value.id != value.previous,
              value.envelopeStamp.utf8.count == 44, value.packetStamp.utf8.count == 44
        else { throw BookExchangeError.invalidFile }
        return value
    }

    public func pendingExchangeExport(account: String) throws -> PendingBookExchange? {
        try withExchange(account) { try stagedExchange(account) }
    }

    func removeStagedExchange(_ account: String) throws {
        try exec("DELETE FROM sync_receipts WHERE account=? AND resource=?", [account, PendingBookExchange.resource])
    }

    public func discardPendingExchange(id: UUID, account: String) throws {
        try withExchange(account, writing: true) {
            guard try stagedExchange(account)?.id == id else { throw BookExchangeError.stale }
            try removeStagedExchange(account)
        }
    }

    /// Final step before presenting the system exporter. It cannot advance
    /// the exchange. A resend already has a committed receipt.
    public func stageExchangeExport(_ draft: BookExchangeDraft, file: Data, account: String) throws -> BookExchangeDraft {
        guard !file.isEmpty, file.count <= BookExchangeFile.maximumBytes + 80 else { throw BookExchangeError.tooLarge }
        guard file == draft.data || (file.count > draft.data.count && file.count <= draft.data.count + 80)
        else { throw BookExchangeError.invalidFile }
        if draft.id == draft.previous {
            try validateExchangeExport(draft, account: account)
            return draft
        }
        let marker = try PendingBookExchange(id: draft.id, turn: draft.turn, previous: draft.previous,
                                            envelopeStamp: BookExchangeFile.fingerprint(file),
                                            packetStamp: BookExchangeFile.fingerprint(draft.data))
        return try withExchange(account, writing: true) {
            try requireCurrentDraft(draft, account: account)
            guard try stagedExchange(account) == nil else { throw BookExchangeError.stale }
            let encoded = try BookExchangeFile.encode(marker)
            try exec("INSERT INTO sync_receipts(account,resource,etag) VALUES(?,?,?)",
                     [account, PendingBookExchange.resource, String(decoding: encoded, as: UTF8.self)])
            return BookExchangeDraft(id: draft.id, turn: draft.turn, count: draft.count, deletions: draft.deletions,
                                     data: draft.data, cursor: draft.cursor, previous: draft.previous,
                                     checkpoint: try importCheckpoint(account: account))
        }
    }

    /// Rebuild against today's live projection. A stale saved file can never
    /// overwrite local edits, resurrect a disconnected pair, or act as an import.
    public func reviewPendingExchange(file: Data, plaintext: Data, expected: UUID,
                                      account: String) throws -> BookExchangeDraft {
        guard let staged = try pendingExchangeExport(account: account), staged.id == expected,
              try staged.matchesFile(file), plaintext.count <= BookExchangeFile.maximumBytes,
              try BookExchangeFile.fingerprint(plaintext) == staged.packetStamp else { throw BookExchangeError.stale }
        let packet = try BookExchangeFile.unpack(plaintext)
        guard packet.token == staged.id, packet.turn == staged.turn, packet.replyTo == staged.previous else {
            throw BookExchangeError.stale
        }
        let fresh = try prepareExchangeExport(account: account)
        guard fresh.previous == staged.previous, fresh.turn == staged.turn,
              fresh.previous == nil || fresh.cursor.pair == packet.pair else { throw BookExchangeError.stale }
        let expectedChanges = try BookExchangeFile.unpack(fresh.data).changes
        // Exact bytes, including normalization and date representation.
        let reproduced = ExchangePacket(pair: packet.pair, turn: packet.turn, token: packet.token,
                                        replyTo: packet.replyTo, changes: expectedChanges)
        guard try BookExchangeFile.pack(reproduced) == plaintext else { throw BookExchangeError.stale }
        let cursor = ExchangeCursor(pair: packet.pair, turn: packet.turn, token: packet.token, sent: true,
                                    stamps: fresh.cursor.stamps, sentKeys: fresh.cursor.sentKeys,
                                    replyTo: packet.replyTo, cloudCopies: fresh.cursor.cloudCopies,
                                    deferredNotes: fresh.cursor.deferredNotes,
                                    deferredRecords: fresh.cursor.deferredRecords)
        let recovered = BookExchangeDraft(id: packet.token, turn: packet.turn, count: fresh.count,
                                          deletions: fresh.deletions, data: plaintext, cursor: cursor,
                                          previous: staged.previous, checkpoint: fresh.checkpoint)
        try withExchange(account) {
            try requireCurrentDraft(recovered, account: account)
            guard try stagedExchange(account) == staged else { throw BookExchangeError.stale }
        }
        return recovered
    }
}
