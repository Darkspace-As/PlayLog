import Foundation

struct Session: Codable, Identifiable, Equatable {
    var id, title, platform, device: String
    var start, end, rev: Int
    var deleted: Bool?
    var note, account, achievement, cover, status: String?
    var kind: String?
    var appId: String?
    var minutes: Int?
    var date: Date { Date(timeIntervalSince1970: Double(start)) }
    var countsAsPlay: Bool { deleted != true && kind != "library" && start >= 0 && end > start }

    // Server history is portable journal data, not a local draft. Reject malformed
    // IDs/revisions/intervals before advancing a cursor or replacing the cache.
    var validHistoryEvent: Bool {
        !id.isEmpty && id.utf8.count <= 80 && id.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45
        }) && rev > 0 && start >= 0 && end >= start && (kind == nil || kind == "library")
    }
    // Missing optional strings and false/nil deletion have the same wire meaning.
    // Do not discard a queued edit on a success response for different content.
    func acknowledges(_ sent: Session) -> Bool {
        validHistoryEvent && kind == nil && id == sent.id && rev > sent.rev &&
        title == sent.title && platform == sent.platform && device == sent.device &&
        start == sent.start && end == sent.end &&
        (deleted ?? false) == (sent.deleted ?? false) &&
        (note ?? "") == (sent.note ?? "") &&
        (account ?? "") == (sent.account ?? "") &&
        (achievement ?? "") == (sent.achievement ?? "") &&
        (cover ?? "") == (sent.cover ?? "") &&
        (status ?? "") == (sent.status ?? "") &&
        (appId ?? "") == (sent.appId ?? "")
    }
}

extension Session {
    /// An account can own one copy per product. Sessions and records with
    /// unknown product identity must never be collapsed by display title.
    var libraryProductKey: [String]? {
        guard kind == "library", let appId, !appId.isEmpty else { return nil }
        return [platform, account ?? "", appId]
    }
}

/// Append-only restoration for the original playlog-local-v1 wire format.
/// Exclude every ambiguous product rather than trusting file order.
struct JournalRestorePlan: Equatable {
    private(set) var additions = [Session]()
    private(set) var unchanged = 0
    private(set) var conflicts = 0

    init?(backup: [Session], current: [Session]) {
        guard Set(backup.map(\.id)).count == backup.count,
              Set(current.map(\.id)).count == current.count else { return nil }
        let byID = Dictionary(uniqueKeysWithValues: current.map { ($0.id, $0) })
        let existing = Set(current.compactMap(\.libraryProductKey))
        let products = Dictionary(backup.compactMap(\.libraryProductKey).map { ($0, 1) }, uniquingKeysWith: +)
        for var row in backup {
            guard row.validHistoryEvent, row.deleted != true, !row.title.isEmpty, !row.platform.isEmpty,
                  row.end < 253402300800, (0..<4_000_000_000).contains(row.minutes ?? 0),
                  row.kind == "library" || row.end > row.start else { return nil }
            if let local = byID[row.id] {
                row.rev = local.rev
                if local == row { unchanged += 1 } else { conflicts += 1 }
            } else if let key = row.libraryProductKey, existing.contains(key) || products[key] != 1 {
                conflicts += 1
            } else {
                row.rev = 0
                additions.append(row)
            }
        }
    }
}
