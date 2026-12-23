import SwiftUI

enum TodayModule:String,CaseIterable,Identifiable,Codable {
    case week, resume, metrics, tools, reports, recent
    var id:String {rawValue}
    var title:String {
        switch self {
        case .week:return "本周游玩"
        case .resume:return "接着玩"
        case .metrics:return "数据概览"
        case .tools:return "已固定的小程序"
        case .reports:return "统计与回顾"
        case .recent:return "最近游玩"
        }
    }
    var icon:String {
        switch self {
        case .week:return "calendar"
        case .resume:return "play.rectangle.fill"
        case .metrics:return "chart.bar.fill"
        case .tools:return "square.grid.2x2"
        case .reports:return "clock.arrow.circlepath"
        case .recent:return "list.bullet"
        }
    }
}

struct TodayLayout: Codable, Equatable {
    var order=TodayModule.allCases
    var hidden=Set<TodayModule>()
    var visible:[TodayModule] {order.filter{!hidden.contains($0)}}
    static func key(_ scope:String)->String { "playlog.today.v1."+scope }
    static func read(_ data:Data,dashboard:Bool)->Self {
        let standard=Self(hidden:dashboard ? [] : [.metrics])
        guard let saved=try? JSONDecoder().decode(Self.self,from:data),
              saved.order.count==TodayModule.allCases.count,Set(saved.order)==Set(TodayModule.allCases),
              !saved.visible.isEmpty else {return standard}
        return saved
    }
    mutating func show(_ module:TodayModule,_ enabled:Bool) {
        if enabled {hidden.remove(module)}
        else if visible.count>1 {hidden.insert(module)}
    }
}

/// One immutable input per archive revision; expensive grouping leaves the
/// main actor and a late result is not shown for a different journal.
struct HomeOverviewInput:Equatable {
    let rows:[Session]
    let links:[GameGroup]
    let day:Date
    let calendar:Calendar
    func result()->HomeOverviewResult {
        let live=rows.filter{$0.deleted != true}
        let week=daily(live,count:7,ending:day,calendar:calendar)
        let identity=GameIdentity(live,links:links)
        let count=Set(live.map{identity.key($0)}).count
        return HomeOverviewResult(today:week.last?.seconds ?? 0,active:week.filter{$0.seconds>0}.count,games:count)
    }
}
struct HomeOverviewResult:Equatable {
    let today:Int,active:Int,games:Int
}
struct HomeOverview:View {
    @Environment(\.dynamicTypeSize) private var type
    let input:HomeOverviewInput
    @State private var source:HomeOverviewInput?
    @State private var result:HomeOverviewResult?
    var body:some View {
        let value=source==input ? result:nil
        let metrics=[("今天",value.map{shortTime($0.today)} ?? "—"),
                     ("近七天活跃",value.map{"\($0.active) 天"} ?? "—"),
                     ("游戏库",value.map{"\($0.games) 款"} ?? "—")]
        let container = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: PlayLogUI.tight)) :
            AnyLayout(PlayLogEqualMetricRow())
        container {
            ForEach(Array(metrics.enumerated()),id:\.offset) { _,metric in
                VStack(alignment:.leading,spacing:PlayLogUI.tiny) {
                    Text(metric.0).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                    Text(metric.1).font(.headline).monospacedDigit().fixedSize(horizontal:false,vertical:true)
                }.modifier(PlayLogCard(inset: PlayLogUI.small))
                 .accessibilityElement(children: .combine)
            }
        }.task(id:input) {
            let target=input
            let worker=Task.detached(priority:.userInitiated){target.result()}
            let computed=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
            guard !Task.isCancelled,target==input else {return}
            source=target;result=computed
        }
    }
}

