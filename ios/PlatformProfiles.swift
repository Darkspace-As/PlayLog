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
        case .gog: return "个人游戏库 · 分页读取"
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
        case .epic,.gog:
            let hosts=self == .epic ? ["accounts.epicgames.com","www.epicgames.com"] : ["www.gog.com","gog.com"]
            return hosts.contains(host) && (path=="/account" || path.hasPrefix("/account/"))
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
        let js=try String(contentsOf:file,encoding:.utf8)
        let script="""
        try {
        \(js)
        } catch (error) {
            if (error.message === 'playlog-sign-in-required') return 'sign-in-required';
            throw error;
        }
        """
        let result=try await browser.callAsyncJavaScript(script,arguments:["platform":site.rawValue],in:nil,contentWorld:.defaultClient)
        if (result as? String)=="sign-in-required" {throw ProfileReadIssue.signIn}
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
enum ProfileReadIssue:Error {case empty,signIn}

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
        for index in 0..<8 {
            try await Task.sleep(for:.seconds(2))
            guard !view.isLoading,site.accepts(view.url) else {continue}
            do {return try await preview(in:view)}
            catch ProfileReadIssue.empty where index<7 {continue}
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
