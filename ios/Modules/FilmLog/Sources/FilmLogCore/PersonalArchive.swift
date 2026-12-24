import Foundation

public struct PersonalNote: Codable, Equatable {
    public var rating: Int?
    public var review: String
    public var tags: [String]
    public var favorite: Bool?
    public init(rating: Int? = nil, review: String = "", tags: [String] = [], favorite: Bool? = nil) {
        self.favorite = favorite
        self.rating = rating; self.review = review; self.tags = tags
    }
}
public struct FilmCollection: Codable, Equatable, Identifiable {
    public var id: UUID
    public var name: String
    public var works: [UUID]
    public init(id: UUID = UUID(), name: String, works: [UUID] = []) {
        self.id = id; self.name = name; self.works = works
    }
}
public struct PersonalArchive: Codable, Equatable {
    public var revision = UUID(uuidString:"00000000-0000-4000-8000-000000000000")!
    public var notes: [UUID: PersonalNote] = [:]
    public var collections: [FilmCollection] = []
    public init() {}
    public func validate(works: Set<UUID>) throws {
        guard notes.count <= 100000, collections.count <= 1000,
            Set(notes.keys).isSubset(of:works), Set(collections.map { $0.id }).count == collections.count else { throw FilmError.invalid }
        for note in notes.values {
            guard note.rating.map({ (1...10).contains($0) }) ?? true,
                note.review.utf8.count <= 32768, note.tags.count <= 50,
                Set(note.tags).count == note.tags.count,
                note.tags.allSatisfy({ Self.validName($0) }) else { throw FilmError.invalid }
        }
        for collection in collections {
            guard Self.validName(collection.name), Set(collection.works).count == collection.works.count,
                Set(collection.works).isSubset(of:works) else { throw FilmError.invalid }
        }
    }
    private static func validName(_ value: String) -> Bool {
        !value.isEmpty && value.utf8.count <= 200 && value == value.trimmingCharacters(in:.whitespacesAndNewlines) && !value.unicodeScalars.contains { CharacterSet.controlCharacters.contains($0) }
    }
    public var tagCounts: [String:Int] {
        var counts: [String:Int] = [:]
        for note in notes.values { for tag in Set(note.tags) { counts[tag,default:0] += 1 } }
        return counts
    }
}
