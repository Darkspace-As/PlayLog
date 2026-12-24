import Foundation
import CoreFoundation

/// Public GOG profile reader. No sign-in cookies, third-party proxy, or
/// arbitrary pasted destination. A failed page never produces a snapshot.
enum GOGPublic {
    static func username(_ input:String)->String? {
        let value=input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty,value.count<=1024,!value.contains("\\") else {return nil}
        var name=value
        if value.contains("/") {
            guard let url=URL(string:value),url.scheme=="https",
                  ["gog.com","www.gog.com"].contains(url.host ?? ""),
                  url.user==nil,url.password==nil,url.port==nil || url.port==443,
                  url.query==nil,url.fragment==nil else {return nil}
            let parts=Array(url.pathComponents.dropFirst())
            guard parts.count==2 || (parts.count==3 && parts[2]=="games"),parts[0]=="u" else {return nil}
            name=parts[1]
        }
        guard name != ".",name != "..",name.range(of:"^[\\p{L}\\p{N}_.-]{1,100}$",options:.regularExpression) != nil else {return nil}
        return name
    }

    static func requestURL(owner:String,page:Int)->URL? {
        guard username(owner)==owner,(1...200).contains(page) else {return nil}
        var url=URLComponents()
        url.scheme="https";url.host="www.gog.com";url.path="/u/"+owner+"/games/stats"
        url.queryItems=[URLQueryItem(name:"sort",value:"total_playtime"),URLQueryItem(name:"order",value:"desc"),URLQueryItem(name:"page",value:String(page))]
        return url.url
    }

    private static func integer(_ value:Any?,max:Int)->Int? {
        guard let number=value as? NSNumber,CFGetTypeID(number) != CFBooleanGetTypeID(),
              let result=Int(number.stringValue),(0...max).contains(result) else {return nil}
        return result
    }
    private static func identifier(_ value:Any?)->String? {
        let id=(value as? String) ?? integer(value,max:Int.max).map{String($0)}
        guard let id,id.range(of:"^[1-9][0-9]{0,19}$",options:.regularExpression) != nil else {return nil}
        return id
    }
    private static func cover(_ raw:Any?)->String {
        guard let raw=raw as? String,raw.count<=2000,
              var url=URLComponents(string:raw.hasPrefix("//") ? "https:"+raw:raw),
              url.scheme=="https",url.host?.hasSuffix(".gog-statics.com")==true,
              url.user==nil,url.password==nil,url.port==nil else {return ""}
        url.query=nil;url.fragment=nil
        return url.string ?? ""
    }

    struct Page {
        let page,pages,total:Int
        let rows:[Candidate]
        let player:String?
    }
    static func decode(_ data:Data)throws->Page {
        guard data.count<=4*1024*1024,
              let root=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let page=integer(root["page"],max:200),page>=1,
              let pages=integer(root["pages"],max:200),let total=integer(root["total"],max:10000),
              let embedded=root["_embedded"] as? [String:Any],
              let items=embedded["items"] as? [[String:Any]],items.count<=total,
              (pages==0 ? page==1 && total==0:page<=pages) else {throw LedgerError.invalid}
        var rows=[Candidate](),players=Set<String>(),ids=Set<String>()
        for item in items {
            guard let game=item["game"] as? [String:Any],let id=identifier(game["id"]),
                  let title=game["title"] as? String,ids.insert(id).inserted else {throw LedgerError.invalid}
            var row=Candidate(title:title.trimmingCharacters(in:.whitespacesAndNewlines),appId:id,cover:cover(game["image"]))
            if let raw=item["stats"], !(raw is NSNull), !(raw is [String:Any]) {throw LedgerError.invalid}
            if let stats=item["stats"] as? [String:Any],!stats.isEmpty {
                // Stats is keyed by the public player's numeric id. Ambiguous
                // maps must not apply another player's minutes.
                guard stats.count==1,let pair=stats.first,let player=identifier(pair.key),
                      let values=pair.value as? [String:Any] else {throw LedgerError.identity}
                players.insert(player)
                row.minutes=integer(values["playtime"],max:100_000_000)
            }
            let raw=(game["productType"] as? String)?.lowercased()
            switch raw {
            case "game","basegame":row.productKind="game"
            case "dlc","addon","expansion":row.productKind="dlc"
            case "extra","soundtrack","other":row.productKind="other"
            default:break
            }
            guard row.valid else {throw LedgerError.invalid}
            rows.append(row)
        }
        guard players.count<=1 else {throw LedgerError.identity}
        return Page(page:page,pages:pages,total:total,rows:rows,player:players.first)
    }

