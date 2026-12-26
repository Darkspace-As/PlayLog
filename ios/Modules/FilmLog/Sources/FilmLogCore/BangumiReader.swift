import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum BangumiReader {
    public static func request(username: String, token: String, offset: Int = 0) throws -> URLRequest {
        guard !username.isEmpty, username.utf8.count <= 128, username.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 95 }), (0...1000000).contains(offset),
              !token.isEmpty, token.utf8.count <= 8192, !token.unicodeScalars.contains(where:{ CharacterSet.whitespacesAndNewlines.contains($0) || CharacterSet.controlCharacters.contains($0) }) else { throw FilmError.invalid }
        var parts = URLComponents(); parts.scheme = "https"; parts.host = "api.bgm.tv"; parts.path = "/v0/users/\(username)/collections"
        parts.queryItems = [.init(name:"subject_type",value:"2"),.init(name:"limit",value:"50"),.init(name:"offset",value:String(offset))]
        guard let url = parts.url else { throw FilmError.invalid }
        var request = URLRequest(url:url,timeoutInterval:20)
        request.setValue("Bearer " + token,forHTTPHeaderField:"Authorization")
        request.setValue("FilmLog/0.1 (https://github.com/Darkspace-As/PlayLog)",forHTTPHeaderField:"User-Agent")
        request.setValue("application/json",forHTTPHeaderField:"Accept")
        return request
    }
    public struct Collection: Decodable, Identifiable {
        public var id: Int64 { subject_id }
        public let subject_id: Int64
        public let type: Int
        public let ep_status: Int?
        public let rate: Int?
        public var status: LibraryStatus? {
            switch type { case 1: return .planned; case 2: return .completed; case 3: return .watching; case 4: return .paused; case 5: return .dropped; default: return nil }
        }
    }
    public struct Page: Decodable {
        public let data: [Collection]
        public let total: Int
    }
    public static func decode(_ data: Data) throws -> Page {
        guard data.count <= 8_000_000 else { throw FilmError.invalid }
        let page = try JSONDecoder().decode(Page.self,from:data)
        guard page.total >= 0, page.data.count <= 50, page.data.allSatisfy({ $0.id > 0 && ($0.ep_status.map{$0 >= 0} ?? true) && ($0.rate.map{(0...10).contains($0)} ?? true) }) else { throw FilmError.invalid }
        return page
    }
    public static func fetch(username: String, token: String, offset: Int) async throws -> Page {
        try decode(await SyncTransport.read(request(username:username,token:token,offset:offset)))
    }
}
