import SwiftUI

extension LibrarySite {
    var ink:Color {
        switch self {
        case .steam:return Color(red:0.05,green:0.49,blue:0.83)
        case .epic:return Color(red:0.42,green:0.35,blue:0.86)
        case .gog:return Color(red:0.73,green:0.23,blue:0.83)
        case .psn:return Color(red:0.12,green:0.29,blue:0.88)
        case .xbox:return Color(red:0.05,green:0.56,blue:0.32)
        case .nintendo:return Color(red:0.92,green:0.16,blue:0.22)
        }
    }
    var assetName: String? {
        switch self {
        case .steam: return "brand-steam"
        case .epic: return "brand-epicgames"
        case .gog: return "brand-gogdotcom"
        case .nintendo: return "brand-nintendoswitch"
        case .psn,.xbox: return nil
        }
    }
}

struct PlatformMark: View {
    let site: LibrarySite
    let size: CGFloat
    var body: some View {
        Group {
            if let asset = site.assetName {
                Image(asset).renderingMode(.template).resizable().scaledToFit()
            } else {
                Image(systemName:site.symbol).resizable().scaledToFit()
            }
        }.frame(width:size,height:size).accessibilityHidden(true)
    }
}

/// Use the bundled brand resource when the platform is known. Manual/imported
/// platforms retain their original text and a neutral glyph.
struct PlatformCaption:View {
    let name:String
    var body:some View {
        HStack(spacing:5) {
            if let site=LibrarySite(rawValue:name) {PlatformMark(site:site,size:13)}
            else {Image(systemName:"gamecontroller").font(.caption2).accessibilityHidden(true)}
            Text(name).fixedSize(horizontal:false,vertical:true)
        }.font(.caption).foregroundStyle(.secondary)
    }
}

extension Candidate {
    func artworkSteamID(_ site:LibrarySite, source:String)->Int? {
        if site == .steam {return catalogueID(for:site)}
        return GameImages.steamID(source) ?? catalogueID(for:site)
    }
    func artwork(_ site:LibrarySite,_ shape:ArtShape = .wide,resolution:ArtworkResolution?=nil)->GameCover {
        GameCover(title:displayTitle,source:cover,steam:artworkSteamID(site,source:cover),shape:shape,resolution:resolution)
    }
    var timeLabel:String {
        guard let minutes,minutes>=0 else {return "未提供"}
        if minutes<60 {return "\(minutes) 分"}
        return (Double(minutes)/60).formatted(.number.precision(.fractionLength(0...1)))+" h"
    }
    var trophyLabel:String {
        guard earned != nil || total != nil else {return "—"}
        return (earned.map(String.init) ?? "—") + " / " + (total.map(String.init) ?? "—")
    }
}

struct AccountLibraryOverview {
    struct Bucket: Identifiable {
        let id: Int
        let label: String
        var count = 0
    }
    static func included(_ game: Candidate) -> Bool {
        game.productKind != "dlc" && game.productKind != "other"
    }
    enum TimeFilter: String, CaseIterable, Identifiable {
        case all = "全部", played = "已玩", unplayed = "零时长", unknown = "时长未知"
        var id: String { rawValue }
        func accepts(_ game: Candidate) -> Bool {
            switch self {
            case .all: return true
            case .played: return (game.minutes ?? 0) > 0
            case .unplayed: return game.minutes == 0
            case .unknown: return game.minutes == nil || (game.minutes ?? 0) < 0
            }
        }
    }
    static func validPair(_ game: Candidate) -> Bool {
        guard let earned=game.earned,let total=game.total else { return false }
        return earned >= 0 && total >= earned
    }
    enum AchievementFilter: String, CaseIterable, Identifiable {
        case all = "全部", perfect = "全成就", inProgress = "未完成", unknown = "进度未知"
        var id: String { rawValue }
        func accepts(_ game: Candidate) -> Bool {
            let completePair = AccountLibraryOverview.validPair(game)
            switch self {
            case .all: return game.earned != nil || game.total != nil
            case .perfect: return completePair && (game.total ?? 0) > 0 && game.earned == game.total
            case .inProgress:
                guard let earned = game.earned, let total = game.total else { return false }
                return total > 0 && earned >= 0 && earned < total
            case .unknown: return !completePair
            }
        }
    }
    let games: [Candidate]
    let buckets: [Bucket]
    let unknownTime: Int
    let knownEarned: Int?
    let earnedCoverage: Int
    let pairedCoverage: Int
    let pairedEarned: Int
    let pairedTotal: Int
    let perfect: Int
    var completion: Double? {
        pairedTotal > 0 ? Double(pairedEarned) / Double(pairedTotal) : nil
    }
    func achievements(_ filter: AchievementFilter = .all, query: String = "") -> [Candidate] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return games.filter {
            filter.accepts($0) && (term.isEmpty || $0.displayTitle.localizedCaseInsensitiveContains(term) || $0.title.localizedCaseInsensitiveContains(term))
        }.sorted {
            let a = $0.earned ?? -1, b = $1.earned ?? -1
            if a != b { return a > b }
            let name = $0.displayTitle.localizedStandardCompare($1.displayTitle)
            return name == .orderedSame ? $0.id < $1.id : name == .orderedAscending
        }
    }
    init(_ source: [Candidate]) {
        let games = source.filter(Self.included)
        self.games = games
        var bins = ["0h", "<1h", "1–3h", "3–10h", "10–30h", "30–100h", "100h+"].enumerated().map { Bucket(id: $0.offset, label: $0.element) }
        var missing = 0, earnedSum = 0, earnedCount = 0
        var pairCount = 0, pairEarned = 0, pairTotal = 0, perfectCount = 0
        for game in games {
            if let minutes = game.minutes, minutes >= 0 {
                let index: Int
                switch minutes {
                case 0: index = 0
                case 1..<60: index = 1
                case 60..<180: index = 2
                case 180..<600: index = 3
                case 600..<1800: index = 4
                case 1800..<6000: index = 5
                default: index = 6
                }
                bins[index].count += 1
            } else { missing += 1 }
            if let earned = game.earned, earned >= 0 {
                earnedSum += earned
                earnedCount += 1
                if let total = game.total, total >= earned {
                    pairCount += 1
                    pairEarned += earned
                    pairTotal += total
                    if total > 0 && total == earned { perfectCount += 1 }
                }
            }
        }
        buckets = bins
        unknownTime = missing
        knownEarned = earnedCount == 0 ? nil : earnedSum
        earnedCoverage = earnedCount
        pairedCoverage = pairCount
        pairedEarned = pairEarned
        pairedTotal = pairTotal
        perfect = perfectCount
    }
}