    // Dependency injection permits deterministic full pagination/identity tests.
    static func collect(owner:String,pinned:String?=nil,fetch:(URL) async throws->Data) async throws->(rows:[Candidate],player:String?) {
        try Task.checkCancellation()
        if let pinned,identifier(pinned) != pinned {throw LedgerError.identity}
        guard let firstURL=requestURL(owner:owner,page:1) else {throw LedgerError.invalid}
        let firstData=try await fetch(firstURL)
        let first=try decode(firstData)
        guard first.page==1 else {throw LedgerError.invalid}
        if let pinned,let player=first.player,pinned != player {throw LedgerError.identity}
        guard first.total>0,!first.rows.isEmpty else {throw ProfileReadIssue.empty}
        var rows=first.rows,ids=Set(rows.map(\.id)),player=first.player
        if first.pages>1 {
            for index in 2...first.pages {
                try Task.checkCancellation()
                guard let url=requestURL(owner:owner,page:index) else {throw LedgerError.invalid}
                let data=try await fetch(url)
                let next=try decode(data)
                guard next.page==index,next.pages==first.pages,next.total==first.total,
                      !next.rows.isEmpty else {throw LedgerError.invalid}
                if let current=next.player {
                    if let player=player ?? pinned,player != current {throw LedgerError.identity}
                    player=current
                }
                for row in next.rows {
                    guard ids.insert(row.id).inserted else {throw LedgerError.invalid}
                    rows.append(row)
                }
                guard rows.count<=first.total else {throw LedgerError.invalid}
            }
        }
        try Task.checkCancellation()
        if let pinned,player != pinned {throw LedgerError.identity}
        guard rows.count==first.total else {throw LedgerError.invalid}
        return (rows,player)
    }

    // The public endpoint may limit an entire device, not a single alias.
    // Persist one date only. Never persist the URL, headers or player details.
    struct Delay:LocalizedError {
        let until:Date
        var errorDescription:String? {
            "GOG 公开服务暂时不可用，可在 "+until.formatted(date:.abbreviated,time:.standard)+" 后重试。"
        }
    }
    private static let delayKey="playlog.games.gog.public.available.v1"
    private static let delayLock=NSLock()
    private static let maximumDelay:TimeInterval=24*60*60
    // Repair an old excessive value once. Simply clipping on every read
    // would move the end of the delay forward forever across restarts.
    private static func storedDelay(_ defaults:UserDefaults,now:Date) -> Date? {
        guard let raw=defaults.object(forKey:delayKey) else {return nil}
        guard let date=raw as? Date,date.timeIntervalSince1970.isFinite,date>now else {
            defaults.removeObject(forKey:delayKey)
            return nil
        }
        let deadline=now.addingTimeInterval(maximumDelay)
        guard date<=deadline else {
            defaults.set(deadline,forKey:delayKey)
            return deadline
        }
        return date
    }
    static func cooldown(defaults:UserDefaults,now:Date=Date()) -> Delay? {
        delayLock.lock();defer {delayLock.unlock()}
        return storedDelay(defaults,now:now).map(Delay.init)
    }
    private static func nextDate(_ value:String?,now:Date) -> Date? {
        guard let value,value.utf8.count<=128 else {return nil}
        let text=value.trimmingCharacters(in:.whitespacesAndNewlines)
        if !text.isEmpty,text.utf8.allSatisfy({$0>=48 && $0<=57}) {
            let seconds=UInt64(text) ?? UInt64.max
            return now.addingTimeInterval(min(Double(seconds),maximumDelay))
        }
        let formatter=DateFormatter()
        formatter.locale=Locale(identifier:"en_US_POSIX")
        formatter.timeZone=TimeZone(secondsFromGMT:0)
        formatter.isLenient=false
        for format in ["EEE, dd MMM yyyy HH:mm:ss 'GMT'","EEEE, dd-MMM-yy HH:mm:ss 'GMT'","EEE MMM d HH:mm:ss yyyy"] {
            formatter.dateFormat=format
            if let date=formatter.date(from:text) {return date}
        }
        return nil
    }
    static func recordDelay(status:Int,retryAfter:String?,defaults:UserDefaults,now:Date=Date()) -> Delay? {
        guard status==429 || status==503 else {return nil}
        let suggested=nextDate(retryAfter,now:now) ?? now.addingTimeInterval(300)
        let next=min(now.addingTimeInterval(maximumDelay),max(now.addingTimeInterval(10),suggested))
        delayLock.lock();defer {delayLock.unlock()}
        let previous=storedDelay(defaults,now:now) ?? .distantPast
        let until=max(previous,next)
        defaults.set(until,forKey:delayKey)
        return Delay(until:until)
    }

