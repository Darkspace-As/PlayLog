import SwiftUI
import WebKit
import CryptoKit

struct Candidate: Codable, Identifiable {
    let title, appId, cover: String
    var id: String { appId }
}

struct StoreBrowser: UIViewRepresentable {
    let browser: WKWebView
    @Binding var error: String
    final class Delegate:NSObject, WKNavigationDelegate, WKUIDelegate {
        let error:Binding<String>
        init(_ error:Binding<String>) {self.error=error}
        func webView(_ webView:WKWebView,createWebViewWith configuration:WKWebViewConfiguration,
                     for action:WKNavigationAction,windowFeatures:WKWindowFeatures) -> WKWebView? {
            if action.targetFrame == nil, action.request.url?.scheme=="https" {webView.load(action.request)}
            return nil
        }
        func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError failure:Error) {
            if (failure as NSError).code != NSURLErrorCancelled {error.wrappedValue="网页登录未加载，请检查网络后刷新。"}
        }
        func webViewWebContentProcessDidTerminate(_ webView:WKWebView) {
            error.wrappedValue="网页已中断，请刷新后继续。"
        }
    }
    func makeCoordinator() -> Delegate { Delegate($error) }
    func makeUIView(context:Context) -> WKWebView {
        browser.navigationDelegate=context.coordinator
        browser.uiDelegate=context.coordinator
        return browser
    }
    func updateUIView(_ view:WKWebView,context:Context) {}
}

struct LoginSheet: View {
    @Environment(\.playlogArchive) private var archive
    @Environment(\.playlogProof) private var proof
    let profile: BrowserProfile
    let didRead: (Int) -> Void
    private var store: String { profile.site.rawValue }
    let base: URL?
    let key: String
    @Environment(\.dismiss) private var dismiss
    @State private var browser: WKWebView
    init(profile:BrowserProfile,base:URL?,key:String,didRead:@escaping (Int)->Void) {
        self.profile=profile; self.base=base; self.key=key; self.didRead=didRead
        _browser=State(initialValue:profile.makeBrowser())
    }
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
    @State private var browsingMore = false

    private var accountPage: Bool { profile.site.accepts(browser.url) }
    private func visitLibrary() {
        error="";browsingMore=false
        if let url=URL(string:profile.site.address) { browser.load(URLRequest(url:url)) }
    }

