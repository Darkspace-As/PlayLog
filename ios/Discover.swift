import SwiftUI

private struct StoreArt: View {
    let address:String
    var ratio:CGFloat = 2.14
    var body:some View {
        Rectangle().fill(Color.secondary.opacity(0.12)).aspectRatio(ratio,contentMode:.fit)
            .overlay {
                PublicArtwork(url:address.hasPrefix("https://") ? URL(string:address):nil) {Image(systemName:"gamecontroller").foregroundStyle(.secondary)}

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
    @Environment(\.playlogLayout) private var visualStyle
    @Environment(\.playlogPalette) private var palette
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.playlogArchive) private var archive
    @Environment(\.playlogProof) private var proof
    @Environment(\.playlogAccent) private var accent
    let entries: [Session]
    var base: URL? = nil
    var key = ""
    @AppStorage("steamRegion") private var region = "cn"
    private var gateway: SteamStore.Gateway? {base.map {SteamStore.Gateway(base:$0,key:key,archive:archive,proof:proof)}}
    private var owned: [Int] {
        entries.filter { $0.kind == "library" && $0.platform == "Steam" }.compactMap { Int($0.appId ?? "") }
    }
    @State private var category = "推荐"
    @State private var board = "热销"
    @State private var search = ""
    @State private var groups = [String:[StoreItem]]()
    @State private var followed = [MarketFollowed]()
    @State private var followIssue = false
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
            let fetched = try await SteamStore.browse(term,region:shop,gateway:gateway)
            guard ticket == request,term == query,shop == region,!Task.isCancelled else { return }
            groups = fetched
        } catch {
            if ticket == request && !Task.isCancelled { self.error = "暂时无法读取 Steam 商店" }
        }
    }
    @MainActor private func loadFollowed() async {
        guard let base else { return }
        do { followed = try await MarketService.followed(base:base,key:key,archive:archive,proof:proof);followIssue=false }
        catch { if !Task.isCancelled { followIssue=true } }
    }
    private func tile(_ item: StoreItem,compact:Bool) -> some View {
        NavigationLink { SteamDetail(seed:item,entries:entries,base:base,key:key) } label: {
            let row = compact || visualStyle == .focus
            let layout = row ? AnyLayout(HStackLayout(spacing:visualStyle.gap)) : AnyLayout(VStackLayout(alignment:.leading,spacing:7))
            layout {
                StoreArt(address:item.header).frame(width:row ? (visualStyle == .focus ? 99 : 124) : nil).clipShape(.rect(cornerRadius:visualStyle.radius/2))
                VStack(alignment:.leading,spacing:5) {
                    Text(item.name).font(.subheadline.bold()).lineLimit(2)
                    PriceLine(game:item)
                    if owned.contains(item.id) {
                        Label("已入库",systemImage:"checkmark").font(.caption2.bold()).foregroundStyle(accent)
                    }
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        }.buttonStyle(.plain)
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVStack(alignment:.leading,spacing:visualStyle.gap) {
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
                                    ForEach(["热销","特惠","新品","即将推出","关注在线"],id:\.self) { name in
                                        Button { board = name } label: {
                                            Text(name).font(.subheadline.bold()).padding(.vertical,9)
                                                .foregroundStyle(board == name ? Color.primary : Color.secondary)
                                                .overlay(alignment:.bottom) {
                                                    if board == name { Capsule().fill(accent).frame(height:3) }
                                                }
                                        }
                                    }
                                }
                            }
                        }
                        if query.isEmpty && board == "关注在线" {
                            Text("按收藏游戏最近一次 Steam 在线数据排序，不代表全站排行。").font(.caption).foregroundStyle(.secondary)
                            if base == nil {
                                ContentUnavailableView("尚未连接服务器",systemImage:"chart.line.uptrend.xyaxis",description:Text("连接个人服务器后可持续采集收藏游戏的在线人数。"))
                            } else {
                                if followIssue { Button("暂时无法读取 · 重试") { Task { await loadFollowed() } } }
                                ForEach(followed) { row in
                                    NavigationLink {
                                        SteamDetail(seed:StoreItem(id:row.appid,name:row.name,image:row.image),entries:entries,base:base,key:key)
                                    } label: {
                                        HStack(spacing:12) {
                                            StoreArt(address:row.image).frame(width:110).clipShape(.rect(cornerRadius:8))
                                            VStack(alignment:.leading,spacing:4) {
                                                Text(row.name).font(.subheadline.bold()).foregroundStyle(.primary)
                                                Text((row.players.map{$0.formatted()} ?? "—")+" 在线").font(.subheadline.weight(.medium)).foregroundStyle(accent)
                                                if row.stale { Text("暂未更新").font(.caption).foregroundStyle(.secondary) }
                                            }
                                            Spacer()
                                        }
                                    }.buttonStyle(.plain)
                                }
                                if followed.isEmpty && !followIssue { Text("尚无关注游戏").font(.subheadline).foregroundStyle(.secondary) }
                            }
                            Link("Steam 官方全站在线排行 ↗",destination:URL(string:"https://store.steampowered.com/charts/mostplayed")!)
                        }else{
                        let results = groups[query.isEmpty ? board : "搜索"] ?? []
                        if results.isEmpty && !loading && error.isEmpty { Text("没有找到游戏").foregroundStyle(.secondary) }
                        ForEach(Array(results.enumerated()),id:\.offset) { index,game in
                            HStack(spacing:8) {
                                if query.isEmpty { Text(String(index+1)).monospacedDigit().foregroundStyle(.secondary) }
                                tile(game,compact:true)
                            }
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
                                    }.clipShape(.rect(cornerRadius:visualStyle.radius))
                            }.buttonStyle(.plain)
                        }
                        ForEach(["特惠","新品","热销","即将推出"],id:\.self) { key in
                            if let items = groups[key],!items.isEmpty {
                                HStack {
                                    Text(key).font(.headline)
                                    Spacer()
                                    Button("更多 ›") { board = key;category = "榜单" }.font(.subheadline)
                                }
                                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:visualStyle.verticalDiscover || textSize.isAccessibilitySize ? 1 : 2),alignment:.leading,spacing:visualStyle.gap) {
                                    ForEach(Array(items.prefix(4).enumerated()),id:\.offset) { _,game in tile(game,compact:false) }
                                }
                            }
                        }
                    }
                }.padding(.horizontal,16).padding(.bottom,24)
            }.background(visualStyle.surface(palette)).navigationTitle("发现").navigationBarTitleDisplayMode(.inline)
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
             .task(id:category+"|"+board) { if category=="榜单" && board=="关注在线" { await loadFollowed() } }
             .refreshable { if category=="榜单" && board=="关注在线" { await loadFollowed() } else { await load(delay:false) } }
        }
    }
}

