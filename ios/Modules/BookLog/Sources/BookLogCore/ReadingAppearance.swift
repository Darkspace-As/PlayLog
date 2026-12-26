import Foundation

public enum ReadingHomeSection: String, CaseIterable, Sendable {
    case overview, personal, goal, heatmap, recent, library
}

/// Layout preferences are presentation-only and must never affect the database or other modules.
public enum ReadingHomeLayout: String, CaseIterable, Identifiable, Sendable {
    case balanced, focus, analytics
    public var id: String { rawValue }
    public static func resolved(_ raw: String) -> Self { Self(rawValue: raw) ?? .balanced }
    public var sections: [ReadingHomeSection] {
        switch self {
        case .balanced: return [.overview, .personal, .goal, .heatmap, .recent, .library]
        case .focus: return [.library, .goal, .overview, .personal, .recent, .heatmap]
        case .analytics: return [.overview, .heatmap, .recent, .goal, .personal, .library]
        }
    }
}

/// Deliberately cannot contain book titles, authors, tags, account IDs or note text.
/// This is the only model accepted by the image-sharing surface.
public struct AnnualPosterData: Sendable, Equatable {
    public let year: Int
    public let sourceSeconds: Int?
    public let days: Int
    public let books: Int
    public let finished: Int
    public let words: Int?
    public let manualSeconds: Int?
    public let monthSeconds: [Int?]
    public init(review: AnnualReview) {
        year = review.year
        sourceSeconds = review.statistics.seconds
        days = review.statistics.days
        books = review.statistics.books
        finished = review.statistics.finished
        words = review.statistics.words
        manualSeconds = review.manualSeconds
        monthSeconds = (1...12).map { month in review.months.first(where: { $0.month == month })?.seconds }
    }
}
