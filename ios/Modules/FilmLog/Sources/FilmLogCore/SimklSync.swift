import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Only the watched-library buckets that FilmLog consumes. Ratings,
/// recommendations and custom lists are never inferred from these values.
public struct SimklActivity: Codable, Equatable {
    struct Group: Codable, Equatable {
        let plantowatch: String?
        let watching: String?
        let completed: String?
        let hold: String?
        let dropped: String?
        let removed_from_list: String?
        var times: [String?] { [plantowatch, watching, completed, hold, dropped, removed_from_list] }
    }
    let all: String?
    let movies: Group
    let tv_shows: Group
    let anime: Group
    func validate() throws {
        let dates = [all] + movies.times + tv_shows.times + anime.times
        guard dates.compactMap({ $0 }).allSatisfy(TraktActivity.timestamp) else {
            throw SimklFailure.invalid
        }
    }
}

public struct SimklCursor: Codable, Equatable {
    let profile: UUID
    let account: Int64
    let activity: SimklActivity
    let archive: UInt64
    let anchor: UUID?
}

public struct SimklBatch {
    let account: Int64
    let position: SimklActivity
    let prior: SimklCursor?
    let items: [Mapped]
    public let parts: Int
    public let received: Int
    public let skipped: Int
    public let removals: Bool

    struct Mapped {
        let title: CatalogItem
        let status: LibraryStatus
    }
}

public struct SimklPreview {
    public let batch: SimklBatch
    public let additions: [LibraryEntry]
    public let changes: [LibraryEntry]
    public let existing: Int
    let version: StoreVersion
    let profile: UUID
}

public enum SimklSync {
    public enum Read {
        case unchanged
        case review(SimklBatch)
    }
    enum Endpoint: Equatable {
        case account, activity, items
        case category(Category)
        case state(Category, String)

        var path: String {
            switch self {
            case .account: return "/users/settings"
            case .activity: return "/sync/activities"
            case .items: return "/sync/all-items"
            case .category(let kind): return Endpoint.items.path + "/" + kind.rawValue
            case .state(let kind, let status): return Endpoint.category(kind).path + "/" + status
            }
        }
        var isLibrary: Bool { self != .account && self != .activity }

        var subdivisions: [Self] {
            switch self {
            case .items: return Category.allCases.map(Self.category)
            case .category(let kind): return kind.statuses.map { .state(kind, $0) }
            default: return []
            }
        }
    }