    private final class NoRedirect:NSObject,URLSessionTaskDelegate {
        func urlSession(_ session:URLSession,task:URLSessionTask,willPerformHTTPRedirection response:HTTPURLResponse,
                        newRequest request:URLRequest,completionHandler:@escaping (URLRequest?)->Void) {completionHandler(nil)}
    }

    static func read(owner:String,pinned:String?=nil) async throws->(rows:[Candidate],player:String?) {
        let config=URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies=false;config.httpCookieStorage=nil;config.urlCredentialStorage=nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest=15;config.timeoutIntervalForResource=90
        let session=URLSession(configuration:config,delegate:NoRedirect(),delegateQueue:nil)
        defer {session.invalidateAndCancel()}
        let started=Date()
        return try await collect(owner:owner,pinned:pinned) {url in
            try Task.checkCancellation()
            if let delay=cooldown(defaults:.standard) {throw delay}
            guard Date().timeIntervalSince(started)<90 else {throw LedgerError.stale}
            var request=URLRequest(url:url,timeoutInterval:15)
            request.setValue("application/hal+json, application/json",forHTTPHeaderField:"Accept")
            let (bytes,response)=try await session.bytes(for:request)
            guard let http=response as? HTTPURLResponse,http.url==url else {throw LedgerError.invalid}
            try Task.checkCancellation()
            if [401,403,404].contains(http.statusCode) {throw ProfileReadIssue.privateProfile}
            if let delay=recordDelay(status:http.statusCode,retryAfter:http.value(forHTTPHeaderField:"Retry-After"),
                                     defaults:.standard) {throw delay}
            guard http.statusCode==200,http.expectedContentLength<=4*1024*1024 else {throw LedgerError.invalid}
            var data=Data()
            for try await byte in bytes {
                guard data.count<4*1024*1024,Date().timeIntervalSince(started)<100 else {throw LedgerError.invalid}
                data.append(byte)
            }
            return data
        }
    }
}

extension BrowserProfile {
    func publicGOGPreview(owner:String) async throws->AccountReading {
        guard site == .gog,GOGPublic.username(owner)==owner,
              externalID==nil || externalID==owner else {throw LedgerError.identity}
        let result=try await GOGPublic.read(owner:owner,pinned:publicPlayerID)
        if let old=publicPlayerID,old != result.player {throw LedgerError.identity}
        var copy=self
        // A newly identified player needs a fresh opt-in, even on legacy profiles.
        if publicPlayerID==nil {copy.automatic=false}
        copy.publicPlayerID=result.player
        return try AccountReading(copy,rows:result.rows,owner:owner,name:owner,expected:result.rows.count)
    }
}
