import SwiftUI

private func hours(_ seconds: Int) -> String {
    if seconds > 0 && seconds < 360 { return "<0.1h" }
    return String(format:"%.1fh",Double(seconds)/3600)
}

struct SteamGameActivity: Decodable, Equatable {
    let appId: String
    let minutes, recentMinutes, lastPlayed: Int?
}
struct SteamAccountActivity: Decodable, Equatable {
    let uid: String
    let synced, failed, automatic: Int
    let entries: [SteamGameActivity]
}
struct SteamObservation {
    let game: SteamGameActivity
    let synced, failed, automatic: Int
}
struct ActivityScope: Hashable {
    let base: URL?
    let key: String
    let archive: String?
}

enum SteamActivityService {
    static func read(base: URL,key: String,archive: String?,proof: Archive.Proof?,appId: Int? = nil) async throws -> [SteamAccountActivity] {
        var url = base.appending(path:"steam/activity")
        if let appId { url = url.appending(queryItems:[URLQueryItem(name:"appId",value:String(appId))]) }
        var request = URLRequest(url:url,timeoutInterval:20)
        request.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        try Archive.protectVerified(&request,archive,proof)
        let (data,response) = try await URLSession.shared.data(for:request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SyncProblem.rejected }
        return try validated(JSONDecoder().decode([SteamAccountActivity].self,from:data))
    }
    static func validated(_ accounts:[SteamAccountActivity]) throws -> [SteamAccountActivity] {
        guard Set(accounts.map(\.uid)).count==accounts.count else{throw SyncProblem.rejected}
        for account in accounts {
            guard account.uid.range(of:"^[0-9]{17}$",options:.regularExpression) != nil,
                  Set(account.entries.map(\.appId)).count==account.entries.count else{throw SyncProblem.rejected}
            for game in account.entries {
                guard let id=UInt32(game.appId),id>0,
                      (0...100_000_000).contains(game.minutes ?? 0),
                      (0...100_000_000).contains(game.recentMinutes ?? 0),
                      (game.lastPlayed ?? 0)>=0 else{throw SyncProblem.rejected}
            }
        }
        return accounts
    }
    static func index(_ accounts:[SteamAccountActivity]) -> [String:[String:SteamObservation]] {
        var result = [String:[String:SteamObservation]]()
        for account in accounts {
            for game in account.entries {
                result[account.uid,default:[:]][game.appId] = SteamObservation(game:game,synced:account.synced,failed:account.failed,automatic:account.automatic)
            }
        }
        return result
    }
}

struct ShelfGame: Identifiable {
    let id: String
    let title: String
    let versions, sessions: [Session]
    let recent, total: Int
    let activity: [String:SteamObservation]
    let platformRecent:Int?,platformLast:Int?
    let knownPlatformMinutes:[Int]
    let platformMinutes:Int?
    var preferredTime: String { platformMinutes.map { (knownPlatformMinutes.count > 1 ? "平台最长 " : "平台 ")+hours($0*60) } ?? (sessions.isEmpty ? "已入库" : "记录 "+hours(total)) }
    let cover: URL?
    let platforms: String
    var last: Int { max(sessions.first?.end ?? 0,platformLast ?? 0) }
    var medals: [Session] {
        sessions.filter { !($0.achievement ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty }
    }
    init(_ identity: String,_ items: [Session],_ since: Int, title: String? = nil, activity: [String:SteamObservation] = [:]) {
        id = identity
        self.title = title ?? items.first(where:{ $0.kind == "library" })?.title ?? items.first?.title ?? ""
        versions = items.filter { $0.kind == "library" }
        self.activity = activity
        platformRecent=activity.values.compactMap{$0.game.recentMinutes}.max()
        platformLast=activity.values.compactMap{$0.game.lastPlayed}.max()
        let known=items.filter{$0.kind=="library"}.compactMap{row -> Int? in
            if let observation=activity[row.id] {return observation.game.minutes}
            return row.minutes
        }
        knownPlatformMinutes=known;platformMinutes=known.max()
        let plays = items.filter { $0.kind != "library" }.sorted { $0.end > $1.end }
        sessions = plays
        recent = playedSeconds(plays,since:since)
        total = playedSeconds(plays)
        platforms = Set(items.map(\.platform)).sorted().joined(separator:" · ")
        cover = (versions+plays).compactMap(\.cover).first { $0.hasPrefix("https://") }.flatMap { URL(string:$0) }
    }
}

private struct Artwork: View {
    let game: ShelfGame
    let portrait: Bool
    var fallback: URL? = nil
    var hero=false
    var body:some View {
        let first=(game.versions+game.sessions).first{$0.platform=="Steam" && Int($0.appId ?? "") != nil}
        GameCover(title:game.title,source:game.cover?.absoluteString ?? "",steam:Int(first?.appId ?? ""),
                  shape:hero ? .hero : (portrait ? .poster:.wide),extra:fallback)
            .aspectRatio(portrait ? 0.72 : 1.82,contentMode:.fit)
    }
}

// Snapshot every input to grouping, statistics and sorting together. A toolbar
// presentation or cover load must not rebuild the entire library on the UI thread.
struct ShelfQuery:Equatable {
    let entries:[Session]
    let groups:[GameGroup]
    let profiles:[PersonalProfile]
    let observations:[SteamAccountActivity]
    let platform,account,order,search,progressFilter,collectionFilter:String
    let day:Date
    var catalogue=CatalogueVersionIndex([])

