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
    package let local: FilmCloudRow?
    package let remote: FilmCloudRow
    package var previous = false
}

package struct FilmCloudStatus {
    package let local: UUID
    package let peer: UUID?
    package let conflicts: [FilmCloudConflict]
    package let previous: FilmCloudConflict?
    package let titles: [String: String]
    package let sent: Int
    package let received: Int
    package let waiting: Bool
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

struct FilmCloudState: Codable {
    struct Reservation: Codable {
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
    var agreed: [String: FilmCloudRow] = [:]
    var conflicts: [String: FilmCloudRow] = [:]
    // Keep the most recent displaced version locally. No choice history,
    // conflict metadata or device identity is part of a business row.
    var previous: FilmCloudRow?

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
    mutating func step(incoming: Data?, shelf: inout FilmCloudShelf) throws -> Data? {
        guard let peer, let nonce else { throw FilmError.conflict }
        var reply = false
        if let bytes = incoming, bytes == pending?.bytes {
            let own = try FilmCloudFrame.read(bytes)
            pending?.observed = true
            guard own.receipt else { return nil }
            pending = nil
            head = bytes
        } else if incoming == head {
            if let pending {
                guard pending.nonce == nonce, !pending.observed else { throw FilmError.conflict }
                return pending.bytes
            }
            if incoming == nil && local.uuidString > peer.uuidString { return nil }
        } else {
            guard let incoming else { throw FilmError.conflict }
            let packet = try FilmCloudFrame.read(incoming)
            guard packet.from == peer, packet.to == local, packet.id != lastReceived,
                  packet.sequence == received + (packet.receipt ? 0 : 1),
                  head != nil || pending != nil || peer.uuidString < local.uuidString
            else { throw FilmError.conflict }
            if let pending {
                let prior = try FilmCloudFrame.read(pending.bytes)
                if !prior.receipt && packet.acknowledges == prior.id {
                    sent = prior.sequence
                    lastSent = prior.id
                    for row in prior.rows { agreed[row.key] = row }
                } else {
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
                reply = true
                for row in packet.rows {
                    try Task.checkCancellation()
                    let key = row.key
                    let local = shelf.rows[key]
                    if local == row {
                        conflicts[key] = nil
                    } else if local == agreed[key] && conflicts[key] == nil {
                        try shelf.apply(row)
                    } else {
                        // Do not replace a still unreviewed alternative. The newer
                        // packet remains in the mailbox until review and retry.
                        guard conflicts[key] == nil || conflicts[key] == row else { throw FilmError.conflict }
                        // Validate the candidate even if the user has not yet
                        // chosen it. Never ACK a malformed conflicting version.
                        var candidate = shelf
                        try candidate.apply(row)
                        if candidate.dirtyPersonal {
                            try candidate.personal.validate(works: Set(candidate.works.values.map(\.id)))
                        }
                        conflicts[key] = row
                    }
                    agreed[key] = row
                }
            }
        }

        var rows = [FilmCloudRow]()
        var size = 1024
        for key in shelf.rows.keys.sorted() {
            guard let row = shelf.rows[key], row != agreed[key], conflicts[key] == nil else { continue }
            try Task.checkCancellation()
            size += try Self.data(row).count + 1
            if size > FilmCloudFrame.limit {
                guard !rows.isEmpty else { throw FilmError.invalid }
                break
            }
            rows.append(row)
            if rows.count == FilmCloudFrame.maxRows { break }
        }
        let receipt = rows.isEmpty && head != nil
        guard !receipt || reply else { return nil }
        guard sent < Int.max - 1 else { throw FilmError.invalid }
        let next = FilmCloudFrame(format: FilmCloudFrame.version, from: local, to: peer, id: UUID(),
                                  sequence: receipt ? sent : sent + 1, acknowledges: lastReceived,
                                  receipt: receipt, rows: rows)
        let bytes = try next.encoded()
        pending = Reservation(bytes: bytes, nonce: nonce)
        return bytes
    }
}
