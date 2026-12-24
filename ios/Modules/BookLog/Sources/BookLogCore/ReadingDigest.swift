import Foundation

/// Versioned, aggregate-only snapshot for explicitly enabled local automation.
/// Never contains a source identifier, title, note, URL, credentials or a database path.
public struct ReadingDigest: Codable, Sendable, Equatable {
    public let day: String
    public let zone: String
    public let generatedAt: Date
    public let expiresAt: Date
    public let sourceSeconds: Int?
    public let sourceWords: Int?
    public let sourceBooks: Int?
    public let manualSeconds: Int?

    public static let maximumAge: TimeInterval = 2 * 60 * 60
    static func calendar(_ zone: TimeZone) -> Calendar {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = zone; return cal
    }
    public static func dayKey(_ date: Date, zone: TimeZone) -> String {
        let parts = calendar(zone).dateComponents([.year,.month,.day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
    public init(now: Date, zone: TimeZone, sourceSeconds: Int?, sourceWords: Int?, sourceBooks: Int?, manualSeconds: Int?) throws {
        guard now.timeIntervalSinceReferenceDate.isFinite,
              let interval = Self.calendar(zone).dateInterval(of: .day, for: now),
              [sourceSeconds, sourceWords, sourceBooks, manualSeconds].allSatisfy({ $0.map { $0 >= 0 } ?? true }),
              (sourceSeconds == nil) == (sourceBooks == nil), sourceSeconds != nil || sourceWords == nil else { throw ReadingDigestError.invalid }
        day = Self.dayKey(now, zone: zone); self.zone = zone.identifier
        generatedAt = now; expiresAt = min(now.addingTimeInterval(Self.maximumAge), interval.end)
        self.sourceSeconds = sourceSeconds; self.sourceWords = sourceWords; self.sourceBooks = sourceBooks; self.manualSeconds = manualSeconds
    }
    /// Revalidate decoded data (synthesized Codable does not call the public initializer).
    func validated() throws -> Self {
        guard let tz = TimeZone(identifier: zone) else { throw ReadingDigestError.invalid }
        let expected = try Self(now: generatedAt, zone: tz, sourceSeconds: sourceSeconds, sourceWords: sourceWords, sourceBooks: sourceBooks, manualSeconds: manualSeconds)
        guard expected == self else { throw ReadingDigestError.invalid }; return self
    }
    public func isFresh(now: Date, zone: TimeZone) -> Bool {
        zone.identifier == self.zone && now >= generatedAt && now < expiresAt && day == Self.dayKey(now, zone: zone)
    }
    /// Human-readable Shortcuts output; no claim that source records have just synced.
    public var shortcutText: String {
        let source = sourceSeconds.map { "\($0 / 60) 分钟" } ?? "暂无来源记录"
        let manual = manualSeconds.map { "\($0 / 60) 分钟" } ?? "暂无手工记录"
        return "\(day) · Reeden 已导入时长：\(source)；手工补录（独立）：\(manual)。以最近生成的本地摘要为准。"
    }
}

public enum ReadingDigestError: Error, Equatable { case invalid, disabled }
public enum ReadingDigestStatus: Sendable, Equatable {
    case disabled, awaitingRefresh, available(ReadingDigest), stale, invalid
}

/// One atomic, bounded file. The host explicitly chooses a module-owned directory.
/// Only the containing app writes. Extension consumers are strictly read-only.
/// No app group is assumed; the standalone host uses its own Application Support.
public struct ReadingDigestChannel: Sendable {
    public static let filename = "booklog-reading-digest-v1.json"
    private static let maxBytes = 4096
    public let fileURL: URL
    private struct Envelope: Codable {
        let version: Int
        let enabled: Bool
        let digest: ReadingDigest?
    }
    public init(directory: URL) { fileURL = directory.standardizedFileURL.appendingPathComponent(Self.filename) }
    private func load() throws -> Envelope? {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
        let v = try fileURL.resourceValues(forKeys: [.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
        guard v.isRegularFile == true, v.isSymbolicLink != true, let size = v.fileSize, size > 0, size <= Self.maxBytes else { throw ReadingDigestError.invalid }
        let handle = try FileHandle(forReadingFrom: fileURL); defer { try? handle.close() }
        let data = try handle.read(upToCount: Self.maxBytes + 1) ?? Data()
        guard data.count <= Self.maxBytes else { throw ReadingDigestError.invalid }
        // Reject accidental extra fields, especially private metadata.
        guard let raw = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              Set(raw.keys).isSubset(of: ["version", "enabled", "digest"]) else { throw ReadingDigestError.invalid }
        if let nested = raw["digest"], !(nested is NSNull) {
            guard let fields = nested as? [String: Any],
                  Set(fields.keys).isSubset(of: ["day", "zone", "generatedAt", "expiresAt", "sourceSeconds", "sourceWords", "sourceBooks", "manualSeconds"]) else { throw ReadingDigestError.invalid }
        }
        let value = try JSONDecoder().decode(Envelope.self, from: data)
        guard value.version == 1, value.enabled || value.digest == nil else { throw ReadingDigestError.invalid }
        if let digest = value.digest { _ = try digest.validated() }
        return value
    }
    private func save(_ value: Envelope) throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        #if os(iOS)
        // Consent and short-lived derived data must not be restored from device backup.
        var privateDirectory = directory
        var attributes = URLResourceValues(); attributes.isExcludedFromBackup = true
        try privateDirectory.setResourceValues(attributes)
        #endif
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(value)
        guard data.count <= Self.maxBytes else { throw ReadingDigestError.invalid }
        #if os(iOS)
        try data.write(to: fileURL, options: [.atomic, .completeFileProtection])
        #else
        try data.write(to: fileURL, options: .atomic)
        #endif
    }
    public func isEnabled() -> Bool { (try? load()?.enabled) == true }
    public func enable() throws { try save(.init(version: 1, enabled: true, digest: nil)) }
    public func disable() throws {
        // If atomic replacement fails, try to remove the previous summary. If both
        // operations fail report failure; never claim successful revocation.
        do { try save(.init(version: 1, enabled: false, digest: nil)) }
        catch {
            do { try FileManager.default.removeItem(at: fileURL) }
            catch { throw ReadingDigestError.invalid }
        }
    }
    /// Preserve consent but remove last values on read/write failure.
    public func suspend() throws {
        if isEnabled() {
            do { try enable() } catch { try disable() }
        }
    }
    public func publish(_ digest: ReadingDigest) throws {
        guard isEnabled() else { throw ReadingDigestError.disabled }
        try save(.init(version: 1, enabled: true, digest: digest.validated()))
    }
    public func status(now: Date = Date(), zone: TimeZone = .current) -> ReadingDigestStatus {
        do {
            guard let record = try load(), record.enabled else { return .disabled }
            guard let digest = record.digest else { return .awaitingRefresh }
            return digest.isFresh(now: now, zone: zone) ? .available(digest) : .stale
        } catch { return .invalid }
    }
}

extension ReedenStore {
    /// Source date buckets are not reinterpreted as exact timestamps. Manual entries
    /// stay separate, only include the selected local zone and are never added to source time.
    public func readingDigest(account: String, now: Date = Date(), zone: TimeZone = .current) throws -> ReadingDigest {
        try requireSourceAvailable(account:account)
        let day = ReadingDigest.dayKey(now, zone: zone)
        let source = try rows("SELECT SUM(seconds),SUM(words),COUNT(DISTINCT CASE WHEN seconds>0 THEN book_id END) FROM source_rows WHERE account=? AND kind='read_record' AND day=?", [account,day]) { s in (int(s,0),int(s,1),int(s,2)) }.first
        let manual = try rows("SELECT SUM(seconds) FROM manual_entries_v5 WHERE account=? AND day=? AND zone=?", [account,day,zone.identifier]) { int($0,0) }.first ?? nil
        return try ReadingDigest(now: now, zone: zone, sourceSeconds: source?.0, sourceWords: source?.1, sourceBooks: source?.0 == nil ? nil : source?.2, manualSeconds: manual)
    }
}
