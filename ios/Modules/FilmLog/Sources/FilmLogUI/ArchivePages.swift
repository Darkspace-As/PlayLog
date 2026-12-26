#if os(iOS)
import SwiftUI
import FilmLogCore

@MainActor struct ArchiveReportPage: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.dynamicTypeSize) private var size
    @State private var anchor = Date()
    @State private var period = ArchivePeriod.month
    private var calendar: Calendar { .current }
    private var stats: ArchiveStats { ArchiveStats(events:model.events,profile:model.profile,period:period,anchor:anchor,calendar:calendar) }
    private var title: String {
        switch period { case .month: anchor.formatted(.dateTime.year().month(.wide)); case .year: anchor.formatted(.dateTime.year()); case .all: "全部时间" }
    }
    private var monthDays: [Date] {
        guard let interval = calendar.dateInterval(of:.month,for:anchor), let range = calendar.range(of:.day,in:.month,for:anchor) else { return [] }
        return range.compactMap { calendar.date(byAdding:.day,value:$0-1,to:interval.start) }
    }
    var body: some View {
        let stats = self.stats
        return ScrollView {
            VStack(alignment:.leading,spacing:22) {
                Picker("统计范围",selection:$period) { Text("月度").tag(ArchivePeriod.month); Text("年度").tag(ArchivePeriod.year); Text("全部").tag(ArchivePeriod.all) }.pickerStyle(.segmented)
                if period != .all { HStack { Button { shift(-1) } label:{ Image(systemName:"chevron.left") }.accessibilityLabel("上一周期"); Spacer(); Text(title).font(.title3.bold()); Spacer(); Button { shift(1) } label:{ Image(systemName:"chevron.right") }.disabled(isCurrent).accessibilityLabel("下一周期") }.buttonStyle(.bordered) }
                VStack(alignment:.leading,spacing:16) {
                    Text("观看记录").font(.subheadline).foregroundStyle(.secondary)
                    Text("\(stats.events.count)").font(.system(.largeTitle,design:.rounded).weight(.bold).monospacedDigit()).accessibilityIdentifier("film.report.count")
                    let layout = size.isAccessibilitySize
                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                        : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
                    layout {
                        metric("作品", stats.distinctWorks)
                        metric("电影记录", stats.movieEvents)
                        metric("剧集记录", stats.episodeEvents)
                        metric("活跃天数", stats.days.count)
                    }
                    LabeledContent("已知观看时长", value: stats.observedSeconds.map { "\($0 / 3600) 小时 \(($0 / 60) % 60) 分 \($0 % 60) 秒" } ?? "未知")
                    LabeledContent("期内同片或同集重复记录", value: "\(stats.repeatedTargets) 次")
                    Text("已知时长 \(stats.knownDurationEvents)/\(stats.events.count) 条 · 全档案未知日期 \(stats.undatedEvents) 条").font(.caption).foregroundStyle(.secondary)
                }.padding(20).frame(maxWidth:.infinity,alignment:.leading).background(.background,in:RoundedRectangle(cornerRadius:22))
                if period == .month { calendarGrid(stats: stats) }
                else if !stats.segments.isEmpty { timeline(stats.segments) }
                else { ContentUnavailableView("暂无有日期的记录", systemImage: "calendar") }
                NavigationLink { HistoryPage(events:stats.events,entries:model.entries) } label:{ HStack { Label("全部记录",systemImage:"clock"); Spacer(); Image(systemName:"chevron.right").font(.caption) }.padding(16).background(.background,in:RoundedRectangle(cornerRadius:16)) }.buttonStyle(.plain)
            }.padding(18)
        }.background(FilmSurface()).navigationTitle("观影统计").toolbar(.hidden,for:.tabBar)
    }
    private func timeline(_ rows: [ArchiveSegment]) -> some View {
        let peak = max(1, rows.map { $0.events.count }.max() ?? 0)
        return VStack(alignment: .leading, spacing: 16) {
            Text(period == .year ? "按月回顾" : "按年回顾").font(.title3.bold())
            ForEach(rows) { row in
                NavigationLink {
                    HistoryPage(events: row.events, entries: model.entries)
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(period == .year ? row.start.formatted(.dateTime.year().month(.wide)) : row.start.formatted(.dateTime.year()))
                            Spacer()
                            Text("\(row.events.count) 次").monospacedDigit()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }
                        ProgressView(value: Double(row.events.count), total: Double(peak)).accessibilityHidden(true)
                    }.padding(.vertical, 5).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }.padding(18).background(.background, in: RoundedRectangle(cornerRadius: 20))
    }
    private var isCurrent: Bool { calendar.isDate(anchor,equalTo:Date(),toGranularity:period == .year ? .year : .month) }
    private func shift(_ value: Int) { if let next = calendar.date(byAdding:period == .year ? .year : .month,value:value,to:anchor) { anchor = next } }
    private func metric(_ name: String,_ value: Int) -> some View { VStack(alignment:.leading,spacing:4) { Text("\(value)").font(.title2.bold().monospacedDigit()); Text(name).font(.caption).foregroundStyle(.secondary) }.frame(maxWidth:.infinity,alignment:.leading) }
    private func calendarGrid(stats: ArchiveStats) -> some View {
        let symbols = calendar.shortStandaloneWeekdaySymbols
        let offset = calendar.firstWeekday - 1
        let leading = monthDays.first.map { (calendar.component(.weekday,from:$0) - calendar.firstWeekday + 7) % 7 } ?? 0
        let cells = Array(repeating:GridItem(.flexible(minimum:0),spacing:4),count:7)
        return VStack(alignment:.leading,spacing:10) {
            Text("观影日历").font(.title3.bold())
            LazyVGrid(columns:cells,spacing:6) {
                ForEach(0..<7,id:\.self) { i in Text(symbols[(i+offset)%7]).font(.caption2).foregroundStyle(.secondary) }
                ForEach(0..<leading,id:\.self) { _ in Color.clear.frame(height:44).accessibilityHidden(true) }
                ForEach(monthDays,id:\.self) { day in
                    let records = stats.days.first { $0.date == day }?.events ?? []
                    if records.isEmpty { dayCell(day,records:records) }
                    else { NavigationLink { HistoryPage(events:records,entries:model.entries) } label:{ dayCell(day,records:records) }.buttonStyle(.plain) }
                }
            }
        }.padding(12).background(.background,in:RoundedRectangle(cornerRadius:20))
    }
    private func dayCell(_ day: Date,records: [WatchEvent]) -> some View {
        let item = records.first.flatMap { event in model.entries.first { $0.id == event.target.work }?.item }
        return ZStack {
            RoundedRectangle(cornerRadius:8).fill(records.isEmpty ? Color.secondary.opacity(0.07) : Color.accentColor.opacity(0.18))
            if let item { FilmPoster(item:item).frame(maxWidth:.infinity,maxHeight:.infinity).overlay(Color.black.opacity(0.35)).clipped() }
            VStack(spacing:2) { Text("\(calendar.component(.day,from:day))").font(.caption.bold()); if !records.isEmpty { Text("\(records.count)次").font(.caption2).lineLimit(1) } }.foregroundStyle(item == nil ? Color.primary : Color.white)
        }.frame(height:58).clipShape(RoundedRectangle(cornerRadius:8)).accessibilityLabel("\(day.formatted(date:.abbreviated,time:.omitted))，\(records.count) 次观看")
    }
}
#endif
