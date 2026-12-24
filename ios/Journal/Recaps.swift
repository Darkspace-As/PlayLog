import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct NextPlay: Identifiable {
    let id, title, reason: String
    let waiting: Bool
    let versions: [Session]
    private struct Version: Hashable { let identity: PersonalIdentity; let account: String? }

    static func picks(_ rows: [Session], profiles: [PersonalProfile], identity: GameIdentity) -> [Self] {
        let index = Dictionary(grouping: profiles, by: \.identity)
        return identity.groups(rows.filter { $0.deleted != true }).compactMap { key, versions -> Self? in
            let choices = Set(versions.map { PersonalIdentity($0) }).flatMap { index[$0] ?? [] }
            let tagged = choices.contains { $0.collections.contains("待玩") }
            let waiting = choices.contains { $0.status == "未玩" }
            let favorite = choices.contains { $0.favorite && !["通关","放弃"].contains($0.status) }
            guard tagged || waiting || favorite else { return nil }
            var seen = Set<Version>()
            let options = versions.filter { seen.insert(Version(identity:PersonalIdentity($0),account:$0.account)).inserted }
            return Self(id:key,title:identity.title(versions),reason:tagged ? "待玩收藏夹" : waiting ? "标记为未玩" : "收藏且未通关",waiting:tagged || waiting,versions:options)
        }.sorted {
            if $0.waiting != $1.waiting { return $0.waiting }
            return $0.title == $1.title ? $0.id < $1.id : $0.title < $1.title
        }
    }
}

struct PlayRecaps: View {
    @EnvironmentObject private var personal: PlayerJournalModel
    @EnvironmentObject private var groups: GameGroupsModel
    let rows: [Session]
    let record: (Session) -> Void
    @State private var offset = 0
    @State private var reveal = false
    private let cal = Calendar.current

    private func memories(_ today: Date) -> [PlayDay] {
        let year = cal.component(.year,from:today)
        let valid = rows.filter(\.countsAsPlay)
        let first = valid.map { cal.component(.year,from:$0.date) }.min() ?? year
        guard first < year else { return [] }
        return (first..<year).reversed().compactMap { y in
            var parts = cal.dateComponents([.month,.day],from:today)
            parts.year = y
            guard let date = cal.date(from:parts), cal.component(.month,from:date) == parts.month,
                  let amount = daily(valid,count:1,ending:date).first,amount.seconds > 0 else { return nil }
            return amount
        }
    }

    private func recordTitle(_ entry: Session) -> String {
        let account = entry.account.map { String($0.suffix(6)) } ?? "未标记"
        return ["补录", entry.platform, entry.appId ?? entry.title, account].joined(separator: " · ")
    }

    private func visiblePicks(_ picks: [NextPlay]) -> [NextPlay] {
        let start = offset % max(1, picks.count)
        let rotated = Array(picks.dropFirst(start)) + Array(picks.prefix(start))
        return Array(rotated.prefix(3))
    }