    private func displayTitle(_ key:String,_ rows:[Session],identity:GameIdentity)->String {
        // Preserve the user's custom version group title and never apply a
        // translated name across an unmatched product or account.
        if !key.hasPrefix("group:") {
            let names=Set(rows.compactMap{catalogue.displayTitle($0)})
            if names.count==1,let name=names.first {return name}
        }
        return identity.title(rows)
    }
    func result()->ShelfResult {
        let choices=Set(entries.compactMap{row -> [String]? in
            guard row.deleted != true,(platform=="全部" || row.platform==platform),let alias=row.account,!alias.isEmpty else{return nil}
            return [row.platform,alias]
        }).sorted{ lhs,rhs in lhs[0]==rhs[0] ? lhs[1]<rhs[1]:lhs[0]<rhs[0] }
        let options=Set(choices.map{$0[1]}).sorted()
        // The all-platform selector must never treat an alias as a globally
        // unique account. Account selection from that view sets its platform.
        let selected=platform=="全部" ? "" : (options.contains(account) ? account:"")
        let games=sortedGames(selected)
        let plays=games.flatMap(\.sessions).filter(\.countsAsPlay)
        return ShelfResult(source:self,aliases:options,accountChoices:choices,games:games,seconds:playedSeconds(plays),count:plays.count)
    }
    func sortedGames(_ alias: String) -> [ShelfGame] {
        let calendar = Calendar.current
        let since = calendar.date(byAdding:.day,value:-13,to:day) ?? .now
        let term = search.trimmingCharacters(in:.whitespacesAndNewlines)
        let filtered = entries.filter {
            $0.deleted != true && (platform == "全部" || $0.platform == platform) &&
            (alias.isEmpty || $0.account == alias)
        }
        let identity = GameIdentity(entries,links:groups)
        let personalIndex=Dictionary(profiles.map{($0.identity,$0)},uniquingKeysWith:{first,_ in first})
        let grouped = identity.groups(filtered).filter { group,rows in
            if Task.isCancelled {return false}
            let matchedProfiles = Set(rows.map{PersonalIdentity($0)}).map{personalIndex[$0] ?? PersonalProfile(identity:$0)}
            let match = matchedProfiles.contains { p in
                (progressFilter.isEmpty || (progressFilter=="收藏" ? p.favorite : p.status==progressFilter)) &&
                (collectionFilter.isEmpty || p.collections.contains(collectionFilter))
            }
            return match && (term.isEmpty || displayTitle(group,rows,identity:identity).localizedCaseInsensitiveContains(term) ||
                identity.title(rows).localizedCaseInsensitiveContains(term) || rows.contains {
                    ($0.title+" "+$0.platform).localizedCaseInsensitiveContains(term) ||
                    ($0.appId ?? "").caseInsensitiveCompare(term) == .orderedSame
                })

        }
        let index = SteamActivityService.index(observations)
        return grouped.map { pair in
            var activity = [String:SteamObservation]()
            for row in pair.value where row.kind == "library" && row.platform == "Steam" {
                if let uid = row.account,let appId = row.appId,let value = index[uid]?[appId] { activity[row.id] = value }
            }
            return ShelfGame(pair.key,pair.value,Int(since.timeIntervalSince1970),title:displayTitle(pair.key,pair.value,identity:identity),activity:activity)
        }.sorted { a,b in
            if order == "记录近两周",a.recent != b.recent { return a.recent > b.recent }
            if order == "平台近两周",a.platformRecent != b.platformRecent { return (a.platformRecent ?? -1) > (b.platformRecent ?? -1) }
            if order == "平台时长",a.platformMinutes != b.platformMinutes { return (a.platformMinutes ?? -1) > (b.platformMinutes ?? -1) }
            if order == "记录时长",a.total != b.total { return a.total > b.total }
            if order == "最近活动",a.last != b.last { return a.last > b.last }
            let comparison=a.title.localizedStandardCompare(b.title)
            return comparison == .orderedSame ? a.id<b.id : comparison == .orderedAscending
        }
    }
}

struct ShelfResult {
    let source:ShelfQuery
    let aliases:[String]
    let accountChoices:[[String]]
    let games:[ShelfGame]
    let seconds,count:Int
}

/// Explicit portrait cover walls use three columns on phones; cinematic
/// wide artwork and larger accessibility text retain readable layouts.
enum GameShelfDensity {
    static func columns(grid: Bool, portrait: Bool, regular: Bool, accessibility: Bool) -> Int {
        guard grid, !accessibility else { return 1 }
        if regular { return portrait ? 4 : 3 }
        return portrait ? 3 : 2
    }
}

struct GameShelf: View {
    @Environment(\.scenePhase) private var scene
    @State private var nextActivity:ContinuousClock.Instant?
    @Environment(\.playlogLayout) private var layout
    @Environment(\.playlogPalette) private var palette
    @Environment(\.playlogArchive) private var archive
    @Environment(\.playlogProof) private var proof
    let entries: [Session]
    let base: URL?
    let key: String
    let record: (Session) -> Void
    let open: (Session) -> Void
    @EnvironmentObject private var versionGroups: GameGroupsModel
    @EnvironmentObject private var personal: PlayerJournalModel
    @Environment(\.playlogAccent) private var accent
    @State private var progressFilter = ""
    @State private var collectionFilter = ""
    @State private var search = ""
    @State private var account = ""
    @State private var platform = "全部"
    @State private var order = "最近活动"
    @State private var observations = [SteamAccountActivity]()
    @State private var observationScope: ActivityScope?
    @State private var observationError = false
    @State private var observationRequest = UUID()
    private var scope: ActivityScope { ActivityScope(base:base,key:key,archive:archive) }
    @State private var snapshot:ShelfResult?
    @State private var catalogue=CatalogueVersionIndex([])
    @State private var catalogueScope:ActivityScope?
    @State private var catalogueRequest=UUID()
    @MainActor private func refreshCatalogue() async {
        let target=scope,generation=UUID()
        catalogueRequest=generation
        if catalogueScope != target {catalogue=CatalogueVersionIndex([]);catalogueScope=nil}
        let candidateScope:String?=base==nil ? "local":archive
        guard let ledgerScope=candidateScope else{return}
        let result=await Task.detached(priority:.userInitiated) {
            (try? AccountLedger(scope:ledgerScope).read().accounts).map{CatalogueVersionIndex($0)}
        }.value
        guard !Task.isCancelled,scope==target,catalogueRequest==generation else {return}
        // A failed ledger read must not erase a good same-archive display index.
        if let result {catalogue=result;catalogueScope=target}
    }
    @State private var retryArt=Date.distantPast

