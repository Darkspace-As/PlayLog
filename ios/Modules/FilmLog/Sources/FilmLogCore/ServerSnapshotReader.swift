import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum ServerSnapshotReader {
    private static func items(provider: Provider, base: URL, userID: String) throws -> URLComponents {
        guard provider == .jellyfin || provider == .emby,
              var parts = URLComponents(url: base, resolvingAgainstBaseURL: false), parts.scheme == "https",
              parts.host?.isEmpty == false, parts.user == nil, parts.password == nil, parts.query == nil,
              parts.fragment == nil, !userID.isEmpty, userID.utf8.count <= 128,
              userID.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 })
        else { throw FilmError.invalid }
        let prefix = parts.path.hasSuffix("/") ? String(parts.path.dropLast()) : parts.path
        parts.path = prefix + "/Users/" + userID + "/Items"
        return parts
    }

    /// Keep the original endpoint spelling for existing snapshot keys. No
    /// token or pagination parameters are needed to compute the identity.
    public static func sourceIdentity(provider: Provider, base: URL, userID: String) throws -> String {
        var parts = try items(provider: provider, base: base, userID: userID)
        parts.host = parts.host?.lowercased()
        if parts.port == 443 { parts.port = nil }
        guard let value = parts.string else { throw FilmError.invalid }
        return value
    }

    public static func request(provider: Provider, base: URL, userID: String, token: String, start: Int = 0) throws -> URLRequest {
        var parts = try items(provider: provider, base: base, userID: userID)
        guard (0...1_000_000).contains(start), !token.isEmpty, token.utf8.count <= 8192,
              !token.unicodeScalars.contains(where: {
                  CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0)
              }) else { throw FilmError.invalid }
        parts.queryItems = [.init(name:"Recursive",value:"true"),.init(name:"IncludeItemTypes",value:"Movie,Episode"),.init(name:"Fields",value:"ProviderIds"),.init(name:"EnableUserData",value:"true"),.init(name:"StartIndex",value:String(start)),.init(name:"Limit",value:"100")]
        guard let url = parts.url else { throw FilmError.invalid }
        var request = URLRequest(url:url,timeoutInterval:20)
        request.setValue(token,forHTTPHeaderField:"X-Emby-Token")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        return request
    }
    fileprivate struct Page: Decodable {
        struct Item: Decodable {
            struct User: Decodable { let Played: Bool?; let PlayCount: Int?; let LastPlayedDate: String?; let PlaybackPositionTicks: Int64? }
            let Id: String; let `Type`: String; let ProviderIds: [String:String]?; let UserData: User?
        }
        let Items: [Item]; let TotalRecordCount: Int?; let StartIndex: Int?
    }
    public struct Preview {
        public let snapshots: [StateSnapshot]
        public let unmatched: Int
        public let received: Int
        public let total: Int?
    }
    public static func decode(_ data: Data, source: Source, movies: [Int64:Target], episodes: [Int64:Target], capturedAt: Date) throws -> Preview {
        guard source.provider == .jellyfin || source.provider == .emby, data.count <= 8_000_000 else { throw FilmError.invalid }
        let page = try checkedPage(data)
        return try preview(page, source: source, movies: movies, episodes: episodes, capturedAt: capturedAt)
    }
    private static func checkedPage(_ data: Data) throws -> Page {
        guard data.count <= 8_000_000 else { throw FilmError.invalid }
        let page = try JSONDecoder().decode(Page.self, from: data)
        guard page.Items.count <= 100,
              Set(page.Items.map(\.Id)).count == page.Items.count,
              page.TotalRecordCount.map({ $0 >= page.Items.count }) ?? true,
              page.StartIndex.map({ $0 >= 0 }) ?? true else { throw FilmError.invalid }
        return page
    }
    private static func preview(_ page: Page, source: Source, movies: [Int64:Target], episodes: [Int64:Target], capturedAt: Date) throws -> Preview {
        let iso = ISO8601DateFormatter(), fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        var snapshots: [StateSnapshot] = [], unmatched = 0
        for item in page.Items {
            guard !item.Id.isEmpty, item.Id.utf8.count <= 1024, !item.Id.contains("\0") else { throw FilmError.invalid }
            guard let id = item.ProviderIds?["Tmdb"].flatMap(Int64.init), let user = item.UserData,
                  user.Played != nil || user.PlayCount != nil || user.LastPlayedDate != nil || user.PlaybackPositionTicks != nil
            else { unmatched += 1; continue }
            let target = item.Type == "Movie" ? movies[id] : item.Type == "Episode" ? episodes[id] : nil
            guard let target, (item.Type == "Episode") == (target.episode != nil) else { unmatched += 1; continue }
            let date = user.LastPlayedDate.flatMap { fractional.date(from:$0) ?? iso.date(from:$0) }
            guard user.LastPlayedDate == nil || date != nil, user.PlayCount.map({$0 >= 0}) ?? true, user.PlaybackPositionTicks.map({$0 >= 0}) ?? true else { throw FilmError.invalid }
            snapshots.append(StateSnapshot(source:source,externalItemID:item.Id,target:target,played:user.Played,playCount:user.PlayCount,lastPlayed:date,positionSeconds:user.PlaybackPositionTicks.map{Double($0)/10_000_000},capturedAt:capturedAt))
        }
        return Preview(snapshots:snapshots,unmatched:unmatched,received:page.Items.count,total:page.TotalRecordCount)
    }
    public static func fetch(provider: Provider, base: URL, userID: String, token: String, start: Int = 0) async throws -> Data {
        if provider == .jellyfin {
            return try await SyncTransport.read(JellyfinAccount.request(base: base, token: token, userID: userID, start: start))
        }
        return try await SyncTransport.read(request(provider:provider,base:base,userID:userID,token:token,start:start))
    }
}