    var body: some View {
        let identity = GameIdentity(rows,links:groups.snapshot.groups)
        let picks = NextPlay.picks(rows,profiles:personal.profiles,identity:identity)
        let hits = memories(Date())
        List {
            NavigationLink {
                List {
                Section("待玩推荐") {
                Text("待玩 \(picks.filter { $0.waiting }.count) 款")
                if picks.isEmpty {Text("将游戏标为未玩或加入待玩收藏夹").foregroundStyle(.secondary)}
                ForEach(visiblePicks(picks)) { game in
                    NavigationLink {
                        List(game.versions) { entry in
                            Button(recordTitle(entry)) { record(entry) }
                        }.modifier(PlayLogPageChrome(title:game.title))
                    } label:{Text(game.title+" · "+game.reason)}
                }
                if picks.count > 3 { Button("换一批") { offset = (offset+3)%picks.count } }
                }
                }.navigationTitle("今晚玩什么").toolbar(.hidden,for:.tabBar)
            } label:{
                LabeledContent {Text("\(picks.count) 款")} label:{Label("今晚玩什么",systemImage:"gamecontroller")}
            }
            NavigationLink {
                List {
                Section("那年今天") {
                if hits.isEmpty { Text("往年同一天暂无记录。") }
                else { Toggle("显示游戏名",isOn:$reveal) }
                ForEach(hits) { hit in
                    let start = Int(hit.id.timeIntervalSince1970)
                    let end = Int(cal.date(byAdding:.day,value:1,to:hit.id)!.timeIntervalSince1970)
                    let matches = rows.filter { $0.countsAsPlay && $0.start < end && $0.end > start }
                    NavigationLink {
                        List(matches) { row in Text(row.title+" · "+row.platform) }
                            .navigationTitle(hit.id.formatted(date:.abbreviated,time:.omitted)).toolbar(.hidden,for:.tabBar)
                    } label: {
                        VStack(alignment:.leading) {
                            Text(hit.id.formatted(date:.abbreviated,time:.omitted)+" · "+shortTime(hit.seconds))
                            if reveal, let first = matches.first { Text(identity.title([first])).font(.caption) }
                        }
                    }
                }
                }
                }.navigationTitle("那年今天").toolbar(.hidden,for:.tabBar)
            } label:{LabeledContent {Text("\(hits.count) 次")} label:{Label("那年今天",systemImage:"clock.arrow.circlepath")}}
            NavigationLink {
                MonthlyRecapPage(rows:rows,links:groups.snapshot.groups)
            } label:{Label("月度回顾",systemImage:"calendar")}
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"待玩与回顾"))
    }
}

private struct MonthlyRecapPage: View {
    let rows:[Session]
    let links:[GameGroup]
    @State private var month=Date()
    @Environment(\.playlogAccent) private var accent
    private let calendar=Calendar.current

    private func dailyActivity(_ snapshot: MonthlyPlaySnapshot) -> some View {
        Section("每日活动") {
            HStack(alignment:.bottom,spacing:2) {
                ForEach(snapshot.days) { day in
                    RoundedRectangle(cornerRadius:2)
                        .fill(accent.opacity(day.seconds==0 ? 0.10:0.9))
                        .frame(height:3+56*CGFloat(day.seconds)/CGFloat(max(1,snapshot.peakDay?.seconds ?? 0)))
                        .frame(maxWidth:.infinity)
                        .accessibilityLabel(day.id.formatted(date:.abbreviated,time:.omitted)+"，"+shortTime(day.seconds))
                }
            }.frame(height:64,alignment:.bottom)
            NavigationLink {
                List {
                    ForEach(snapshot.days.filter{$0.seconds>0}) {day in
                        NavigationLink {
                            List(snapshot.sessions(on:day.id)) {row in
                                VStack(alignment:.leading,spacing:PlayLogUI.tiny) {
                                    Text(row.title).font(.headline)
                                    Text(row.platform+" · "+duration([row])).font(.caption).foregroundStyle(.secondary)
                                }
                            }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:day.id.formatted(date:.abbreviated,time:.omitted)))
                        }label:{LabeledContent(day.id.formatted(date:.abbreviated,time:.omitted),value:shortTime(day.seconds))}
                    }
                }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"本月活动明细"))
            }label:{Label("全部活跃日期",systemImage:"calendar.day.timeline.left")}
            .disabled(snapshot.active==0)
        }
    }

    private func gameRankings(_ ranking: [ReportRanking]) -> some View {
        Section {
            if ranking.isEmpty {Text("本月暂无游玩记录").foregroundStyle(.secondary)}
            ForEach(ranking) {rank in
                NavigationLink {
                    List(rank.rows) {row in
                        LabeledContent(row.date.formatted(date:.abbreviated,time:.shortened),value:duration([row]))
                    }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:rank.title))
                }label:{
                    VStack(alignment:.leading,spacing:PlayLogUI.tiny) {
                        LabeledContent(rank.title,value:shortTime(rank.seconds))
                        Text(rank.platforms).font(.caption).foregroundStyle(.secondary)
                        ProgressView(value:Double(rank.seconds),total:Double(max(1,ranking.first?.seconds ?? 0))).tint(accent)
                    }
                }
            }
        }header:{Text("本月游戏排行")} footer:{Text("按实际场次与日历边界统计，重叠时间只计一次；不从平台累计时长倒推历史。")}
    }

    var body: some View {
        let snapshot=MonthlyPlaySnapshot(rows:rows,selected:month,calendar:calendar)
        let identity=GameIdentity(rows,links:links)
        let ranking=ReportRanking.make(identity.groups(snapshot.sessions),identity:identity)
        List {
            Section {
                DatePicker("月份",selection:$month,in:...Date(),displayedComponents:.date)
                PlayLogDetailMetrics(values:[
                    (shortTime(snapshot.seconds),"本月游玩"),
                    (String(snapshot.active),"活跃天数"),
                    (String(ranking.count),"游戏"),
                    (String(snapshot.sessions.count),"场次")
                ]).modifier(PlayLogModuleRow())
                if let peak=snapshot.peakDay {
                    LabeledContent("最活跃",value:peak.id.formatted(date:.abbreviated,time:.omitted))
                }
            }
            dailyActivity(snapshot)
            gameRankings(ranking)
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"月度回顾"))
    }
}