    @MainActor private func refreshActivity(_ target: ActivityScope) async {
        guard scope==target,!Task.isCancelled else {return}
        if observationScope != target {
            observations = []; observationError = false; observationScope = target
        }
        guard let base = target.base else { return }
        let generation = UUID()
        observationRequest = generation
        do {
            let values = try await SteamActivityService.read(base:base,key:target.key,archive:target.archive,proof:proof)
            guard !Task.isCancelled,scope==target,observationScope == target,observationRequest == generation else { return }
            observations = values
            observationError = false
        } catch {
            if !Task.isCancelled,scope==target,observationScope == target,observationRequest == generation { observationError = true }
        }
    }
    @AppStorage("shelfPresentation") private var presentation = "automatic"
    private var effectivePresentation:String {
        ShelfPresentationPreference.resolved(presentation,legacyGrid:UserDefaults.standard.object(forKey:"shelfGrid") as? Bool)
    }
    private var grid:Bool {
        if type.isAccessibilitySize {return false}
        if effectivePresentation == "grid" {return true}
        if effectivePresentation == "list" || effectivePresentation == "tree" {return false}
        return layout.defaultGrid
    }
    private var presentationTitle:String {
        switch effectivePresentation {
        case "list": return "列表"
        case "grid": return "封面墙"
        case "tree": return "平台树"
        default: return "自动"
        }
    }
    private func presentationAction(_ value:String,_ title:String,_ icon:String) -> some View {
        Button {
            presentation=ShelfPresentationPreference.choose(value)
        } label: {
            Label(title,systemImage:effectivePresentation == value ? "checkmark" : icon)
        }
        .accessibilityIdentifier("library.presentation."+value)
    }
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.horizontalSizeClass) private var widthClass
    private func metadataCover(_ game:ShelfGame) -> URL? {
        for row in game.versions+game.sessions {if let cover=personal.metadata[PersonalIdentity(row)]?.cover,!cover.isEmpty,let url=URL(string:cover) {return url}}
        return nil
    }
    private func gameLink(_ game:ShelfGame)->some View {
            PlayLogRootLink {
                GameProfile(game:game,base:base,key:key,record:record,open:open,allEntries:entries)
            } label: {
                if grid {
                    VStack(alignment:.leading,spacing:5) {
                        Artwork(game:game,portrait:layout != .cinema,fallback:metadataCover(game))
                            .overlay(alignment:.bottomLeading) {
                                Text(game.preferredTime)
                                    .font(.caption.bold()).foregroundStyle(.white).padding(7)
                                    .frame(maxWidth:.infinity,alignment:.leading)
                                    .background(LinearGradient(colors:[.clear,.black.opacity(0.8)],startPoint:.top,endPoint:.bottom))
                            }.clipShape(RoundedRectangle(cornerRadius:layout.radius/2))
                        Text(game.title).font(.subheadline.weight(.semibold)).lineLimit(2,reservesSpace:true)
                        PlatformCaption(name:game.platforms).lineLimit(2,reservesSpace:true)
                    }.padding(PlayLogUI.tiny).frame(maxWidth:.infinity,alignment:.leading)
                } else {
                    HStack(spacing:layout.gap) {
                        Artwork(game:game,portrait:false,fallback:metadataCover(game)).frame(width:layout == .focus ? 70 : layout == .stream ? 86 : 110).clipShape(RoundedRectangle(cornerRadius:layout.radius/2))
                        VStack(alignment:.leading,spacing:5) {
                            Text(game.title).font(.subheadline.bold()).lineLimit(2)
                            PlatformCaption(name:game.platforms)
                            HStack {
                                Text(game.preferredTime).bold()
                                Spacer()
                                if !game.sessions.isEmpty { Text(game.platformMinutes != nil ? "记录 "+hours(game.total) : "记录两周 "+hours(game.recent)).foregroundStyle(.secondary) }
                            }.font(.caption).monospacedDigit()
                            if let recent = game.platformRecent {
                                Text((game.activity.values.compactMap{ $0.game.recentMinutes }.count > 1 ? "Steam 近两周最长 " : "Steam 近两周 ")+hours(recent*60)).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }.padding(10).frame(maxWidth:.infinity,alignment:.leading)
                     .background(Color(uiColor:.secondarySystemGroupedBackground),in:.rect(cornerRadius:layout.radius))
                }
            }.buttonStyle(.plain)
    }
    var body: some View {
        let input=ShelfQuery(entries:entries,groups:versionGroups.snapshot.groups,profiles:personal.profiles,
                             observations:observationScope==scope ? observations : [],platform:platform,
                             account:account,order:order,search:search,progressFilter:progressFilter,
                             collectionFilter:collectionFilter,day:Calendar.current.startOfDay(for:.now),
                             catalogue:catalogueScope==scope ? catalogue:CatalogueVersionIndex([]))
        let ready=snapshot?.source==input ? snapshot : nil
        let availableAccounts = snapshot?.source.platform==platform && snapshot?.source.entries==entries ? snapshot?.accountChoices ?? [] : []
        let games=ready?.games ?? []
        let columns = GameShelfDensity.columns(grid:grid,portrait:layout != .cinema,regular:widthClass == .regular,accessibility:type.isAccessibilitySize)
        ScrollView {
            VStack(spacing:layout.gap) {
                ScrollView(.horizontal,showsIndicators:false) {
                    HStack(spacing:20) {
                        ForEach(["全部"]+Set(entries.filter{$0.deleted != true}.map(\.platform)+(platform=="全部" ? []:[platform])).subtracting(["全部"]).sorted(),id:\.self) { name in
                            Button { platform = name; account = "" } label: {
                                HStack(spacing:6) {
                                    if let site=LibrarySite(rawValue:name) {PlatformMark(site:site,size:15)}
                                    Text(name).font(.subheadline.bold())
                                }.foregroundStyle(platform == name ? layout.heroInk : layout.heroSecondary)
                                    .padding(.bottom,9)
                                    .overlay(alignment:.bottom) {
                                        if platform == name { Capsule().fill(accent).frame(height:3) }
                                    }
                            }
                        }
                    }
                }
                HStack {
                    VStack(alignment:.leading,spacing:5) {
                        Text(platform == "全部" ? "全部平台" : platform).font(.title2.bold())
                        Text(availableAccounts.contains([platform,account]) ? account : "全部账号").font(.caption).foregroundStyle(layout.heroSecondary)
                    }
                    Spacer()
                    if !availableAccounts.isEmpty {
                        Menu {
                            Button("全部账号"){account=""}
                            ForEach(availableAccounts,id:\.self) { choice in
                                Button {
                                    platform=choice[0];account=choice[1]
                                } label:{
                                    Label(platform=="全部" ? choice.joined(separator:" · "):choice[1],
                                          systemImage:platform==choice[0] && account==choice[1] ? "checkmark":"person.crop.circle")
                                }
                            }
                        } label: { Label("切换账号",systemImage:"arrow.left.arrow.right").font(.caption) }
                    }
                }
                HStack {
                    metric(ready == nil ? "—" : String(games.count),"游戏",secondary:layout.heroSecondary)
                    metric(ready.map{hours($0.seconds)} ?? "—","记录时长",secondary:layout.heroSecondary)
                    metric(ready.map{String($0.count)} ?? "—","游玩场次",secondary:layout.heroSecondary)
                }
            }.foregroundStyle(layout.heroInk).padding(layout.dashboard ? 13 : 18)
             .background(layout.heroSurface(palette),in:.rect(cornerRadius:layout.radius)).padding(.horizontal,PlayLogUI.pageMargin)
            HStack {
                Text("我的游戏").font(.headline)
                Spacer()
                Menu {
                    Picker("排序",selection:$order) {
                        ForEach(["最近活动","平台时长","平台近两周","记录时长","记录近两周","名称"],id:\.self) { Text($0).tag($0) }
                    }
                } label: { Label(order,systemImage:"arrow.up.arrow.down").font(.caption) }
                Menu {
                    presentationAction("automatic","自动","rectangle.grid.2x2")
                    presentationAction("list","列表","list.bullet")
                    presentationAction("grid","封面墙","square.grid.2x2")
                    presentationAction("tree","平台树","list.bullet.indent")
                } label: {
                    Image(systemName:effectivePresentation=="tree" ? "list.bullet.indent" : grid ? "square.grid.2x2":"list.bullet")
                        .frame(width:44,height:44)
                }.accessibilityLabel("游戏库布局").accessibilityValue(presentationTitle)
                 .accessibilityIdentifier("library.presentation")
            }.padding(.horizontal,16)
            HStack(spacing:10) {
                Menu {
                    Picker("游戏进度",selection:$progressFilter) {
                        Text("全部进度").tag("")
                        ForEach(PersonalProfile.statuses+["收藏"],id:\.self){Text($0).tag($0)}
                    }
                    Picker("收藏夹",selection:$collectionFilter) {
                        Text("全部收藏夹").tag("")
                        let collections=Set(personal.profiles.flatMap(\.collections)).sorted()
                        ForEach(collections,id:\.self){Text($0).tag($0)}
                        if !collectionFilter.isEmpty && !collections.contains(collectionFilter) {Text("已删除的收藏夹").tag(collectionFilter)}
                    }
                    Button("清除筛选"){progressFilter="";collectionFilter=""}
                } label:{
                    Label("筛选"+((!progressFilter.isEmpty || !collectionFilter.isEmpty) ? " · 已启用":""),systemImage:"line.3.horizontal.decrease.circle")
                        .font(.subheadline.weight(.medium)).frame(minHeight:44)
                }.accessibilityIdentifier("library.filters")
                Spacer()
                if !progressFilter.isEmpty || !collectionFilter.isEmpty {
                    Button("清除筛选"){progressFilter="";collectionFilter=""}.font(.caption)
                }
            }.padding(.horizontal,16)
            if !progressFilter.isEmpty || !collectionFilter.isEmpty {
                Text([progressFilter,collectionFilter].filter{!$0.isEmpty}.joined(separator:" · "))
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,16)
            }
            if observationScope == scope && observationError {
                Text("平台活动暂时无法刷新，保留最近已读取的数据。")
                    .font(.caption).foregroundStyle(.secondary).padding(.horizontal,16)
            }
            if ready == nil {
                ProgressView("正在整理游戏库").padding()
            } else if games.isEmpty {
                if entries.isEmpty {
                    ContentUnavailableView("游戏库为空",systemImage:"books.vertical",description:Text("在「我的」登录游戏账号，或在「今天」记录一场游戏。"))
                } else {
                    VStack(spacing:8) {
                        ContentUnavailableView("暂无匹配游戏",systemImage:"magnifyingglass",description:Text("试试切换平台、进度或收藏夹。"))
                        Button("清除搜索与筛选") {
                            search="";platform="全部";account="";progressFilter="";collectionFilter=""
                        }.buttonStyle(.bordered)
                    }
                }
            }
            if effectivePresentation=="tree" {
                LazyVStack(spacing:layout.gap) {
                    let grouped=Dictionary(grouping:games,by: \.platforms)
                    ForEach(grouped.keys.sorted(),id:\.self) {name in
                        DisclosureGroup {
                            ForEach(grouped[name] ?? []) {game in gameLink(game)}
                        } label:{
                            HStack {Text(name.isEmpty ? "未记录平台":name).font(.headline);Spacer();Text(String(grouped[name]?.count ?? 0)).monospacedDigit().foregroundStyle(.secondary)}
                        }.modifier(PlayLogCard(inset:PlayLogUI.small))
                    }
                }.padding(.horizontal,PlayLogUI.pageMargin).padding(.bottom)
            } else {
                LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:PlayLogUI.tight),count:columns),spacing:layout.gap) {
                    ForEach(games) {game in gameLink(game)}
                }.padding(.horizontal,PlayLogUI.pageMargin).padding(.bottom)
            }
        }.background(layout.surface(palette)).modifier(PlayLogPageChrome(title:"游戏库",root:true))
         .environment(\.artworkRetry,retryArt)
         .task(id:input) {
             if !input.search.isEmpty {
                 do {try await Task.sleep(for:.milliseconds(150))} catch {return}
             }
             guard !Task.isCancelled else {return}
             let worker=Task.detached(priority:.userInitiated) { input.result() }
             let value=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
             guard !Task.isCancelled else {return}
             snapshot=value
         }
         .task(id:scene == .active ? scope:nil) {
             guard scene == .active else {return}
             await refreshCatalogue()
             let target = scope
             if observationScope != target || target.base == nil {nextActivity=nil}
             let clock=ContinuousClock()
             while !Task.isCancelled {
                 if observationScope==target,let nextActivity {
                     do {try await clock.sleep(until:nextActivity)} catch {return}
                 }
                 guard !Task.isCancelled,scene == .active,scope==target else {return}
                 await refreshActivity(target)
                 if target.base == nil || Task.isCancelled { break }
                 nextActivity=clock.now.advanced(by:.seconds(60))
             }
         }
         .refreshable { retryArt=Date();await refreshCatalogue();await refreshActivity(scope);await personal.refresh() }
         .searchable(text:$search,prompt:"搜索游戏或完整商品 ID")
         .toolbar {
             ToolbarItemGroup(placement:.topBarTrailing) {
                 if base == nil {
                     PlayLogRootLink {
                         AgentArchivePanel(allowProjection:false,onProject:{})
                     } label: { Label("PC 游戏档案",systemImage:"desktopcomputer") }
                     .accessibilityIdentifier("library.pcArchives")
                 }
                 PlayLogRootLink {
                     SmartShelvesView(current:SmartShelf(name:"",platform:platform=="全部" ? "":platform,progress:progressFilter,collection:collectionFilter,search:String(search.prefix(120)))) { item in
                         platform=item.platform.isEmpty ? "全部":item.platform
                         account=""
                         progressFilter=item.progress
                         collectionFilter=item.collection
                         search=item.search
                     }
                 } label: { Label("收藏夹",systemImage:"folder") }
                 .accessibilityIdentifier("library.shelves")
                 PlayLogRootLink { VersionGroupsView(entries:entries) } label: { Label("版本管理",systemImage:"square.stack") }
                     .accessibilityIdentifier("library.versions")
             }
         }
    }
}