struct SteamDetail: View {
    @Environment(\.playlogLayout) private var visualStyle
    @Environment(\.playlogPalette) private var palette
    @Environment(\.playlogArchive) private var archive
    @Environment(\.playlogProof) private var proof
    @Environment(\.playlogAccent) private var accent
    let seed:StoreItem
    var entries: [Session] = []
    var base: URL? = nil
    var key = ""
    var shopRegion: String? = nil
    @AppStorage("steamRegion") private var savedRegion = "cn"
    private var region: String { shopRegion ?? savedRegion }
    @Environment(\.scenePhase) private var scene
    @State private var tab = "概览"
    @State private var reviewType = 0
    @State private var rating: OpinionPage?
    @State private var recentRating: OpinionPage?
    @State private var ratingChecked:Date?
    @State private var ratingStale=false
    @State private var recentStale=false
    @State private var readingRating=false
    @State private var activity: MarketActivity?
    @State private var personalActivity = [SteamAccountActivity]()
    @State private var personalScope: ActivityScope?
    @State private var personalError = false
    @State private var personalTicket = UUID()
    @State private var readingPlayers = false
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
    private var gateway: SteamStore.Gateway? {base.map {SteamStore.Gateway(base:$0,key:key,archive:archive,proof:proof)}}
    private var game:StoreItem { detail ?? seed }
    private var selection:String { language+"|"+String(order)+"|"+String(reviewType) }
    private var owned: [Session] {
        entries.filter { $0.kind == "library" && $0.platform == "Steam" && Int($0.appId ?? "") == seed.id }
    }
    private var sessions: [Session] {
        let identity = GameIdentity(entries)
        return entries.filter { $0.kind != "library" && $0.platform == "Steam" && Int(identity.appID($0) ?? "") == seed.id }
    }

    @MainActor private func loadPersonal() async {
        let target = ActivityScope(base:base,key:key,archive:archive)
        if personalScope != target { personalScope = target;personalActivity = [];personalError = false }
        guard let base,!owned.isEmpty else { return }
        let ticket = UUID()
        personalTicket = ticket
        do {
            let value = try await SteamActivityService.read(base:base,key:key,archive:archive,proof:proof,appId:seed.id)
            guard !Task.isCancelled,personalTicket == ticket,personalScope == target else { return }
            personalActivity = value
            personalError = false
        } catch {
            if !Task.isCancelled,personalTicket == ticket,personalScope == target { personalError = true }
        }
    }