@MainActor struct AnnualCard: View {
    let year, active, games: Int
    let months: [Int]
    @State private var image: UIImage?
    @State private var showing = false
    private var artwork: some View {
        VStack(alignment:.leading,spacing:26) {
            Text("PLAYLOG  /  "+String(year)).font(.title3.bold()).foregroundStyle(.mint)
            Text(shortTime(months.reduce(0,+))).font(.system(size:44,weight:.bold))
            Text("\(active) 天活跃  ·  \(games) 款游戏")
            HStack(alignment:.bottom,spacing:5) {
                ForEach(0..<12,id:\.self) { i in
                    VStack {
                        Capsule().fill(Color.mint).frame(height:3+110*CGFloat(months[i])/CGFloat(max(1,months.max() ?? 0)))
                        Text(String(i+1)).font(.caption2)
                    }
                }
            }
        }.padding(28).frame(width:400,height:400).foregroundStyle(.white)
            .background(Color(red:0.07,green:0.13,blue:0.22))
    }
    var body: some View {
        Section("年度分享卡") {
            Button {
                let renderer = ImageRenderer(content:artwork)
                renderer.scale = 3
                image = renderer.uiImage
                showing = image != nil
            } label: { Label("预览年度分享卡",systemImage:"square.and.arrow.up") }.accessibilityIdentifier("annual.share")
        }
        .sheet(isPresented:$showing) {
            NavigationStack {
                if let image {
                    let card = Image(uiImage:image)
                    VStack(spacing:20) {
                        card.resizable().scaledToFit().clipShape(.rect(cornerRadius:18))
                        ShareLink(item:card,preview:SharePreview("游迹年度回顾",image:card)) {
                            Label("分享图片",systemImage:"square.and.arrow.up").frame(maxWidth:.infinity)
                        }.buttonStyle(.borderedProminent)
                    }.padding(20).navigationTitle("年度分享卡").navigationBarTitleDisplayMode(.inline)
                      .toolbar {ToolbarItem(placement:.cancellationAction){Button("关闭"){showing=false}}}
                }
            }.presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
        }
        .onChange(of:months) { _,_ in showing=false;image=nil }
    }
}

/// The keys and default date encoding match the original on-device Run.
struct GameRun: Codable, Identifiable, Equatable {
    var id = UUID()
    var started = Date()
    var finished: Date?
    var goal, hint: String
}

enum RunHistoryFailure: LocalizedError {
    case invalid, active, missing, conflict, wrongGame, changed, large
    var errorDescription: String? {
        switch self {
        case .invalid: return "周目数据或日期无效，原记录未修改。"
        case .active: return "存在尚未完成的周目，请先完成本轮。"
        case .missing: return "该周目已变化，请返回后重新打开。"
        case .conflict: return "同一周目存在不同版本，已保留本机记录。"
        case .wrongGame: return "备份不属于当前游戏版本。"
        case .changed: return "预览后本机记录已变化，请重新导入。"
        case .large: return "周目备份超过 2 MB。"
        }
    }
}