private func metric(_ number:String,_ label:String,secondary:Color = .secondary) -> some View {
    VStack(spacing:4) {
        Text(number).font(.title3.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        Text(label).font(.caption).foregroundStyle(secondary)
    }.frame(maxWidth:.infinity)
}

struct SteamPlatformActivityCard: View {
    @Environment(\.playlogLayout) private var layout
    let row: Session
    let observation: SteamObservation?
    var body: some View {
        let currentTotal = observation != nil ? observation?.game.minutes : row.minutes
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Text(row.platform).font(.headline)
                Spacer()
                Text((row.account ?? "").isEmpty ? "默认档案" : row.account ?? "").font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                metric(currentTotal.map{hours($0*60)} ?? "未提供","累计时长")
                metric(observation?.game.recentMinutes.map{hours($0*60)} ?? "未提供","平台近两周")
            }
            Divider()
            LabeledContent("平台最后游玩",value:observation?.game.lastPlayed.map {
                Date(timeIntervalSince1970:Double($0)).formatted(date:.abbreviated,time:.omitted)
            } ?? "未提供").font(.subheadline)
            if let observation {
                Text("截至 "+Date(timeIntervalSince1970:Double(observation.synced)).formatted()
                     + (observation.failed == 1 ? " · 最近同步失败" : observation.automatic == 0 ? " · 自动同步暂停" : ""))
                    .font(.caption2).foregroundStyle(.secondary)
            } else {
                Text("暂无平台活动快照，累计为已保存的历史数据。").font(.caption2).foregroundStyle(.secondary)
            }
        }.padding(14).background(.thinMaterial,in:.rect(cornerRadius:layout.radius))
    }
}