    @MainActor private func loadPlayers() async {
        guard !readingPlayers else { return }
        readingPlayers=true
        defer { readingPlayers=false }
        do {
            let value = try await MarketService.activity(seed.id,base:base,key:key,archive:archive,proof:proof)
            guard !Task.isCancelled else { return }
            activity = value
        } catch { if !Task.isCancelled { activity?.stale=true } }
    }

    @MainActor private func loadRecent() async {
        guard !readingRating else {return}
        readingRating=true;defer {readingRating=false}
        do {
            let result=try await SteamStore.reviews(seed.id,"all",0,"*",limit:1,gateway:gateway)
            guard !Task.isCancelled else {return}
            rating=result;ratingChecked=result.checked;ratingStale=false
        } catch {if !Task.isCancelled {ratingStale=true}}
        guard !Task.isCancelled else {return}
        do {
            let recent=try await SteamStore.reviews(seed.id,"all",1,"*",days:30,limit:1,gateway:gateway)
            guard !Task.isCancelled else {return}
            recentRating=recent;recentStale=false
        } catch {if !Task.isCancelled {recentStale=true}}
    }

    private func rate(_ page: OpinionPage?) -> String {
        guard let page, let count = page.count,let positive = page.positive,
              count > 0, positive >= 0,positive <= count else { return "—" }
        return (Double(positive)/Double(count)).formatted(.percent.precision(.fractionLength(0)))
    }