enum GameRunHistory {
    static let backupLimit = 2_000_000
    static func validated(_ runs: [GameRun]) throws -> [GameRun] {
        guard Set(runs.map(\.id)).count == runs.count,
              runs.filter({$0.finished == nil}).count <= 1,
              runs.allSatisfy({ run in
                  run.started.timeIntervalSinceReferenceDate.isFinite &&
                  (run.finished.map { $0.timeIntervalSinceReferenceDate.isFinite && $0 >= run.started } ?? true)
              }) else {throw RunHistoryFailure.invalid}
        return runs
    }
    static func decode(_ data: Data) throws -> [GameRun] {
        if data.isEmpty {return []}
        return try validated(JSONDecoder().decode([GameRun].self,from:data))
    }
    static func encode(_ runs: [GameRun]) throws -> Data {
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys]
        return try encoder.encode(validated(runs))
    }
    private static func fields(_ goal: String, _ hint: String) throws -> (String,String) {
        let g=goal.trimmingCharacters(in:.whitespacesAndNewlines)
        let h=hint.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !g.isEmpty,g.count<=120,h.count<=120,!g.contains("\u{0}"),!h.contains("\u{0}") else {
            throw RunHistoryFailure.invalid
        }
        return (g,h)
    }
    static func start(_ runs: [GameRun], goal: String, hint: String, now: Date = .now) throws -> [GameRun] {
        let rows=try validated(runs)
        guard !rows.contains(where:{$0.finished==nil}) else {throw RunHistoryFailure.active}
        let (g,h)=try fields(goal,hint)
        return try validated(rows+[GameRun(started:now,goal:g,hint:h)])
    }
    static func edit(_ runs: [GameRun], id: UUID, goal: String, hint: String) throws -> [GameRun] {
        var rows=try validated(runs)
        guard let i=rows.firstIndex(where:{$0.id==id && $0.finished==nil}) else {throw RunHistoryFailure.missing}
        let (g,h)=try fields(goal,hint)
        rows[i].goal=g;rows[i].hint=h
        return rows
    }
    static func finish(_ runs: [GameRun], id: UUID, now: Date = .now) throws -> [GameRun] {
        var rows=try validated(runs)
        guard let i=rows.firstIndex(where:{$0.id==id && $0.finished==nil}) else {throw RunHistoryFailure.missing}
        rows[i].finished=now
        return try validated(rows)
    }
    static func merged(_ existing: [GameRun], incoming: [GameRun]) throws -> [GameRun] {
        var rows=try validated(existing)
        let index=Dictionary(uniqueKeysWithValues:rows.map{($0.id,$0)})
        for run in try validated(incoming) {
            if let old=index[run.id] {
                guard old==run else {throw RunHistoryFailure.conflict}
            }else {rows.append(run)}
        }
        guard rows.filter({$0.finished==nil}).count<=1 else {throw RunHistoryFailure.active}
        return try validated(rows)
    }
}

struct GameRunBackup: Codable {
    var format="playlog-runs"
    var version=1
    let identity:PersonalIdentity
    let runs:[GameRun]
    func encode() throws -> Data {
        _=try GameRunHistory.validated(runs)
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        let data=try encoder.encode(self)
        guard data.count<=GameRunHistory.backupLimit else {throw RunHistoryFailure.large}
        return data
    }
    static func decode(_ data: Data, identity: PersonalIdentity) throws -> Self {
        guard data.count<=GameRunHistory.backupLimit else {throw RunHistoryFailure.large}
        let packet=try JSONDecoder().decode(Self.self,from:data)
        guard packet.format=="playlog-runs",packet.version==1 else {throw RunHistoryFailure.invalid}
        guard packet.identity==identity else {throw RunHistoryFailure.wrongGame}
        _=try GameRunHistory.validated(packet.runs)
        return packet
    }
}

struct RunJournal: View {
    @AppStorage private var bytes: Data
    private let identity: PersonalIdentity
    @State private var goal = ""
    @State private var hint = ""
    @State private var notice = ""
    @State private var confirming: UUID?
    @Environment(\.playlogAccent) private var accent

    init(scope: String, row: Session) {
        let item = PersonalIdentity(row)
        identity=item
        let key = [item.platform,item.kind,item.value].map { String($0.utf8.count)+":"+$0 }.joined()
        _bytes = AppStorage(wrappedValue: Data(),"playlog.runs."+scope+"."+key)
    }

