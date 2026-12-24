import Foundation
import CZlib
#if canImport(CryptoKit)
import CryptoKit
#elseif os(Linux)
import Glibc
#endif

public enum BookExchangeError: Error, Equatable, Sendable {
    case invalidFile, tooLarge, wrongPair, unexpectedTurn, repeatedFile, invalidHistory, unresolved, stale, held, unavailable, cannotResend, parallelRounds
}

public enum BookExchangeChoice: String, CaseIterable, Sendable {
    case keepLocal, acceptPeer, keepBothNotes
}

public enum BookExchangeKind: String, CaseIterable, Codable, Sendable {
    case work, edition, round, entry, position, note, favorite

    public var label: String {
        switch self {
        case .work: return "作品"
        case .edition: return "版本"
        case .round: return "阅读轮次"
        case .entry: return "手工记录"
        case .position: return "阅读位置"
        case .note: return "个人笔记"
        case .favorite: return "收藏"
        }
    }

    var deletable: Bool { self == .entry || self == .position || self == .note || self == .favorite }
    var columns: [String] {
        switch self {
        case .work: return ["title", "author"]
        case .edition: return ["work_id", "label", "format", "isbn", "publisher"]
        case .round: return ["edition_id", "number", "started", "ended", "state"]
        case .entry: return ["run_id", "day", "zone", "seconds", "words", "progress"]
        case .position: return ["page", "chapter"]
        case .note: return ["work_id", "kind", "title", "body", "created", "modified", "revision"]
        case .favorite: return []
        }
    }
}

public struct BookExchangeStatus: Equatable, Sendable {
    public let turn: Int
    public let waitingForReply: Bool
    public let token: UUID
    /// nil for a manual transfer, false until the sent packet is seen in the mailbox.
    public let cloudReadBack: Bool?
    public let cloudCopyCount: Int
    /// Snapshot at the last send. The next turn rechecks local edits and deletions.
    public let deferredNotes: Int
    public let deferredRecords: Int
}

/// Read-only classification of an already registered packet on this device.
/// It says nothing about delivery to another device or remote availability.
public enum BookExchangeReceiptMatch: Equatable, Sendable {
    case sent(turn: Int)
    case sentBeforeLocalChanges(turn: Int)
    case received(turn: Int)
}

public struct BookExchangeDraft: Sendable, Identifiable {
    public let id: UUID
    public let turn: Int
    public let count: Int
    public let deletions: Int
    public var isResend: Bool { previous == id }
    public var deferredNotes: Int { cursor.deferredNotes ?? 0 }
    public var deferredRecords: Int { cursor.deferredRecords ?? 0 }
    public let data: Data
    let cursor: ExchangeCursor
    let previous: UUID?
    let checkpoint: ImportCheckpoint
}

public struct BookExchangeDifference: Identifiable, Sendable {
    public let id: String
    public let kind: BookExchangeKind
    public let context: String
    public let local: String?
    public let incoming: String?
    public var canKeepBoth: Bool { kind == .note && local != nil && incoming != nil }
    public let needsChoice: Bool
    public internal(set) var alignsRound = false
}

public struct BookExchangePreview: Sendable, Identifiable {
    public let id = UUID()
    public let turn: Int
    public let inserted: Int
    public let updated: Int
    public let deleted: Int
    public let unchanged: Int
    public let differences: [BookExchangeDifference]
    public var conflicts: [BookExchangeDifference] { differences.filter(\.needsChoice) }
    let changes: [ExchangeRecord]
    let localRecordCount: Int
    let localReceiptRoom: Int
    let insertionKeys: Set<String>
    let pendingLocalDeletion: Bool
    let roundAliases: [String: String]
    let cursor: ExchangeCursor
    let checkpoint: ImportCheckpoint
}

public enum BookExchangeReviewFilter: String, CaseIterable, Sendable {
    case all, unresolved, selected, deletions, history, notes
}

public struct BookExchangeReviewSummary: Sendable {
    public fileprivate(set) var choices: [BookExchangeDifference] = []
    public fileprivate(set) var automatic: [BookExchangeDifference] = []
    public fileprivate(set) var matchingChoices = 0
    public fileprivate(set) var matchingAutomatic = 0
    public fileprivate(set) var required = 0
    public fileprivate(set) var unresolved = 0
    public fileprivate(set) var deletions = 0
    public fileprivate(set) var copied = 0
    public fileprivate(set) var kept = 0
    public fileprivate(set) var applied = 0
    public fileprivate(set) var complete = false
}