    @MainActor private func loadDetail() async {
        do {
            let result = try await SteamStore.details(seed.id,region:region,gateway:gateway)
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
            let result = try await SteamStore.reviews(seed.id,language,order,cursor,reviewType:reviewType,gateway:gateway)
            guard current == ticket,selection == filter,!Task.isCancelled else { return }
            var seen = Set(append ? page.entries.map(\.id) : [])
            let unique = result.entries.filter { seen.insert($0.id).inserted }
            if append {
                page.entries.append(contentsOf:unique)
                page.cursor = result.cursor
            } else {
                page = result

                page.entries = unique
                updated = result.checked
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
                Button {Task {await loadReviews()}} label:{Image(systemName:"arrow.clockwise")}.disabled(reading).accessibilityLabel("刷新评测")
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
                    Text(ratio.formatted(.percent.precision(.fractionLength(1)))).font(.title.bold()).foregroundStyle(accent)
                    VStack(alignment:.leading) {
                        Text(page.label ?? "好评率").bold()
                        Text("\(count.formatted()) 条 Steam 购买评测").font(.caption).foregroundStyle(.secondary)
                    }
                }
                ProgressView(value:ratio).tint(accent)
            }
        }
    }

    private func review(_ row:SteamOpinion) -> some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Label(row.positive ? "推荐" : "不推荐",systemImage:row.positive ? "hand.thumbsup.fill" : "hand.thumbsdown.fill")
                    .font(.subheadline.bold()).foregroundStyle(row.positive ? accent : Color.orange)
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
            .background(Color.secondary.opacity(0.075),in:.rect(cornerRadius:visualStyle.radius/2))
    }

    private func infoPage<T:View>(_ title:String,@ViewBuilder content:()->T) -> some View {
        ScrollView {
            VStack(alignment:.leading,spacing:15,content:content).frame(maxWidth:.infinity,alignment:.leading).padding(16)
        }.navigationTitle(title).navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    }
    private func nextLabel(_ title:String,_ icon:String) -> some View {
        HStack(spacing:10) {
            Image(systemName:icon).foregroundStyle(accent).frame(width:24)
            Text(title).font(.subheadline.weight(.medium)).foregroundStyle(.primary)
            Spacer()
            Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
        }.padding(.vertical,13)
    }
    private func contentPanel<T:View>(@ViewBuilder content:()->T) -> some View {
        VStack(alignment:.leading,spacing:10,content:content).frame(maxWidth:.infinity,alignment:.leading)
            .padding(visualStyle.dashboard ? 11 : 14).background(Color(uiColor:.secondarySystemGroupedBackground),in:.rect(cornerRadius:visualStyle.radius))
    }
    private var externalLinks: some View {
        VStack(alignment:.leading,spacing:0) {
            Link(destination:URL(string:"https://store.steampowered.com/recommended/morelike/app/\(game.id)/")!) { nextLabel("类似游戏 · Steam","square.stack") }
            if !game.dlc.isEmpty {
                Divider()
                Link(destination:URL(string:"https://store.steampowered.com/dlc/\(game.id)/")!) { nextLabel("DLC 与扩展 · \(game.dlc.count) 项","square.on.square") }
            }
            Divider()
            Link(destination:URL(string:"https://steamdb.info/app/\(game.id)/")!) { nextLabel("SteamDB 更多数据","arrow.up.right") }
        }
    }
    private var overview: some View {
        VStack(alignment:.leading,spacing:14) {
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:8) {
                metric(activity?.countLabel ?? "—","当前在线 · Steam")
                metric(rate(rating),"Steam 总体好评率")
                metric(rate(recentRating),"近30天评测好评率")
                metric(activity?.peak24.map{$0.formatted()} ?? "—","24小时采样峰值")
            }
            HStack {
                Text(activity?.freshness ?? "正在读取在线人数").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("刷新") { Task { await loadPlayers();await loadRecent() } }.font(.caption).disabled(readingPlayers || readingRating)
            }
            VStack(alignment:.leading,spacing:2) {
                Text(ratingChecked.map{(ratingStale ? "总体 · 上次成功 ":"总体 · 更新于 ")+$0.formatted(date:.omitted,time:.shortened)} ?? "总体评测暂未获取")
                Text(recentRating?.checked.map{(recentStale ? "近30天 · 上次成功 ":"近30天 · 更新于 ")+$0.formatted(date:.omitted,time:.shortened)} ?? "近30天评测暂未获取")
            }.font(.caption).foregroundStyle(.secondary)
            contentPanel {
                HStack {
                    Text("游戏简介").font(.headline)
                    Spacer()
                    NavigationLink("全文 ›") {
                        infoPage("游戏简介") { Text(verbatim:game.fullDescription.isEmpty ? (game.description.isEmpty ? "暂无简介" : game.description) : game.fullDescription).font(.body).lineSpacing(5).textSelection(.enabled) }
                    }.font(.subheadline)
                }
                Text(verbatim:game.description.isEmpty ? "Steam 暂未提供简介" : game.description).font(.subheadline).lineSpacing(4)
                Divider()
                ForEach(game.metadata.indices,id:\.self) { index in
                    LabeledContent(game.metadata[index].0,value:game.metadata[index].1).font(.subheadline)
                }
                if !game.systems.isEmpty { LabeledContent("支持系统",value:game.systems.joined(separator:" / ")).font(.subheadline) }
                if let coming=game.comingSoon { LabeledContent("发售状态",value:coming ? "即将推出" : "已发行").font(.subheadline) }
                LabeledContent("游戏模式",value:game.capabilities.isEmpty ? "Steam 未标注" : game.capabilities.joined(separator:" · ")).font(.subheadline)
            }
            contentPanel {
                VStack(spacing:0) {
                    NavigationLink {
                        infoPage("游戏特性") {
                            Text("游戏功能").font(.headline)
                            if game.features.isEmpty { Text("Steam 未提供特性").foregroundStyle(.secondary) }
                            ForEach(Array(game.features.enumerated()),id:\.offset) { _,value in
                                Label(value,systemImage:"checkmark.circle").font(.subheadline).foregroundStyle(.primary)
                            }
                            Divider()
                            Text("支持语言").font(.headline)
                            Text(verbatim:game.languages.isEmpty ? "Steam 未提供语言信息" : game.languages).font(.subheadline)
                            Text("商店未标注的功能不能据此判断一定不支持；在线多人也不代表单人必须联网。").font(.caption).foregroundStyle(.secondary)
                        }
                    } label: { nextLabel("游戏特性与语言","checkmark.seal") }
                    Divider()
                    NavigationLink {
                        infoPage("系统配置") {
                            if game.requirements.isEmpty { Text("Steam 暂未提供配置").foregroundStyle(.secondary) }
                            ForEach(game.requirements.indices,id:\.self) { index in
                                Text(game.requirements[index].0).font(.headline)
                                Text(verbatim:game.requirements[index].1).font(.subheadline).lineSpacing(3).textSelection(.enabled)
                                Divider()
                            }
                        }
                    } label: { nextLabel("系统配置","desktopcomputer") }
                    Divider()
                    NavigationLink { GameNewsView(id:game.id,base:base,key:key) } label: { nextLabel("游戏公告","newspaper") }
                    Divider()
                    externalLinks
                }
            }
        }
    }
    private var market: some View {
        VStack(alignment:.leading,spacing:14) {
            contentPanel { MarketTrend(activity:activity,base:base);Button("刷新在线人数") { Task { await loadPlayers() } }.font(.subheadline).disabled(readingPlayers) }
            contentPanel {
                Text("其他指标").font(.headline)
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:8) {
                    metric(game.achievementTotal.map{$0.formatted()} ?? "—","Steam 成就数")
                    metric(game.metacritic.map{"\($0)/100"} ?? "—","Metacritic")
                    metric(rating?.count.map{$0.formatted()} ?? "—","Steam 购买评测数")
                    metric(rate(rating),"Steam 好评率")
                }
                if let checked=game.checked { Text("商店资料更新于 "+checked.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary) }
                externalLinks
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
                    Text("Steam 平台游玩数据").font(.headline)
                    let index = personalScope == ActivityScope(base:base,key:key,archive:archive) ? SteamActivityService.index(personalActivity) : [:]
                    ForEach(owned) { version in
                        SteamPlatformActivityCard(row:version,observation:index[version.account ?? ""]?[version.appId ?? ""])
                    }
                    if personalError && personalScope == ActivityScope(base:base,key:key,archive:archive) {
                        Text("平台活动暂时无法刷新，可下拉重试。").font(.caption).foregroundStyle(.secondary)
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
            LazyVStack(alignment:.leading,spacing:visualStyle.gap) {
                gallery.clipShape(.rect(cornerRadius:visualStyle.radius)).padding(.horizontal,16)
                VStack(alignment:.leading,spacing:12) {
                    HStack(alignment:.firstTextBaseline) {
                        Text(game.name).font(.title2.bold())
                        Spacer(minLength:4)
                        if !owned.isEmpty { Label("已入库",systemImage:"checkmark.circle.fill").font(.caption.bold()).foregroundStyle(accent) }
                    }
                    HStack {
                        PriceLine(game:game)
                        Spacer()
                        Link("Steam 商店 ↗",destination:game.link).font(.subheadline.bold())
                    }
                    let tags = Array((game.genres+game.capabilities).prefix(6))
                    if !tags.isEmpty {
                        ScrollView(.horizontal,showsIndicators:false) {
                            HStack(spacing:6) {
                                ForEach(Array(tags.enumerated()),id:\.offset) { _,tag in
                                    Text(tag).font(.caption.weight(.medium)).padding(.horizontal,9).padding(.vertical,5)
                                        .background(Color.secondary.opacity(0.08),in:.rect(cornerRadius:6))
                                }
                            }
                        }
                    }
                    Text("商店地区："+(SteamStore.regions[region] ?? "中国大陆")).font(.caption).foregroundStyle(.secondary)
                    if failed { Button("商店资料读取失败 · 重试") { Task { await loadDetail() } } }
                    Picker("游戏详情",selection:$tab) {
                        ForEach(["概览","数据","评测","我的数据"],id:\.self) { Text($0).tag($0) }
                    }.pickerStyle(.segmented)
                    if tab == "概览" || tab == "数据" {
                        PriceWatchPanel(game:game,region:region,base:base,key:key,confirmed:detail != nil,compact:tab=="概览")
                    }
                    if tab == "概览" { overview }
                    if tab == "数据" { market }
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
            }.padding(.top,8).padding(.bottom,30)
        }.background(visualStyle.surface(palette)).navigationTitle("游戏详情").navigationBarTitleDisplayMode(.inline)
         .toolbar(.hidden,for:.tabBar)
         .toolbar { ShareLink(item:game.link) }
         .task { await loadDetail() }
         .task(id:scene) {
            guard scene == .active else {return}
            while !Task.isCancelled {
                await loadRecent()
                do {try await Task.sleep(for:.seconds(600))} catch {break}
            }
         }
         .task(id:scene) {
            guard scene == .active else { return }
            while !Task.isCancelled {
                await loadPlayers()
                do { try await Task.sleep(for:.seconds(90)) } catch { break }
            }
         }
         .task(id:selection) { page = OpinionPage();updated = nil;more = false;await loadReviews() }
         .task(id:tab) { if tab == "我的数据" { await loadPersonal() } }
         .refreshable {
            async let a: Void = loadReviews()
            async let b: Void = loadDetail()
            async let c: Void = loadPlayers()
            async let d: Void = loadRecent()
            _ = await (a,b,c,d)
            if tab == "我的数据" { await loadPersonal() }
         }
    }
}
