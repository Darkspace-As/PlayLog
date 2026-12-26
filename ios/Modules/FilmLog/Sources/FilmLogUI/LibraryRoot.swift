#if os(iOS)
import SwiftUI
import Foundation
import Security
import FilmLogCore

enum FilmCredential {
    static let identity: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.darkspace.filmlog.tmdb", kSecAttrAccount as String: "read-token"]
    static func read() throws -> String? {
        var query = identity; query[kSecReturnData as String] = true; query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?; let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let bytes = result as? Data, let token = String(data: bytes, encoding: .utf8) else { throw FilmError.storage("keychain") }
        return token
    }
    static func save(_ input: String) throws {
        let token = input.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try TMDBSearch.request(query: "test", token: token) // validate locally, no request
        let data = Data(token.utf8)
        let status = SecItemUpdate(identity as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var query = identity; query[kSecValueData as String] = data; query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else { throw FilmError.storage("keychain") }
        } else if status != errSecSuccess { throw FilmError.storage("keychain") }
    }
    static func remove() throws {
        let status = SecItemDelete(identity as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw FilmError.storage("keychain") }
    }
}

enum DiagnosticCode: String {
    case logoutUnconfirmed = "Jellyfin 会话注销未确认"
    case historyChoiceSaved = "观影版本已切换", historyChoiceFailed = "观影版本切换失败"
    case mergeSaved = "已合并影视备份", mergeFailed = "备份合并未完成"
    case restoreSaved = "影视档案已恢复", restoreFailed = "恢复已拒绝或未完成"
    case cacheCleared = "海报缓存已清空"
    case backupSaved = "备份已导出", backupFailed = "备份未完成"
    case importSaved = "历史导入完成", importFailed = "历史导入失败"
    case snapshotsSaved = "服务器状态已处理", syncFailed = "来源读取或保存失败"
    case archiveLoaded = "档案读取成功", archiveFailed = "档案读取失败"
    case librarySaved = "片库保存成功", libraryFailed = "片库保存失败"
    case recordSaved = "观影记录保存成功", recordFailed = "观影记录保存失败"
    case refreshFailed = "档案刷新失败", searchSucceeded = "影视搜索成功", searchFailed = "影视搜索失败"
    case searchAuthorization = "影视接口未授权", searchLimited = "影视接口限流"
}
struct DiagnosticEntry: Identifiable {
    let id = UUID()
    let date = Date()
    let code: DiagnosticCode
}

@MainActor final class LibraryModel: ObservableObject {
    @Published private(set) var entries: [LibraryEntry] = []
    @Published private(set) var historyConflicts: [WatchEvent] = []
    @Published private(set) var events: [WatchEvent] = []
    @Published private(set) var ready = false
    @Published private(set) var busy = false
    @Published var errorMessage: String?
    @Published private(set) var diagnostics: [DiagnosticEntry] = []
    func log(_ code: DiagnosticCode) {
        diagnostics.insert(DiagnosticEntry(code: code), at: 0)
        if diagnostics.count > 100 { diagnostics.removeLast(diagnostics.count - 100) }
    }
    private let directory: URL?
    private(set) var databaseURL: URL?
    @Published private(set) var cloudConflicts = 0
    func refreshCloudCount() async {
        guard let databaseURL else { return }
        if let count = try? await FilmLogCloud.conflictCount(databaseURL: databaseURL) { cloudConflicts = count }
    }
    private var cloudRefreshPending = false
    func reloadCloudChanges() async {
        guard !busy else { cloudRefreshPending = true; return }
        cloudRefreshPending = false
        await load()
    }
    func finishPendingRefresh() async {
        if cloudRefreshPending { await reloadCloudChanges() }
    }
    private var store: FilmStore?
    let simkl: SimklConnection
    func checkSimkl(_ cursor: SimklCursor, account: Int64) async throws {
        guard let store, ready else { throw FilmError.invalid }
        try await store.checkSimklCursor(cursor, account: account, profile: profile)
    }
    func previewSimkl(_ batch: SimklBatch) async throws -> SimklPreview {
        guard let store, ready else { throw FilmError.invalid }
        return try await store.previewSimkl(batch, profile: profile)
    }
    func commitSimkl(_ preview: SimklPreview, account: Int64, changes: Set<UUID>,
                     skip: Bool) async throws -> SimklCursor {
        guard let store, ready, !busy else { throw FilmError.invalid }
        busy = true
        defer { busy = false }
        let result = try await store.commitSimkl(preview, profile: profile, account: account,
                                                selectedChanges: changes, allowSkipping: skip)
        log(.importSaved)
        do { try await refresh() }
        catch {
            log(.refreshFailed)
            ready = false
            errorMessage = "片库已更新，请重新读取档案。"
        }
        return result
    }
    @Published private(set) var snapshots: [StateSnapshot] = []
    func previewSnapshots(_ batch: ServerSnapshotReader.Batch) async throws -> ServerSnapshotReader.Preview {
        guard ready, let store, batch.source.profile == profile else { throw FilmError.invalid }
        return try await store.previewServerSnapshots(batch)
    }
    func saveSnapshots(_ batch: ServerSnapshotReader.Batch, expected: [StateSnapshot]) async throws -> ServerSnapshotReader.Preview {
        guard ready, !busy, let store, batch.source.profile == profile else { throw FilmError.invalid }
        busy = true; defer { busy = false }
        let result = try await store.saveServerSnapshots(batch, expected: expected)
        log(.snapshotsSaved)
        do { snapshots = try await store.serverSnapshots(profile: profile) }
        catch { log(.refreshFailed); errorMessage = "状态已保存，请重新读取档案。" }
        return result
    }
    func traktProgress() async throws -> TraktProgressBook {
        guard ready, let store else { throw FilmError.invalid }
        return try await store.traktProgress(profile: profile)
    }
    func forgetProgress(_ item: TraktProgress, expected: TraktProgressBook) async throws {
        guard ready, !busy, let store, item.source.profile == profile else { throw FilmError.invalid }
        busy = true
        defer { busy = false }
        try await store.forgetTraktProgress(item.source, expected: expected)
    }
    func importTrackedTrakt(_ selection: TraktSelection, confirmOverlap: Bool,
                            allowSkipping: Bool) async throws -> TraktCommit {
        guard ready, !busy, let store else { throw FilmError.invalid }
        busy = true
        defer { busy = false }
        let result: TraktCommit
        do {
            result = try await store.commitTrackedTrakt(selection, profile: profile,
                                                        confirmOverlap: confirmOverlap, allowSkipping: allowSkipping)
            log(.importSaved)
            if result.savedProgress == nil { log(.syncFailed) }
        } catch { log(.importFailed); throw error }
        do { try await refresh() } catch {
            log(.refreshFailed)
            ready = false
            errorMessage = "已确认本次读取，请重新打开档案。"
        }
        return result
    }
    func previewTrakt(_ batch: TraktHistorySync.Batch) async throws -> TraktSelection {
        guard ready, let store, batch.source.profile == profile else { throw FilmError.invalid }
        return try await store.previewTraktHistory(batch)
    }
    func importTrakt(_ selection: TraktSelection, confirmOverlap: Bool) async throws -> [ImportResult] {
        guard ready, !busy, let store else { throw FilmError.invalid }
        busy = true; defer { busy = false }
        let result: [ImportResult]
        do { result = try await store.importTraktHistory(selection, profile: profile, confirmOverlap: confirmOverlap); log(.importSaved) }
        catch { log(.importFailed); throw error }
        do { try await refresh() } catch { errorMessage = "已导入，请重新读取档案。" }
        return result
    }
    func preferConflict(_ candidate: WatchEvent, over current: WatchEvent) async throws {
        guard ready, !busy, let store else { throw FilmError.invalid }
        busy = true
        defer { busy = false }
        do { try await store.preferConflict(candidate, over: current, profile: profile) }
        catch { log(.historyChoiceFailed); throw error }
        log(.historyChoiceSaved)
        do { try await refresh() }
        catch {
            log(.refreshFailed)
            ready = false
            errorMessage = "版本已切换，请重新读取档案。"
        }
    }
    func hasArchiveData() async throws -> Bool {
        guard ready, let store else { throw FilmError.invalid }
        return try await store.hasArchiveData()
    }

