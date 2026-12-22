import SwiftUI

struct WeeklySummary: View {
    @Environment(\.playlogLayout) private var layout
    @Environment(\.playlogAccent) private var accent
    let rows: [Session]
    let message: String
    var body: some View {
        let days = daily(rows,count:7)
        let peak = max(1,days.map(\.seconds).max() ?? 1)
        VStack(alignment:.leading,spacing:layout.dashboard ? 8 : 12) {
            HStack {
                Text("今日游玩").font(.subheadline.bold())
                Spacer()
                Text(message).font(.caption).lineLimit(1)
            }
            Text(duration(rows,since:Int(Calendar.current.startOfDay(for:.now).timeIntervalSince1970)))
                .font(.system(size:layout.dashboard ? 29 : 34,weight:.bold,design:layout == .focus ? .default : .rounded)).minimumScaleFactor(0.65).lineLimit(1)
            HStack(alignment:.bottom,spacing:10) {
                ForEach(days) { day in
                    VStack(spacing:6) {
                        RoundedRectangle(cornerRadius:layout.dashboard ? 3 : 7).fill(layout.neutralHero ? accent.opacity(Calendar.current.isDateInToday(day.id) ? 1 : 0.35) : (Calendar.current.isDateInToday(day.id) ? Color.mint : Color.white.opacity(0.43)))
                            .frame(height:5+54*CGFloat(day.seconds)/CGFloat(peak))
                        Text(day.id,format:.dateTime.weekday(.narrow)).font(.caption)
                    }.accessibilityLabel("\(day.id.formatted(date:.abbreviated,time:.omitted))，\(day.seconds/60) 分钟")
                }
            }
        }.padding(.vertical,layout.dashboard ? 6 : 10).foregroundStyle(layout.heroInk)
    }
}

struct ActivityCalendar: View {
    @Environment(\.playlogAccent) private var accent
    let rows: [Session]
    @Binding var selected: Date
    var body: some View {
        let cal = Calendar.current
        let interval = cal.dateInterval(of:.month,for:selected)!
        let last = interval.end.addingTimeInterval(-1)
        let days = daily(rows,count:cal.component(.day,from:last),ending:last)
        let sum = days.reduce(0) { $0+$1.seconds }
        VStack(alignment:.leading,spacing:14) {
            DatePicker("查看日期",selection:$selected,in:...Date.now,displayedComponents:.date)
            Text("本月 \(sum/3600) 小时 \(sum%3600/60) 分 · \(days.filter{$0.seconds>0}.count) 天活跃").bold()
            LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:7)) {
                ForEach(Array("一二三四五六日"),id:\.self) { Text(String($0)).font(.caption).foregroundStyle(.secondary) }
                ForEach(0..<((cal.component(.weekday,from:interval.start)+5)%7),id:\.self) { _ in Color.clear }
                ForEach(days) { day in
                    Button { selected = day.id } label: {
                        Text(String(cal.component(.day,from:day.id))).font(.caption.bold())
                            .frame(maxWidth:.infinity,minHeight:32)
                            .background(accent.opacity(day.seconds == 0 ? 0.05 : min(0.55,0.15+Double(day.seconds)/36000)),in:.rect(cornerRadius:8))
                            .overlay(RoundedRectangle(cornerRadius:8).stroke(cal.isDate(day.id,inSameDayAs:selected) ? accent : .clear,lineWidth:2))
                    }.buttonStyle(.plain).disabled(day.id > .now)
                }
            }
        }.padding(.vertical,8)
    }
}

private struct UsageBar: Identifiable {
    let id: Date
    let stop: Date
    let seconds: Int
    let active: Int
    var label: String { id.formatted(.dateTime.month(.twoDigits).day(.twoDigits)) }
}

func shortTime(_ seconds: Int) -> String {
    if seconds > 0 && seconds < 60 { return "不足 1 分" }
    return "\(seconds/3600) 小时 \(seconds%3600/60) 分"
}

struct PlayReport: View {
    @Environment(\.playlogAccent) private var accent
    @EnvironmentObject private var versionGroups: GameGroupsModel
    let rows: [Session]
    var identityRows: [Session] = []
    var fixedWeek=false
    @State private var range = 7
    @State private var focus: Date?
    @State private var platform = ""
    @State private var anchor = Date.now

    private func bars(_ filtered: [Session]) -> [UsageBar] {
        let days = daily(filtered,count:range,ending:anchor)
        let width = range == 7 ? 1 : range / 6
        return stride(from:0,to:days.count,by:width).compactMap { i in
            let group = days[i..<min(days.count,i+width)]
            guard let first = group.first, let last = group.last,
                  let stop = Calendar.current.date(byAdding:.day,value:1,to:last.id) else { return nil }
            return UsageBar(id:first.id,stop:stop,seconds:group.reduce(0){$0+$1.seconds},
                            active:group.filter{$0.seconds>0}.count)
        }
    }