struct AccountTimeDistribution: View {
    let overview: AccountLibraryOverview
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.playlogAccent) private var accent
    private var maximum: Int { max(1, overview.buckets.map(\.count).max() ?? 0) }
    var body: some View {
        VStack(alignment: .leading, spacing: PlayLogUI.small) {
            PlayLogSectionHeading(title: "游戏时长分布")
            if overview.games.count == overview.unknownTime {
                Text("暂未取得平台游玩时长").foregroundStyle(.secondary)
            } else if type.isAccessibilitySize {
                ForEach(overview.buckets) { bucket in
                    LabeledContent(bucket.label, value: bucket.count.formatted())
                }
            } else {
                HStack(alignment: .bottom, spacing: PlayLogUI.tiny) {
                    ForEach(overview.buckets) { bucket in
                        VStack(spacing: PlayLogUI.tiny) {
                            Text(bucket.count.formatted()).font(.caption2.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65)
                            RoundedRectangle(cornerRadius: 4).fill(accent)
                                .frame(height: bucket.count == 0 ? 0 : max(2, 100 * CGFloat(bucket.count) / CGFloat(maximum)))
                            Text(bucket.label).font(.caption2).foregroundStyle(.secondary)
                                .lineLimit(2, reservesSpace: true).minimumScaleFactor(0.7)
                        }.frame(maxWidth: .infinity)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(bucket.label)，\(bucket.count) 款")
                    }
                }
            }
            Text("已知时长 \(overview.games.count - overview.unknownTime)/\(overview.games.count) · 未提供 \(overview.unknownTime) 款")
                .font(.caption).foregroundStyle(.secondary)
            Text("0h 仅表示来源明确提供零时长；未知不计入图表。")
                .font(.caption2).foregroundStyle(.secondary)
        }.modifier(PlayLogCard(inset: PlayLogUI.small))
    }
}

