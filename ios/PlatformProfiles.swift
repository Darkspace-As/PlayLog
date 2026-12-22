import SwiftUI
import WebKit

enum LibrarySite: String, Codable, CaseIterable {
    case steam = "Steam", epic = "Epic", gog = "GOG", nintendo = "Switch"
    var address: String {
        switch self {
        case .steam: return "https://steamcommunity.com/my/games/?tab=all"
        case .epic: return "https://www.epicgames.com/account/transactions/purchases"
        case .gog: return "https://www.gog.com/account"
        case .nintendo: return "https://accounts.nintendo.com/"
        }
    }
    var hint: String {
        switch self {
        case .steam: return "本机导入当前页面显示的游戏，可分别登录多个账号"
        case .epic: return "核对购买与领取记录，排除不需要的 DLC"
        case .gog: return "读取个人游戏库，确认后加入本机或同步档案"
        case .nintendo: return "Nintendo 官方账号页 · 暂无游戏库导入"
        }
    }
    func accepts(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", let host = url.host, url.port == nil || url.port == 443 else { return false }
        let path = url.path.replacingOccurrences(of:"^/[a-z]{2}(-[A-Za-z]{2})?/",with:"/",options:.regularExpression)
        switch self {
        case .steam:
            return host == "steamcommunity.com" && url.path.range(of:"^/(profiles|id)/[^/]+/games/?$",options:.regularExpression) != nil
        case .epic, .gog:
            let hosts = self == .epic ? ["accounts.epicgames.com","www.epicgames.com"] : ["www.gog.com","gog.com"]
            return hosts.contains(host) && (path == "/account" || path.hasPrefix("/account/"))
        case .nintendo: return false
        }
    }
}

struct BrowserProfile: Codable, Identifiable {
    let site: LibrarySite
    let alias: String
    let id: UUID
    var lastRead: Date?
    var count: Int?
    @MainActor func makeBrowser() -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore(forIdentifier:id)
        return WKWebView(frame:.zero,configuration:config)
    }
}

struct ConsoleIDs: View {
    let scope: String
    let playStation: Bool
    @State private var value = ""
    @State private var saved = false
    private var storageKey:String { (playStation ? "psn.id." : "xbox.id.")+scope }
    private var player:String { value.trimmingCharacters(in:.whitespacesAndNewlines) }
    private var profile:URL? {
        guard !player.isEmpty,player.count<=64,player != ".",player != ".." else {return nil}
        let host = playStation ? "https://psnprofiles.com/" : "https://www.xbox.com/play/user/"
        guard let encoded=player.addingPercentEncoding(withAllowedCharacters:.alphanumerics) else {return nil}
        return URL(string:host+encoded)
    }
    var body: some View {
        Form {
            Section(playStation ? "PSN 在线 ID" : "Xbox 玩家代号") {
                TextField(playStation ? "输入在线 ID" : "输入玩家代号",text:$value)
                Button("保存到本机") {
                    UserDefaults.standard.set(player,forKey:storageKey)
                    saved=true
                }.disabled(player.count>64)
                if saved { Text(player.isEmpty ? "已清除" : "ID 已保存在本机").foregroundStyle(.secondary) }
            }
            Section {
                if let profile {
                    Link(destination:profile) {
                        Label(playStation ? "在 PSNProfiles 查看公开奖杯" : "在 Xbox 查看玩家档案",systemImage:"arrow.up.right.square")
                    }
                } else {Text("填写玩家 ID 后可打开公开档案。")}
            } footer: {
                Text(playStation ? "仅在点开链接时将 ID 传给第三方 PSNProfiles。对方可能尚未收录该档案。未验证身份，也不会同步奖杯。" : "未验证身份，成就可见性由 Xbox 隐私设置决定。清空后保存可移除 ID。")
            }
        }.navigationTitle(playStation ? "PlayStation" : "Xbox").textInputAutocapitalization(.never).autocorrectionDisabled()
         .onChange(of:value) { saved=false }
         .onAppear {value=UserDefaults.standard.string(forKey:storageKey) ?? ""}
    }
}
