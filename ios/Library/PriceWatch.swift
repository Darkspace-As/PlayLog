import SwiftUI
import Charts

struct PricePoint: Codable, Identifiable {
    let stamp: Int
    let currency: String
    let amount: Int
    let label: String
    var id: Int { stamp }
    var date: Date { Date(timeIntervalSince1970:Double(stamp)) }
}
struct PriceLow: Codable { let amount: Int; let label: String }
struct WatchedGame: Codable, Identifiable {
    let appid: Int
    let region: String
    var name: String
    var image: String
    let added: Int
    var checked: Int = 0
    var failed: Int = 0
    var comingSoon: Bool?
    var release: String?
    var releaseChecked: Int?
    var price: PricePoint?
    var lowest: PriceLow?
    var history: [PricePoint]?
    var id: String { "\(appid):\(region)" }
}
struct PriceAlert: Codable, Identifiable {
    let id, appid: Int
    let region, name: String
    let stamp: Int
    let currency: String
    let old, new: Int
    let label: String
    var seen: Bool
}
struct ReleaseAlert: Codable, Identifiable {
    let id, appid: Int
    let region, name: String
    let stamp: Int
    let release: String
    var seen: Bool
}
struct AlertPage: Codable {
    var unread: Int; var entries: [PriceAlert]
    var releaseUnread: Int?; var releases: [ReleaseAlert]?
    var totalUnread: Int { unread + (releaseUnread ?? 0) }
}

private enum LocalPriceBook {
    struct Book: Codable {
        var games = [WatchedGame]()
        var alerts = [PriceAlert]()
        var releases: [ReleaseAlert]?
        var next = 1
    }
    static let url = URL.applicationSupportDirectory.appending(path:"price-watch-local.json")
    static func read() throws -> Book {
        do { return try JSONDecoder().decode(Book.self,from:Data(contentsOf:url)) }
        catch let failure as NSError where failure.domain == NSCocoaErrorDomain && failure.code == NSFileReadNoSuchFileError { return Book() }
    }
    static func write(_ book:Book) throws {
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(book).write(to:url,options:[.atomic,.completeFileProtection])
    }
    // Only observe successful regional store detail reads; never treat a missing quote as zero.
    static func observe(_ game: StoreItem, region: String, in book: inout Book) {
        guard let index = book.games.firstIndex(where:{ $0.appid == game.id && $0.region == region }) else { return }
        var row = book.games[index]
        let stamp = Int(Date.now.timeIntervalSince1970)
        let previous = row.price
        row.checked = stamp
        row.name = game.name
        row.image = game.header
        if let coming = game.comingSoon {
            let date = game.metadata.first { $0.0 == "发行日期" }?.1 ?? ""
            if row.comingSoon == true && !coming && !(book.releases ?? []).contains(where: { $0.appid == row.appid && $0.region == row.region }) {
                var releases = book.releases ?? []
                releases.insert(ReleaseAlert(id:book.next,appid:row.appid,region:row.region,name:row.name,stamp:stamp,release:date,seen:false),at:0)
                book.next += 1
                book.releases = releases
            }
            row.comingSoon = coming
            row.release = date
            row.releaseChecked = stamp
        }
        guard let amount = game.amount,let currency = game.currency, let label = game.price,amount >= 0 else {
            row.failed = 1
            book.games[index] = row
            return
        }
        row.failed = 0
        let point = PricePoint(stamp:max(stamp,(previous?.stamp ?? 0)+1),currency:currency,amount:amount,label:label)
        var history = row.history ?? []
        if previous?.currency != currency || previous?.amount != amount || (previous?.stamp ?? 0)/86400 != stamp/86400 {
            history.append(point)
            if let previous,previous.currency == currency,amount < previous.amount {
                book.alerts.insert(PriceAlert(id:book.next,appid:row.appid,region:row.region,name:row.name,stamp:stamp,currency:currency,old:previous.amount,new:amount,label:label,seen:false),at:0)
                book.next += 1
                book.alerts = Array(book.alerts.prefix(100))
            }
        }
        let knownLow = history.filter { $0.currency == currency }.min { $0.amount < $1.amount }
        if let low = row.lowest,previous?.currency == currency,low.amount <= (knownLow?.amount ?? amount) {
            row.lowest = low
        } else if let low = knownLow { row.lowest = PriceLow(amount:low.amount,label:low.label) }
        else { row.lowest = PriceLow(amount:amount,label:label) }
        row.price = history.last ?? point
        row.history = Array(history.suffix(1000))
        book.games[index] = row
    }
}