    func backupInventory() async throws -> FilmBackupInventory {
        guard ready, let store else { throw FilmError.invalid }
        return try await store.backupInventory()
    }

    func pairedForCloud() async throws -> Bool {
        guard ready, let store else { throw FilmError.invalid }
        return try await store.pairedForCloud()
    }

    func previewMerge(_ plan: FilmRestorePlan) async throws -> FilmMergePreview {
        guard ready, !busy, let store else { throw FilmError.invalid }
        return try await store.previewMerge(plan, profile: profile)
    }

    func commitMerge(_ preview: FilmMergePreview) async throws {
        guard ready, !busy, let store else { throw FilmError.invalid }
        busy = true
        defer { busy = false }
        do { try await store.commitMerge(preview, profile: profile) }
        catch { log(.mergeFailed); throw error }
        log(.mergeSaved)
        do { try await refresh() }
        catch {
            ready = false
            log(.refreshFailed)
            errorMessage = "已合并，请重新读取档案。"
        }
    }

    func restore(_ plan: FilmRestorePlan) async throws {
        guard ready, !busy, let store else { throw FilmError.invalid }
        busy = true
        defer { busy = false }
        do { try await store.restoreIntoEmptyArchive(plan, profile: profile) }
        catch { log(.restoreFailed); throw error }
        log(.restoreSaved)
        do { try await refresh() }
        catch {
            ready = false
            log(.refreshFailed)
            errorMessage = "档案已恢复，请重新读取。"
        }
    }
    func makeBackup() async throws -> URL {
        guard ready, !busy, let store else { throw FilmError.invalid }
        busy = true; defer { busy = false }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("FilmLog-" + UUID().uuidString + ".sqlite")
        try await store.exportBackup(to: url)
        return url
    }
    func importHistory(_ data: Data, connection: UUID, csv: Bool = false) async throws -> [ImportResult] {
        guard ready, !busy, let store else { throw FilmError.invalid }
        busy = true; defer { busy = false }
        let result: [ImportResult]
        do { result = try await store.importHistoryJSON(data,profile:profile,connection:connection,csv:csv); log(.importSaved) }
        catch { log(.importFailed); throw error }
        do { try await refresh() } catch { log(.refreshFailed); errorMessage = "导入已保存，请重新读取档案。" }
        return result
    }
    @Published private(set) var personal = PersonalArchive()
    func savePersonal(_ draft: PersonalArchive) async -> Bool {
        guard ready, !busy, let store else { return false }
        busy = true; defer { busy = false }
        do {
            try await store.savePersonalArchive(draft,profile:profile,expectedRevision:draft.revision)
            personal = try await store.personalArchive(profile:profile)
            return true
        } catch { errorMessage = "保存失败或档案已更新，请重新打开编辑页面。"; return false }
    }
    // Reserved local profile; cloud profile identity will require a separate migration contract.
    static let localProfile = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
    let profile = LibraryModel.localProfile
    init(directory: URL?) {
        self.directory = directory
        simkl = SimklConnection(profile: profile, directory: directory)
    }
    func load() async {
        guard !busy else { return }; busy = true; defer { busy = false }
        do {
            if store == nil {
                let base: URL
                if let directory { base = directory }
                else { base = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true).appendingPathComponent("FilmLog", isDirectory: true) }
                try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
                let url = base.appendingPathComponent("film.sqlite")
                store = try FilmStore(url: url)
                databaseURL = url
            }
            try await refresh(); ready = true; log(.archiveLoaded)
        } catch { log(.archiveFailed); errorMessage = "无法读取影视档案，原有数据已保留。请重试。" }
    }
    private func refresh() async throws {
        guard let store else { throw FilmError.invalid }
        let newEntries = try await store.library(profile: profile), newEvents = try await store.events(profile: profile)
        let archive = try await store.personalArchive(profile:profile)
        let states = try await store.serverSnapshots(profile: profile)
        let disputed = try await store.historyConflicts(profile: profile)
        entries = newEntries
        events = newEvents
        personal = archive
        snapshots = states
        historyConflicts = disputed
    }
    func entry(for item: CatalogItem) -> LibraryEntry? { entries.first { $0.item.id == item.id } }
    func save(_ item: CatalogItem, status: LibraryStatus) async -> Bool {
        guard ready, !busy, let store else { return false }; busy = true; defer { busy = false }
        do { _ = try await store.save(item: item, status: status, profile: profile) }
        catch { log(.libraryFailed); errorMessage = "保存失败，原有档案未被覆盖。"; return false }
        log(.librarySaved)
        do { try await refresh() } catch { log(.refreshFailed); errorMessage = "已保存，但刷新失败，请重新读取档案。" }
        return true
    }
    func broadcasts() async throws -> [Broadcast] {
        guard ready, let store else { throw FilmError.invalid }
        let seasons = try await store.allSeasons(profile: profile)
        let followed = Set(entries.filter { $0.status == .watching || $0.status == .planned }.map(\.id))
        return Broadcast.schedule(seasons: seasons, profile: profile, followed: followed)
    }
    func addLocalEpisode(_ entry: LibraryEntry, season: Int, number: Int, title: String, airDate: String?) async throws {
        guard ready, !busy, let store, entry.profile == profile else { throw FilmError.invalid }
        busy = true
        defer { busy = false }
        try await store.addLocalEpisode(work: entry.id, profile: profile, season: season, number: number,
                                        title: title, airDate: airDate)
    }
    func editAirDate(_ entry: LibraryEntry, expected: StoredEpisode, day: String?) async throws -> StoredEpisode {
        guard ready, !busy, let store, entry.profile == profile else { throw FilmError.invalid }
        busy = true
        defer { busy = false }
        return try await store.updateLocalAirDate(work: entry.id, profile: profile, expected: expected, airDate: day)
    }
    func cachedSeasons(_ entry: LibraryEntry) async throws -> [StoredSeason] {
        guard let store, entry.profile == profile else { throw FilmError.invalid }; return try await store.seasons(work:entry.id,profile:profile)
    }
    func cacheSeason(_ remote: RemoteSeason, entry: LibraryEntry, seriesID: Int64, at date: Date) async throws -> StoredSeason {
        guard let store, entry.profile == profile else { throw FilmError.invalid }; return try await store.cacheSeason(remote,work:entry.id,profile:profile,seriesID:seriesID,at:date)
    }
    func recordEpisode(_ entry: LibraryEntry, episode: UUID, date: Date, eventID: UUID, details: ViewingDetails) async -> Bool {
        guard ready, !busy, let store, entry.profile == profile else { return false }; busy = true; defer { busy = false }
        do { try await store.recordEpisodeWatch(work:entry.id,episode:episode,profile:profile,watchedAt:date,eventID:eventID,observedSeconds:details.seconds,diary:details.note) }
        catch { log(.recordFailed); errorMessage = "单集记录保存失败，请重试。"; return false }
        log(.recordSaved); do { try await refresh() } catch { log(.refreshFailed); errorMessage = "已保存，请重新读取档案。" }; return true
    }
    func record(_ entry: LibraryEntry, date: Date, eventID: UUID, details: ViewingDetails) async -> Bool {
        guard ready, !busy, let store else { return false }; busy = true; defer { busy = false }
        do { try await store.recordMovieWatch(entryID: entry.id, profile: profile, watchedAt: date, eventID: eventID, observedSeconds: details.seconds, diary: details.note) }
        catch { log(.recordFailed); errorMessage = "记录保存失败，请重试。"; return false }
        log(.recordSaved)
        do { try await refresh() } catch { log(.refreshFailed); errorMessage = "已保存，但刷新失败，请重新读取档案。" }
        return true
    }
}

