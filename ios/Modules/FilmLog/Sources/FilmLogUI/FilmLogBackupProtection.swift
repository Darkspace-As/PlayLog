import Foundation
import FilmLogCore
#if canImport(CryptoKit)
import CryptoKit
#endif

#if os(iOS)
import SwiftUI

private enum FilmBackupProtectionKey: EnvironmentKey {
    static let defaultValue: FilmLogBackupProtection? = nil
}

public extension EnvironmentValues {
    var filmLogBackupProtection: FilmLogBackupProtection? {
        get { self[FilmBackupProtectionKey.self] }
        set { self[FilmBackupProtectionKey.self] = newValue }
    }
}
#endif

/// The application shell owns authenticated encryption and key derivation.
/// FilmLog accepts only the dedicated film backup purpose, never a cloud
/// mailbox or a generic multi-app backup. Passwords are not stored.
public struct FilmLogBackupProtection: Sendable {
    public let seal: @Sendable (Data, String) throws -> Data
    public let open: @Sendable (Data, String) throws -> Data
    public let recognizes: @Sendable (Data) -> Bool
    public let validPassword: @Sendable (String) -> Bool

    public init(seal: @escaping @Sendable (Data, String) throws -> Data,
                open: @escaping @Sendable (Data, String) throws -> Data,
                recognizes: @escaping @Sendable (Data) -> Bool,
                validPassword: @escaping @Sendable (String) -> Bool) {
        self.seal = seal
        self.open = open
        self.recognizes = recognizes
        self.validPassword = validPassword
    }

    func accepted(_ input: String) -> String? {
        let value = input.precomposedStringWithCanonicalMapping
        guard value.utf8.count <= 1024, value.count >= 12, !value.contains("\0"),
              !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              validPassword(value) else { return nil }
        return value
    }

    public func protectBackup(_ data: Data, password: String, confirmation: String) async throws -> Data {
        guard let key = accepted(password), key == confirmation.precomposedStringWithCanonicalMapping,
              try FilmBackupFile.format(data) == .portable else { throw FilmError.invalid }
        return try await FilmBackupFile.worker {
            let result = try seal(data, key)
            guard result.count == data.count + FilmBackupFile.overhead,
                  try FilmBackupFile.format(result) == .locked, recognizes(result) else { throw FilmError.invalid }
            return result
        }
    }

    public func unlockBackup(_ data: Data, password: String) async throws -> Data {
        guard let key = accepted(password), try FilmBackupFile.format(data) == .locked,
              recognizes(data) else { throw FilmError.invalid }
        return try await FilmBackupFile.worker {
            let result = try open(data, key)
            guard result.count == data.count - FilmBackupFile.overhead,
                  try FilmBackupFile.format(result) == .portable else { throw FilmError.invalid }
            return result
        }
    }
}

enum FilmBackupFile {
    enum Format { case locked, portable, legacy }
    static let magic = Data("FilmLog/1\n".utf8)
    static let protectedMagic = Data("FilmBakLocked/1\n".utf8)
    static let sqlite = Data("SQLite format 3\0".utf8)
    static let databaseLimit = FilmBackupInspector.maximumBytes
    static let portableLimit = databaseLimit + magic.count + 32
    static let overhead = 60
    static let maximumBytes = portableLimit + overhead

    static func format(_ bytes: Data) throws -> Format {
        if bytes.starts(with: protectedMagic) {
            guard (100 + magic.count + 32 + overhead...maximumBytes).contains(bytes.count) else { throw FilmError.invalid }
            return .locked
        }
        if bytes.starts(with: magic) {
            guard (100 + magic.count + 32...portableLimit).contains(bytes.count),
                  bytes.dropFirst(magic.count + 32).starts(with: sqlite) else { throw FilmError.invalid }
            return .portable
        }
        guard (100...databaseLimit).contains(bytes.count), bytes.starts(with: sqlite) else { throw FilmError.invalid }
        return .legacy
    }

    /// Scoped file reads stay bounded even if a file provider changes the
    /// content after reporting its size. Never interpret a partial read as EOF.
    static func read(_ url: URL, ceiling: Int = maximumBytes) throws -> Data {
        guard url.isFileURL, (1...maximumBytes).contains(ceiling) else { throw FilmError.invalid }
        #if os(iOS)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #endif
        let resource = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard resource.isRegularFile == true, resource.isSymbolicLink != true,
              let size = resource.fileSize, (1...ceiling).contains(size) else { throw FilmError.invalid }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        data.reserveCapacity(size)
        while data.count < size {
            try Task.checkCancellation()
            guard let chunk = try handle.read(upToCount: min(262_144, size - data.count)), !chunk.isEmpty else {
                throw FilmError.invalid
            }
            data.append(chunk)
        }
        guard try handle.read(upToCount: 1)?.isEmpty != false else { throw FilmError.invalid }
        return data
    }

    static func worker<T>(_ operation: @escaping @Sendable () throws -> T) async throws -> T {
        try Task.checkCancellation()
        let task = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let value = try operation()
            try Task.checkCancellation()
            return value
        }
        let result = try await withTaskCancellationHandler(operation: {
            try await task.value
        }, onCancel: { task.cancel() })
        try Task.checkCancellation()
        return result
    }

    #if canImport(CryptoKit)
    static func wrap(_ database: Data) throws -> Data {
        guard try format(database) == .legacy else { throw FilmError.invalid }
        var result = Data()
        result.reserveCapacity(database.count + magic.count + 32)
        result.append(magic)
        result.append(contentsOf: SHA256.hash(data: database))
        result.append(database)
        return result
    }

    static func inspect(_ data: Data, profile: UUID, allowLegacy: Bool) throws -> FilmRestorePlan {
        switch try format(data) {
        case .portable:
            let body = data.dropFirst(magic.count)
            let database = body.dropFirst(32)
            guard body.prefix(32).elementsEqual(SHA256.hash(data: database)) else { throw FilmError.invalid }
            return try FilmRestorePlan(bytes: database, profile: profile)
        case .legacy where allowLegacy:
            return try FilmRestorePlan(bytes: data, profile: profile)
        default:
            throw FilmError.invalid
        }
    }
    #endif
}
