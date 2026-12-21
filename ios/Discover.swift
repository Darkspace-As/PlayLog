import SwiftUI

private struct StoreArt: View {
    let address:String
    var ratio:CGFloat = 2.14
    var body:some View {
        Rectangle().fill(Color.secondary.opacity(0.12)).aspectRatio(ratio,contentMode:.fit)
            .overlay {
                AsyncImage(url:address.hasPrefix("https://") ? URL(string:address) : nil) { image in
                    image.resizable().scaledToFill()
                } placeholder: { Image(systemName:"gamecontroller").foregroundStyle(.secondary) }
            }.clipped().accessibilityHidden(true)
    }
}

private struct PriceLine: View {
    let game:StoreItem
    var body: some View {
        HStack(spacing:5) {
            if let price = game.price {
                Text(price).bold()
                if let original = game.original { Text(original).strikethrough().foregroundStyle(.secondary) }
                if game.discount > 0 {
                    Text("−\(game.discount)%").bold().foregroundStyle(.white).padding(.horizontal,5).padding(.vertical,2)
                        .background(Color(red:0.02,green:0.44,blue:0.32),in:.rect(cornerRadius:4))
                }
            } else { Text("查看商店").foregroundStyle(.secondary) }
        }.font(.caption).lineLimit(1).minimumScaleFactor(0.75)
    }
}