extension FilmTheme {
    var label: String { switch self { case .midnight: "午夜靛蓝"; case .ocean: "深海青"; case .violet: "暮光紫"; case .jade: "翡翠绿"; case .amber: "琥珀胶片"; case .rose: "玫瑰红"; case .graphite: "石墨灰"; case .sky: "晴空蓝"; case .cinema: "影院金"; case .paper: "暖白纸" } }
    var tint: Color { switch self { case .midnight: Color(red: 0.39,green: 0.43,blue: 0.94); case .ocean: .teal; case .violet: .purple; case .jade: .green; case .amber: .orange; case .rose: .pink; case .graphite: .gray; case .sky: .blue; case .cinema: Color(red: 0.75,green: 0.53,blue: 0.21); case .paper: .brown } }
}
private extension FilmAppearance {
    var label: String { switch self { case .system: "跟随系统"; case .light: "浅色"; case .dark: "深色" } }
    var scheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } }
}
extension LibraryStatus {
    var name: String { switch self { case .planned: "想看"; case .watching: "在看"; case .completed: "已看"; case .paused: "搁置"; case .dropped: "弃看" } }
}
extension MediaKind {
    var name: String { switch self { case .movie: "电影"; case .series: "剧集"; case .anime: "动漫" } }
}

/// Independent root. DevHost omits the switch action.
@MainActor public struct FilmLogRoot: View {
    @StateObject private var model: LibraryModel
    @AppStorage("FilmLog.theme") private var theme = FilmTheme.midnight
    @AppStorage("FilmLog.appearance") private var appearance = FilmAppearance.system
    @AppStorage("FilmLog.compactLibrary") private var compact = false
    @AppStorage("FilmLog.minimizeBar") private var minimize = false
    @AppStorage("FilmLog.posterStyle") private var posterStyle = PosterLayout.gallery
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.scenePhase) private var phase
    @Environment(\.filmLogAutomaticRefreshAllowed) private var allowAutomatic
    @Environment(\.filmLogCloudSupported) private var supportsCloud
    @Environment(\.colorScheme) private var systemScheme
    @SceneStorage("FilmLog.status") private var status = LibraryStatus.completed
    @AppStorage("FilmLog.order") private var order = LibraryOrder.updated
    @State private var libraryQuery = ""
    @State private var mediaFilter: MediaKind?
    @SceneStorage("FilmLog.tab") private var tab = 0
    @State private var showSearch = false
    @State private var showManual = false
    private let requestSwitch: (() -> Void)?
    public init(presentSwitcher: (() -> Void)?) {
        self.init(directory: nil, requestSwitch: presentSwitcher)
    }
    public init(directory: URL? = nil, requestSwitch: (() -> Void)? = nil) {
        _model = StateObject(wrappedValue: LibraryModel(directory: directory)); self.requestSwitch = requestSwitch
    }
    public var body: some View {
        nativeTabs.tint(theme.tint).environment(\.colorScheme, appearance.scheme ?? systemScheme)
            .task { await model.load() }
            .task(id: model.ready && supportsCloud && phase == .active) {
                if model.ready && supportsCloud && phase == .active { await model.refreshCloudCount() }
            }
            .onReceive(NotificationCenter.default.publisher(for: FilmLogCloud.statusChanged)) { note in
                guard supportsCloud, phase == .active, let url = note.object as? URL,
                      url.standardizedFileURL == model.databaseURL?.standardizedFileURL else { return }
                Task { await model.refreshCloudCount() }
            }
            .onReceive(NotificationCenter.default.publisher(for: FilmLogCloud.changed)) { note in
                guard let url = note.object as? URL, url.standardizedFileURL == model.databaseURL?.standardizedFileURL else { return }
                Task { await model.reloadCloudChanges() }
            }
            .onChange(of: model.busy) { _, busy in
                if !busy { Task { await model.finishPendingRefresh() } }
            }
            .onChange(of: phase == .active && allowAutomatic, initial: true) { _, allowed in
                model.simkl.available = allowed
            }
            .onDisappear { model.simkl.available = false }
            .onAppear { model.simkl.available = phase == .active && allowAutomatic }
            .task(id: model.ready && phase == .active && allowAutomatic) {
                guard !Task.isCancelled, model.ready, phase == .active, allowAutomatic else { return }
                model.simkl.available = true
                await model.simkl.foreground(model)
            }
            .fullScreenCover(isPresented: $showSearch) { NavigationStack { SearchPage(model: model) }.tint(theme.tint).preferredColorScheme(appearance.scheme) }
            .sheet(isPresented: $showManual) { NavigationStack { ManualPage(model: model, defaultStatus: status) }.tint(theme.tint).preferredColorScheme(appearance.scheme) }
            .alert("FilmLog", isPresented: Binding(get: { phase == .active && model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })) { Button("确定", role: .cancel) { model.errorMessage = nil } } message: { Text(model.errorMessage ?? "") }
    }
    @ViewBuilder private var nativeTabs: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { tabs.tabBarMinimizeBehavior(minimize ? .onScrollDown : .never) }
        else { tabs }
        #else
        tabs
        #endif
    }
    private var tabs: some View {
        TabView(selection: $tab) {
            NavigationStack { libraryPage }.tabItem { Label("片库", systemImage: "film.stack") }.tag(0)
            NavigationStack { trackingPage }.tabItem { Label("追踪", systemImage: "calendar") }.tag(1)
            NavigationStack { collectionsPage }.tabItem { Label("片单", systemImage: "rectangle.stack") }.tag(2)
            NavigationStack { archivePage }.tabItem { Label("档案", systemImage: "chart.bar.xaxis") }.tag(3)
        }
    }
    @ViewBuilder private var statusPicker: some View {
        if dynamicType.isAccessibilitySize {
            Picker("观看状态", selection: $status) {
                ForEach(LibraryStatus.allCases, id: \.self) { item in Text(item.name).tag(item) }
            }.pickerStyle(.menu)
        } else {
            HStack(spacing: 10) {
                ForEach([LibraryStatus.completed, .watching, .planned], id: \.self) { item in
                    Button { status = item } label: { Text(item.name).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 10).background(status == item ? theme.tint.opacity(0.16) : Color.clear, in: Capsule()) }.buttonStyle(.plain).accessibilityAddTraits(status == item ? [.isSelected] : [])
                }
                Menu { ForEach([LibraryStatus.paused, .dropped], id: \.self) { item in Button(item.name) { status = item } } } label: { Image(systemName: "ellipsis.circle").font(.title2).frame(minWidth: 44, minHeight: 44) }.accessibilityLabel("其他观看状态")
            }
            if status == .paused || status == .dropped { Text(status.name).font(.headline) }
        }
    }
    private var libraryPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 4) { Text("我的片库").font(.title2.bold()); Text("\(model.entries.count) 部作品").font(.subheadline).foregroundStyle(.secondary) }
                    Spacer()
                    if let requestSwitch { Button(action: requestSwitch) { Image(systemName: "square.grid.2x2").frame(minWidth: 44, minHeight: 44) }.accessibilityLabel("切换应用").accessibilityIdentifier("shell.switch.film") }
                }
                statusPicker
                if !model.ready { if model.busy { ProgressView() } else { Button("重新读取档案") { Task { await model.load() } } } }
                else {
                    let entries = order.shelf(model.entries, profile: model.profile, archive: model.personal,
                                              status: status, kind: mediaFilter, query: libraryQuery)
                    if entries.isEmpty && (!libraryQuery.isEmpty || mediaFilter != nil) {
                        ContentUnavailableView {
                            Label("未找到匹配作品", systemImage: "line.3.horizontal.decrease.circle")
                        } description: { Text("试试其他片名或类型。") } actions: {
                            Button("重置筛选") { libraryQuery = ""; mediaFilter = nil }
                        }
                    } else { entryGrid(entries) }
                }
            }.padding(18)
        }.background(FilmSurface()).navigationTitle("FilmLog")
        .searchable(text: $libraryQuery, prompt: "搜索当前片库")
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Menu {
                    Picker("类型", selection: $mediaFilter) {
                        Text("全部类型").tag(nil as MediaKind?)
                        ForEach([MediaKind.movie, .series, .anime], id: \.self) { kind in
                            Text(kind.name).tag(Optional(kind))
                        }
                    }
                    Picker("排序", selection: $order) {
                        Text("最近更新").tag(LibraryOrder.updated)
                        Text("最近加入").tag(LibraryOrder.added)
                        Text("我的评分").tag(LibraryOrder.rating)
                        Text("标题").tag(LibraryOrder.title)
                    }
                } label: {
                    Image(systemName: mediaFilter == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }.accessibilityLabel("片库筛选与排序")
                Button { showSearch = true } label: { Image(systemName: "magnifyingglass") }.accessibilityLabel("搜索影视并加入")
                Menu { Button("搜索影视") { showSearch = true }; Button("离线手动添加") { showManual = true }.accessibilityIdentifier("film.library.offline"); Menu("显示方式") { ForEach(PosterLayout.allCases,id: \.self) { layout in Button { compact = layout == .list; posterStyle = layout } label: { Label(layout.title,systemImage:layout.icon) } } } } label: { Image(systemName: "plus.circle") }.accessibilityLabel("添加与显示方式").accessibilityIdentifier("film.library.options")
            }
        }
    }
    @ViewBuilder private func entryGrid(_ entries: [LibraryEntry]) -> some View {
        if entries.isEmpty { ContentUnavailableView { Label("暂无作品", systemImage: "film") } description: { Text("搜索影视并加入片库，或离线手动添加。") } actions: { Button("搜索影视") { showSearch = true }.buttonStyle(.borderedProminent).accessibilityIdentifier("film.library.emptySearch") } }
        else if compact || posterStyle == .list || dynamicType.isAccessibilitySize {
            LazyVStack(spacing: 14) { ForEach(entries) { entry in NavigationLink { WorkPage(model: model, item: entry.item) } label: { FilmRow(item: entry.item, status: entry.status) }.buttonStyle(.plain) } }
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: posterStyle.minimum, maximum: 250), spacing: 12)], spacing: 20) {
                ForEach(entries) { entry in NavigationLink { WorkPage(model: model, item: entry.item) } label: {
                    VStack(alignment: .leading, spacing: 6) { FilmPoster(item: entry.item); Text(entry.item.title).font(.subheadline.weight(.semibold)).lineLimit(2); Text([entry.item.kind.name, entry.item.year].compactMap{$0}.joined(separator:" · ")).font(.caption).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(.plain) }
            }
        }
    }
    private var trackingPage: some View {
        List {
            NavigationLink { BroadcastPage(model: model) } label: { Label("追剧与新番日历", systemImage: "calendar") }
                .accessibilityIdentifier("film.tracking.calendar")
            if model.entries.filter({ $0.status == .watching }).isEmpty { ContentUnavailableView("暂无在看作品", systemImage: "play.circle") }
            ForEach(model.entries.filter { $0.status == .watching }) { entry in NavigationLink { WorkPage(model: model, item: entry.item) } label: { FilmRow(item: entry.item, status: entry.status) } }
        }.filmSurface().navigationTitle("追踪")
    }
    private var collectionsPage: some View {
        ScrollView {
            VStack(spacing: 16) {
                let favorites = model.entries.filter { model.personal.notes[$0.id]?.favorite == true }
                NavigationLink {
                    ScrollView { entryGrid(favorites).padding(18) }.navigationTitle("我的收藏").toolbar(.hidden, for: .tabBar)
                } label: {
                    HStack { Label("我的收藏",systemImage:"heart.fill"); Spacer(); Text("\(favorites.count) 部"); Image(systemName:"chevron.right") }
                        .font(.headline).padding(16).background(.background,in:RoundedRectangle(cornerRadius:18))
                }.buttonStyle(.plain)
                ForEach([MediaKind.movie, .series, .anime], id: \.self) { kind in
                    let works = model.entries.filter { $0.item.kind == kind }
                    NavigationLink {
                        ScrollView { entryGrid(works).padding(18) }.navigationTitle(kind.name).toolbar(.hidden, for: .tabBar)
                    } label: {
                        VStack(alignment: .leading, spacing: 14) {
                            HStack { Text(kind.name).font(.title2.bold()); Spacer(); Text("\(works.count) 部").foregroundStyle(.secondary); Image(systemName: "chevron.right").font(.caption) }
                            if !works.isEmpty { HStack(spacing: 8) { ForEach(Array(works.prefix(3))) { entry in FilmPoster(item: entry.item).frame(maxWidth: 78) } } }
                        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(theme.tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 20))
                    }.buttonStyle(.plain)
                }
            }.padding(18)
        }.background(FilmSurface()).navigationTitle("片单").toolbar { ToolbarItem(placement:.topBarTrailing) { NavigationLink { PersonalCollectionsPage(model:model) } label: { Label("自定义片单",systemImage:"folder") } } }
    }
    private var archivePage: some View {
        List {
            SimklReviewLink(model: model, connection: model.simkl)
            if supportsCloud, model.cloudConflicts > 0, let url = model.databaseURL {
                Section {
                    NavigationLink { FilmCloudPage(databaseURL: url) } label: {
                        Label("有 \(model.cloudConflicts) 项同步冲突待核对", systemImage: "arrow.triangle.branch")
                    }
                }
            }
            Section("私人档案") {
                LabeledContent("已看作品", value: "\(model.entries.filter { $0.status == .completed }.count) 部")
                LabeledContent("已记录观影", value: "\(model.events.count) 次")
                LabeledContent("实际观看时长", value: model.events.isEmpty ? "暂无记录" : "\(model.events.compactMap(\.observedSeconds).count) 条已知时长")
                NavigationLink("观影历史") { HistoryPage(events: model.events, entries: model.entries) }
                NavigationLink("观影统计与日历") { ArchiveReportPage(model:model) }.accessibilityIdentifier("film.archive.report")
                NavigationLink("标签分析") { TagReportPage(model:model) }
                NavigationLink("为你推荐") { FilmRecommendationsPage(model:model) }
            }
            Section("管理") {
                NavigationLink("设置") { SettingsPage(model: model, theme: $theme, appearance: $appearance, minimize: $minimize, requestSwitch: requestSwitch) }.accessibilityIdentifier("film.archive.settings")
                Button("重新读取档案") { Task { await model.load() } }.disabled(model.busy)
            }
        }.filmSurface().navigationTitle("档案")
    }
}

