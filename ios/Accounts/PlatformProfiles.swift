import SwiftUI
import WebKit

extension LibrarySite {
    var address: String {
        switch self {
        case .steam: return "https://steamcommunity.com/my/games/?tab=all"
        case .epic: return "https://www.epicgames.com/account/transactions/purchases"
        case .gog: return "https://www.gog.com/account"
        case .nintendo: return "https://accounts.nintendo.com/"
        case .xbox: return "https://www.xbox.com/play/user/"
        case .psn: return "https://psnprofiles.com/"
        }
    }
    var hint: String {
        switch self {
        case .steam: return "独立登录 · 可见游戏与累计时长"
        case .epic: return "购买与领取记录 · 可排除 DLC"
        case .gog: return "公开游戏与时长 · 或登录读取购买库"
        case .nintendo: return "Nintendo 网页 · 购买记录与游玩时间"
        case .xbox: return "玩家代号 · 游戏与成就"
        case .psn: return "PlayStation 在线 ID · 游戏与奖杯"
        }
    }
    var symbol:String {
        switch self {
        case .psn: return "playstation.logo"
        case .xbox: return "xbox.logo"
        case .nintendo: return "gamecontroller.fill"
        default: return "person.crop.circle.fill"
        }
    }
    func accepts(_ url: URL?) -> Bool {
        guard let url, url.scheme=="https", let host=url.host,url.user==nil,url.password==nil,url.port==nil || url.port==443 else {return false}
        let path=url.path.replacingOccurrences(of:"^/[a-z]{2}(-[A-Za-z]{2})?/",with:"/",options:.regularExpression)
        switch self {
        case .steam:
            return host=="steamcommunity.com" && url.path.range(of:"^/(profiles|id)/[A-Za-z0-9_-]+/games/?$",options:.regularExpression) != nil
        case .epic:
            return ["accounts.epicgames.com","www.epicgames.com"].contains(host) && (path=="/account" || path.hasPrefix("/account/"))
        case .gog:
            return ["www.gog.com","gog.com"].contains(host) && path.range(of:"^/account(?:/games)?/?$",options:.regularExpression) != nil
        case .nintendo: return ["accounts.nintendo.com","ec.nintendo.com"].contains(host)
        case .psn: return host=="psnprofiles.com" && url.pathComponents.count==2
        case .xbox: return host=="www.xbox.com" && path.hasPrefix("/play/user/")
        }
    }
}

extension BrowserProfile {
    var bannerTitle: String {
        for candidate in [nickname,remoteName] {
            if let value = candidate?.trimmingCharacters(in:.whitespacesAndNewlines), !value.isEmpty { return value }
        }
        if site.console, let id = externalID, !id.isEmpty { return id }
        return alias
    }

    var page:URL? {
        if site == .psn || site == .xbox {
            guard let externalID,!externalID.isEmpty,externalID != ".",externalID != "..",
                  let player=externalID.addingPercentEncoding(withAllowedCharacters:.alphanumerics) else {return nil}
            return URL(string:site.address+player)
        }
        return URL(string:site.address)
    }
    @MainActor func makeBrowser() -> WKWebView {
        let config=WKWebViewConfiguration()
        config.websiteDataStore=WKWebsiteDataStore(forIdentifier:id)
        return WKWebView(frame:.zero,configuration:config)
    }

