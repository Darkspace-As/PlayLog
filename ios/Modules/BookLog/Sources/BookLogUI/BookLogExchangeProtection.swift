import Foundation
import BookLogCore

/// The host owns the envelope format and key derivation. BookLog only accepts
/// a recognized, bounded envelope and never falls back to plaintext on error.
public struct BookLogExchangeProtection: Sendable {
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

    static let maximumBytes = BookExchangeFile.maximumBytes + 80

    func accepted(_ input: String) -> String? {
        let password = input.precomposedStringWithCanonicalMapping
        guard password.utf8.count <= 1024, password.count >= 12,
              !password.utf8.contains(0),
              !password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              validPassword(password) else { return nil }
        return password
    }

    func protectedData(_ input: Data, password: String, confirmation: String) async throws -> Data {
        guard let normalized = accepted(password),
              normalized == confirmation.precomposedStringWithCanonicalMapping,
              !input.isEmpty, input.count <= BookExchangeFile.maximumBytes else {
            throw BookExchangeError.invalidFile
        }
        return try await process {
            let result = try seal(input, normalized)
            guard !result.isEmpty, result.count <= input.count + 80, result != input,
                  recognizes(result) else { throw BookExchangeError.invalidFile }
            return result
        }
    }

    func unlocked(_ input: Data, password: String) async throws -> Data {
        guard input.count <= Self.maximumBytes, recognizes(input),
              let normalized = accepted(password) else { throw BookExchangeError.invalidFile }
        return try await process {
            let result = try open(input, normalized)
            guard !result.isEmpty, result.count <= BookExchangeFile.maximumBytes else {
                throw BookExchangeError.invalidFile
            }
            return result
        }
    }

    func protectBackup(_ source: TemporaryBookBackup, password: String, confirmation: String) async throws -> TemporaryBookBackup {
        guard let normalized = accepted(password), normalized == confirmation.precomposedStringWithCanonicalMapping,
              !source.isProtected else { throw ReedenError.invalidArchive }
        guard source.bytes <= BookBackupEnvelope.limit else { throw ReedenError.sizeLimit }
        let sealed = try await process {
            let data = try BoundedLocalFile.read(source.file, maxBytes: BookBackupEnvelope.limit)
            guard data.count == source.bytes, data.starts(with: BookBackupEnvelope.portableHeader)
            else { throw ReedenError.invalidArchive }
            let envelope = try seal(data, normalized)
            guard envelope.count == data.count + BookBackupEnvelope.overhead,
                  envelope.starts(with: BookBackupEnvelope.header), recognizes(envelope)
            else { throw ReedenError.invalidArchive }
            return envelope
        }
        return try source.protectedCopy(sealed, directory: FileManager.default.temporaryDirectory)
    }

    func unlockBackup(_ envelope: Data, password: String) async throws -> Data {
        guard let normalized = accepted(password), envelope.count > BookBackupEnvelope.overhead,
              envelope.count <= BookBackupEnvelope.limit + BookBackupEnvelope.overhead,
              envelope.starts(with: BookBackupEnvelope.header), recognizes(envelope)
        else { throw ReedenError.invalidArchive }
        return try await process {
            let data = try open(envelope, normalized)
            guard data.count == envelope.count - BookBackupEnvelope.overhead,
                  data.starts(with: BookBackupEnvelope.portableHeader) else { throw ReedenError.invalidArchive }
            return data
        }
    }

    private func process(_ operation: @escaping @Sendable () throws -> Data) async throws -> Data {
        try Task.checkCancellation()
        let job = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let bytes = try operation()
            try Task.checkCancellation()
            return bytes
        }
        let bytes = try await withTaskCancellationHandler {
            try await job.value
        } onCancel: {
            job.cancel()
        }
        try Task.checkCancellation()
        return bytes
    }
}

#if os(iOS)
import SwiftUI

private struct BookLogExchangeProtectionKey: EnvironmentKey {
    static let defaultValue: BookLogExchangeProtection? = nil
}

private struct BookLogBackupProtectionKey: EnvironmentKey {
    static let defaultValue: BookLogExchangeProtection? = nil
}

public extension EnvironmentValues {
    /// Dedicated BOOKLOG1 key purpose. Never fall back to the sync provider.
    var bookLogBackupProtection: BookLogExchangeProtection? {
        get { self[BookLogBackupProtectionKey.self] }
        set { self[BookLogBackupProtectionKey.self] = newValue }
    }

    var bookLogExchangeProtection: BookLogExchangeProtection? {
        get { self[BookLogExchangeProtectionKey.self] }
        set { self[BookLogExchangeProtectionKey.self] = newValue }
    }
}
#endif
