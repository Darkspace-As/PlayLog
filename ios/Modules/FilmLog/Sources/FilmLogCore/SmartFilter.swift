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
