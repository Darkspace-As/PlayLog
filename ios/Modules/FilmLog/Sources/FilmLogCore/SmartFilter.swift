import Foundation

public struct SmartFilmFilter {
    public var kind: MediaKind?
    public var status: LibraryStatus?
    public var minimumRating: Int?
    public var tag: String?
    public init(kind: MediaKind? = nil, status: LibraryStatus? = nil, minimumRating: Int? = nil, tag: String? = nil) {
        self.kind = kind; self.status = status; self.minimumRating = minimumRating; self.tag = tag
    }
    public func results(entries: [LibraryEntry], archive: PersonalArchive, profile: UUID) -> [LibraryEntry] {
        entries.filter { entry in
            guard entry.profile == profile else { return false }
            if let kind, entry.item.kind != kind { return false }
            if let status, entry.status != status { return false }
            let note = archive.notes[entry.id]
            if let minimumRating { guard let rating = note?.rating, rating >= minimumRating else { return false } }
            if let tag, note?.tags.contains(tag) != true { return false }
            return true
        }
    }
}


public enum LibraryOrder: String, CaseIterable {
    case updated, added, rating, title

    /// Sort the current shelf without changing the user's saved entries.
    public func shelf(_ entries: [LibraryEntry], profile: UUID, archive: PersonalArchive,
                      status: LibraryStatus, kind: MediaKind?, query: String) -> [LibraryEntry] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            entry.profile == profile && entry.status == status && (kind == nil || entry.item.kind == kind)
                && (text.isEmpty || entry.item.title.localizedCaseInsensitiveContains(text)
                    || entry.item.originalTitle?.localizedCaseInsensitiveContains(text) == true)
        }.sorted { a, b in
            switch self {
            case .updated:
                if a.updatedAt != b.updatedAt { return a.updatedAt > b.updatedAt }
            case .added:
                if a.addedAt != b.addedAt { return a.addedAt > b.addedAt }
            case .rating:
                let left = archive.notes[a.id]?.rating ?? 0, right = archive.notes[b.id]?.rating ?? 0
                if left != right { return left > right }
            case .title:
                let comparison = a.item.title.localizedStandardCompare(b.item.title)
                if comparison != .orderedSame { return comparison == .orderedAscending }
            }
            return a.id.uuidString < b.id.uuidString
        }
    }
}