struct FilmPoster: View {
    let item: CatalogItem
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(.quaternary)
            if let url = item.posterURL {
                FilmPosterImage(url: url, placeholder: Image(systemName: item.kind == .anime ? "sparkles.tv" : "film"))
            } else { fallback }
        }.aspectRatio(2.0/3.0, contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 10)).accessibilityHidden(true)
    }
    private var fallback: some View { Image(systemName: item.kind == .anime ? "sparkles.tv" : "film").font(.title2).foregroundStyle(.secondary) }
}
struct FilmRow: View {
    let item: CatalogItem
    let status: LibraryStatus?
    var body: some View {
        HStack(spacing: 12) {
            FilmPoster(item: item).frame(width: 56, height: 84)
            VStack(alignment: .leading, spacing: 5) {
                Text(item.title).font(.headline).lineLimit(2)
                Text([item.kind.name, item.year, status?.name].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
            }; Spacer(minLength: 8)
        }
    }
}

@MainActor private struct SearchPage: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var page = 1
    @State private var totalPages = 0
    @State private var results: [CatalogItem] = []
    @State private var message: String?
    @State private var loading = false
    @State private var revision = UUID()
    @State private var showCredential = false
    @State private var showManual = false
    @Environment(\.filmLogAutomaticRefreshAllowed) private var automatic
    @State private var requested = false
    private struct Key: Equatable { let query: String; let page: Int; let revision: UUID; let weeklyAllowed: Bool }
    private var key: Key {
        Key(query: query, page: page, revision: revision,
            weeklyAllowed: automatic || !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }
    var body: some View {
        List {
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if loading { ProgressView("读取热门影视…") }
                else if let message {
                    Section {
                        Text(message).font(.subheadline).foregroundStyle(.secondary)
                        Button("重试") { requested = true; revision = UUID() }
                    }
                } else if !automatic {
                    Button("读取本周热门") { requested = true; revision = UUID() }
                        .accessibilityIdentifier("film.discovery.weekly")
                }
                Section("TMDB 榜单") {
                    NavigationLink("高分电影") { RankingPage(model: model, ranking: .movie) }
                    NavigationLink("高分剧集") { RankingPage(model: model, ranking: .tv) }
                }
                if !results.isEmpty { Section("TMDB 本周热门") { DiscoveryShelf(items:results,model:model) } }
                Section { Button("TMDB 连接设置") { showCredential = true }; Button("离线手动添加") { showManual = true } }
            } else {
                if loading { ProgressView("搜索中…") }
                if let message { Section { Text(message).foregroundStyle(.secondary); Button("重试") { revision = UUID() }; Button("TMDB 连接设置") { showCredential = true } } }
                if !loading && message == nil && results.isEmpty { ContentUnavailableView.search(text: query) }
                ForEach(results) { item in
                    HStack(spacing: 4) {
                        NavigationLink { WorkPage(model: model, item: item) } label: { FilmRow(item: item, status: model.entry(for: item)?.status) }
                        Menu { ForEach(LibraryStatus.allCases, id: \.self) { state in Button(state.name) { Task { _ = await model.save(item, status: state) } } } } label: { Image(systemName: model.entry(for: item) == nil ? "plus.circle" : "checkmark.circle.fill").font(.title2).padding(6) }.buttonStyle(.borderless).accessibilityLabel("添加或修改\(item.title)的观看状态").disabled(!model.ready || model.busy)
                    }
                }
                if !loading && totalPages > 1 {
                    HStack { Button("上一页") { page -= 1 }.disabled(page <= 1); Spacer(); Text("\(page) / \(totalPages)").font(.caption); Spacer(); Button("下一页") { page += 1 }.disabled(page >= totalPages) }.buttonStyle(.borderless)
                }
            }
            Section { Text("资料来源：TMDB。This product uses the TMDB API but is not endorsed or certified by TMDB.").font(.caption).foregroundStyle(.secondary) }
        }.filmSurface().navigationTitle("影视发现").searchable(text: $query, prompt: "搜索电影、剧集或动漫名称")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("关闭") { dismiss() } } }
            .onChange(of: query) { _, _ in page = 1 }
            .task(id: key) { await search(key) }
            .sheet(isPresented: $showCredential, onDismiss: { revision = UUID() }) { NavigationStack { CredentialPage() } }
            .sheet(isPresented: $showManual) { NavigationStack { ManualPage(model: model, defaultStatus: .planned) } }
    }
    private func search(_ snapshot: Key) async {
        guard !Task.isCancelled, key == snapshot else { return }
        results = []; message = nil; totalPages = 0; loading = false
        let empty = snapshot.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let manual = requested
        requested = false
        guard !empty || snapshot.weeklyAllowed || manual else { return }
        loading = true
        defer { if key == snapshot { loading = false } }
        do {
            if !empty { try await Task.sleep(nanoseconds: 350_000_000) }
            guard let token = try FilmCredential.read() else { throw TMDBError.missingToken }
            let result = try await (empty ? TMDBSearch.trending(token:token) : TMDBSearch.fetch(query:snapshot.query,page:snapshot.page,token:token))
            guard !Task.isCancelled, key == snapshot else { return }
            results = result.items; totalPages = result.totalPages; model.log(.searchSucceeded)
        } catch {
            guard !Task.isCancelled, key == snapshot else { return }
            switch error as? TMDBError {
            case .missingToken: model.log(.searchAuthorization); message = "尚未配置 TMDB 访问令牌。可前往连接设置或使用离线添加。"
            case .unauthorized: model.log(.searchAuthorization); message = "TMDB 授权失败，请检查令牌。"
            case .rateLimited: model.log(.searchLimited); message = "请求过于频繁，请稍后手动重试。"
            default: model.log(.searchFailed); message = "搜索失败，请检查网络后重试。"
            }
        }
    }
}