/// Resolve progress through an exact platform, account and product match.
/// A title match alone may belong to a different edition or a different player.
struct SavedProgress:Identifiable,Equatable {
    let id:String
    let platform,alias:String
    let earned:Int
    let total:Int?
    static func resolve(_ versions:[Session],profiles:[BrowserProfile])->[Self] {
        versions.compactMap {row in
            guard row.deleted != true,row.kind=="library",let alias=row.account,let product=row.appId,
                  let site=LibrarySite(rawValue:row.platform),
                  let account=AccountRoute.existing(in:profiles,site:site,alias:alias),
                  let candidate=account.library.first(where:{$0.id==product}),
                  let earned=candidate.earned else {return nil}
            return Self(id:row.id,platform:row.platform,alias:alias,earned:earned,total:candidate.total)
        }
    }
}

private struct AccountProgressList:View {
    @Environment(\.playlogLayout) private var layout
    let versions:[Session]
    let manualCount:Int
    @State private var values:[SavedProgress]?
    @State private var failed=false
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            if failed {
                Text("账号进度暂不可读，手动记录仍可查看。").foregroundStyle(.secondary)
            } else if let values {
                if values.isEmpty && manualCount==0 {Text("账号未提供进度，也没有手动记录。").foregroundStyle(.secondary)}
                ForEach(values) {item in
                    VStack(alignment:.leading,spacing:9) {
                        Label(item.platform+" · "+item.alias,systemImage:"trophy.fill").font(.subheadline.bold())
                        let unit=item.platform=="PSN" ? "奖杯" : "成就"
                        let total=item.total.map{String($0)} ?? "—"
                        LabeledContent(unit,value:"\(item.earned) / "+total).monospacedDigit()
                        if let maximum=item.total,maximum>0 {
                            ProgressView(value:Double(item.earned),total:Double(maximum)).tint(.orange)
                        }
                    }.padding(14).background(.thinMaterial,in:.rect(cornerRadius:layout.radius))
                }
                if !values.isEmpty {Text("来自本机保存的账号预览。").font(.caption).foregroundStyle(.secondary)}
            } else {ProgressView("读取账号进度")}
            if manualCount>0 {Text("手动记录的成就").font(.headline)}
        }.task(id:versions) {
            guard !versions.isEmpty else {values=[];return}
            let input=versions
            failed=false;values=nil
            do {
                let progress=try await Task.detached(priority:.userInitiated) {
                    let ledger=AccountLedger(scope:"local")
                    do {return SavedProgress.resolve(input,profiles:try ledger.read().accounts)}
                    catch let error as CocoaError where error.code == .fileReadNoSuchFile {return [SavedProgress]()}
                }.value
                if !Task.isCancelled {values=progress}
            } catch {if !Task.isCancelled {failed=true}}
        }
    }
}