    enum Category: String, CaseIterable {
        case movies, shows, anime
        var statuses: [String] {
            let common = ["plantowatch", "completed", "dropped"]
            return self == .movies ? common : common + ["watching", "hold"]
        }
    }
    static func request(endpoint: Endpoint, token: String, clientID: String, since: String? = nil) throws -> URLRequest {
        guard SimklOAuth.validClient(clientID), SimklOAuth.validSecret(token) else { throw FilmError.invalid }
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "api.simkl.com"
        if case .state(let kind, let status) = endpoint, !kind.statuses.contains(status) { throw FilmError.invalid }
        parts.path = endpoint.path
        parts.queryItems = [.init(name: "client_id", value: clientID), .init(name: "app-name", value: "FilmLog"),
                            .init(name: "app-version", value: "1.0")]
        if let since {
            guard endpoint.isLibrary, TraktActivity.timestamp(since) else { throw FilmError.invalid }
            parts.queryItems?.append(.init(name: "date_from", value: since))
        }
        guard let url = parts.url else { throw FilmError.invalid }
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("FilmLog/1.0", forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    static func identity(_ data: Data) throws -> Int64 {
        struct Reply: Decodable {
            struct Account: Decodable { let id: Int64 }
            let account: Account
        }
        guard data.count <= 512_000 else { throw SimklFailure.invalid }
        let id = try JSONDecoder().decode(Reply.self, from: data).account.id
        guard id > 0 else { throw SimklFailure.invalid }
        return id
    }

    public static func identify(_ grant: SimklGrant) async throws -> Int64 {
        try grant.validate()
        return try await identity(download(.account, token: grant.access, clientID: grant.clientID))
    }

    public static func fetch(_ grant: SimklGrant, account: Int64, profile: UUID, cursor: SimklCursor?,
                             canRead: () async -> Bool) async throws -> Read {
        try grant.validate()
        return try await read(account: account, profile: profile, cursor: cursor) { endpoint, since in
            guard await canRead() else { throw CancellationError() }
            return try await download(endpoint, token: grant.access, clientID: grant.clientID, since: since)
        }
    }

    public static func verify(_ grant: SimklGrant, account: Int64, preview: SimklPreview) async throws {
        try grant.validate()
        guard account == preview.batch.account else { throw FilmError.conflict }
        let data = try await download(.activity, token: grant.access, clientID: grant.clientID)
        guard try decodeActivity(data) == preview.batch.position else { throw FilmError.conflict }
    }

    static func decodeActivity(_ bytes: Data) throws -> SimklActivity {
        guard bytes.count <= 512_000, let object = try JSONSerialization.jsonObject(with: bytes) as? [String:Any],
              object["all"] != nil else { throw SimklFailure.invalid }
        let result = try JSONDecoder().decode(SimklActivity.self, from: bytes)
        try result.validate()
        return result
    }

    static func read(account: Int64, profile: UUID, cursor: SimklCursor?,
                     fetch: (Endpoint, String?) async throws -> Data) async throws -> Read {
        guard account > 0 else { throw SimklFailure.invalid }
        if let cursor {
            guard cursor.account == account, cursor.profile == profile else { throw FilmError.conflict }
            try cursor.activity.validate()
        }
        try Task.checkCancellation()
        let current = try decodeActivity(await fetch(.activity, nil))
        try Task.checkCancellation()
        var removed = false
        if let previous = cursor?.activity {
            if previous == current { return .unchanged }
            if previous.all != nil && current.all == nil { throw FilmError.conflict }
            if previous.all == current.all { throw FilmError.conflict }
            if let old = previous.all, let new = current.all {
                let parser = ISO8601DateFormatter()
                func instant(_ raw: String) throws -> Date {
                    parser.formatOptions = raw.contains(".") ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
                    guard let value = parser.date(from: raw) else { throw SimklFailure.invalid }
                    return value
                }
                guard try instant(new) > instant(old) else { throw FilmError.conflict }
            }
            let groups = [(previous.movies,current.movies), (previous.tv_shows,current.tv_shows), (previous.anime,current.anime)]
            if groups.allSatisfy({ $0.0 == $0.1 }) { return .unchanged }
            removed = groups.contains { $0.0.removed_from_list != $0.1.removed_from_list }
        }
        // Capture the activity before the pull. A later activity must never
        // advance the cursor past items the caller has not actually received.
        let pull = try await pull(since: cursor?.activity.all, activity: current, fetch: fetch)
        let library = pull.library
        let groups: [(MediaKind,[SimklReader.Item])] = [(.movie, library.movies ?? []),
            (.series, library.shows ?? []), (.anime, library.anime ?? [])]
        let received = groups.reduce(0) { $0 + $1.1.count }
        guard current.all != nil || received == 0 else { throw SimklFailure.invalid }
        var matched = [SimklBatch.Mapped]()
        var unique = Set<String>(), ambiguous = Set<String>(), ids = Set<Int64>()
        for (type, rows) in groups {
            for row in rows {
                guard let candidate = type == .movie ? row.movie : row.show,
                      let providerID = candidate.ids?.simkl, providerID > 0,
                      let external = candidate.ids?.tmdb, let title = candidate.title,
                      type != .anime || row.anime_type == "tv",
                      let item = try? CatalogItem(source: type == .movie ? .tmdbMovie : .tmdbTV,
                          externalID: external, title: title, year: candidate.year.flatMap { (1...9999).contains($0) ? String($0) : nil },
                          kind: type) else { continue }
                guard ids.insert(providerID).inserted else { throw FilmError.conflict }
                let status: LibraryStatus
                switch row.status {
                case "plantowatch": status = .planned
                case "watching" where type != .movie: status = .watching
                case "completed": status = .completed
                case "hold" where type != .movie: status = .paused
                case "dropped": status = .dropped
                default: continue
                }
                if !unique.insert(item.id).inserted { ambiguous.insert(item.id) }
                matched.append(.init(title: item, status: status))
            }
        }
        matched.removeAll { ambiguous.contains($0.title.id) }
        return .review(SimklBatch(account: account, position: current, prior: cursor, items: matched,
                                   parts: pull.parts, received: received, skipped: received - matched.count, removals: removed))
    }
}
