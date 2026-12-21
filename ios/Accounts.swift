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
    @Environment(\.playlogArchive) private var archive
    @Environment(\.playlogProof) private var proof
    let store: String
    let initialAlias: String
    let base: URL?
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
    @State private var sending = false
    @State private var error = ""
    @State private var address = ""
    @State private var pageURL = ""
    @State private var loadTicket = UUID()
    @State private var showItems = false

    private var accountPage: Bool {
        guard let url = browser.url,url.scheme == "https",let host = url.host,(url.path == "/account" || url.path.hasPrefix("/account/")) else { return false }
        return store == "Epic" ? ["accounts.epicgames.com","www.epicgames.com"].contains(host) : ["www.gog.com","gog.com"].contains(host)
    }

    @MainActor func read(automatic: Bool = false) async {
        guard !busy,accountPage,items.isEmpty else { return }
        let target=browser.url,ticket=loadTicket
        busy = true
        defer { busy = false }
        do {
            guard let file = Bundle.main.url(forResource:"AccountRead",withExtension:"js") else { throw SyncProblem.rejected }
            let js = try String(contentsOf:file,encoding:.utf8)
            let result = try await browser.callAsyncJavaScript(js,arguments:["platform":store],in:nil,contentWorld:.defaultClient)
            guard let string = result as? String else { throw SyncProblem.rejected }
            let list = try JSONDecoder().decode([Candidate].self,from:Data(string.utf8))
            guard list.count<=10000,browser.url==target,accountPage,loadTicket==ticket,!Task.isCancelled else { throw SyncProblem.rejected }
            if list.isEmpty {
                if !automatic {error = "未找到可同步的游戏。游戏库可能为空，或当前登录尚未完成。"}
                return
            }
            items = list
            selected = Set(list.map(\.id))
            error = ""
        } catch {
            if !automatic && !Task.isCancelled && loadTicket==ticket { self.error = "未读取到列表。请确认已登录并进入账号页，或稍后重试。原档案未改动。" }
        }
    }

    @MainActor func send() async {
        guard !busy,!selected.isEmpty,!alias.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else {return}
        busy = true;sending = true
        defer { busy = false;sending = false }
        let account = alias.trimmingCharacters(in:.whitespacesAndNewlines)
        let batch: [[String:Any]] = items.filter { selected.contains($0.id) }.map { game in
            let bytes = Data([store,account,game.appId].joined(separator:"\u{0}").utf8)
            let id = SHA256.hash(data:bytes).map { String(format:"%02x",$0) }.joined()
            return ["id":"lib-"+id,"title":game.title,"platform":store,"account":account,
                    "appId":game.appId,"cover":game.cover,"kind":"library","device":"导入","start":0,"end":0,"rev":0]
        }
        do {
            guard let base else {
                let data = try JSONSerialization.data(withJSONObject:batch)
                let incoming=try JSONDecoder().decode([Session].self,from:data)
                let existing=try LocalJournal.read()
                let clean=incoming.map { row -> Session in
                    if let old=existing.first(where:{$0.kind=="library" && $0.platform==row.platform && $0.account==row.account && $0.appId==row.appId}) {
                        var value=old;value.title=row.title
                        if let cover=row.cover,!cover.isEmpty {value.cover=cover}
                        return value
                    }
                    return row
                }
                _ = try LocalJournal.save(clean)
                dismiss()
                return
            }
            var req = URLRequest(url:base.appending(path:"library/snapshot"),timeoutInterval:60)
            req.httpMethod = "POST"
            req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
            req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            let games = items.filter { selected.contains($0.id) }.map {
                ["title":$0.title,"appId":$0.appId,"cover":$0.cover,"platform":store]
            }
            req.httpBody = try JSONSerialization.data(withJSONObject:["source":"web-login","account":account,"games":games])
            try Archive.protectVerified(&req,archive,proof)
            let (_,response) = try await URLSession.shared.data(for:req)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
            dismiss()
        } catch { self.error = base == nil ? "本机保存失败，请稍后重试。" : "未确认同步结果。可安全重试，原有游戏及记录不会被清空。" }
    }

    var body: some View {
        NavigationStack {
            VStack {
                if items.isEmpty {
                    Text(address).font(.caption).foregroundStyle(.secondary)
                    StoreBrowser(browser:browser)
                    Text("登录成功后自动读取"+(store == "Epic" ? "购买与领取记录" : "游戏库"))
                        .font(.caption).foregroundStyle(.secondary)
                    if accountPage && !busy {
                        Button("重新读取") { Task { await read() } }.buttonStyle(.bordered)
                    }
                } else {
                    List {
                        Section {
                            LabeledContent("同步到",value:alias)
                            LabeledContent("已读取",value:"\(items.count) 项")
                            Text("确认本次登录的账号正确，即可同步。").font(.caption).foregroundStyle(.secondary)
                            if store=="Epic" {Text("购买记录可能含 DLC 及其他商品；请确认选中的是游戏。").font(.caption).foregroundStyle(.secondary)}
                            DisclosureGroup("核对游戏（已选择 \(selected.count) 项）",isExpanded:$showItems) {
                                Button(selected.isEmpty ? "全选":"取消全选") {
                                    selected=selected.isEmpty ? Set(items.map(\.id)):Set<String>()
                                }
                                ForEach(items) {game in
                                    Button {
                                        if !selected.insert(game.id).inserted {selected.remove(game.id)}
                                    } label:{Label(game.title,systemImage:selected.contains(game.id) ? "checkmark.circle.fill":"circle")}
                                }
                            }
                        }
                    }.onAppear {if store=="Epic" {showItems=true}}
                    Button("加入游戏库 · "+String(selected.count)) { Task { await send() } }
                        .buttonStyle(.borderedProminent)
                        .disabled(selected.isEmpty || alias.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                }
                if busy { ProgressView() }
                if !error.isEmpty { Text(error).font(.footnote).foregroundStyle(.red) }
            }
            .navigationTitle(store+" 登录").navigationBarTitleDisplayMode(.inline)
            .disabled(busy)
            .toolbar { Button("关闭") { loadTicket=UUID();dismiss() }.disabled(sending) }
            .onReceive(browser.publisher(for:\.url)) {
                address=$0?.host ?? ""
                let next=$0?.absoluteString ?? ""
                if pageURL != next {pageURL=next;loadTicket=UUID()}
            }
            .onReceive(browser.publisher(for:\.isLoading,options:[.new])) { loading in
                if !loading && accountPage && items.isEmpty && !busy {
                    Task { await read(automatic:true) }
                }
            }
            .task(id:pageURL) {
                // A SPA can arrive at the account page before its session is ready.
                guard accountPage else {return}
                let ticket=loadTicket
                for _ in 0..<2 {
                    do {try await Task.sleep(for:.seconds(2))} catch {return}
                    guard !Task.isCancelled,loadTicket==ticket,accountPage,items.isEmpty else {return}
                    if !busy {await read(automatic:true)}
                }
                if loadTicket==ticket,items.isEmpty,!busy,error.isEmpty {error="未读取到游戏。可重新读取，或确认网页登录已完成。"}
            }
            .onAppear {
                alias = initialAlias
                let path = store == "Epic" ? "https://accounts.epicgames.com/account/transactions/purchases" : "https://www.gog.com/account"
                browser.load(URLRequest(url:URL(string:path)!))
            }
        }.interactiveDismissDisabled(sending)
         .onDisappear { loadTicket=UUID();browser.stopLoading() }
    }
}