public extension BookExchangePreview {
    /// Filtering and pagination change visibility only. Calculate confirmation
    /// totals over the entire plan, including hidden deletes and unresolved rows.
    func review(_ filter: BookExchangeReviewFilter, decisions: [String: BookExchangeChoice],
                limit: Int = 100) -> BookExchangeReviewSummary {
        var result = BookExchangeReviewSummary()
        let page = min(max(1, limit), BookExchangeFile.maximumRows)
        for row in differences {
            let choice = decisions[row.id]
            let valid = choice != nil && (choice != .keepBothNotes || row.canKeepBoth)
                && (!row.alignsRound || choice == .acceptPeer)
            if row.needsChoice {
                result.required += 1
                if !valid { result.unresolved += 1 }
                else if choice == .keepLocal { result.kept += 1 }
                else {
                    result.applied += 1
                    if row.incoming == nil { result.deletions += 1 }
                    if choice == .keepBothNotes { result.copied += 1 }
                }
            } else { result.applied += 1 }
            switch filter {
            case .all: break
            case .unresolved: guard row.needsChoice && !valid else { continue }
            case .selected: guard row.needsChoice && valid else { continue }
            case .deletions: guard row.incoming == nil else { continue }
            case .history: guard [.round, .entry, .position].contains(row.kind) else { continue }
            case .notes: guard row.kind == .note else { continue }
            }
            if row.needsChoice {
                result.matchingChoices += 1
                if result.choices.count < page { result.choices.append(row) }
            } else {
                result.matchingAutomatic += 1
                if result.automatic.count < page { result.automatic.append(row) }
            }
        }
        result.complete = result.unresolved == 0 && decisions.count == result.required
        return result
    }
}

public struct BookExchangeResult: Sendable {
    public let applied: Int
    public let kept: Int
    public let copied: Int
    public let recoveryID: String?
}

struct ExchangeCursor: Codable, Sendable {
    static let resource = "booklog:file-exchange:1"
    static let retiredPrefix = "booklog:retired-pair:1:"
    static func retired(_ pair: UUID) throws -> String {
        retiredPrefix + (try BookExchangeFile.fingerprint(Data(pair.uuidString.utf8)))
    }
    let pair: UUID
    let turn: Int
    let token: UUID
    let sent: Bool
    let stamps: [String: String]
    // The outbox contains only record identities and the return token.
    var sentKeys: [String]? = nil
    var replyTo: UUID? = nil
    // Optional so V12.6 receipts still decode. No packet or deleted content is cached.
    var cloudCopies: Int? = nil
    var manualEpoch: UUID? = nil
    var packetStamp: String? = nil
    var outbox: CloudOutbox? = nil
    var deferredNotes: Int? = nil
    var deferredRecords: Int? = nil
    var status: BookExchangeStatus {
        .init(turn: turn, waitingForReply: sent, token: token,
              cloudReadBack: outbox?.readBack, cloudCopyCount: cloudCopies ?? 0,
              deferredNotes: deferredNotes ?? 0, deferredRecords: deferredRecords ?? 0)
    }
    struct CloudOutbox: Codable, Sendable {
        let predecessor: String?
        let consent: UUID
        var readBack = false
    }
}

struct ExchangePacket: Codable, Sendable {
    let pair: UUID
    let turn: Int
    let token: UUID
    let replyTo: UUID?
    let changes: [ExchangeRecord]
}

/// Reuse one formatter only within a single synchronous parse or projection.
/// The bounded cache contains only timestamps already accepted in that pass.
final class ExchangeDateValidation {
    private lazy var formatter = ISO8601DateFormatter()
    private var valid: Set<String> = []

    func contains(_ value: String) -> Bool {
        if valid.contains(value) { return true }
        guard formatter.date(from: value) != nil else { return false }
        if valid.count < 2048 { valid.insert(value) }
        return true
    }
}

struct ExchangeRecord: Codable, Sendable, Equatable {
    let kind: BookExchangeKind
    let id: String
    let fields: [String?]? // nil is an explicit tombstone, [] is a favorite.
    var key: String { kind.rawValue + "|" + id }

