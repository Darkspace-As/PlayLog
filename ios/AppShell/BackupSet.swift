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

    enum Invalid: Error { case size, format, duplicate, checksum, book, film, game }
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
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        try body(dir)
    }

    mutating func append(_ data: Data, checks: Checks) throws {
        guard !data.isEmpty, data.count <= Self.limit - byteCount else { throw Invalid.size }
        try Task.checkCancellation()
        let id: ModuleID
        let film = Data("FilmLog/1\n".utf8)
        if data.starts(with: Data("BOOKLOG1\n".utf8)) {
            try Self.withStaging { dir in
                let url = dir.appendingPathComponent("BookLog.booklogbackup")
                try data.write(to: url, options: .withoutOverwriting)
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
                try snapshot.write(to: url, options: .withoutOverwriting)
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
        let attrs = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard attrs.isRegularFile == true, attrs.isSymbolicLink != true, let size = attrs.fileSize,
              size > 0, size <= maximum else { throw Invalid.size }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var bytes = Data()
        bytes.reserveCapacity(size)
        while bytes.count < size {
            try Task.checkCancellation()
            guard let chunk = try handle.read(upToCount: min(size - bytes.count, 1_048_576)),
                  !chunk.isEmpty else { throw Invalid.size }
            bytes.append(chunk)
        }
        guard try handle.read(upToCount: 1)?.isEmpty != false else { throw Invalid.size }
        return bytes
    }

    func encode(digest: (Data) -> Data) throws -> Data {
        guard !items.isEmpty else { throw Invalid.format }
        let receipts = items.map { Receipt(module: $0.id.rawValue, count: $0.bytes.count, sha256: digest($0.bytes)) }
        let header = try JSONEncoder().encode(receipts)
        guard header.count <= 4096 else { throw Invalid.size }
        var data = Self.magic
        data.append(UInt8(header.count >> 8))
        data.append(UInt8(truncatingIfNeeded: header.count))
        data.append(header)
        for item in items { data.append(item.bytes) }
        return data
    }

    static func inspect(_ input: Data, checks: Checks) throws -> Self {
        guard input.count <= limit + 8192, input.starts(with: magic) else { throw Invalid.format }
        var bytes = input.dropFirst(magic.count)
        guard bytes.count >= 2 else { throw Invalid.format }
        let length = Int(bytes.removeFirst()) * 256 + Int(bytes.removeFirst())
        guard (1...4096).contains(length), length <= bytes.count else { throw Invalid.size }
        let receipts = try JSONDecoder().decode([Receipt].self, from: Data(bytes.prefix(length)))
        guard (1...3).contains(receipts.count) else { throw Invalid.format }
        bytes = bytes.dropFirst(length)
        var value = Self()
        for receipt in receipts {
            guard receipt.count > 0, receipt.count <= bytes.count else { throw Invalid.size }
            let data = Data(bytes.prefix(receipt.count))
            guard receipt.sha256 == checks.digest(data) else { throw Invalid.checksum }
            try value.append(data, checks: checks)
            guard value.items.last?.id.rawValue == receipt.module else { throw Invalid.format }
            bytes = bytes.dropFirst(receipt.count)
        }
        guard bytes.isEmpty else { throw Invalid.format }
        return value
    }
}
