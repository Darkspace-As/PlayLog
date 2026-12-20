import SwiftUI
import WebKit
import CryptoKit

struct Candidate: Codable, Identifiable {
    let title, appId, cover: String
    var id: String { appId }
}

struct StoreBrowser: UIViewRepresentable {
    let browser: WKWebView
    func makeUIView(context:Context) -> WKWebView { browser }
    func updateUIView(_ view:WKWebView,context:Context) {}
}

struct LoginSheet: View {
    let store: String
    let base: URL
    let key: String
    @Environment(\.dismiss) private var dismiss
    @State private var browser: WKWebView = {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        return WKWebView(frame:.zero,configuration:config)
    }()
    @State private var items = [Candidate]()
    @State private var selected = Set<String>()
    @State private var alias = "主账号"
    @State private var busy = false
    @State private var error = ""
    @State private var address = ""

    @MainActor func read() async {
        busy = true
        defer { busy = false }
        do {
            guard let file = Bundle.main.url(forResource:"AccountRead",withExtension:"js") else { throw SyncProblem.rejected }
            let js = try String(contentsOf:file,encoding:.utf8)
            let result = try await browser.callAsyncJavaScript(js,arguments:["platform":store],in:nil,contentWorld:.defaultClient)
            guard let string = result as? String else { throw SyncProblem.rejected }
            let list = try JSONDecoder().decode([Candidate].self,from:Data(string.utf8))
            guard !list.isEmpty else { throw SyncProblem.rejected }
            items = list
            selected = Set(list.map(\.id))
            error = ""
        } catch { self.error = "未读取到列表。请确认已登录并进入账号页，或稍后重试。原档案未改动。" }
    }

    @MainActor func send() async {
        busy = true
        defer { busy = false }
        let account = alias.trimmingCharacters(in:.whitespacesAndNewlines)
        let batch: [[String:Any]] = items.filter { selected.contains($0.id) }.map { game in
            let bytes = Data([store,account,game.appId].joined(separator:"\u{0}").utf8)
            let id = SHA256.hash(data:bytes).map { String(format:"%02x",$0) }.joined()
            return ["id":"lib-"+id,"title":game.title,"platform":store,"account":account,
                    "appId":game.appId,"cover":game.cover,"kind":"library","device":"导入","start":0,"end":0,"rev":0]
        }
        do {
            for i in stride(from:0,to:batch.count,by:100) {
                var req = URLRequest(url:base.appending(path:"library"))
                req.httpMethod = "POST"
                req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
                req.setValue("application/json",forHTTPHeaderField:"Content-Type")
                req.httpBody = try JSONSerialization.data(withJSONObject:Array(batch[i..<min(batch.count,i+100)]))
                let (_,response) = try await URLSession.shared.data(for:req)
                guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
            }
            dismiss()
        } catch { self.error = "同步未完成。之前成功的批次已保留，可重试。" }
    }

    var body: some View {
        NavigationStack {
            VStack {
                if items.isEmpty {
                    Text(address).font(.caption).foregroundStyle(.secondary)
                    StoreBrowser(browser:browser)
                    Button("登录后读取"+(store == "Epic" ? "购买与领取记录" : "游戏库")) { Task { await read() } }
                        .buttonStyle(.borderedProminent)
                } else {
                    List {
                        Section {
                            TextField("账号别名",text:$alias)
                            Button(selected.isEmpty ? "全选" : "取消全选") {
                                selected = selected.isEmpty ? Set(items.map(\.id)) : []
                            }
                        } footer: {
                            Text(store == "Epic" ? "订单可能含 DLC 和其他商品，请核对后同步。" : "不同账号请填写不同别名。")
                        }
                        ForEach(items) { game in
                            Button {
                                if !selected.insert(game.id).inserted { selected.remove(game.id) }
                            } label: {
                                Label(game.title,systemImage:selected.contains(game.id) ? "checkmark.circle.fill" : "circle")
                            }
                        }
                    }
                    Button("同步所选 · "+String(selected.count)) { Task { await send() } }
                        .buttonStyle(.borderedProminent)
                        .disabled(selected.isEmpty || alias.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
                if busy { ProgressView() }
                if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(.red) }
            }
            .navigationTitle(store+" 登录").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("关闭") { dismiss() } }
            .disabled(busy)
            .onReceive(browser.publisher(for:\.url)) { address = $0?.host ?? "" }
            .onAppear {
                let path = store == "Epic" ? "https://accounts.epicgames.com/account/transactions/purchases" : "https://www.gog.com/account"
                browser.load(URLRequest(url:URL(string:path)!))
            }
        }.interactiveDismissDisabled(busy)
    }
}

struct Accounts: View {
    let base: URL
    let key: String
    let reload: () async -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scene
    @State private var store = ""
    @State private var show = false
    @State private var message = ""
    @State private var waiting = false

    @MainActor func steam() async {
        var req = URLRequest(url:base.appending(path:"steam/start"))
        req.httpMethod = "POST"
        req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        do {
            let (data,_) = try await URLSession.shared.data(for:req)
            let response = try JSONDecoder().decode([String:String].self,from:data)
            guard let link = URL(string:response["url"] ?? ""),link.scheme == "https",link.host == "steamcommunity.com" else { throw SyncProblem.rejected }
            waiting = true
            message = "请在 Steam 完成登录，返回后刷新。"
            openURL(link)
        } catch { message = "请检查服务器连接及 Steam Web API 配置。" }
    }

    var body: some View {
        List {
            Section("选择平台") {
                ForEach(["Steam","Epic","GOG"],id:\.self) { name in
                    Button {
                        if name == "Steam" { Task { await steam() } }
                        else { store = name; show = true }
                    } label: {
                        HStack(spacing:14) {
                            Text(String(name.prefix(1))).font(.title2.bold()).foregroundStyle(.white)
                                .frame(width:46,height:46).background(name == "Epic" ? Color.black : name == "Steam" ? Color.blue : Color.purple,in:.rect(cornerRadius:13))
                            VStack(alignment:.leading) {
                                Text(name).bold().foregroundStyle(.primary)
                                Text(name == "Steam" ? "游戏库与可见时长" : name == "Epic" ? "购买与领取记录 · 试验" : "游戏库 · 试验").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("登录").font(.subheadline.bold())
                        }
                    }
                }
                LabeledContent("Amazon Games",value:"暂不支持登录")
            }
            if !message.isEmpty { Text(message) }
            Section("同步说明") {
                Text("Steam 在系统浏览器登录。Epic 和 GOG 在临时网页登录，关闭后不保留登录状态。仅所选条目会发送给个人服务器。")
            }
        }.navigationTitle("游戏账号")
        .sheet(isPresented:$show,onDismiss:{ Task { await reload() } }) {
            LoginSheet(store:store,base:base,key:key)
        }
        .onChange(of:scene) { _,phase in
            if phase == .active && waiting {
                waiting = false
                message = "请以 Steam 返回页的同步结果为准。"
                Task { await reload() }
            }
        }
    }
}
