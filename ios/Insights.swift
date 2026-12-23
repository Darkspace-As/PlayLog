import SwiftUI

struct WeeklySummary: View {
    @Environment(\.playlogLayout) private var layout
    @Environment(\.playlogAccent) private var accent
    let rows: [Session]
    let message: String
    var body: some View {
        let days = daily(rows,count:7)
        let peak = max(1,days.map(\.seconds).max() ?? 1)
        VStack(alignment:.leading,spacing:layout.dashboard ? PlayLogUI.tight : PlayLogUI.small) {
            ViewThatFits(in:.horizontal) {
                HStack {
                    Text("今日游玩").font(.subheadline.bold())
                    Spacer()
                    Text(message).font(.caption).foregroundStyle(layout.heroSecondary)
                }
                VStack(alignment:.leading,spacing:4) {
                    Text("今日游玩").font(.subheadline.bold())
                    Text(message).font(.caption).foregroundStyle(layout.heroSecondary)
                }
            }
            Text(shortTime(days.last?.seconds ?? 0))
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
        }.foregroundStyle(layout.heroInk)
    }
}

struct ActivityCalendar: View {
    @Environment(\.playlogAccent) private var accent
    let rows: [Session]
    @Binding var selected: Date
    @State private var showDatePicker = false
    @State private var draftDate = Date.now

    private let weekdays = ["一","二","三","四","五","六","日"]

    private func move(months: Int, calendar: Calendar, today: Date) {
        guard let month = calendar.dateInterval(of:.month,for:selected),
              let next = calendar.date(byAdding:.month,value:months,to:month.start),
              next <= today else { return }
        selected = next
    }

    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for:.now)
        let month = ActivityMonth(rows:rows,selected:selected,calendar:cal)
        let currentMonth = cal.isDate(selected,equalTo:today,toGranularity:.month)
        let sum=month.days.reduce(0){$0+$1.seconds}
        VStack(alignment:.leading,spacing:PlayLogUI.small) {
            HStack {
                Button { move(months:-1,calendar:cal,today:today) } label: {
                    Image(systemName:"chevron.left").frame(minWidth:44,minHeight:44)
                }.buttonStyle(.plain).accessibilityLabel("上个月").accessibilityIdentifier("footprint.previousMonth")
                Spacer(minLength:0)
                Button {
                    draftDate=min(selected,today)
                    showDatePicker=true
                } label: {
                    Label(selected.formatted(.dateTime.year().month(.wide)),systemImage:"calendar")
                        .font(.headline).foregroundStyle(accent)
                }.buttonStyle(.plain).accessibilityIdentifier("footprint.chooseDate")
                Spacer(minLength:0)
                Button { move(months:1,calendar:cal,today:today) } label: {
                    Image(systemName:"chevron.right").frame(minWidth:44,minHeight:44)
                }.buttonStyle(.plain).disabled(currentMonth).accessibilityLabel("下个月")
                    .accessibilityIdentifier("footprint.nextMonth")
            }
            Text("本月 \(sum/3600) 小时 \(sum%3600/60) 分 · \(month.days.filter{$0.seconds>0}.count) 天活跃")
                .font(.subheadline.bold())
            // A small fixed grid instead of a nested lazy grid and native date
            // picker in the List cell. Each cell has a unique absolute index.
            HStack(spacing:4) {
                ForEach(weekdays,id:\.self) { day in
                    Text(day).font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth:.infinity)
                }
            }
            ForEach(0..<month.weekCount,id:\.self) { week in
                HStack(spacing:4) {
                    ForEach(0..<7,id:\.self) { column in
                        if let day = month.day(at:week*7+column) {
                            Button { selected = day.id } label: {
                                Text(String(cal.component(.day,from:day.id))).font(.caption.bold())
                                    .frame(maxWidth:.infinity,minHeight:36)
                                    .background(accent.opacity(day.seconds == 0 ? 0.05 : min(0.55,0.15+Double(day.seconds)/36000)),in:.rect(cornerRadius:8))
                                    .overlay(RoundedRectangle(cornerRadius:8).stroke(cal.isDate(day.id,inSameDayAs:selected) ? accent : .clear,lineWidth:2))
                            }.buttonStyle(.plain).disabled(day.id > today)
                                .accessibilityLabel(day.id.formatted(date:.complete,time:.omitted))
                        } else {
                            Color.clear.frame(maxWidth:.infinity,minHeight:36).accessibilityHidden(true)
                        }
                    }
                }
            }
        }.padding(.vertical,PlayLogUI.small)
            .sheet(isPresented:$showDatePicker) {
                NavigationStack {
                    Form {
                        DatePicker("查看日期",selection:$draftDate,in:...today,displayedComponents:.date)
                            .datePickerStyle(.graphical)
                    }.navigationTitle("选择日期").navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement:.cancellationAction) { Button("取消"){showDatePicker=false} }
                            ToolbarItem(placement:.confirmationAction) {
                                Button("确定"){selected=cal.startOfDay(for:min(draftDate,today));showDatePicker=false}
                            }
                        }
                }
            }
    }
}

