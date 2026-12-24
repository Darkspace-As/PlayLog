import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public struct FilmCredit: Decodable, Identifiable {
    public let id: Int64
    public let name: String
    public let character: String?
    public let job: String?
}
public struct FilmCredits: Decodable {
    public let cast: [FilmCredit]
    public let crew: [FilmCredit]
}
public enum FilmDetails {
    public static func credits(item: CatalogItem, token: String) async throws -> FilmCredits {
        guard item.source != .manual, let id = Int64(item.externalID), id > 0 else { throw FilmError.invalid }
        var request = try TMDBSearch.request(query:"validation",token:token)
        var parts = URLComponents(); parts.scheme = "https"; parts.host = "api.themoviedb.org"
        parts.path = "/3/\(item.source == .tmdbMovie ? "movie" : "tv")/\(id)/credits"
        parts.queryItems = [.init(name:"language",value:"zh-CN")]; request.url = parts.url
        let (data,status) = try await TMDBSearch.fetchData(request)
        guard status == 200, data.count <= 4_000_000 else { throw TMDBError.http(status) }
        return try JSONDecoder().decode(FilmCredits.self,from:data)
    }
}
public enum LocalRecommendations {
    // Transparent local ranking: unwatched library entries sharing highly rated tags.
    public static func rank(entries: [LibraryEntry], archive: PersonalArchive, profile: UUID) -> [LibraryEntry] {
        let scoped = entries.filter { $0.profile == profile }
        var weights: [String:Int] = [:]
        for entry in scoped {
            guard let note = archive.notes[entry.id], let rating = note.rating, rating >= 8 else { continue }
            for tag in Set(note.tags) { weights[tag,default:0] += rating - 7 }
        }
        func score(_ entry: LibraryEntry) -> Int { Set(archive.notes[entry.id]?.tags ?? []).reduce(0) { $0 + weights[$1,default:0] } }
        return scoped.filter { $0.status == .planned && score($0) > 0 }.sorted {
            if score($0) != score($1) { return score($0) > score($1) }
            return $0.id.uuidString < $1.id.uuidString
        }
    }
}


public struct FilmPerson: Decodable {
    public let id: Int64
    public let name: String
    public let biography: String?
    public let known_for_department: String?
    public let also_known_as: [String]?
    private let adult: Bool?

    static func decode(_ bytes: Data, expectedID: Int64) throws -> FilmPerson {
        guard expectedID > 0, bytes.count <= 2_000_000 else { throw FilmError.invalid }
        let person = try JSONDecoder().decode(FilmPerson.self, from: bytes)
        guard person.id == expectedID, person.adult != true,
              !person.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw FilmError.invalid }
        return person
    }

    public static func fetch(id: Int64, token: String) async throws -> FilmPerson {
        guard id > 0 else { throw FilmError.invalid }
        var request = try TMDBSearch.request(query: "validation", token: token)
        request.url = URL(string: "https://api.themoviedb.org/3/person/\(id)?language=zh-CN")
        let (bytes, status) = try await TMDBSearch.fetchData(request)
        guard status == 200 else { throw TMDBError.http(status) }
        return try decode(bytes, expectedID: id)
    }
}