    private func clipped(_ filtered: [Session], _ chart: [UsageBar]) -> [Session] {
        guard let first = chart.first, let last = chart.last else { return [] }
        let start = Int(first.id.timeIntervalSince1970)
        let stop = Int(last.stop.timeIntervalSince1970)
        return filtered.compactMap { item in
            var value = item
            value.start = max(start,item.start)
            value.end = min(stop,item.end)
            return value.end > value.start ? value : nil
        }
    }

    private func chartView(_ chart: [UsageBar]) -> some View {
        let peak = CGFloat(max(1,chart.map(\.seconds).max() ?? 1))
        return HStack(alignment:.bottom,spacing:5) {
            ForEach(chart) { bar in
                Button {
                    focus = focus == bar.id ? nil : bar.id
                } label: {
                    VStack(spacing:7) {
                        Spacer(minLength:0)
                        RoundedRectangle(cornerRadius:7)
                            .fill(focus == bar.id ? Color.mint : accent.opacity(focus == nil ? 0.86 : 0.32))
                            .frame(height:4+92*CGFloat(bar.seconds)/peak)
                        Text(bar.label).font(.caption2).lineLimit(1).minimumScaleFactor(0.65)
                    }.frame(maxWidth:.infinity).contentShape(Rectangle())
                }.buttonStyle(.plain)
                 .accessibilityLabel(bar.label+"起，"+shortTime(bar.seconds))
            }
        }.frame(height:124)
    }