@MainActor private struct RankingPage: View {
    @ObservedObject var model: LibraryModel
    let ranking: TMDBSearch.Ranking
    @State private var page = 1
    @State private var revision = UUID()
    @State private var result: TMDBPage?
    @State private var message: String?
    var body: some View {
        List {
            if let result {
                if result.items.isEmpty { ContentUnavailableView("暂无榜单资料", systemImage: "list.number") }
                ForEach(result.items) { item in
                    NavigationLink { WorkPage(model: model, item: item) } label: {
                        FilmRow(item: item, status: model.entry(for: item)?.status)
                    }
                }
                HStack {
                    Button("上一页") { page -= 1 }.disabled(page <= 1)
                    Spacer()
                    Text("第 \(page) 页")
                    Spacer()
                    Button("下一页") { page += 1 }.disabled(page >= result.totalPages)
                }.buttonStyle(.borderless)
            } else if let message {
                Text(message)
                Button("重试") { revision = UUID() }
            } else { ProgressView("读取榜单…") }
        }.navigationTitle(ranking == .movie ? "TMDB 高分电影" : "TMDB 高分剧集")
            .onChange(of: page) { _, _ in revision = UUID() }
            .task(id: revision) {
                result = nil
                message = nil
                do {
                    guard let token = try FilmCredential.read() else { throw TMDBError.missingToken }
                    let rows = try await TMDBSearch.topRated(ranking, page: page, token: token)
                    if !Task.isCancelled { result = rows }
                } catch { if !Task.isCancelled { message = "暂时无法读取榜单，请检查 TMDB 连接。" } }
            }
    }
}

