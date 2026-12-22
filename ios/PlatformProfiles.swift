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
    @State private var psn = ""
    @State private var xbox = ""
    @State private var saved = false
    var body: some View {
        Form {
            Section("PlayStation") {
                TextField("PSN 在线 ID",text:$psn)
                Link("PlayStation 账号",destination:URL(string:"https://www.playstation.com/")!)
            }
            Section("Xbox") {
                TextField("Xbox 玩家代号",text:$xbox)
                Link("Xbox 档案",destination:URL(string:"https://www.xbox.com/play/user/"+(xbox.addingPercentEncoding(withAllowedCharacters:.alphanumerics) ?? ""))!)
            }
            Section {
                Button("保存到本机") {
                    UserDefaults.standard.set([psn,xbox],forKey:"console.ids."+scope)
                    saved = true
                }.disabled(psn.count > 64 || xbox.count > 64)
                if saved { Text("已保存 ID").foregroundStyle(.secondary) }
            } footer: { Text("仅作本机标记。未验证身份，也不会自动读取 PS 奖杯或 Xbox 成就。清空后保存可删除。") }
        }.navigationTitle("主机玩家 ID").textInputAutocapitalization(.never).autocorrectionDisabled()
         .onChange(of:psn) { saved=false }.onChange(of:xbox) { saved=false }
         .onAppear {
            if let ids=UserDefaults.standard.stringArray(forKey:"console.ids."+scope),ids.count==2 {
                psn=ids[0];xbox=ids[1]
            }
         }
    }
}
