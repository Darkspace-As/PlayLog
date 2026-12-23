import SwiftUI
import UniformTypeIdentifiers

private final class ManifestTransport: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    static func load(_ url: URL) async throws -> Data {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        config.timeoutIntervalForResource = 12
        let delegate = ManifestTransport()
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let (stream, response) = try await session.bytes(from: url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ToolFailure.unavailable }
        var data = Data()
        for try await byte in stream {
            try Task.checkCancellation()
            guard data.count < 8192 else { throw ToolFailure.tooLarge }
            data.append(byte)
        }
        return data
    }

    static func file(_ url: URL) throws -> Data {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = Data()
        while let chunk = try handle.read(upToCount: 8193 - data.count), !chunk.isEmpty {
            data.append(chunk)
            if data.count > 8192 { throw ToolFailure.tooLarge }
        }
        return data
    }
}

private struct ToolNumbers: View {
    let app: ToolManifest
    let minutes, active: Int
    let backlog: Int?
    var body: some View {
        ForEach(app.cards, id: \.metric) { card in
            LabeledContent(card.label, value: card.metric == "library.backlog" ? (backlog.map { String($0)+" 款" } ?? "暂无数据") : card.metric == "week.minutes" ? "\(minutes) 分钟" : "\(active) 天")
                .monospacedDigit()
        }
    }
}

enum BundledTools {
    static let files = ["week","backlog","dashboard","footprint"]
    static let manifests: [ToolManifest] = files.compactMap { name in
        guard let url = Bundle.main.url(forResource:name,withExtension:"json"),
              let data = try? Data(contentsOf:url) else { return nil }
        return try? ToolManifest.parse(data)
    }
}

