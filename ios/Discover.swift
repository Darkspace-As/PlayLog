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
        ticket = request
        loading = true
        error = ""
        defer { if ticket == request { loading = false } }
        do {
            if delay && !term.isEmpty { try await Task.sleep(for:.milliseconds(450)) }
            let fetched = try await SteamStore.browse(term)
            guard ticket == request,term == query,!Task.isCancelled else { return }
            groups = fetched
        } catch {
            if ticket == request && !Task.isCancelled { self.error = "暂时无法读取 Steam 商店" }
        }
    }
    private func tile(_ item: StoreItem,compact:Bool) -> some View {
        NavigationLink { SteamDetail(seed:item) } label: {
            let layout = compact ? AnyLayout(HStackLayout(spacing:12)) : AnyLayout(VStackLayout(alignment:.leading,spacing:7))
            layout {
                StoreArt(address:item.header).frame(width:compact ? 124 : nil).clipShape(.rect(cornerRadius:8))
                VStack(alignment:.leading,spacing:5) {
                    Text(item.name).font(.subheadline.bold()).lineLimit(2)
                    PriceLine(game:item)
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
                            NavigationLink { SteamDetail(seed:lead) } label: {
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
             .task(id:query) { groups = [:];await load(delay:true) }
             .refreshable { await load(delay:false) }
        }
    }
}

struct SteamDetail: View {
    let seed:StoreItem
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
    private var selection:String { language+String(order) }

    @MainActor private func loadDetail() async {
        do {
            detail = try await SteamStore.details(seed.id)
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
            let result = try await SteamStore.reviews(seed.id,language,order,cursor)
            guard current == ticket,selection == filter,!Task.isCancelled else { return }
            var seen = Set(append ? page.entries.map(\.id) : [])
            let unique = result.entries.filter { seen.insert($0.id).inserted }
            if append {
                page.entries.append(contentsOf:unique)
                page.cursor = result.cursor
            } else {
                page = result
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
            if let count = page.count,count > 0,let likes = page.positive {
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

    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:16) {
                gallery
                VStack(alignment:.leading,spacing:12) {
                    Text(game.name).font(.title2.bold())
                    HStack {
                        PriceLine(game:game)
                        Spacer()
                        Link("Steam 商店 ↗",destination:game.link).font(.subheadline.bold())
                    }
                    if failed { Button("商店资料读取失败 · 重试") { Task { await loadDetail() } } }
                    if !game.description.isEmpty { Text(verbatim:game.description).font(.subheadline).lineSpacing(4) }
                    ForEach(game.metadata.indices,id:\.self) { index in
                        LabeledContent(game.metadata[index].0,value:game.metadata[index].1).font(.subheadline)
                    }
                    Divider()
                    summary
                }.padding(.horizontal)
                ForEach(page.entries) { row in review(row).padding(.horizontal) }
                Group {
                    if reading { ProgressView() }
                    else if !issue.isEmpty { Button(issue+" · 重试") { Task { await loadReviews() } } }
                    else if page.entries.isEmpty { Text("当前条件下暂无评测").foregroundStyle(.secondary) }
                    else if more { Button("查看更多评测") { Task { await loadReviews(append:true) } } }
                }.frame(maxWidth:.infinity)
            }.padding(.bottom,30)
        }.navigationTitle("游戏详情").navigationBarTitleDisplayMode(.inline)
         .toolbar(.hidden,for:.tabBar)
         .toolbar { ShareLink(item:game.link) }
         .task { await loadDetail() }
         .task(id:selection) { page = OpinionPage();updated = nil;more = false;await loadReviews() }
         .refreshable { await loadReviews();await loadDetail() }
    }
}
