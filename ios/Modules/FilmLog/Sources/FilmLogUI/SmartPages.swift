#if os(iOS)
import SwiftUI
import Charts
import FilmLogCore

@MainActor struct SmartCollectionsPage: View {
    @ObservedObject var model: LibraryModel
    @State private var kind: MediaKind?
    @State private var status: LibraryStatus?
    @State private var rating = 0
    @State private var tag: String?
    private var results: [LibraryEntry] {
        SmartFilmFilter(kind:kind,status:status,minimumRating:rating == 0 ? nil : rating,tag:tag).results(entries:model.entries,archive:model.personal,profile:model.profile)
    }
    var body: some View {
        List {
            Section("筛选") {
                Picker("类型",selection:$kind) {
                    Text("全部").tag(nil as MediaKind?)
                    ForEach([MediaKind.movie,.series,.anime],id:\.self) { Text($0.name).tag(Optional($0)) }
                }
                Picker("状态",selection:$status) {
                    Text("全部").tag(nil as LibraryStatus?)
                    Text("想看").tag(Optional(LibraryStatus.planned))
                    Text("在看").tag(Optional(LibraryStatus.watching))
                    Text("已看").tag(Optional(LibraryStatus.completed))
                    Text("搁置").tag(Optional(LibraryStatus.paused))
                    Text("弃看").tag(Optional(LibraryStatus.dropped))
                }
                Picker("最低评分",selection:$rating) {
                    Text("不限").tag(0)
                    ForEach(1...10,id:\.self) { Text("\($0) 分").tag($0) }
                }
                Picker("标签",selection:$tag) {
                    Text("全部").tag(nil as String?)
                    ForEach(model.personal.tagCounts.keys.sorted(),id:\.self) { Text($0).tag(Optional($0)) }
                }
            }
            Section("匹配作品 · \(results.count)") {
                if results.isEmpty { ContentUnavailableView("暂无匹配作品",systemImage:"line.3.horizontal.decrease.circle") }
                ForEach(results) { entry in
                    NavigationLink { WorkPage(model:model,item:entry.item) } label:{
                        HStack(spacing:12) { FilmPoster(item:entry.item).frame(width:48,height:72); Text(entry.item.title); Spacer(); if let value = model.personal.notes[entry.id]?.rating { Text("\(value)/10").font(.caption).foregroundStyle(.secondary) } }
                    }
                }
            }
        }.filmSurface().navigationTitle("智能筛选").toolbar(.hidden,for:.tabBar)
    }
}
@MainActor struct TagReportPage: View {
    @ObservedObject var model: LibraryModel
    private struct TagRow: Identifiable { var id: String { name }; let name: String; let count: Int }
    private var rows: [TagRow] {
        model.personal.tagCounts.map { TagRow(name:$0.key,count:$0.value) }.sorted { $0.count == $1.count ? $0.name < $1.name : $0.count > $1.count }
    }
    var body: some View {
        List {
            if rows.isEmpty { ContentUnavailableView("暂无标签",systemImage:"tag") }
            else {
                Section("标签分布") {
                    Chart(Array(rows.prefix(10))) { row in
                        BarMark(x:.value("作品数",row.count),y:.value("标签",row.name)).foregroundStyle(Color.accentColor)
                    }.frame(height:CGFloat(min(rows.count,10)*30+40))
                    Text("前十个标签；同一作品可属于多个标签。").font(.caption).foregroundStyle(.secondary)
                }
                Section("全部标签") {
                    ForEach(rows) { row in
                        NavigationLink {
                            List(SmartFilmFilter(tag:row.name).results(entries:model.entries,archive:model.personal,profile:model.profile)) { entry in
                                NavigationLink(entry.item.title) { WorkPage(model:model,item:entry.item) }
                            }.navigationTitle(row.name).toolbar(.hidden,for:.tabBar)
                        } label: { LabeledContent(row.name,value:"\(row.count) 部") }
                    }
                }
            }
        }.filmSurface().navigationTitle("标签分析").toolbar(.hidden,for:.tabBar)
    }
}
#endif