@MainActor struct ToolShelf: View {
    let rows: [Session]
    let home: Bool
    @EnvironmentObject private var personal: PlayerJournalModel
    @EnvironmentObject private var groups: GameGroupsModel
    @AppStorage private var bytes: Data
    @State private var calendarDay = Date()
    @State private var link = ""
    @State private var selecting = false
    @State private var request: Task<Void,Never>?
    @State private var preview: Preview?
    @State private var failure = ""
    @State private var removing: ToolInstall?
    @AppStorage private var favorites:Data
    @AppStorage private var recentlyOpened:Data
    @State private var search=""
    @State private var focused:String?
    @State private var showingDetail=false
    @State private var importSource:String?
    @Environment(\.dynamicTypeSize) private var fontSize
    private func ids(_ data:Data)->[String] {(try? JSONDecoder().decode([String].self,from:data)) ?? []}
    private func stored(_ ids:[String])->Data {(try? JSONEncoder().encode(ids)) ?? Data()}
    private func openTool(_ id:String) {
        focused=id
        showingDetail=true
        recentlyOpened=stored(Array(([id]+ids(recentlyOpened).filter{$0 != id}).prefix(8)))
    }
    private func favorite(_ id:String) {
        var list=ids(favorites)
        if list.contains(id) {list.removeAll{$0==id}} else {list.insert(id,at:0)}
        favorites=stored(list)
    }
    private func icon(_ app:ToolManifest)->some View {
        let background:Color=app.permissions.count==3 ? .purple : app.permissions.contains("library.backlog") ? .teal:.indigo
        let symbol=app.permissions.count==3 ? "square.grid.2x2.fill":app.permissions.contains("library.backlog") ? "bookmark.fill":"chart.bar.fill"
        return Image(systemName:symbol).font(.title3.bold()).foregroundStyle(.white)
            .frame(width:40,height:40).background(background.gradient,in:.rect(cornerRadius:12))
    }
    private func tiles(_ apps:[ToolInstall])->some View {
        let cols=Array(repeating:GridItem(.flexible(),spacing:9),count:fontSize.isAccessibilitySize ? 1:3)
        return LazyVGrid(columns:cols,spacing:9) {
            ForEach(apps) {row in
                Button {openTool(row.id)} label:{
                    VStack(alignment:.leading,spacing:8) {
                        HStack {
                            icon(row.app)
                            Spacer()
                            if ids(favorites).contains(row.id) {Image(systemName:"star.fill").font(.caption).foregroundStyle(.orange)}
                        }
                        Text(row.app.name).font(.caption.bold()).lineLimit(2).minimumScaleFactor(0.8)
                        Text(row.ready ? (row.pinned ? "已固定":"已开启"):(row.enabled ? "待授权":"已停用")).font(.caption2).foregroundStyle(.secondary)
                    }.padding(10).frame(maxWidth:.infinity,alignment:.leading).background(.background,in:.rect(cornerRadius:14))
                }.buttonStyle(.plain).accessibilityIdentifier("tool.installed."+row.id).contextMenu {Button(ids(favorites).contains(row.id) ? "取消收藏":"收藏"){favorite(row.id)}}
            }
        }.listRowInsets(EdgeInsets()).listRowBackground(Color.clear)
    }
    private func featured(_ app:ToolManifest, installed:ToolInstall?) -> some View {
        Button {
            if let installed { openTool(installed.id) }
            else {
                preview = Preview(app:app,source:"随游迹提供的内置清单",base:bytes)
                showingDetail = true
            }
        } label: {
            HStack(spacing:12) {
                icon(app)
                VStack(alignment:.leading,spacing:4) {
                    Text(app.name).font(.headline)
                    Text(app.permissionText).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text(installed == nil ? "预览" : (installed?.ready == true ? "打开" : "管理"))
                    .font(.subheadline.bold()).foregroundStyle(Color.accentColor)
                Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
            }.padding(.vertical,4).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("tool."+app.id)
    }

    @ViewBuilder private func directory(_ db:ToolRegistry)->some View {
        let matching=db.entries.filter{search.isEmpty || $0.app.name.localizedCaseInsensitiveContains(search) || $0.id.localizedCaseInsensitiveContains(search)}
        let saved=ids(favorites).compactMap{id in matching.first{$0.id==id}}
        let recents=ids(recentlyOpened).compactMap{id in matching.first{$0.id==id}}
        let bundled=BundledTools.manifests
        let catalog=bundled.filter{app in !db.entries.contains{$0.id==app.id} && (search.isEmpty || app.name.localizedCaseInsensitiveContains(search) || app.id.localizedCaseInsensitiveContains(search))}
        if let week = matching.first(where:{$0.id=="demo.week"}) {
            Section("我的七天") { featured(week.app,installed:week) }
        }
        if !catalog.isEmpty {
            Section("内置小程序") {
                ForEach(catalog) { app in featured(app,installed:nil) }
            }
        }
        if bundled.count != BundledTools.files.count {
            Text("部分内置清单未能读取，已安装的小程序仍然保留。").font(.caption).foregroundStyle(.orange)
        }
        if !saved.isEmpty {Section("收藏的小程序"){tiles(saved)}}
        if !recents.isEmpty && search.isEmpty {Section("最近打开"){tiles(recents)}}
        if !matching.isEmpty {Section("已安装 · "+String(matching.count)){tiles(matching)}}
        if catalog.isEmpty && matching.isEmpty {Text("没有匹配的小程序").foregroundStyle(.secondary)}

    }
    private struct Preview {
        let app: ToolManifest
        let source: String
        let base: Data
    }

    init(scope: String, rows: [Session], home: Bool) {
        self.rows = rows
        self.home = home
        _favorites=AppStorage(wrappedValue:Data(),"tools.favorites."+scope)
        _recentlyOpened=AppStorage(wrappedValue:Data(),"tools.recent."+scope)
        _bytes = AppStorage(wrappedValue: Data(), "playlog.nativeTools.v1."+scope)
    }

    private func save(_ change: (inout [ToolInstall]) throws -> Void) {
        do {
            var registry = try ToolRegistry.read(bytes)
            try change(&registry.entries)
            bytes = try JSONEncoder().encode(registry)
            failure = ""
        } catch { failure = error.localizedDescription }
    }

    private func edit(_ row: ToolInstall, _ change: (inout ToolInstall) -> Void) {
        save { entries in
            guard let i = entries.firstIndex(of: row) else { throw ToolFailure.changed }
            change(&entries[i])
        }
    }

    private func prepare(source: String, load: @escaping () async throws -> Data) {
        request?.cancel()
        let base = bytes
        failure = ""
        preview = nil
        request = Task {
            do {
                let data = try await load()
                try Task.checkCancellation()
                let app = try ToolManifest.parse(data)
                guard base == bytes else { throw ToolFailure.changed }
                if let old = try ToolRegistry.read(base).entries.first(where: { $0.id == app.id }),
                   old.app.version >= app.version { throw ToolFailure.oldVersion }
                preview = Preview(app: app, source: source, base: base)
            } catch {
                if !Task.isCancelled { failure = error.localizedDescription }
            }
            if !Task.isCancelled { request = nil }
        }
    }

    private func install(_ item: Preview) {
        guard item.base == bytes else { failure = ToolFailure.changed.localizedDescription; preview = nil; return }
        save { entries in
            if let i = entries.firstIndex(where: { $0.id == item.app.id }) {
                try entries[i].update(item.app)
            } else { entries.append(ToolInstall(app: item.app)) }
        }
        if failure.isEmpty { preview = nil; link = "";openTool(item.app.id) }
    }

    @ViewBuilder private func importer(_ db: ToolRegistry) -> some View {
        if let item = preview {
            Section("安装预览 · 示例数据") {
                Text(item.source).font(.caption)
                Text("\(item.app.name) · \(item.app.id) · v\(item.app.version)")
                ToolNumbers(app: item.app, minutes: 285, active: 4, backlog: 12)
                if let old = db.entries.first(where: { $0.id == item.app.id }) {
                    Text("原版 v\(old.app.version) · \(old.app.permissionText)")
                    if !Set(item.app.permissions).isSubset(of: old.app.permissions) {
                        Text("更新后需要重新授权").foregroundStyle(.orange)
                    }
                }
                Text("申请读取 " + item.app.permissionText)
                Text("上方为示例。安装后还需启用并允许读取，才显示你的档案数据。").font(.caption).foregroundStyle(.secondary)
                Text("请核对来源。相同 ID 不能证明作者身份。").font(.caption)
                Button(db.entries.contains(where: { $0.id == item.app.id }) ? "确认更新" : "确认安装") { install(item) }.accessibilityIdentifier("tool.install")
                Button("取消", role: .cancel) { showingDetail = false }
            }
        } else {
            Section("选择来源") {
                if importSource == nil {
                    Button {importSource="GitHub"} label:{Label("GitHub 链接",systemImage:"link")}
                    Button {importSource="文件";selecting=true} label:{Label("本机或网盘文件",systemImage:"doc")}
                } else if importSource == "GitHub" {
                TextField("公开 GitHub JSON 文件链接", text: $link)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().disabled(request != nil)
                Button("从链接预览") {
                    do {
                        let url = try ToolManifest.githubURL(link)
                        prepare(source: url.absoluteString) { try await ManifestTransport.load(url) }
                    } catch { failure = error.localizedDescription }
                }.disabled(link.isEmpty || request != nil)
                } else {
                    Button("选择 JSON 文件") { selecting = true }.disabled(request != nil)
                }
                if importSource != nil {Button("重新选择来源"){importSource=nil;link=""}.disabled(request != nil)}
                if request != nil { ProgressView("正在读取") }
                Text("仅支持 API 1，最多 8192 字节。不要粘贴令牌。私有仓库请下载后选择文件。").font(.caption)
            }
        }
    }

    @ViewBuilder private func tools(_ db: ToolRegistry, now: Date) -> some View {
        let entries = db.entries.filter { home ? ($0.pinned && $0.ready) : $0.id==focused }
        let grants = Set(entries.filter { $0.ready }.flatMap { $0.grant })
        let backlog: Int? = grants.contains("library.backlog") && personal.hasProfileSnapshot
            ? NextPlay.picks(rows,profiles:personal.profiles,identity:GameIdentity(rows,links:groups.snapshot.groups)).filter { $0.waiting }.count : nil
        let days = grants.contains(where: { $0.hasPrefix("week.") }) ? daily(rows, count: 7, ending: now) : []
        ForEach(entries) { row in
            Section(row.app.name) {
                if row.ready {
                    ToolNumbers(app: row.app, minutes: days.reduce(0) { $0 + $1.seconds } / 60,
                                active: days.filter { $0.seconds > 0 }.count, backlog: row.grant.contains("library.backlog") ? backlog : nil)
                }
                if !home {
                    Text("\(row.id) · v\(row.app.version)").font(.caption)
                    if !row.ready {
                        Label(row.enabled ? "允许读取后显示你的数据" : "先启用，再允许读取所列指标",systemImage:"info.circle")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Text("只读 · " + row.app.permissionText)
                    Button(ids(favorites).contains(row.id) ? "取消收藏":"收藏小程序"){favorite(row.id)}
                    Button(row.enabled ? "停用（保留授权）" : "启用") { edit(row) { $0.enabled.toggle() } }.accessibilityIdentifier("tool.enable")
                    if !row.grant.isEmpty {
                        Button("撤销授权") { edit(row) { $0.grant = [] } }.accessibilityIdentifier("tool.revoke")
                    } else if row.enabled {
                        Button("允许读取") { edit(row) { $0.grant = row.app.permissions } }.accessibilityIdentifier("tool.allow")
                    }
                    if row.ready || row.pinned {
                        Button(row.pinned ? "从首页移除" : "固定到首页") { edit(row) { $0.pinned.toggle() } }.accessibilityIdentifier("tool.pin")
                    }
                    Button("卸载", role: .destructive) { removing = row }
                }
            }
        }
    }

    var body: some View {
        content
            .onAppear { calendarDay = Date() }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in calendarDay = Date() }
    }

    private func detail(_ db:ToolRegistry) -> some View {
        let app = db.entries.first { $0.id == focused }?.app
        return List {
            if !failure.isEmpty { Text(failure).foregroundStyle(.orange) }
            if preview != nil { importer(db) }
            else if app != nil { tools(db,now:calendarDay) }
            else if focused != nil { Text("该小程序已移除。") }
            else { importer(db) }
        }.navigationTitle(preview?.app.name ?? app?.name ?? "导入小程序")
        .navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
        .fileImporter(isPresented: $selecting, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                prepare(source: url.lastPathComponent) {
                    try await Task.detached { try ManifestTransport.file(url) }.value
                }
            } catch { failure = error.localizedDescription }
        }
        .confirmationDialog("确认卸载？", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { row in
            Button("卸载", role: .destructive) {
                save { entries in
                    guard let index = entries.firstIndex(of: row) else { throw ToolFailure.changed }
                    entries.remove(at: index)
                }
                if failure.isEmpty {
                    favorites=stored(ids(favorites).filter{$0 != row.id})
                    recentlyOpened=stored(ids(recentlyOpened).filter{$0 != row.id})
                    showingDetail=false
                }
            }
        } message: { row in
            Text("移除「\(row.app.name)」及授权\(row.pinned ? "和首页卡片" : "")，保留游玩记录。")
        }
    }

    @ViewBuilder private var content: some View {
        if let db = try? ToolRegistry.read(bytes) {
            if home {
                tools(db, now: calendarDay)
            } else {
                List { directory(db) }
                    .navigationTitle("小程序").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
                    .searchable(text:$search,prompt:"搜索小程序")
                    .toolbar {ToolbarItem(placement:.topBarTrailing) {
                        Button {focused=nil;importSource=nil;showingDetail=true} label:{Label("导入",systemImage:"square.and.arrow.down")}
                    }}
                    .navigationDestination(isPresented:$showingDetail) { detail(db) }
                    .onChange(of:showingDetail) { _,open in
                        if !open {
                            request?.cancel()
                            request=nil
                            focused=nil
                            importSource=nil
                            preview=nil
                            removing=nil
                            failure=""
                        }
                    }
            }
        } else if !home {
            Text("小程序设置无法读取，已暂停使用并保留原数据。")
                .navigationTitle("小程序").toolbar(.hidden,for:.tabBar)
        }
    }
}
