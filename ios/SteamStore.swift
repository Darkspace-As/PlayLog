import SwiftUI

struct StoreItem: Identifiable {
    let id: Int
    let name: String
    var image: String? = nil
    var price: String? = nil
    var amount: Int? = nil
    var currency: String? = nil
    var original: String? = nil
    var discount = 0
    var description = ""
    var fullDescription = ""
    var genres = [String]()
    var capabilities = [String]()
    var comingSoon: Bool?
    var checked: Date?
    var metadata: [(String,String)] = []
    var shots: [String] = []
    var requirements: [(String,String)] = []
    var languages = ""
    var features: [String] = []
    var systems: [String] = []
    var dlc: [Int] = []
    var achievementTotal: Int?
    var metacritic: Int?
    var link: URL { URL(string:"https://store.steampowered.com/app/\(id)/")! }
    var header: String { image.flatMap { $0.hasPrefix("https://") && !$0.isEmpty ? $0 : nil } ?? "https://cdn.cloudflare.steamstatic.com/steam/apps/\(id)/header.jpg" }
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
        let safe = CharacterSet(charactersIn:"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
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

    static func plain(_ value:String) -> String {
        // Steam descriptions are HTML fragments, never rendered as active web content.
        value.replacingOccurrences(of:"(?i)<br\\s*/?>|</(?:p|li|div)>",with:"\n",options:.regularExpression)
            .replacingOccurrences(of:"<[^>]+>",with:"",options:.regularExpression)
            .replacingOccurrences(of:"&nbsp;",with:" ")
            .replacingOccurrences(of:"&quot;",with:"\"")
            .replacingOccurrences(of:"&#39;",with:"'")
            .replacingOccurrences(of:"&amp;",with:"&")
            .replacingOccurrences(of:"&lt;",with:"<")
            .replacingOccurrences(of:"&gt;",with:">")
            .trimmingCharacters(in:.whitespacesAndNewlines)
    }

    static func item(_ obj:Object) -> StoreItem? {
        guard let id = (obj["steam_appid"] ?? obj["id"]) as? Int,id > 0,
              let title = obj["name"] as? String else { return nil }
        if let type = obj["type"] as? String,!["game","app"].contains(type) { return nil }
        if let type = obj["type"] as? Int,type != 0 { return nil }
        var game = StoreItem(id:id,name:title)
        game.image = (obj["header_image"] ?? obj["large_capsule_image"]) as? String
        let cost = (obj["price_overview"] ?? obj["price"]) as? Object ?? obj
        let code = cost["currency"] as? String ?? "CNY"
        if (obj["is_free"] as? Bool) == true { game.price = "免费" }
        else if let value = (cost["final"] ?? cost["final_price"]) as? Int,value >= 0,(cost["currency"] as? String) != nil {
            game.amount = value; game.currency = code
            game.price = (cost["final_formatted"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? money(value,code)
            game.discount = cost["discount_percent"] as? Int ?? 0
            if let initial = (cost["initial"] ?? cost["original_price"]) as? Int,initial > value {
                game.original = (cost["initial_formatted"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? money(initial,code)
                if game.discount == 0 { game.discount = Int((100-Double(value)*100/Double(initial)).rounded()) }
            }
        }
        game.description = String(plain(obj["short_description"] as? String ?? "").prefix(8000))
        game.fullDescription = String(plain((obj["about_the_game"] ?? obj["detailed_description"]) as? String ?? "").prefix(18000))
        game.languages = plain(obj["supported_languages"] as? String ?? "")
        let categories = obj["categories"] as? [Object] ?? []
        game.features = categories.compactMap { $0["description"] as? String }
        let ids = Set(categories.compactMap { $0["id"] as? Int })
        let groups: [([Int],String)] = [([2],"单人"),([1,9,20,36,37,38,39,47,48,49],"多人"),([20,36,38],"在线多人"),([9,38,39,48],"合作"),([24,37,39],"本地分屏"),([44],"远程同乐"),([23],"Steam 云存档"),([28],"完整控制器支持"),([18],"部分控制器支持"),([30],"创意工坊")]
        game.capabilities = groups.compactMap { ids.isDisjoint(with:$0.0) ? nil : $0.1 }
        game.dlc = (obj["dlc"] as? [Int] ?? []).filter { $0 > 0 }
        game.achievementTotal = (obj["achievements"] as? Object)?["total"] as? Int
        game.metacritic = (obj["metacritic"] as? Object)?["score"] as? Int
        let platforms = obj["platforms"] as? Object ?? [:]
        for (key,name) in [("windows","Windows"),("mac","macOS"),("linux","Linux")] {
            if platforms[key] as? Bool == true { game.systems.append(name) }
        }
        for (key,name) in [("pc_requirements","Windows"),("mac_requirements","macOS"),("linux_requirements","Linux")] {
            if let specs = obj[key] as? Object {
                for (field,title) in [("minimum","最低配置"),("recommended","推荐配置")] {
                    let value = plain(specs[field] as? String ?? "")
                    if !value.isEmpty { game.requirements.append((name+" · "+title,value)) }
                }
            }
        }
        game.shots = (obj["screenshots"] as? [Object] ?? []).compactMap { $0["path_full"] as? String }
        let date = (obj["release_date"] as? Object)?["date"] as? String
        game.comingSoon = (obj["release_date"] as? Object)?["coming_soon"] as? Bool
        let genres = (obj["genres"] as? [Object] ?? []).compactMap { $0["description"] as? String }
        game.genres = genres
        let fields = [("发行日期",date ?? ""),("开发商",(obj["developers"] as? [String] ?? []).joined(separator:"、")),
                      ("发行商",(obj["publishers"] as? [String] ?? []).joined(separator:"、")),("类型",genres.joined(separator:" · "))]
        game.metadata = fields.filter { !$0.1.isEmpty }
        return game
    }

    static let regions = ["cn":"中国大陆","hk":"中国香港","tw":"中国台湾","jp":"日本","us":"美国"]
    static func parameters(_ region:String) -> [String:String] {
        ["cc":regions[region] == nil ? "cn" : region,"l":"schinese"]
    }
    static func browse(_ query:String,region:String = "cn") async throws -> [String:[StoreItem]] {
        if !query.isEmpty {
            var params = parameters(region)
            params["term"] = query
            let result = try await fetch("https://store.steampowered.com/api/storesearch/",params)
            guard let items = result["items"] as? [Object] else { throw Failure.invalid }
            return ["搜索":items.compactMap(item)]
        }
        let result = try await fetch("https://store.steampowered.com/api/featuredcategories",parameters(region))
        var groups = [String:[StoreItem]]()
        for (key,title) in [("top_sellers","热销"),("specials","特惠"),("new_releases","新品"),("coming_soon","即将推出")] {
            if let items = (result[key] as? Object)?["items"] as? [Object] {
                groups[title] = items.compactMap(item)
            }
        }
        guard groups.values.contains(where:{ !$0.isEmpty }) else { throw Failure.invalid }
        return groups
    }

    static func details(_ id:Int,region:String = "cn") async throws -> StoreItem {
        var params = parameters(region)
        params["appids"] = String(id)
        let result = try await fetch("https://store.steampowered.com/api/appdetails",params)
        guard let raw = result[String(id)] as? Object,raw["success"] as? Bool == true,let data = raw["data"] as? Object,var game = item(data),game.id == id else { throw Failure.invalid }
        game.checked = .now
        return game
    }

    static func players(_ id:Int) async throws -> Int {
        let root = try await fetch("https://api.steampowered.com/ISteamUserStats/GetNumberOfCurrentPlayers/v1/",["appid":String(id)])
        guard let result = root["response"] as? Object,result["result"] as? Int == 1,
              let count = result["player_count"] as? Int,count >= 0 else { throw Failure.invalid }
        return count
    }

    static func reviews(_ id:Int,_ language:String,_ order:Int,_ cursor:String,reviewType:Int = 0,days:Int? = nil,limit:Int = 12) async throws -> OpinionPage {
        var input:Object = ["appid":id,"languages":[language],"display_language":"schinese",
                            "filter":order,"cursor":cursor,"num_per_page":limit,"purchase_type":0,"review_type":reviewType]
        if let days {
            let now = Int(Date.now.timeIntervalSince1970)
            input["date_range_end"] = now
            input["date_range_start"] = now-days*86400
        }
        let json = String(decoding:try JSONSerialization.data(withJSONObject:input),as:UTF8.self)
        let root = try await fetch("https://api.steampowered.com/IUserReviewsService/GetAppReviews/v1/",["input_json":json])
        guard let data = root["response"] as? Object else { throw Failure.invalid }
        let summary = data["query_summary"] as? Object ?? [:]
        guard let rawReviews = data["reviews"] as? [Object] else { throw Failure.invalid }
        let entries = rawReviews.compactMap { row -> SteamOpinion? in
            guard let key = row["recommendationid"],let text = row["review"] as? String,let positive = row["voted_up"] as? Bool else { return nil }
            return SteamOpinion(id:String(describing:key),text:text,positive:positive,
                                created:row["timestamp_created"] as? Int,helpful:row["votes_up"] as? Int,
                                minutes:(row["author"] as? Object)?["playtime_at_review"] as? Int)
        }
        let total = summary["total_reviews"] as? Int
        let matching = data["total_matching"] as? Int
        // Never present all-time totals as a recent score if upstream disagrees.
        let positive = summary["total_positive"] as? Int
        let comparable = reviewType == 0 && (cursor == "*" || cursor.isEmpty) &&
            (days == nil || (matching != nil && matching == total)) &&
            (total.map { $0 >= 0 } ?? false) && (positive.map { $0 >= 0 && $0 <= (total ?? -1) } ?? false)
        return OpinionPage(entries:entries,cursor:data["cursor"] as? String,count:comparable ? total : nil,
                           positive:comparable ? positive : nil,label:comparable ? summary["review_score_desc"] as? String : nil)
    }
}
