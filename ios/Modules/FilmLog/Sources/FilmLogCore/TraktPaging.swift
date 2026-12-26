import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A read-only plan tied to one archive revision. No credential is retained.
public struct TraktSelection {
    public let batch: TraktHistorySync.Batch
    public let preview: TraktImportPreview
    public let review: [WatchEvent]
    let version: StoreVersion
}

extension TraktHistorySync {
    struct Pagination: Codable, Equatable {
        let limit: Int
        let count: Int
        let pages: Int

        static func parse(_ response: HTTPURLResponse, requested: Int, received: Int) throws -> Self? {
            let raw = ["Page", "Limit", "Item-Count", "Page-Count"].map {
                response.value(forHTTPHeaderField: "X-Pagination-" + $0)
            }
            if raw.allSatisfy({ $0 == nil }) { return nil }
            let values = raw.compactMap { field -> Int? in
                guard let field, field.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
                return Int(field)
            }
            guard values.count == 4, values[0] == requested, (1...100).contains(values[1]) else {
                throw FilmError.conflict
            }
            let limit = values[1], count = values[2], pages = values[3]
            if count == 0 {
                guard requested == 1, received == 0, pages <= 1 else { throw FilmError.conflict }
            } else {
                guard pages == (count - 1) / limit + 1, requested <= pages,
                      received == min(limit, count - (requested - 1) * limit) else { throw FilmError.conflict }
            }
            return Self(limit: limit, count: count, pages: pages)
        }
    }

    public struct Continuation {
        public let page: Int
        let source: Source
        let info: Pagination
        let previous: [TraktHistoryRow]
    }

    public struct Batch {
        public let source: Source
        public let first: Int
        public let last: Int
        public let total: Int?
        public let more: Continuation?
        public let exceedsLimit: Bool
        let rows: [TraktHistoryRow]
        var progress: TraktProgressUpdate?
        public var tracksProgress: Bool { progress != nil }
    }

    public static func fetchBatch(source: Source, token: String, clientID: String, first: Int,
                                  pageLimit: Int, continuation: Continuation?) async throws -> Batch {
        try await readBatch(source: source, first: first, pageLimit: pageLimit, continuation: continuation) { page in
            try await SyncTransport.response(TraktReadRequest.history(page: page, token: token, clientID: clientID))
        }
    }

    /// An explicit continuation rereads the previous page to detect shifted
    /// boundaries. No page-number cursor can guarantee a remote snapshot.
    static func readBatch(source: Source, first: Int, pageLimit: Int, continuation: Continuation? = nil,
                          read: (Int) async throws -> (Data, HTTPURLResponse)) async throws -> Batch {
        guard source.provider == .trakt, (1...10_000).contains(first), (1...10).contains(pageLimit) else {
            throw FilmError.invalid
        }
        var bytes = 0, seen = Set<Int64>(), rows = [TraktHistoryRow]()
        var info = continuation?.info, last = first, tail = [TraktHistoryRow]()
        if let continuation {
            guard continuation.source == source, continuation.page == first else { throw FilmError.conflict }
        }
        let start = continuation == nil ? first : first - 1
        for page in start...min(first + pageLimit - 1, 10_000) {
            try Task.checkCancellation()
            let (data, http) = try await read(page)
            try Task.checkCancellation()
            guard data.count <= 8_000_000, data.count <= 16_000_000 - bytes else { throw FilmError.invalid }
            bytes += data.count
            let current = try JSONDecoder().decode([TraktHistoryRow].self, from: data)
            guard current.count <= 100 else { throw FilmError.invalid }
            let parsed = try Pagination.parse(http, requested: page, received: current.count)
            if let info, parsed != info { throw FilmError.conflict }
            info = parsed
            for row in current {
                guard row.id > 0, seen.insert(row.id).inserted else { throw FilmError.conflict }
            }
            if page < first {
                guard continuation?.previous == current else { throw FilmError.conflict }
                continue
            }
            last = page
            tail = current
            rows += current
            // A legacy single-page preview remains usable, but never guess
            // the next page or total without verified pagination headers.
            guard let info, page < info.pages else { break }
        }
        let more = info.flatMap { metadata -> Continuation? in
            guard last < metadata.pages, last < 10_000 else { return nil }
            return Continuation(page: last + 1, source: source, info: metadata, previous: tail)
        }
        return Batch(source: source, first: first, last: last, total: info?.count, more: more,
                     exceedsLimit: last == 10_000 && (info?.pages ?? 0) > last, rows: rows)
    }
}
