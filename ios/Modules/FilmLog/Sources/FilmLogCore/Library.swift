import Foundation

public enum CatalogSource: String, Codable, Hashable { case tmdbMovie, tmdbTV, manual }

public struct CatalogItem: Codable, Hashable, Identifiable {
    public let source: CatalogSource
    public let externalID: String
    public let title: String
    public let originalTitle: String?
    public let year: String?
    public let overview: String?
    public let posterPath: String?
    public let kind: MediaKind
    public var id: String { source.rawValue + ":" + externalID }

    public init(source: CatalogSource, externalID: String, title: String, originalTitle: String? = nil, year: String? = nil, overview: String? = nil, posterPath: String? = nil, kind: MediaKind) throws {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.utf8.count <= 2048, !name.contains("\0"), externalID.utf8.count <= 100 else { throw FilmError.invalid }
        switch source {
        case .manual:
            guard let id = UUID(uuidString: externalID), id.uuidString == externalID else { throw FilmError.invalid }
        case .tmdbMovie, .tmdbTV:
            guard let id = Int64(externalID), id > 0, String(id) == externalID else { throw FilmError.invalid }
            guard (source == .tmdbMovie && kind != .series) || (source == .tmdbTV && kind != .movie) else { throw FilmError.invalid }
        }
        self.source = source; self.externalID = externalID; self.title = name; self.originalTitle = originalTitle; self.year = year; self.overview = overview; self.posterPath = posterPath; self.kind = kind
    }
    public static func manual(title: String, kind: MediaKind) throws -> Self {
        try .init(source: .manual, externalID: UUID().uuidString, title: title, kind: kind)
    }
    public func validated() throws -> Self {
        try .init(source: source, externalID: externalID, title: title, originalTitle: originalTitle, year: year, overview: overview, posterPath: posterPath, kind: kind)
    }
    public func classified(as kind: MediaKind) throws -> Self {
        try .init(source: source, externalID: externalID, title: title, originalTitle: originalTitle, year: year, overview: overview, posterPath: posterPath, kind: kind)
    }
    public var isFilm: Bool { source == .tmdbMovie || (source == .manual && kind == .movie) }
    public var posterURL: URL? {
        guard source != .manual, let path = posterPath, path.range(of: #"^/[A-Za-z0-9_-]+\.(jpg|jpeg|png|webp)$"#, options: .regularExpression) != nil else { return nil }
        return URL(string: "https://image.tmdb.org/t/p/w342" + path)
    }
}

public struct LibraryEntry: Codable, Hashable, Identifiable {
    public let id: UUID
    public let profile: UUID
    public let item: CatalogItem
    public let status: LibraryStatus
    public let addedAt: Date
    public let updatedAt: Date
}

public enum FilmTheme: String, Codable, CaseIterable { case midnight, ocean, violet, jade, amber, rose, graphite, sky, cinema, paper }
public enum FilmAppearance: String, Codable, CaseIterable { case system, light, dark }
