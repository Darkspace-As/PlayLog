import Foundation
import BookLogCore
import FilmLogCore

/// The shell transports opaque, already exported files. Only each module can restore them.
struct BackupSet {
    struct Item: Identifiable {
        let id: ModuleID
        let bytes: Data
        var filename: String {
            switch id {
            case .games: return "PlayLog.json"
            case .books: return "BookLog.booklogbackup"
            case .film: return "FilmLog-backup.filmlog"
            case .music: return "Unsupported"
            }
        }
    }

    enum Invalid: Error, Equatable { case size, format, duplicate, checksum, book, film, game, changed }
    struct Checks {
        let digest: (Data) -> Data
        let verifyTransfer: (Data) throws -> Void
    }
    private static let magic = Data("PlayLogSet/1\n".utf8)
    static let limit = 64_000_000
    private(set) var items: [Item] = []

    private struct Receipt: Codable {
        let module: String
        let count: Int
        let sha256: Data
    }
    var byteCount: Int { items.reduce(0) { $0 + $1.bytes.count } }
    mutating func remove(_ id: ModuleID) { items.removeAll { $0.id == id } }

    /// Validate copies only. No module's active store, sidecar, account or credentials are opened.
    private static func withStaging(_ body: (URL) throws -> Void) throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        var attributes: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        #if os(iOS)
        attributes[.protectionKey] = FileProtectionType.complete
        #endif
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: attributes)
        defer { try? fm.removeItem(at: dir) }
        try body(dir)
    }

    private static func stage(_ data: Data, at url: URL) throws {
        var options: Data.WritingOptions = .withoutOverwriting
        #if os(iOS)
        options.insert(.completeFileProtection)
        #endif
        try data.write(to: url, options: options)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }

    mutating func append(_ data: Data, checks: Checks) throws {
        guard !data.isEmpty, data.count <= Self.limit - byteCount else { throw Invalid.size }
        try Task.checkCancellation()
        let id: ModuleID
        let film = Data("FilmLog/1\n".utf8)
        if data.starts(with: Data("BOOKLOG1\n".utf8)) {
            try Self.withStaging { dir in
                let url = dir.appendingPathComponent("BookLog.booklogbackup")
                try Self.stage(data, at: url)
                do {
                    let raw = try PortableBackup.unpack(url, directory: dir)
                    try Task.checkCancellation()
                    _ = try ReedenStore.stageSnapshot(from: raw, directory: dir)
                } catch is CancellationError { throw CancellationError() }
                catch { throw Invalid.book }
            }
            id = .books
        } else if data.starts(with: film) {
            let body = data.dropFirst(film.count)
            guard body.count > 32 else { throw Invalid.format }
            let snapshot = Data(body.dropFirst(32))
            guard Data(body.prefix(32)) == checks.digest(snapshot) else { throw Invalid.checksum }
            try Self.withStaging { dir in
                let url = dir.appendingPathComponent("FilmLog.sqlite")
                try Self.stage(snapshot, at: url)
                do { _ = try FilmBackupInspector.inspect(url: url) }
                catch { throw Invalid.film }
            }
            id = .film
        } else {
            guard data.count <= 24_000_000 else { throw Invalid.size }
            do { try checks.verifyTransfer(data) }
            catch { throw Invalid.game }
            id = .games
        }
        try Task.checkCancellation()
        guard !items.contains(where: { $0.id == id }) else { throw Invalid.duplicate }
        items.append(Item(id: id, bytes: data))
    }

    /// Return the complete new selection or throw. A failed batch cannot erase an earlier pick.
    func adding(_ urls: [URL], split: Bool, checks: Checks,
                read: (URL, Int) throws -> Data) throws -> Self {
        guard (1...3).contains(urls.count), !split || urls.count == 1 else { throw Invalid.format }
        var result = self
        for url in urls {
            try Task.checkCancellation()
            let data = try read(url, Self.limit - result.byteCount + (split ? 8192 : 0))
            try Task.checkCancellation()
            if split {
                let unpacked = try Self.inspect(data, checks: checks)
                guard unpacked.byteCount <= Self.limit - byteCount else { throw Invalid.size }
                let ids = Set(items.map(\.id))
                guard !unpacked.items.contains(where: { ids.contains($0.id) }) else { throw Invalid.duplicate }
                result.items.append(contentsOf: unpacked.items)
            } else {
                try result.append(data, checks: checks)
            }
        }
        return result
    }

    static func readFile(_ url: URL, maximum: Int) throws -> Data {
        try StableBackupFile(url, maximum: maximum).read()
    }

    func encode(digest: (Data) -> Data) throws -> Data {
        guard !items.isEmpty else { throw Invalid.format }
        let receipts = try items.map { item in
            try Task.checkCancellation()
            let hash = digest(item.bytes)
            guard hash.count == 32 else { throw Invalid.checksum }
            return Receipt(module: item.id.rawValue, count: item.bytes.count, sha256: hash)
        }
        let header = try JSONEncoder().encode(receipts)
        guard header.count <= 4096 else { throw Invalid.size }
        var data = Self.magic
        data.append(UInt8(header.count >> 8))
        data.append(UInt8(truncatingIfNeeded: header.count))
        data.append(header)
        data.reserveCapacity(data.count + byteCount)
        for item in items {
            try Task.checkCancellation()
            data.append(item.bytes)
        }
        return data
    }

    struct Review: Identifiable {
        struct Row: Identifiable {
            let id: ModuleID
            let count: Int
            let failure: Invalid?
        }

        let id = UUID()
        let rows: [Row]
        fileprivate let verified: BackupSet
        var validIDs: Set<ModuleID> { Set(verified.items.map(\.id)) }

        func conflicts(in previous: BackupSet) -> Set<ModuleID> {
            validIDs.intersection(previous.items.map(\.id))
        }

        func identical(in previous: BackupSet) -> Set<ModuleID> {
            Set(verified.items.compactMap { incoming in
                previous.items.contains(where: { $0.id == incoming.id && $0.bytes == incoming.bytes }) ? incoming.id : nil
            })
        }

        /// Replacement affects only this temporary selection. Require exact approval of all collisions.
        func adding(_ chosen: Set<ModuleID>, to previous: BackupSet, replacing: Set<ModuleID> = []) throws -> BackupSet {
            guard !chosen.isEmpty, chosen.isSubset(of: validIDs) else { throw Invalid.format }
            guard chosen.intersection(conflicts(in: previous)) == replacing else { throw Invalid.duplicate }
            var updated = previous
            for id in replacing { updated.remove(id) }
            for item in verified.items where chosen.contains(item.id) {
                guard item.bytes.count <= BackupSet.limit - updated.byteCount else { throw Invalid.size }
                updated.items.append(item)
            }
            return updated
        }
    }

    /// A standalone encrypted book archive has no bundle manifest. Check its
    /// original portable format before offering the same replacement review.
    static func reviewBook(_ input: Data, checks: Checks) throws -> Review {
        guard input.starts(with: Data("BOOKLOG1\n".utf8)) else { throw Invalid.book }
        var verified = Self()
        try verified.append(input, checks: checks)
        return Review(rows: [.init(id: .books, count: input.count, failure: nil)], verified: verified)
    }

    static func reviewFilm(_ input: Data, checks: Checks) throws -> Review {
        guard input.starts(with: Data("FilmLog/1\n".utf8)) else { throw Invalid.film }
        var verified = Self()
        try verified.append(input, checks: checks)
        return Review(rows: [.init(id: .film, count: input.count, failure: nil)], verified: verified)
    }

    /// The entire manifest and all boundaries must be trustworthy before presenting any rows.
    /// A member with a damaged checksum or incompatible content is never offered for export.
    static func review(_ input: Data, checks: Checks) throws -> Review {
        guard input.count <= limit + 8192, input.starts(with: magic) else { throw Invalid.format }
        try Task.checkCancellation()
        var bytes = input.dropFirst(magic.count)
        guard bytes.count >= 2 else { throw Invalid.format }
        let length = Int(bytes.removeFirst()) * 256 + Int(bytes.removeFirst())
        guard (1...4096).contains(length), length <= bytes.count else { throw Invalid.size }
        let header = Data(bytes.prefix(length))
        guard let raw = try? JSONSerialization.jsonObject(with: header) as? [[String: Any]],
              (1...3).contains(raw.count),
              raw.allSatisfy({ Set($0.keys) == ["module", "count", "sha256"] }),
              // V1 contains only module IDs, integers and base64. No legal value contains a colon.
              // Reject duplicate keys before Foundation decoders can silently pick different values.
              header.filter({ $0 == 0x3a }).count == 3 * raw.count,
              let receipts = try? JSONDecoder().decode([Receipt].self, from: header),
              raw.count == receipts.count else { throw Invalid.format }
        bytes = bytes.dropFirst(length)
        var seen = Set<ModuleID>()
        var remaining = bytes.count
        guard remaining <= limit else { throw Invalid.size }
        let members = try receipts.map { receipt -> (ModuleID, Receipt) in
            guard let module = ModuleID(rawValue: receipt.module),
                  ModuleDescriptor.installed.contains(where: { $0.id == module }),
                  receipt.sha256.count == 32 else { throw Invalid.format }
            guard seen.insert(module).inserted else { throw Invalid.duplicate }
            guard receipt.count > 0, receipt.count <= remaining else { throw Invalid.size }
            remaining -= receipt.count
            return (module, receipt)
        }
        guard remaining == 0 else { throw Invalid.format }

        var verified = Self()
        var rows = [Review.Row]()
        for (module, receipt) in members {
            try Task.checkCancellation()
            let data = Data(bytes.prefix(receipt.count))
            bytes = bytes.dropFirst(receipt.count)
            var failure: Invalid?
            if receipt.sha256 != checks.digest(data) {
                failure = .checksum
            } else {
                var candidate = Self()
                do { try candidate.append(data, checks: checks) }
                catch let invalid as Invalid { failure = invalid }
                if let item = candidate.items.first {
                    guard item.id == module else { throw Invalid.format }
                    verified.items.append(item)
                }
            }
            rows.append(Review.Row(id: module, count: receipt.count, failure: failure))
        }
        try Task.checkCancellation()
        return Review(rows: rows, verified: verified)
    }

    /// Existing callers keep all-or-nothing semantics.
    static func inspect(_ input: Data, checks: Checks) throws -> Self {
        let report = try review(input, checks: checks)
        if let error = report.rows.compactMap(\.failure).first { throw error }
        return report.verified
    }
}
