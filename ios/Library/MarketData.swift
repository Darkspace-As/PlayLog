import SwiftUI
import Charts

struct MarketPoint: Codable, Identifiable {
    let stamp, players: Int
    var id: Int { stamp }
    var date: Date { Date(timeIntervalSince1970:Double(stamp)) }
}
struct MarketActivity: Codable {
    let appid: Int
    var players, checked: Int?
    var stale: Bool
    var peak24, peak7: Int?
    let history: [MarketPoint]
    var countLabel: String { players.map { $0.formatted() } ?? "—" }
    var freshness: String {
        guard let checked,players != nil else { return "暂无在线数据" }
        return (stale ? "上次成功 · " : "更新于 ")+Date(timeIntervalSince1970:Double(checked)).formatted(date:.abbreviated,time:.shortened)
    }
    static func direct(_ id:Int,_ count:Int) -> Self {
        MarketActivity(appid:id,players:count,checked:Int(Date.now.timeIntervalSince1970),stale:false,peak24:nil,peak7:nil,history:[])
    }
}
struct MarketFollowed: Codable, Identifiable {
    let appid: Int
    let name,image: String
    let players, checked: Int?
    let stale: Bool
    var id: Int { appid }
}
struct GameNews: Codable, Identifiable {
    let id,title: String
    let date: Int
    let source,url,excerpt: String
}
struct GameNewsPage: Codable { let entries: [GameNews]; let checked: Int? }

enum MarketService {
    private static func request<T: Decodable>(_ base:URL,_ key:String,_ path:String,archive:String?,proof:Archive.Proof?,appid:Int?=nil) async throws -> T {
        guard base.scheme == "https",!key.isEmpty else { throw SyncProblem.rejected }
        var url = base.appending(path:path)
        if let appid { url = url.appending(queryItems:[URLQueryItem(name:"id",value:String(appid))]) }
        var req = URLRequest(url:url,timeoutInterval:25)
        req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        try Archive.protectVerified(&req,archive,proof)
        let (body,response) = try await URLSession.shared.data(for:req)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
        return try JSONDecoder().decode(T.self,from:body)
    }
    static func activity(_ id:Int,base:URL?,key:String,archive:String?,proof:Archive.Proof?) async throws -> MarketActivity {
        if let base { return try await request(base,key,"store/activity",archive:archive,proof:proof,appid:id) }
        return .direct(id,try await SteamStore.players(id))
    }
    static func followed(base:URL,key:String,archive:String?,proof:Archive.Proof?) async throws -> [MarketFollowed] {
        try await request(base,key,"store/followed",archive:archive,proof:proof)
    }
    static func news(_ id:Int,base:URL?,key:String,archive:String?,proof:Archive.Proof?) async throws -> GameNewsPage {
        if let base { return try await request(base,key,"store/news",archive:archive,proof:proof,appid:id) }
        let raw = try await SteamStore.fetch("https://api.steampowered.com/ISteamNews/GetNewsForApp/v2/",[
            "appid":String(id),"count":"12","maxlength":"400"])
        guard let rows = (raw["appnews"] as? SteamStore.Object)?["newsitems"] as? [SteamStore.Object] else { throw SteamStore.Failure.invalid }
        let news = rows.prefix(12).compactMap { row -> GameNews? in
            guard let title = row["title"] as? String,!title.isEmpty,let stamp = row["date"] as? Int,stamp>0 else { return nil }
            let address = row["url"] as? String ?? ""
            let link = address.hasPrefix("https://") ? address : "https://store.steampowered.com/news/app/\(id)"
            return GameNews(id:String(describing:row["gid"] ?? "\(stamp)-\(title)"),title:String(SteamStore.plain(title).prefix(300)),date:stamp,
                            source:SteamStore.plain(row["feedlabel"] as? String ?? ""),url:link,
                            excerpt:String(SteamStore.plain(row["contents"] as? String ?? "").prefix(400)))
        }
        return GameNewsPage(entries:Array(news),checked:Int(Date.now.timeIntervalSince1970))
    }
}

