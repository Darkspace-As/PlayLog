import Foundation
import BookLogCore
#if os(Linux) && CHECK_BACKUP_LOCK
import Crypto
import TestKDF
#else
import CommonCrypto
import CryptoKit
#endif

/// Immutable suite v1. No algorithm, allocation or iteration parameters come from a file.
/// AAD = version + salt. Combined AES-GCM carries nonce, ciphertext and tag.
/// Each consumer accepts a distinct authenticated header and retains its own file parser.
enum BackupLock {
    enum Failure: Error { case password, unavailable, invalid }
    enum Purpose: Sendable {
        case bundle, gameRelay, bookExchange, filmExchange, bookBackup, filmBackup
        var magic: Data {
            switch self {
            case .bundle: return Data("PlayLogLocked/1\n".utf8)
            case .gameRelay: return Data("GameLogLocked/1\n".utf8)
            case .filmExchange: return Data("FilmLogLocked/1\n".utf8)
            case .filmBackup: return Data("FilmBakLocked/1\n".utf8)
            case .bookBackup: return Data("BookBakLocked/1\n".utf8)
            case .bookExchange: return Data("BookLogLocked/1\n".utf8)
            }
        }
        var maximum: Int {
            switch self {
            case .bundle: return BackupSet.limit + 8192
            case .gameRelay: return MobileTransfer.limit
            case .bookExchange: return BookExchangeFile.maximumBytes
            case .filmExchange: return 8_000_000
            case .bookBackup: return 64_000_000
            case .filmBackup: return 64_000_000 + 42 // FilmLog/1, newline, digest, SQLite
            }
        }

        func recognizes(_ file: Data) -> Bool { file.starts(with: magic) }
    }
    private static let saltBytes = 16
    private static let headerSize = 16 + saltBytes
    private static let overhead = headerSize + 12 + 16
    private static let rounds: UInt32 = 600_000
    static let fileLimit = Purpose.bundle.maximum + overhead

    static func recognizes(_ file: Data) -> Bool { Purpose.bundle.recognizes(file) }

    static func backupPurpose(_ file: Data) -> Purpose? {
        [Purpose.bundle, .bookBackup, .filmBackup].first { $0.recognizes(file) }
    }

    /// Only select an already verified member. A Games export stays in the
    /// original one-member bundle, never the device exchange envelope.
    static func sealMember(_ id: ModuleID, in selection: BackupSet, password: String,
                           digest: (Data) -> Data) throws -> (bytes: Data, filename: String) {
        try Task.checkCancellation()
        guard let member = selection.items.first(where: { $0.id == id }) else { throw Failure.invalid }
        switch id {
        case .books:
            return (try seal(member.bytes, password: password, for: .bookBackup), "BookLog.bookloglock")
        case .film:
            return (try seal(member.bytes, password: password, for: .filmBackup), "FilmLog-backup.filmloglock")
        case .games:
            var single = selection
            for other in selection.items where other.id != id { single.remove(other.id) }
            let package = try single.encode(digest: digest)
            return (try seal(package, password: password), "PlayLog-games.playloglock")
        case .music:
            throw Failure.invalid
        }
    }

    /// In-memory comparison against the ciphertext generated in this session.
    /// It carries no password, pathname, member list or decrypted bytes.
    struct ExportCheck: Sendable {
        let count: Int
        private let expected: Data

        init(_ sealed: Data) throws {
            guard let purpose = BackupLock.backupPurpose(sealed),
                  sealed.count > BackupLock.overhead, sealed.count <= purpose.maximum + BackupLock.overhead
            else { throw Failure.invalid }
            try Task.checkCancellation()
            count = sealed.count
            expected = Data(SHA256.hash(data: sealed))
            try Task.checkCancellation()
        }

        func verify(_ file: StableBackupFile) throws {
            var hash = SHA256()
            var length = 0
            try file.consume { chunk in
                length += chunk.count
                guard length <= count else { throw BackupSet.Invalid.checksum }
                hash.update(data: chunk)
            }
            guard length == count, Data(hash.finalize()) == expected else { throw BackupSet.Invalid.checksum }
        }
    }

    static func validPassword(_ value: String) -> Bool {
        let normalized = value.precomposedStringWithCanonicalMapping
        return normalized.utf8.count <= 1024 && normalized.count >= 12 &&
               !normalized.contains("\0") && !normalized.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func derive(_ password: String, salt: Data) throws -> SymmetricKey {
        guard validPassword(password) else { throw Failure.password }
        try Task.checkCancellation()
        let normalized = password.precomposedStringWithCanonicalMapping
        let length = normalized.utf8.count
        var key = [UInt8](repeating: 0, count: 32)
        defer { _ = key.withUnsafeMutableBytes { $0.initializeMemory(as: UInt8.self, repeating: 0) } }
        let ok = normalized.withCString { bytes in
            #if os(Linux) && CHECK_BACKUP_LOCK
            return PKCS5_PBKDF2_HMAC(bytes, Int32(length), Array(salt), Int32(saltBytes),
                                     Int32(rounds), EVP_sha256(), 32, &key) == 1
            #else
            return CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), bytes, length, Array(salt),
                saltBytes, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), rounds, &key, 32) == kCCSuccess
            #endif
        }
        guard ok else { throw Failure.unavailable }
        try Task.checkCancellation()
        return SymmetricKey(data: key)
    }

    static func seal(_ package: Data, password: String, for purpose: Purpose = .bundle) throws -> Data {
        guard !package.isEmpty, package.count <= purpose.maximum else { throw Failure.invalid }
        let salt = SymmetricKey(size: .bits128).withUnsafeBytes { Data($0) }
        let header = purpose.magic + salt
        let key = try derive(password, salt: salt)
        let box = try AES.GCM.seal(package, using: key, authenticating: header)
        guard let combined = box.combined else { throw Failure.unavailable }
        try Task.checkCancellation()
        return header + combined
    }

    static func open(_ file: Data, password: String, for purpose: Purpose = .bundle) throws -> Data {
        guard file.count > overhead, file.count <= purpose.maximum + overhead, purpose.recognizes(file) else { throw Failure.invalid }
        let header = Data(file.prefix(headerSize))
        let key = try derive(password, salt: Data(header.suffix(saltBytes)))
        // Use a zero-based buffer even when the input is a slice.
        let plaintext: Data
        do {
            let box = try AES.GCM.SealedBox(combined: Data(file.dropFirst(headerSize)))
            plaintext = try AES.GCM.open(box, using: key, authenticating: header)
        } catch { throw Failure.invalid }
        try Task.checkCancellation()
        return plaintext
    }
}
