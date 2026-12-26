import Foundation

/// One ordinary v1 packet. No packet fragments or unsent data go into the
/// receipt. Only the selected records advance the common baseline.
struct ExchangeBatch {
    private struct Item {
        let row: ExchangeRecord
        let stamp: String?
        let encoded: Int
        let keyBytes: Int

        init(_ row: ExchangeRecord, stamp: String?) throws {
            self.row = row
            self.stamp = stamp
            encoded = try BookExchangeFile.encode(row).count
            keyBytes = try ExchangeBatch.keyBytes(row.key)
        }
    }

    private let base: [String: String]
    private var changes: [ExchangeRecord] = []
    private var waiting: [String: [Item]] = [:]
    private var deferredParents: Set<String> = []
    private var packetRoom: Int
    private var keyRoom: Int
    private(set) var stamps: [String: String]
    private(set) var deletions = 0
    private(set) var deferredNotes = 0
    private(set) var deferredRecords = 0

    // Entry identifiers can be supplied by a reader and require real JSON
    // escaping. Other keys consist of an ASCII prefix and a validated UUID.
    private static func keyBytes(_ key: String) throws -> Int {
        if key.hasPrefix("entry|") { return try BookExchangeFile.encode(key).count }
        return key.utf8.count + 2
    }

    /// Charge a comma per key; the budget returns one for the first element.
    static func stampCost(_ key: String) throws -> Int {
        // JSON key, colon, quoted base64 SHA-256 stamp and one comma.
        try keyBytes(key) + 48
    }

    /// Compute remaining room even for an oversized local map. An explicitly
    /// accepted deletion may bring it back under the limit.
    static func receiptRoom(token: UUID, local: Set<String>) throws -> Int {
        let digest = String(repeating: "x", count: 44)
        let envelope = ExchangeCursor(pair: token, turn: 1_000_000, token: token, sent: true,
            stamps: [:], sentKeys: [], replyTo: token, cloudCopies: 1_000_000, manualEpoch: token,
            packetStamp: digest, outbox: .init(predecessor: digest, consent: token),
            deferredNotes: BookExchangeFile.maximumRows, deferredRecords: BookExchangeFile.maximumRows)
        var remaining = BookExchangeFile.maximumBytes - (try BookExchangeFile.encode(envelope).count) + 1
        for (index, key) in local.enumerated() {
            if index.isMultiple(of: 128) { try Task.checkCancellation() }
            remaining -= try stampCost(key)
        }
        return remaining
    }

    init(packet: ExchangePacket, base: [String: String], local: Set<String>) throws {
        self.base = base
        stamps = base
        packetRoom = BookExchangeFile.maximumBytes - (try BookExchangeFile.pack(packet).count)
        keyRoom = try Self.receiptRoom(token: packet.token, local: local)
        guard keyRoom >= 0 else { throw BookExchangeError.tooLarge }
        for key in Set(base.keys).subtracting(local).sorted() {
            try Task.checkCancellation()
            guard try include([Item(.tombstone(key), stamp: nil)]) else { throw BookExchangeError.tooLarge }
            deletions += 1
        }
    }

    private mutating func include(_ items: [Item]) -> Bool {
        guard !items.isEmpty, changes.count + items.count <= BookExchangeFile.maximumRows else { return false }
        let commas = items.count - (changes.isEmpty ? 1 : 0)
        let encoded = items.reduce(commas) { $0 + $1.encoded }
        let keys = items.reduce(commas) { $0 + $1.keyBytes }
        guard packetRoom >= encoded, keyRoom >= keys else { return false }
        packetRoom -= encoded
        keyRoom -= keys
        for item in items {
            changes.append(item.row)
            stamps[item.row.key] = item.stamp
        }
        return true
    }

    /// One edition's rounds, entries and positions move together. Changes to
    /// previously shared histories also move together across editions: a time
    /// correction on one book may be required for another day's total to fit.
    mutating func prepareHistory(_ records: [String: ExchangeRecord]) throws {
        var required = Set<String>()
        for row in records.values {
            try Task.checkCancellation()
            let key = row.key
            guard let stamp = try row.stamp(), stamp != base[key] else { continue }
            let round = row.kind == .round ? row : row.parent.flatMap { records[$0] }
            guard let round, round.kind == .round, let edition = round.parent else {
                throw BookExchangeError.invalidHistory
            }
            waiting[edition, default: []].append(try Item(row, stamp: stamp))
            if base[key] != nil { required.insert(edition) }
        }
        for edition in required.sorted() {
            guard base[edition] != nil, let group = waiting.removeValue(forKey: edition) else {
                throw BookExchangeError.invalidHistory
            }
            guard include(group) else { throw BookExchangeError.tooLarge }
        }
    }

    private func available(_ key: String) -> Bool {
        stamps[key] != nil && !deferredParents.contains(key)
    }

    mutating func includeNewHistory() throws {
        for edition in waiting.keys.sorted() {
            try Task.checkCancellation()
            guard let group = waiting[edition] else { throw BookExchangeError.invalidHistory }
            if !available(edition) || !include(group) { deferredRecords += group.count }
        }
        waiting.removeAll()
    }

    mutating func append(_ row: ExchangeRecord) throws {
        let key = row.key
        guard let stamp = try row.stamp(), stamp != base[key] else { return }
        if row.parent.map(available) ?? true {
            if try include([Item(row, stamp: stamp)]) { return }
        }
        if row.kind == .work || row.kind == .edition { deferredParents.insert(key) }
        if row.kind == .note { deferredNotes += 1 } else { deferredRecords += 1 }
    }

    func orderedChanges() throws -> [ExchangeRecord] {
        // Do not advance a permanently empty packet if a single required
        // history group or its receipt cannot fit.
        guard !changes.isEmpty || (deferredNotes == 0 && deferredRecords == 0) else {
            throw BookExchangeError.tooLarge
        }
        return changes.sorted { $0.key < $1.key }
    }
}