struct AccountAchievementSummary: View {
    let overview: AccountLibraryOverview
    let site: LibrarySite
    var body: some View {
        VStack(alignment: .leading, spacing: PlayLogUI.small) {
            PlayLogSectionHeading(title: site == .psn ? "我的奖杯" : "我的成就")
            PlayLogDetailMetrics(values: [
                (overview.knownEarned.map { $0.formatted() } ?? "—", "已知解锁"),
                (overview.completion.map { $0.formatted(.percent.precision(.fractionLength(1))) } ?? "—", "已知完成度"),
                (overview.pairedCoverage > 0 ? overview.perfect.formatted() : "—", "已知全成就")
            ])
            Text("解锁数覆盖 \(overview.earnedCoverage)/\(overview.games.count) 款 · 完成度覆盖 \(overview.pairedCoverage)/\(overview.games.count) 款")
                .font(.caption).foregroundStyle(.secondary)
            Text("完成度仅计算同时取得个人解锁数与总数的游戏。")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// Read-only platform counts; no invented individual achievement entries.
struct AccountAchievementList: View {
    let profile: BrowserProfile
    var local = false
    var update: ((Candidate) -> Bool)? = nil
    @State private var filter: AccountLibraryOverview.AchievementFilter = .all
    @State private var search = ""

    init(profile: BrowserProfile, local: Bool = false, update: ((Candidate) -> Bool)? = nil) {
        self.profile=profile;self.local=local;self.update=update
    }

    private func row(_ game: Candidate) -> some View {
        HStack(spacing: PlayLogUI.small) {
            game.artwork(profile.site, resolution: .thumbnail)
                .frame(width: 84, height: 48)
                .clipShape(.rect(cornerRadius: PlayLogUI.coverRadius))
            VStack(alignment: .leading, spacing: PlayLogUI.tiny) {
                Text(game.displayTitle).font(.subheadline.bold())
                Text(game.trophyLabel).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                if let earned = game.earned, let total = game.total, total > 0, earned >= 0, earned <= total {
                    ProgressView(value: Double(earned), total: Double(total))
                        .accessibilityLabel("个人成就完成度")
                }
            }
            Spacer(minLength: PlayLogUI.tiny)
            if AccountLibraryOverview.AchievementFilter.perfect.accepts(game) {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Color.green)
                    .accessibilityLabel("全成就")
            }
        }.padding(.vertical, PlayLogUI.tiny)
    }

    var body: some View {
        let overview = AccountLibraryOverview(profile.library)
        let items = overview.achievements(filter, query: search)
        return List {
            Section {
                AccountAchievementSummary(overview: overview, site: profile.site)
                    .modifier(PlayLogModuleRow())
                Picker("进度筛选", selection: $filter) {
                    ForEach(AccountLibraryOverview.AchievementFilter.allCases) { value in
                        Text(value.rawValue).tag(value)
                    }
                }
            }
            Section {
                if items.isEmpty {
                    Text("没有符合条件的游戏进度").foregroundStyle(.secondary)
                }
                ForEach(items) { game in
                    if let update {
                        NavigationLink {
                            PlayerGamePage(profile: profile, game: game, local: local, update: update)
                        } label: { row(game) }
                    } else {
                        row(game)
                    }
                }
            } header: {
                Text("游戏进度 · \(items.count) 款")
            } footer: {
                Text("本页仅显示账号实际提供的进度；逐项解锁、时间及图标需独立的个人成就来源。")
            }
        }.searchable(text: $search, prompt: "搜索游戏")
            .modifier(PlayLogListChrome())
            .modifier(PlayLogPageChrome(title: profile.site == .psn ? "游戏奖杯进度" : "游戏成就进度"))
    }
}

struct PlayerStats {
    let minutes:Int?,earned:Int?,perfect:Int,top:[Candidate]
    let count:Int,timeKnown:Int,achievementsKnown:Int,pairedCoverage:Int
    init(_ source:[Candidate],site:LibrarySite? = nil) {
        let games=source.filter(AccountLibraryOverview.included)
        let overview=AccountLibraryOverview(games)
        let times=games.compactMap(\.minutes).filter{$0 >= 0}
        count=games.count;timeKnown=times.count;achievementsKnown=overview.earnedCoverage
        minutes=times.isEmpty ? nil:times.reduce(0,+)
        earned=overview.knownEarned
        perfect=overview.perfect
        pairedCoverage=overview.pairedCoverage
        // Keep known platform metrics consistent with the account overview.
        // Keep unknown statistics unknown. Prefer usable artwork for the five
        // actual previews, even when another game has more recorded minutes.
        func hasArt(_ game:Candidate) -> Bool {
            !game.cover.isEmpty || (site == .steam && (Int(game.appId) ?? 0) > 0)
        }
        top = Array(games.sorted {
            let a = hasArt($0), b = hasArt($1)
            if a != b { return a }
            let x=$0.minutes ?? -1,y=$1.minutes ?? -1
            if x != y {return x > y}
            let name=$0.displayTitle.localizedStandardCompare($1.displayTitle)
            return name == .orderedSame ? $0.id < $1.id : name == .orderedAscending
        }.prefix(5))
    }
}
struct PlayerBanner:View {
    let profile:BrowserProfile
    let stats:PlayerStats
    @Environment(\.dynamicTypeSize) private var type
    var compact=false
    init(_ profile:BrowserProfile,compact:Bool=false) {
        self.profile=profile;self.compact=compact
        stats=PlayerStats(profile.library,site:profile.site)
    }
    private func stat(_ value:String,_ caption:String)->some View {
        VStack(alignment:.leading,spacing:4){
            Text(value).font(.title3.weight(.bold)).monospacedDigit().lineLimit(type.isAccessibilitySize ? nil:1).minimumScaleFactor(0.75)
            Text(caption).font(.caption2).opacity(0.77)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:16) {
            HStack(spacing:12) {
                AccountBadge(profile:profile).background(.white,in:.circle)
                VStack(alignment:.leading,spacing:4) {
                    Text(profile.bannerTitle).font(.headline).lineLimit(type.isAccessibilitySize ? nil:2)
                    if profile.bannerTitle != profile.alias {
                        Text(profile.alias).font(.caption.weight(.medium)).opacity(0.82).lineLimit(type.isAccessibilitySize ? nil:2)
                    }
                }
                Spacer(minLength:4)
                Text(profile.site.rawValue).font(.caption.bold()).padding(.horizontal,10).padding(.vertical,6)
                    .background(.white.opacity(0.17),in:Capsule())
                if compact { Image(systemName:"chevron.right").font(.caption.bold()) }
            }
            LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:10),count:type.isAccessibilitySize ? 1:3),alignment:.leading,spacing:12) {
                stat(profile.library.isEmpty && profile.lastRead == nil ? "—" : stats.count.formatted(),profile.site == .epic ? "游戏及待分类":"已读游戏")
                stat(stats.minutes.map{(Double($0)/60).formatted(.number.precision(.fractionLength(0...1)))} ?? "—",stats.timeKnown < stats.count ? "已知小时":"累计小时")
                stat(stats.earned.map{String($0)} ?? "—",profile.site == .psn ? "已知奖杯":"已知成就")
            }
            if stats.count>0 && (stats.timeKnown<stats.count || stats.achievementsKnown<stats.count) {
                Text("时长覆盖 \(stats.timeKnown)/\(stats.count) · 成就覆盖 \(stats.achievementsKnown)/\(stats.count)")
                    .font(.caption2).opacity(0.84).fixedSize(horizontal:false,vertical:true)
            }
            if !compact {
                if let date=profile.lastRead {
                    Text("最近成功读取 " + date.formatted(date:.abbreviated,time:.shortened)).font(.caption).opacity(0.84)
                }
                if profile.declaredRegion != nil {
                    Text("地区 " + profile.regionLabel).font(.caption).opacity(0.84)
                }
            }
            if compact && !stats.top.isEmpty {
                HStack(spacing:5) {
                    ForEach(stats.top) { game in
                        game.artwork(profile.site,resolution:.thumbnail).frame(maxWidth:110).frame(height:36).clipShape(.rect(cornerRadius:6))
                    }
                }
            } else if stats.top.isEmpty {
                Label("打开账号，读取游戏库",systemImage:"arrow.down.circle").font(.subheadline.weight(.semibold))
                    .frame(height:36)
            }
            HStack(spacing:6) {
                Circle().fill(profile.issue == nil ? (profile.lastRead==nil ? Color.gray:.mint):.orange).frame(width:7,height:7)
                Text(profile.status).fixedSize(horizontal:false,vertical:true)
                Spacer()
                if stats.pairedCoverage > 0 {Text("\(stats.perfect) 款全成就")}
            }.font(.caption2)
        }.padding(PlayLogUI.standard).foregroundStyle(.white)
         .background {
            ZStack {
                profile.site.ink
                if let game=stats.top.first, !game.cover.isEmpty || (profile.site == .steam && Int(game.appId) != nil) {
                    game.artwork(profile.site,.hero)
                } else {
                    PlatformMark(site:profile.site,size:130).opacity(0.18).offset(x:90)
                }
                LinearGradient(colors:[profile.site.ink.opacity(0.22),Color(red:0.035,green:0.06,blue:0.13).opacity(0.97)],startPoint:.topTrailing,endPoint:.bottom)
                LinearGradient(colors:[Color.black.opacity(0.72),.clear],startPoint:.leading,endPoint:.topTrailing)
            }
         }.clipShape(RoundedRectangle(cornerRadius:PlayLogUI.featureRadius,style:.continuous))
    }
}