@MainActor private struct ManualPage: View {
    @ObservedObject var model: LibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var kind = MediaKind.movie
    @State private var status: LibraryStatus
    @State private var draft: CatalogItem?
    @State private var invalidTitle = false
    init(model: LibraryModel, defaultStatus: LibraryStatus) {
        self.model = model
        _status = State(initialValue: defaultStatus)
    }
    var body: some View {
        Form {
            Section("作品") { TextField("作品名称", text: $title).accessibilityIdentifier("film.manual.title"); Picker("类型", selection: $kind) { ForEach([MediaKind.movie, .series, .anime], id: \.self) { Text($0.name).tag($0) } }; Picker("状态", selection: $status) { ForEach(LibraryStatus.allCases, id: \.self) { Text($0.name).tag($0) } } }
            if invalidTitle { Text("请输入有效的作品名称。").foregroundStyle(.red) }
            if let message = model.errorMessage { Text(message).foregroundStyle(.secondary) }
            Button("保存到片库") {
                Task {
                    do {
                        let item = try draft ?? CatalogItem.manual(title: title, kind: kind)
                        draft = item
                        if await model.save(item, status: status) { dismiss() }
                    } catch { invalidTitle = true }
                }
            }.disabled(!model.ready || model.busy || title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .accessibilityIdentifier("film.manual.save")
        }.navigationTitle("离线添加").onChange(of: title) { _, _ in draft = nil; invalidTitle = false }.onChange(of: kind) { _, _ in draft = nil }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
    }
}

@MainActor struct WorkPage: View {
    @ObservedObject var model: LibraryModel
    let item: CatalogItem
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var showRecord = false
    private var current: LibraryEntry? { model.entry(for: item) }
    private var work: CatalogItem { current?.item ?? item }
    var body: some View {
        List {
            Section {
                let layout = dynamicType.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 18))
                layout {
                    FilmPoster(item: work).frame(width: 108, height: 162)
                    VStack(alignment: .leading, spacing: 9) { Text(work.title).font(.title2.bold()); if let original = work.originalTitle, original != work.title { Text(original).foregroundStyle(.secondary) }; Text([work.kind.name, work.year].compactMap { $0 }.joined(separator: " · ")).font(.subheadline); Text(current?.status.name ?? "未加入片库").font(.caption).foregroundStyle(.secondary) }
                }.padding(.vertical, 8)
                Menu { ForEach(LibraryStatus.allCases, id: \.self) { state in Button(state.name) { Task { _ = await model.save(work, status: state) } } } } label: { Label(current == nil ? "加入片库" : "修改观看状态", systemImage: "plus.circle") }.disabled(!model.ready || model.busy)
                if work.kind != .anime && work.source != .manual { Button("归类为动漫") { Task { if let anime = try? work.classified(as: .anime) { _ = await model.save(anime, status: current?.status ?? .planned) } } }.disabled(!model.ready || model.busy) }
            }
            Section("个人档案") {
                if let current {
                    Button {
                        Task {
                            var draft = model.personal
                            var note = draft.notes[current.id] ?? PersonalNote()
                            note.favorite = !(note.favorite ?? false)
                            draft.notes[current.id] = note
                            _ = await model.savePersonal(draft)
                        }
                    } label: {
                        let favorite = model.personal.notes[current.id]?.favorite == true
                        Label(favorite ? "取消收藏" : "加入收藏", systemImage: favorite ? "heart.fill" : "heart")
                    }.disabled(model.busy)
                    NavigationLink("评分、影评与标签") { PersonalNotePage(model:model,entry:current) }
                    let states = model.snapshots.filter { $0.target.work == current.id }
                    if !states.isEmpty {
                        NavigationLink("服务器播放进度") { PlaybackSnapshotsPage(states: states) }
                    }
                    NavigationLink("观看提醒") { FilmReminderPage(entry:current) }
                    if current.item.isFilm { Button("记录一次观影") { showRecord = true }.disabled(model.busy).accessibilityIdentifier("film.work.record") }
                    if !current.item.isFilm { NavigationLink("季集管理与追剧进度") { SeriesPage(model:model,entry:current) } }
                    NavigationLink("观看历史") { HistoryPage(events: model.events.filter { $0.target.work == current.id }, entries: model.entries) }
                } else { Text("加入片库后可管理个人档案。 ").foregroundStyle(.secondary) }
            }
            Section("影视资料") { if work.source != .manual { NavigationLink("演职员") { FilmCreditsPage(item:work) } }; NavigationLink("简介与来源") { ScrollView { VStack(alignment: .leading, spacing: 16) { Text(work.overview.flatMap { $0.isEmpty ? nil : $0 } ?? "暂无简介"); Text(work.source == .manual ? "手动录入" : "资料来源：TMDB").font(.caption).foregroundStyle(.secondary) }.padding(20) }.navigationTitle("影视资料").toolbar(.hidden, for: .tabBar) } }
        }.filmSurface().navigationTitle("作品详情").navigationBarTitleDisplayMode(.inline).toolbar(.hidden, for: .tabBar)
            .sheet(isPresented: $showRecord) { if let current { NavigationStack { RecordPage(model: model, entry: current) } } }
    }
}
@MainActor private struct RecordPage: View {
    @ObservedObject var model: LibraryModel
    let entry: LibraryEntry
    @State private var date = Date()
    @State private var eventID = UUID()
    @State private var details = ViewingDetails()
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Form {
            DatePicker("观看日期", selection: $date, in: ...Date())
            ViewingFields(details: $details)
            if let message = model.errorMessage { Text(message).foregroundStyle(.secondary) }
            Button("保存观影记录") {
                Task { if await model.record(entry, date: date, eventID: eventID, details: details) { dismiss() } }
            }.disabled(model.busy || !details.valid).accessibilityIdentifier("film.watch.save")
        }.navigationTitle("新增观影记录")
            .onChange(of: date) { _, _ in eventID = UUID() }
            .onChange(of: details) { _, _ in eventID = UUID() }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } } }
    }
}
struct ViewingDetails: Equatable {
    var minutes = ""
    var diary = ""
    var seconds: Int? {
        guard let value = Int(minutes), (1...1440).contains(value) else { return nil }
        return value * 60
    }
    var note: String? { diary.isEmpty ? nil : diary }
    var valid: Bool { (minutes.isEmpty || seconds != nil) && diary.utf8.count <= 32_768 }
}
struct ViewingFields: View {
    @Binding var details: ViewingDetails
    var body: some View {
        TextField("实看分钟数（选填）", text: $details.minutes).keyboardType(.numberPad)
        TextField("观影日记（选填）", text: $details.diary, axis: .vertical).lineLimit(3...10)
        if !details.valid { Text("请检查时长（1–1440 分钟）和日记长度（最多 32 KB）。").foregroundStyle(.secondary).font(.caption) }
    }
}
struct HistoryPage: View {
    let events: [WatchEvent]
    let entries: [LibraryEntry]
    var body: some View {
        List {
            if events.isEmpty { ContentUnavailableView("暂无观看历史", systemImage: "clock") }
            ForEach(events.sorted { ($0.watchedAt ?? .distantPast) > ($1.watchedAt ?? .distantPast) }, id: \.self) { event in
                VStack(alignment: .leading, spacing: 5) {
                    Text(entries.first { $0.id == event.target.work }?.item.title ?? "未匹配作品").font(.headline)
                    if event.target.episode != nil { Text("剧集记录").font(.caption).foregroundStyle(.secondary) }
                    if let date = event.watchedAt { Text(date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.secondary) } else { Text("观看日期未知").foregroundStyle(.secondary) }
                    if let diary = event.diary { Text(diary).font(.body).textSelection(.enabled) }
                    Text(event.observedSeconds.map { "实际记录 \($0) 秒" } ?? "观看时长未知").font(.caption)
                }
            }
        }.navigationTitle("观看历史").toolbar(.hidden, for: .tabBar)
    }
}

