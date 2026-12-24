#if os(iOS)
import SwiftUI
import FilmLogCore

// F0 interactive design sandbox. No production storage or network access.
public struct FilmLogPreviewRoot: View {
    @State private var entries = PreviewEntry.fixtures
    @State private var status: LibraryStatus = .completed
    @State private var query = ""
    @State private var showSearch = false
    @State private var showSettings = false
    @State private var showAdd = false
    @State private var title = ""
    @State private var kind: MediaKind = .movie
    @State private var displayList = false
    public init() {}

    public var body: some View {
        TabView {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        Text("交互原型 · 合成数据，不保存个人档案").font(.caption).foregroundStyle(.secondary)
                        Picker("观看状态", selection: $status) {
                            ForEach(LibraryStatus.allCases, id: \.self) { Text($0.label).tag($0) }
                        }.pickerStyle(.segmented)
                        let items = entries.filter { $0.status == status }
                        if items.isEmpty {
                            ContentUnavailableView("暂无作品", systemImage: "film", description: Text("通过添加按钮录入一部作品。"))
                        } else if displayList {
                            LazyVStack(spacing: 10) { ForEach(items) { entry in entryLink(entry, compact: true) } }
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100, maximum: 180), spacing: 12)], spacing: 18) {
                                ForEach(items) { entry in entryLink(entry, compact: false) }
                            }
                        }
                    }.padding(16)
                }
                .navigationTitle("片库")
                .toolbar {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Button { query = ""; showSearch = true } label: { Image(systemName: "magnifyingglass") }.accessibilityLabel("搜索与发现")
                        Menu {
                            Button(displayList ? "海报墙" : "紧凑列表") { displayList.toggle() }
                            Button("设置") { showSettings = true }
                        } label: { Image(systemName: "ellipsis.circle") }.accessibilityLabel("片库选项")
                        Button { title = ""; showAdd = true } label: { Image(systemName: "plus") }.accessibilityLabel("添加作品")
                    }
                }
            }.tabItem { Label("片库", systemImage: "film.stack") }
            NavigationStack {
                List(entries.filter { $0.status == .watching }) { entry in entryLink(entry, compact: true) }
                    .navigationTitle("追踪")
                    .overlay { if !entries.contains(where: { $0.status == .watching }) { ContentUnavailableView("暂无在看作品", systemImage: "calendar") } }
            }.tabItem { Label("追踪", systemImage: "calendar") }
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("智能片单 · 合成示例").font(.caption).foregroundStyle(.secondary)
                        ForEach([MediaKind.movie, .series, .anime], id: \.self) { category in
                            NavigationLink {
                                List(entries.filter { $0.kind == category }) { entry in entryLink(entry, compact: true) }.navigationTitle(category.label)
                            } label: {
                                VStack(alignment: .leading, spacing: 12) {
                                    HStack { Text(category.label).font(.title2.bold()); Spacer(); Text("\(entries.filter { $0.kind == category }.count) 部") }
                                    HStack(spacing: 8) { ForEach(Array(entries.filter { $0.kind == category }.prefix(3))) { entry in poster(entry).frame(width: 56) } }
                                }.padding(16).frame(maxWidth: .infinity, alignment: .leading)
                                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 18))
                            }.buttonStyle(.plain)
                        }
                    }.padding(16)
                }.navigationTitle("片单")
            }.tabItem { Label("片单", systemImage: "rectangle.stack") }
            NavigationStack {
                List {
                    Section("原型档案 · 非真实统计") {
                        LabeledContent("已看片库", value: "\(entries.filter { $0.status == .completed }.count) 部")
                        LabeledContent("在看片库", value: "\(entries.filter { $0.status == .watching }.count) 部")
                        LabeledContent("实际观看时长", value: "未知")
                    }
                    Section("管理") { Button("设置") { showSettings = true } }
                }.navigationTitle("档案")
            }.tabItem { Label("档案", systemImage: "chart.bar.xaxis") }
        }
        .tint(Color(red: 0.22, green: 0.65, blue: 0.82))
        .sheet(isPresented: $showSearch) {
            NavigationStack {
                List(entries.filter { query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) }) { entry in entryLink(entry, compact: true) }
                    .navigationTitle("发现与搜索")
                    .searchable(text: $query, prompt: "搜索原型作品")
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { showSearch = false } } }
                    .safeAreaInset(edge: .top) { Text("仅搜索本地合成作品，TMDB 未连接").font(.caption).padding(8) }
            }
        }
        .sheet(isPresented: $showSettings) {
            NavigationStack {
                List {
                    Section("第三方连接 · 尚未接入") { ForEach(["Jellyfin", "Plex", "Emby", "Trakt", "Simkl", "Bangumi"], id: \.self) { LabeledContent($0, value: "未连接") } }
                    Section("数据") { Text("原型不持久化，不同步，也不上传数据。") }
                }.navigationTitle("设置").toolbar { ToolbarItem(placement: .cancellationAction) { Button("完成") { showSettings = false } } }
            }
        }
        .sheet(isPresented: $showAdd) {
            NavigationStack {
                Form {
                    TextField("作品名称", text: $title)
                    Picker("类型", selection: $kind) { ForEach([MediaKind.movie, .series, .anime], id: \.self) { Text($0.label).tag($0) } }
                    Text("仅添加到当前预览会话，不写入数据库。").font(.caption)
                }.navigationTitle("添加原型作品").toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("取消") { showAdd = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("添加") { entries.append(PreviewEntry(title: title.trimmingCharacters(in: .whitespacesAndNewlines), kind: kind, status: status)); showAdd = false }
                            .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }

    private func entryLink(_ entry: PreviewEntry, compact: Bool) -> some View {
        NavigationLink {
            if let index = entries.firstIndex(where: { $0.id == entry.id }) {
                VStack(alignment: .leading, spacing: 20) {
                    poster(entry).frame(maxWidth: 180).frame(maxWidth: .infinity)
                    Text(entry.title).font(.largeTitle.bold())
                    Text(entry.kind.label).foregroundStyle(.secondary)
                    Picker("观看状态", selection: $entries[index].status) { ForEach(LibraryStatus.allCases, id: \.self) { Text($0.label).tag($0) } }
                    Text("观看日期与实际时长：未知").font(.subheadline).foregroundStyle(.secondary)
                    Spacer()
                }.padding(20).navigationTitle("作品详情").navigationBarTitleDisplayMode(.inline)
            }
        } label: {
            if compact {
                HStack(spacing: 12) { poster(entry).frame(width: 60); VStack(alignment: .leading) { Text(entry.title).font(.headline); Text(entry.kind.label).font(.caption).foregroundStyle(.secondary) }; Spacer() }
            } else {
                VStack(alignment: .leading, spacing: 5) { poster(entry); Text(entry.title).font(.subheadline.weight(.semibold)).lineLimit(2); Text(entry.status.label).font(.caption).foregroundStyle(.secondary) }
            }
        }.buttonStyle(.plain)
    }
    private func poster(_ entry: PreviewEntry) -> some View {
        let color: Color = entry.kind == .movie ? .indigo : entry.kind == .series ? .teal : .purple
        return RoundedRectangle(cornerRadius: 9).fill(LinearGradient(colors: [color, color.opacity(0.42), .black], startPoint: .topLeading, endPoint: .bottomTrailing))
            .aspectRatio(2.0/3.0, contentMode: .fit)
            .overlay { Image(systemName: entry.kind == .anime ? "sparkles.tv" : "film").font(.title2).foregroundStyle(.white.opacity(0.8)) }
            .accessibilityHidden(true)
    }
}

private struct PreviewEntry: Identifiable {
    let id = UUID()
    let title: String
    let kind: MediaKind
    var status: LibraryStatus
    static var fixtures: [Self] { [
        .init(title: "远星来信", kind: .movie, status: .completed), .init(title: "雾港纪事", kind: .series, status: .completed),
        .init(title: "云端邮局", kind: .anime, status: .completed), .init(title: "静海航线", kind: .movie, status: .completed),
        .init(title: "午夜回声", kind: .series, status: .completed), .init(title: "四季列车", kind: .anime, status: .completed),
        .init(title: "暮色信号", kind: .series, status: .watching), .init(title: "风之地图", kind: .anime, status: .planned)
    ] }
}
private extension LibraryStatus {
    var label: String { switch self { case .planned: "想看"; case .watching: "在看"; case .completed: "已看"; case .paused: "搁置"; case .dropped: "弃看" } }
}
private extension MediaKind {
    var label: String { switch self { case .movie: "电影"; case .series: "剧集"; case .anime: "动漫" } }
}
#endif