struct AccountDeck:View {
    let profiles:[BrowserProfile]
    let open:(BrowserProfile)->Void
    @State private var selected:UUID?
    @State private var retryArt = Date.distantPast
    @Environment(\.accessibilityReduceMotion) private var reduced
    private var retryButton:some View {
        Button { retryArt = Date() } label: {
            Label("重试图片",systemImage:"arrow.clockwise").foregroundStyle(Color.accentColor)
        }.frame(minHeight:44)
    }
    var body:some View {
        let current=profiles.first(where:{$0.id==selected}) ?? profiles.first
        VStack(alignment:.leading,spacing:PlayLogUI.small) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:PlayLogUI.tight) {
                        ForEach(profiles) { p in
                            let active=p.id==current?.id
                            Button {withAnimation(reduced ? nil:.easeInOut(duration:0.22)){selected=p.id}} label:{
                                Label { Text(p.alias) } icon: { PlatformMark(site:p.site,size:15) }.font(.caption.bold()).fixedSize(horizontal:true,vertical:false).padding(.horizontal,PlayLogUI.small).frame(minHeight:PlayLogUI.touchTarget)
                                    .foregroundStyle(active ? Color.white:Color.primary)
                                    .background(active ? p.site.ink:Color.secondary.opacity(0.1),in:Capsule())
                            }.id(p.id).accessibilityAddTraits(active ? .isSelected:[])
                        }
                    }.scrollTargetLayout()
                }.contentMargins(.horizontal,PlayLogUI.tight,for:.scrollContent).scrollTargetBehavior(.viewAligned)
                 .onChange(of:selected) {_,value in if let value {proxy.scrollTo(value,anchor:.center)}}
            }
            if let current {
                Button { open(current) } label: {
                    PlayerBanner(current,compact:true).frame(maxWidth:.infinity).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("player."+current.site.rawValue)
                .simultaneousGesture(DragGesture(minimumDistance:36).onEnded { value in
                    guard abs(value.translation.width)>abs(value.translation.height),
                          let index=profiles.firstIndex(where:{$0.id==current.id}) else {return}
                    let next=index+(value.translation.width<0 ? 1 : -1)
                    if profiles.indices.contains(next) { selected=profiles[next].id }
                })
            }
            if let current, !current.library.isEmpty {
                let empty = current.library.filter { $0.cover.isEmpty && !(current.site == .steam && (Int($0.appId) ?? 0)>0) }.count
                ViewThatFits(in:.horizontal) {
                    HStack(spacing:12) {
                        Text(empty == 0 ? "点卡片查看游戏" : "\(empty) 款缺少封面").fixedSize(horizontal:true,vertical:false)
                        Spacer(minLength:4)
                        retryButton.fixedSize()
                    }
                    VStack(alignment:.leading,spacing:6) {
                        Text(empty == 0 ? "点卡片查看游戏" : "\(empty) 款缺少封面")
                        retryButton
                    }
                }.font(.caption).foregroundStyle(.secondary).padding(.horizontal,4)
            }
        }.buttonStyle(.plain).environment(\.artworkRetry,retryArt)
    }
}

/// Both the account preview and the complete library use the same identity,
/// filtering and deterministic ordering; DLC and other products stay separate.
enum AccountLibraryQuery {
    static func playRows(for game:Candidate,profile:BrowserProfile,source:[Session])->[Session] {
        let scoped=source.filter{$0.deleted != true && $0.platform==profile.site.rawValue && $0.account==profile.alias}
        let title=StoreSearch.catalogueTitleKey(game.title)
        let needsFallback = !title.isEmpty && scoped.contains {row in
            row.countsAsPlay && row.appId?.isEmpty != false && StoreSearch.catalogueTitleKey(row.title)==title
        }
        var unique=false
        if needsFallback {
            var ids=Set(profile.library.filter{StoreSearch.catalogueTitleKey($0.title)==title}.map{ $0.id })
            for row in scoped where StoreSearch.catalogueTitleKey(row.title)==title {
                if let id=row.appId,!id.isEmpty {ids.insert(id)}
            }
            unique = ids==[game.id]
        }
        return scoped.filter {row in
            guard row.countsAsPlay else {return false}
            if let id=row.appId,!id.isEmpty {return id==game.id}
            return unique && StoreSearch.catalogueTitleKey(row.title)==title
        }.sorted {$0.end==$1.end ? $0.id<$1.id:$0.end>$1.end}
    }
    static func filtered(_ source:[Candidate],search:String,time:AccountLibraryOverview.TimeFilter)->[Candidate] {
        let term=search.trimmingCharacters(in:.whitespacesAndNewlines)
        return source.filter {
            AccountLibraryOverview.included($0) && time.accepts($0) &&
            (term.isEmpty || $0.id.caseInsensitiveCompare(term) == .orderedSame || StoreSearch.score($0.title,query:term)>0 || StoreSearch.score($0.displayTitle,query:term)>0)
        }
    }
    static func ordered(_ games:[Candidate],by order:String)->[Candidate] {
        games.sorted {
            if order != "名称" {
                let a=order == "成就" ? ($0.earned ?? -1):($0.minutes ?? -1)
                let b=order == "成就" ? ($1.earned ?? -1):($1.minutes ?? -1)
                if a != b {return a>b}
            }
            let name=$0.displayTitle.localizedStandardCompare($1.displayTitle)
            return name == .orderedSame ? $0.id<$1.id:name == .orderedAscending
        }
    }
}