@MainActor private struct SettingsPage: View {
    @Environment(\.filmLogCloudSupported) private var supportsCloud
    @ObservedObject var model: LibraryModel
    @Binding var theme: FilmTheme
    @Binding var appearance: FilmAppearance
    @Binding var minimize: Bool
    let requestSwitch: (() -> Void)?
    var body: some View {
        List {
            Section("外观") { NavigationLink("主题与色彩") { ThemePage(theme: $theme, appearance: $appearance) }; Toggle("滚动时收起悬浮栏（iOS 26+）", isOn: $minimize) }
            Section("数据来源") {
                NavigationLink("TMDB 连接") { CredentialPage() }
                NavigationLink("其他影视平台") {
                    List {
                        NavigationLink("Trakt") { TraktSyncPage(model:model) }.accessibilityIdentifier("film.platform.trakt")
                        NavigationLink("Jellyfin") { ServerSyncPage(model:model,provider:.jellyfin) }
                            .accessibilityIdentifier("film.platform.jellyfin")
                        NavigationLink("Emby") { ServerSyncPage(model:model,provider:.emby) }
                        NavigationLink("Bangumi") { BangumiSyncPage() }
                        NavigationLink("Plex") { OtherProviderPage(provider:.plex) }
                        NavigationLink("Simkl") { SimklAccountPage(model: model, connection: model.simkl) }
                            .accessibilityIdentifier("film.platform.simkl")
                    }.navigationTitle("平台连接").toolbar(.hidden, for: .tabBar)
                }.accessibilityIdentifier("film.settings.platforms")
            }
            Section("数据管理") {
                if supportsCloud, let url = model.databaseURL {
                    NavigationLink { FilmCloudPage(databaseURL: url) } label: {
                        if model.cloudConflicts > 0 {
                            LabeledContent("设备配对与同步", value: "\(model.cloudConflicts) 项待核对")
                        } else { Text("设备配对与同步") }
                    }.accessibilityIdentifier("film.settings.cloud")
                }
                NavigationLink("导入观看历史") { HistoryImportPage(model:model) }
                NavigationLink("备份与恢复") { FilmBackupPage(model:model) }.accessibilityIdentifier("film.settings.backup")
                NavigationLink("历史冲突") { FilmConflictPage(model: model) }
                    .accessibilityIdentifier("film.settings.conflicts")
            }
            Section("海报缓存") {
                Button("清空内存缓存") {
                    FilmPosterImage.clearCache()
                    model.log(.cacheCleared)
                }
            }
            Section("帮助与维护") { NavigationLink("帮助与常见问题") { FilmHelpPage() }; NavigationLink("操作日志") { FilmDiagnosticsPage(model: model) } }
            Section("应用") { if let requestSwitch { Button("切换应用", action: requestSwitch) }; NavigationLink("关于 FilmLog") { List { Text("独立影视档案开发版"); Text("资料来源 TMDB。This product uses the TMDB API but is not endorsed or certified by TMDB."); Link("TMDB API 说明", destination: URL(string: "https://developer.themoviedb.org/docs/faq")!) }.navigationTitle("关于").toolbar(.hidden, for: .tabBar) } }
        }.navigationTitle("设置").toolbar(.hidden, for: .tabBar)
    }
}
private struct FilmHelpPage: View {
    var body: some View {
        List {
            Section("搜索与入库") { Text("在 TMDB 连接页面保存访问令牌后即可搜索影视。选择想看、在看或已看即可自动保存到本地片库。离线时可手动添加，同名作品不会自动合并。") }
            Section("观影记录") { Text("已看状态不会自动生成观看时间。电影的每次重看可在作品详情内单独记录。实看时长可选填，不填即为未知。离线添加的动漫按剧集管理。收藏可在片单中查看。") }
            Section("追剧日历") {
                Text("日历只列出想看或在看作品中有明确播出日期的单集。日期来自手动录入或缓存的 TMDB 资料，保留原日期，不推测具体播出时间。今天和未来七天按设备当地日期计算。已看标记仅依据手动单集记录。")
            }
            Section("备份与合并") {
                Text("可在支持的宿主中加密导出。未加密的备份任何持有者都能阅读，请仅使用本人可信的档案。空档案可恢复。已配对的空档案需先解除配对。已有数据时仅添加匹配明确的缺失项。不同版本的同一事件可在设置中的历史冲突逐项对比。选择计入统计的版本后，原版本保留为副本，可再次切换。其余未合并项目保留在来源文件。")
            }
            Section("Jellyfin 配对") {
                Text("仅连接可信的 HTTPS 服务器。使用个人访问令牌，或在已登录设备上批准 Quick Connect。配对使用服务器授予的个人会话，可能拥有写权限。FilmLog 只读取播放状态，核对账号并在你确认后保存匹配项。配对令牌不落盘，离开连接页时请求注销。若应用中断或未确认注销，请在 Jellyfin 的设备列表中移除会话。")
            }
            NavigationLink("Simkl 登录与自动检查") { SimklHelpPage() }
            Section("Jellyfin 连接") {
                Text("需要可核对当前用户的个人令牌。原用户 ID 可留空，识别到多个历史来源时请填入以前使用的 ID。只读取本人的播放状态。令牌不写入本机档案。")
            }
            Section("同步") { Text("TMDB 季集资料可缓存并离线记录。Trakt 每次读取 1–10 页。开启本机续读后，确认时保存此账号的分页位置、活动时间及上页核对信息。未匹配记录可明确跳过，补全片库后请从头重读。服务未提供分页或活动信息时可关闭续读并逐页预览。清空本页只移除输入和预览。可单独移除本机进度，撤销授权请在 Trakt 账号中管理已授权应用。Jellyfin 与 Emby 每次可读取 1–10 页，预览后只保存匹配的播放状态。两者续读位置仅在当前页面保留，服务器片库变化后请从头重读。Plex 与 Bangumi 只读预览。设备配对只交换已存入片库的作品、季集、手动观看历史与私人档案。账号、平台历史、待确认内容和读取位置仅保存在本机。") }
        }.navigationTitle("帮助与常见问题").toolbar(.hidden, for: .tabBar)
    }
}
@MainActor private struct FilmDiagnosticsPage: View {
    @ObservedObject var model: LibraryModel
    var body: some View {
        List {
            Section("本次运行 · 最多100条") {
                if model.diagnostics.isEmpty { Text("暂无操作日志").foregroundStyle(.secondary) }
                ForEach(model.diagnostics) { entry in
                    VStack(alignment: .leading, spacing: 4) { Text(entry.code.rawValue); Text(entry.date.formatted(date: .abbreviated, time: .standard)).font(.caption).foregroundStyle(.secondary) }
                }
            }
            Section { Text("仅保留时间与操作结果，不记录作品、搜索词、账号或凭据。退出应用后清空。").font(.caption) }
        }.navigationTitle("操作日志").toolbar(.hidden, for: .tabBar)
    }
}
private struct ThemePage: View {
    @AppStorage("FilmLog.compactLibrary") private var compact = false
    @AppStorage("FilmLog.posterStyle") private var posterStyle = PosterLayout.gallery
    @Binding var theme: FilmTheme
    @Binding var appearance: FilmAppearance
    var body: some View {
        List {
            Section("明暗模式") { Picker("显示", selection: $appearance) { ForEach(FilmAppearance.allCases, id: \.self) { Text($0.label).tag($0) } }.pickerStyle(.segmented) }
            Section("片库布局") { ForEach(PosterLayout.allCases,id: \.self) { layout in Button { compact = layout == .list; posterStyle = layout } label: { HStack { Label(layout.title,systemImage:layout.icon).foregroundStyle(.primary); Spacer(); if (compact ? PosterLayout.list : posterStyle) == layout { Image(systemName:"checkmark.circle.fill").foregroundStyle(theme.tint) } } }.buttonStyle(.plain) } }
            Section("10 种主题配色") { ForEach(FilmTheme.allCases, id: \.self) { option in Button { theme = option } label: { HStack(spacing: 14) { RoundedRectangle(cornerRadius: 10).fill(LinearGradient(colors: [option.tint, option.tint.opacity(0.28)], startPoint: .topLeading, endPoint: .bottomTrailing)).frame(width: 48, height: 38); Text(option.label).foregroundStyle(.primary); Spacer(); if option == theme { Image(systemName: "checkmark.circle.fill").foregroundStyle(option.tint) } } }.buttonStyle(.plain).accessibilityAddTraits(option == theme ? [.isSelected] : []) } }
        }.filmSurface().navigationTitle("主题与色彩").toolbar(.hidden, for: .tabBar)
    }
}
private struct CredentialPage: View {
    @State private var input = ""
    @State private var configured = false
    @State private var message: String?
    @State private var confirmRemove = false
    var body: some View {
        Form {
            Section("TMDB 资料接口") { LabeledContent("令牌", value: configured ? "已保存（未验证连接）" : "未配置"); SecureField("API Read Access Token", text: $input).textInputAutocapitalization(.never).autocorrectionDisabled(); Button("保存到钥匙串") { do { try FilmCredential.save(input); input = ""; configured = true; message = "已保存。通过搜索验证接口。" } catch { message = "无法保存，请检查令牌格式或钥匙串权限。" } }.disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty); if configured { Button("移除令牌", role: .destructive) { confirmRemove = true } } }
            Section { Link("申请 TMDB API 访问权限", destination: URL(string: "https://www.themoviedb.org/settings/api")!); Text("只保存在本机 Keychain，不进入数据库、备份或 Git。令牌用于用户授权的资料请求。 ").font(.caption); if let message { Text(message).font(.subheadline) } }
        }.navigationTitle("TMDB 连接").toolbar(.hidden, for: .tabBar).onAppear { do { configured = try FilmCredential.read() != nil } catch { message = "无法读取钥匙串。" } }.confirmationDialog("移除访问令牌？", isPresented: $confirmRemove, titleVisibility: .visible) { Button("移除", role: .destructive) { do { try FilmCredential.remove(); configured = false; input = ""; message = "令牌已移除，片库保留。" } catch { message = "移除失败。" } } }
    }
}
#endif