extension ServerSnapshotReader {
    /// A bounded in-memory selection. No original responses, tokens or URLs
    /// are carried into the store. The scope cannot change after reading.
    public struct Batch {
        public let source: Source
        public let start: Int
        public let nextStart: Int?
        public let total: Int?
        public var pageCount: Int { pages.count }
        fileprivate let capturedAt: Date
        fileprivate let pages: [Page]

        func preview(movies: [Int64:Target], episodes: [Int64:Target]) throws -> Preview {
            var values: [StateSnapshot] = [], received = 0
            for page in pages {
                let result = try ServerSnapshotReader.preview(page, source: source, movies: movies,
                                                              episodes: episodes, capturedAt: capturedAt)
                values.append(contentsOf: result.snapshots)
                received += result.received
            }
            return Preview(snapshots: values, unmatched: received - values.count, received: received, total: total)
        }
    }

    public static func fetchBatch(source: Source, base: URL, userID: String, token: String,
                                  start: Int, pageLimit: Int) async throws -> Batch {
        try await readBatch(source: source, start: start, pageLimit: pageLimit) { offset in
            try await fetch(provider: source.provider, base: base, userID: userID, token: token, start: offset)
        }
    }

    static func readBatch(source: Source, start: Int, pageLimit: Int,
                          read: (Int) async throws -> Data) async throws -> Batch {
        guard source.provider == .jellyfin || source.provider == .emby,
              (0...1_000_000).contains(start), (1...10).contains(pageLimit) else { throw FilmError.invalid }
        let capturedAt = Date()
        var pages: [Page] = [], seen = Set<String>(), total: Int?
        var cursor = start, bytes = 0
        for _ in 0..<pageLimit {
            try Task.checkCancellation()
            let data = try await read(cursor)
            try Task.checkCancellation()
            guard data.count <= 16_000_000 - bytes else { throw FilmError.invalid }
            bytes += data.count
            let page = try checkedPage(data)
            if let index = page.StartIndex, index != cursor { throw FilmError.conflict }
            if let count = page.TotalRecordCount {
                if let total, total != count { throw FilmError.conflict }
                total = count
            }
            // Advance by response count, not requested limit or matched count.
            // A short page alone does not prove end-of-list.
            let next = cursor + page.Items.count
            if let total, next > total || (page.Items.isEmpty && next < total) {
                throw FilmError.conflict
            }
            for item in page.Items {
                guard seen.insert(item.Id).inserted else { throw FilmError.conflict }
            }
            pages.append(page)
            cursor = next
            if page.Items.isEmpty || cursor == total || cursor > 1_000_000 { break }
        }
        let end = pages.last?.Items.isEmpty == true || cursor == total
        return Batch(source: source, start: start, nextStart: end ? nil : cursor, total: total,
                     capturedAt: capturedAt, pages: pages)
    }
}