struct AccountLibraryToolbar: View {
    let count:Int
    let total:Int
    @Binding var search:String
    @Binding var timeFilter:AccountLibraryOverview.TimeFilter
    @Binding var ordering:String
    @Binding var grid:Bool
    @Environment(\.dynamicTypeSize) private var type
    private var filtering:Bool { !search.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || timeFilter != .all }
    private var showingGrid:Bool { grid && !type.isAccessibilitySize }

    var body:some View {
        VStack(spacing:PlayLogUI.small) {
            HStack {
                Text("我的游戏").font(.headline).accessibilityAddTraits(.isHeader)
                Text(filtering ? "\(count) / \(total)":"\(count)")
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer(minLength:PlayLogUI.tiny)
                Menu {
                    Picker("排序",selection:$ordering) {
                        ForEach(["时长","成就","名称"],id:\.self){Text($0).tag($0)}
                    }
                } label:{Label(ordering,systemImage:"arrow.up.arrow.down").font(.subheadline)}
                if !type.isAccessibilitySize {
                    Button {grid.toggle()} label:{
                        Image(systemName:showingGrid ? "list.bullet":"square.grid.2x2")
                            .frame(width:PlayLogUI.touchTarget,height:PlayLogUI.touchTarget)
                            .background(.quaternary,in:.rect(cornerRadius:PlayLogUI.compactRadius))
                    }.accessibilityLabel(showingGrid ? "切换列表":"切换封面墙")
                }
            }
            HStack(spacing:PlayLogUI.tight) {
                Image(systemName:"magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("搜索这个账号的游戏",text:$search).autocorrectionDisabled()
                    .accessibilityIdentifier("account.library.search")
                if !search.isEmpty {
                    Button {search=""} label:{Image(systemName:"xmark.circle.fill").frame(minWidth:PlayLogUI.touchTarget,minHeight:PlayLogUI.touchTarget)}
                        .accessibilityLabel("清除搜索")
                }
            }.padding(.horizontal,PlayLogUI.small).frame(minHeight:PlayLogUI.touchTarget)
                .background(.quaternary,in:.rect(cornerRadius:PlayLogUI.compactRadius))
            HStack {
                Menu {
                    Picker("游玩状态",selection:$timeFilter) {
                        ForEach(AccountLibraryOverview.TimeFilter.allCases){value in Text(value.rawValue).tag(value)}
                    }
                } label:{
                    Label(timeFilter == .all ? "全部时长":timeFilter.rawValue,systemImage:"line.3.horizontal.decrease.circle")
                        .font(.subheadline).frame(minHeight:PlayLogUI.touchTarget)
                }.accessibilityIdentifier("account.timeFilter")
                Spacer()
                if filtering {
                    Button("清除筛选"){search="";timeFilter = .all}.font(.caption)
                        .frame(minHeight:PlayLogUI.touchTarget)
                }
            }
        }.buttonStyle(.borderless)
    }
}

/// Browsing is a native pushed page; the account overview retains import and
/// batch editing controls. The shared grid preference and profile stay live.
struct AccountFullLibraryPage: View {
    @Binding var profile:BrowserProfile
    @Binding var grid:Bool
    let local:Bool
    let update:(Candidate)->Bool
    @State private var search=""
    @State private var ordering="时长"
    @State private var timeFilter:AccountLibraryOverview.TimeFilter = .all
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.horizontalSizeClass) private var widthClass

