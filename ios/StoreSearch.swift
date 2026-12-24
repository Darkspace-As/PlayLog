import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum StoreSearch {
    struct Hit: Equatable { let id:Int; let name:String; let price:String?; var image:String?=nil; var discount:Int=0; var original:String?=nil; var year:Int?=nil; var positivePercent:Int?=nil; var tags:[String]=[] }
    struct Page { let hits:[Hit]; let next:Int? }
    enum Issue: Error { case format, unavailable, httpStatus(Int) }

    // A search screen with an empty query is not a recommendation feed.
    static func nonemptyQuery(_ input:String)->String? {
        let value=input.trimmingCharacters(in:.whitespacesAndNewlines)
        return value.isEmpty ? nil:value
    }

    static func normalize(_ value:String) -> String {
        let folded=value.folding(options:[.caseInsensitive,.widthInsensitive,.diacriticInsensitive],locale:Locale(identifier:"en_US"))
        return String(folded.lowercased().filter { $0.isLetter || $0.isNumber })
    }
    // Never match a merely similar title or collapse multiple Steam products.
    // Preserve punctuation and edition words when matching product identity;
    // normalize only case, width, whitespace and trademark marks.
    static func catalogueTitleKey(_ value:String)->String {
        let folded=value.folding(options:[.caseInsensitive,.widthInsensitive],locale:Locale(identifier:"en_US"))
            .replacingOccurrences(of:"™",with:"").replacingOccurrences(of:"®",with:"")
            .replacingOccurrences(of:"’",with:"'").replacingOccurrences(of:"‘",with:"'")
            .replacingOccurrences(of:"–",with:"-").replacingOccurrences(of:"—",with:"-")
        return folded.lowercased().split(whereSeparator:{$0.isWhitespace}).joined(separator:" ")
    }
    static func exactMatch(_ title:String,hits:[Hit])->Hit? {
        let normalized=catalogueTitleKey(title)
        guard !normalized.isEmpty else {return nil}
        let matches=hits.filter{catalogueTitleKey($0.name)==normalized}
        guard Set(matches.map(\.id)).count==1 else {return nil}
        return matches.first
    }
    // Steam public tag IDs, used only as search filters (not inferred genres).
    static let genreTags=["动作":19,"冒险":21,"角色扮演":122,"策略":9,"模拟":599,"休闲":597,"竞速":699,"体育":701,"独立":492]
    static func tag(_ names:[String])->Int? {
        for name in names {
            if let exact=genreTags[name] {return exact}
            let english=["action":"动作","adventure":"冒险","rpg":"角色扮演","strategy":"策略","simulation":"模拟","casual":"休闲","racing":"竞速","sports":"体育","indie":"独立"]
            if let key=english[name.lowercased()],let tag=genreTags[key] {return tag}
        }
        return nil
    }
    static func term(_ input:String) -> String {
        let aliases=["老头环":"ELDEN RING","艾尔登法环":"ELDEN RING","大表哥2":"Red Dead Redemption 2",
            "荒野大镖客2":"Red Dead Redemption 2","黑神话":"Black Myth","黑神话悟空":"Black Myth Wukong",
            "空洞骑士":"Hollow Knight","星露谷":"Stardew Valley","星露谷物语":"Stardew Valley",
            "gta5":"Grand Theft Auto V","cs2":"Counter-Strike 2","赛博朋克":"Cyberpunk","2077":"Cyberpunk 2077"]
        return aliases[normalize(input)] ?? input
    }
    static func score(_ name:String,query:String) -> Int {
        score(name, terms: Set([normalize(query), normalize(term(query))]))
    }
    private static func score(_ name: String, terms: Set<String>) -> Int {
        let title=normalize(name)
        var best=0
        for q in terms where !q.isEmpty {
            if title==q {return 100}
            if title.hasPrefix(q) {best=max(best,80)}
            else if title.contains(q) {best=max(best,65)}
            else if q.count>=2 && q.count<=64 {
                var rest=title[...]
                for char in q {
                    guard let index=rest.firstIndex(of:char) else {rest=title[...];break}
                    rest=rest[rest.index(after:index)...]
                }
                if rest.count < title.count {best=max(best,35)}
            }
        }
        return best
    }

    // Multiple accounts can own the same Steam product. Choose its best
    // local title match once, without inferring any other account data.
    static func localMatches(_ products: [Hit], query: String) -> [Hit] {
        guard let query = nonemptyQuery(query) else { return [] }
        let terms = Set([normalize(query), normalize(term(query))])
        var hits: [Int: (value: Hit, score: Int)] = [:]
        for product in products {
            if Task.isCancelled { return [] }
            guard (1...Int(UInt32.max)).contains(product.id) else { continue }
            let rank = String(product.id) == query ? 110 : score(product.name, terms: terms)
            guard rank > (hits[product.id]?.score ?? 0) else { continue }
            hits[product.id] = (product, rank)
        }
        return hits.values.sorted {
            $0.score == $1.score ? $0.value.id < $1.value.id : $0.score > $1.score
        }.map(\.value)
    }

    static func parse(_ html:String,start:Int,total:Int) throws -> Page {
        guard html.utf8.count<=4_000_000, start>=0, total>=0 else { throw Issue.format }
        func first(_ expression:String,_ value:String) throws -> String? {
            let regex=try NSRegularExpression(pattern:expression,options:[.dotMatchesLineSeparators,.caseInsensitive])
            guard let m=regex.firstMatch(in:value,range:NSRange(value.startIndex...,in:value)),
                  let range=Range(m.range(at:1),in:value) else {return nil}
            return String(value[range])
        }
        func plain(_ text:String) -> String {
            text.replacingOccurrences(of:"<[^>]*>",with:"",options:.regularExpression)
                .replacingOccurrences(of:"&amp;",with:"&").replacingOccurrences(of:"&#39;",with:"'")
                .replacingOccurrences(of:"&quot;",with:"\"").replacingOccurrences(of:"&nbsp;",with:" ")
                .trimmingCharacters(in:.whitespacesAndNewlines)
        }
        var rows=0, hits=[Hit]()
        for fragment in html.components(separatedBy:"</a>") where fragment.contains("search_result_row") {
            rows+=1
            guard let raw=try first(#"data-ds-appid\s*=\s*["']([0-9]+)["']"#,fragment),
                  let id=Int(raw), id>0, id<=Int(UInt32.max),
                  let title=try first(#"<span[^>]*class=["']title["'][^>]*>(.*?)</span>"#,fragment) else {continue}
            let name=plain(title)
            let price=try first(#"<div[^>]*class=["']discount_final_price["'][^>]*>(.*?)</div>"#,fragment).map(plain)
            let original=try first(#"<div[^>]*class=["']discount_original_price["'][^>]*>(.*?)</div>"#,fragment).map(plain)
            let percent=try first(#"data-discount=["']([0-9]{1,3})["']"#,fragment).flatMap(Int.init) ?? 0
            let src=try first(#"<img\b[^>]*?\b(?:data-)?src=["'](https://[^"']+)["']"#,fragment)
            var image:String?
            if let raw=src,let url=URL(string:plain(raw)),url.user==nil,url.password==nil,url.port==nil,
               url.host?.hasSuffix(".steamstatic.com")==true,url.path.contains("/apps/\(id)/") {
                image=url.absoluteString
            }
            let release=try first(#"<div[^>]*class=["'][^"']*search_released[^"']*["'][^>]*>(.*?)</div>"#,fragment)
            let year=try release.flatMap { try first(#"\b((?:19|20)\d{2})\b"#,plain($0)) }.flatMap(Int.init)
            // Other store tooltips can contain discounts or unrelated percentages.
            // Only read the actual review-summary element, otherwise leave unknown.
            let reviewElement=try first(#"(<span\b[^>]*class=["'][^"']*\bsearch_review_summary\b[^"']*["'][^>]*>)"#,fragment)
            let review=try reviewElement.flatMap{try first(#"data-tooltip-html=["'][^"']*?(\d{1,3})\s*%"#,$0)}.flatMap(Int.init)
            let tagAttribute=try first(#"data-ds-tagids\s*=\s*["'](\[[0-9,\s]+\])["']"#,fragment)
            var tags=[String]()
            if let tagAttribute,tagAttribute.utf8.count<=2048,
               let ids=try? JSONDecoder().decode([Int].self,from:Data(tagAttribute.utf8)) {
                let names=Dictionary(uniqueKeysWithValues:genreTags.map{($0.value,$0.key)})
                var seen=Set<String>()
                tags=ids.compactMap{names[$0]}.filter{seen.insert($0).inserted}
            }
            if !name.isEmpty {
                hits.append(Hit(id:id,name:name,price:price,image:image,discount:min(100,percent),original:original,
                    year:year,positivePercent:review.flatMap{(0...100).contains($0) ? $0:nil},tags:tags))
            }
        }
        guard !hits.isEmpty || total<=start else { throw Issue.format }
        guard rows <= Int.max - start else { throw Issue.format }
        return Page(hits:hits,next:rows>0 && start+rows<total ? start+rows : nil)
    }

    static func catalogueMatch(_ title:String) async throws -> Hit? {
        let chinese=title.unicodeScalars.contains{(0x3400...0x9fff).contains(Int($0.value))}
        let language=chinese ? "schinese":"english"
        var hits=[Hit](), start=0
        for index in 0..<3 {
            try Task.checkCancellation()
            let page=try await self.page(board:"热销",query:title,region:"us",start:start,language:language)
            hits.append(contentsOf:page.hits)
            guard let next=page.next else {return exactMatch(title,hits:hits)}
            guard next>start else {throw Issue.format}
            start=next
            if index<2 {try await Task.sleep(for:.milliseconds(450))}
        }
        // We did not exhaust all returned results. Do not claim uniqueness.
        return nil
    }

    // Provider-returned product links only. Never infer a slug from a title,
    // attach account cookies, or treat a catalogue lookup as ownership.
    static func epicImage(in html:String,title:String)->String? {
        guard html.utf8.count<=4_000_000 else {return nil}
        let tags=try? NSRegularExpression(pattern:#"<meta\b[^>]*>"#,options:.caseInsensitive)
        let attributes=try? NSRegularExpression(pattern:#"\b(property|name|content)\s*=\s*(?:"([^"]*)"|'([^']*)')"#,options:.caseInsensitive)
        guard let tags,let attributes else {return nil}
        var values=[String:String]()
        for match in tags.matches(in:html,range:NSRange(html.startIndex...,in:html)) {
            guard let range=Range(match.range,in:html) else {continue}
            let tag=String(html[range]); var fields=[String:String]()
            for attr in attributes.matches(in:tag,range:NSRange(tag.startIndex...,in:tag)) {
                guard let keyRange=Range(attr.range(at:1),in:tag),
                      let valueRange=Range(attr.range(at:2),in:tag) ?? Range(attr.range(at:3),in:tag) else {continue}
                fields[String(tag[keyRange]).lowercased()]=String(tag[valueRange])
            }
            if let key=fields["property"] ?? fields["name"], let content=fields["content"] {
                guard ["og:title","og:image"].contains(key.lowercased()) else {continue}
                let plain=content.replacingOccurrences(of:"&amp;",with:"&").replacingOccurrences(of:"&quot;",with:"\"").replacingOccurrences(of:"&#39;",with:"'")
                if let previous=values[key.lowercased()],previous != plain {return nil}
                values[key.lowercased()]=plain
            }
        }
        guard let name=values["og:title"]?.components(separatedBy:" | ").first,
              catalogueTitleKey(name)==catalogueTitleKey(title),
              let raw=values["og:image"],var parts=URLComponents(string:raw),
              parts.scheme=="https",parts.user==nil,parts.password==nil,parts.port==nil,
              let host=parts.host,host.hasSuffix(".epicgames.com") || host.hasSuffix(".unrealengine.com") else {return nil}
        parts.query=nil;parts.fragment=nil
        guard let image=parts.url?.absoluteString,image.count<=2000 else {return nil}
        return image
    }

    static func epicPublicArtwork(page:URL,title:String) async throws -> String? {
        func product(_ url:URL)->String? {
            guard url.scheme=="https",url.host=="store.epicgames.com",url.user==nil,url.password==nil,url.port==nil,
                  url.query==nil,url.fragment==nil,
                  url.path.range(of:"^/(?:[a-z]{2}(?:-[A-Za-z]{2})?/)?p/[A-Za-z0-9_-]+/?$",options:.regularExpression) != nil else {return nil}
            return url.lastPathComponent
        }
        guard let slug=product(page) else {throw Issue.format}
        var request=URLRequest(url:page,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:10)
        request.httpShouldHandleCookies=false
        let (data,response)=try await publicSession.data(for:request)
        guard (response as? HTTPURLResponse)?.statusCode==200,
              let final=response.url,product(final)==slug,data.count<=4_000_000,
              let html=String(data:data,encoding:.utf8) else {return nil}
        return epicImage(in:html,title:title)
    }

    private static let publicSession:URLSession = {
        let config=URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies=false
        config.httpCookieStorage=nil
        config.urlCredentialStorage=nil
        config.httpMaximumConnectionsPerHost=4
        config.timeoutIntervalForResource=18
        return URLSession(configuration:config)
    }()

    // Public community catalogue only. This is not a player's schema or
    // unlock history, and cannot be used to mark achievements completed.
    struct PublicAchievement: Identifiable, Equatable {
        let id:Int
        let name:String
        let description:String
        let icon:String?
        let percent:Double?
    }
    static func parseAchievements(_ html:String,appID:Int) throws -> [PublicAchievement] {
        guard appID>0,appID<=Int(UInt32.max),html.utf8.count<=4_000_000 else {throw Issue.format}
        let flags:NSRegularExpression.Options=[.caseInsensitive,.dotMatchesLineSeparators]
        let rows=try NSRegularExpression(pattern:#"<div\b[^>]*\bclass\s*=\s*["']achieveRow["'][^>]*>"#,options:flags)
        let marks=rows.matches(in:html,range:NSRange(html.startIndex...,in:html))
        guard !marks.isEmpty,marks.count<=5000 else {throw Issue.format}
        func first(_ pattern:String,in input:String)->String? {
            guard let regex=try? NSRegularExpression(pattern:pattern,options:flags),
                  let match=regex.firstMatch(in:input,range:NSRange(input.startIndex...,in:input)),
                  let range=Range(match.range(at:1),in:input) else {return nil}
            return String(input[range])
        }
        func plain(_ raw:String)->String {
            raw.replacingOccurrences(of:"<[^>]*>",with:"",options:.regularExpression)
                .replacingOccurrences(of:"&quot;",with:"\"").replacingOccurrences(of:"&#39;",with:"'")
                .replacingOccurrences(of:"&lt;",with:"<").replacingOccurrences(of:"&gt;",with:">")
                .replacingOccurrences(of:"&nbsp;",with:" ").replacingOccurrences(of:"&amp;",with:"&")
                .trimmingCharacters(in:.whitespacesAndNewlines)
        }
        var result=[PublicAchievement]()
        for (index,mark) in marks.enumerated() {
            let start=mark.range.location+mark.range.length
            let end=index+1<marks.count ? marks[index+1].range.location:(html as NSString).length
            guard let range=Range(NSRange(location:start,length:end-start),in:html) else {throw Issue.format}
            let row=String(html[range])
            guard let text=first(#"<div\b[^>]*\bclass\s*=\s*["']achieveTxt["'][^>]*>(.*?)</div>"#,in:row),
                  let rawName=first(#"<h3\b[^>]*>(.*?)</h3>"#,in:text) else {continue}
            let name=plain(rawName)
            guard !name.isEmpty,name.count<=300 else {continue}
            let description=String(plain(first(#"<h5\b[^>]*>(.*?)</h5>"#,in:text) ?? "").prefix(2000))
            var icon:String?
            if let raw=first(#"<img\b[^>]*\bsrc\s*=\s*["'](https://[^"']+)["']"#,in:row),
               let url=URL(string:plain(raw)),url.scheme=="https",url.user==nil,url.password==nil,url.port==nil,
               let host=url.host,(host.hasSuffix(".steamstatic.com") || host=="steamcdn-a.akamaihd.net"),
               url.path.contains("/apps/\(appID)/") {
                icon=url.absoluteString
            }
            let rate=first(#"<div\b[^>]*\bclass\s*=\s*["']achievePercent["'][^>]*>\s*(\d{1,3}(?:[.,]\d+)?)\s*%"#,in:row)
                .flatMap{Double($0.replacingOccurrences(of:",",with:"."))}
                .flatMap{(0...100).contains($0) ? $0:nil}
            result.append(PublicAchievement(id:index,name:name,description:description,icon:icon,percent:rate))
        }
        guard !result.isEmpty else {throw Issue.format}
        return result
    }
    static func publicAchievements(_ appID:Int) async throws -> [PublicAchievement] {
        guard appID>0,appID<=Int(UInt32.max),
              let url=URL(string:"https://steamcommunity.com/stats/\(appID)/achievements/?l=schinese") else {throw Issue.format}
        var request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:12)
        request.httpShouldHandleCookies=false
        let (data,response)=try await publicSession.data(for:request)
        guard let http=response as? HTTPURLResponse,http.statusCode==200,
              let final=http.url,final.scheme=="https",final.host==url.host,final.user==nil,final.password==nil,final.port==nil,
              final.path.trimmingCharacters(in:CharacterSet(charactersIn:"/"))=="stats/\(appID)/achievements",
              data.count<=4_000_000,let html=String(data:data,encoding:.utf8) else {throw Issue.unavailable}
        return try parseAchievements(html,appID:appID)
    }

    static func page(board:String,query:String,region:String,start:Int,tag:Int?=nil,language:String="schinese") async throws -> Page {
        var parts=URLComponents(string:"https://store.steampowered.com/search/results/")!
        var params=["cc":region,"l":language,"start":String(start),"count":"25","infinite":"1","category1":"998","query":""]
        if let tag {params["tags"]=String(tag)}
        if !query.isEmpty {params["term"]=term(query)}
        else {
            params["filter"]=["热销":"topsellers","特惠":"specials","新品":"popularnew","即将推出":"comingsoon"][board]
            if board=="特惠" {params["specials"]="1"}
        }
        parts.queryItems=params.map{URLQueryItem(name:$0.key,value:$0.value)}
        parts.percentEncodedQuery=parts.percentEncodedQuery?.replacingOccurrences(of:"+",with:"%2B")
        guard let url=parts.url else { throw Issue.format }
        var request=URLRequest(url:url,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:12)
        request.httpShouldHandleCookies=false
        let (data,response)=try await publicSession.data(for:request)
        guard let http=response as? HTTPURLResponse, let final=http.url,
              final.scheme=="https",final.host==url.host,final.user==nil,final.password==nil,
              final.port==nil,final.path==url.path else {throw Issue.unavailable}
        guard http.statusCode==200 else {throw Issue.httpStatus(http.statusCode)}
        guard data.count<=5_000_000,
              let obj=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let html=obj["results_html"] as? String,
              let total=(obj["total_count"] as? Int) ?? (obj["total_count"] as? String).flatMap(Int.init) else {throw Issue.format}
        return try parse(html,start:start,total:total)
    }
}
