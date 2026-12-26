import Foundation

/// Explicit whitelist. Local account identifiers, provider events, pending imports,
/// account cursors and credentials have no representation here.
package enum FilmCloudRow: Codable, Equatable {
    case work(CatalogItem, LibraryStatus)
    case episode(work: String, season: Int, seasonID: Int64, title: String, item: RemoteEpisode, active: Bool)
    case note(work: String, value: PersonalNote)
    case watch(id: UUID, work: String, episode: Int64?, date: Date?, seconds: Int?, diary: String?)
    case collection(id: UUID, name: String, works: [String])

    package var key: String {
        switch self {
        case let .work(item, _): return "0:" + item.id
        case let .episode(work, _, _, _, item, _): return "1:\(work):\(item.id)"
        case let .note(work, _): return "2:" + work
        case let .watch(id, _, _, _, _, _): return "3:" + id.uuidString
        case let .collection(id, _, _): return "4:" + id.uuidString
        }
    }
}

package struct FilmCloudConflict: Equatable, Identifiable {
    package let id: String
    package let localID: UUID
    package let revision: UUID?
    package let local: FilmCloudRow?
    package let remote: FilmCloudRow
    package var previous = false
}

/// Only a reviewed decision can be committed. This includes versions that
/// would fall outside the local recovery window and shared season metadata.
package struct FilmCloudDecision: Equatable {
    package let item: FilmCloudConflict
    package let acceptRemote: Bool
    package let retired: [FilmCloudRow]
    package let siblingCount: Int
}

package struct FilmCloudStatus {
    package let local: UUID
    package let peer: UUID?
    package let conflicts: [FilmCloudConflict]
    package let previous: FilmCloudConflict?
    package let earlier: [FilmCloudConflict]
    package let revision: UUID?
    package let observed: Bool
    package let more: Bool
    package let requiresOriginalDirectory: Bool
    package let titles: [String: String]
    package let sent: Int
    package let received: Int
    package let waiting: Bool
    package let pendingBytes: Int
    package let recoveryCount: Int
    package let recoveryBytes: Int
}

struct FilmCloudFrame: Codable {
    let format: String
    let from: UUID
    let to: UUID
    let id: UUID
    let sequence: Int
    let acknowledges: UUID?
    let receipt: Bool
    let rows: [FilmCloudRow]

    static let version = "FilmLog.Cloud.1"
    static let limit = 8_000_000
    static let maxRows = 256

    func encoded() throws -> Data {
        let data = try FilmCloudState.data(self)
        guard data.count <= Self.limit else { throw FilmError.invalid }
        return data
    }

    static func read(_ data: Data) throws -> Self {
        guard data.count <= limit else { throw FilmError.invalid }
        let frame = try JSONDecoder().decode(Self.self, from: data)
        let keys = frame.rows.map(\.key)
        guard frame.format == version, keys.count <= maxRows, keys == keys.sorted(),
              Set(keys).count == keys.count, try frame.encoded() == data,
              frame.sequence >= 0, frame.sequence < Int.max,
              !frame.receipt || (frame.acknowledges != nil && keys.isEmpty)
        else { throw FilmError.invalid }
        return frame
    }
}

extension FilmCloudFrame {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        format = try container.decode(String.self, forKey: .format)
        from = try container.decode(UUID.self, forKey: .from)
        to = try container.decode(UUID.self, forKey: .to)
        id = try container.decode(UUID.self, forKey: .id)
        sequence = try container.decode(Int.self, forKey: .sequence)
        acknowledges = try container.decodeIfPresent(UUID.self, forKey: .acknowledges)
        receipt = try container.decode(Bool.self, forKey: .receipt)
        var items = try container.nestedUnkeyedContainer(forKey: .rows)
        guard let count = items.count, count <= Self.maxRows, !receipt || count == 0 else {
            throw FilmError.invalid
        }
        var data = [FilmCloudRow]()
        data.reserveCapacity(count)
        while !items.isAtEnd {
            try Task.checkCancellation()
            guard data.count < count else { throw FilmError.invalid }
            data.append(try items.decode(FilmCloudRow.self))
        }
        rows = data
    }
}

/// A receipt can skip a scan only when the previous pass covered the entire
/// archive. The header comes from SQLite's existing file handle while both
/// databases are locked. WAL and nonstandard headers are not eligible.
struct FilmCloudStamp: Codable, Equatable {
    let header: Data
    let size: UInt64
    let modified: Date
}

/// A post-commit stamp is an optional process-local hint. Keep no titles,
/// watch records, credentials or file paths here. Cold starts rescan once.
final class FilmCloudWitness: @unchecked Sendable {
    static let shared = FilmCloudWitness()
    private let lock = NSLock()
    private var entries: [UUID: FilmCloudStamp] = [:]