    var body:some View {
        let games=profile.library.filter(AccountLibraryOverview.included)
        let items=AccountLibraryQuery.ordered(AccountLibraryQuery.filtered(games,search:search,time:timeFilter),by:ordering)
        let showingGrid=grid && !type.isAccessibilitySize
        let columns=GameShelfDensity.columns(grid:showingGrid,portrait:true,regular:widthClass == .regular,accessibility:type.isAccessibilitySize)
        let longest=games.compactMap(\.minutes).max() ?? 0
        return ScrollView {
            VStack(alignment:.leading,spacing:PlayLogUI.standard) {
                AccountLibraryToolbar(count:items.count,total:games.count,search:$search,timeFilter:$timeFilter,ordering:$ordering,grid:$grid)
                if items.isEmpty {
                    ContentUnavailableView("没有匹配的游戏",systemImage:"magnifyingglass")
                } else {
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:PlayLogUI.tight),count:columns),spacing:showingGrid ? PlayLogUI.tight:PlayLogUI.standard) {
                        ForEach(items){game in
                            NavigationLink {
                                PlayerGamePage(profile:profile,game:game,local:local,update:update)
                            } label:{
                                AccountGameTile(game:game,site:profile.site,grid:showingGrid,maxMinutes:longest)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }.padding(PlayLogUI.pageMargin)
        }.modifier(PlayLogPageSurface()).modifier(PlayLogPageChrome(title:"全部游戏"))
            .accessibilityIdentifier("account.library.full")
    }
}

struct AccountGameTile:View {
    let game:Candidate
    let site:LibrarySite
    let grid:Bool
    let maxMinutes:Int
    var showAchievementBadge = true
    @Environment(\.playlogAccent) private var accent
    var body:some View {
        if grid {
            Color.clear.aspectRatio(0.72,contentMode:.fit).overlay {game.artwork(site,.poster)}
                .overlay(alignment:.bottomLeading) {
                    VStack(alignment:.leading,spacing:4) {
                        Text(game.displayTitle).lineLimit(2).font(.caption.bold())
                        Text(game.minutes == nil ? "时长未提供" : game.timeLabel).font(.caption2.monospacedDigit())
                        bar
                    }.foregroundStyle(.white).padding(8).padding(.top,24)
                        .frame(maxWidth:.infinity,alignment:.leading)
                        .background(LinearGradient(colors:[.clear,.black.opacity(0.94)],startPoint:.top,endPoint:.bottom))
                }.clipShape(.rect(cornerRadius:PlayLogUI.coverRadius))
                .overlay(alignment: .topTrailing) {
                    if showAchievementBadge && (game.earned != nil || game.total != nil) {
                        Text(game.trophyLabel).font(.caption2.bold().monospacedDigit())
                            .padding(5).foregroundStyle(.white)
                            .background(.black.opacity(0.72), in: .rect(cornerRadius: 6))
                            .padding(PlayLogUI.tiny)
                            .accessibilityLabel("个人成就 " + game.trophyLabel)
                    }
                }
        } else {
            HStack(spacing:PlayLogUI.small) {
                game.artwork(site,resolution:.thumbnail).frame(width:109,height:61).clipShape(.rect(cornerRadius:PlayLogUI.coverRadius))
                VStack(alignment:.leading,spacing:PlayLogUI.tight) {
                    Text(game.displayTitle).font(.subheadline.bold()).lineLimit(2)
                    HStack {
                        Text(game.timeLabel)
                        Spacer()
                        Label(game.trophyLabel,systemImage:"trophy.fill").frame(minWidth:60,alignment:.trailing)
                    }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    bar
                }
            }
        }
    }
    @ViewBuilder private var bar:some View {
        if let minutes=game.minutes,minutes>=0,maxMinutes>0,minutes<=maxMinutes {
            ProgressView(value:Double(minutes),total:Double(maxMinutes)).tint(accent)
                .accessibilityLabel("相对本账号最长游戏时长")
        }
    }
}

struct PlayerGamePage:View {
    let profile:BrowserProfile
    let game:Candidate
    let rows:[Session]
    let recordsAvailable:Bool
    let update:(Candidate)->Bool
    @Environment(\.playlogAccent) private var accent
    @State private var art:String
    @State private var picker=false
    init(profile:BrowserProfile,game:Candidate,local:Bool,update:@escaping (Candidate)->Bool) {
        self.profile=profile;self.game=game;self.update=update
        _art=State(initialValue:game.cover)
        let source=local ? (try? LocalJournal.read()):nil
        recordsAvailable=source != nil
        rows=AccountLibraryQuery.playRows(for:game,profile:profile,source:source ?? [])
    }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:PlayLogUI.standard) {
                GameCover(title:game.displayTitle,source:art,steam:game.artworkSteamID(profile.site,source:art),shape:.hero)
                    .aspectRatio(1.78,contentMode:.fit)
                    .modifier(PlayLogDetailArtwork(title:game.displayTitle,subtitle:profile.display+" · "+profile.alias))
                PlayLogDetailMetrics(values:[(game.timeLabel,"平台时长"),(recordsAvailable ? duration(rows):"—","本机记录"),(recordsAvailable ? "\(rows.count)":"—","游玩场次")])
                if game.earned != nil || game.total != nil {
                    VStack(alignment:.leading,spacing:PlayLogUI.tight) {
                        PlayLogSectionHeading(title:profile.site == .psn ? "奖杯进度":"成就进度")
                        Text(game.trophyLabel).font(.title2.bold()).monospacedDigit()
                        if let earned=game.earned,let total=game.total,total>0,earned>=0,earned<=total {
                            ProgressView(value:Double(earned),total:Double(total)).tint(accent)
                        }
                    }.modifier(PlayLogCard(inset:PlayLogUI.small))
                }
                if profile.site == .epic,let value=game.epicStoreURL,let url=Candidate.epicProductURL(value) {
                    Link(destination:url) {
                        HStack(spacing:10) {
                            PlatformMark(site:.epic,size:22)
                            Text("Epic 商店").font(.subheadline.bold())
                            Spacer()
                            Image(systemName:"arrow.up.right.square")
                        }.modifier(PlayLogCard(inset:PlayLogUI.small))
                    }.buttonStyle(.plain)
                }
                if let id=game.catalogueID(for:profile.site) {
                    NavigationLink {
                        SteamDetail(seed:StoreItem(id:id,name:game.displayTitle),entries:rows,catalogPlatform:profile.site.rawValue)
                    } label:{
                        HStack {
                            PlatformMark(site:.steam,size:22)
                            Text(profile.site == .steam ? "游戏资料、DLC 与评测":"Steam 公共资料、DLC 与评测").font(.subheadline.bold())
                            Spacer()
                            Image(systemName:"chevron.right").font(.caption)
                        }.modifier(PlayLogCard(inset:PlayLogUI.small))
                    }.buttonStyle(.plain)
                    NavigationLink {
                        SteamPublicAchievementsPage(appID:id)
                    } label:{
                        PlayLogDisclosureRow(title:"Steam 公共成就目录",symbol:"trophy")
                    }.buttonStyle(.plain)
                } else {
                    Button {picker=true} label:{Label("从 Steam 匹配封面",systemImage:"photo.badge.plus")}.buttonStyle(.bordered)
                    
                }
                Divider()
                PlayLogSectionHeading(title:"最近游玩")
                if !recordsAvailable { Text("本机场次未读取").foregroundStyle(.secondary) }
                else if rows.isEmpty { Text("这个账号还没有记录本机场次。").foregroundStyle(.secondary) }
                ForEach(rows.prefix(RecentPlayPreview.limit)) { row in
                    LabeledContent(row.date.formatted(date:.abbreviated,time:.shortened),value:duration([row]))
                }
                if rows.count>RecentPlayPreview.limit {
                    NavigationLink {
                        List(rows) {row in
                            LabeledContent(row.date.formatted(date:.abbreviated,time:.shortened),value:duration([row]))
                        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"全部游玩记录"))
                    } label:{PlayLogDisclosureRow(title:"全部游玩记录",symbol:"clock.arrow.circlepath",detail:"\(rows.count) 场")}.buttonStyle(.plain)
                }
            }.padding(PlayLogUI.pageMargin)
        }.modifier(PlayLogPageSurface()).modifier(PlayLogPageChrome(title:"游戏详情"))
         .sheet(isPresented:$picker) {
            CoverMatch(title:game.title) { address in
                var changed=game;changed.cover=address
                if update(changed) {art=address;picker=false}
            }
         }
    }

}
private struct CoverMatch:View {
    @Environment(\.dismiss) private var dismiss
    @State private var query:String
    let pick:(String)->Void
    @State private var items:[StoreItem]=[]
    @State private var message=""
    @State private var busy=false
    init(title:String,pick:@escaping (String)->Void) {_query=State(initialValue:title);self.pick=pick}
    var body:some View {
        NavigationStack {
            List {
                TextField("搜索游戏名",text:$query)
                Text("搜索会把上面的关键词发给 Steam。点选匹配的游戏图片，不发送账号资料。").font(.caption)
                Button("搜索封面") {
                    let term=query
                    busy=true;items=[];message=""
                    Task {
                        defer {busy=false}
                        do {
                            let results=try await SteamStore.browse(term)
                            guard term==query else {return}
                            items=results["搜索"] ?? []
                            if items.isEmpty {message="没有找到，请试试英文名。"}
                        } catch {message="商店暂不可用，请稍后重试。"}
                    }
                }.disabled(busy || query.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                if busy {ProgressView()}
                if !message.isEmpty {Text(message)}
                ForEach(items) { item in
                    Button {pick(item.header)} label:{
                        HStack {
                            GameCover(title:item.name,source:item.header,steam:item.id).frame(width:116,height:56).clipShape(.rect(cornerRadius:7))
                            Text(item.name)
                        }
                    }.buttonStyle(.plain)
                }
            }.navigationTitle("匹配封面").navigationBarTitleDisplayMode(.inline)
                .toolbar {Button("取消"){dismiss()}}
        }
    }
}

struct NewPlayerHero:View {
    var link=false
    var body:some View {
        HStack(spacing:6) {
            VStack(alignment:.leading,spacing:10) {
                Text("PLAYLOG    /    PLAYER").font(.caption2.bold()).tracking(1.4).foregroundStyle(.mint)
                Text(link ? "开启游戏档案":"添加首个账号").font(.title2.bold())
                Label(link ? "连接游戏平台":"多账号独立保存",systemImage:link ? "arrow.up.right.circle.fill":"iphone")
                    .font(.caption.bold()).padding(.vertical,6).padding(.horizontal,10)
                    .background(.white.opacity(0.13),in:Capsule())
            }.layoutPriority(1)
            Spacer(minLength:0)
            Color.clear.frame(maxWidth:122).frame(height:100).overlay {
                ZStack {
                    ForEach([120,164,208],id:\.self){width in
                        Circle().stroke(.white.opacity(0.17),lineWidth:1).frame(width:CGFloat(width))
                    }
                    Image(systemName:"gamecontroller.fill").resizable().scaledToFit()
                        .foregroundStyle(.white,.cyan).rotationEffect(.degrees(-22))
                        .shadow(color:.cyan.opacity(0.6),radius:12,y:8)
                    Image(systemName:"sparkle").foregroundStyle(.mint).offset(x:45,y:31)
                    Image(systemName:"sparkles").offset(x:-44,y:-42)
                }
            }
        }.foregroundStyle(.white).padding(20)
        .background(LinearGradient(colors:[Color(red:0.04,green:0.1,blue:0.21),Color(red:0.13,green:0.24,blue:0.50),.indigo],startPoint:.leading,endPoint:.bottomTrailing))
        .clipShape(.rect(cornerRadius:20))
    }
}
struct PlatformTile:View {
    let site:LibrarySite
    var remote=false
    private var subtitle:String {
        switch site {
        case .steam:return remote ? "授权读取":"登录游戏库"
        case .epic:return "读取购买记录"
        case .gog:return "公开库与时长"
        case .nintendo:return "手动录入与购买记录"
        case .psn:return "输入在线 ID"
        case .xbox:return "输入玩家代号"
        }
    }
    var body:some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                PlatformMark(site:site,size:22).frame(width:34,height:34)
                    .foregroundStyle(.white).background(site.ink.gradient,in:.rect(cornerRadius:10))
                Spacer()
                Image(systemName:"plus.circle.fill").font(.title3).foregroundStyle(site.ink.opacity(0.84))
            }
            Text(site == .nintendo ? "Nintendo Switch" : site.rawValue).font(.headline).minimumScaleFactor(0.8)
            Text(subtitle).font(.caption).foregroundStyle(.secondary)
        }.padding(13).frame(maxWidth:.infinity,alignment:.leading)
        .background(LinearGradient(colors:[site.ink.opacity(0.16),site.ink.opacity(0.035)],startPoint:.topLeading,endPoint:.bottomTrailing))
        .background(Color(uiColor:.secondarySystemGroupedBackground)).clipShape(.rect(cornerRadius:16))
        .contentShape(Rectangle())
    }
}

