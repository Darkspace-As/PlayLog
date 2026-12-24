import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Local-only scan metadata. Neither the token nor the account name is stored.
public struct TraktProgress: Codable, Equatable, Identifiable {
    public var id: UUID { source.connection }
    public let source: Source
    public let checkedAt: Date
    public let skipped: Int
    public var nextPage: Int? { boundary == nil ? nil : page + 1 }
    public let page: Int
    let activity: TraktActivity
    let boundary: [TraktHistoryRow]?
    let pagination: TraktHistorySync.Pagination?

    func validate() throws {
        guard source.provider == .trakt, (1...10_000).contains(page), checkedAt.timeIntervalSince1970.isFinite,
              (0...1_000_000).contains(skipped), (boundary == nil) == (pagination == nil) else {
            throw FilmError.invalid
        }
        try activity.validate()
        if let boundary, let info = pagination {
            guard (1...100).contains(info.limit), info.count > 0,
                  info.pages == (info.count - 1) / info.limit + 1, page < info.pages,
                  page < 10_000, boundary.count == info.limit,
                  Set(boundary.map(\.id)).count == boundary.count else { throw FilmError.invalid }
            for row in boundary {
                guard row.id > 0, row.type == "movie" || row.type == "episode",
                      row.watched_at.map(TraktActivity.timestamp) ?? true else { throw FilmError.invalid }
            }
        }
    }
}

/// The caller can inspect locations and request a reset, but cannot supply
/// an unchecked continuation or forge a local revision.
public struct TraktProgressBook: Equatable {
    struct File: Codable, Equatable {
        var format = "FilmLog.Trakt.1"
        let profile: UUID
        let archive: UInt64
        var revision: UUID?
        var entries: [TraktProgress]
    }
    let file: File
    public var entries: [TraktProgress] { file.entries }
}

struct TraktProgressUpdate {
    let expected: TraktProgressBook
    let location: TraktProgress
}

struct TraktActivity: Codable, Equatable {
    struct Value: Codable, Equatable { let watched_at: String }
    let movies: Value
    let episodes: Value

    static func timestamp(_ value: String) -> Bool {
        guard (20...40).contains(value.utf8.count), value.hasSuffix("Z"),
              value.utf8.allSatisfy({ (48...57).contains($0) || [45, 46, 58, 84, 90].contains($0) }) else {
            return false
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = value.contains(".") ? [.withInternetDateTime, .withFractionalSeconds] : [.withInternetDateTime]
        return formatter.date(from: value) != nil
    }

    func validate() throws {
        guard Self.timestamp(movies.watched_at), Self.timestamp(episodes.watched_at) else {
            throw SyncReadError.invalidResponse
        }
    }

    static func decode(_ data: Data) throws -> Self {
        guard data.count <= 128_000 else { throw SyncReadError.invalidResponse }
        let value = try JSONDecoder().decode(Self.self, from: data)
        try value.validate()
        return value
    }
}

extension TraktHistorySync {
    public enum TrackedRead {
        case unchanged(TraktProgress)
        case preview(Batch)
    }

    static func activityRequest(token: String, clientID: String) throws -> URLRequest {
        var request = try TraktReadRequest.history(page: 1, token: token, clientID: clientID)
        request.url = URL(string: "https://api.trakt.tv/sync/last_activities")
        return request
    }

    private static func activity(token: String, clientID: String) async throws -> TraktActivity {
        try TraktActivity.decode(await SyncTransport.read(activityRequest(token: token, clientID: clientID)))
    }

    public static func fetchTracked(source: Source, token: String, clientID: String, pageLimit: Int,
                                    book: TraktProgressBook, restart: Bool) async throws -> TrackedRead {
        try await readTracked(source: source, pageLimit: pageLimit, book: book, restart: restart,
            activity: { try await activity(token: token, clientID: clientID) },
            read: { page in
                try await SyncTransport.response(TraktReadRequest.history(page: page, token: token, clientID: clientID))
            })
    }

    /// Revalidate again on explicit confirmation. A preview may remain open
    /// for minutes, while a token expires or the remote archive changes.
    public static func verifyActivity(_ selection: TraktSelection, token: String, clientID: String) async throws {
        guard let progress = selection.batch.progress else { return }
        guard try await activity(token: token, clientID: clientID) == progress.location.activity else {
            throw FilmError.conflict
        }
    }

    static func readTracked(source: Source, pageLimit: Int, book: TraktProgressBook, restart: Bool,
                            activity: () async throws -> TraktActivity,
                            read: (Int) async throws -> (Data, HTTPURLResponse)) async throws -> TrackedRead {
        guard source.provider == .trakt, source.profile == book.file.profile, (1...10).contains(pageLimit) else {
            throw FilmError.invalid
        }
        try Task.checkCancellation()
        let before = try await activity()
        try before.validate()
        try Task.checkCancellation()
        let saved = restart ? nil : book.entries.first { $0.source == source }
        var continuation: Continuation?
        if let saved {
            guard saved.activity == before else { throw FilmError.conflict }
            guard let page = saved.nextPage, let boundary = saved.boundary, let info = saved.pagination else {
                return .unchanged(saved)
            }
            continuation = Continuation(page: page, source: source, info: info, previous: boundary)
        }
        var batch = try await readBatch(source: source, first: continuation?.page ?? 1,
                                        pageLimit: pageLimit, continuation: continuation, read: read)
        guard batch.total != nil, !batch.exceedsLimit else { throw SyncReadError.invalidResponse }
        guard try await activity() == before else { throw FilmError.conflict }
        try Task.checkCancellation()
        let progress = TraktProgress(source: source, checkedAt: Date(), skipped: saved?.skipped ?? 0, page: batch.last,
                                     activity: before, boundary: batch.more?.previous, pagination: batch.more?.info)
        try progress.validate()
        batch.progress = TraktProgressUpdate(expected: book, location: progress)
        return .preview(batch)
    }
}

public struct TraktCommit {
    public let results: [ImportResult]
    public let savedProgress: TraktProgress?
}