    func contains(_ revision: UUID?, stamp: FilmCloudStamp?) -> Bool {
        guard let revision, let stamp else { return false }
        lock.lock()
        defer { lock.unlock() }
        return entries[revision] == stamp
    }

    func record(_ revision: UUID, stamp: FilmCloudStamp) {
        lock.lock()
        defer { lock.unlock() }
        if entries.count >= 8 { entries.removeAll(keepingCapacity: true) }
        entries[revision] = stamp
    }
}

struct FilmCloudControl: Codable {
    let state: FilmCloudState
}

struct FilmCloudState: Codable, Equatable {
    struct Reservation: Codable, Equatable {
        let bytes: Data
        let nonce: UUID
        var observed = false
    }

    private struct Grant: Codable {
        let local: UUID
        let peer: UUID
        let archive: UInt64
        let nonce: UUID
    }

    let archive: UInt64
    var local = UUID()
    var peer: UUID?
    var nonce: UUID?
    var pending: Reservation?
    var head: Data?
    var sent = 0
    var received = 0
    var lastSent: UUID?
    var lastReceived: UUID?
    struct Continuation: Codable, Equatable {
        let packet: UUID
        // A write in this transaction invalidates its earlier file stamp.
        // In that case only a verified post-commit observation may resume.
        let stamp: FilmCloudStamp?
    }
    var continuation: Continuation?
    var checkpoint: FilmCloudStamp?
    // Loaded once from v1. In v2 this only contains changes made during the
    // current transaction. Persisted rows live in the indexed baseline table.
    var agreed: [String: FilmCloudRow] = [:]
    var conflicts: [String: FilmCloudRow] = [:]
    // Retain one local alternative for each of the last ten reviewed items.
    // These decisions and device identities never enter business rows.
    var previous: FilmCloudRow?
    var earlier: [FilmCloudRow]?
    var revision: UUID?

    mutating func remember(_ displaced: FilmCloudRow?) throws {
        guard let displaced else { return }
        var seen: Set<String> = [displaced.key]
        var retained = [FilmCloudRow]()
        var size = try Self.data(displaced).count
        guard size <= FilmCloudFrame.limit else { throw FilmError.invalid }
        let history = [previous].compactMap { $0 } + (earlier ?? [])
        for old in history where seen.insert(old.key).inserted {
            size += try Self.data(old).count
            if size > FilmCloudFrame.limit || retained.count == 9 { break }
            retained.append(old)
        }
        previous = displaced
        earlier = retained.isEmpty ? nil : retained
    }

    func verifiedPending(_ reservation: Reservation) throws -> FilmCloudFrame {
        let frame = try FilmCloudFrame.read(reservation.bytes)
        guard frame.from == local, frame.to == peer, frame.id != lastSent,
              frame.acknowledges == lastReceived,
              frame.sequence == sent + (frame.receipt ? 0 : 1),
              !reservation.observed || !frame.receipt else { throw FilmError.conflict }
        return frame
    }

    static func data<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    func binding() throws -> Data {
        guard let peer, let nonce else { throw FilmError.conflict }
        return try Self.data(Grant(local: local, peer: peer, archive: archive, nonce: nonce))
    }