    static func tombstone(_ key: String) throws -> Self {
        guard let bar = key.firstIndex(of: "|"), let kind = BookExchangeKind(rawValue: String(key[..<bar])),
              kind.deletable else { throw BookExchangeError.invalidHistory }
        return Self(kind: kind, id: String(key[key.index(after: bar)...]), fields: nil)
    }

    func stamp() throws -> String? {
        guard let fields else { return nil }
        // Local-only fingerprints. Neither the previous note nor its checksum
        // needs to travel in a change packet or be retained after deletion.
        return try BookExchangeFile.fingerprint(BookExchangeFile.encode(fields))
    }

    var display: String? {
        guard let f = fields else { return nil }
        switch kind {
        case .work: return [f[0],f[1]].compactMap { $0 }.joined(separator: " · ")
        case .edition: return f.dropFirst().compactMap { $0 }.joined(separator: " · ")
        case .round: return [f[2], f[3], f[4] == "active" ? "在读" : f[4] == "finished" ? "读完" : "弃读"]
                .compactMap { $0 }.joined(separator: " · ")
        case .entry:
            let words = f[4].map { "\($0) 字" }
            let progress = f[5].flatMap(Int.init).map { String(format: "%.2f%%", Double($0) / 100) }
            return [f[1], f[2], f[3].map { "\($0) 秒" }, words, progress].compactMap { $0 }.joined(separator: " · ")
        case .note:
            let type = f[1] == "quote" ? "摘录" : f[1] == "review" ? "书评" : "笔记"
            return [type, f[2], f[3]].compactMap { $0 }.joined(separator: "\n")
        case .position: return [f[0].map { "第 \($0) 页" },f[1]].compactMap { $0 }.joined(separator: " · ")
        case .favorite: return "已收藏"
        }
    }

    var parent: String? {
        guard let f = fields else { return nil }
        switch kind {
        case .work: return nil
        case .edition, .note: return f[0].map { "work|" + $0 }
        case .round: return f[0].map { "edition|" + $0 }
        case .entry: return f[0].map { "round|" + $0 }
        case .favorite: return "work|" + id
        case .position: return "round|" + id
        }
    }

    func validate(dates: ExchangeDateValidation = ExchangeDateValidation()) throws {
        func validID(_ id: String) -> Bool { UUID(uuidString: id)?.uuidString == id }
        func local(_ id: String?) -> Bool {
            guard let id, id.hasPrefix("local:") else { return false }
            return validID(String(id.dropFirst(6)))
        }
        func text(_ s: String?, _ length: Int = 2048, optional: Bool = false) -> Bool {
            guard let s else { return optional }
            return !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                s.utf8.count <= length && !s.contains("\0")
        }
        func number(_ value: String?, _ range: ClosedRange<Int>, optional: Bool = false) -> Bool {
            guard let value else { return optional }
            guard let n = Int(value), value == String(n) else { return false }
            return range.contains(n)
        }
        func day(_ value: String?) -> Bool {
            guard let value, value.utf8.count == 10 else { return false }
            return ReedenBackup.dateValid(value, day: true)
        }
        switch kind {
        case .work, .edition, .favorite: guard local(id) else { throw BookExchangeError.invalidFile }
        case .entry: guard text(id, 1024) else { throw BookExchangeError.invalidFile }
        default: guard validID(id) else { throw BookExchangeError.invalidFile }
        }
        guard let f = fields else {
            guard kind.deletable else { throw BookExchangeError.invalidFile }
            return
        }
        guard f.count == kind.columns.count, f.allSatisfy({ $0?.contains("\0") != true }) else {
            throw BookExchangeError.invalidFile
        }
        let valid: Bool
        switch kind {
        case .work: valid = text(f[0]) && text(f[1], optional: true)
        case .edition:
            valid = local(f[0]) && text(f[1]) && f.dropFirst(2).allSatisfy { text($0, optional: true) }
        case .round:
            valid = local(f[0]) && number(f[1], 1...1_000_000) && day(f[2]) &&
                ReadingRoundState(rawValue: f[4] ?? "") != nil &&
                (f[4] == "active" ? f[3] == nil :
                    day(f[3]) && (f[3] ?? "") >= (f[2] ?? ""))
        case .entry:
            valid = validID(f[0] ?? "") && day(f[1]) &&
                text(f[2], 128) && TimeZone(identifier: f[2] ?? "") != nil && number(f[3], 1...86_400) &&
                number(f[4], 0...100_000_000, optional: true) && number(f[5], 0...10_000, optional: true)
        case .position:
            valid = number(f[0], 1...10_000_000, optional: true) && text(f[1], 512, optional: true) &&
                (f[0] != nil || f[1] != nil)
        case .note:
            valid = local(f[0]) && PersonalNoteKind(rawValue: f[1] ?? "") != nil && text(f[2], 512) &&
                text(f[3], 128 * 1024) && [f[4],f[5]].allSatisfy {
                    text($0, 40) && dates.contains($0 ?? "")
                } && number(f[6], 1...1_000_000_000)
        case .favorite: valid = true
        }
        if !valid { throw BookExchangeError.invalidFile }
    }
}