private struct PriceWatchClient {
    let archive: String?
    let proof: Archive.Proof?
    let base: URL?
    let key: String
    @MainActor private func request<T: Decodable>(_ path:String,_ params:[URLQueryItem] = [],body:[String:Any]? = nil) async throws -> T {
        guard let base,base.scheme == "https",!key.isEmpty else { throw SyncProblem.rejected }
        let target = base.appending(path:path)
        var req = URLRequest(url:params.isEmpty ? target : target.appending(queryItems:params),timeoutInterval:30)
        req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        if let body {
            req.httpMethod = "POST"
            req.setValue("application/json",forHTTPHeaderField:"Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject:body)
        }
        try Archive.protectVerified(&req,archive,proof)
        let (data,response) = try await URLSession.shared.data(for:req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
        return try JSONDecoder().decode(T.self,from:data)
    }
    @MainActor func item(_ game:StoreItem,_ region:String,record:Bool) async throws -> WatchedGame? {
        if base != nil {
            let value:WatchedGame? = try await request("watch/item",[URLQueryItem(name:"id",value:String(game.id)),URLQueryItem(name:"region",value:region)])
            if let value, (value.appid != game.id || value.region != region) {throw SyncProblem.rejected}
            return value
        }
        var book = try LocalPriceBook.read()
        if record && book.games.contains(where:{ $0.appid == game.id && $0.region == region }) {
            LocalPriceBook.observe(game,region:region,in:&book)
            try LocalPriceBook.write(book)
        }
        return book.games.first { $0.appid == game.id && $0.region == region }
    }
    @MainActor func add(_ game:StoreItem,_ region:String,confirmed:Bool) async throws -> WatchedGame {
        if base != nil {
            let value:WatchedGame=try await request("watch/add",body:["id":game.id,"region":region])
            guard value.appid==game.id,value.region==region else {throw SyncProblem.rejected}
            return value
        }
        let detail:StoreItem
        if confirmed { detail = game } else { detail = try await SteamStore.details(game.id,region:region) }
        try Task.checkCancellation()
        guard detail.id==game.id else {throw SyncProblem.rejected}
        var book = try LocalPriceBook.read()
        if let row = book.games.first(where:{ $0.appid == game.id && $0.region == region }) { return row }
        guard book.games.count < 200 else { throw SyncProblem.rejected }
        book.games.insert(WatchedGame(appid:detail.id,region:region,name:detail.name,image:detail.header,added:Int(Date.now.timeIntervalSince1970)),at:0)
        LocalPriceBook.observe(detail,region:region,in:&book)
        try LocalPriceBook.write(book)
        return book.games[0]
    }
    @MainActor func remove(_ game:StoreItem,_ region:String) async throws {
        if base != nil {
            let _: [String:String] = try await request("watch/remove",body:["id":game.id,"region":region])
        } else {
            var book = try LocalPriceBook.read()
            book.games.removeAll { $0.appid == game.id && $0.region == region }
            book.alerts.removeAll { $0.appid == game.id && $0.region == region }
            book.releases?.removeAll { $0.appid == game.id && $0.region == region }
            try LocalPriceBook.write(book)
        }
    }
    @MainActor func list(refresh:Bool) async throws -> [WatchedGame] {
        if base != nil { return try await request("watch/list") }
        if refresh {
            let now = Int(Date.now.timeIntervalSince1970)
            let due = try LocalPriceBook.read().games.filter { $0.checked < now-4*3600 }.sorted { $0.checked < $1.checked }
            for row in due.prefix(8) {
                if Task.isCancelled { break }
                do {
                    let item = try await SteamStore.details(row.appid,region:row.region)
                    try Task.checkCancellation()
                    guard item.id==row.appid else {throw SyncProblem.rejected}
                    var book = try LocalPriceBook.read()
                    LocalPriceBook.observe(item,region:row.region,in:&book)
                    try LocalPriceBook.write(book)
                } catch { break }
            }
        }
        return try LocalPriceBook.read().games
    }
    @MainActor func alerts() async throws -> AlertPage {
        if base != nil { return try await request("watch/alerts") }
        let book = try LocalPriceBook.read()
        let rows = book.alerts, releases = book.releases ?? []
        return AlertPage(unread:rows.filter {!$0.seen}.count,entries:rows,releaseUnread:releases.filter {!$0.seen}.count,releases:releases)
    }
    @MainActor func seen(_ through:Int) async throws {
        if base != nil {
            let _: [String:String] = try await request("watch/seen",body:["through":through])
        } else {
            var book = try LocalPriceBook.read()
            for i in book.alerts.indices where book.alerts[i].id <= through { book.alerts[i].seen = true }
            try LocalPriceBook.write(book)
        }
    }
    @MainActor func seenRelease(_ through:Int) async throws {
        if base != nil {
            let _: [String:String] = try await request("watch/release-seen",body:["through":through])
        } else {
            var book = try LocalPriceBook.read()
            var rows = book.releases ?? []
            for i in rows.indices where rows[i].id <= through { rows[i].seen = true }
            book.releases = rows
            try LocalPriceBook.write(book)
        }
    }
}

struct PriceWatchPanel: View {
    @Environment(\.playlogArchive) private var archive
    @Environment(\.playlogProof) private var proof
    @Environment(\.playlogAccent) private var accent
    let game: StoreItem
    let region: String
    let base: URL?
    let key: String
    let confirmed: Bool
    var compact: Bool = false
    @State private var row: WatchedGame?
    @State private var activeScope:[String]?
    @State private var request:ScopedRequest?
    @State private var busy = false
    @State private var loaded = false
    @State private var failure = ""
    @State private var removing = false
    @State private var removalScope:[String]?
    private var client: PriceWatchClient { PriceWatchClient(archive:archive,proof:proof,base:base,key:key) }
    private var scope:[String] {StoreRequestScope.game(game.id,region:region,base:base,key:key,archive:archive)}
    private var quoteScope:[String] {scope+[String(confirmed),String(game.amount ?? -1),game.currency ?? "",game.price ?? ""]}
    private var visibleRow:WatchedGame? {activeScope==scope ? row:nil}
    private var visibleLoaded:Bool {activeScope==scope && loaded}
    private var visibleBusy:Bool {activeScope==scope && busy}
    private var visibleFailure:String {activeScope==scope ? failure:""}

    @MainActor private func load() async {
        let target=scope
        if activeScope != target {
            request=nil;row=nil;busy=false;loaded=false;failure=""
            removing=false;removalScope=nil;activeScope=target
        }
        guard !busy else { return }
        let current=ScopedRequest(scope:quoteScope)
        request=current;loaded=false;failure=""
        do {
            let value = try await client.item(game,region,record:confirmed)
            guard !Task.isCancelled,current.accepts(request,scope:quoteScope),activeScope==target else {return}
            row=value;loaded=true
        } catch {
            if !Task.isCancelled,current.accepts(request,scope:quoteScope),activeScope==target {
                failure="暂时无法读取收藏状态"
            }
        }
    }
    @MainActor private func change(expected:[String],remove:Bool) async {
        guard expected==scope,activeScope==scope,loaded,!busy,(row != nil)==remove else {return}
        let current=ScopedRequest(scope:expected)
        request=current;busy=true;loaded=false;failure=""
        defer {if request==current {busy=false}}
        do {
            let value:WatchedGame?
            if remove {try await client.remove(game,region);value=nil}
            else {value=try await client.add(game,region,confirmed:confirmed)}
            guard current.accepts(request,scope:scope),activeScope==expected else {return}
            if Task.isCancelled {failure="无法确认收藏操作结果，请重新读取。";return}
            row=value;loaded=true
        } catch {
            if current.accepts(request,scope:scope),activeScope==expected {
                loaded=false;failure="无法确认收藏操作结果，请重新读取。"
            }
        }
    }
    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            Button {
                let target=scope
                if visibleRow != nil {removalScope=target;removing=true}
                else {Task {await change(expected:target,remove:false)}}
            } label: {
                Label(visibleRow == nil ? "收藏并追踪价格" : "已收藏 · 取消追踪",systemImage:visibleRow == nil ? "bookmark" : "bookmark.fill")
                    .frame(maxWidth:.infinity)
            }.buttonStyle(.bordered).disabled(!visibleLoaded || visibleBusy)
            if visibleBusy || (!visibleLoaded && visibleFailure.isEmpty) { ProgressView().frame(maxWidth:.infinity) }
            if !visibleFailure.isEmpty {
                HStack {
                    Text(visibleFailure).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("重试") { Task { await load() } }.font(.caption)
                }
            }
            if let row=visibleRow,!compact {
                if row.comingSoon == true { Label("即将发行 · "+releaseCountdown(row.release),systemImage:"calendar").font(.caption).foregroundStyle(accent) }
                HStack {
                    VStack(alignment:.leading,spacing:4) {
                        Text(row.price?.label ?? "—").font(.title3.bold())
                        Text("最近采集价").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment:.leading,spacing:4) {
                        Text(row.lowest?.label ?? "—").font(.title3.bold()).foregroundStyle(accent)
                        Text("已记录最低价").font(.caption).foregroundStyle(.secondary)
                    }
                }
                let history = (row.history ?? []).filter { $0.currency == row.price?.currency }
                if !history.isEmpty {
                    Chart(history) { point in
                        LineMark(x:.value("日期",point.date),y:.value("价格",Double(point.amount)/100))
                            .foregroundStyle(accent)
                        PointMark(x:.value("日期",point.date),y:.value("价格",Double(point.amount)/100))
                            .foregroundStyle(accent).symbolSize(13)
                    }.chartYAxis { AxisMarks(position:.leading) }.frame(height:120)
                        .accessibilityLabel("已采集的价格趋势")
                }
                if row.checked > 0 { Text("读取于 "+Date(timeIntervalSince1970:Double(row.checked)).formatted(date:.abbreviated,time:.shortened)).font(.caption2).foregroundStyle(.secondary) }
                Text((row.failed != 0 ? "最新报价不可用，保留已记录数据。":"")+"仅统计 PlayLog 开始追踪后的报价，非全历史史低。").font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.vertical,5)
         .task(id:quoteScope) {await load()}
         .onChange(of:scope) {_,_ in removing=false;removalScope=nil}
         .confirmationDialog("取消收藏并清除该地区的追踪记录？",isPresented:$removing,titleVisibility:.visible) {
            Button("取消追踪",role:.destructive) {
                guard let target=removalScope,target==scope else {return}
                removalScope=nil
                Task {await change(expected:target,remove:true)}
            }
            Button("取消",role:.cancel) {removalScope=nil}
         }
    }
}

struct PriceWatchShelf: View {
    @Environment(\.playlogArchive) private var archive
    @Environment(\.playlogProof) private var proof
    let base: URL?
    let key: String
    let entries: [Session]
    @State private var mode = "收藏"
    @State private var regionFilter = ""
    @State private var games = [WatchedGame]()
    @State private var alerts = AlertPage(unread:0,entries:[])
    @State private var loading = false
    @State private var failure = ""
    @State private var loadedScope:ActivityScope?
    @State private var loadTicket=UUID()
    @State private var marking=false
    private var scope:ActivityScope {ActivityScope(base:base,key:key,archive:archive)}
    private var client: PriceWatchClient { PriceWatchClient(archive:archive,proof:proof,base:base,key:key) }
    private var visibleGames:[WatchedGame] {loadedScope==scope ? games:[]}
    private var visibleAlerts:AlertPage {loadedScope==scope ? alerts:AlertPage(unread:0,entries:[])}
    @MainActor private func load(refresh:Bool = false) async {
        let target=scope,source=client,ticket=UUID()
        if loadedScope != target {
            games=[];alerts=AlertPage(unread:0,entries:[]);loadedScope=target;marking=false
        } else if loading || marking {return}
        loadTicket=ticket;loading=true;failure=""
        defer {if loadTicket==ticket {loading=false}}
        do {
            let nextGames=try await source.list(refresh:refresh)
            let nextAlerts=try await source.alerts()
            guard !Task.isCancelled,scope==target,loadTicket==ticket else{return}
            games=nextGames;alerts=nextAlerts
        } catch {if !Task.isCancelled,scope==target,loadTicket==ticket {failure="暂时无法更新收藏与提醒"}}
    }
    @MainActor private func markSeen() async {
        guard loadedScope==scope,!loading,!marking else{return}
        let target=scope,source=client,pending=alerts
        marking=true;defer{if scope==target{marking=false}}
        do {
            if pending.unread>0 {try await source.seen(pending.entries.map(\.id).max() ?? 0)}
            guard !Task.isCancelled,scope==target else{return}
            if (pending.releaseUnread ?? 0)>0 {try await source.seenRelease((pending.releases ?? []).map(\.id).max() ?? 0)}
            let next=try await source.alerts()
            guard !Task.isCancelled,scope==target else{return}
            alerts=next
        } catch {if !Task.isCancelled,scope==target {failure="无法更新已读状态"}}
    }
    var body: some View {
        ScrollView {
            LazyVStack(alignment:.leading,spacing:14) {
                Picker("价格追踪",selection:$mode) {
                    Text("收藏").tag("收藏")
                    Text(visibleAlerts.totalUnread > 0 ? "提醒 · \(visibleAlerts.totalUnread)" : "提醒").tag("提醒")
                }.pickerStyle(.segmented)
                HStack {
                    Label("地区",systemImage:"globe").font(.subheadline.weight(.medium))
                    Spacer()
                    Picker("地区",selection:$regionFilter) {
                        Text("全部地区").tag("")
                        ForEach(SteamStore.regions.keys.sorted(),id:\.self) { r in Text(SteamStore.regions[r] ?? r).tag(r) }
                    }.pickerStyle(.menu).accessibilityIdentifier("wishlist.region")
                }.modifier(PlayLogCard(inset:PlayLogUI.small))
                if loading { ProgressView().frame(maxWidth:.infinity) }
                if !failure.isEmpty { Button(failure+" · 重试") { Task { await load() } } }
                if mode == "收藏" {
                    if visibleGames.filter({regionFilter.isEmpty || $0.region==regionFilter}).isEmpty && !loading { ContentUnavailableView(visibleGames.isEmpty ? "还没有收藏":"此地区暂无收藏",systemImage:"bookmark",description:Text(visibleGames.isEmpty ? "打开 Steam 游戏详情，收藏感兴趣的游戏。":"切换地区查看其他收藏。")) }
                    ForEach(visibleGames.filter { regionFilter.isEmpty || $0.region == regionFilter }) { row in
                        NavigationLink {
                            SteamDetail(seed:StoreItem(id:row.appid,name:row.name,image:row.image),entries:entries,base:base,key:key,shopRegion:row.region)
                        } label: {
                            HStack(spacing:12) {
                                GameCover(title:row.name,source:row.image,steam:row.appid,resolution:.thumbnail)
                                    .frame(width:116,height:55).clipShape(.rect(cornerRadius:PlayLogUI.coverRadius))
                                VStack(alignment:.leading,spacing:4) {
                                    Text(row.name).font(.subheadline.bold()).lineLimit(2)
                                    Text((SteamStore.regions[row.region] ?? row.region)+(row.failed != 0 ? " · 报价未更新" : "")).font(.caption).foregroundStyle(.secondary)
                                    if row.comingSoon == true { Text("即将发行 · "+releaseCountdown(row.release)).font(.caption).foregroundStyle(.secondary) }
                                    Text(row.price?.label ?? "价格未提供").font(.subheadline.bold()).foregroundStyle(.teal)
                                }
                                Spacer()
                                Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
                            }
                        }.buttonStyle(.plain)
                        Divider()
                    }
                } else {
                    if visibleAlerts.totalUnread > 0 { Button("全部地区标为已读") { Task { await markSeen() } }.font(.subheadline).disabled(loading || marking) }
                    if visibleAlerts.entries.filter({regionFilter.isEmpty || $0.region==regionFilter}).isEmpty && (visibleAlerts.releases ?? []).filter({regionFilter.isEmpty || $0.region==regionFilter}).isEmpty && !loading { ContentUnavailableView("此地区暂无追踪提醒",systemImage:"bell",description:Text("收藏的游戏发行或出现同币种降价时，将在此提醒。")) }
                    ForEach((visibleAlerts.releases ?? []).filter{regionFilter.isEmpty || $0.region==regionFilter}) { alert in
                        NavigationLink {
                            SteamDetail(seed:StoreItem(id:alert.appid,name:alert.name),entries:entries,base:base,key:key,shopRegion:alert.region)
                        } label: {
                            VStack(alignment:.leading,spacing:6) {
                                HStack { Text(alert.name).bold(); Spacer(); if !alert.seen { Circle().fill(.teal).frame(width:8,height:8) } }
                                Label("已发行",systemImage:"calendar.badge.checkmark").foregroundStyle(.teal)
                                Text((SteamStore.regions[alert.region] ?? alert.region)+" · "+Date(timeIntervalSince1970:Double(alert.stamp)).formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth:.infinity,alignment:.leading)
                        }.buttonStyle(.plain)
                        Divider()
                    }
                    ForEach(visibleAlerts.entries.filter{regionFilter.isEmpty || $0.region==regionFilter}) { alert in
                        NavigationLink {
                            SteamDetail(seed:StoreItem(id:alert.appid,name:alert.name),entries:entries,base:base,key:key,shopRegion:alert.region)
                        } label: {
                            VStack(alignment:.leading,spacing:6) {
                                HStack {
                                    Text(alert.name).bold()
                                    Spacer()
                                    if !alert.seen { Circle().fill(.teal).frame(width:8,height:8) }
                                }
                                Text(SteamStore.money(alert.old,alert.currency)+" → "+alert.label).foregroundStyle(.teal).font(.subheadline.bold())
                                Text((SteamStore.regions[alert.region] ?? alert.region)+" · "+Date(timeIntervalSince1970:Double(alert.stamp)).formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth:.infinity,alignment:.leading)
                        }.buttonStyle(.plain)
                        Divider()
                    }
                }
            }.padding()
        }.modifier(PlayLogPageChrome(title:"收藏与发行提醒"))
         .task(id:scope) { await load(refresh:true) }
         .refreshable { await load(refresh:true) }
    }
}