struct TodaySections<Content:View>:View {
    @AppStorage private var saved:Data
    @Environment(\.playlogLayout) private var layout
    let content:(TodayModule)->Content
    init(scope:String,@ViewBuilder content:@escaping (TodayModule)->Content) {
        _saved=AppStorage(wrappedValue:Data(),TodayLayout.key(scope))
        self.content=content
    }
    var body:some View {
        let config=TodayLayout.read(saved,dashboard:layout.dashboard)
        ForEach(config.visible) {module in content(module)}
    }
}

struct TodaySettings:View {
    @AppStorage private var saved:Data
    @Environment(\.playlogLayout) private var layout
    init(scope:String) {_saved=AppStorage(wrappedValue:Data(),TodayLayout.key(scope))}
    private var config:TodayLayout {TodayLayout.read(saved,dashboard:layout.dashboard)}
    private func edit(_ change:(inout TodayLayout)->Void) {
        var value=config
        change(&value)
        if let bytes=try? JSONEncoder().encode(value) {saved=bytes}
    }
    var body:some View {
        List {
            Section {
                ForEach(config.order) {module in
                    Toggle(isOn:Binding(get:{!config.hidden.contains(module)},set:{on in edit{$0.show(module,on)}})) {
                        Label(module.title,systemImage:module.icon)
                    }.disabled(config.visible == [module])
                     .accessibilityIdentifier("today."+module.rawValue)
                }.onMove {offsets,to in edit{$0.order.move(fromOffsets:offsets,toOffset:to)}}
            } header: { Text("显示与排序") } footer: {
                Text("拖动右侧把手排序，至少保留一项。设置仅适用于此设备的当前档案。同步提醒会始终保留。")
            }
            Section("首页顺序") {
                ForEach(config.visible) {module in
                    HStack {
                        Image(systemName:module.icon).frame(width:30)
                        Text(module.title)
                    }.font(.subheadline)
                }
            }
            Button("恢复默认布局") {saved=Data()}
        }.environment(\.editMode,.constant(.active))
        .navigationTitle("首页组件").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    }
}

/// Use confirmed artwork for the same platform, product and account. Keep the
/// original play event intact. Never reuse another account's edition by name.
enum RecentPlayPreview {
    static let limit=3
    static func events(_ rows:[Session])->[Session] {
        rows.filter(\.countsAsPlay).sorted {
            $0.end==$1.end ? $0.id<$1.id:$0.end>$1.end
        }
    }
}

struct ResumeGames {
    let games:[Session]
    init(_ rows:[Session]) {
        var seen=Set<RecordingChoice.Key>()
        var art=[RecordingChoice.Key:String]()
        func key(_ row:Session)->RecordingChoice.Key {
            .init(game:PersonalIdentity(row),account:row.account ?? "")
        }
        for row in rows where row.deleted != true && row.kind=="library" {
            if let cover=row.cover,!cover.isEmpty {art[key(row)]=cover}
        }
        var result=[Session]()
        for var row in rows.filter(\.countsAsPlay).sorted(by:{$0.end>$1.end}) {
            let id=key(row)
            guard seen.insert(id).inserted else {continue}
            if let cover=art[id] {row.cover=cover}
            result.append(row)
            if result.count==10 {break}
        }
        if result.isEmpty {
            result=Array(rows.lazy.filter{$0.deleted != true && $0.kind=="library"}.prefix(10))
        }
        games=result
    }
}

struct ResumeTile:View {
    let game:Session
    var body:some View {
        GameCover(title:game.title,source:game.cover ?? "",steam:game.platform=="Steam" ? Int(game.appId ?? "") : nil,shape:.wide)
            .aspectRatio(1.57,contentMode:.fit)
            .overlay(alignment:.bottomLeading) {
                VStack(alignment:.leading,spacing:3) {
                    Text(game.title).font(.headline).lineLimit(2)
                    Text([game.platform,game.account ?? ""].filter{!$0.isEmpty}.joined(separator:" · "))
                        .font(.caption).lineLimit(1).opacity(0.88)
                }.padding(12).padding(.top,22).frame(maxWidth:.infinity,alignment:.leading)
                    .background(LinearGradient(colors:[.clear,.black.opacity(0.88)],startPoint:.top,endPoint:.bottom))
            }
            .overlay(alignment:.topTrailing) {
                Image(systemName:"plus").font(.caption.bold()).frame(width:29,height:29)
                    .background(.black.opacity(0.55),in:Circle()).padding(9)
            }.foregroundStyle(.white).clipShape(RoundedRectangle(cornerRadius:PlayLogUI.cardRadius,style:.continuous))
            .contentShape(Rectangle())
    }
}