    var body: some View {
        let filtered = rows.filter { $0.countsAsPlay && (platform.isEmpty || $0.platform == platform) }
        let chart = bars(filtered)
        let subset = focus == nil ? chart : chart.filter { $0.id == focus }
        let sessions = clipped(filtered,subset)
        let gameIdentity = GameIdentity(identityRows.isEmpty ? rows : identityRows,links:versionGroups.snapshot.groups)
        let groups = gameIdentity.groups(sessions)
        let ranking = groups.keys.sorted { lhs,rhs in
            let a = playedSeconds(groups[lhs] ?? [])
            let b = playedSeconds(groups[rhs] ?? [])
            return a == b ? lhs < rhs : a > b
        }
        List {
            Section {
                if !fixedWeek {
                    Picker("统计范围",selection:$range) {
                        ForEach([7,30,90],id:\.self) { Text("近\($0)天").tag($0) }
                    }.pickerStyle(.segmented).onChange(of:range) { _,_ in focus = nil }
                }
                Picker("平台",selection:$platform) {
                    Text("全部平台").tag("")
                    ForEach(Set(rows.map(\.platform)).sorted(),id:\.self) { Text($0).tag($0) }
                }
            }
            Section {
                VStack(alignment:.leading,spacing:10) {
                    if let first = subset.first, let last = subset.last {
                        Text(first.label+" – "+last.stop.addingTimeInterval(-1).formatted(.dateTime.month(.twoDigits).day(.twoDigits)))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text(shortTime(subset.reduce(0){$0+$1.seconds})).font(.largeTitle.bold()).minimumScaleFactor(0.65)
                    Text("\(subset.reduce(0){$0+$1.active}) 天活跃 · \(groups.count) 款游戏 · \(sessions.count) 场")
                        .font(.subheadline).foregroundStyle(.secondary)
                    chartView(chart)
                }.padding(.vertical,8)
            } footer: {
                Text("每柱 \(range == 7 ? 1 : range/6) 天。轻点查看，再点取消。重叠时段只计一次。")
            }
            Section("游戏排行") {
                if ranking.isEmpty { Text("这段时间没有游玩记录").foregroundStyle(.secondary) }
                ForEach(ranking,id:\.self) { identity in
                    let games = groups[identity] ?? []
                    let title = gameIdentity.title(games)
                    NavigationLink {
                        List {
                            LabeledContent("区间时长",value:duration(games))
                            ForEach(games) { item in
                                VStack(alignment:.leading,spacing:5) {
                                    Text(item.platform+" · "+item.device).bold()
                                    Text(item.date.formatted()+" · "+duration([item])).font(.caption)
                                    if let note = item.note,!note.isEmpty { Text(note).foregroundStyle(.secondary) }
                                }
                            }
                        }.navigationTitle(title).toolbar(.hidden,for:.tabBar)
                    } label: {
                        LabeledContent { Text(duration(games)) } label: { VStack(alignment:.leading) { Text(title); Text(Set(games.map(\.platform)).sorted().joined(separator:" · ")).font(.caption).foregroundStyle(.secondary) } }
                    }
                }
            }
        }.navigationTitle(fixedWeek ? "我的七天":"游玩统计").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    }
}

struct AnnualPlayReport: View {
    @Environment(\.playlogAccent) private var accent
    @EnvironmentObject private var versionGroups: GameGroupsModel
    @EnvironmentObject private var personal: PlayerJournalModel
    let rows: [Session]
    let identityRows: [Session]
    @State private var year = Calendar.current.component(.year,from:.now)
    private let calendar = Calendar.current
    var body: some View {
        let start = calendar.date(from:DateComponents(year:year,month:1,day:1)) ?? .now
        let stop = calendar.date(byAdding:.year,value:1,to:start) ?? start
        let a=Int(start.timeIntervalSince1970),b=Int(stop.timeIntervalSince1970)
        let count=calendar.dateComponents([.day],from:start,to:stop).day ?? 365
        let days=daily(rows,count:count,ending:stop.addingTimeInterval(-1))
        let months=(1...12).map {month in days.filter{calendar.component(.month,from:$0.id)==month}.reduce(0){$0+$1.seconds}}
        let clipped=rows.compactMap {row -> Session? in
            var r=row;r.start=max(a,row.start);r.end=min(b,row.end)
            return r.end>r.start ? r:nil
        }
        let identity=GameIdentity(identityRows,links:versionGroups.snapshot.groups)
        let groups=identity.groups(clipped)
        let ranking=groups.sorted{playedSeconds($0.value)>playedSeconds($1.value)}
        let peak=max(1,months.max() ?? 0)
        let completions=personal.profiles(for:identityRows).filter {if let t=$0.completedAt {return t>=a && t<b};return false}
        let active=days.filter{$0.seconds>0}.count
        let streak=days.reduce((current:0,best:0)){acc,day in let current=day.seconds>0 ? acc.current+1:0;return (current,max(acc.best,current))}.best
        List {
            Section {
                HStack {
                    Button { year=max(1970,year-1) } label:{Image(systemName:"chevron.left")}
                    Spacer();Text("\(year) 年").font(.title2.bold()).monospacedDigit();Spacer()
                    Button { year+=1 } label:{Image(systemName:"chevron.right")}.disabled(year>=calendar.component(.year,from:.now))
                }.buttonStyle(.borderless)
                Text(duration(clipped)).font(.largeTitle.bold())
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:12) {
                    LabeledContent("活跃天数",value:String(active))
                    LabeledContent("游戏",value:String(groups.count))
                    LabeledContent("场次",value:String(clipped.count))
                    LabeledContent("通关档案",value:String(completions.count))
                    LabeledContent("最长连续天数",value:String(streak))
                    LabeledContent("最长单场",value:shortTime(clipped.map{$0.end-$0.start}.max() ?? 0))
                }.font(.subheadline)
                HStack(alignment:.bottom,spacing:4) {
                    ForEach(0..<12,id:\.self) {i in
                        VStack {
                            RoundedRectangle(cornerRadius:4).fill(accent.opacity(months[i]>0 ? 0.95:0.15)).frame(height:4+80*CGFloat(months[i])/CGFloat(peak))
                            Text(String(i+1)).font(.caption2)
                        }.frame(maxWidth:.infinity).accessibilityLabel("\(i+1)月，"+shortTime(months[i]))
                    }
                }.frame(height:110,alignment:.bottom)
            } footer: {Text("只统计实际记录，重叠时间只计一次。未记录的历史不从平台累计时长倒推。")}
            AnnualCard(year:year,active:active,games:groups.count,months:months).id(year)
            Section {
                NavigationLink {
                    List {
                        ForEach(ranking.map { $0.key },id:\.self) {key in
                            let items=groups[key] ?? []
                            NavigationLink {
                                List(items) {row in
                                    LabeledContent(row.date.formatted(date:.abbreviated,time:.shortened),value:duration([row]))
                                }.navigationTitle(identity.title(items)).navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
                            } label:{LabeledContent(identity.title(items),value:duration(items))}
                        }
                    }.navigationTitle("年度游戏排行").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
                } label:{Label("年度游戏排行 · \(ranking.count) 款",systemImage:"chart.bar.xaxis")}
                NavigationLink {
                    ScrollView {
                        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:4),count:14),spacing:4) {
                            ForEach(days) {d in RoundedRectangle(cornerRadius:3).fill(accent.opacity(d.seconds==0 ? 0.07:min(1,0.15+Double(d.seconds)/14400))).frame(height:20).accessibilityLabel(d.id.formatted(date:.abbreviated,time:.omitted)+"，"+shortTime(d.seconds))}
                        }.padding()
                    }.navigationTitle("年度活动日历").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
                } label:{Label("活动日历",systemImage:"calendar")}
            }
        }.navigationTitle("年度游戏报告").toolbar(.hidden,for:.tabBar)
    }
}