    private var stored: [GameRun]? {try? GameRunHistory.decode(bytes)}
    private func mutate(_ operation: ([GameRun]) throws -> [GameRun]) -> Bool {
        do {
            let next=try operation(GameRunHistory.decode(bytes))
            bytes=try GameRunHistory.encode(next)
            notice="";return true
        } catch {notice=error.localizedDescription;return false}
    }

    var body: some View {
        Form {
            if let runs=stored {
                let active=runs.first{$0.finished==nil}
                let completed=runs.filter{$0.finished != nil}
                Section {
                    PlayLogDetailMetrics(values:[
                        (String(runs.count),"累计周目"),
                        (String(completed.count),"已完成"),
                        (active == nil ? "—":"进行中","当前状态")
                    ]).modifier(PlayLogModuleRow())
                }
                if let current=active {
                    Section("当前周目") {
                        VStack(alignment:.leading,spacing:PlayLogUI.tight) {
                            Label("进行中",systemImage:"play.circle.fill").foregroundStyle(accent).font(.caption.weight(.semibold))
                            Text(current.goal).font(.headline)
                            if !current.hint.isEmpty {Text(current.hint).foregroundStyle(.secondary)}
                            Text(current.started.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)
                        }
                        NavigationLink {
                            RunGoalEditor(run:current) { g,h in
                                mutate { rows in
                                    guard rows.first(where:{$0.id==current.id})==current else {throw RunHistoryFailure.changed}
                                    return try GameRunHistory.edit(rows,id:current.id,goal:g,hint:h)
                                }
                            }
                        } label:{Label("编辑目标与提示",systemImage:"pencil")}
                        Button("完成本轮") {confirming=current.id}
                    }
                } else {
                    Section("新周目") {
                        TextField("本轮目标",text:$goal)
                        TextField("下次提示",text:$hint)
                        Button("开始第 \(runs.count+1) 轮") {
                            if mutate({try GameRunHistory.start($0,goal:goal,hint:hint)}) {goal="";hint=""}
                        }.disabled(goal.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || goal.count>120 || hint.count>120)
                    }
                }
                if !completed.isEmpty {
                    Section("历史") {
                        NavigationLink {
                            RunHistoryPage(runs:completed)
                        } label:{LabeledContent("全部完成记录",value:"\(completed.count) 轮")}
                    }
                }
                Section {
                    NavigationLink {
                        RunBackupPage(identity:identity,bytes:$bytes)
                    } label:{Label("周目备份与恢复",systemImage:"externaldrive")}
                } header:{Text("数据")} footer:{Text("周目仅保存在当前设备和档案，不自动计入实际游玩时长或平台成就。")}
            }else {
                Text("周目数据无法读取，已保留原数据。").foregroundStyle(.secondary)
            }
            if !notice.isEmpty {Text(notice).font(.footnote).foregroundStyle(.secondary)}
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"周目与目标"))
         .confirmationDialog("确认完成这一轮？",isPresented:Binding(get:{confirming != nil},set:{if !$0{confirming=nil}}),presenting:confirming) { id in
             Button("完成") {_=mutate{try GameRunHistory.finish($0,id:id)};confirming=nil}
             Button("取消",role:.cancel){confirming=nil}
         }
    }
}

private struct RunGoalEditor: View {
    let run:GameRun
    let save:(String,String)->Bool
    @Environment(\.dismiss) private var dismiss
    @State private var goal:String
    @State private var hint:String
    @State private var failed=false

    init(run:GameRun,save:@escaping(String,String)->Bool) {
        self.run=run;self.save=save;_goal=State(initialValue:run.goal);_hint=State(initialValue:run.hint)
    }
    var body:some View {
        Form {
            Section("目标与提示") {
                TextField("本轮目标",text:$goal)
                TextField("下次提示",text:$hint)
            }
            if failed {Text("未能保存，请返回核对当前周目。").foregroundStyle(.secondary)}
            Button("保存") {
                if save(goal,hint) {dismiss()}else{failed=true}
            }.disabled(goal.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || goal.count>120 || hint.count>120)
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"编辑周目"))
    }
}