struct Discover: View {
    let entries: [Session]
    var base: URL? = nil
    var key = ""
    @AppStorage("steamRegion") private var region = "cn"
    private var owned: [Int] {
        entries.filter { $0.kind == "library" && $0.platform == "Steam" }.compactMap { Int($0.appId ?? "") }
    }
    @State private var category = "推荐"
    @State private var board = "热销"
    @State private var search = ""
    @State private var groups = [String:[StoreItem]]()
    @State private var loading = false
    @State private var error = ""
    @State private var ticket = UUID()
    private var query:String { search.trimmingCharacters(in:.whitespacesAndNewlines) }
    @MainActor private func load(delay:Bool) async {
        let request = UUID()
        let term = query
        let shop = region
        ticket = request
        loading = true
        error = ""
        defer { if ticket == request { loading = false } }
        do {
            if delay && !term.isEmpty { try await Task.sleep(for:.milliseconds(450)) }
            let fetched = try await SteamStore.browse(term,region:shop)
            guard ticket == request,term == query,shop == region,!Task.isCancelled else { return }
            groups = fetched
        } catch {
            if ticket == request && !Task.isCancelled { self.error = "暂时无法读取 Steam 商店" }
        }
    }
    private func tile(_ item: StoreItem,compact:Bool) -> some View {
        NavigationLink { SteamDetail(seed:item,entries:entries,base:base,key:key) } label: {
            let layout = compact ? AnyLayout(HStackLayout(spacing:12)) : AnyLayout(VStackLayout(alignment:.leading,spacing:7))
            layout {
                StoreArt(address:item.header).frame(width:compact ? 124 : nil).clipShape(.rect(cornerRadius:8))
                VStack(alignment:.leading,spacing:5) {
                    Text(item.name).font(.subheadline.bold()).lineLimit(2)
                    PriceLine(game:item)
                    if owned.contains(item.id) {
                        Label("已入库",systemImage:"checkmark").font(.caption2.bold()).foregroundStyle(.teal)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        }.buttonStyle(.plain)
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment:.leading,spacing:16) {
                    if query.isEmpty {
                        Picker("发现",selection:$category) {
                            Text("推荐").tag("推荐")
                            Text("榜单").tag("榜单")
                        }.pickerStyle(.segmented)
                    }
                    if loading { ProgressView().frame(maxWidth:.infinity) }
                    if !error.isEmpty {
                        Button(error+" · 重试") { Task { await load(delay:false) } }
                    }
                    if !query.isEmpty || category == "榜单" {
                        if query.isEmpty {
                            ScrollView(.horizontal,showsIndicators:false) {
                                HStack(spacing:20) {
                                    ForEach(["热销","特惠","新品","即将推出"],id:\.self) { name in
                                        Button { board = name } label: {
                                            Text(name).font(.subheadline.bold()).padding(.vertical,9)
                                                .foregroundStyle(board == name ? Color.primary : Color.secondary)
                                                .overlay(alignment:.bottom) {
                                                    if board == name { Capsule().fill(.teal).frame(height:3) }
                                                }
                                        }
                                    }
                                }
                            }
                        }
                        let results = groups[query.isEmpty ? board : "搜索"] ?? []
                        if results.isEmpty && !loading && error.isEmpty { Text("没有找到游戏").foregroundStyle(.secondary) }
                        ForEach(Array(results.enumerated()),id:\.offset) { index,game in
                            HStack(spacing:8) {
                                if query.isEmpty { Text(String(index+1)).monospacedDigit().foregroundStyle(.secondary) }
                                tile(game,compact:true)
                            }
                        }
                    } else {
                        if let lead = groups["热销"]?.first {
                            NavigationLink { SteamDetail(seed:lead,entries:entries,base:base,key:key) } label: {
                                StoreArt(address:lead.header,ratio:1.85)
                                    .overlay(alignment:.bottomLeading) {
                                        VStack(alignment:.leading,spacing:4) {
                                            Text("STEAM  /  热销精选").font(.caption2.bold())
                                            Text(lead.name).font(.title3.bold()).lineLimit(2)
                                        }.foregroundStyle(.white).padding(14).frame(maxWidth:.infinity,alignment:.leading)
                                         .background(LinearGradient(colors:[.clear,.black.opacity(0.92)],startPoint:.top,endPoint:.bottom))
                                    }.clipShape(.rect(cornerRadius:14))
                            }.buttonStyle(.plain)
                        }
                        ForEach(["特惠","新品","热销","即将推出"],id:\.self) { key in
                            if let items = groups[key],!items.isEmpty {
                                HStack {
                                    Text(key).font(.headline)
                                    Spacer()
                                    Button("更多 ›") { board = key;category = "榜单" }.font(.subheadline)
                                }
                                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],alignment:.leading,spacing:18) {
                                    ForEach(Array(items.prefix(4).enumerated()),id:\.offset) { _,game in tile(game,compact:false) }
                                }
                            }
                        }
                    }
                }.padding(.horizontal,16).padding(.bottom,24)
            }.navigationTitle("发现").navigationBarTitleDisplayMode(.inline)
             .searchable(text:$search,prompt:"搜索 Steam 游戏")
             .toolbar {
                ToolbarItem(placement:.topBarLeading) {
                    NavigationLink {
                        PriceWatchShelf(base:base,key:key,entries:entries)
                    } label: { Image(systemName:"bookmark").accessibilityLabel("收藏与降价提醒") }
                }
                ToolbarItem(placement:.topBarTrailing) {
                    Menu {
                        Picker("商店地区",selection:$region) {
                            ForEach(SteamStore.regions.keys.sorted(),id:\.self) { code in
                                Text(SteamStore.regions[code] ?? code).tag(code)
                            }
                        }
                    } label: {
                        Label(SteamStore.regions[region] ?? "中国大陆",systemImage:"globe").font(.caption)
                    }
                }
             }
             .task(id:region+"|"+query) { groups = [:];await load(delay:true) }
             .refreshable { await load(delay:false) }
        }
    }
}

struct SteamDetail: View {
    let seed:StoreItem
    var entries: [Session] = []
    var base: URL? = nil
    var key = ""
    var shopRegion: String? = nil
    @AppStorage("steamRegion") private var savedRegion = "cn"
    private var region: String { shopRegion ?? savedRegion }
    @Environment(\.scenePhase) private var scene
    @State private var tab = "游戏"
    @State private var reviewType = 0
    @State private var rating: OpinionPage?
    @State private var recentRating: OpinionPage?
    @State private var players: Int?
    @State private var playerUpdated: Date?
    @State private var detail: StoreItem?
    @State private var failed = false
    @State private var language = "all"
    @State private var order = 0
    @State private var page = OpinionPage()
    @State private var more = false
    @State private var reading = false
    @State private var issue = ""
    @State private var updated: Date?
    @State private var expanded = Set<String>()
    @State private var ticket = UUID()
    private var game:StoreItem { detail ?? seed }
    private var selection:String { language+"|"+String(order)+"|"+String(reviewType) }
    private var owned: [Session] {
        entries.filter { $0.kind == "library" && $0.platform == "Steam" && Int($0.appId ?? "") == seed.id }
    }
    private var sessions: [Session] {
        let identity = GameIdentity(entries)
        return entries.filter { $0.kind != "library" && $0.platform == "Steam" && Int(identity.appID($0) ?? "") == seed.id }
    }

