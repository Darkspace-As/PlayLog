import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum ServerSnapshotReader {
    public static func request(provider: Provider, base: URL, userID: String, token: String, start: Int = 0) throws -> URLRequest {
        guard provider == .jellyfin || provider == .emby, var parts = URLComponents(url:base,resolvingAgainstBaseURL:false), parts.scheme == "https", parts.host != nil, parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil, (0...1000000).contains(start),
              !userID.isEmpty, userID.utf8.count <= 128, userID.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 }),
              !token.isEmpty, token.utf8.count <= 8192, !token.unicodeScalars.contains(where:{ CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) }) else { throw FilmError.invalid }
        let prefix = parts.path.hasSuffix("/") ? String(parts.path.dropLast()) : parts.path
        parts.path = prefix + "/Users/" + userID + "/Items"
        parts.queryItems = [.init(name:"Recursive",value:"true"),.init(name:"IncludeItemTypes",value:"Movie,Episode"),.init(name:"Fields",value:"ProviderIds"),.init(name:"EnableUserData",value:"true"),.init(name:"StartIndex",value:String(start)),.init(name:"Limit",value:"100")]
        guard let url = parts.url else { throw FilmError.invalid }
        var request = URLRequest(url:url,timeoutInterval:20)
        request.setValue(token,forHTTPHeaderField:"X-Emby-Token")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        return request
    }
    private struct Page: Decodable {
        struct Item: Decodable {
            struct User: Decodable { let Played: Bool?; let PlayCount: Int?; let LastPlayedDate: String?; let PlaybackPositionTicks: Int64? }
            let Id: String; let `Type`: String; let ProviderIds: [String:String]?; let UserData: User?
        }
        let Items: [Item]; let TotalRecordCount: Int?
    }
    public struct Preview {
        public let snapshots: [StateSnapshot]
        public let unmatched: Int
        public let received: Int
        public let total: Int?
    }
    public static func decode(_ data: Data, source: Source, movies: [Int64:Target], episodes: [Int64:Target], capturedAt: Date) throws -> Preview {
        guard source.provider == .jellyfin || source.provider == .emby, data.count <= 8_000_000 else { throw FilmError.invalid }
        let page = try JSONDecoder().decode(Page.self,from:data)
        guard Set(page.Items.map(\.Id)).count == page.Items.count, page.Items.count <= 100, page.TotalRecordCount.map({ $0 >= 0 }) ?? true else { throw FilmError.invalid }
        let iso = ISO8601DateFormatter(), fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        var snapshots: [StateSnapshot] = [], unmatched = 0
        for item in page.Items {
            guard !item.Id.isEmpty, item.Id.utf8.count <= 1024, !item.Id.contains("\0") else { throw FilmError.invalid }
            guard let id = item.ProviderIds?["Tmdb"].flatMap(Int64.init), let user = item.UserData else { unmatched += 1; continue }
            let target = item.Type == "Movie" ? movies[id] : item.Type == "Episode" ? episodes[id] : nil
            guard let target, (item.Type == "Episode") == (target.episode != nil) else { unmatched += 1; continue }
            let date = user.LastPlayedDate.flatMap { fractional.date(from:$0) ?? iso.date(from:$0) }
            guard user.LastPlayedDate == nil || date != nil, user.PlayCount.map({$0 >= 0}) ?? true, user.PlaybackPositionTicks.map({$0 >= 0}) ?? true else { throw FilmError.invalid }
            snapshots.append(StateSnapshot(source:source,externalItemID:item.Id,target:target,played:user.Played,playCount:user.PlayCount,lastPlayed:date,positionSeconds:user.PlaybackPositionTicks.map{Double($0)/10_000_000},capturedAt:capturedAt))
        }
        return Preview(snapshots:snapshots,unmatched:unmatched,received:page.Items.count,total:page.TotalRecordCount)
    }
    public static func fetch(provider: Provider, base: URL, userID: String, token: String, start: Int = 0) async throws -> Data {
        try await SyncTransport.read(request(provider:provider,base:base,userID:userID,token:token,start:start))
    }
}