private struct RunHistoryPage: View {
    let runs:[GameRun]
    var body:some View {
        List {
            ForEach(runs.sorted {
                ($0.finished ?? $0.started) == ($1.finished ?? $1.started) ? $0.id.uuidString<$1.id.uuidString : ($0.finished ?? $0.started)>($1.finished ?? $1.started)
            }) { run in
                NavigationLink {
                    List {
                        Section("目标"){Text(run.goal)}
                        if !run.hint.isEmpty {Section("提示"){Text(run.hint)}}
                        Section("日期") {
                            LabeledContent("开始",value:run.started.formatted())
                            if let finish=run.finished {LabeledContent("完成",value:finish.formatted())}
                        }
                    }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"周目详情"))
                } label:{
                    VStack(alignment:.leading,spacing:PlayLogUI.tiny) {
                        Text(run.goal).font(.headline)
                        if let finish=run.finished {Text(finish.formatted(date:.abbreviated,time:.shortened)).font(.caption).foregroundStyle(.secondary)}
                    }
                }
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"周目历史"))
    }
}

private struct RunBackupPage: View {
    let identity:PersonalIdentity
    @Binding var bytes:Data
    @State private var document=TransferFile()
    @State private var exporting=false
    @State private var importing=false
    @State private var pending:GameRunBackup?
    @State private var reviewedBytes:Data?
    @State private var added=0
    @State private var notice=""

    private func preview(_ packet:GameRunBackup) throws {
        let current=try GameRunHistory.decode(bytes)
        let merged=try GameRunHistory.merged(current,incoming:packet.runs)
        added=merged.count-current.count
        reviewedBytes=bytes;pending=packet
    }
    private func restore(_ packet:GameRunBackup) {
        defer {pending=nil;reviewedBytes=nil}
        do {
            guard reviewedBytes==bytes,packet.identity==identity else {throw RunHistoryFailure.changed}
            let current=try GameRunHistory.decode(bytes)
            let next=try GameRunHistory.merged(current,incoming:packet.runs)
            if next != current {bytes=try GameRunHistory.encode(next)}
            notice="已合并 \(added) 轮，原有记录保留。"
        }catch{notice=error.localizedDescription}
    }
    var body:some View {
        Form {
            Section {
                Button {
                    do {
                        document=try TransferFile(GameRunBackup(identity:identity,runs:GameRunHistory.decode(bytes)).encode())
                        exporting=true
                    }catch{notice=error.localizedDescription}
                }label:{Label("导出周目 JSON",systemImage:"square.and.arrow.up")}
                Button{importing=true}label:{Label("从文件恢复",systemImage:"square.and.arrow.down")}
            }footer:{Text("仅包含当前游戏版本的周目目标与日期。文件未加密；恢复前请确认当前游戏和档案。")}
            if !notice.isEmpty {Text(notice).font(.footnote).foregroundStyle(.secondary)}
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"周目备份"))
         .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:"PlayLog-Runs") {result in
             switch result {
             case .success:notice="已导出周目备份。"
             case .failure(let error):notice=error.localizedDescription
             }
         }
         .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) {result in
             do {
                 let url=try result.get()
                 let access=url.startAccessingSecurityScopedResource()
                 defer {if access {url.stopAccessingSecurityScopedResource()}}
                 try preview(GameRunBackup.decode(TransferFolder.read(url),identity:identity))
             }catch{notice=error.localizedDescription}
         }
         .alert("合并周目备份？",isPresented:Binding(get:{pending != nil},set:{if !$0{pending=nil}}),presenting:pending) {packet in
             Button("合并"){restore(packet)}
             Button("取消",role:.cancel){pending=nil;reviewedBytes=nil}
         }message:{packet in Text("文件包含 \(packet.runs.count) 轮，新增 \(added) 轮。同 ID 不同内容或多个未完成周目将拒绝合并。")}
    }
}

func releaseCountdown(_ raw: String?) -> String {
    guard let raw,!raw.isEmpty else { return "日期待定" }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier:"en_US_POSIX")
    formatter.isLenient = false
    let calendar = Calendar.current
    for pattern in ["yyyy-MM-dd","yyyy/M/d","yyyy年M月d日"] {
        formatter.dateFormat = pattern
        if let date = formatter.date(from:raw),let days = calendar.dateComponents([.day],from:calendar.startOfDay(for:Date()),to:date).day {
            return raw + (days > 0 ? " · 还有 \(days) 天" : days == 0 ? " · 今天" : " · 等待商店确认")
        }
    }
    return raw
}