    @MainActor private func loadPlayers() async {
        do {
            let value = try await SteamStore.players(seed.id)
            guard !Task.isCancelled else { return }
            players = value
            playerUpdated = .now
        } catch { /* Keep last successful observation with its timestamp. */ }
    }

    @MainActor private func loadRecent() async {
        do {
            let result = try await SteamStore.reviews(seed.id,"all",1,"*",days:30,limit:1)
            guard !Task.isCancelled else { return }
            recentRating = result
        } catch { /* Public rate limits do not block game details. */ }
    }

    private func rate(_ page: OpinionPage?) -> String {
        guard let page, let count = page.count,let positive = page.positive,
              count > 0, positive >= 0,positive <= count else { return "—" }
        return (Double(positive)/Double(count)).formatted(.percent.precision(.fractionLength(0)))
    }

    @MainActor private func loadDetail() async {
        do {
            let result = try await SteamStore.details(seed.id,region:region)
            guard !Task.isCancelled else { return }
            detail = result
            failed = false
        } catch { if !Task.isCancelled { failed = true } }
    }

    @MainActor private func loadReviews(append:Bool = false) async {
        let current = UUID()
        ticket = current
        let filter = selection
        let cursor = append ? page.cursor ?? "*" : "*"
        reading = true
        issue = ""
        defer { if ticket == current { reading = false } }
        do {
            let result = try await SteamStore.reviews(seed.id,language,order,cursor,reviewType:reviewType)
            guard current == ticket,selection == filter,!Task.isCancelled else { return }
            var seen = Set(append ? page.entries.map(\.id) : [])
            let unique = result.entries.filter { seen.insert($0.id).inserted }
            if append {
                page.entries.append(contentsOf:unique)
                page.cursor = result.cursor
            } else {
                page = result
                if language == "all" && reviewType == 0 { rating = result }
                page.entries = unique
                updated = Date.now
                expanded.removeAll()
            }
            more = !unique.isEmpty && result.cursor != nil && result.cursor != cursor && result.cursor != ""
        } catch {
            guard ticket == current,!Task.isCancelled else { return }
            issue = (error as? SteamStore.Failure) == .throttled ? "Steam 请求较多，请稍后再试" : "评测暂时无法加载"
        }
    }

    private var gallery:some View {
        let pictures = [game.header]+Array(game.shots.prefix(10))
        return TabView {
            ForEach(pictures,id:\.self) { url in
                StoreArt(address:url,ratio:1.78)
            }
        }.tabViewStyle(.page(indexDisplayMode:pictures.count > 1 ? .always : .never))
         .aspectRatio(1.78,contentMode:.fit)
    }

