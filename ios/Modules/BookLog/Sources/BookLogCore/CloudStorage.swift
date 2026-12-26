import Foundation

public enum BookCloudStorageIssue: Error, Equatable, Sendable {
    case insufficient, unavailable
}

/// Local-only estimate. Do not log or transmit disk capacity or a derived value.
enum BookCloudStorage {
    typealias Capacity = @Sendable (URL) throws -> UInt64

    static func available(_ url: URL) throws -> UInt64 {
        guard let attributes = try? FileManager.default.attributesOfFileSystem(forPath: url.path),
              let bytes = attributes[.systemFreeSize] as? NSNumber, bytes.int64Value >= 0
        else { throw BookCloudStorageIssue.unavailable }
        return bytes.uint64Value
    }

    /// Only count files concurrently needed in the destination volume.
    /// No historical copies are candidates for reclamation.
    static func preflight(bytes: UInt64, copies: UInt64, directory: URL,
                          available: Capacity) throws {
        try Task.checkCancellation()
        let margin: UInt64 = 8 * 1024 * 1024
        guard (1...5).contains(copies), bytes > 0,
              bytes <= (UInt64.max - margin) / copies else { throw BookCloudStorageIssue.unavailable }
        guard try available(directory) >= bytes * copies + margin else { throw BookCloudStorageIssue.insufficient }
    }

    static func needed(pages: UInt64, pageSize: UInt64, incoming: Int, receipt: Int) throws -> UInt64 {
        guard pages > 0, pages <= UInt64(UInt32.max), (512...65_536).contains(pageSize),
              (0...BookExchangeFile.maximumBytes).contains(incoming),
              (0...BookExchangeFile.maximumBytes).contains(receipt)
        else { throw BookCloudStorageIssue.unavailable }
        // Online backup creates one new database. VACUUM of that copy may
        // temporarily need two more. Those files close before the live write.
        let database = pages * pageSize
        let working = max(16 * 1024 * 1024, UInt64(incoming) * 4 + UInt64(receipt) * 2)
        return database + max(database * 2, working) + 8 * 1024 * 1024
    }
}

extension ReedenStore {
    /// Page counts include committed WAL data omitted by the base file size.
    private func databaseShape() throws -> (pages: UInt64, size: UInt64) {
        func scalar(_ pragma: String) throws -> UInt64 {
            guard let value = try rows(pragma, [], { int($0, 0) }).first ?? nil, value > 0
            else { throw BookCloudStorageIssue.unavailable }
            return UInt64(value)
        }
        try Task.checkCancellation()
        let pages = try scalar("PRAGMA page_count"), size = try scalar("PRAGMA page_size")
        guard pages <= UInt64(UInt32.max), (512...65_536).contains(size) else { throw BookCloudStorageIssue.unavailable }
        return (pages, size)
    }

    func checkBackupStorage(directory: URL, available: BookCloudStorage.Capacity) throws {
        let shape = try databaseShape()
        try BookCloudStorage.preflight(bytes: shape.pages * shape.size, copies: 3,
                                       directory: directory, available: available)
    }

    func checkCloudStorage(incoming: Int, preview: BookExchangePreview? = nil, available: BookCloudStorage.Capacity) throws {
        let shape = try databaseShape()
        let receipt = try preview.map { try BookExchangeFile.encode($0.cursor).count } ?? 0
        let required = try BookCloudStorage.needed(pages: shape.pages, pageSize: shape.size,
                                                  incoming: incoming, receipt: receipt)
        let directory = URL(fileURLWithPath: archivePath).deletingLastPathComponent()
        guard try available(directory) >= required else { throw BookCloudStorageIssue.insufficient }
    }

    /// The settings page can warn about the minimum space for a new copy.
    /// The worker checks again with the actual message and receipt sizes.
    public func cloudStorageWarning() throws -> BookCloudStorageIssue? {
        do {
            try checkCloudStorage(incoming: 0, available: { try BookCloudStorage.available($0) })
            return nil
        } catch let issue as BookCloudStorageIssue { return issue }
    }
}