struct MarketTrend: View {
    let activity: MarketActivity?
    let base: URL?
    @Environment(\.playlogAccent) private var accent
    private var points: [MarketPoint] { activity?.history ?? [] }
    // Keep discontinuities visible; no invented curve over missing days.
    private var segments: [[MarketPoint]] {
        var result = [[MarketPoint]]()
        for point in points.sorted(by:{$0.stamp<$1.stamp}) {
            if let last = result.last?.last,point.stamp-last.stamp<=7200 {
                result[result.count-1].append(point)
            } else { result.append([point]) }
        }
        return result
    }
    private func metric(_ value:Int?,_ title:String) -> some View {
        VStack(alignment:.leading,spacing:5) {
            Text(value.map{$0.formatted()} ?? "—").font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,alignment:.leading).padding(12).background(Color.secondary.opacity(0.08),in:.rect(cornerRadius:12))
    }
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Steam 在线人数").font(.headline)
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:8) {
                metric(activity?.players,"当前在线")
                metric(activity?.peak24,"24小时采样峰值")
                metric(activity?.peak7,"7天采样峰值")
                metric(activity?.history.count,"小时采样点")
            }
            Text(activity?.freshness ?? "正在读取").font(.caption).foregroundStyle(.secondary)
            if points.isEmpty {
                Text(base == nil ? "连接个人服务器后可持续记录在线趋势。" : "暂无有效历史采样，打开详情或收藏后开始记录。").font(.caption).foregroundStyle(.secondary)
            } else {
                Chart {
                    ForEach(Array(segments.enumerated()),id:\.offset) { offset,segment in
                        ForEach(segment) { point in
                            LineMark(x:.value("日期",point.date),y:.value("在线人数",point.players),series:.value("采样段",offset))
                                .foregroundStyle(accent)
                            PointMark(x:.value("日期",point.date),y:.value("在线人数",point.players)).foregroundStyle(accent).symbolSize(9)
                        }
                    }
                }.chartYScale(domain:0...max(1,points.map(\.players).max() ?? 1))
                 .chartYAxis { AxisMarks(position:.leading) }.frame(height:150)
                 .accessibilityLabel("最近七天已采样 Steam 在线人数")
                Text("每小时已观测最高值，仅统计 PlayLog 采集的数据；缺失时段不连线。").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

struct GameNewsView: View {
    @Environment(\.playlogArchive) private var archive
    @Environment(\.playlogProof) private var proof
    let id: Int
    let base: URL?
    let key: String
    @State private var page: GameNewsPage?
    @State private var busy = false
    @State private var error = false
    @MainActor private func load() async {
        guard !busy else { return }
        busy=true;error=false
        defer { busy=false }
        do { let result = try await MarketService.news(id,base:base,key:key,archive:archive,proof:proof);if !Task.isCancelled { page=result } }
        catch { if !Task.isCancelled { self.error=true } }
    }
    var body: some View {
        List {
            if let value=page?.checked {
                Text("读取于 "+Date(timeIntervalSince1970:Double(value)).formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)
            }
            if error { Button("公告暂时无法读取 · 重试") { Task { await load() } } }
            if busy { ProgressView() }
            ForEach(page?.entries ?? []) { entry in
                if let link=URL(string:entry.url),link.scheme=="https",link.host != nil {
                    Link(destination:link) {
                        VStack(alignment:.leading,spacing:6) {
                            Text(entry.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            Text(entry.source+" · "+Date(timeIntervalSince1970:Double(entry.date)).formatted(date:.abbreviated,time:.omitted)).font(.caption).foregroundStyle(.secondary)
                            if !entry.excerpt.isEmpty { Text(entry.excerpt).font(.caption).foregroundStyle(.secondary).lineLimit(3) }
                        }.padding(.vertical,5)
                    }
                }
            }
            if page?.entries.isEmpty == true { ContentUnavailableView("暂无公告",systemImage:"newspaper") }
        }.navigationTitle("游戏公告").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
         .task { await load() }.refreshable { await load() }
    }
}