struct ResumeRail:View {
    let rows:[Session]
    let record:(Session)->Void
    @State private var games:[Session]=[]
    @Environment(\.dynamicTypeSize) private var type
    let recordNew:()->Void
    private func tile(_ row:Session)->some View {
        let width:CGFloat=type.isAccessibilitySize ? 300 : 218
        let title=["记录",row.title,row.platform,row.account ?? ""].joined(separator:" ")
        return Button(action:{record(row)}) {
            ResumeTile(game:row).frame(width:width)
        }.buttonStyle(.plain).accessibilityLabel(Text(title))
    }

    private var carousel:some View {
        ScrollView(.horizontal,showsIndicators:false) {
            LazyHStack(spacing:PlayLogUI.small) {
                ForEach(games) {row in tile(row)}
            }.scrollTargetLayout()
        }.scrollTargetBehavior(.viewAligned)
    }

    var body:some View {
        VStack(alignment:.leading,spacing:PlayLogUI.small) {
            HStack {
                PlayLogSectionHeading(title:games.first?.kind=="library" ? "从游戏库开始" : "接着玩")
                Spacer(minLength:PlayLogUI.tiny)
                if !games.isEmpty {
                    Button(action:recordNew) { Label("记录游玩",systemImage:"plus.circle").font(.subheadline.weight(.medium)) }
                        .buttonStyle(.borderless).frame(minHeight:PlayLogUI.touchTarget)
                }
            }
            if games.isEmpty {
                Button {recordNew()} label: {Label("记录第一次游玩",systemImage:"plus.circle.fill")}
                    .buttonStyle(.borderless)
            } else {
                carousel
            }
        }.modifier(PlayLogModuleRow())
        .task(id:rows) {
            let input=rows
            let result=await Task.detached(priority:.userInitiated) {ResumeGames(input)}.value
            if !Task.isCancelled {games=result.games}
        }
    }
}

// A journal event has a real interval; imported cumulative playtime never
// becomes a fabricated session. Day boundaries are half-open and calendar-aware.
struct DayActivitySnapshot {
    let plays, imports, achievementNotes: [Session]
    init(rows:[Session],day:Date,calendar:Calendar = .current) {
        let start=calendar.startOfDay(for:day)
        let end=calendar.date(byAdding:.day,value:1,to:start) ?? start
        let lower=start.timeIntervalSince1970,upper=end.timeIntervalSince1970
        let live=rows.filter{$0.deleted != true}
        plays=live.filter{$0.countsAsPlay && Double($0.start)<upper && Double($0.end)>lower}
            .sorted{$0.start == $1.start ? $0.id<$1.id : $0.start>$1.start}
        imports=live.filter{$0.kind=="library" && $0.start>0 && $0.start==$0.end && Double($0.start)>=lower && Double($0.start)<upper}
            .sorted{$0.start == $1.start ? $0.id<$1.id : $0.start>$1.start}
        achievementNotes=live.filter{$0.kind != "library" && $0.end>0 && Double($0.end)>=lower && Double($0.end)<upper && !($0.achievement ?? "").trimmingCharacters(in:.whitespacesAndNewlines).isEmpty}
            .sorted{$0.end == $1.end ? $0.id<$1.id : $0.end>$1.end}
    }
}