enum CoverSuggestion {
    static func single(_ title:String,among items:[StoreItem])->StoreItem? {
        let key=StoreSearch.normalize(title)
        guard !key.isEmpty else {return nil}
        let hits=items.filter{$0.id>0 && StoreSearch.normalize($0.name)==key}
        return hits.count==1 ? hits.first:nil
    }
    static func applying(_ art:[String:String],to items:[Candidate])->[Candidate] {
        items.map { game in
            guard game.cover.isEmpty,let path=art[game.id],GameImages.steamID(path) != nil else {return game}
            var result=game;result.cover=path;return result
        }
    }
}

// The list never sends account IDs, playtime or existing pictures. Search starts only on tap.
struct CoverBatch:View {
    let games:[Candidate]
    let save:([String:String])->Bool
    @Environment(\.dismiss) private var dismiss
    @State private var start=0
    @State private var found=[String:StoreItem]()
    @State private var selected=Set<String>()
    @State private var failed=Set<String>()
    @State private var checked=Set<String>()
    @State private var running=false
    @State private var error=false
    private var page:[Candidate] {Array(games.dropFirst(start).prefix(12))}
    private func move(_ n:Int) {
        start+=n;error=false
    }
    @MainActor private func lookup() async {
        guard running else {return}
        defer {running=false}
        for item in page where !checked.contains(item.id) {
            guard running,!Task.isCancelled else {return}
            do {
                let list=try await SteamStore.browse(item.title)
                guard running,!Task.isCancelled else {return}
                failed.remove(item.id)
                if let hit=CoverSuggestion.single(item.title,among:list["搜索"] ?? []) {
                    found[item.id]=hit
                    selected.insert(item.id)
                }
                checked.insert(item.id)
            } catch {
                guard !Task.isCancelled else {return}
                failed.insert(item.id)
                if failed.intersection(page.map(\.id)).count>=3 {return}
            }
            do {try await Task.sleep(for:.milliseconds(500))} catch {return}
        }
    }
    private func apply() {
        var art=[String:String]()
        for id in selected {
            if let hit=found[id] {
                art[id]=GameImages.steamID(hit.header)==hit.id ? hit.header :
                    GameImages.sources("",steam:hit.id,shape:.wide).first?.absoluteString
            }
        }
        if save(art) {dismiss()} else {error=true}
    }
    private func line(_ item:Candidate)->some View {
        Button {
            if !selected.insert(item.id).inserted {selected.remove(item.id)}
        } label:{
            HStack {
                if let pick=found[item.id] {
                    GameCover(title:pick.name,source:pick.header,steam:pick.id).frame(width:100,height:51).clipShape(.rect(cornerRadius:7))
                }
                VStack(alignment:.leading,spacing:4) {
                    Text(item.title).font(.subheadline.bold())
                    if let pick=found[item.id] {Text(pick.name).font(.caption).foregroundStyle(.secondary)}
                    else if failed.contains(item.id) {Text("网络错误，可重试").font(.caption).foregroundStyle(.orange)}
                    else if checked.contains(item.id) {Text("没有唯一同名结果").font(.caption).foregroundStyle(.secondary)}
                }
                Spacer()
                if found[item.id] != nil {
                    Image(systemName:selected.contains(item.id) ? "checkmark.circle.fill":"circle").foregroundStyle(Color.accentColor)
                }
            }.contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(found[item.id]==nil)
    }
    var body:some View {
        NavigationStack {
            List {
                Section {
                    Text("点击搜索才会把本页缺图游戏的名称逐一发送给 Steam。只推荐唯一同名的结果，请核对后再保存。").font(.footnote)
                    HStack {
                        Button("上一页"){move(-12)}.disabled(running || start==0)
                        Spacer()
                        Text("\(start+1)–\(start+page.count) / \(games.count)").font(.caption.monospacedDigit())
                        Spacer()
                        Button("下一页"){move(12)}.disabled(running || start+12>=games.count)
                    }.buttonStyle(.borderless)
                    if running {
                        HStack {ProgressView();Text("已核对 \(page.filter{checked.contains($0.id)}.count) 项");Spacer();Button("停止"){running=false}}
                    } else {
                        Button("搜索本页剩余封面"){running=true}
                            .disabled(page.allSatisfy{checked.contains($0.id)})
                    }
                    if error {Text("保存失败，请重新打开账号。").foregroundStyle(.red)}
                }
                ForEach(page) {item in line(item)}
            }.navigationTitle("批量补图").navigationBarTitleDisplayMode(.inline)
            .toolbar {Button("取消"){dismiss()}}
            .safeAreaInset(edge:.bottom) {
                VStack(spacing:6) {
                    Button("保存勾选的 \(selected.count) 张封面"){apply()}.buttonStyle(.borderedProminent).disabled(running || selected.isEmpty)
                    Text("只更新本账号预览，确认入库后同步到本机游戏库。").font(.caption2)
                }.padding(10).frame(maxWidth:.infinity).modifier(PlayLogActionSurface())
            }
            .task(id:running){await lookup()}
        }
    }
}