    @MainActor func preview(in browser:WKWebView) async throws -> AccountReading {
        guard let url=browser.url,site.accepts(url),
              let file=Bundle.main.url(forResource:"AccountRead",withExtension:"js") else {throw LedgerError.invalid}
        if site == .steam {
            let privatePage = try? await browser.callAsyncJavaScript(
                "return Array.from(document.querySelectorAll('.profile_private_info, .profile_private_info_text')).some(el=>!el.hidden && el.getClientRects().length>0 && getComputedStyle(el).visibility!=='hidden')",
                arguments:[:],in:nil,contentWorld:.defaultClient) as? Bool
            if privatePage == true {throw ProfileReadIssue.privateProfile}
        }
        let js=try String(contentsOf:file,encoding:.utf8)
        let script="""
        try {
        \(js)
        } catch (error) {
            if (error.message === 'playlog-sign-in-required') return 'sign-in-required';
            if (error.message === 'playlog-no-readable-rows') return 'no-readable-rows';
            throw error;
        }
        """
        let result=try await browser.callAsyncJavaScript(script,arguments:["platform":site.rawValue],in:nil,contentWorld:.defaultClient)
        if (result as? String)=="sign-in-required" {throw ProfileReadIssue.signIn}
        if (result as? String)=="no-readable-rows" {throw ProfileReadIssue.empty}
        guard let text=result as? String,text.utf8.count<=16_000_000 else {throw LedgerError.invalid}
        let rows=try JSONDecoder().decode([Candidate].self,from:Data(text.utf8))
        let nameScript = """
        const el=document.querySelector('.profile_small_header_name a, .actual_persona_name, .profile_header .persona_name, .menu-username, [data-testid="display-name"]');
        return (el?.textContent || '').trim().slice(0,64)
        """
        let name=try? await browser.callAsyncJavaScript(nameScript,arguments:[:],in:nil,contentWorld:.defaultClient) as? String
        guard browser.url==url,!Task.isCancelled else {throw LedgerError.stale}
        if site == .psn || site == .xbox {
            guard url.lastPathComponent.lowercased()==externalID?.lowercased() else {throw LedgerError.identity}
        }
        guard !rows.isEmpty else {throw ProfileReadIssue.empty}
        let owner = site == .steam ? url.pathComponents.dropFirst().prefix(2).joined(separator:"/") : nil
        let expected=try? await browser.callAsyncJavaScript("return globalThis.playlogReadState?.expected ?? null",arguments:[:],in:nil,contentWorld:.defaultClient) as? Int
        guard browser.url==url,!Task.isCancelled else {throw LedgerError.stale}
        return try AccountReading(self,rows:rows,owner:owner,name:name,expected:expected)
    }
}
enum ProfileReadIssue:Error {case empty,signIn,privateProfile}

struct AccountBadge:View {
    let profile:BrowserProfile
    var body:some View {
        Group {
            if let data=profile.portrait,let image=UIImage(data:data) {
                Image(uiImage:image).resizable().scaledToFill()
            } else {
                PlatformMark(site:profile.site,size:29).foregroundStyle(profile.site.ink)
            }
        }.frame(width:48,height:48).background(.thinMaterial,in:.circle).clipShape(.circle)
    }
}

extension BrowserProfile {
    // Opt-in refresh uses the public page only, separate from the player's login.
    @MainActor func publicSteamPreview(owner:String) async throws -> AccountReading {
        guard site == .steam, owner.range(of:"^(profiles|id)/[A-Za-z0-9_-]+$",options:.regularExpression) != nil,
              let url=URL(string:"https://steamcommunity.com/"+owner+"/games/?tab=all") else {throw LedgerError.invalid}
        let configuration=WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let view=WKWebView(frame:CGRect(x:0,y:0,width:390,height:840),configuration:configuration)
        defer {view.stopLoading()}
        view.load(URLRequest(url:url,timeoutInterval:12))
        var attempts=0
        for index in 0..<8 {
            try await Task.sleep(for:.seconds(2))
            guard !view.isLoading else {continue}
            if view.url?.host=="steamcommunity.com",view.url?.path.hasPrefix("/login")==true {
                throw ProfileReadIssue.signIn
            }
            guard site.accepts(view.url) else {continue}
            attempts+=1
            do {
                let result=try await preview(in:view)
                guard result.profile.externalID==owner else {throw LedgerError.identity}
                return result
            }
            catch ProfileReadIssue.empty where index<7 && attempts<2 {continue}
            catch let error as NSError where error.domain == WKError.errorDomain && index<7 && attempts<2 {
                // A navigation or SPA can replace the document during a read.
                continue
            }
        }
        throw ProfileReadIssue.empty
    }
}

