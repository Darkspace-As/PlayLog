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