struct UsageBar: Identifiable {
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

/// Calculate each game's union of play intervals once, not inside the sort
/// comparator or again for every label. Equal totals have stable identity order.
struct ReportRanking:Identifiable {
    let id:String
    let title:String
    let rows:[Session]
    let seconds:Int
    let platforms:String
    static func make(_ groups:[String:[Session]],identity:GameIdentity)->[Self] {
        groups.compactMap { key,values -> Self? in
            let rows=values.filter(\.countsAsPlay)
            guard !rows.isEmpty else {return nil}
            return Self(id:key,title:identity.title(rows),rows:rows.sorted{$0.start>$1.start},
                seconds:playedSeconds(rows),platforms:Set(rows.map(\.platform)).sorted().joined(separator:" · "))
        }.sorted{$0.seconds==$1.seconds ? $0.id<$1.id : $0.seconds>$1.seconds}
    }
}

struct UsageReportInput:Equatable {
    let rows:[Session],identityRows:[Session]
    let links:[GameGroup]
    let range:Int
    let focus:Date?
    let platform:String
    let anchor:Date
    let calendar:Calendar
    private func bars(_ filtered: [Session]) -> [UsageBar] {
        let days = daily(filtered,count:range,ending:anchor,calendar:calendar)
        let width = max(1,range == 7 ? 1 : range / 6)
        return stride(from:0,to:days.count,by:width).compactMap { i in
            let group = days[i..<min(days.count,i+width)]
            guard let first = group.first, let last = group.last,
                  let stop = calendar.date(byAdding:.day,value:1,to:last.id) else { return nil }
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

    func sameChart(as other:UsageReportInput)->Bool {
        rows==other.rows && range==other.range && platform==other.platform &&
        anchor==other.anchor && calendar==other.calendar
    }
    func result()->UsageReportResult {
        let filtered=rows.filter{$0.countsAsPlay && (platform.isEmpty || $0.platform==platform)}
        let chart=bars(filtered)
        let subset=focus==nil ? chart:chart.filter{$0.id==focus}
        let sessions=clipped(filtered,subset)
        let identity=GameIdentity(identityRows.isEmpty ? rows:identityRows,links:links)
        let ranking=ReportRanking.make(identity.groups(sessions),identity:identity)
        return UsageReportResult(chart:chart,subset:subset,sessions:sessions.count,ranking:ranking)
    }
}
struct UsageReportResult {
    let chart:[UsageBar],subset:[UsageBar]
    let sessions:Int
    let ranking:[ReportRanking]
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

    @State private var loaded:UsageReportInput?
    @State private var result:UsageReportResult?
    private var input:UsageReportInput {
        UsageReportInput(rows:rows,identityRows:identityRows,links:versionGroups.snapshot.groups,
                         range:range,focus:focus,platform:platform,anchor:anchor,calendar:.current)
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
        let target=input
        let value=loaded==target ? result:nil
        let chart=value?.chart ?? ((loaded.map{target.sameChart(as:$0)} == true) ? result?.chart ?? [] : [])
        let subset=value?.subset ?? []
        let ranking=value?.ranking ?? []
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
                if value == nil {
                    ProgressView("正在整理游玩记录").frame(maxWidth:.infinity,alignment:.center)
                    if !chart.isEmpty {chartView(chart)}
                }else{
                VStack(alignment:.leading,spacing:10) {
                    if let first = subset.first, let last = subset.last {
                        Text(first.label+" – "+last.stop.addingTimeInterval(-1).formatted(.dateTime.month(.twoDigits).day(.twoDigits)))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Text(shortTime(subset.reduce(0){$0+$1.seconds})).font(.largeTitle.bold()).minimumScaleFactor(0.65)
                    Text("\(subset.reduce(0){$0+$1.active}) 天活跃 · \(ranking.count) 款游戏 · \(value?.sessions ?? 0) 场")
                        .font(.subheadline).foregroundStyle(.secondary)
                    chartView(chart)
                }.padding(.vertical,8)
                }
            } footer: {
                Text("每柱 \(range == 7 ? 1 : range/6) 天。轻点查看，再点取消。重叠时段只计一次。")
            }
            Section("游戏排行") {
                if value != nil && ranking.isEmpty { Text("这段时间没有游玩记录").foregroundStyle(.secondary) }
                ForEach(ranking) { rank in
                    let games = rank.rows
                    let title = rank.title
                    NavigationLink {
                        List {
                            LabeledContent("区间时长",value:shortTime(rank.seconds))
                            ForEach(games) { item in
                                VStack(alignment:.leading,spacing:5) {
                                    Text(item.platform+" · "+item.device).bold()
                                    Text(item.date.formatted()+" · "+duration([item])).font(.caption)
                                    if let note = item.note,!note.isEmpty { Text(note).foregroundStyle(.secondary) }
                                }
                            }
                        }.navigationTitle(title).toolbar(.hidden,for:.tabBar)
                    } label: {
                        LabeledContent { Text(shortTime(rank.seconds)).monospacedDigit() } label: { VStack(alignment:.leading) { Text(title); Text(rank.platforms).font(.caption).foregroundStyle(.secondary) } }
                    }
                }
            }
        }.navigationTitle(fixedWeek ? "我的七天":"游玩统计").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
         .task(id:target) {
             let worker=Task.detached(priority:.userInitiated){target.result()}
             let next=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
             guard !Task.isCancelled,target==input else {return}
             loaded=target;result=next
         }
    }
}

struct AnnualReportInput:Equatable {
    let rows:[Session],identityRows:[Session]
    let links:[GameGroup]
    let profiles:[PersonalProfile]
    let year:Int
    let calendar:Calendar
    func result()->AnnualReportResult {
        let start=calendar.date(from:DateComponents(year:year,month:1,day:1)) ?? .now
        let stop=calendar.date(byAdding:.year,value:1,to:start) ?? start
        let a=Int(start.timeIntervalSince1970),b=Int(stop.timeIntervalSince1970)
        let count=calendar.dateComponents([.day],from:start,to:stop).day ?? 365
        let days=daily(rows,count:count,ending:stop.addingTimeInterval(-1),calendar:calendar)
        var months=Array(repeating:0,count:12)
        for day in days {
            let index=calendar.component(.month,from:day.id)-1
            if months.indices.contains(index) {months[index]+=day.seconds}
        }
        let clipped=rows.filter(\.countsAsPlay).compactMap{row -> Session? in
            var r=row;r.start=max(a,row.start);r.end=min(b,row.end)
            return r.end>r.start ? r:nil
        }
        let identity=GameIdentity(identityRows,links:links)
        let ranking=ReportRanking.make(identity.groups(clipped),identity:identity)
        let profileIDs=Set(identityRows.map{PersonalIdentity($0)})
        let completions=profiles.filter{profileIDs.contains($0.identity)}.reduce(0){count,profile in
            count+profile.completionDates.filter{$0>=a && $0<b}.count
        }
        let streak=days.reduce((current:0,best:0)){acc,day in let current=day.seconds>0 ? acc.current+1:0;return (current,max(acc.best,current))}.best
        return AnnualReportResult(days:days,months:months,ranking:ranking,seconds:days.reduce(0){$0+$1.seconds},
            active:days.filter{$0.seconds>0}.count,sessions:clipped.count,completions:completions,
            streak:streak,longest:clipped.map{$0.end-$0.start}.max() ?? 0)
    }
}
struct AnnualReportResult {
    let days:[PlayDay],months:[Int],ranking:[ReportRanking]
    let seconds:Int,active:Int,sessions:Int,completions:Int,streak:Int,longest:Int
}

struct AnnualPlayReport: View {
    @Environment(\.playlogAccent) private var accent
    @Environment(\.dynamicTypeSize) private var type
    @EnvironmentObject private var versionGroups: GameGroupsModel
    @EnvironmentObject private var personal: PlayerJournalModel
    let rows: [Session]
    let identityRows: [Session]
    @State private var year = Calendar.current.component(.year,from:.now)
    @State private var loaded:AnnualReportInput?
    @State private var result:AnnualReportResult?
    private let calendar=Calendar.current
    private var input:AnnualReportInput {
        AnnualReportInput(rows:rows,identityRows:identityRows,links:versionGroups.snapshot.groups,
            profiles:personal.profiles,year:year,calendar:calendar)
    }
    var body:some View {
        let target=input
        let value=loaded==target ? result:nil
        let months=value?.months ?? Array(repeating:0,count:12)
        let ranking=value?.ranking ?? []
        let days=value?.days ?? []
        let peak=max(1,months.max() ?? 0)
        List {
            Section {
                HStack {
                    Button { year=max(1970,year-1) } label:{Image(systemName:"chevron.left")}
                    Spacer();Text("\(year) 年").font(.title2.bold()).monospacedDigit();Spacer()
                    Button { year+=1 } label:{Image(systemName:"chevron.right")}.disabled(year>=calendar.component(.year,from:.now))
                }.buttonStyle(.borderless)
                if let value {
                Text(shortTime(value.seconds)).font(.largeTitle.bold())
                LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:type.isAccessibilitySize ? 1:2),spacing:12) {
                    LabeledContent("活跃天数",value:String(value.active))
                    LabeledContent("游戏",value:String(ranking.count))
                    LabeledContent("场次",value:String(value.sessions))
                    LabeledContent("通关次数",value:String(value.completions))
                    LabeledContent("最长连续天数",value:String(value.streak))
                    LabeledContent("最长单场",value:shortTime(value.longest))
                }.font(.subheadline)
                HStack(alignment:.bottom,spacing:4) {
                    ForEach(0..<12,id:\.self) {i in
                        VStack {
                            RoundedRectangle(cornerRadius:4).fill(accent.opacity(months[i]>0 ? 0.95:0.15)).frame(height:4+80*CGFloat(months[i])/CGFloat(peak))
                            Text(String(i+1)).font(.caption2)
                        }.frame(maxWidth:.infinity).accessibilityLabel("\(i+1)月，"+shortTime(months[i]))
                    }
                }.frame(height:110,alignment:.bottom)
                }else{ProgressView("正在整理年度活动")}
            } footer: {Text("只统计实际记录，重叠时间只计一次。未记录的历史不从平台累计时长倒推。")}
            if let value {
            AnnualCard(year:year,active:value.active,games:ranking.count,months:months).id(year)
            Section {
                NavigationLink {
                    List {
                        ForEach(ranking) {rank in
                            let items=rank.rows
                            NavigationLink {
                                List(items) {row in
                                    LabeledContent(row.date.formatted(date:.abbreviated,time:.shortened),value:duration([row]))
                                }.navigationTitle(rank.title).navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
                            } label:{LabeledContent(rank.title,value:shortTime(rank.seconds))}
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
            }
        }.navigationTitle("年度游戏报告").toolbar(.hidden,for:.tabBar)
         .task(id:target) {
             let worker=Task.detached(priority:.userInitiated){target.result()}
             let next=await withTaskCancellationHandler(operation:{await worker.value},onCancel:{worker.cancel()})
             guard !Task.isCancelled,target==input else {return}
             loaded=target;result=next
         }
    }
}