struct SteamLink: Decodable, Identifiable {
    let uid: String
    let synced, attempted, games, failed, automatic: Int
    let name, avatar: String?
    let profileChecked: Int?
    var id: String { uid }
}

struct ImportedLibrary: Decodable, Identifiable {
    let platform, account, source: String
    let synced, games: Int
    var id: [String] { [platform,account,source] }
}

struct Accounts: View {
    @Environment(\.playlogArchive) private var archive
    @Environment(\.playlogProof) private var proof
    @State private var links = [SteamLink]()
    @State private var imported = [ImportedLibrary]()
    @State private var importError = false
    @State private var loginAlias = "主账号"

    @MainActor func fetchImports() async {
        guard let base else {
            do {
                let local = try LocalJournal.read().filter { $0.kind == "library" && ["Epic","GOG"].contains($0.platform) }
                let grouped = Dictionary(grouping:local) { [$0.platform,$0.account ?? "主账号"] }
                imported = grouped.map { pair in
                    ImportedLibrary(platform:pair.key[0],account:pair.key[1],source:"local",synced:0,games:pair.value.count)
                }.sorted { ($0.platform+"|"+$0.account) < ($1.platform+"|"+$1.account) }
                importError = false
            } catch { importError = true }
            return
        }
        var request = URLRequest(url:base.appending(path:"library/sources"))
        request.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        do {
            try Archive.protectVerified(&request,archive,proof)
            let (data,response) = try await URLSession.shared.data(for:request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
            imported = try JSONDecoder().decode([ImportedLibrary].self,from:data)
            importError = false
        } catch { importError = true }
    }

    @ViewBuilder func importedRow(_ item: ImportedLibrary) -> some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Text(item.platform).font(.headline)
                Spacer()
                if item.source == "web-login" || item.source == "local" {
                    Button("更新") { loginAlias = item.account; store = item.platform; show = true }
                        .font(.subheadline).buttonStyle(.borderless)
                }
            }
            Text(item.account).font(.subheadline)
            Text("\(item.games) 个条目 · "+(item.source == "heroic" ? "电脑游戏库" : item.source == "local" ? "本机游戏库" : "网页登录读取"))
                .font(.caption).foregroundStyle(.secondary)
            if item.synced > 0 {
                Text("上次导入 "+Date(timeIntervalSince1970:Double(item.synced)).formatted())
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text(item.source == "heroic" ? "在电脑端更新 · 非持续授权" : "需重新登录更新 · 非持续授权")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical,4)
    }
    @State private var removal: SteamLink?
    @State private var syncing = Set<String>()

    @MainActor func fetchLinks() async {
        guard let base else { return }
        var request = URLRequest(url:base.appending(path:"steam/accounts"))
        request.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        do {
            try Archive.protectVerified(&request,archive,proof)
            let (data,response) = try await URLSession.shared.data(for:request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
            links = try JSONDecoder().decode([SteamLink].self,from:data)
        } catch { message = "读取已绑定账号失败，请检查服务端版本和连接。" }
    }

    @MainActor func manage(_ link: SteamLink,_ action: String) async {
        guard let base, syncing.insert(link.uid).inserted else { return }
        defer { syncing.remove(link.uid) }
        var request = URLRequest(url:base.appending(path:"steam/"+link.uid+"/"+action))
        request.httpMethod = "POST"
        request.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        do {
            try Archive.protectVerified(&request,archive,proof)
            let (_,response) = try await URLSession.shared.data(for:request)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
            message = action == "unlink" ? "已解绑，游戏与历史已保留。" : ""
            if action == "refresh" { await reload() }
        } catch { message = "操作未确认，请刷新查看。已有记录仍然保留。" }
        await fetchLinks()
    }

    @ViewBuilder func linkedRow(_ link: SteamLink) -> some View {
        VStack(alignment:.leading,spacing:8) {
            HStack {
                Group {
                    if let avatar = link.avatar, let url = URL(string:avatar), url.scheme == "https",
                       ["avatars.akamai.steamstatic.com","avatars.cloudflare.steamstatic.com","avatars.steamstatic.com","cdn.akamai.steamstatic.com","cdn.cloudflare.steamstatic.com"].contains(url.host ?? "") {
                        AsyncImage(url:url) { image in image.resizable().scaledToFill() } placeholder: {
                            Image(systemName:"person.crop.circle.fill").foregroundStyle(.secondary)
                        }
                    } else {
                        Image(systemName:"person.crop.circle.fill").foregroundStyle(.secondary)
                    }
                }.frame(width:42,height:42).clipShape(.rect(cornerRadius:12))
                VStack(alignment:.leading,spacing:3) {
                    Text(link.name ?? "Steam 账号").bold()
                    Text("Steam · "+String(link.uid.suffix(6))).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if syncing.contains(link.uid) { ProgressView() }
                Menu {
                    Button("立即同步") { Task { await manage(link,"refresh") } }
                    Button(link.automatic == 1 ? "暂停自动同步" : "恢复自动同步") {
                        Task { await manage(link,link.automatic == 1 ? "pause" : "resume") }
                    }
                    Button("解绑",role:.destructive) { removal = link }
                } label: { Image(systemName:"ellipsis.circle").font(.title2) }
                .disabled(syncing.contains(link.uid))
            }
            Text(link.uid).font(.caption.monospacedDigit()).textSelection(.enabled)
            Text((link.synced > 0 ? "\(link.games) 款游戏" : "游戏库暂不可读取")+" · "+(link.automatic == 1 ? "每 6 小时同步" : "已暂停自动同步"))
                .font(.subheadline)
            if link.synced > 0 {
                Text("上次成功 "+Date(timeIntervalSince1970:Double(link.synced)).formatted())
                    .font(.caption).foregroundStyle(.secondary)
            }
            if link.failed == 1 {
                Text(link.synced > 0 ? "最近同步失败，已保留此前数据。" : "账号已连接。请检查游戏详情可见性，无需重新登录。")
                    .font(.caption).foregroundStyle(.secondary)
                Button("重试同步") { Task { await manage(link,"refresh") } }
                    .buttonStyle(.bordered).disabled(syncing.contains(link.uid))
            }
        }.padding(.vertical,5)
    }

    let base: URL?
    let key: String
    let reload: () async -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scene
    @State private var store = ""
    @State private var show = false
    @State private var message = ""
    @State private var attempt = ""
    @State private var checkingLogin = false
    @State private var loginDeadline: Date?

    private struct LoginOutcome: Decodable {
        let state: String
        let games: Int?
    }

    @MainActor private func checkLogin() async {
        guard let base,!attempt.isEmpty,!checkingLogin,scene == .active else { return }
        if let deadline = loginDeadline, Date() >= deadline {
            attempt = ""; message = "等待登录超时。请刷新账号列表或重新登录。"; return
        }
        let token = attempt
        checkingLogin = true
        defer { checkingLogin = false }
        do {
            let url = base.appending(path:"steam/status").appending(queryItems:[URLQueryItem(name:"attempt",value:token)])
            var request = URLRequest(url:url,timeoutInterval:12)
            request.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
            try Archive.protectVerified(&request,archive,proof)
            let (data,response) = try await URLSession.shared.data(for:request)
            guard attempt == token else { return }
            if (response as? HTTPURLResponse)?.statusCode == 404 {
                attempt = ""; message = "登录链接已失效，请重新登录。";return
            }
            if let status = (response as? HTTPURLResponse)?.statusCode, [401,403,412].contains(status) {
                attempt = ""; message = "当前连接已失效，请重新连接后登录。"; return
            }
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return }
            let result = try JSONDecoder().decode(LoginOutcome.self,from:data)
            switch result.state {
            case "success":
                attempt = "";message = result.games.map { "Steam 已连接，已读取 \($0) 款游戏。" } ?? "Steam 账号已连接。游戏库暂不可读取，可直接重试同步。"
                await fetchLinks();await reload()
            case "expired","failed":
                attempt = "";message = "登录未完成，请重新登录。"
            case "processing": message = "已完成登录，正在读取游戏库…"
            default: break
            }
        } catch { /* transient network failure: keep polling the same attempt */ }
    }

    @MainActor func steam() async {
        guard let base else { return }
        var req = URLRequest(url:base.appending(path:"steam/start"))
        req.httpMethod = "POST"
        req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        do {
            try Archive.protectVerified(&req,archive,proof)
            let (data,http) = try await URLSession.shared.data(for:req)
            guard (http as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
            let response = try JSONDecoder().decode([String:String].self,from:data)
            guard let link = URL(string:response["url"] ?? ""),link.scheme == "https",link.host == "steamcommunity.com" else { throw SyncProblem.rejected }
            attempt = response["attempt"] ?? ""
            guard !attempt.isEmpty else { throw SyncProblem.rejected }
            loginDeadline = Date().addingTimeInterval(600)
            message = "请在 Steam 完成登录，返回后会自动同步。"
            openURL(link)
        } catch { message = "Steam 登录暂不可用，请稍后重试。" }
    }

    var body: some View {
        List {
            if !links.isEmpty {
                Section("已绑定") { ForEach(links) { link in linkedRow(link) } }
            }
            if !imported.isEmpty || importError {
                Section("已导入的游戏库") {
                    ForEach(imported) { item in importedRow(item) }
                    if importError { Text("暂未确认最新导入状态，请下拉刷新。").font(.caption).foregroundStyle(.secondary) }
                }
            }
            Section("选择平台") {
                ForEach(base == nil ? ["Epic","GOG"] : ["Steam","Epic","GOG"],id:\.self) { name in
                    Button {
                        if name == "Steam" { Task { await steam() } }
                        else {
                            Task {
                                await fetchImports()
                                guard !importError else { message = "暂时无法确认已有账号，请稍后再试。"; return }
                                let used = Set(imported.filter { $0.platform == name }.map(\.account))
                                var number = 1
                                var candidate = "主账号"
                                while used.contains(candidate) { number += 1; candidate = "账号 "+String(number) }
                                loginAlias = candidate; store = name; show = true
                            }
                        }
                    } label: {
                        HStack(spacing:14) {
                            Text(String(name.prefix(1))).font(.title2.bold()).foregroundStyle(.white)
                                .frame(width:46,height:46).background(name == "Epic" ? Color.black : name == "Steam" ? Color.blue : Color.purple,in:.rect(cornerRadius:13))
                            VStack(alignment:.leading) {
                                Text(name).bold().foregroundStyle(.primary)
                                Text(name == "Steam" ? "游戏库与可见时长" : name == "Epic" ? "购买与领取记录 · 试验" : "游戏库 · 试验").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(name == "Steam" && !links.isEmpty ? "添加账号" : "登录").font(.subheadline.bold())
                        }
                    }
                }
                if base == nil { LabeledContent("Steam",value:"需开启多端同步") }
            }
            Section("其他平台") {
                LabeledContent("Amazon Games",value:"电脑端 Heroic 游戏库")
                Text("在电脑端 Heroic 登录并同步游戏库后，游戏会出现在档案中。记录器可尝试识别已安装游戏并自动记录后续游玩。").font(.caption).foregroundStyle(.secondary)
                LabeledContent("Xbox / PSN",value:"暂不支持直接登录")
            }
            if !message.isEmpty { Text(message) }
            if !attempt.isEmpty { Button("取消等待",role:.cancel) { attempt = "";message = "已停止等待。若已完成授权，账号将在刷新后显示。" } }
            Section("同步说明") {
                Text("Epic 和 GOG 暂使用官方临时网页登录，关闭后不保留登录状态。每次更新请确认使用同一平台账号，只保存确认的游戏。")
            }
        }.navigationTitle("游戏账号").toolbar(.hidden,for:.tabBar)
        .task { await fetchLinks(); await fetchImports() }
        .refreshable { await fetchLinks(); await fetchImports(); await reload() }
        .alert("解绑 Steam 账号？",isPresented:Binding(get:{ removal != nil },set:{ if !$0 { removal = nil } }),presenting:removal) { item in
            Button("解绑",role:.destructive) { Task { await manage(item,"unlink") } }
            Button("取消",role:.cancel) {}
        } message: { item in
            Text("停止同步 "+item.uid+"，保留所有已导入游戏和游玩记录。")
        }
        .sheet(isPresented:$show,onDismiss:{ Task { await reload(); await fetchImports() } }) {
            LoginSheet(store:store,initialAlias:loginAlias,base:base,key:key)
        }
        .task(id:attempt) {
            while !attempt.isEmpty && !Task.isCancelled {
                await checkLogin()
                do { try await Task.sleep(for:.seconds(3)) } catch { break }
            }
        }
        .onChange(of:scene) { _,phase in
            if phase == .active && !attempt.isEmpty { Task { await checkLogin() } }
        }
    }
}