public enum BookExchangeFile {
    public static let maximumBytes = 16 * 1024 * 1024
    static let maximumRows = 50_000
    static let header = Data("BOOKLOGSYNC1\n".utf8)

    static func fingerprint(_ bytes: Data) throws -> String {
        #if canImport(CryptoKit)
        return Data(SHA256.hash(data: bytes)).base64EncodedString()
        #elseif os(Linux)
        guard let provider = ExchangeDigest.provider else { throw BookExchangeError.unavailable }
        return try provider.hash(bytes).base64EncodedString()
        #else
        throw BookExchangeError.unavailable
        #endif
    }

    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(value)
    }

    private static func check(_ bytes: Data) -> Data {
        let sum = bytes.withUnsafeBytes { (p: UnsafeRawBufferPointer) in
            crc32(0, p.bindMemory(to: UInt8.self).baseAddress, UInt32(bytes.count))
        }
        return Data(String(format: "%08x\n", UInt32(sum)).utf8)
    }

    static func pack(_ packet: ExchangePacket) throws -> Data {
        let body = try encode(packet)
        guard body.count + header.count + 9 <= maximumBytes else { throw BookExchangeError.tooLarge }
        return header + check(body) + body
    }

    static func unpack(_ bytes: Data) throws -> ExchangePacket {
        guard bytes.count <= maximumBytes else { throw BookExchangeError.tooLarge }
        guard bytes.starts(with: header), bytes.count > header.count + 9 else { throw BookExchangeError.invalidFile }
        let body = Data(bytes.dropFirst(header.count + 9))
        guard bytes.dropFirst(header.count).starts(with: check(body)),
              let packet = try? JSONDecoder().decode(ExchangePacket.self, from: body),
              packet.changes.count <= maximumRows, (1...1_000_000).contains(packet.turn),
              (packet.turn == 1) == (packet.replyTo == nil),
              try encode(packet) == body else { throw BookExchangeError.invalidFile }
        var keys = Set<String>()
        let dates = ExchangeDateValidation()
        for change in packet.changes {
            try Task.checkCancellation()
            try change.validate(dates: dates)
            guard keys.insert(change.key).inserted else { throw BookExchangeError.invalidFile }
        }
        return packet
    }
}

#if os(Linux) && !canImport(CryptoKit)
/// The command-line test host uses the system OpenSSL 3 provider. Fail closed
/// without it instead of persisting Swift's process-specific hashValue.
private final class ExchangeDigest: @unchecked Sendable {
    typealias SHA256 = @convention(c) (UnsafePointer<UInt8>?, Int, UnsafeMutablePointer<UInt8>?) -> UnsafeMutablePointer<UInt8>?
    static let provider = ExchangeDigest()
    private let library: UnsafeMutableRawPointer
    private let sha256: SHA256

    private init?() {
        guard let handle = dlopen("libcrypto.so.3", RTLD_NOW | RTLD_LOCAL) else { return nil }
        guard let function = dlsym(handle, "SHA256") else {
            dlclose(handle)
            return nil
        }
        library = handle
        sha256 = unsafeBitCast(function, to: SHA256.self)
    }

    deinit { dlclose(library) }

    func hash(_ data: Data) throws -> Data {
        var output = Data(count: 32)
        let success = output.withUnsafeMutableBytes { buffer in
            data.withUnsafeBytes { input in
                sha256(input.bindMemory(to: UInt8.self).baseAddress, data.count,
                       buffer.bindMemory(to: UInt8.self).baseAddress) != nil
            }
        }
        guard success else { throw BookExchangeError.unavailable }
        return output
    }
}
#endif