    /// A new grant may resume a previously visible packet or its valid
    /// successor. It must never create a pending old upload on a fresh path.
    mutating func step(incoming: Data?, stamp: FilmCloudStamp?, verifiedAfterCommit: Bool = false,
                       load: ([FilmCloudRow]) throws -> FilmCloudShelf,
                       persist: (FilmCloudShelf) throws -> Void,
                       scan: @escaping (String?, (FilmCloudRow) throws -> Bool) throws -> Void,
                       baseline: (String) throws -> FilmCloudRow?) throws -> (Data?, Bool) {
        guard let peer, let nonce else { throw FilmError.conflict }
        var receivedRows: [FilmCloudRow]?
        var after: String?
        var covered = stamp != nil && (checkpoint == stamp || verifiedAfterCommit) && continuation == nil
        if verifiedAfterCommit, let stamp, let cursor = continuation, cursor.stamp == nil {
            continuation = Continuation(packet: cursor.packet, stamp: stamp)
        }
        if let bytes = incoming, let current = pending, bytes == current.bytes {
            if current.observed { return (nil, false) }
            let own = try verifiedPending(current)
            pending?.observed = true
            guard own.receipt else { return (nil, false) }
            pending = nil
            head = bytes
        } else if incoming == head {
            if let pending {
                guard pending.nonce == nonce, !pending.observed else { throw FilmError.conflict }
                _ = try verifiedPending(pending)
                return (pending.bytes, false)
            }
            if incoming == nil && local.uuidString > peer.uuidString { return (nil, false) }
        } else {
            guard let incoming else { throw FilmError.conflict }
            let packet = try FilmCloudFrame.read(incoming)
            guard packet.from == peer, packet.to == local, packet.id != lastReceived,
                  packet.sequence == received + (packet.receipt ? 0 : 1),
                  head != nil || pending != nil || peer.uuidString < local.uuidString
            else { throw FilmError.conflict }
            if let pending {
                let prior = try verifiedPending(pending)
                if !prior.receipt && packet.acknowledges == prior.id {
                    // Resume only after this exact packet's authenticated ACK.
                    // The high-water key comes from the validated packet itself.
                    if pending.nonce == nonce, let stamp, let continuation,
                       continuation.packet == prior.id, continuation.stamp == stamp {
                        after = prior.rows.last?.key
                    }
                    sent = prior.sequence
                    lastSent = prior.id
                    for row in prior.rows { agreed[row.key] = row }
                } else {
                    if !prior.receipt { covered = false }
                    // Two edits can race for the same ETag after an idle receipt.
                    // Only an unpublished reservation may lose this race.
                    guard !packet.receipt, packet.acknowledges == lastSent,
                          prior.receipt || (pending.nonce == nonce && !pending.observed && head != nil)
                    else { throw FilmError.conflict }
                }
            } else {
                guard !packet.receipt, packet.acknowledges == lastSent else { throw FilmError.conflict }
            }
            pending = nil
            head = incoming
            if !packet.receipt {
                received = packet.sequence
                lastReceived = packet.id
                receivedRows = packet.rows
                checkpoint = nil
            }
        }

        // Identity, nonce, sequence and ACK checks above always run. In
        // particular, even an identical local file cannot authorize a 404.
        if receivedRows == nil, head != nil, covered {
            checkpoint = stamp
            return (nil, false)
        }
        continuation = nil
        var wrote = false
        if let receivedRows, !receivedRows.isEmpty {
            var shelf = try load(receivedRows)
            for row in receivedRows {
                try Task.checkCancellation()
                let key = row.key
                let local = shelf.rows[key]
                let prior = try agreed[key] ?? baseline(key)
                guard conflicts[key] == nil || conflicts[key] == row else { throw FilmError.conflict }
                if local == row {
                    conflicts[key] = nil
                } else if local == prior && conflicts[key] == nil {
                    try shelf.apply(row)
                } else {
                    var candidate = shelf
                    try candidate.apply(row)
                    if candidate.dirtyPersonal {
                        try candidate.personal.validate(works: Set(candidate.works.values.map(\.id)))
                    }
                    conflicts[key] = row
                }
                agreed[key] = row
            }
            if shelf.changed {
                // The caller's SQLite transaction includes this write, the
                // subsequent outbound scan, and the reservation/ledger write.
                try persist(shelf)
                wrote = true
                if shelf.changedSiblingMetadata {
                    after = nil
                    covered = false
                }
            }
        }
        var rows = [FilmCloudRow]()
        var size = 1024
        var complete = true
        if !covered {
            var lastKey = after
            try scan(after) { row in
                try Task.checkCancellation()
                let key = row.key
                if let lastKey, key <= lastKey { throw FilmError.invalid }
                lastKey = key
                guard conflicts[key] == nil, row != (try agreed[key] ?? baseline(key)) else { return true }
                size += try Self.data(row).count + 1
                if size > FilmCloudFrame.limit || rows.count == FilmCloudFrame.maxRows {
                    guard !rows.isEmpty else { throw FilmError.invalid }
                    complete = false
                    return false
                }
                rows.append(row)
                return true
            }
        }
        // Never persist a pre-commit stamp when this step changed the archive.
        checkpoint = complete && !wrote ? stamp : nil
        let receipt = rows.isEmpty && head != nil
        guard !receipt || receivedRows != nil else { return (nil, false) }
        guard sent < Int.max - 1 else { throw FilmError.invalid }
        let next = FilmCloudFrame(format: FilmCloudFrame.version, from: local, to: peer, id: UUID(),
                                  sequence: receipt ? sent : sent + 1, acknowledges: lastReceived,
                                  receipt: receipt, rows: rows)
        let bytes = try next.encoded()
        pending = Reservation(bytes: bytes, nonce: nonce)
        if !complete {
            continuation = Continuation(packet: next.id, stamp: wrote ? nil : stamp)
        }
        return (bytes, wrote)
    }
}