struct DayActivityRows: View {
    let rows:[Session]
    enum Kind:Equatable { case play, imported, note }
    let kind:Kind
    var body: some View {
        ForEach(rows) { row in
            HStack(alignment:.center,spacing:PlayLogUI.small) {
                GameCover(title:row.title,source:row.cover ?? "",steam:row.platform=="Steam" ? Int(row.appId ?? ""):nil,resolution:.thumbnail)
                    .frame(width:76,height:43).clipShape(.rect(cornerRadius:PlayLogUI.coverRadius))
                VStack(alignment:.leading,spacing:4) {
                    Text(kind == .note ? (row.achievement ?? "") : row.title).font(.subheadline.bold()).foregroundStyle(.primary)
                    Text([kind == .note ? row.title:nil,row.platform,row.account].compactMap{$0}.filter{!$0.isEmpty}.joined(separator:" · "))
                        .font(.caption).foregroundStyle(.secondary)
                    switch kind {
                    case .play:
                        Text(row.date.formatted(date:.abbreviated,time:.shortened)+" – "+Date(timeIntervalSince1970:Double(row.end)).formatted(date:.abbreviated,time:.shortened))
                        Text(duration([row])).fontWeight(.medium)
                    case .imported: Text("入库 · "+row.date.formatted(date:.omitted,time:.shortened))
                    case .note: Text("记录场次结束 · "+Date(timeIntervalSince1970:Double(row.end)).formatted(date:.abbreviated,time:.shortened))
                    }
                }.font(.caption).foregroundStyle(.secondary)
                Spacer(minLength:0)
            }.padding(.vertical,4)
        }
    }
}

struct DayActivityPage: View {
    let snapshot:DayActivitySnapshot
    let day:Date
    @EnvironmentObject private var model:PlayerJournalModel
    @State private var achievements:[CachedAchievement] = []
    @State private var failed=false
    @State private var loading=true
    private var unlocked:[CachedAchievement] {
        achievements.filter{game in game.recent.contains{event in event.time>0 && Calendar.current.isDate(Date(timeIntervalSince1970:Double(event.time)),inSameDayAs:day)}}
    }
    var body:some View {
        List {
            Section { Text(day.formatted(date:.complete,time:.omitted)).font(.headline) }
            Section("游玩 · \(snapshot.plays.count)") {
                if snapshot.plays.isEmpty {Text("暂无已记录场次").foregroundStyle(.secondary)}
                DayActivityRows(rows:snapshot.plays,kind:.play)
            }
            Section("入库 · \(snapshot.imports.count)") {
                if snapshot.imports.isEmpty {Text("暂无已知入库日期").foregroundStyle(.secondary)}
                DayActivityRows(rows:snapshot.imports,kind:.imported)
            }
            Section("手动记录的成就") {
                if snapshot.achievementNotes.isEmpty {Text("暂无手动记录").foregroundStyle(.secondary)}
                DayActivityRows(rows:snapshot.achievementNotes,kind:.note)
            }
            Section("已同步的近期 Steam 解锁") {
                if loading {ProgressView()}
                else if failed {Button("读取失败 · 重试"){Task{await load()}}}
                else if unlocked.isEmpty {Text("此日暂无已获取的解锁时间").foregroundStyle(.secondary)}
                ForEach(unlocked) {game in
                    ForEach(game.recent.filter{$0.time>0 && Calendar.current.isDate(Date(timeIntervalSince1970:Double($0.time)),inSameDayAs:day)}) {item in
                        CachedAchievementRow(item:item,subtitle:game.title+" · Steam "+String(game.uid.suffix(6)))
                    }
                }
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"当天活动"))
            .task {await load()}.refreshable {await load()}
    }
    @MainActor private func load() async {
        loading=true;defer{loading=false}
        do { achievements=try await model.achievementCenter();failed=false }
        catch {if !Task.isCancelled {failed=true}}
    }
}