    private var summary:some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text("玩家评测").font(.headline)
                Spacer()
                if let updated { Text("读取于 "+updated.formatted(date:.omitted,time:.shortened)).font(.caption).foregroundStyle(.secondary) }
            }
            HStack {
                Picker("语言",selection:$language) {
                    Text("全部语言").tag("all")
                    Text("简体中文").tag("schinese")
                }.labelsHidden()
                Spacer()
                Picker("排序",selection:$order) {
                    Text("有帮助").tag(0)
                    Text("最新").tag(1)
                }.pickerStyle(.segmented).frame(maxWidth:166)
            }
            Picker("评测类型",selection:$reviewType) {
                Text("全部").tag(0)
                Text("好评").tag(1)
                Text("差评").tag(2)
            }.pickerStyle(.segmented)
            if let count = page.count,count > 0,let likes = page.positive,likes >= 0,likes <= count {
                let ratio = Double(likes)/Double(count)
                HStack {
                    Text(ratio.formatted(.percent.precision(.fractionLength(1)))).font(.title.bold()).foregroundStyle(.teal)
                    VStack(alignment:.leading) {
                        Text(page.label ?? "好评率").bold()
                        Text("\(count.formatted()) 条 Steam 购买评测").font(.caption).foregroundStyle(.secondary)
                    }
                }
                ProgressView(value:ratio).tint(.teal)
            }
        }
    }

    private func review(_ row:SteamOpinion) -> some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Label(row.positive ? "推荐" : "不推荐",systemImage:row.positive ? "hand.thumbsup.fill" : "hand.thumbsdown.fill")
                    .font(.subheadline.bold()).foregroundStyle(row.positive ? Color.teal : Color.orange)
                Spacer()
                if let value = row.created { Text(Date(timeIntervalSince1970:Double(value)),style:.date).font(.caption).foregroundStyle(.secondary) }
            }
            Text(verbatim:row.text).font(.subheadline).lineSpacing(4).lineLimit(expanded.contains(row.id) ? nil : 5).textSelection(.enabled)
            HStack {
                if let minutes = row.minutes { Text(String(format:"评测时 %.1f 小时",Double(minutes)/60)) }
                if let votes = row.helpful { Text("· \(votes) 人觉得有用") }
                Spacer()
                Button(expanded.contains(row.id) ? "收起" : "全文") {
                    if !expanded.insert(row.id).inserted { expanded.remove(row.id) }
                }
            }.font(.caption).foregroundStyle(.secondary)
            Divider()
        }
    }

    private func metric(_ value:String,_ title:String) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(value).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(12)
            .background(Color.secondary.opacity(0.075),in:.rect(cornerRadius:10))
    }

    private var overview: some View {
        VStack(alignment:.leading,spacing:16) {
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:8) {
                metric(rate(rating),"Steam 总体好评率")
                metric(rate(recentRating),"近30天评测好评率")
                metric(players.map { $0.formatted() } ?? "—","Steam 在线人数")
                metric(game.achievementTotal.map(String.init) ?? "—","游戏成就数")
            }
            if let playerUpdated {
                Text("在线人数读取于 "+playerUpdated.formatted(date:.omitted,time:.shortened))
                    .font(.caption).foregroundStyle(.secondary)
            }
            PriceWatchPanel(game:game,region:region,base:base,key:key,confirmed:detail != nil)
            if !game.description.isEmpty {
                Text("游戏简介").font(.headline)
                Text(verbatim:game.description).font(.subheadline).lineSpacing(4)
            }
            ForEach(game.metadata.indices,id:\.self) { index in
                LabeledContent(game.metadata[index].0,value:game.metadata[index].1).font(.subheadline)
            }
            if !game.systems.isEmpty { LabeledContent("支持系统",value:game.systems.joined(separator:" / ")).font(.subheadline) }
            if let score = game.metacritic { LabeledContent("Metacritic",value:String(score)+"/100").font(.subheadline) }
            if !game.features.isEmpty {
                Text("游戏特性").font(.headline)
                Text(game.features.joined(separator:" · ")).font(.subheadline).foregroundStyle(.secondary)
            }
            if !game.languages.isEmpty {
                DisclosureGroup("支持语言") { Text(verbatim:game.languages).font(.subheadline).frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,6) }
            }
            if !game.requirements.isEmpty {
                DisclosureGroup("系统配置") {
                    ForEach(game.requirements.indices,id:\.self) { index in
                        VStack(alignment:.leading,spacing:6) {
                            Text(game.requirements[index].0).bold()
                            Text(verbatim:game.requirements[index].1).foregroundStyle(.secondary)
                        }.font(.subheadline).frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,6)
                    }
                }
            }
            Link(destination:URL(string:"https://store.steampowered.com/recommended/morelike/app/\(game.id)/")!) {
                HStack { Text("在 Steam 浏览类似游戏"); Spacer(); Image(systemName:"arrow.up.right") }.font(.subheadline)
            }
            if !game.dlc.isEmpty {
                Link(destination:URL(string:"https://store.steampowered.com/dlc/\(game.id)/")!) {
                    HStack {
                        Text("DLC 与扩展内容")
                        Spacer()
                        Text("\(game.dlc.count) 项 · Steam").foregroundStyle(.secondary)
                        Image(systemName:"arrow.up.right")
                    }.font(.subheadline)
                }
            }
        }
    }

    private var personal: some View {
        VStack(alignment:.leading,spacing:16) {
            if owned.isEmpty && sessions.isEmpty {
                ContentUnavailableView("尚未入库",systemImage:"books.vertical",description:Text("登录 Steam 同步游戏库后，可在这里查看个人数据。"))
            } else {
                HStack {
                    metric(duration(sessions),"PlayLog 记录")
                    metric(String(sessions.count),"游玩场次")
                }
                if let last = sessions.max(by:{ $0.end < $1.end }) {
                    LabeledContent("最近记录",value:Date(timeIntervalSince1970:Double(last.end)).formatted())
                }
                if !owned.isEmpty {
                    Text("Steam 平台累计").font(.headline)
                    ForEach(owned) { version in
                        LabeledContent(version.account ?? "Steam",value:version.minutes.map { String(format:"%.1f 小时",Double($0)/60) } ?? "未提供")
                    }
                    Text("平台累计与本地场次可能重叠，不直接相加。").font(.caption).foregroundStyle(.secondary)
                }
                let steam = owned.filter { ($0.account ?? "").range(of:"^[0-9]{17}$",options:.regularExpression) != nil }
                if let base,!steam.isEmpty { SteamAchievements(base:base,key:key,versions:steam) }
                if !sessions.isEmpty {
                    Text("最近游玩").font(.headline)
                    ForEach(Array(sessions.sorted { $0.end > $1.end }.prefix(10))) { row in
                        LabeledContent(row.date.formatted(date:.abbreviated,time:.shortened),value:duration([row])).font(.subheadline)
                    }
                }
            }
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:16) {
                gallery
                VStack(alignment:.leading,spacing:12) {
                    HStack(alignment:.firstTextBaseline) {
                        Text(game.name).font(.title2.bold())
                        Spacer(minLength:4)
                        if !owned.isEmpty { Label("已入库",systemImage:"checkmark.circle.fill").font(.caption.bold()).foregroundStyle(.teal) }
                    }
                    HStack {
                        PriceLine(game:game)
                        Spacer()
                        Link("Steam 商店 ↗",destination:game.link).font(.subheadline.bold())
                    }
                    Text("商店地区："+(SteamStore.regions[region] ?? "中国大陆")).font(.caption).foregroundStyle(.secondary)
                    if failed { Button("商店资料读取失败 · 重试") { Task { await loadDetail() } } }
                    Picker("游戏详情",selection:$tab) {
                        ForEach(["游戏","评测","我的数据"],id:\.self) { Text($0).tag($0) }
                    }.pickerStyle(.segmented)
                    if tab == "游戏" { overview }
                    if tab == "我的数据" { personal }
                    if tab == "评测" { summary }
                }.padding(.horizontal)
                if tab == "评测" {
                    ForEach(page.entries) { row in review(row).padding(.horizontal) }
                    Group {
                        if reading { ProgressView() }
                        else if !issue.isEmpty { Button(issue+" · 重试") { Task { await loadReviews() } } }
                        else if page.entries.isEmpty { Text("当前条件下暂无评测").foregroundStyle(.secondary) }
                        else if more { Button("查看更多评测") { Task { await loadReviews(append:true) } } }
                    }.frame(maxWidth:.infinity)
                }
            }.padding(.bottom,30)
        }.navigationTitle("游戏详情").navigationBarTitleDisplayMode(.inline)
         .toolbar(.hidden,for:.tabBar)
         .toolbar { ShareLink(item:game.link) }
         .task { await loadDetail() }
         .task { await loadRecent() }
         .task(id:scene) {
            guard scene == .active else { return }
            while !Task.isCancelled {
                await loadPlayers()
                do { try await Task.sleep(for:.seconds(90)) } catch { break }
            }
         }
         .task(id:selection) { page = OpinionPage();updated = nil;more = false;await loadReviews() }
         .refreshable {
            async let a: Void = loadReviews()
            async let b: Void = loadDetail()
            async let c: Void = loadPlayers()
            async let d: Void = loadRecent()
            _ = await (a,b,c,d)
         }
    }
}
