import SwiftUI

struct StoreItem: Identifiable {
    let id: Int
    let name: String
    var image: String? = nil
    var price: String? = nil
    var original: String? = nil
    var discount = 0
    var description = ""
    var metadata: [(String,String)] = []
    var shots: [String] = []
    var link: URL { URL(string:"https://store.steampowered.com/app/\(id)/")! }
    var header: String { image ?? "https://cdn.cloudflare.steamstatic.com/steam/apps/\(id)/header.jpg" }
}

struct SteamOpinion: Identifiable {
    let id, text: String
    let positive: Bool
    let created, helpful, minutes: Int?
}

struct OpinionPage {
    var entries: [SteamOpinion] = []
    var cursor: String?
    var count: Int?
    var positive: Int?
    var label: String?
}

enum SteamStore {
    typealias Object = [String:Any]
    enum Failure: Error, Equatable { case invalid, throttled }

    static func fetch(_ path: String,_ query: [String:String]) async throws -> Object {
        guard var parts = URLComponents(string:path) else { throw Failure.invalid }
        let safe = CharacterSet.alphanumerics.union(CharacterSet(charactersIn:"-._~"))
        parts.percentEncodedQuery = query.sorted { $0.key < $1.key }.map {
            $0.key+"="+($0.value.addingPercentEncoding(withAllowedCharacters:safe) ?? "")
        }.joined(separator:"&")
        guard let url = parts.url else { throw Failure.invalid }
        let (body,response) = try await URLSession.shared.data(for:URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:16))
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 429 { throw Failure.throttled }
        guard status == 200, let object = try JSONSerialization.jsonObject(with:body) as? Object else { throw Failure.invalid }
        return object
    }

    static func money(_ cents:Int,_ code:String) -> String {
        (Decimal(cents)/100).formatted(.currency(code:code))
    }

    static func item(_ obj:Object) -> StoreItem? {
        guard let id = (obj["steam_appid"] ?? obj["id"]) as? Int,id > 0,
              let title = obj["name"] as? String else { return nil }
        if let type = obj["type"] as? String,!["game","app"].contains(type) { return nil }
        if let type = obj["type"] as? Int,type != 0 { return nil }
        var game = StoreItem(id:id,name:title)
        game.image = (obj["header_image"] ?? obj["tiny_image"]) as? String
        let cost = (obj["price_overview"] ?? obj["price"]) as? Object ?? obj
        let code = cost["currency"] as? String ?? "CNY"
        if (obj["is_free"] as? Bool) == true { game.price = "免费" }
        else if let value = (cost["final"] ?? cost["final_price"]) as? Int,value > 0 {
            game.price = money(value,code)
            game.discount = cost["discount_percent"] as? Int ?? 0
            if let initial = (cost["initial"] ?? cost["original_price"]) as? Int,initial > value {
                game.original = money(initial,code)
                if game.discount == 0 { game.discount = Int((100-Double(value)*100/Double(initial)).rounded()) }
            }
        }
        game.description = obj["short_description"] as? String ?? ""
        game.shots = (obj["screenshots"] as? [Object] ?? []).compactMap { $0["path_full"] as? String }
        let date = (obj["release_date"] as? Object)?["date"] as? String
        let genres = (obj["genres"] as? [Object] ?? []).compactMap { $0["description"] as? String }
        let fields = [("发行日期",date ?? ""),("开发商",(obj["developers"] as? [String] ?? []).joined(separator:"、")),
                      ("发行商",(obj["publishers"] as? [String] ?? []).joined(separator:"、")),("类型",genres.joined(separator:" · "))]
        game.metadata = fields.filter { !$0.1.isEmpty }
        return game
    }

    static let region = ["cc":"cn","l":"schinese"]
    static func browse(_ query:String) async throws -> [String:[StoreItem]] {
        if !query.isEmpty {
            var params = region
            params["term"] = query
            let result = try await fetch("https://store.steampowered.com/api/storesearch/",params)
            guard let items = result["items"] as? [Object] else { throw Failure.invalid }
            return ["搜索":items.compactMap(item)]
        }
        let result = try await fetch("https://store.steampowered.com/api/featuredcategories",region)
        var groups = [String:[StoreItem]]()
        for (key,title) in [("top_sellers","热销"),("specials","特惠"),("new_releases","新品"),("coming_soon","即将推出")] {
            if let items = (result[key] as? Object)?["items"] as? [Object] {
                groups[title] = items.compactMap(item)
            }
        }
        guard groups.values.contains(where:{ !$0.isEmpty }) else { throw Failure.invalid }
        return groups
    }

    static func details(_ id:Int) async throws -> StoreItem {
        var params = region
        params["appids"] = String(id)
        let result = try await fetch("https://store.steampowered.com/api/appdetails",params)
        guard let data = (result[String(id)] as? Object)?["data"] as? Object,let game = item(data) else { throw Failure.invalid }
        return game
    }

    static func reviews(_ id:Int,_ language:String,_ order:Int,_ cursor:String) async throws -> OpinionPage {
        let input:Object = ["appid":id,"languages":[language],"display_language":"schinese",
                            "filter":order,"cursor":cursor,"num_per_page":12,"purchase_type":0]
        let json = String(decoding:try JSONSerialization.data(withJSONObject:input),as:UTF8.self)
        let root = try await fetch("https://api.steampowered.com/IUserReviewsService/GetAppReviews/v1/",["input_json":json])
        guard let data = root["response"] as? Object else { throw Failure.invalid }
        let summary = data["query_summary"] as? Object ?? [:]
        let entries = (data["reviews"] as? [Object] ?? []).compactMap { row -> SteamOpinion? in
            guard let key = row["recommendationid"],let text = row["review"] as? String else { return nil }
            return SteamOpinion(id:String(describing:key),text:text,positive:row["voted_up"] as? Bool ?? false,
                                created:row["timestamp_created"] as? Int,helpful:row["votes_up"] as? Int,
                                minutes:(row["author"] as? Object)?["playtime_at_review"] as? Int)
        }
        return OpinionPage(entries:entries,cursor:data["cursor"] as? String,count:summary["total_reviews"] as? Int,
                           positive:summary["total_positive"] as? Int,label:summary["review_score_desc"] as? String)
    }
}
