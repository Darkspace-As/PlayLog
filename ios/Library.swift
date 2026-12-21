import SwiftUI

private func hours(_ seconds: Int) -> String {
    if seconds > 0 && seconds < 360 { return "<0.1h" }
    return String(format:"%.1fh",Double(seconds)/3600)
}

private struct ShelfGame: Identifiable {
    let id: String
    let title: String
    let versions, sessions: [Session]
    let recent, total: Int
    var platformMinutes: Int? { versions.compactMap(\.minutes).max() }
    var preferredTime: String { platformMinutes.map { (versions.compactMap(\.minutes).count > 1 ? "平台最长 " : "平台 ")+hours($0*60) } ?? (sessions.isEmpty ? "已入库" : "记录 "+hours(total)) }
    let cover: URL?
    let platforms: String
    var last: Int { sessions.first?.end ?? 0 }
    var medals: [Session] {
        sessions.filter { !($0.achievement ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
    }
    init(_ identity: String,_ items: [Session],_ since: Int, title: String? = nil) {
        id = identity
        self.title = title ?? items.first(where:{ $0.kind == "library" })?.title ?? items.first?.title ?? ""
        versions = items.filter { $0.kind == "library" }
        let plays = items.filter { $0.kind != "library" }.sorted { $0.end > $1.end }
        sessions = plays
        recent = playedSeconds(plays,since:since)
        total = playedSeconds(plays)
        platforms = Set(items.map(\.platform)).sorted().joined(separator:" · ")
        cover = items.compactMap(\.cover).first { $0.hasPrefix("https://") }.flatMap { URL(string:$0) }
    }
}

private struct Artwork: View {
    let game: ShelfGame
    let portrait: Bool
    var body: some View {
        Rectangle().fill(.clear).aspectRatio(portrait ? 0.72 : 1.82,contentMode:.fit)
            .overlay {
                AsyncImage(url:game.cover) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    let hue = Double(game.id.utf8.reduce(0){ ($0*31+Int($1))%360 })/360
                    ZStack {
                        LinearGradient(colors:[Color(hue:hue,saturation:0.54,brightness:0.66),Color(red:0.06,green:0.1,blue:0.16)],startPoint:.topLeading,endPoint:.bottomTrailing)
                        Image(systemName:"mountain.2.fill").resizable().scaledToFit().foregroundStyle(.white.opacity(0.16))
                        Text(String(game.title.prefix(2))).font(.headline.bold()).foregroundStyle(.white)
                    }
                }
            }.clipped()
    }
}

struct GameShelf: View {
    let entries: [Session]
    let base: URL?
    let key: String
    let record: (Session) -> Void
    let open: (Session) -> Void
    @EnvironmentObject private var versionGroups: GameGroupsModel
    @State private var search = ""
    @State private var account = ""
    @State private var platform = "全部"
    @State private var order = "最近游玩"
    @AppStorage("shelfGrid") private var grid = false
    @Environment(\.dynamicTypeSize) private var type
    private var aliases: [String] {
        Set(entries.filter { platform == "全部" || $0.platform == platform }.compactMap(\.account).filter { !$0.isEmpty }).sorted()
    }
    private func sortedGames(_ alias: String) -> [ShelfGame] {
        let calendar = Calendar.current
        let since = calendar.date(byAdding:.day,value:-13,to:calendar.startOfDay(for:.now)) ?? .now
        let filtered = entries.filter {
            (platform == "全部" || $0.platform == platform) &&
            (alias.isEmpty || $0.account == alias)
        }
        let identity = GameIdentity(entries,links:versionGroups.snapshot.groups)
        let groups = identity.groups(filtered).filter { _,rows in
            search.isEmpty || identity.title(rows).localizedCaseInsensitiveContains(search) || rows.contains { $0.title.localizedCaseInsensitiveContains(search) }
        }
        return groups.map { ShelfGame($0.key,$0.value,Int(since.timeIntervalSince1970),title:identity.title($0.value)) }.sorted { a,b in
            if order == "近两周",a.recent != b.recent { return a.recent > b.recent }
            if order == "平台时长",a.platformMinutes != b.platformMinutes { return (a.platformMinutes ?? -1) > (b.platformMinutes ?? -1) }
            if order == "记录时长",a.total != b.total { return a.total > b.total }
            if order == "最近游玩",a.last != b.last { return a.last > b.last }
            return a.title == b.title ? a.id < b.id : a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
    }
    var body: some View {
        let options = aliases
        let games = sortedGames(options.contains(account) ? account : "")
        let plays = games.flatMap(\.sessions)
        let columns = grid ? (type.isAccessibilitySize ? 2 : 3) : 1
        ScrollView {
            VStack(spacing:16) {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:20) {
                        ForEach(["全部"]+Set(entries.map(\.platform)).sorted(),id:\.self) { name in
                            Button { platform = name; account = "" } label: {
                                Text(name).font(.subheadline.bold())
                                    .foregroundStyle(platform == name ? .white : .white.opacity(0.65))
                                    .padding(.bottom,9)
                                    .overlay(alignment:.bottom) {
                                        if platform == name { Capsule().fill(.mint).frame(height:3) }
                                    }
                            }
                        }
                    }
                }
                HStack {
                    VStack(alignment:.leading,spacing:5) {
                        Text(platform == "全部" ? "全部平台" : platform).font(.title2.bold())
                        Text(options.contains(account) ? account : "全部账号").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if !options.isEmpty {
                        Menu {
                            Picker("账号",selection:$account) {
                                Text("全部账号").tag("")
                                ForEach(options,id:\.self) { Text($0).tag($0) }
                            }
                        } label: { Label("切换账号",systemImage:"arrow.left.arrow.right").font(.caption) }
                    }
                }
                HStack {
                    metric(String(games.count),"游戏")
                    metric(hours(playedSeconds(plays)),"记录时长")
                    metric(String(plays.count),"游玩场次")
                }
            }.foregroundStyle(.white).padding(18)
             .background(LinearGradient(colors:[Color(red:0.08,green:0.14,blue:0.23),Color(red:0.1,green:0.28,blue:0.32)],startPoint:.leading,endPoint:.trailing))
            HStack {
                Text("我的游戏").font(.headline)
                Spacer()
                Menu {
                    Picker("排序",selection:$order) {
                        ForEach(["最近游玩","平台时长","记录时长","近两周","名称"],id:\.self) { Text($0).tag($0) }
                    }
                } label: { Label(order,systemImage:"arrow.up.arrow.down").font(.caption) }
                Button { grid.toggle() } label: {
                    Image(systemName:grid ? "list.bullet" : "square.grid.2x2").frame(width:44,height:44)
                }.accessibilityLabel(grid ? "切换列表" : "切换封面墙")
            }.padding(.horizontal,16)
            if games.isEmpty {
                ContentUnavailableView("暂无匹配游戏",systemImage:"gamecontroller",description:Text("试试切换平台，或在「我的」登录游戏账号。"))
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:columns),spacing:12) {
                ForEach(games) { game in
                    NavigationLink {
                        GameProfile(game:game,base:base,key:key,record:record,open:open)
                    } label: {
                        if grid {
                            VStack(alignment:.leading,spacing:5) {
                                Artwork(game:game,portrait:true)
                                    .overlay(alignment:.bottomLeading) {
                                        Text(game.preferredTime)
                                            .font(.caption.bold()).foregroundStyle(.white).padding(7)
                                            .frame(maxWidth:.infinity,alignment:.leading)
                                            .background(LinearGradient(colors:[.clear,.black.opacity(0.8)],startPoint:.top,endPoint:.bottom))
                                    }.clipShape(RoundedRectangle(cornerRadius:8))
                                Text(game.title).font(.caption.bold()).lineLimit(1)
                            }
                        } else {
                            HStack(spacing:12) {
                                Artwork(game:game,portrait:false).frame(width:110).clipShape(RoundedRectangle(cornerRadius:7))
                                VStack(alignment:.leading,spacing:5) {
                                    Text(game.title).font(.subheadline.bold()).lineLimit(2)
                                    Text(game.platforms).font(.caption2).foregroundStyle(.secondary)
                                    HStack {
                                        Text(game.preferredTime).bold()
                                        Spacer()
                                        if !game.sessions.isEmpty { Text(game.platformMinutes != nil ? "记录 "+hours(game.total) : "两周 "+hours(game.recent)).foregroundStyle(.secondary) }
                                    }.font(.caption).monospacedDigit()
                                }
                            }
                        }
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal,16).padding(.bottom)
        }.navigationTitle("游戏库").navigationBarTitleDisplayMode(.inline)
         .searchable(text:$search,prompt:"搜索游戏")
         .toolbar { NavigationLink { VersionGroupsView(entries:entries) } label: { Label("版本管理",systemImage:"square.stack") } }
    }
}

private func metric(_ number:String,_ label:String) -> some View {
    VStack(spacing:4) {
        Text(number).font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        Text(label).font(.caption).foregroundStyle(.secondary)
    }.frame(maxWidth:.infinity)
}

private struct GameProfile: View {
    let game: ShelfGame
    let base: URL?
    let key: String
    let record: (Session) -> Void
    let open: (Session) -> Void
    @State private var tab = "概览"
    var body: some View {
        ScrollView {
            Artwork(game:game,portrait:false)
                .overlay(alignment:.bottomLeading) {
                    VStack(alignment:.leading) {
                        Text(game.title).font(.title2.bold())
                        Text(game.platforms).font(.caption)
                    }.foregroundStyle(.white).padding().frame(maxWidth:.infinity,alignment:.leading)
                     .background(LinearGradient(colors:[.clear,.black.opacity(0.9)],startPoint:.top,endPoint:.bottom))
                }
            HStack {
                metric(hours(game.total),"记录时长")
                if let minutes = game.platformMinutes { metric(hours(minutes*60),"平台最长") }
                metric(hours(game.recent),"近两周")
                metric(String(game.sessions.count),"场次")
            }.padding(.vertical)
            VStack(alignment:.leading,spacing:16) {
                Picker("分类",selection:$tab) {
                    ForEach(["概览","成就","足迹"],id:\.self) { Text($0).tag($0) }
                }.pickerStyle(.segmented)
                if tab == "概览" {
                    if let version = game.versions.first(where:{ $0.platform == "Steam" && $0.appId != nil }), let id = Int(version.appId ?? ""),id > 0 {
                        NavigationLink { SteamDetail(seed:StoreItem(id:id,name:game.title),entries:game.versions+game.sessions,base:base,key:key) } label: { Label("Steam 商店与玩家评测",systemImage:"text.bubble") }
                    }
                    if let row = game.sessions.first {
                        LabeledContent("上次游玩",value:Date(timeIntervalSince1970:Double(row.end)).formatted())
                        WeeklySummary(rows:game.sessions,message:"近七天").padding(.horizontal)
                            .background(Color(red:0.09,green:0.17,blue:0.25),in:.rect(cornerRadius:12))
                    }
                    if !game.versions.isEmpty {
                        Text("平台累计").font(.headline)
                        ForEach(game.versions) { row in
                            LabeledContent(row.platform+" · "+(row.account ?? ""),value:row.minutes.map{hours($0*60)} ?? "未提供")
                        }
                    }
                } else {
                    let steam = game.versions.filter { row in
                        row.platform == "Steam" && (row.account ?? "").range(of:"^[0-9]{17}$",options:.regularExpression) != nil && UInt32(row.appId ?? "") != nil
                    }
                    if tab == "成就",let base,!steam.isEmpty {
                        SteamAchievements(base:base,key:key,versions:steam)
                        if !game.medals.isEmpty { Text("手动记录的成就").font(.headline) }
                    }
                    let items = tab == "成就" ? game.medals : game.sessions
                    if items.isEmpty && !(tab == "成就" && base != nil && !steam.isEmpty) { Text(tab == "成就" ? "尚未记录成就" : "还没有游玩记录").foregroundStyle(.secondary) }
                    ForEach(items) { row in
                        Button { open(row) } label: {
                            HStack {
                                Image(systemName:tab == "成就" ? "trophy.fill" : "clock").foregroundStyle(tab == "成就" ? Color.orange : Color.teal)
                                VStack(alignment:.leading) {
                                    Text(tab == "成就" ? row.achievement ?? "" : duration([row])).bold()
                                    Text(row.platform+" · "+row.date.formatted()).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName:"chevron.right").foregroundStyle(.secondary)
                            }
                        }.buttonStyle(.plain)
                        Divider()
                    }
                }
            }.padding(.horizontal)
        }.navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
         .toolbar {
            ToolbarItem(placement:.primaryAction) {
                if game.versions.count > 1 {
                    Menu("记录游玩") {
                        ForEach(game.versions) { row in Button(row.platform+" · "+(row.account ?? "")) { record(row) } }
                    }
                } else if let row = game.versions.first ?? game.sessions.first {
                    Button("记录游玩") { record(row) }
                }
            }
         }
    }
}
