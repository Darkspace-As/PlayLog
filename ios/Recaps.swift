import SwiftUI
import UIKit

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
    @State private var month = Date()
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
        let interval = cal.dateInterval(of:.month,for:month)!
        let days = daily(rows,count:cal.range(of:.day,in:.month,for:month)!.count,ending:interval.end.addingTimeInterval(-1))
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
                List {
                Section("月度回顾") {
                DatePicker("选择月份内任意一天",selection:$month,displayedComponents:.date).datePickerStyle(.compact)
                LabeledContent("本月时长",value:shortTime(days.reduce(0){$0+$1.seconds}))
                LabeledContent("活跃天数",value:String(days.filter{$0.seconds>0}.count))
                if let best = days.max(by: { $0.seconds < $1.seconds }),best.seconds > 0 {
                    LabeledContent("最活跃",value:best.id.formatted(date:.abbreviated,time:.omitted))
                }
                }
                }.navigationTitle("月度回顾").toolbar(.hidden,for:.tabBar)
            } label:{Label("月度回顾",systemImage:"calendar")}
        }.navigationTitle("待玩与回顾").toolbar(.hidden,for:.tabBar)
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

struct RunJournal: View {
    private struct Run: Codable, Identifiable {
        var id = UUID()
        var started = Date()
        var finished: Date?
        var goal, hint: String
    }
    @AppStorage private var bytes: Data
    @State private var goal = ""
    @State private var hint = ""
    @State private var confirming = false
    init(scope: String, row: Session) {
        let item = PersonalIdentity(row)
        let key = [item.platform,item.kind,item.value].map { String($0.utf8.count)+":"+$0 }.joined()
        _bytes = AppStorage(wrappedValue: Data(),"playlog.runs."+scope+"."+key)
    }
    private func save(_ runs: [Run]) {
        if let encoded = try? JSONEncoder().encode(runs) { bytes = encoded; goal = ""; hint = "" }
    }
    private var stored: [Run]? {
        if bytes.isEmpty { return [] }
        return try? JSONDecoder().decode([Run].self,from:bytes)
    }
    var body: some View {
        Form {
            if let runs = stored {
                if let last = runs.last,last.finished == nil {
                    Section("第 \(runs.count) 轮 · 进行中") {
                        Text(last.goal)
                        Text(last.hint)
                        Button("完成本轮") { confirming = true }
                            .confirmationDialog("确认完成这一轮？",isPresented:$confirming) {
                                Button("完成") {
                                    var next = runs
                                    next[next.count-1].finished = Date()
                                    save(next)
                                }
                            }
                    }
                } else {
                    Section("新周目 · 仅此设备") {
                        TextField("本轮目标",text:$goal)
                        TextField("下次提示",text:$hint)
                        Button("开始第 \(runs.count+1) 轮") { save(runs+[Run(goal:goal,hint:hint)]) }
                            .disabled(goal.isEmpty || goal.count > 120 || hint.count > 120)
                    }
                }
                ForEach(runs.reversed().filter { $0.finished != nil }) { run in
                    Section(run.started.formatted(date:.abbreviated,time:.omitted)) {
                        Text(run.goal)
                        Text(run.hint)
                        if let finish = run.finished { Text("完成于 "+finish.formatted(date:.abbreviated,time:.omitted)) }
                    }
                }
            } else { Text("周目数据无法读取，已保留原数据。") }
        }.navigationTitle("周目与目标").toolbar(.hidden,for:.tabBar)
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