private struct GameProfile: View {
    @Environment(\.playlogLayout) private var layout
    @Environment(\.playlogPalette) private var palette
    @EnvironmentObject private var personal: PlayerJournalModel
    @Environment(\.playlogArchive) private var archive
    @Environment(\.playlogProof) private var proof
    let game: ShelfGame
    let base: URL?
    let key: String
    let record: (Session) -> Void
    let open: (Session) -> Void
    var allEntries:[Session] = []
    @State private var tab = "概览"
    @State private var catalogueID:Int?
    @State private var linkedVersions=[Session]()
    @State private var catalogueIndex=CatalogueVersionIndex([])
    private var related:[Session] {linkedVersions.isEmpty ? game.versions:linkedVersions}
    private var detailMetrics:[(String,String)] {
        var values=[(hours(game.total),"记录时长")]
        if let minutes=game.platformMinutes {values.append((hours(minutes*60),game.knownPlatformMinutes.count>1 ? "平台最长":"平台累计"))}
        values.append((hours(game.recent),"记录近两周"));values.append((String(game.sessions.count),"场次"))
        return values
    }
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:PlayLogUI.standard) {
                Artwork(game:game,portrait:false,fallback:(game.versions+game.sessions).compactMap{personal.metadata[PersonalIdentity($0)]?.cover}.compactMap{URL(string:$0)}.first,hero:true)
                    .modifier(PlayLogDetailArtwork(title:game.title,subtitle:game.platforms))
                PlayLogDetailMetrics(values:detailMetrics)
                Picker("分类",selection:$tab) {
                    ForEach(["概览","成就","足迹"],id:\.self) { Text($0).tag($0) }
                }.pickerStyle(.segmented)
                if tab == "概览" {
                    if base == nil { AgentShelfHistory(entries:game.versions+game.sessions) }
                    let identities=Dictionary((game.versions+game.sessions).map{(PersonalIdentity($0),$0)},uniquingKeysWith:{first,_ in first})
                    ForEach(identities.values.sorted{$0.platform == $1.platform ? $0.id<$1.id : $0.platform<$1.platform},id:\.id) {row in
                        let profile=personal.profile(PersonalIdentity(row))
                        if base == nil || (archive != nil && proof != nil) {
                            NavigationLink("周目与目标 · "+row.platform) {
                                RunJournal(scope:archive ?? "local",row:row)
                            }
                        }
                        NavigationLink {
                            PersonalProfileEditor(row:row,profile:profile)
                        } label: {
                            LabeledContent("个人档案 · "+row.platform,value:profile.status+(profile.favorite ? " · 已收藏":""))
                        }
                    }
                    if let row=(game.versions+game.sessions).first(where:{!($0.appId ?? "").isEmpty && $0.platform != "Steam"}) {
                        NavigationLink {
                            ScrollView {GameMetadataCard(row:row).padding(PlayLogUI.pageMargin)}
                                .modifier(PlayLogPageSurface()).modifier(PlayLogPageChrome(title:"游戏详细资料"))
                        } label:{Label("游戏详细资料",systemImage:"info.circle")}
                    }
                    if let id=catalogueID {
                        NavigationLink {
                            SteamDetail(seed:StoreItem(id:id,name:game.title),entries:allEntries,base:base,key:key,
                                catalogPlatform:game.versions.first?.platform ?? "Steam")
                        } label:{
                            HStack {PlatformMark(site:.steam,size:20);Text("游戏资料 · DLC、截图与评测");Spacer();Image(systemName:"chevron.right").font(.caption)}
                        }.buttonStyle(.plain)
                    }
                    NavigationLink {
                        GamePlatformVersions(title:game.title,versions:related,catalogueID:catalogueID,allEntries:allEntries,base:base,key:key,index:catalogueIndex)
                    } label:{
                        Label("平台与账号版本",systemImage:"square.stack")
                    }
                    if let row = game.sessions.first {
                        LabeledContent("最近本地记录",value:Date(timeIntervalSince1970:Double(row.end)).formatted())
                        WeeklySummary(rows:game.sessions,message:"近七天").modifier(PlayLogCard(hero:true))
                    }

                } else {
                    let steam = game.versions.filter { row in
                        row.platform == "Steam" && (row.account ?? "").range(of:"^[0-9]{17}$",options:.regularExpression) != nil && UInt32(row.appId ?? "") != nil
                    }
                    if tab == "成就",let catalogueID {
                        NavigationLink {
                            SteamPublicAchievementsPage(appID:catalogueID)
                        } label:{Label("Steam 公共成就目录",systemImage:"trophy")}
                            .accessibilityIdentifier("library.public.achievements")
                    }
                    if tab == "成就",base==nil {
                        AccountProgressList(versions:game.versions,manualCount:game.medals.count)
                    }
                    if tab == "成就",let base,!steam.isEmpty {
                        SteamAchievements(base:base,key:key,versions:steam)
                        if !game.medals.isEmpty { Text("手动记录的成就").font(.headline) }
                    }
                    let items = tab == "成就" ? game.medals : game.sessions
                    if items.isEmpty && !(tab == "成就" && (base == nil || !steam.isEmpty)) { Text(tab == "成就" ? "尚未记录成就" : "还没有游玩记录").foregroundStyle(.secondary) }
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
            }.padding(PlayLogUI.pageMargin)
        }.modifier(PlayLogPageSurface()).modifier(PlayLogPageChrome(title:"游戏详情"))
         .task(id:game.id) {
             let index=CatalogueVersionIndex((try? AccountLedger(scope:base==nil ? "local":archive ?? "unverified").read().accounts) ?? [])
             catalogueIndex=index
             let ids=Set((game.versions+game.sessions).compactMap{index.steamID($0)})
             guard ids.count==1,let id=ids.first else {catalogueID=nil;linkedVersions=[];return}
             catalogueID=id
             linkedVersions=allEntries.filter{$0.deleted != true && $0.kind=="library" && index.steamID($0)==id}
         }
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