    @MainActor func read(automatic: Bool = false) async {
        guard !busy,accountPage,(items.isEmpty || !automatic) else { return }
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
                if profile.site != .steam {
                    didRead(0)
                    error="平台返回空列表，请核对账号。既有游戏不会被清空。"
                } else if !automatic {
                    error="未找到游戏卡片。请进入全部游戏，等待加载后重试。"
                }
                return
            }
            didRead(list.count)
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
                    StoreBrowser(browser:browser,error:$error)
                    Text(profile.site.hint).font(.caption).foregroundStyle(.secondary)
                    if profile.site != .nintendo {
                        HStack {
                            Button("返回游戏库") { visitLibrary() }
                            Button(busy ? "读取中…" : "读取游戏") { Task { await read() } }
                                .disabled(!accountPage || busy)
                        }.buttonStyle(.bordered)
                    }
                } else {
                    List {
                        Section {
                            LabeledContent("账号",value:alias)
                            if profile.site == .steam { Text("仅导入页面已显示的条目。若数量偏少，返回网页向下滚动后再次读取。").font(.caption)
                                Button("继续浏览网页") { browsingMore=true;items=[]; selected=[] } }
                            LabeledContent("已读取",value:"\(items.count) 项")
                            if profile.site == .gog { Text("网页读取可能只涵盖已载入的游戏，请核对数量后再保存。").font(.caption) }
                            Text("请核对账号与游戏，点下方「加入游戏库」才会保存。").font(.caption).foregroundStyle(.secondary)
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
            .navigationTitle(profile.alias+" · "+store).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("关闭") { loadTicket=UUID();dismiss() }.disabled(sending) }
                ToolbarItem(placement:.primaryAction) {
                    if items.isEmpty {
                        Button { visitLibrary() } label: { Label("刷新账号页",systemImage:"arrow.clockwise") }.disabled(busy)
                    }
                }
            }
            .onReceive(browser.publisher(for:\.url)) {
                address=$0?.host ?? ""
                let next=$0?.absoluteString ?? ""
                if pageURL != next {pageURL=next;loadTicket=UUID()}
            }
            .onReceive(browser.publisher(for:\.isLoading,options:[.new])) { loading in
                if profile.site != .steam && !loading && accountPage && items.isEmpty && !busy {
                    Task { await read(automatic:true) }
                }
            }
            .task(id:pageURL) {
                // A SPA can arrive at the account page before its session is ready.
                guard accountPage,!browsingMore else {return}
                let ticket=loadTicket
                for _ in 0..<2 {
                    do {try await Task.sleep(for:.seconds(2))} catch {return}
                    guard !Task.isCancelled,!browsingMore,loadTicket==ticket,accountPage,items.isEmpty else {return}
                    if !busy {await read(automatic:true)}
                }
                if !browsingMore,loadTicket==ticket,items.isEmpty,!busy,error.isEmpty {error="未读取到游戏。可重新读取，或确认网页登录已完成。"}
            }
            .onAppear {
                alias = profile.alias
                if browser.url == nil { visitLibrary() }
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
    @State private var route: BrowserProfile?
    @State private var browsers: [BrowserProfile] = []
    @State private var forgetting: BrowserProfile?
    private var scope: String { base == nil ? "local" : (archive ?? "unverified") }
    private var profileKey: String { "site.profiles.v1."+scope }
    private func persist() {
        if let data=try? JSONEncoder().encode(browsers) { UserDefaults.standard.set(data,forKey:profileKey) }
    }
    private func open(_ site:LibrarySite,alias:String?=nil) {
        guard base == nil || archive != nil else { message="请先确认当前档案";return }
        if let alias,let saved=browsers.first(where:{$0.site == site && $0.alias == alias}) {
            route=saved;return
        }
        let used=Set(imported.filter{$0.platform==site.rawValue}.map(\.account)+browsers.filter{$0.site==site}.map(\.alias))
        var index=1
        while used.contains(site.rawValue+String(index)) { index+=1 }
        let profile=BrowserProfile(site:site,alias:alias ?? site.rawValue+String(index),id:UUID())
        browsers.append(profile);persist();route=profile
    }
    @ViewBuilder private var browserRows: some View {
        if !browsers.isEmpty {
            Section("本机账号") {
                ForEach(browsers) { item in
                    Button { route=item } label: {
                        VStack(alignment:.leading,spacing:4) {
                            Text(item.site.rawValue+" · "+item.alias).foregroundStyle(.primary)
                            if let date=item.lastRead, let count=item.count {
                                Text("上次读取 \(count) 项 · "+date.formatted()).font(.caption).foregroundStyle(.secondary)
                            } else { Text(item.site == .nintendo ? "继续访问 Nintendo 账号" : "继续网页登录 · 未确认游戏库").font(.caption).foregroundStyle(.secondary) }
                        }
                    }.swipeActions { Button("移除",role:.destructive) { forgetting=item } }
                }
            }
        }
    }

    @MainActor func fetchImports() async {
        guard let base else {
            do {
                let local = try LocalJournal.read().filter { $0.kind == "library" && ["Epic","GOG","Steam"].contains($0.platform) }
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
                if (item.source == "web-login" || item.source == "local") && (item.platform != "Steam" || base == nil) {
                    Button("更新") { if let site=LibrarySite(rawValue:item.platform) { open(site,alias:item.account) } }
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
            Text(item.source == "heroic" ? "在电脑端更新 · 非持续授权" : "更新时沿用本机网页登录，过期后需重新登录")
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
            browserRows
            Section("添加账号") {
                ForEach(LibrarySite.allCases,id:\.self) { site in
                    Button {
                        if site == .steam && base != nil { Task { await steam() } }
                        else { open(site) }
                    } label: {
                        HStack(spacing:12) {
                            Image(systemName:site == .nintendo ? "gamecontroller" : "person.badge.plus")
                                .frame(width:36,height:36).background(.thinMaterial,in:.circle)
                            VStack(alignment:.leading,spacing:4) {
                                Text(site.rawValue).bold().foregroundStyle(.primary)
                                Text(site == .steam && base != nil ? "Steam 官方授权 · 服务器读取游戏库" : site.hint)
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName:"plus")
                        }
                    }.disabled(importError || (site == .steam && !attempt.isEmpty))
                }
                NavigationLink { ConsoleIDs(scope:scope,playStation:true) } label: { Label("PlayStation · PSN ID",systemImage:"playstation.logo") }
                NavigationLink { ConsoleIDs(scope:scope,playStation:false) } label: { Label("Xbox · 玩家代号",systemImage:"xbox.logo") }
            }
            if !message.isEmpty { Text(message) }
            if !attempt.isEmpty { Button("取消等待",role:.cancel) { attempt = "";message = "已停止等待。若已完成授权，账号将在刷新后显示。" } }
            Section {
                Text("每次添加都会建立独立网页登录空间。再次打开请点已有账号。读取后需确认加入游戏库，左滑可移除网页登录。Steam 本机导入不含时长或成就。").font(.footnote)
            }
        }.navigationTitle("游戏账号").toolbar(.hidden,for:.tabBar)
        .task(id:profileKey) {
            browsers=(try? JSONDecoder().decode([BrowserProfile].self,from:UserDefaults.standard.data(forKey:profileKey) ?? Data())) ?? []
            await fetchImports();await fetchLinks()
        }
        .refreshable { await fetchLinks(); await fetchImports(); await reload() }
        .alert("解绑 Steam 账号？",isPresented:Binding(get:{ removal != nil },set:{ if !$0 { removal = nil } }),presenting:removal) { item in
            Button("解绑",role:.destructive) { Task { await manage(item,"unlink") } }
            Button("取消",role:.cancel) {}
        } message: { item in
            Text("停止同步 "+item.uid+"，保留所有已导入游戏和游玩记录。")
        }
        .sheet(item:$route,onDismiss:{ Task { await reload(); await fetchImports() } }) { item in
            LoginSheet(profile:item,base:base,key:key) { count in
                if let i=browsers.firstIndex(where:{$0.id==item.id}) {
                    browsers[i].count=count;browsers[i].lastRead=Date();persist()
                }
            }.id(item.id)
        }
        .alert("移除本机网页登录？",isPresented:Binding(get:{forgetting != nil},set:{if !$0 {forgetting=nil}}),presenting:forgetting) { item in
            Button("移除",role:.destructive) {
                WKWebsiteDataStore.remove(forIdentifier:item.id) { failure in
                    if failure == nil { browsers.removeAll{$0.id==item.id};persist() }
                    else { message="未能清除网页登录，请关闭网页后重试。" }
                }
            }
            Button("取消",role:.cancel) {}
        } message: { _ in Text("清除该账号的网页数据，保留已导入的游戏和游玩记录。") }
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