extension LibrarySite {
    // Only extract the player identifier. The browser never loads a pasted URL.
    func publicPlayer(_ input:String)->String? {
        let raw=input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !raw.isEmpty,raw.count<=1024,!raw.contains("\\"),
              raw.rangeOfCharacter(from:.controlCharacters)==nil else {return nil}
        if self == .steam,raw.range(of:"^[0-9]{17}$",options:.regularExpression) != nil {return "profiles/"+raw}
        if self == .steam,raw.range(of:"^(profiles/[0-9]{17}|id/[A-Za-z0-9_-]{1,64})$",options:.regularExpression) != nil {return raw}
        var player=raw
        if raw.contains("/") {
            guard let url=URL(string:raw),url.scheme=="https",url.user==nil,url.password==nil,
                  url.port==nil || url.port==443 else {return nil}
            var parts=Array(url.pathComponents.dropFirst())
            if self == .steam {
                guard url.host=="steamcommunity.com",parts.count==2 || (parts.count==3 && parts.last=="games") else {return nil}
                let owner=parts[0]+"/"+parts[1]
                guard owner.range(of:"^(profiles/[0-9]{17}|id/[A-Za-z0-9_-]{1,64})$",options:.regularExpression) != nil else {return nil}
                return owner
            }
            if self == .xbox,parts.first?.range(of:"^[a-z]{2}(-[A-Za-z]{2})?$",options:.regularExpression) != nil {parts.removeFirst()}
            guard (self == .psn && url.host=="psnprofiles.com" && parts.count==1) ||
                  (self == .xbox && url.host=="www.xbox.com" && parts.count==3 && parts.prefix(2).elementsEqual(["play","user"])),
                  let last=parts.last else {return nil}
            player=last
        }
        guard self == .psn || self == .xbox,player.count<=64,!player.isEmpty,
              player != ".",player != "..",!player.contains("/"),!player.contains("\\"),
              !player.contains(":"),player.rangeOfCharacter(from:.controlCharacters)==nil else {return nil}
        return player
    }
}


// Read-only capability overview; the actual account page separately reports
// per-field coverage and last successful read. No simulated zero statistics.
struct PlatformCapabilitiesPage:View {
    private func capability(_ site:LibrarySite)->String {
        switch site {
        case .steam:return "游戏官网公开库或服务器授权。读取游戏、可见时长与成就；游戏隐私会影响覆盖率。"
        case .epic:return "官方购买与领取记录、桌面 Heroic。时长与成就没有从订单获得；未分类商品保留原 ID。"
        case .gog:return "公开游戏和分钟、图片；另有网页登录购买库。公开页无法包含全部私有资产，公开资料也不是账号认证。"
        case .xbox:return "官方玩家页面中可见的游戏与成就，视实际页面和隐私而定。"
        case .psn:return "PSNProfiles 公开玩家页；支持读取可见奖杯进度，未接入 Sony 私有接口。"
        case .nintendo:return "Nintendo 官方网页可见的购买或游戏记录；不保证覆盖卡带或全部时长。"
        }
    }
    var body:some View {
        List {
            ForEach(LibrarySite.allCases,id:\.self) {site in
                HStack(alignment:.top,spacing:12) {
                    PlatformMark(site:site,size:24).foregroundStyle(site.ink).frame(width:38,height:38)
                    VStack(alignment:.leading,spacing:5) {
                        Text(site == .nintendo ? "Nintendo Switch":site.rawValue).font(.headline)
                        Text(capability(site)).font(.subheadline).foregroundStyle(.secondary)
                    }
                }.padding(.vertical,4)
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"平台数据支持"))
    }
}

// Catalogue enrichment is separate from authenticated account reading.
extension Candidate {
    func resolveEpicCatalogue() async throws -> (id:Int?,image:String?,native:String?,name:String?) {
        var native:String?
        if cover.isEmpty,let link=epicStoreURL,let page=Self.epicProductURL(link) {
            native=try? await StoreSearch.epicPublicArtwork(page:page,title:title)
        }
        try Task.checkCancellation()
        // Native art does not resolve the Steam metadata identity. Continue
        // matching even when the Epic product image was found successfully.
        let hit:StoreSearch.Hit?
        if steamMetadataID != nil {hit=nil}
        else {hit=try await StoreSearch.catalogueMatch(title)}
        let found=steamMetadataID ?? hit?.id
        guard let id=found else {return (nil,nil,native,nil)}
        try Task.checkCancellation()
        let detail=try? await SteamStore.details(id)
        try Task.checkCancellation()
        // A confirmed Steam App ID supplies a localized name, not entitlement
        // or personal progress. A failed details request leaves it retryable.
        return (id,detail?.image ?? hit?.image,native,detail?.name)
    }
}