private struct GamePlatformVersions:View {
    let title:String
    let versions:[Session]
    let catalogueID:Int?
    let allEntries:[Session]
    let base:URL?
    let key:String
    let index:CatalogueVersionIndex
    @State private var selection=""
    private var platforms:[String] {
        let owned=Set(versions.map(\.platform))
        return (catalogueID==nil ? owned:owned.union(["Steam"])).sorted()
    }
    var body:some View {
        let active=platforms.contains(selection) ? selection : platforms.first ?? ""
        let own=versions.filter{$0.platform==active}
        List {
            Picker("平台",selection:Binding(get:{active},set:{selection=$0})) {
                ForEach(platforms,id:\.self){Text($0).tag($0)}
            }.pickerStyle(.menu)
            Section("本账号数据") {
                if own.isEmpty {Text("未在该平台入库，不显示拥有状态或累计时长。").foregroundStyle(.secondary)}
                ForEach(own) { row in
                    NavigationLink {
                        List {
                            LabeledContent("账号",value:row.account ?? "未标记")
                            LabeledContent("商品标识",value:row.appId ?? "未提供")
                            SteamPlatformActivityCard(row:row,observation:nil)
                            if let url=index.epicURL(row) {
                                Link(destination:url) {HStack {PlatformMark(site:.epic,size:20);Text("Epic 商店");Spacer();Image(systemName:"arrow.up.right.square")}}
                            }
                            if row.start>0 && row.start==row.end {LabeledContent("入库日期",value:row.date.formatted(date:.abbreviated,time:.shortened))}
                        }.modifier(PlayLogPageChrome(title:row.platform+" · "+(row.account ?? "")))
                    } label:{
                        LabeledContent(row.account ?? "未标记",value:row.minutes.map{hours($0*60)} ?? "未提供")
                    }
                }
            }
            if let id=catalogueID {
                Section("公共游戏资料") {
                    NavigationLink {
                        SteamDetail(seed:StoreItem(id:id,name:title),entries:allEntries.filter{$0.platform==active},base:base,key:key,catalogPlatform:active)
                    } label:{Label("查看 Steam 资料",systemImage:"book")}
                    Text("匹配只共享公共资料；各平台拥有状态、时长与成就独立。").font(.caption).foregroundStyle(.secondary)
                }
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"平台与账号版本"))
    }
}
