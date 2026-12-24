#if os(iOS)
import SwiftUI
import Combine
import UIKit
import UniformTypeIdentifiers
import Charts
import BookLogCore

private let selectionChanged = Notification.Name("BookLog.archiveSelectionChanged")
private let connectionChanged = Notification.Name("BookLog.connectionChanged")
private let summaryChanged = Notification.Name("BookLog.readingDigestChanged")

private let exchangeChanged = Notification.Name("BookLog.exchangeChanged")
private let backgroundFinished = Notification.Name("BookLog.backgroundFinished")

private struct BookLogBackgroundSupportedKey: EnvironmentKey {
    static let defaultValue = false
}

/// The host owns registration, app enablement, pause state and expiration.
/// Cancellation of perform's parent task reaches the shared download task.
@MainActor public enum BookLogBackgroundRefresh {
    public typealias Outcome = BookBackgroundWorker.Outcome
    public nonisolated static let authorizationDidChange = Notification.Name("BookLog.backgroundAuthorizationChanged")

    private static let credential: BookBackgroundWorker.Load = { archive in
        guard UIApplication.shared.isProtectedDataAvailable else { throw ConnectionKeychain.Failure.unavailable }
        return try ConnectionKeychain.load(archive: archive, noninteractive: true)
    }

    /// nil means temporarily unavailable. Do not interpret it as new consent.
    public static func authorization(databaseURL: URL) -> Bool? {
        guard UIApplication.shared.isProtectedDataAvailable else { return nil }
        return BookBackgroundWorker.authorization(location: .init(original: databaseURL), load: credential)
    }

    public static func perform(databaseURL: URL, readingDigestChannel: ReadingDigestChannel? = nil) async -> Outcome {
        guard !Task.isCancelled else { return .cancelled }
        guard UIApplication.shared.isProtectedDataAvailable else { return .unavailable }
        let location = BookArchiveLocation(original: databaseURL)
        let session = BookArchiveSession.shared(for: location)
        let initial = session.generation
        let center = NotificationCenter.default
        let lock = center.addObserver(forName: UIApplication.protectedDataWillBecomeUnavailableNotification,
                                      object: nil, queue: .main) { _ in
            Task { @MainActor in session.stopBackgroundRefresh() }
        }
        defer { center.removeObserver(lock) }
        let outcome = await BookBackgroundWorker.perform(location: location, digest: readingDigestChannel,
            load: credential, commitLoad: { archive in
                try ConnectionKeychain.load(archive: archive, noninteractive: true)
            })
        if session.generation != initial {
            center.post(name: selectionChanged, object: nil)
            center.post(name: authorizationDidChange, object: nil)
        }
        if outcome == .failed, authorization(databaseURL: databaseURL) == false {
            center.post(name: authorizationDidChange, object: nil)
        }
        if outcome == .updated || outcome == .unchanged || outcome == .failed {
            center.post(name: summaryChanged, object: nil)
            center.post(name: backgroundFinished, object: nil, userInfo: ["unchanged": outcome == .unchanged])
        }
        return outcome
    }
}

private struct BookLogAutomaticRefreshKey: EnvironmentKey {
    static let defaultValue = true
}

public extension EnvironmentValues {
    /// Standalone hosts have no background scheduler by default.
    var bookLogBackgroundRefreshSupported: Bool {
        get { self[BookLogBackgroundSupportedKey.self] }
        set { self[BookLogBackgroundSupportedKey.self] = newValue }
    }
    /// The host may pause checks but cannot grant per-connection consent.
    var bookLogAutomaticRefreshAllowed: Bool {
        get { self[BookLogAutomaticRefreshKey.self] }
        set { self[BookLogAutomaticRefreshKey.self] = newValue }
    }
}

// The development host can omit the switch action. Each window owns its
// navigation and sheets, but a selection change replaces every stale model.
@MainActor public struct BookLogRoot: View {
    private let databaseURL: URL
    private let allowExternalConnections: Bool
    private let readingDigestChannel: ReadingDigestChannel?
    private let onReadingDigestChange: @MainActor () -> Void
    private let presentSwitcher: (() -> Void)?
    private let session: BookArchiveSession
    @State private var generation: UUID

    public init(databaseURL:URL,allowExternalConnections:Bool=true,readingDigestChannel:ReadingDigestChannel?=nil,onReadingDigestChange:@escaping @MainActor ()->Void={},presentSwitcher:(() -> Void)?=nil) {
        self.databaseURL = databaseURL
        self.allowExternalConnections = allowExternalConnections
        self.readingDigestChannel = readingDigestChannel
        self.onReadingDigestChange = onReadingDigestChange
        self.presentSwitcher = presentSwitcher
        let shared = BookArchiveSession.shared(for: BookArchiveLocation(original: databaseURL))
        session = shared
        _generation = State(initialValue: shared.generation)
    }

    public var body: some View {
        BookWindow(databaseURL: databaseURL, allowExternalConnections: allowExternalConnections,
                   readingDigestChannel: readingDigestChannel, onReadingDigestChange: onReadingDigestChange,
                   presentSwitcher: presentSwitcher, session: session, generation: generation)
            .id(generation)
            .onAppear { generation = session.generation }
            .onReceive(NotificationCenter.default.publisher(for: selectionChanged)) { _ in
                generation = session.generation
            }
    }
}

@MainActor private struct BookWindow: View {
    @StateObject private var model: BookModel
    @AppStorage("booklog.theme") private var theme="system"
    @AppStorage("booklog.palette") private var palette="pine"
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.bookLogAutomaticRefreshAllowed) private var hostAllowed
    private var periodicChecks: Bool {
        scenePhase == .active && hostAllowed && model.visibility == .available && model.refreshWhileOpen
    }
    @Environment(\.colorScheme) private var systemScheme
    @SceneStorage("booklog.tab") private var tab=0
    private let presentSwitcher: (() -> Void)?
    @State private var importFile=false
    init(databaseURL: URL, allowExternalConnections: Bool, readingDigestChannel: ReadingDigestChannel?,
         onReadingDigestChange: @escaping @MainActor () -> Void, presentSwitcher: (() -> Void)?,
         session: BookArchiveSession, generation: UUID) {
        self.presentSwitcher = presentSwitcher
        _model=StateObject(wrappedValue:BookModel(url:databaseURL,allowExternalConnections:allowExternalConnections,digestChannel:readingDigestChannel,onDigestChange:onReadingDigestChange,session:session,window:generation))
    }
    var body:some View {
        Group {
            if model.visibility == .checking { ProgressView() }
            else if model.visibility == .held { HeldArchivePage(model:model,presentSwitcher:presentSwitcher) }
            else if model.visibility == .unavailable {
                VStack { ContentUnavailableView("无法读取档案",systemImage:"exclamationmark.triangle"); Button("重试"){Task{await model.reload()}}; BookAppButton(action: presentSwitcher) }
            } else { TabView(selection:$tab) {
            NavigationStack {ReadingHome(model:model,importFile:{importFile=true},presentSwitcher:presentSwitcher)}.tabItem{Label("阅读",systemImage:"house")}.tag(0)
            NavigationStack {LibraryPage(model:model)}.tabItem{Label("书架",systemImage:"books.vertical")}.tag(1)
            NavigationStack {ArchivePage(model:model)}.tabItem{Label("档案",systemImage:"chart.bar.xaxis")}.tag(2)
            NavigationStack {SettingsPage(model:model,theme:$theme,importFile:{importFile=true},presentSwitcher:presentSwitcher)}.tabItem{Label("我的",systemImage:"person.crop.circle")}.tag(3)
        }
            } // available tab navigation
        }
        .onAppear {
            model.setScene(active: scenePhase == .active)
            model.setHostPermission(hostAllowed)
        }
        .onDisappear { model.setScene(active: false) }
        .onChange(of: hostAllowed) { _, value in model.setHostPermission(value) }
        .onReceive(NotificationCenter.default.publisher(for: connectionChanged)) { _ in
            if model.visibility == .available { model.connectionDidChange() }
        }
        .onReceive(NotificationCenter.default.publisher(for: exchangeChanged)) { _ in
            guard scenePhase == .active, model.visibility == .available else { return }
            Task { await model.backgroundDidFinish() }
        }
        .onReceive(NotificationCenter.default.publisher(for: backgroundFinished)) { event in
            guard scenePhase == .active, model.visibility == .available else { return }
            let unchanged = event.userInfo?["unchanged"] as? Bool == true
            Task { await model.backgroundDidFinish(unchanged: unchanged) }
        }
        .onReceive(NotificationCenter.default.publisher(for: summaryChanged)) { _ in
            model.readDigestState()
        }
        .tint(BookPalette.color(palette)).accentColor(BookPalette.color(palette))
        .environment(\.colorScheme, theme=="dark" ? .dark:theme=="light" ? .light:systemScheme)
        .task(id: scenePhase) {
            guard scenePhase == .active, !Task.isCancelled else { return }
            await model.reload()
            guard !Task.isCancelled else { return }
            await model.foregroundRefresh(periodic: false)
        }
        .task(id: periodicChecks) {
            guard periodicChecks else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(ForegroundSyncGate.defaultInterval)) }
                catch { return }
                await model.foregroundRefresh(periodic: true)
            }
        }
        .onChange(of: scenePhase) { _, phase in model.setScene(active: phase == .active) }
        .fileImporter(isPresented:$importFile,allowedContentTypes:[UTType(filenameExtension:"red") ?? .data,.zip],allowsMultipleSelection:false){result in
            switch result{case .success(let urls):if let url=urls.first{Task{await model.prepare(url)}};case .failure:Task{await model.fail("IMPORT_READ_FAILED")}}
        }
        .sheet(item: Binding<ReedenImportPlan?>(
            get: { scenePhase == .active && model.visibility == .available ? model.pending : nil },
            set: { if scenePhase == .active { model.pending = $0 } }
        )) { preview in
            ImportPlanPage(model: model, plan: preview)
        }
        .alert("BookLog",isPresented:Binding(get:{scenePhase == .active && model.message != nil},set:{if !$0 && scenePhase == .active {model.message=nil}})){Button("好",role:.cancel){model.message=nil}} message:{Text(model.message ?? "")}
    }
}
private enum Design {
    static var accent:Color {Color.accentColor}
    static let spacing:CGFloat=16
    static let radius:CGFloat=20
}
private struct Surface<Content:View>:View {
    @ViewBuilder let content:Content
    var body:some View {VStack(alignment:.leading,spacing:12){content}.padding(Design.spacing).frame(maxWidth:.infinity,alignment:.leading).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:Design.radius,style:.continuous))}
}
private struct GlassAction:ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @ViewBuilder func body(content:Content)->some View {
        if reduceTransparency {content.background(Color(uiColor:.secondarySystemBackground),in:Capsule())}
        else {
            #if compiler(>=6.2)
            if #available(iOS 26.0,*) {content.glassEffect(.regular.interactive(),in:Capsule())}
            else {content.background(.regularMaterial,in:Capsule())}
            #else
            content.background(.regularMaterial,in:Capsule())
            #endif
        }
    }
}
private extension View {
    func bookDetail()->some View {self.toolbar(.hidden,for:.tabBar).navigationBarTitleDisplayMode(.inline)}
}
private func duration(_ value:Int?)->String {
    guard let value else{return "未提供"};if value<60{return "\(value) 秒"};return value>=3600 ? "\(value/3600) 小时 \(value%3600/60) 分钟": "\(value/60) 分钟"
}
private func progress(_ value:Int?)->String {value.map{String(format:"%.2f%%",Double($0)/100)} ?? "未提供"}
private enum ArchiveVisibility:Equatable {case checking,available,held,unavailable}
private struct ImportPlanPage: View {
    @ObservedObject var model: BookModel
    let plan: ReedenImportPlan
    @State private var confirmed = false

    var body: some View {
        NavigationStack {
            List {
                Section("备份内容") {
                    LabeledContent("书籍", value: String(plan.counts["book", default: 0]))
                    LabeledContent("笔记", value: String(plan.counts["book_notes", default: 0]))
                    LabeledContent("阅读记录", value: String(plan.counts["read_record", default: 0]))
                    LabeledContent("总记录数", value: String(plan.rowCount))
                }
                Section("预计变化") {
                    LabeledContent("新增", value: String(plan.result.inserted))
                    LabeledContent("更新", value: String(plan.result.updated))
                    LabeledContent("重复", value: String(plan.result.duplicate))
                    LabeledContent("旧版本", value: String(plan.result.stale))
                    LabeledContent("沿用处理结果", value: String(plan.result.previouslyResolved))
                    LabeledContent("待核对冲突", value: String(plan.result.conflicts))
                }
                Section {
                    if plan.separateLibrary {
                        Label("没有匹配的来源书籍。不同书库建议切换到新档案。", systemImage: "exclamationmark.triangle")
                        Toggle("确认仍要合并到当前档案", isOn: $confirmed)
                    } else {
                        Text("请核对备份来自当前 Reeden 书库。").font(.footnote).foregroundStyle(.secondary)
                    }
                    Button("确认导入") {
                        Task { await model.commit(plan, confirmSeparateLibrary: confirmed) }
                    }.disabled(model.busy || (plan.separateLibrary && !confirmed))
                }
            }
            .navigationTitle("导入预览")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { model.pending = nil } } }
        }
    }
}

private func importSummary(_ r: ReedenImportResult) -> String {
    "新增 \(r.inserted) · 更新 \(r.updated) · 重复 \(r.duplicate) · 旧版本 \(r.stale) · 沿用处理 \(r.previouslyResolved) · 冲突 \(r.conflicts)"
}

@MainActor private final class BookModel:ObservableObject {
    @Published var visibility:ArchiveVisibility = .checking
    private var currentHold:SourcePrivacyHold?
    @Published var books:[SourceBook]=[]
    @Published var days:[DayTotal]=[]
    @Published var logs:[DiagnosticEntry]=[]
    @Published var summary:SourceSummary?
    @Published var pending:ReedenImportPlan?
    @Published var message:String?
    @Published var busy=false
    @Published var generation=0
    @Published var categories:[ShelfCategory]=[]
    @Published var localCount = 0
    @Published var manualTotal:Int?
    @Published var activeArchive="original"
    @Published var savedConnection=false
    @Published var automaticRefresh=false
    @Published private(set) var foregroundConsentNeeded = false
    @Published private(set) var downloading = false
    @Published private(set) var connectionUnavailable = false
    @Published private(set) var openConflicts = 0
    @Published private(set) var syncStatus: String?
    @Published private(set) var refreshWhileOpen = false
    @Published private(set) var syncProgress: BackupSyncProgress?
    @Published private(set) var revoking = false
    @Published private(set) var backgroundGranted = false
    @Published private(set) var allowsAutomaticCellular = true
    @Published private(set) var automaticAccessPaused = false
    private var hostAllowsAutomatic = true
    private var sceneActive = false
    private var activeRequest: UUID?
    private var previewTask: Task<ReedenImportPlan, Error>?
    private let owner = UUID()
    func setScene(active: Bool) {
        sceneActive = active
        if !active {
            stopDownload()
            previewTask?.cancel()
            pending = nil
        }
    }
    func setHostPermission(_ allowed: Bool) {
        hostAllowsAutomatic = allowed
        if !allowed {
            session.stopAutomaticRefresh(owner: owner)
            session.stopBackgroundRefresh()
        }
    }
    func backgroundDidFinish(unchanged: Bool = false) async {
        guard sceneActive, visibility == .available, !busy else { return }
        syncStatus = nil
        if unchanged { await refreshSyncMetadata() }
        else { await reload() }
    }

    private func refreshSyncMetadata() async {
        do {
            let store = try database(), archive = activeArchive
            let entries = try await store.diagnostics(account: account)
            try await store.requireSourceAvailable(account: account)
            try session.check(window: window, archive: archive)
            guard !Task.isCancelled, sceneActive, visibility == .available else { return }
            logs = entries
            readConnectionState()
            readDigestState()
        } catch {
            await reload()
        }
    }
    func connectionDidChange() {
        previewTask?.cancel()
        pending = nil
        readConnectionState()
        if !savedConnection {
            activeRequest = nil
            syncStatus = nil
        }
    }
    var lastSuccessfulCheck: DiagnosticEntry? {
        logs.first { ["SYNC_OK", "SYNC_NOT_MODIFIED", "SYNC_BACKGROUND_OK", "SYNC_BACKGROUND_NOT_MODIFIED"].contains($0.code) }
    }
    func stopDownload() { session.stopDownload(owner: owner) }
    var latestSync: DiagnosticEntry? { logs.first { $0.code.hasPrefix("SYNC_") } }

    @Published var digestStatus:ReadingDigestStatus = .disabled
    @Published var digestEnabled=false
    private let digestChannel:ReadingDigestChannel?
    private let onDigestChange:@MainActor ()->Void
    private let session: BookArchiveSession
    private let window: UUID
    private var digestWriteBlocked=false
    var digestSupported:Bool {digestChannel != nil}
    private var reloadToken=UUID()
    private var store:ReedenStore?
    private let location:BookArchiveLocation
    private let allowExternalConnections:Bool
    private let recovery:ArchiveRecoveryCoordinator
    private let account="reeden.local-import" // one explicitly local source; no automatic account matching
    init(url: URL, allowExternalConnections: Bool, digestChannel: ReadingDigestChannel?,
         onDigestChange: @escaping @MainActor () -> Void, session: BookArchiveSession, window: UUID) {
        let l = BookArchiveLocation(original: url)
        location = l
        self.session = session
        self.window = window
        self.allowExternalConnections = allowExternalConnections
        recovery = ArchiveRecoveryCoordinator(location: l, account: "reeden.local-import")
        self.digestChannel = digestChannel
        self.onDigestChange = onDigestChange
    }

    func readDigestState() {
        guard visibility == .available, (try? session.check(window: window, archive: activeArchive)) != nil else {
            digestEnabled = false
            digestStatus = .disabled
            return
        }
        digestEnabled = digestChannel?.isEnabled() ?? false
        digestStatus = digestChannel?.status() ?? .disabled
    }

    private func didChangeDigest() {
        NotificationCenter.default.post(name: summaryChanged, object: nil)
        readDigestState()
        onDigestChange()
    }

    private func invalidateDigest(disable: Bool) throws {
        guard let channel = digestChannel else { return }
        _ = try session.beginDigestChange(window: window, archive: activeArchive)
        do {
            if disable { try channel.disable() } else { try channel.suspend() }
            didChangeDigest()
        } catch { digestWriteBlocked = true; readDigestState(); throw error }
    }

    func setDigestEnabled(_ enabled: Bool) async throws {
        guard visibility == .available, !busy, let channel = digestChannel else { throw ArchiveRecoveryError.busy }
        if !enabled { try invalidateDigest(disable: true); return }
        let revision = try session.beginDigestChange(window: window, archive: activeArchive)
        try await database().requireSourceAvailable(account: account)
        try session.checkPublication(window: window, archive: activeArchive, revision: revision)
        try channel.enable()
        digestWriteBlocked = false
        didChangeDigest()
        await refreshDigest()
    }

    func refreshDigest() async {
        guard visibility == .available, !digestWriteBlocked, let channel = digestChannel, channel.isEnabled(),
              let revision = try? session.beginDigestChange(window: window, archive: activeArchive)
        else { readDigestState(); return }
        do {
            let digest = try await database().readingDigest(account: account)
            try session.checkPublication(window: window, archive: activeArchive, revision: revision)
            guard visibility == .available, !digestWriteBlocked, channel.isEnabled() else { return }
            try channel.publish(digest)
            didChangeDigest()
        } catch {
            guard (try? session.checkPublication(window: window, archive: activeArchive, revision: revision)) != nil
            else { return }
            try? invalidateDigest(disable: false)
            readDigestState()
        }
    }

    private func database() throws -> ReedenStore {
        if let store {
            try session.check(window: window, archive: activeArchive)
            return store
        }
        let selected = try location.activeID()
        try session.check(window: window, archive: selected)
        activeArchive = selected
        let url = try location.activeURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let s = try ReedenStore(path: url.path)
        store = s
        return s
    }
    func reload() async {
        let token=UUID();reloadToken=token
        do {let s=try database(),archive=activeArchive
            let hold=try await s.sourcePrivacyHold(account:account)
            guard token==reloadToken,archive==activeArchive else{return}
            if let hold {
                currentHold=hold;visibility = .held;pending=nil;books=[];days=[];categories=[];summary=nil;manualTotal=nil
                do{try invalidateDigest(disable:true)}catch{message="摘要撤权失败，请勿使用旧摘要。"}
                logs=(try? await s.diagnostics(account:account)) ?? [];return
            }
            let nextOpen = try await s.pendingConflicts(account: account)
            let nextSummary=try await s.summary(account:account),nextBooks=try await s.books(account:account),nextDays=try await s.days(account:account),nextLogs=try await s.diagnostics(account:account),nextCategories=try await s.shelves(account:account),nextManual=try await s.manualSeconds(account:account),nextLocalCount=try await s.localWorkCount(account:account)
            guard token==reloadToken,archive==activeArchive else{return}
            if try await s.sourcePrivacyHold(account:account) != nil {guard token==reloadToken,archive==activeArchive else{return};await reload();return}
            guard token==reloadToken,archive==activeArchive else{return}
            currentHold=nil;visibility = .available;summary=nextSummary;books=nextBooks;days=nextDays;logs=nextLogs;categories=nextCategories;manualTotal=nextManual;localCount=nextLocalCount
            openConflicts = nextOpen
            readConnectionState()
            generation += 1
            await refreshDigest()
        }catch{if token==reloadToken{visibility = .unavailable;try? invalidateDigest(disable:true);message="无法读取本地档案。"}}
    }
    func prepare(_ url: URL) async {
        guard sceneActive, visibility == .available, !busy, pending == nil else { return }
        busy = true
        defer { previewTask = nil; busy = false }
        do {
            let store = try database(), source = account
            let task = Task.detached(priority: .userInitiated) {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                try Task.checkCancellation()
                let data = try BoundedLocalFile.read(url, maxBytes: 100 * 1024 * 1024)
                try Task.checkCancellation()
                let preview = try ReedenBackup.read(data)
                try Task.checkCancellation()
                return try await store.prepareImport(preview, account: source)
            }
            previewTask = task
            let plan = try await task.value
            guard !task.isCancelled, sceneActive, visibility == .available else { return }
            try session.check(window: window, archive: activeArchive)
            pending = plan
        } catch is CancellationError {
            return
        } catch BackupSyncError.unrelatedLibrary {
            message = "相同书籍编号对应不同 ISBN，无法安全合并关联记录。请使用独立档案导入。"
        } catch { await fail(Self.errorCode(error)) }
    }
    private static func errorCode(_ error:Error)->String {
        guard let e=error as? ReedenError else{return "IMPORT_PARSE_FAILED"}
        switch e {
        case .invalidArchive:return "IMPORT_ARCHIVE_INVALID"
        case .unsupportedArchive:return "IMPORT_ARCHIVE_UNSUPPORTED"
        case .sizeLimit:return "IMPORT_LIMIT"
        case .missingTable,.unsupportedVersion:return "IMPORT_SCHEMA_UNSUPPORTED"
        case .duplicateIdentity,.orphan:return "IMPORT_IDENTITY_CONFLICT"
        case .unsupportedPrivacyState:return "IMPORT_PRIVACY_UNSUPPORTED"
        default:return "IMPORT_PARSE_FAILED"
        }
    }
    func commit(_ plan: ReedenImportPlan, confirmSeparateLibrary: Bool) async {
        guard sceneActive, visibility == .available, !busy, pending?.id == plan.id else { return }
        pending = nil
        busy = true
        defer { busy = false }
        do {
            let result = try await database().commitImport(plan, account: account,
                                                          confirmSeparateLibrary: confirmSeparateLibrary)
            await reload()
            message = importSummary(result)
        } catch ReedenError.stalePlan {
            await reload()
            message = "档案已变化。请重新选择备份，核对最新预览。"
        } catch { await fail("IMPORT_WRITE_FAILED") }
    }
    private func refreshArchiveWindows() throws {
        try session.visibilityChanged(window: window, archive: activeArchive)
        NotificationCenter.default.post(name: selectionChanged, object: nil)
        NotificationCenter.default.post(name: BookLogBackgroundRefresh.authorizationDidChange, object: nil)
    }

    func fail(_ code:String) async {
        if code == "IMPORT_PRIVACY_UNSUPPORTED" {
            visibility = .held;pending=nil;reloadToken=UUID();books=[];days=[];categories=[];summary=nil;manualTotal=nil
            do{try invalidateDigest(disable:true)}catch{message="摘要撤权失败，请勿使用旧摘要。"}
            do{let s=try database();try await s.recordFailure(account:account,code:code);try refreshArchiveWindows()}
            catch{visibility = .unavailable;message="无法持久化隐私保护状态，档案已停止展示。";return}
            message="来源含未支持的私密或删除标记，旧档案已暂停展示，数据未删除。"+(digestWriteBlocked ? " 摘要撤权失败，请勿使用旧摘要。":"");return
        }
        if let s=try? database(){try? await s.recordFailure(account:account,code:code);logs=(try? await s.diagnostics(account:account)) ?? logs}
        message="导入未完成。可在帮助与诊断中查看记录。"
    }
    func acknowledgeHold() async throws {
        guard visibility == .held,!busy,let currentHold else{throw ReedenError.stalePlan}
        busy=true;defer{busy=false};let s=try database()
        // Local review is not confirmation of upstream privacy. Stop automatic access first.
        try invalidateDigest(disable:true)
        if allowExternalConnections {try ConnectionKeychain.remove(archive:activeArchive)}
        savedConnection=false;automaticRefresh=false;try notifyConnectionChange()
        try await s.acknowledgeSourceHold(account:account,expected:currentHold);try refreshArchiveWindows()
    }
    func bookDays(_ id:String) async throws->[DayTotal] {try await database().days(account:account,bookID:id)}
    func notes(_ id:String?,query:String="",offset:Int) async throws->[SourceNote] {try await database().notes(account:account,bookID:id,query:query,limit:100,offset:offset)}
    func search(_ query:String,filter:ShelfFilter,sort:ShelfSort,category:String?,offset:Int) async throws->[SourceBook] {try await database().searchBooks(account:account,query:query,filter:filter,sort:sort,category:category,limit:100,offset:offset)}
    func activeReadings(limit: Int = 100, offset: Int = 0) async throws -> [ActiveReading] {
        try await database().activeReadings(account: account, limit: limit, offset: offset)
    }
    func history(search: String, month: String?, day: String?, offset: Int) async throws -> [ManualHistoryItem] {
        try await database().manualHistory(account: account, query: search, month: month, day: day, offset: offset)
    }
    func calendar(year: Int, month: Int, firstWeekday: Int) async throws -> ReadingCalendarMonth {
        try await database().readingCalendar(account: account, year: year, month: month, firstWeekday: firstWeekday)
    }
    func closed(filter: ClosedRoundFilter, day: String?, query: String, offset: Int) async throws -> [ClosedReading] {
        try await database().closedReadings(account: account, filter: filter, day: day, query: query, offset: offset)
    }
    func reopen(_ round: PersonalRound) async throws {
        guard visibility == .available, !busy else { throw ArchiveRecoveryError.busy }
        busy = true
        defer { busy = false }
        try await database().reopenRound(account: account, expected: round)
        await reload()
    }
    func continuingBooks() async throws->[SourceBook] {try await database().searchBooks(account:account,filter:.reading,sort:.recent,limit:3)}
    func stats(from:String?,to:String?,filter:ReadingStatisticsFilter = .all) async throws->PeriodStatistics {try await database().statistics(account:account,from:from,to:to,filter:filter)}
    func statisticsOptions(_ facet:StatisticsFacet,query:String,offset:Int) async throws->[StatisticsOption] {try await database().statisticsOptions(account:account,facet:facet,query:query,limit:100,offset:offset)}
    func smartShelves() async throws->[SmartShelf] {try await database().smartShelves(account:account)}
    func saveShelf(_ expected:SmartShelf?,name:String,query:String,filter:ShelfFilter,sort:ShelfSort,category:String?) async throws {guard !busy else{throw ArchiveRecoveryError.busy};busy=true;defer{busy=false};_ = try await database().saveSmartShelf(account:account,expected:expected,name:name,query:query,filter:filter,sort:sort,categoryID:category);await reload()}
    func deleteShelf(_ shelf:SmartShelf) async throws {guard !busy else{throw ArchiveRecoveryError.busy};busy=true;defer{busy=false};try await database().deleteSmartShelf(account:account,expected:shelf);await reload()}
    func profile(_ id:String) async throws->BookProfile? {try await database().profile(account:account,id:id)}
    func characters(_ id:String) async throws->[NovelCharacter] {try await database().characters(account:account,bookID:id)}
    func characterNetwork(_ id:String) async throws->CharacterNetwork {try await database().characterNetwork(account:account,bookID:id)}
    func relations(_ id:String) async throws->[NovelRelation] {try await database().relations(account:account,bookID:id)}
    func outline(_ id:String) async throws->[NovelOutline] {try await database().outline(account:account,bookID:id)}
    func integrity() async throws->IntegrityReport {try await database().integrity(account:account)}
    func conflicts(offset: Int, filter: ConflictFilter, query: String) async throws -> [ImportConflict] {
        try await database().conflictDetails(account: account, limit: 100, offset: offset, filter: filter, query: query)
    }
    func conflictReview(_ id:String) async throws->ConflictReview {try await database().reviewConflict(account:account,id:id)}
    func resolve(_ review:ConflictReview,choice:ConflictChoice) async throws {guard !busy else{throw ArchiveRecoveryError.busy};busy=true;defer{busy=false};try await database().resolveConflict(account:account,expected:review,choice:choice);await reload()}
    func workByID(_ id:String) async throws->LibraryWork? {try await database().workByID(account:account,id:id)}
    func editWork(_ work:LibraryWork,title:String,author:String?) async throws {guard !busy else{throw ArchiveRecoveryError.busy};busy=true;defer{busy=false};try await database().editWork(account:account,expected:work,title:title,author:author);await reload()}
    func editEdition(_ edition:LibraryEdition,label:String,format:String?,isbn:String?,publisher:String?) async throws {guard !busy else{throw ArchiveRecoveryError.busy};busy=true;defer{busy=false};try await database().editEdition(account:account,expected:edition,label:label,format:format,isbn:isbn,publisher:publisher);await reload()}
    func editEntry(_ old:ManualReadingEntry,replacement:ManualReadingEntry) async throws {guard !busy else{throw ArchiveRecoveryError.busy};busy=true;defer{busy=false};try await database().editManualEntry(account:account,expected:old,replacement:replacement);await reload()}
    func deleteEntry(_ entry:ManualReadingEntry) async throws {guard !busy else{throw ArchiveRecoveryError.busy};busy=true;defer{busy=false};try await database().deleteManualEntry(account:account,expected:entry);await reload()}

    func localWorks(query:String,offset:Int) async throws->[LibraryWork] {try await database().works(account:account,localOnly:true,query:query,limit:100,offset:offset)}
    func work(_ source:String) async throws->LibraryWork? {try await database().workForSource(account:account,sourceBookID:source)}
    var publicSearchEnabled: Bool { allowExternalConnections }
    func saveCatalogEdition(_ item: CatalogEdition) async throws {
        guard !busy, visibility == .available, allowExternalConnections else { throw CatalogError.unavailable }
        busy = true
        defer { busy = false }
        _ = try await database().addCatalogEdition(account: account, item: item)
        await reload()
    }
    func addEPUB(title: String, author: String?, publisher: String?, isbn: String?) async throws {
        guard !busy, visibility == .available else { throw ArchiveRecoveryError.busy }
        busy = true
        defer { busy = false }
        _ = try await database().addEPUB(account: account, title: title, author: author, publisher: publisher, isbn: isbn)
        await reload()
    }
    func addWork(title:String,author:String?) async throws->LibraryWork {let w=try await database().createWork(account:account,title:title,author:author);await reload();return w}
    func editions(_ work:String) async throws->[LibraryEdition] {try await database().editions(account:account,workID:work)}
    func addEdition(work:String,label:String,format:String?,isbn:String?,publisher:String?) async throws {let _=try await database().createEdition(account:account,workID:work,label:label,format:format,isbn:isbn,publisher:publisher);await reload()}
    func position(_ runID: String) async throws -> ReadingPosition? {
        try await database().position(account: account, runID: runID)
    }
    func updatePosition(_ runID: String, expected: ReadingPosition?, value: ReadingPosition?) async throws {
        guard !busy, visibility == .available else { throw ArchiveRecoveryError.busy }
        busy = true
        defer { busy = false }
        try await database().setPosition(account: account, runID: runID, expected: expected, value: value)
        generation += 1
    }
    func favorite(_ id: String) async throws -> Bool {
        try await database().favorite(account: account, workID: id)
    }
    func setFavorite(_ id: String, enabled: Bool) async throws {
        guard !busy, visibility == .available else { throw ArchiveRecoveryError.busy }
        busy = true
        defer { busy = false }
        try await database().setFavorite(account: account, workID: id, enabled: enabled)
        generation += 1
    }
    func favorites(offset: Int) async throws -> [LibraryWork] {
        try await database().favorites(account: account, offset: offset)
    }
    func rounds(_ edition:String) async throws->[PersonalRound] {try await database().rounds(account:account,editionID:edition)}
    func startRound(edition:String,day:String) async throws {let _=try await database().startRound(account:account,editionID:edition,day:day);await reload()}
    func closeRound(id:String,day:String,state:ReadingRoundState) async throws {try await database().closeRound(account:account,runID:id,day:day,state:state);await reload()}
    func entries(_ id:String) async throws->[ManualReadingEntry] {try await database().manualEntries(account:account,runID:id)}
    func addEntry(_ entry:ManualReadingEntry) async throws {let _=try await database().addManualEntry(account:account,entry:entry);await reload()}
    func personalNotes(workID:String?,query:String,offset:Int) async throws->[PersonalNote] {try await database().personalNotes(account:account,workID:workID,query:query,limit:100,offset:offset)}
    func personalNote(_ id:String) async throws->PersonalNote? {try await database().personalNote(account:account,id:id)}
    func addPersonalNote(workID:String,kind:PersonalNoteKind,title:String,body:String) async throws {guard !busy else{throw ArchiveRecoveryError.busy};busy=true;defer{busy=false};let _=try await database().createPersonalNote(account:account,workID:workID,kind:kind,title:title,body:body);await reload()}
    func editPersonalNote(_ note:PersonalNote,kind:PersonalNoteKind,title:String,body:String) async throws {guard !busy else{throw ArchiveRecoveryError.busy};busy=true;defer{busy=false};try await database().updatePersonalNote(account:account,expected:note,kind:kind,title:title,body:body);await reload()}
    func deletePersonalNote(_ note:PersonalNote) async throws {guard !busy else{throw ArchiveRecoveryError.busy};busy=true;defer{busy=false};try await database().deletePersonalNote(account:account,expected:note);await reload()}
    func monthlyReview(_ year: Int, _ month: Int) async throws -> MonthlyReview {
        try await database().monthlyReview(account: account, year: year, month: month)
    }
    func review(_ year:Int) async throws->AnnualReview {try await database().annualReview(account:account,year:year)}
    var exchangeActions: BookExchangeActions {
        BookExchangeActions(
            storageWarning: { try await self.exchangeStore().cloudStorageWarning() },
            status: { try await self.exchangeStore().exchangeStatus(account: self.account) },
            draft: { resend in try await self.exchangeStore().prepareExchangeExport(account: self.account, resend: resend) },
            inspect: { data, token in
                try await self.exchangeStore().checkExchangeReceipt(data, expected: token, account: self.account)
            },
            pending: { try await self.exchangeStore().pendingExchangeExport(account: self.account) },
            stage: { draft, file in
                let result = try await self.exchangeStore().stageExchangeExport(draft, file: file, account: self.account)
                NotificationCenter.default.post(name: BookLogCloud.cursorChanged, object: nil)
                return result
            },
            abandon: { id in
                try await self.exchangeStore().discardPendingExchange(id: id, account: self.account)
                NotificationCenter.default.post(name: BookLogCloud.cursorChanged, object: nil)
            },
            reviewSaved: { file, plaintext, id in
                try await self.exchangeStore().reviewPendingExchange(file: file, plaintext: plaintext, expected: id,
                                                                     account: self.account)
            },
            sent: { draft in
                try await self.exchangeStore().confirmExchangeExport(draft, account: self.account)
                NotificationCenter.default.post(name: BookLogCloud.cursorChanged, object: nil)
                await self.reload()
            },
            preview: { data in
                do { return try await self.exchangeStore().previewExchange(data, account: self.account) }
                catch BookExchangeError.parallelRounds {
                    try Task.checkCancellation()
                    return try await self.exchangeStore().reviewParallelExchange(data, account: self.account)
                }
            },
            commit: { preview, decisions, trust in
                let store = try self.exchangeStore()
                self.busy = true
                defer { self.busy = false }
                let result = try await store.commitExchange(preview, account: self.account, location: self.location,
                                                            choices: decisions, trustNewPair: trust)
                try self.session.check(window: self.window, archive: self.activeArchive)
                NotificationCenter.default.post(name: exchangeChanged, object: nil)
                await self.reload()
                return result
            },
            reset: { token in
                try await BookLogCloud.disconnect(store: self.exchangeStore(), account: self.account,
                                                  location: self.location, expected: token)
                await self.reload()
            },
            recover: { id in try await self.switchArchive(id) }
        )
    }

    private func exchangeStore() throws -> ReedenStore {
        guard sceneActive, visibility == .available, !busy, pending == nil, !revoking else {
            throw ArchiveRecoveryError.busy
        }
        return try database()
    }

    func archiveInventory() async throws -> BookArchiveInventory {
        try await recovery.inventory()
    }
    func prepareRecovery(_ url:URL) async throws->RecoveryPreview {
        guard !busy else{throw ArchiveRecoveryError.busy};busy=true;defer{busy=false}
        let access=url.startAccessingSecurityScopedResource();defer{if access{url.stopAccessingSecurityScopedResource()}}
        return try await recovery.prepare(from:url,using:database())
    }
    func prepareUnlockedBackup(_ data: Data) async throws -> RecoveryPreview {
        guard sceneActive, !busy, visibility == .available else { throw ArchiveRecoveryError.busy }
        busy = true
        defer { busy = false }
        return try await recovery.prepareUnlocked(data, using: database())
    }
    func validateSnapshot(_ backup: TemporaryBookBackup) async throws {
        guard sceneActive, !busy, visibility == .available else { throw ArchiveRecoveryError.busy }
        try await database().validateTemporaryBackup(backup)
        try session.check(window: window, archive: activeArchive)
        try Task.checkCancellation()
        guard sceneActive, visibility == .available else { throw ArchiveRecoveryError.busy }
    }
    func cancelRecovery() async {await recovery.cancel()}
    func activateRecovery(_ id: UUID) async throws {
        let current = try database()
        try await selectArchive { _ = try await recovery.activate(previewID: id, using: current) }
    }
    func switchArchive(_ id: String) async throws {
        try await selectArchive { try await recovery.switchTo(id) }
    }
    func createEmptyArchive() async throws {
        try await selectArchive { _ = try await recovery.createEmptyArchive() }
    }
    private func selectArchive(_ operation: () async throws -> Void) async throws {
        guard !busy else { throw ArchiveRecoveryError.busy }
        busy = true
        defer { busy = false }
        try await session.change(window: window, archive: activeArchive, disable: {
            try invalidateDigest(disable: true)
        }, operation: operation)
        NotificationCenter.default.post(name: selectionChanged, object: nil)
        NotificationCenter.default.post(name: BookLogBackgroundRefresh.authorizationDidChange, object: nil)
    }
    func cover(_ workID:String) async throws->Data? {try await database().cover(account:account,workID:workID)}
    func setCover(_ workID:String,url:URL) async throws {let s=try database(),archive=activeArchive;let data=try await Task.detached(priority:.userInitiated){try LocalCoverImage.thumbnail(from:url)}.value;try await s.setCover(account:account,workID:workID,jpeg:data);if archive==activeArchive{await reload()}}
    func removeCover(_ workID:String) async throws {try await database().removeCover(account:account,workID:workID);await reload()}
    func snapshot() async throws -> TemporaryBookBackup {
        guard visibility == .available, !busy else { throw ArchiveRecoveryError.busy }
        busy = true
        defer { busy = false }
        let result = try await database().temporaryBackup(directory: FileManager.default.temporaryDirectory)
        try session.check(window: window, archive: activeArchive)
        guard visibility == .available else { throw ReedenError.sourceHeld }
        return result
    }
    func currentConnection(noninteractive: Bool = false) throws -> DAVConnectionSettings? {
        guard allowExternalConnections else { return nil }
        _ = try database()
        return try ConnectionKeychain.load(archive: activeArchive, noninteractive: noninteractive)
    }
    func readConnectionState() {
        do {
            let settings = try currentConnection(noninteractive: true)
            savedConnection = settings != nil
            automaticRefresh = (try? settings?.allowsForegroundRefresh(at: location)) == true
            foregroundConsentNeeded = settings?.autoRefresh == true && !automaticRefresh
            refreshWhileOpen = automaticRefresh && settings?.refreshWhileOpen == true
            backgroundGranted = (try? settings?.allowsBackgroundRefresh(at: location)) == true
            allowsAutomaticCellular = settings?.allowsCellularForAutomatic ?? true
            let denied = try settings?.automaticAccessPaused(at: location, account: account) ?? false
            if denied != automaticAccessPaused {
                automaticAccessPaused = denied
                NotificationCenter.default.post(name: BookLogBackgroundRefresh.authorizationDidChange, object: nil)
            }
            connectionUnavailable = false
        } catch {
            connectionUnavailable = true
            backgroundGranted = false
            refreshWhileOpen = false
            automaticRefresh = false
        }
    }
    private func notifyConnectionChange() throws {
        try session.connectionChanged(window: window, archive: activeArchive)
        NotificationCenter.default.post(name: connectionChanged, object: nil)
        NotificationCenter.default.post(name: BookLogBackgroundRefresh.authorizationDidChange, object: nil)
    }

    func changeBackgroundRefresh(_ enabled: Bool, expectedScope: UUID?) throws {
        guard sceneActive, (!busy || downloading), !revoking, visibility == .available,
              let existing = try currentConnection(), existing.receiptScope == expectedScope
        else { throw ArchiveRecoveryError.busy }
        session.stopBackgroundRefresh()
        let changed = try existing.settingBackgroundRefresh(enabled, location: location)
        try ConnectionKeychain.save(changed, archive: activeArchive)
        backgroundGranted = enabled
        NotificationCenter.default.post(name: connectionChanged, object: nil)
        NotificationCenter.default.post(name: BookLogBackgroundRefresh.authorizationDidChange, object: nil)
    }
    func changeCellularAccess(_ allowed: Bool, expectedScope: UUID?) throws {
        guard sceneActive, (!busy || downloading), !revoking, visibility == .available,
              let connection = try currentConnection(), connection.receiptScope == expectedScope
        else { throw ArchiveRecoveryError.busy }
        session.stopAutomaticRefresh()
        session.stopBackgroundRefresh()
        try ConnectionKeychain.save(connection.settingAutomaticCellularAccess(allowed), archive: activeArchive)
        allowsAutomaticCellular = allowed
        NotificationCenter.default.post(name: connectionChanged, object: nil)
        NotificationCenter.default.post(name: BookLogBackgroundRefresh.authorizationDidChange, object: nil)
    }

    func changeAutomaticRefresh(_ enabled: Bool, whileOpen: Bool? = nil) throws {
        guard sceneActive, (!busy || downloading), !revoking, visibility == .available,
              let existing = try currentConnection() else { throw ArchiveRecoveryError.busy }
        let changed = try existing.settingForegroundRefresh(enabled,
            whileOpen: whileOpen ?? (automaticRefresh && existing.refreshWhileOpen), location: location)
        if !enabled || (existing.refreshWhileOpen && !changed.refreshWhileOpen) {
            session.stopAutomaticRefresh()
        }
        try ConnectionKeychain.save(changed, archive: activeArchive)
        automaticRefresh = changed.autoRefresh
        refreshWhileOpen = changed.refreshWhileOpen
        NotificationCenter.default.post(name: connectionChanged, object: nil)
        NotificationCenter.default.post(name: BookLogBackgroundRefresh.authorizationDidChange, object: nil)
    }
    func refreshSavedConnection(force: Bool = false) async {
        guard sceneActive, !busy, !revoking, visibility == .available else { return }
        do {
            guard let cfg = try currentConnection() else { readConnectionState(); return }
            await synchronize(root: cfg.root, path: cfg.path, user: cfg.user, password: cfg.password,
                              receiptScope: cfg.receiptScope, forceDownload: force, savedSettings: cfg)
        } catch { readConnectionState() }
    }
    func discoverBackups(root:String,user:String,password:String) async throws->[DAVBackupFile] {
        guard visibility == .available,allowExternalConnections,!busy else{throw ArchiveRecoveryError.busy};busy=true;defer{busy=false}
        do {
            try await database().requireSourceAvailable(account: account)
            guard let url=URL(string:root) else{throw DAVError.invalidEndpoint}
            let dav=try WebDAVReadOnly(root:url),credentials=user.isEmpty && password.isEmpty ? nil:try DAVCredentials(username:user,password:password)
            try Task.checkCancellation()
            let files = try await DAVBackupDirectory().files(dav:dav,credentials:credentials)
            try Task.checkCancellation()
            try await database().requireSourceAvailable(account: account)
            return files
        }catch{if let s=try? database(){try? await s.recordFailure(account:account,code:"SYNC_DIRECTORY_FAILED");logs=(try? await s.diagnostics(account:account)) ?? logs};throw error}
    }
    func saveConnection(_ settings:DAVConnectionSettings) async throws->DAVConnectionSettings {
        guard allowExternalConnections, visibility == .available else { throw BackupSyncError.unsupportedResource }
        guard sceneActive, !busy, !revoking, try currentConnection() == nil else { throw ArchiveRecoveryError.busy }
        busy = true
        defer { busy = false }
        let s = try database(), fresh = try settings.retainingScope(from: nil)
        let cfg = try fresh.settingForegroundRefresh(fresh.autoRefresh,
            whileOpen: fresh.refreshWhileOpen, location: location)
        try await s.requireSourceAvailable(account: account)
        try await s.forgetSyncReceipts(account:account)
        try Task.checkCancellation()
        guard sceneActive, try currentConnection() == nil else { throw ArchiveRecoveryError.busy }
        try ConnectionKeychain.save(cfg,archive:activeArchive);savedConnection=true;automaticRefresh=cfg.autoRefresh;try notifyConnectionChange();return cfg
    }
    func revokeConnection() async throws {
        guard allowExternalConnections, sceneActive, !revoking, (!busy || downloading) else {
            throw ArchiveRecoveryError.busy
        }
        revoking = true
        defer { revoking = false }
        let store = try database()
        // Cancel before Keychain I/O. No other window can start a new
        // operation on the main actor until the key is removed or fails.
        try session.connectionChanged(window: window, archive: activeArchive)
        try ConnectionKeychain.remove(archive: activeArchive)
        activeRequest = nil
        savedConnection = false
        automaticRefresh = false
        refreshWhileOpen = false
        syncStatus = nil
        NotificationCenter.default.post(name: connectionChanged, object: nil)
        NotificationCenter.default.post(name: BookLogBackgroundRefresh.authorizationDidChange, object: nil)
        try await store.forgetSyncReceipts(account: account)
    }
    func foregroundRefresh(periodic: Bool) async {
        guard !Task.isCancelled, hostAllowsAutomatic, sceneActive, pending == nil,
              visibility == .available, allowExternalConnections, !busy, !revoking,
              let cfg = try? currentConnection(noninteractive: true),
              cfg.permitsAutomaticRefresh(hostAllowed: hostAllowsAutomatic, active: sceneActive, periodic: periodic),
              (try? cfg.allowsForegroundRefresh(at: location)) == true,
              (try? cfg.automaticAccessPaused(at: location, account: account)) == false
        else { return }
        await synchronize(root: cfg.root, path: cfg.path, user: cfg.user, password: cfg.password,
                          quiet: true, receiptScope: cfg.receiptScope, savedSettings: cfg)
    }
    func synchronize(root: String, path: String, user: String, password: String,
                     quiet: Bool = false, receiptScope: UUID? = nil, forceDownload: Bool = false,
                     savedSettings: DAVConnectionSettings? = nil) async {
        guard !Task.isCancelled, sceneActive, pending == nil, visibility == .available, allowExternalConnections,
              !busy, !revoking, !quiet || hostAllowsAutomatic else { return }
        let request = UUID()
        activeRequest = request
        busy = true
        defer {
            downloading = false
            syncProgress = nil
            activeRequest = nil
            busy = false
        }
        do {
            guard let url = URL(string: root) else { throw DAVError.invalidEndpoint }
            let dav = try WebDAVReadOnly(root: url)
            let sync = BackupSynchronizer(store: try database())
            let credentials = user.isEmpty && password.isEmpty ? nil : try DAVCredentials(username: user, password: password)
            let source = account
            let report: @Sendable (BackupSyncProgress) -> Void = { [weak self] value in
                Task { @MainActor [weak self] in
                    guard let self, self.activeRequest == request else { return }
                    self.syncProgress = value
                }
            }
            downloading = true
            let target = location
            let response = try await session.synchronize(window: window, archive: activeArchive, owner: owner,
                                                         automatic: quiet, saved: receiptScope != nil) {
                if quiet || receiptScope != nil {
                    guard let savedSettings, savedSettings.receiptScope == receiptScope else { throw CancellationError() }
                    return try await sync.synchronizeSaved(savedSettings, location: target, account: source,
                        automatic: quiet, forceDownload: forceDownload,
                        load: { archive in try ConnectionKeychain.load(archive: archive, noninteractive: true) },
                        progress: report)
                }
                return try await sync.synchronize(dav: dav, segments: path.components(separatedBy: "/"),
                                           account: source, credentials: credentials, receiptScope: receiptScope,
                                           forceDownload: forceDownload, progress: report)
            }
            guard let result = response, activeRequest == request else { return }
            switch result {
            case .notModified:
                syncStatus = "已是最新备份"
                await refreshSyncMetadata()
            case .imported(let result):
                syncStatus = importSummary(result)
                if result.inserted + result.updated + result.conflicts == 0 { await refreshSyncMetadata() }
                else { await reload() }
            }
        } catch {
            let privacy = (error as? ReedenError) == .unsupportedPrivacyState || (error as? ReedenError) == .sourceHeld
            guard activeRequest == request || privacy else { return }
            if (error as? BackupSyncError) == .busy {
                syncStatus = "另一个窗口正在同步。"
                return
            }
            syncStatus = statusText(for: BackupSynchronizer.diagnosticCode(error))
            if privacy {
                visibility = .held;pending=nil;reloadToken=UUID();books=[];days=[];categories=[];summary=nil;manualTotal=nil
                do{try invalidateDigest(disable:true)}catch{message="摘要撤权失败，请勿使用旧摘要。"}
                // The synchronizer normally persisted this already. Fail closed if it did not.
                do{let s=try database();if try await s.sourcePrivacyHold(account:account)==nil {try await s.recordFailure(account:account,code:"SYNC_PRIVACY_UNSUPPORTED")};try refreshArchiveWindows()}
                catch{visibility = .unavailable;message="无法持久化隐私保护状态，档案已停止展示。";return}
                message="来源出现未支持的私密或删除标记，已暂停展示旧档案。"+(digestWriteBlocked ? " 摘要撤权失败，请勿使用旧摘要。":"")
            } else { await reload() }
        }
    }
}
private struct BookAppButton: View {
    let action: (() -> Void)?
    var body: some View {
        if let action {
            Button(action: action) { Label("切换应用", systemImage: "square.grid.2x2") }
                .accessibilityIdentifier("shell.switch.books")
        }
    }
}

private struct HeldArchivePage:View {
    @ObservedObject var model:BookModel
    let presentSwitcher: (() -> Void)?
    @State private var confirm = false
    @State private var newArchive = false
    @State private var failed = false
    var body:some View {
        NavigationStack {
            List {
                Section { Label("来源隐私状态待确认",systemImage:"lock.shield").font(.headline);Text("已暂停显示和同步旧档案，原始数据未删除。").foregroundStyle(.secondary) }
                Section { NavigationLink("运行日志"){DiagnosticsPage(model:model)};NavigationLink("切换本机档案"){ArchiveChoicesPage(model:model)} }
                Section { Button("新建独立档案"){newArchive=true}.disabled(model.busy);Button("查看保留的旧档案"){confirm=true}.disabled(model.busy) }
            }.navigationTitle("档案保护")
            .toolbar { ToolbarItem(placement: .topBarLeading) { BookAppButton(action: presentSwitcher) } }
            .confirmationDialog("仅查看本机旧档案？",isPresented:$confirm,titleVisibility:.visible){
                Button("撤销连接并查看旧档案",role:.destructive){Task{do{try await model.acknowledgeHold()}catch{failed=true}}}
                Button("取消",role:.cancel){}
            }message:{Text("旧档案可能包含来源已经隐藏或删除的内容。此操作不确认来源隐私状态；自动连接和摘要授权将撤销。")}
            .confirmationDialog("新建空白档案？",isPresented:$newArchive,titleVisibility:.visible){Button("新建"){Task{do{try await model.createEmptyArchive()}catch{failed=true}}};Button("取消",role:.cancel){}} message:{Text("保留旧档案及保护状态，不继承连接或摘要授权。")}
            .alert("操作未完成",isPresented:$failed){Button("好",role:.cancel){}}
        }
    }
}
private struct BookRow:View {
    let book:SourceBook;@ObservedObject var model:BookModel
    var body:some View {HStack(spacing:12){BookThumbnail(workID:"source:"+book.id,model:model,width:44,height:60);VStack(alignment:.leading,spacing:5){Text(book.title).font(.headline).lineLimit(2);if let author=book.author,!author.isEmpty{Text(author).font(.subheadline).foregroundStyle(.secondary)};Text(progress(book.progress)).font(.caption).foregroundStyle(.secondary)};Spacer();if let s=book.seconds{Text(duration(s)).font(.caption).foregroundStyle(.secondary).monospacedDigit()}}}
}
private struct ReadingHome:View {
    @ObservedObject var model: BookModel
    let importFile: () -> Void
    let presentSwitcher: (() -> Void)?
    @AppStorage("booklog.home.layout") private var layout = "balanced"
    @State private var continuing: [SourceBook] = []
    @State private var readings: [ActiveReading] = []
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 20) {
            ForEach(ReadingHomeLayout.resolved(layout).sections, id: \.self) { section in homeSection(section) }
            if model.books.isEmpty && model.localCount == 0 {
                ContentUnavailableView("书架为空", systemImage: "books.vertical")
                Button(action: importFile) { Label("导入 Reeden 备份", systemImage: "square.and.arrow.down").padding(12) }
                    .buttonStyle(.plain).modifier(GlassAction()).disabled(model.busy)
            }
        }.padding(Design.spacing) }
        .background(Color(uiColor: .systemGroupedBackground)).navigationTitle("阅读")
        .task(id: model.generation) {
            do {
                let active = try await model.activeReadings(limit: 3)
                try Task.checkCancellation()
                readings = active
            } catch {
                if Task.isCancelled { return }
                readings = []
            }
            do { let books = try await model.continuingBooks(); try Task.checkCancellation(); continuing = books }
            catch { if !Task.isCancelled { continuing = [] } }
        }
        .toolbar { ToolbarItem(placement: .topBarLeading) { BookAppButton(action: presentSwitcher) }
            ToolbarItem(placement: .topBarTrailing) {
            Button(action: importFile) { Image(systemName: "square.and.arrow.down") }.accessibilityLabel("导入备份").disabled(model.busy)
        } }
    }
    @ViewBuilder private func homeSection(_ section: ReadingHomeSection) -> some View {
        switch section {
        case .overview:
            if !model.books.isEmpty { Surface {
                Text("Reeden 累计阅读").font(.subheadline).foregroundStyle(.secondary)
                Text(duration(model.summary?.seconds)).font(.largeTitle.bold()).monospacedDigit()
                HStack { Label("\(model.summary?.days ?? 0) 天", systemImage: "calendar"); Spacer(); Label("\(model.summary?.readBooks ?? 0) 本", systemImage: "book") }.font(.subheadline).foregroundStyle(.secondary)
            } }
        case .personal:
            Surface {
                NavigationLink { PersonalWorksPage(model: model) } label: {
                    LabeledContent("自建书籍与版本", value: "\(model.localCount) 本")
                }
                if let manual = model.manualTotal {
                    NavigationLink { ReadingActivityPage(model: model, mode: .history(month: nil)) } label: {
                        LabeledContent("手工阅读记录", value: duration(manual))
                    }
                }
            }
            if !readings.isEmpty {
                Surface {
                    Text("正在阅读").font(.title3.bold())
                    ForEach(readings) { entry in ActiveReadingLink(item: entry, model: model) }
                    NavigationLink("全部在读轮次") { ReadingActivityPage(model: model, mode: .active) }
                }
            }
        case .goal:
            if !model.books.isEmpty { Surface { GoalSummary(days: model.days); NavigationLink("阅读目标") { GoalPage() } } }
        case .heatmap:
            if !model.books.isEmpty { Surface { Text("阅读足迹").font(.title3.bold()); ReadingHeatmap(days: model.days, anchor: Date(), weeks: 13); NavigationLink("完整热力图") { HeatmapPage(model: model) } } }
        case .recent:
            if !model.books.isEmpty { Surface { Text("最近有记录的日期").font(.title3.bold()); ReadingChart(days: Array(model.days.prefix(14))); NavigationLink("全部阅读记录") { DayList(days: model.days) } } }
        case .library:
            if !model.books.isEmpty {
                Surface {
                    Text("继续阅读").font(.title3.bold())
                    ForEach(continuing) { book in
                        NavigationLink { BookDetail(book: book, model: model) } label: { BookRow(book: book, model: model) }.buttonStyle(.plain)
                    }
                    NavigationLink("全部在读") { ShelfResults(model: model, heading: "全部在读", initialFilter: .reading, initialSort: .recent).bookDetail() }
                    NavigationLink("全部书籍") { ShelfResults(model: model, heading: "全部书籍").bookDetail() }
                }
            }
        }
    }
}
private struct LibraryPage:View {
    @ObservedObject var model:BookModel
    var body:some View {ScrollView{VStack(alignment:.leading,spacing:20){
        Surface {
            NavigationLink { ShelfResults(model:model,heading:"全部书籍").bookDetail() } label: {
                Label("搜索书名、作者或标签", systemImage:"magnifyingglass").foregroundStyle(.secondary)
            }
            if model.publicSearchEnabled {
                Divider()
                NavigationLink {
                    CatalogSearchPage { item in try await model.saveCatalogEdition(item) }.bookDetail()
                } label: {
                    Label("在线查找书籍", systemImage: "globe")
                }
            }
        }
        Surface {
            NavigationLink("自建书籍与版本") { PersonalWorksPage(model: model) }
            Divider()
            NavigationLink("在读轮次") { ReadingActivityPage(model: model, mode: .active) }
            Divider()
            NavigationLink("已结束轮次") { ReadingActivityPage(model: model, mode: .closed(day: nil)) }
            Divider()
            NavigationLink { FavoriteWorksPage(model: model) } label: {
                Label("我的收藏", systemImage: "heart")
            }
        }
        Surface{NavigationLink{SmartShelfPage(model:model)}label:{Label("自定义智能书架",systemImage:"square.stack")}}
        Text("智能书架").font(.title3.bold())
        LazyVGrid(columns:[GridItem(.adaptive(minimum:140),spacing:12)],spacing:12){ForEach(ShelfFilter.allCases,id:\.self){filter in NavigationLink{ShelfResults(model:model,heading:filter.label,initialFilter:filter).bookDetail()}label:{Surface{Image(systemName:filter.glyph).font(.title2).foregroundStyle(Design.accent);Text(filter.label).font(.headline)}}.buttonStyle(.plain)}}
        if !model.categories.isEmpty {Surface{Text("分类").font(.title3.bold());ForEach(model.categories.prefix(4)){c in NavigationLink{ShelfResults(model:model,heading:c.name,category:c.id).bookDetail()}label:{LabeledContent(c.name,value:String(c.count))}};NavigationLink("全部分类"){CategoryPage(model:model)}}}
    }.padding(Design.spacing)}.background(Color(uiColor:.systemGroupedBackground)).navigationTitle("书架")}
}
private extension ShelfFilter {var label:String {switch self{case .all:return "全部书籍";case .reading:return "有阅读进度";case .finished:return "已完成";case .unread:return "明确未读";case .notes:return "含笔记"}};var glyph:String{switch self{case .all:return "books.vertical";case .reading:return "book";case .finished:return "checkmark.circle";case .unread:return "bookmark";case .notes:return "note.text"}}}
private extension ShelfSort {var label:String {switch self{case .title:return "书名";case .time:return "阅读时长";case .recent:return "最近阅读"}}}
private struct CategoryPage:View {@ObservedObject var model:BookModel;var body:some View{List(model.categories){c in NavigationLink{ShelfResults(model:model,heading:c.name,category:c.id)}label:{LabeledContent(c.name,value:String(c.count))}}.navigationTitle("全部分类").bookDetail()}}
private struct ShelfResults:View {
    @ObservedObject var model:BookModel;let heading:String,category:String?
    @AppStorage("booklog.shelf.layout") private var layout="list"
    @State private var filter:ShelfFilter;@State private var sort:ShelfSort;@State private var search="";@State private var results:[SourceBook]=[];@State private var more=false;@State private var loading=false;@State private var failed=false;@State private var token=UUID()
    init(model:BookModel,heading:String,category:String?=nil,initialFilter:ShelfFilter = .all,initialSort:ShelfSort = .title,initialQuery:String=""){self.model=model;self.heading=heading;self.category=category;_filter=State(initialValue:initialFilter);_sort=State(initialValue:initialSort);_search=State(initialValue:initialQuery)}
    private var key:String{"\(model.generation)|\(filter.rawValue)|\(sort.rawValue)|\(search)"}
    var body:some View {Group{if layout=="grid"{ScrollView{LazyVGrid(columns:[GridItem(.adaptive(minimum:104),spacing:16)],spacing:20){ForEach(results){book in NavigationLink{BookDetail(book:book,model:model)}label:{VStack(alignment:.leading,spacing:6){BookThumbnail(workID:"source:"+book.id,model:model,width:100,height:144);Text(book.title).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(2);Text(progress(book.progress)).font(.caption).foregroundStyle(.secondary)}.frame(maxWidth:.infinity,alignment:.topLeading)}.buttonStyle(.plain)}}.padding(Design.spacing);pageActions.padding()}}else{List{ForEach(results){book in NavigationLink{BookDetail(book:book,model:model)}label:{BookRow(book:book,model:model)}};pageActions}}}.overlay{if results.isEmpty && !loading && !failed{ContentUnavailableView("暂无匹配书籍",systemImage:"books.vertical")}}.navigationTitle(heading).searchable(text:$search,prompt:"书名、作者、ISBN、标签").toolbar{ToolbarItem(placement:.topBarTrailing){Menu{Picker("布局",selection:$layout){Label("列表",systemImage:"list.bullet").tag("list");Label("封面墙",systemImage:"square.grid.2x2").tag("grid")};Picker("筛选",selection:$filter){ForEach(ShelfFilter.allCases,id:\.self){Text($0.label).tag($0)}};Picker("排序",selection:$sort){ForEach(ShelfSort.allCases,id:\.self){Text($0.label).tag($0)}}}label:{Image(systemName:"line.3.horizontal.decrease").accessibilityLabel("筛选与排序")}}}.task(id:key){await load(reset:true)}.bookDetail()}
    @ViewBuilder private var pageActions:some View{if more{Button("加载更多"){Task{await load(reset:false)}}.disabled(loading)};if failed{Button("重试"){Task{await load(reset:true)}}.disabled(loading)}}
    private func load(reset:Bool) async {if !reset && loading{return};let request=UUID();token=request;loading=true;failed=false;if reset{results=[];more=false};defer{if token==request{loading=false}};do{let page=try await model.search(search,filter:filter,sort:sort,category:category,offset:results.count);try Task.checkCancellation();guard token==request else{return};results+=page;more=page.count==100}catch{if token==request && !Task.isCancelled{failed=true}}}
}
private struct BookDetail:View {
    let book:SourceBook;@ObservedObject var model:BookModel;@State private var profile:BookProfile?;@State private var failed=false
    var body:some View {List {Section{BookRow(book:book,model:model);LabeledContent("进度",value:progress(book.progress));LabeledContent("累计阅读",value:duration(book.seconds));if let p=profile{if let n=p.wordCount{LabeledContent("总字数",value:n.formatted())};if let n=p.chapters{LabeledContent("章节数量",value:n.formatted())}}};Section("阅读档案"){NavigationLink("阅读记录"){BookDayPage(id:book.id,model:model)};NavigationLink("版本与个人阅读轮次"){SourceWorkPage(sourceID:book.id,model:model)};NavigationLink("编辑封面"){CoverEditorPage(workID:"source:"+book.id,model:model)};NavigationLink("来源笔记与摘录"){NotePage(model:model,bookID:book.id)};NavigationLink("个人笔记"){PersonalNotesPage(model:model,workID:"source:"+book.id)};NavigationLink("书籍资料"){ProfilePage(profile:profile)};NavigationLink("自定义目录"){OutlinePage(id:book.id,model:model)};NavigationLink("人物档案"){CharacterPage(id:book.id,model:model)}};Section("数据来源"){LabeledContent("来源",value:"Reeden");if failed{Button("重试"){Task{await load()}}};}}.navigationTitle(book.title).bookDetail().safeAreaInset(edge:.bottom){if let url=reedenURL(book.id){Link(destination:url){Label("在 Reeden 中打开",systemImage:"arrow.up.right.square").font(.headline).padding(.horizontal,22).padding(.vertical,14)}.buttonStyle(.plain).modifier(GlassAction()).padding(.bottom,6)}}.task(id:model.generation){await load()}}
    private func load() async {do{profile=try await model.profile(book.id);failed=false}catch{failed=true}}
}
private func reedenURL(_ id:String)->URL? {var c=URLComponents();c.scheme="reeden";c.host="open_book";c.queryItems=[URLQueryItem(name:"id",value:id)];return c.url}
private struct ProfilePage:View {let profile:BookProfile?;var body:some View{List{if let p=profile{Section("版本"){if let v=p.format{LabeledContent("格式",value:v)};if let v=p.isbn{LabeledContent("ISBN",value:v)};if let v=p.publisher{LabeledContent("出版社",value:v)};if let v=p.category{LabeledContent("分类",value:v)};if let n=p.chapterIndex{LabeledContent("当前位置索引（从 0 开始）",value:String(n))}};if !p.tags.isEmpty{Section("标签"){ForEach(p.tags,id:\.self){Text($0)}}};if let d=p.description,!d.isEmpty{Section("简介"){Text(d)}};if p.review != nil{Section{NavigationLink("来源书评"){ReviewPage(raw:p.review)}}}}else{ContentUnavailableView("资料未提供",systemImage:"book.closed")}}.navigationTitle("书籍资料").bookDetail()}}
private struct ReviewPage:View {let raw:String?;var body:some View{List{if let raw,let data=raw.data(using:.utf8),let items=(try? JSONSerialization.jsonObject(with:data)) as? [[String:Any]]{ForEach(Array(items.enumerated()),id:\.offset){_,item in if let text=(item["content"] ?? item["text"] ?? item["description"]) as? String{Text(text).textSelection(.enabled)}}}else{ContentUnavailableView("暂无可显示书评",systemImage:"text.bubble")}}.navigationTitle("书评").bookDetail()}}
private struct OutlinePage:View {let id:String;@ObservedObject var model:BookModel;@State private var rows:[NovelOutline]=[];@State private var failed=false;var body:some View{List(rows){r in Text(r.title)}.overlay{if rows.isEmpty{ContentUnavailableView(failed ? "读取失败":"暂无自定义目录",systemImage:"list.bullet")}}.navigationTitle("自定义目录").bookDetail().task{do{rows=try await model.outline(id)}catch{failed=true}}}}
private struct CharacterPage:View {let id:String;@ObservedObject var model:BookModel;@State private var people:[NovelCharacter]=[];@State private var failed=false;var body:some View{List{Section{NavigationLink("人物关系图"){CharacterNetworkPage(generation:model.generation,load:{try await model.characterNetwork(id)})};NavigationLink("人物关系列表"){RelationPage(id:id,model:model)}};Section("人物"){ForEach(people){p in NavigationLink{List{if let a=p.aliases{LabeledContent("别名",value:a)};if let c=p.comment{Text(c).textSelection(.enabled)}}.navigationTitle(p.name).bookDetail()}label:{Text(p.name)}};if failed{Text("读取失败").foregroundStyle(.secondary)}}}.navigationTitle("人物档案").bookDetail().task{do{people=try await model.characters(id)}catch{failed=true}}}}
private struct RelationPage:View {let id:String;@ObservedObject var model:BookModel;@State private var rows:[NovelRelation]=[];@State private var failed=false;var body:some View{List(rows){r in VStack(alignment:.leading){Text(r.from+" · "+r.to).font(.headline);if let k=r.kind{Text(k).foregroundStyle(.secondary)};if let c=r.comment{Text(c)}}}.overlay{if rows.isEmpty{ContentUnavailableView(failed ? "读取失败":"暂无人物关系",systemImage:"person.2")}}.navigationTitle("人物关系").bookDetail().task{do{rows=try await model.relations(id)}catch{failed=true}}}}
private struct ReadingChart:View {
    let days:[DayTotal]
    var body:some View {if days.isEmpty{Text("暂无阅读记录").foregroundStyle(.secondary)}else{Chart(Array(days.reversed())){d in BarMark(x:.value("日期",d.day),y:.value("分钟",Double(d.seconds)/60)).foregroundStyle(Design.accent).cornerRadius(4)}.frame(height:146).accessibilityLabel("近期有记录日期的阅读时长")}}
}
private struct ActiveReadingLink: View {
    let item: ActiveReading
    @ObservedObject var model: BookModel
    var body: some View {
        NavigationLink {
            RoundDetailPage(editionID: item.editionID, runID: item.id, model: model)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(item.title).font(.headline)
                Text("\(item.edition) · 第 \(item.round) 次阅读").foregroundStyle(.secondary)
                if let position = item.position {
                    if let chapter = position.chapter { Text(chapter) }
                    if let page = position.page { Label("第 \(page) 页", systemImage: "bookmark") }
                }
                Text(item.lastEntryDay.map { "最近记录 · \($0)" } ?? "开始于 \(item.started)")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private extension ClosedRoundFilter {
    var title: String {
        switch self {
        case .all: return "全部"
        case .finished: return "已读完"
        case .reread: return "重读完成"
        case .abandoned: return "已弃读"
        }
    }
}

private struct ReadingActivityPage: View {
    enum Mode: Equatable {
        case active
        case history(month: String?, day: String? = nil)
        case closed(day: String?)
    }
    @ObservedObject var model: BookModel
    let mode: Mode
    @State private var reading: [ActiveReading] = []
    @State private var records: [ManualHistoryItem] = []
    @State private var ended: [ClosedReading] = []
    @State private var closedFilter = ClosedRoundFilter.all
    @State private var search = ""
    @State private var loading = true
    @State private var failed = false
    @State private var more = false
    @State private var request = UUID()

    var body: some View {
        Group {
            switch mode {
            case .active:
                content.navigationTitle("在读轮次")
            case .closed(let day):
                content.navigationTitle(day == nil ? "已结束轮次" : "当天读完")
                    .searchable(text: $search, prompt: "书名或版本")
            case .history(let month, let day):
                content.navigationTitle((day ?? month).map { "\($0) 手工记录" } ?? "手工阅读历史")
                    .searchable(text: $search, prompt: "书名、版本或日期")
            }
        }
        .bookDetail()
        .task(id: "\(model.generation)|\(closedFilter.rawValue)|\(search)") { await load(reset: true) }
    }

    private var content: some View {
        List {
            if mode == .closed(day: nil) {
                Picker("阅读状态", selection: $closedFilter) {
                    ForEach(ClosedRoundFilter.allCases, id: \.self) { filter in Text(filter.title).tag(filter) }
                }
            }
            ForEach(ended) { item in
                NavigationLink {
                    RoundDetailPage(editionID: item.editionID, runID: item.id, model: model)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.title).font(.headline)
                        Text("\(item.edition) · 第 \(item.number) 次阅读").foregroundStyle(.secondary)
                        Text("\(item.started) – \(item.ended)").font(.subheadline).monospacedDigit()
                        Text("\(item.state.label) · \(duration(item.seconds))").font(.caption)
                    }
                }
            }
            ForEach(reading) { item in ActiveReadingLink(item: item, model: model) }
            ForEach(records) { item in
                NavigationLink {
                    ManualRecordDetailPage(entry: item.entry, model: model)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(item.title).font(.headline)
                        Text("\(item.edition) · 第 \(item.round) 次阅读").foregroundStyle(.secondary)
                        Text("\(item.entry.day) · \(duration(item.entry.seconds))")
                            .font(.subheadline).monospacedDigit()
                        if let value = item.entry.progress {
                            ProgressView(value: Double(value), total: 10_000)
                                .accessibilityLabel("阅读进度").accessibilityValue(progress(value))
                        }
                    }
                }
            }
            if loading { ProgressView("读取中…") }
            else if failed { Button("读取失败，重试") { Task { await load(reset: false) } } }
            else if more { Button("加载更多") { Task { await load(reset: false) } } }
        }
        .overlay {
            if !failed && !loading && reading.isEmpty && records.isEmpty && ended.isEmpty {
                if !search.isEmpty {
                    ContentUnavailableView.search(text: search)
                } else if case .closed = mode {
                    ContentUnavailableView("暂无已结束轮次", systemImage: "books.vertical")
                } else if mode == .active {
                    ContentUnavailableView("暂无在读轮次", systemImage: "book")
                } else {
                    ContentUnavailableView("暂无手工记录", systemImage: "calendar")
                }
            }
        }
    }

    @MainActor private func load(reset: Bool) async {
        guard reset || !loading else { return }
        let token = UUID()
        request = token
        loading = true
        failed = false
        if reset { reading = []; records = []; ended = []; more = false }
        defer { if token == request { loading = false } }
        do {
            switch mode {
            case .active:
                let page = try await model.activeReadings(offset: reading.count)
                try Task.checkCancellation()
                guard request == token else { return }
                reading += page
                more = page.count == 100
            case .closed(let day):
                if reset && !search.isEmpty { try await Task.sleep(for: .milliseconds(180)) }
                let page = try await model.closed(filter: day == nil ? closedFilter : .finished, day: day,
                                                  query: search, offset: ended.count)
                try Task.checkCancellation()
                guard request == token else { return }
                ended += page
                more = page.count == 100
            case .history(let month, let day):
                if reset && !search.isEmpty { try await Task.sleep(for: .milliseconds(180)) }
                let page = try await model.history(search: search, month: month, day: day, offset: records.count)
                try Task.checkCancellation()
                guard request == token else { return }
                records += page
                more = page.count == 100
            }
        } catch { if token == request && !Task.isCancelled { failed = true } }
    }
}

private struct ReadingCalendarPage: View {
    @ObservedObject var model: BookModel
    @State private var anchor: Date
    @State private var selected: String?
    @State private var month: ReadingCalendarMonth?
    @State private var failed = false
    @State private var retry = 0
    private let calendar = Calendar(identifier: .gregorian)
    private var key: String { String(dayKey(anchor).prefix(7)) }
    private var firstWeekday: Int { Calendar.autoupdatingCurrent.firstWeekday }

    init(model: BookModel, date: Date = Date()) {
        self.model = model
        _anchor = State(initialValue: date)
    }

    var body: some View {
        List {
            Section {
                HStack {
                    Button { move(-1) } label: {
                        Image(systemName: "chevron.left").frame(width: 44, height: 44)
                    }.accessibilityLabel("上个月").disabled(key <= "1900-01")
                    Spacer()
                    Text(anchor, format: .dateTime.year().month(.wide)).font(.headline)
                    Spacer()
                    Button { move(1) } label: {
                        Image(systemName: "chevron.right").frame(width: 44, height: 44)
                    }.accessibilityLabel("下个月")
                        .disabled(calendar.isDate(anchor, equalTo: Date(), toGranularity: .month))
                }.buttonStyle(.borderless)
                if let month, month.key == key {
                    ReadingCalendarGrid(month: month, firstWeekday: firstWeekday, selected: selected) { day in
                        selected = day
                    }
                } else if failed { Button("读取失败，重试") { retry += 1 } }
                else { ProgressView("正在读取…") }
            }
            if let month, month.key == key {
                if let cell = month.days.first(where: { $0.id == selected }) {
                    Section(cell.id) {
                        if let seconds = cell.sourceSeconds {
                            NavigationLink {
                                DailySourcePage(day: cell.id, model: model)
                            } label: { LabeledContent("Reeden", value: duration(seconds)) }
                        }
                        if let seconds = cell.manualSeconds {
                            NavigationLink {
                                ReadingActivityPage(model: model, mode: .history(month: key, day: cell.id))
                            } label: { LabeledContent("手工记录", value: duration(seconds)) }
                            .accessibilityIdentifier("book.calendar.manual")
                        }
                        if cell.completedRounds > 0 {
                            NavigationLink {
                                ReadingActivityPage(model: model, mode: .closed(day: cell.id))
                            } label: {
                                LabeledContent("读完轮次", value: String(cell.completedRounds))
                            }
                            if cell.completedRereads > 0 {
                                LabeledContent("其中重读", value: String(cell.completedRereads))
                            }
                        }
                        if !cell.hasRecords { Text("当天暂无记录").foregroundStyle(.secondary) }
                    }
                }
                Section("本月最长连续阅读") {
                    LabeledContent("Reeden", value: "\(month.sourceStreak) 天")
                    LabeledContent("手工记录", value: "\(month.manualStreak) 天")
                }
            }
        }
        .navigationTitle("阅读日历").bookDetail()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("今天") { anchor = Date(); selected = dayKey(anchor) }
            }
        }
        .task(id: "\(key)|\(firstWeekday)|\(model.generation)|\(retry)") {
            failed = false
            month = nil
            do {
                let value = try await model.calendar(year: calendar.component(.year, from: anchor),
                    month: calendar.component(.month, from: anchor), firstWeekday: firstWeekday)
                try Task.checkCancellation()
                guard value.key == key else { return }
                month = value
                if selected?.hasPrefix(key + "-") != true {
                    selected = value.days.last(where: \.hasRecords)?.id ?? dayKey(anchor)
                }
            } catch { if !Task.isCancelled { failed = true } }
        }
    }

    private func move(_ step: Int) {
        guard let start = calendar.dateInterval(of: .month, for: anchor)?.start,
              let date = calendar.date(byAdding: .month, value: step, to: start)
        else { return }
        anchor = date
        selected = nil
    }
}

private struct DailySourcePage: View {
    let day: String
    @ObservedObject var model: BookModel
    @State private var report: PeriodStatistics?
    @State private var failed = false
    @State private var retry = 0

    var body: some View {
        List {
            if let report {
                Section("Reeden 日记录") {
                    LabeledContent("阅读时长", value: duration(report.seconds))
                    LabeledContent("阅读字数", value: report.words?.formatted() ?? "未提供")
                    LabeledContent("读过书籍", value: String(report.books))
                    if !report.ranking.isEmpty {
                        NavigationLink(report.books > report.ranking.count ? "当天排行（前 30）" : "当天阅读排行") {
                            RankingPage(rows: report.ranking, model: model)
                        }
                    }
                }
                if !report.hours.isEmpty {
                    Section("按小时记录 · 独立统计") {
                        ForEach(report.hours) { hour in
                            LabeledContent("\(hour.hour) 时", value: duration(hour.seconds))
                        }
                    }
                }
            } else if failed { Button("读取失败，重试") { retry += 1 } }
            else { ProgressView("正在读取…") }
        }
        .navigationTitle(day).bookDetail()
        .task(id: "\(day)|\(model.generation)|\(retry)") {
            failed = false
            report = nil
            do {
                let data = try await model.stats(from: day, to: day)
                try Task.checkCancellation()
                report = data
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}

private struct ArchivePage:View {
    @ObservedObject var model:BookModel
    var body:some View {List {Section("阅读统计"){NavigationLink("阅读日历"){ReadingCalendarPage(model:model)};NavigationLink("完整统计"){StatisticsPage(model:model)};NavigationLink("月度回顾"){MonthlyReviewPage(model:model)};NavigationLink("年度回顾"){AnnualReviewPage(model:model)};NavigationLink("阅读热力图"){HeatmapPage(model:model)};LabeledContent("Reeden 阅读时长",value:duration(model.summary?.seconds));if let manual=model.manualTotal{LabeledContent("手工记录（独立）",value:duration(manual))};LabeledContent("阅读天数",value:String(model.summary?.days ?? 0));LabeledContent("累计读过",value:String(model.summary?.readBooks ?? 0));LabeledContent("有完成日期的书籍",value:String(model.summary?.finished ?? 0));LabeledContent("阅读字数",value:model.summary?.words.map{String($0)} ?? "未提供");ReadingChart(days:Array(model.days.prefix(14)))};Section{NavigationLink("阅读记录"){DayList(days:model.days)};NavigationLink("手工阅读历史"){ReadingActivityPage(model:model,mode:.history(month:nil))};NavigationLink{NotePage(model:model,bookID:nil)}label:{LabeledContent("来源笔记与摘录",value:String(model.summary?.notes ?? 0))};NavigationLink("个人笔记与书评"){PersonalNotesPage(model:model,workID:nil)}}}.navigationTitle("档案")}
}
private struct DayList:View {
    let days:[DayTotal]
    var body:some View {List(days){day in NavigationLink{List{LabeledContent("阅读时间",value:duration(day.seconds));LabeledContent("阅读字数",value:day.words.map{String($0)} ?? "未提供")}.navigationTitle(day.day).bookDetail()}label:{LabeledContent(day.day,value:duration(day.seconds))}}.navigationTitle("阅读记录").bookDetail()}
}
private struct BookDayPage:View {
    let id:String;@ObservedObject var model:BookModel;@State private var days:[DayTotal]=[];@State private var error=false
    var body:some View {DayList(days:days).overlay{if error{ContentUnavailableView("读取失败",systemImage:"exclamationmark.circle")}}.task{do{days=try await model.bookDays(id)}catch{self.error=true}}}
}
private struct NotePage:View {
    @ObservedObject var model:BookModel;let bookID:String?;@State private var notes:[SourceNote]=[];@State private var more=true;@State private var loading=false;@State private var failed=false;@State private var query="";@State private var requestID=UUID()
    var body:some View {List {ForEach(notes){note in NavigationLink{List{if let text=note.text{Section("摘录"){Text(text).textSelection(.enabled)}};if let comment=note.comment{Section("想法"){Text(comment).textSelection(.enabled)}};if let section=note.section{LabeledContent("章节",value:section)};if let date=note.date{LabeledContent("来源时间",value:date)}}.navigationTitle("笔记详情").bookDetail()}label:{VStack(alignment:.leading){Text(note.text ?? note.comment ?? note.section ?? "书签").lineLimit(2);Text(note.date ?? "时间未提供").font(.caption).foregroundStyle(.secondary)}}};if more{Button(failed ? "重试":"加载更多"){Task{await load()}}.disabled(loading)}}.navigationTitle("笔记与摘录").searchable(text:$query,prompt:"搜索摘录、想法、章节").bookDetail().task(id:query){requestID=UUID();loading=false;notes=[];more=true;await load()}}
    private func load() async {guard !loading else{return};let token=requestID;loading=true;defer{if token==requestID{loading=false}};do{let next=try await model.notes(bookID,query:query,offset:notes.count);try Task.checkCancellation();guard token==requestID else{return};notes+=next;more=next.count==100;failed=false}catch{if token==requestID && !Task.isCancelled{failed=true}}}
}
private struct SettingsPage:View {
    @ObservedObject var model:BookModel;@Binding var theme:String;let importFile:()->Void
    let presentSwitcher: (() -> Void)?
    var body:some View {List {if let presentSwitcher { Section { BookAppButton(action:presentSwitcher) } };Section("数据"){NavigationLink("连接与导入"){List{Section("Reeden"){Button("导入备份",action:importFile).disabled(model.busy);NavigationLink("WebDAV 备份同步"){SyncPage(model:model)};LabeledContent("前台自动刷新",value:model.automaticRefresh ? "已启用":"未启用")};Section("BookLog"){NavigationLink("设备间同步"){BookExchangePage(actions:model.exchangeActions,archives:{ArchiveChoicesPage(model:model)}).bookDetail()};NavigationLink("备份与恢复"){SnapshotPage(model:model)}};Section{NavigationLink("导入日志"){DiagnosticsPage(model:model)}}}.navigationTitle("连接与导入").bookDetail()}};Section("阅读偏好"){NavigationLink("阅读目标"){GoalPage()};if model.digestSupported{NavigationLink("快捷指令与阅读摘要"){ReadingAutomationPage(model:model)}}};Section("外观"){NavigationLink("主题与显示"){ThemePage(theme:$theme).navigationTitle("主题与显示").bookDetail()}};Section("支持"){NavigationLink("帮助与诊断"){List{NavigationLink("常见问题"){List{Section("私密或删除标记"){Text("遇到无法确认的来源私密或删除状态，导入和同步会停止，会暂停展示旧档案并关闭自动采集和摘要。不会自动删除；可在档案保护页面检查日志。")};Section("备份安全吗？"){Text("支持加密的宿主默认提供密码保护，密码无法找回。明文备份包含阅读记录、笔记和封面，务必妥善保管。恢复时先核对内容，启用后会保留原档案。")};Section("设备间同步"){Text("在一台设备创建文件，另一台接收后再回传。首包包括自建作品、版本、个人轮次、手工记录、书签、收藏与笔记。Reeden 作品及其关联记录、封面、账号和授权不会传递。宿主支持时默认加密，请分开传递密码和文件。密码无法找回。未加密文件仅交给可信设备。丢失文件可尝试补存。如已更改相关记录，请在两端断开后重新配对。仅在应用提示保存成功后才交给对方。")};Section("如何在线查书？"){Text("在书架选择在线查找书籍。仅点击查询时向 Open Library 发送输入的书名或 ISBN。核对版本后确认添加，不会替换已有作品。离线可自建书籍或读取 EPUB 资料。")};Section("如何导入？"){Text("在 Reeden 导出备份，然后在连接与导入中选择 .red 文件。")};Section("自动同步"){Text("可授权读取指定 WebDAV .red 文件。可选进入应用时刷新，并单独开启前台每 15 分钟检查。多窗口共用间隔。切到其他应用会停止当前窗口的读取，宿主暂停自动检查后仍可手动同步。若服务器误报无变化，可重新下载并核对。")};Section("后台检查"){Text("宿主支持时，可单独授权当前档案和连接。系统决定执行时机，锁屏、暂停或已有同步时不读取。每次只检查已选文件。大备份请手动同步。恢复副本和更换连接后需重新授权。").accessibilityIdentifier("book.help.background")};Section("快捷指令与阅读摘要"){Text("宿主提供此功能时，可授权生成近期阅读汇总。摘要在跨日、跨时区或两小时后失效。快捷指令只读摘要，不自动同步 Reeden。切换档案需重新授权。")};Section("为什么没有进度？"){Text("来源未提供时显示未知，不推断章节或百分比。")};Section("如何处理导入冲突？"){Text("可按书名、更新时间或记录类型查找冲突，逐条核对后确认。ISBN 指向不同版本时不会覆盖原作品。")};Section("如何查看重读和阅读日历？"){Text("书架的已结束轮次可筛选读完、重读和弃读。最近一轮误结束时可以恢复为在读。档案中的日历按原始日期分开显示 Reeden 和手工时长，连续阅读只计算当月有正时长的日期。")}}.navigationTitle("常见问题").bookDetail()};NavigationLink("运行日志"){DiagnosticsPage(model:model)};NavigationLink("数据完整性检查"){IntegrityPage(model:model)};NavigationLink("导入冲突"){ConflictPage(model:model)}}.navigationTitle("帮助与诊断").bookDetail()}}}.navigationTitle("我的")}
}
private struct ReadingAutomationPage:View {
    @ObservedObject var model:BookModel
    @State private var changing=false
    @State private var failed=false
    @State private var confirming=false
    var body:some View {
        Form {
            Section("阅读摘要") {
                LabeledContent("共享状态",value:model.digestEnabled ? "已启用":"未启用")
                if model.digestEnabled {
                    Button("刷新摘要"){Task{await model.refreshDigest()}}.disabled(model.busy || changing)
                    Button("关闭摘要",role:.destructive){update(false)}.disabled(model.busy || changing)
                }else{Button("启用摘要"){confirming=true}.disabled(model.busy || changing)}
            }
            if case .available(let digest)=model.digestStatus {
                Section("最近生成") {
                    LabeledContent("日期",value:digest.day)
                    LabeledContent("Reeden 已导入",value:duration(digest.sourceSeconds))
                    LabeledContent("手工补录",value:duration(digest.manualSeconds))
                    LabeledContent("生成时间"){Text(digest.generatedAt,style:.time)}
                    LabeledContent("有效至"){Text(digest.expiresAt,style:.time)}
                }
            }else if model.digestEnabled{Section{Text("摘要需要刷新").foregroundStyle(.secondary)}}
            Section("隐私"){Label("仅共享汇总数值",systemImage:"lock.shield");Label("切换档案后需重新授权",systemImage:"checkmark.shield")}
        }.navigationTitle("快捷指令与摘要").bookDetail()
        .confirmationDialog("允许系统读取近期阅读汇总？",isPresented:$confirming,titleVisibility:.visible){Button("启用"){update(true)};Button("取消",role:.cancel){}} message:{Text("不包含书名或笔记；摘要最多有效两小时，不代表来源已实时同步。")}
        .alert("摘要设置未完成",isPresented:$failed){Button("好",role:.cancel){}}
        .task {await model.refreshDigest()}
    }
    private func update(_ enabled:Bool){changing=true;Task{defer{changing=false};do{try await model.setDigestEnabled(enabled)}catch{failed=true}}}
}
private struct DiagnosticsPage:View {
    @ObservedObject var model:BookModel
    private var export:String {(["BookLog diagnostics v1 (UTC)"]+model.logs.map{"\($0.date) \($0.code) inserted=\($0.inserted) updated=\($0.updated) conflicts=\($0.conflicts)"}).joined(separator:"\n")}
    var body:some View {List {ForEach(model.logs){log in NavigationLink{List{LabeledContent("错误或事件代码",value:log.code);LabeledContent("时间 UTC",value:log.date);LabeledContent("新增",value:String(log.inserted));LabeledContent("更新",value:String(log.updated));LabeledContent("冲突",value:String(log.conflicts))}.navigationTitle("日志详情").bookDetail()}label:{VStack(alignment:.leading){Text(log.code=="CONFLICT_RESOLVED" ? "冲突已处理":log.code=="IMPORT_OK" ? "导入完成":(log.code.hasPrefix("SYNC_") || log.code.hasPrefix("EXCHANGE_")) ? statusText(for: log.code):log.code == "UNKNOWN" ? "其他事件":"导入失败");Text(log.date+" UTC").font(.caption).foregroundStyle(.secondary)}}}}.navigationTitle("运行日志").bookDetail().toolbar{ToolbarItem(placement:.topBarTrailing){ShareLink(item:export){Image(systemName:"square.and.arrow.up")}.accessibilityLabel("分享脱敏诊断")}}.overlay{if model.logs.isEmpty{ContentUnavailableView("暂无日志",systemImage:"doc.text")}}}
}

private enum BookPalette {static let values:[(String,String,Color)]=[("pine","松间",Color(red:0.30,green:0.43,blue:0.35)),("paper","纸墨",Color(red:0.58,green:0.42,blue:0.25)),("violet","暮紫",Color(red:0.43,green:0.35,blue:0.66)),("rose","藏书阁",Color(red:0.62,green:0.28,blue:0.34)),("blue","月白",Color(red:0.24,green:0.43,blue:0.69)),("graphite","石墨",Color(red:0.39,green:0.40,blue:0.43))];static func color(_ id:String)->Color{values.first{$0.0==id}?.2 ?? values[0].2}}
private struct ThemePage: View {
    @Binding var theme: String
    @AppStorage("booklog.palette") private var palette = "pine"
    @AppStorage("booklog.home.layout") private var layout = "balanced"
    var body: some View {
        Form {
            Section("外观") {
                Picker("显示模式", selection: $theme) { Text("跟随系统").tag("system"); Text("浅色").tag("light"); Text("深色").tag("dark") }
                NavigationLink { HomeLayoutPage(layout: $layout) } label: { LabeledContent("首页布局", value: ReadingHomeLayout.resolved(layout).label) }
            }
            Section("配色") {
                ForEach(BookPalette.values, id: \.0) { item in
                    Button { palette = item.0 } label: {
                        HStack { Circle().fill(item.2).frame(width: 28, height: 28); Text(item.1).foregroundStyle(.primary); Spacer(); if palette == item.0 { Image(systemName: "checkmark").foregroundStyle(Design.accent) } }
                    }
                }
            }
        }.navigationTitle("主题与显示").bookDetail()
    }
}
private extension ReadingHomeLayout {
    var label: String { switch self { case .balanced: return "经典"; case .focus: return "阅读优先"; case .analytics: return "统计优先" } }
    var glyph: String { switch self { case .balanced: return "rectangle.grid.1x2"; case .focus: return "book"; case .analytics: return "chart.bar.xaxis" } }
}
private struct HomeLayoutPage: View {
    @Binding var layout: String
    var body: some View {
        List {
            ForEach(ReadingHomeLayout.allCases) { item in
                Button { layout = item.rawValue } label: {
                    HStack { Label(item.label, systemImage: item.glyph).foregroundStyle(.primary); Spacer(); if ReadingHomeLayout.resolved(layout) == item { Image(systemName: "checkmark").foregroundStyle(Design.accent) } }
                }.accessibilityAddTraits(ReadingHomeLayout.resolved(layout) == item ? .isSelected : [])
            }
        }.navigationTitle("首页布局").bookDetail()
    }
}

private func statusText(for code: String) -> String {
    switch code {
    case "CLOUD_RESERVED": return "已预留云同步发送轮次"
    case "CLOUD_VERIFIED": return "已核对云端同步文件"
    case "EXCHANGE_SENT": return "已保存设备同步文件"
    case "EXCHANGE_APPLIED": return "已合并设备同步文件"
    case "EXCHANGE_RESET": return "已断开设备配对"
    case "SYNC_OK": return "同步完成"
    case "SYNC_NOT_MODIFIED": return "备份无变化"
    case "SYNC_BACKGROUND_OK": return "后台核对完成"
    case "SYNC_BACKGROUND_NOT_MODIFIED": return "后台检查完成，备份无变化"
    case "SYNC_BACKGROUND_LIMIT": return "备份超过后台读取上限，请在前台手动同步。"
    case "SYNC_STALE_PLAN": return "同步期间档案已变化。请核对最新记录后重试。"
    case "SYNC_LIBRARY_MISMATCH": return "来源书库或版本不匹配，未合并。请核对备份或切换至新档案。"
    case "SYNC_AUTH_REQUIRED": return "授权失效，请检查账号或重新连接。"
    case "SYNC_RESOURCE_MISSING": return "未找到所选备份，请检查文件路径。"
    case "SYNC_RATE_LIMIT": return "服务限流，请稍后再试。"
    case "SYNC_OFFLINE": return "当前离线，可继续阅读本地档案。"
    case "SYNC_INTERRUPTED": return "网络中断，请恢复连接后重试。"
    case "SYNC_SERVER_ERROR": return "服务器暂不可用，稍后可重试。"
    case "SYNC_CANCELLED": return "同步已停止"
    case "SYNC_REDIRECT_DENIED": return "已拒绝地址跳转，请核对连接。"
    case "SYNC_DOWNLOAD_LIMIT": return "文件过大，未导入。"
    case "SYNC_PRIVACY_UNSUPPORTED","SYNC_SOURCE_HELD": return "来源保护已启用"
    case "SYNC_CONFIG_INVALID": return "请检查服务器地址和连接设置。"
    case "SYNC_DIRECTORY_FAILED": return "无法读取目录，请检查路径及权限。"
    case "SYNC_FORMAT_INVALID": return "无法识别备份格式"
    default: return "同步未完成，可查看运行日志。"
    }
}

private struct SyncProgressView: View {
    let stage: BackupSyncProgress?

    @ViewBuilder var body: some View {
        switch stage {
        case .checking, nil: ProgressView("检查授权与本地档案…")
        case .downloading(let attempt, let bytes, let expected):
            let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
            let title = attempt == 1 ? "下载备份" : "重新下载"
            if let expected, expected > 0 {
                ProgressView("\(title) · \(size)", value: Double(min(bytes, expected)), total: Double(expected))
            } else {
                ProgressView("\(title) · \(size)")
            }
        case .retrying: ProgressView("网络中断，准备重试…")
        case .decoding: ProgressView("校验备份与隐私标记…")
        case .applying(let processed, let total):
            ProgressView("核对记录 \(processed) / \(total)", value: Double(processed), total: Double(max(1, total)))
        }
    }
}

private struct SyncPage: View {
    @ObservedObject var model: BookModel
    @Environment(\.scenePhase) private var phase
    @Environment(\.bookLogAutomaticRefreshAllowed) private var hostAllowed
    @Environment(\.bookLogBackgroundRefreshSupported) private var supportsBackground
    @State private var showRecheck = false
    @State private var showBackground = false
    @State private var backgroundScope: UUID?
    @State private var root = ""
    @State private var path = ""
    @State private var user = ""
    @State private var password = ""
    @State private var confirm = false
    @State private var save = false
    @State private var auto = false
    @State private var failed = false
    @State private var showRevoke = false
    @State private var showPicker = false
    @State private var endpoint: String?
    @State private var file: String?

    var body: some View {
        Form {
            if !hostAllowed {
                Section {
                    Label("宿主已暂停自动检查", systemImage: "pause.circle")
                        .accessibilityIdentifier("book.sync.paused")
                }
            }
            if !model.publicSearchEnabled {
                Section { Text("当前环境未启用外部连接") }
            } else if model.connectionUnavailable {
                Section {
                    Text("暂时无法访问已保存的连接，原设置已保留。")
                    Button("重新读取") { readSettings() }
                }
            } else if model.savedConnection {
                Section("已授权连接") {
                    if let endpoint { LabeledContent("服务器", value: endpoint) }
                    if let file { LabeledContent("备份文件", value: file) }
                    if model.automaticAccessPaused {
                        Label("服务器拒绝访问，自动检查已暂停。核对权限后点“立即同步”，成功后将恢复已授权的自动检查。", systemImage: "lock.trianglebadge.exclamationmark")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("book.sync.accessDenied")
                    }
                    Button("立即同步") { Task { await model.refreshSavedConnection() } }.disabled(model.busy)
                    Button("重新下载并核对") { showRecheck = true }.disabled(model.busy)
                }.disabled(model.busy || phase != .active || model.revoking)
                Section("自动检查") {
                    Toggle("进入应用时自动刷新", isOn: Binding(get: {
                        model.automaticRefresh
                    }, set: { enabled in
                        do { try model.changeAutomaticRefresh(enabled); failed = false }
                        catch { failed = true; readSettings() }
                    }))
                    if model.foregroundConsentNeeded {
                        Text("档案或授权已变化。核对服务器和文件后，可重新开启前台自动刷新。")
                            .font(.footnote).foregroundStyle(.secondary)
                            .accessibilityIdentifier("book.sync.foregroundConsent")
                    }
                    if model.automaticRefresh {
                        Toggle("前台每 15 分钟检查", isOn: Binding(get: {
                            model.refreshWhileOpen
                        }, set: { value in
                            do { try model.changeAutomaticRefresh(true, whileOpen: value); failed = false }
                            catch { failed = true; readSettings() }
                        }))
                    }
                    if supportsBackground {
                        Toggle("允许系统后台检查", isOn: Binding(get: { model.backgroundGranted }, set: { value in
                            if value { showBackground = true }
                            else { setBackground(false) }
                        })).accessibilityIdentifier("book.sync.background")
                    }
                    Toggle("自动检查允许蜂窝网络", isOn: Binding(get: {
                        model.allowsAutomaticCellular
                    }, set: { allowed in
                        do { try model.changeCellularAccess(allowed, expectedScope: backgroundScope); failed = false }
                        catch { failed = true; readSettings() }
                    })).accessibilityIdentifier("book.sync.cellular")
                }.disabled((model.busy && !model.downloading) || phase != .active || model.revoking)
            } else {
                connection
            }
            Section("同步情况") {
                if model.downloading {
                    SyncProgressView(stage: model.syncProgress)
                    Button("停止同步") { model.stopDownload() }
                } else if let text = model.syncStatus {
                    Text(text)
                } else if let stamp = model.latestSync {
                    Text(statusText(for: stamp.code))
                } else { Text("暂无同步记录").foregroundStyle(.secondary) }
                if let stamp = model.latestSync { LabeledContent("最近尝试（UTC）", value: stamp.date) }
                if let stamp = model.lastSuccessfulCheck {
                    LabeledContent("上次成功（UTC）", value: stamp.date)
                    if stamp.code == "SYNC_OK" || stamp.code == "SYNC_BACKGROUND_OK" {
                        Text("新增 \(stamp.inserted) · 更新 \(stamp.updated) · 冲突 \(stamp.conflicts)")
                            .foregroundStyle(.secondary)
                    }
                }
                if failed { Text("设置未完成，请核对输入和设备权限。").foregroundStyle(.secondary) }
                NavigationLink { ConflictPage(model: model) } label: {
                    LabeledContent("待处理冲突", value: String(model.openConflicts))
                }
                NavigationLink("同步日志") { DiagnosticsPage(model: model) }
            }
            if model.publicSearchEnabled && (model.savedConnection || model.connectionUnavailable) {
                Section {
                    Button("撤销已保存连接", role: .destructive) { showRevoke = true }
                        .disabled((model.busy && !model.downloading) || phase != .active || model.revoking)
                }
            }
        }
        .privacySensitive()
        .opacity(phase == .active ? 1 : 0)
        .accessibilityHidden(phase != .active)
        .navigationTitle("WebDAV 同步").bookDetail()
        .task { readSettings() }
        .onReceive(NotificationCenter.default.publisher(for: connectionChanged)) { _ in
            showPicker = false
            showRevoke = false
            showRecheck = false
            showBackground = false
            root = ""
            path = ""
            user = ""
            save = false
            auto = false
            password = ""
            confirm = false
            readSettings()
        }
        .sheet(isPresented: $showPicker) {
            NavigationStack {
                DAVBackupPicker(model: model, root: root, user: user, password: password) { name in
                    if path != name { path = name; confirm = false }
                }
            }
        }
        .onDisappear { if !showPicker { password = ""; confirm = false } }
        .onChange(of: phase) { _, value in
            if value != .active {
                showPicker = false
                showRevoke = false
                showRecheck = false
                showBackground = false
                password = ""
                confirm = false
            }
        }
        .confirmationDialog("允许后台检查这份备份？", isPresented: $showBackground, titleVisibility: .visible) {
            Button("允许当前档案") { setBackground(true) }
        } message: {
            Text("系统安排时间，仅在设备解锁时读取此连接选定的备份，并合并到当前档案。遵循自动检查的蜂窝网络设置，可随时关闭。")
        }
        .confirmationDialog("重新核对完整备份？", isPresented: $showRecheck, titleVisibility: .visible) {
            Button("重新下载") { Task { await model.refreshSavedConnection(force: true) } }
        } message: { Text("忽略服务器的历史版本标记，完整下载已授权文件。仍会检查重复和冲突。") }
        .confirmationDialog("撤销连接？", isPresented: $showRevoke, titleVisibility: .visible) {
            Button("撤销", role: .destructive) {
                Task {
                    do {
                        try await model.revokeConnection()
                        root = ""; path = ""; user = ""; password = ""
                        confirm = false; save = false; auto = false; failed = false
                    } catch { failed = true }
                    readSettings()
                }
            }
        } message: { Text("仅移除本档案的连接授权和同步回执，书架及阅读记录保留。") }
    }

    @ViewBuilder private var connection: some View {
        Section("连接") {
            TextField("HTTPS WebDAV 目录", text: Binding(get: { root }, set: {
                if root != $0 { root = $0; path = ""; password = ""; confirm = false }
            })).textContentType(.URL).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField("相对路径 / .red 文件", text: Binding(get: { path }, set: {
                if path != $0 { path = $0; confirm = false }
            })).textInputAutocapitalization(.never).autocorrectionDisabled()
            TextField("用户名（可选）", text: Binding(get: { user }, set: {
                if user != $0 { user = $0; password = ""; confirm = false }
            })).textInputAutocapitalization(.never).autocorrectionDisabled()
            SecureField("密码（可选）", text: Binding(get: { password }, set: {
                if password != $0 { password = $0; confirm = false }
            }))
            Button { showPicker = true } label: {
                Label("选择云端备份",systemImage:"folder")
            }.disabled(root.isEmpty || !confirm)
        }.disabled(model.busy || phase != .active)
        Section("授权") {
            Toggle("确认是同一 Reeden 书库", isOn: $confirm)
            Toggle("在本机安全保存连接", isOn: $save)
            if save { Toggle("进入应用时自动刷新", isOn: $auto) }
            Button(save ? "保存并同步" : "仅同步这一次") { Task { await connect() } }
                .disabled(!confirm || root.isEmpty || path.isEmpty)
        }.disabled(model.busy || phase != .active)
    }

    private func setBackground(_ enabled: Bool) {
        guard supportsBackground, phase == .active else { return }
        do {
            try model.changeBackgroundRefresh(enabled, expectedScope: backgroundScope)
            failed = false
        } catch { failed = true; readSettings() }
    }

    private func readSettings() {
        model.readConnectionState()
        let cfg = try? model.currentConnection()
        backgroundScope = cfg?.receiptScope
        endpoint = cfg.flatMap { URL(string: $0.root)?.host }
        file = cfg?.path.components(separatedBy: "/").last
    }

    @MainActor private func connect() async {
        do {
            // A successful save broadcasts a form reset to every window.
            // Keep the initiating choice even if that notification arrives first.
            let persist = save
            var cfg = try DAVConnectionSettings(root: root, path: path, user: user, password: password, autoRefresh: auto && persist)
            if persist { cfg = try await model.saveConnection(cfg); readSettings() }
            password = ""
            confirm = false
            failed = false
            guard phase == .active else { return }
            await model.synchronize(root: cfg.root, path: cfg.path, user: cfg.user, password: cfg.password,
                                    receiptScope: persist ? cfg.receiptScope : nil, savedSettings: persist ? cfg : nil)
        } catch { failed = true; readSettings() }
    }
}
private struct DAVBackupPicker:View {
    @ObservedObject var model:BookModel
    let root:String,user:String,password:String,onSelect:(String)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var files: [DAVBackupFile] = []
    @State private var loaded = false
    @State private var failed = false
    @State private var loading = false
    @State private var attempt = 0
    var body:some View {
        List {
            if loading{ProgressView("读取目录")}
            else if failed{ContentUnavailableView("无法读取目录",systemImage:"exclamationmark.triangle");Button("重试"){attempt+=1}}
            else if loaded && files.isEmpty{ContentUnavailableView("没有可选备份",systemImage:"folder")}
            else{ForEach(files){file in Button{onSelect(file.name);dismiss()}label:{HStack{Label(file.name,systemImage:"doc.zipper").foregroundStyle(.primary);Spacer();if let bytes=file.bytes{Text(ByteCountFormatter.string(fromByteCount:Int64(bytes),countStyle:.file)).font(.caption).foregroundStyle(.secondary)}}}.disabled((file.bytes ?? 0)>100*1024*1024)}}
        }.navigationTitle("选择备份").navigationBarTitleDisplayMode(.inline)
        .toolbar{ToolbarItem(placement:.cancellationAction){Button("取消"){dismiss()}}}
        .task(id:attempt){loading=true;failed=false;defer{loading=false};do{let result=try await model.discoverBackups(root:root,user:user,password:password);try Task.checkCancellation();files=result;loaded=true}catch{if !Task.isCancelled{failed=true}}}
    }
}
private struct BackupShareSheet: UIViewControllerRepresentable {
    let backup: TemporaryBookBackup
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [backup.file], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

@MainActor private struct SnapshotPage: View {
    @ObservedObject var model: BookModel
    @Environment(\.bookLogBackupProtection) private var protection
    @Environment(\.scenePhase) private var phase
    @State private var export: TemporaryBookBackup?
    @State private var preview: RecoveryPreview?
    @State private var sharing = false
    @State private var select = false
    @State private var confirmPlain = false
    @State private var creating = false
    @State private var encrypted = true
    @State private var locked: Data?
    @State private var password = ""
    @State private var confirmation = ""
    @State private var message: String?
    @State private var work: Task<Void, Never>?
    private var busy: Bool { work != nil || model.busy }

    var body: some View {
        List {
            if let protection, creating || locked != nil {
                passwordSection(protection)
            } else {
                Section("独立备份") {
                    Button(export == nil ? "创建独立备份" : "重新创建备份") {
                        resetInput()
                        message = nil
                        if protection == nil { confirmPlain = true }
                        else { creating = true }
                    }
                    .accessibilityIdentifier("book.backup.create")
                    if let export {
                        LabeledContent("文件大小", value: ByteCountFormatter.string(fromByteCount: Int64(export.bytes),
                                                                               countStyle: .file))
                        Button {
                            perform {
                                try await model.validateSnapshot(export)
                                sharing = true
                            }
                        } label: {
                            Label(export.isProtected ? "导出加密备份" : "导出备份（未加密）",
                                  systemImage: "square.and.arrow.up")
                        }
                        Button("移除临时文件") { self.export = nil }
                    }
                }
                Section("恢复档案") {
                    Button("选择备份文件") { select = true }
                        .accessibilityIdentifier("book.backup.restore")
                    NavigationLink("本机档案与切换") { ArchiveChoicesPage(model: model) }
                    LabeledContent("当前档案", value: model.activeArchive == "original" ? "原始档案" : "恢复档案")
                }
            }
            if work != nil { ProgressView("正在处理备份…") }
            if let message { Text(message).foregroundStyle(.secondary) }
        }
        .disabled(busy || phase != .active)
        .navigationTitle("备份与恢复").bookDetail()
        .privacySensitive()
        .accessibilityHidden(phase != .active)
        .opacity(phase == .active ? 1 : 0)
        .toolbar {
            if work != nil { ToolbarItem(placement: .cancellationAction) { Button("取消") { cancel() } } }
        }
        .onDisappear { if !sharing && !select && preview == nil { cancel() } }
        .onChange(of: phase) { _, value in
            if value != .active {
                clearPasswords()
                if !sharing && !select { cancel() }
                if value == .background { sharing = false; export = nil; preview = nil }
            }
        }
        .onChange(of: protection != nil) { _, _ in cancel() }
        .confirmationDialog("创建未加密的独立备份？", isPresented: $confirmPlain, titleVisibility: .visible) {
            Button("创建备份") { create(nil) }
            Button("取消", role: .cancel) { resetInput() }
        } message: {
            Text("包含本档案的阅读记录、笔记和封面。请仅导出到可信位置。")
        }
        .fileImporter(isPresented: $select, allowedContentTypes: [.data]) { result in
            switch result {
            case .success(let url): read(url)
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled { message = "无法读取所选文件。" }
            }
        }
        .sheet(isPresented: $sharing) { if let export { BackupShareSheet(backup: export) } }
        .sheet(item: $preview, onDismiss: { Task { await model.cancelRecovery() } }) { item in
            NavigationStack { RecoveryConfirmPage(preview: item, model: model) }
                .privacySensitive()
                .opacity(phase == .active ? 1 : 0)
                .disabled(phase != .active)
                .accessibilityHidden(phase != .active)
        }
    }

    private func passwordSection(_ provider: BookLogExchangeProtection) -> some View {
        Section {
            if creating {
                Toggle("加密独立备份", isOn: $encrypted)
                    .accessibilityIdentifier("book.backup.encrypt")
                    .onChange(of: encrypted) { _, _ in clearPasswords() }
            }
            if encrypted || locked != nil {
                SecureField("密码（至少 12 个字符）", text: $password)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("book.backup.password")
                if creating {
                    SecureField("再次输入密码", text: $confirmation)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("book.backup.confirm")
                }
                if !password.isEmpty && provider.accepted(password) == nil {
                    Text("至少 12 个字符，最多 1024 个 UTF-8 字节，不能全为空白或包含空字符。")
                        .foregroundStyle(.secondary)
                } else if creating && !confirmation.isEmpty && password != confirmation {
                    Text("两次输入的密码不同。").foregroundStyle(.secondary)
                }
                Button(creating ? "创建加密备份" : "解锁并预览") {
                    if creating { create(provider) }
                    else if let locked { unlock(locked, provider: provider) }
                }
                .accessibilityIdentifier("book.backup.submit")
                .disabled(provider.accepted(password) == nil || (creating && confirmation != password))
            } else {
                Button("创建未加密备份") { confirmPlain = true }
            }
            Button("取消", role: .cancel) { resetInput(); message = nil }
        } header: {
            Text(creating ? "备份保护" : "加密档案")
        } footer: {
            if creating && encrypted { Text("加密支持最大 64 MB 的备份。密码无法找回。") }
            else if !creating { Text("预览后确认启用，原档案将保留。") }
        }
    }

    private func clearPasswords() {
        password = ""
        confirmation = ""
    }
    private func resetInput() {
        clearPasswords()
        locked = nil
        confirmPlain = false
        creating = false
        encrypted = true
    }
    private func cancel() {
        work?.cancel()
        resetInput()
        export = nil
        preview = nil
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        message = nil
        work = Task {
            defer { work = nil }
            do {
                try Task.checkCancellation()
                try await operation()
            } catch {
                guard !Task.isCancelled else { return }
                export = nil
                if error is BookCloudStorageIssue {
                    message = archiveSpaceNotice
                } else if (error as? ReedenError) == .sizeLimit {
                    message = "加密备份上限为 64 MB。较大档案可单独确认创建未加密备份。"
                } else if (error as? ReedenError) == .stalePlan {
                    message = "档案已变化，请重新创建备份。"
                } else {
                    message = "操作未完成，原档案已保留。请检查文件、权限和可用空间。"
                }
            }
        }
    }

    private func create(_ provider: BookLogExchangeProtection?) {
        let key = password, repeated = confirmation
        clearPasswords()
        export = nil
        perform {
            let source = try await model.snapshot()
            let result: TemporaryBookBackup
            if let provider {
                result = try await provider.protectBackup(source, password: key, confirmation: repeated)
            } else {
                result = source
            }
            try await model.validateSnapshot(result)
            resetInput()
            export = result
        }
    }
    private func read(_ url: URL) {
        export = nil
        perform {
            let envelope = try await Task.detached(priority: .userInitiated) {
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                return try BookBackupEnvelope.selectedEnvelope(url)
            }.value
            try Task.checkCancellation()
            guard phase == .active else { throw CancellationError() }
            if let envelope {
                guard let protection, protection.recognizes(envelope) else {
                    message = "请使用支持此加密备份格式的宿主打开文件。"
                    return
                }
                locked = envelope
            } else {
                try await showPreview(model.prepareRecovery(url))
            }
        }
    }
    private func unlock(_ bytes: Data, provider: BookLogExchangeProtection) {
        let key = password
        clearPasswords()
        perform {
            let data: Data
            do { data = try await provider.unlockBackup(bytes, password: key) }
            catch {
                if !Task.isCancelled { message = "密码不正确或备份已损坏，请重试。" }
                return
            }
            try Task.checkCancellation()
            try await showPreview(model.prepareUnlockedBackup(data))
            resetInput()
        }
    }
    private func showPreview(_ item: RecoveryPreview) async throws {
        guard !Task.isCancelled, phase == .active else {
            await model.cancelRecovery()
            throw CancellationError()
        }
        preview = item
    }
}

private let archiveSpaceNotice = "可用空间不足或无法确认。请在系统设置中检查设备储存空间后重试，原档案和历史副本已保留。"

private struct RecoveryConfirmPage: View {
    let preview: RecoveryPreview
    @ObservedObject var model: BookModel
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        List {
            Section("备份预览") {
                if preview.privacyHeld {
                    Label("档案保护已启用", systemImage: "lock.shield")
                } else {
                    LabeledContent("来源书籍", value: preview.sourceBooks.map(String.init) ?? "未提供")
                    LabeledContent("自建作品", value: preview.personalWorks.map(String.init) ?? "未提供")
                    LabeledContent("笔记", value: preview.notes.map(String.init) ?? "未提供")
                    LabeledContent("来源时长", value: duration(preview.sourceSeconds))
                    LabeledContent("手工时长", value: duration(preview.manualSeconds))
                }
            }
            Section {
                Text("启用独立恢复档案，原档案不会被覆盖。").font(.footnote).foregroundStyle(.secondary)
                if busy { ProgressView("正在验证档案…") }
                if let message { Text(message).foregroundStyle(.secondary) }
            }
        }
        .navigationTitle("确认恢复").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(busy) }
            ToolbarItem(placement: .confirmationAction) {
                Button("启用") {
                    guard !busy else { return }
                    busy = true
                    message = nil
                    Task {
                        defer { busy = false }
                        do { try await model.activateRecovery(preview.id); dismiss() }
                        catch { message = error is BookCloudStorageIssue ? archiveSpaceNotice : "恢复未完成，原档案已保留。" }
                    }
                }.disabled(busy)
            }
        }
        .interactiveDismissDisabled(busy)
    }
}

private struct ArchiveChoicesPage: View {
    @ObservedObject var model: BookModel
    @State private var inventory: BookArchiveInventory?
    @State private var selected: ArchiveChoice?
    @State private var failed = false
    @State private var busy = false
    @State private var newArchive = false

    var body: some View {
        List {
            if let inventory {
                Section {
                    ForEach(inventory.choices) { choice in
                        archiveButton(choice, bytes: inventory.mainFileBytes[choice.id])
                    }
                } header: {
                    Text("本机档案 · \(inventory.choices.count)")
                } footer: {
                    Text("大小仅统计数据库主文件，不含写入日志和缓存。切换档案会保留现有副本。")
                }
            } else if !failed {
                ProgressView("正在读取本机档案…")
            }
            Section {
                Button("新建独立档案") { newArchive = true }.disabled(busy || model.busy)
                if busy { ProgressView("正在核对档案…") }
                if failed {
                    Text("操作未完成，原档案已保留。").foregroundStyle(.secondary)
                    Button("重新读取") { Task { await load() } }.disabled(busy)
                }
            }
        }
        .navigationTitle("本机档案")
        .bookDetail()
        .privacySensitive()
        .task { await load() }
        .refreshable { await load() }
        .confirmationDialog("切换阅读档案？", isPresented: Binding(get: { selected != nil },
            set: { if !$0 { selected = nil } }), titleVisibility: .visible, presenting: selected) { choice in
            Button("确认切换") { change(to: choice.id) }
            Button("取消", role: .cancel) {}
        } message: { choice in Text(archiveName(choice)) }
        .confirmationDialog("新建空白档案？", isPresented: $newArchive, titleVisibility: .visible) {
            Button("新建") { change(to: nil) }
            Button("取消", role: .cancel) {}
        } message: { Text("保留旧档案及保护状态，新档案不继承连接或摘要授权。") }
    }

    private func archiveName(_ choice: ArchiveChoice) -> String {
        choice.isOriginal ? "原始档案" : "独立档案 · \(choice.id.prefix(8))"
    }

    private func archiveButton(_ choice: ArchiveChoice, bytes: Int64?) -> some View {
        Button { selected = choice } label: {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(archiveName(choice)).font(.headline)
                    if let date = choice.created {
                        Text(date.formatted()).font(.caption).foregroundStyle(.secondary)
                    }
                    if let bytes {
                        Text("主文件 · \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))")
                            .font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Text("主文件大小未知").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if choice.isActive {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Design.accent)
                        .accessibilityLabel("当前档案")
                }
            }
        }
        .disabled(choice.isActive || busy || model.busy)
        .accessibilityIdentifier(choice.isActive ? "book.archive.current" : "book.archive.other")
    }

    private func load() async {
        do {
            let snapshot = try await model.archiveInventory()
            try Task.checkCancellation()
            inventory = snapshot
            failed = false
        } catch { if !Task.isCancelled { failed = true } }
    }

    private func change(to id: String?) {
        guard !busy else { return }
        busy = true
        failed = false
        Task {
            defer { busy = false }
            do {
                if let id { try await model.switchArchive(id) }
                else { try await model.createEmptyArchive() }
                await load()
            } catch { failed = true }
        }
    }
}
private struct IntegrityPage:View {@ObservedObject var model:BookModel;@State private var report:IntegrityReport?;@State private var failed=false;var body:some View{List{Button("运行检查"){Task{do{report=try await model.integrity();failed=false}catch{failed=true}}};if let r=report{LabeledContent("数据库",value:r.healthy ? "检查通过":"存在异常");LabeledContent("孤立记录",value:String(r.orphanCount));LabeledContent("待处理冲突",value:String(r.conflictCount))};if failed{Text("检查失败")}}.navigationTitle("数据完整性").bookDetail()}}
private enum StatsRange:String,CaseIterable {case day="日",week="周",month="月",year="年",all="全部";func bounds(_ anchor:Date)->(String?,String?){if self == .all{return(nil,nil)};var cal=Calendar(identifier:.gregorian);cal.firstWeekday=2;let component:Calendar.Component=self == .day ? .day:self == .week ? .weekOfYear:self == .month ? .month:.year;guard let interval=cal.dateInterval(of:component,for:anchor),let end=cal.date(byAdding:.day,value:-1,to:interval.end) else{return(nil,nil)};let f=DateFormatter();f.calendar=cal;f.locale=Locale(identifier:"en_US_POSIX");f.timeZone=cal.timeZone;f.dateFormat="yyyy-MM-dd";return(f.string(from:interval.start),f.string(from:end))}}
private struct StatisticsPage:View {@ObservedObject var model:BookModel;@State private var range:StatsRange = .year;@State private var date=Date();@State private var filter=ReadingStatisticsFilter.all;@State private var stats:PeriodStatistics?;@State private var failed=false;private var bounds:(String?,String?){range.bounds(date)};private var key:StatsLoadKey{StatsLoadKey(range:range.rawValue,from:bounds.0,to:bounds.1,generation:model.generation,filter:filter)};var body:some View{ScrollView{VStack(alignment:.leading,spacing:16){Picker("范围",selection:$range){ForEach(StatsRange.allCases,id:\.self){Text($0.rawValue).tag($0)}}.pickerStyle(.segmented);if range != .all{DatePicker("日期",selection:$date,displayedComponents:.date)};Surface{NavigationLink{StatisticsFilterPage(model:model,filter:$filter)}label:{LabeledContent("筛选",value:filter == .all ? "全部书籍":"已筛选")}};if let s=stats{Surface{Text("阅读总览").font(.title3.bold());LazyVGrid(columns:[GridItem(.adaptive(minimum:140))],alignment:.leading,spacing:18){metric("阅读时长",duration(s.seconds));metric("阅读天数",String(s.days));metric("读过书籍",String(s.books));metric("有完成日期",String(s.finished));metric("阅读字数",s.words?.formatted() ?? "未提供");metric("单日最长",duration(s.maximumDay))}};Surface{Text("近期有记录日期").font(.headline);ReadingChart(days:Array(s.daily.prefix(31)));NavigationLink("完整日期记录"){DayList(days:s.daily)}};if !s.hours.isEmpty{Surface{Text("阅读时段").font(.headline);Chart(s.hours){h in BarMark(x:.value("小时",h.hour),y:.value("分钟",Double(h.seconds)/60)).foregroundStyle(Design.accent)}.frame(height:150);LabeledContent("小时记录覆盖时长",value:duration(s.hourlySeconds))}};Surface{Text("阅读排行").font(.headline);ForEach(s.ranking.prefix(3)){r in LabeledContent(r.title,value:duration(r.seconds))};NavigationLink("前 30 名"){RankingPage(rows:s.ranking,model:model)}}}else if failed{ContentUnavailableView("统计读取失败",systemImage:"exclamationmark.circle")}else{ProgressView()}}.padding(Design.spacing)}.background(Color(uiColor:.systemGroupedBackground)).navigationTitle("阅读统计").bookDetail().task(id:key){stats=nil;failed=false;do{let s=try await model.stats(from:bounds.0,to:bounds.1,filter:filter);try Task.checkCancellation();stats=s}catch{if !Task.isCancelled{failed=true}}}}
    private func metric(_ title:String,_ value:String)->some View{VStack(alignment:.leading,spacing:5){Text(title).font(.caption).foregroundStyle(.secondary);Text(value).font(.headline).monospacedDigit()}.frame(maxWidth:.infinity,alignment:.leading)}
}
private struct RankingPage:View {let rows:[ReadingRank];@ObservedObject var model:BookModel;var body:some View{List(Array(rows.enumerated()),id:\.element.id){index,r in if let b=model.books.first(where:{$0.id==r.id}){NavigationLink{BookDetail(book:b,model:model)}label:{LabeledContent("\(index+1). \(r.title)",value:duration(r.seconds))}}else{LabeledContent(r.title,value:duration(r.seconds))}}.navigationTitle("阅读排行 · 前 30").bookDetail()}}

private func dayKey(_ date:Date)->String {let f=DateFormatter();f.calendar=Calendar(identifier:.gregorian);f.locale=Locale(identifier:"en_US_POSIX");f.timeZone=TimeZone.current;f.dateFormat="yyyy-MM-dd";return f.string(from:date)}
private struct GoalPage:View {@AppStorage("booklog.goal.minutes") private var minutes=30;@AppStorage("booklog.goal.words") private var words=10000;var body:some View{Form{Section("每日目标"){Stepper("阅读时长 · \(minutes) 分钟",value:$minutes,in:5...600,step:5);Stepper("阅读字数 · \(words.formatted())",value:$words,in:1000...200000,step:1000)}}.navigationTitle("阅读目标").bookDetail()}}
private struct GoalSummary:View {let days:[DayTotal];@AppStorage("booklog.goal.minutes") private var minutes=30;@AppStorage("booklog.goal.words") private var words=10000;private var today:DayTotal?{days.first{$0.day==dayKey(Date())}};var body:some View{Text("今日目标").font(.title3.bold());goal("阅读时长",value:today.map{Double($0.seconds)/60},target:Double(max(1,minutes)),unit:"分钟");goal("阅读字数",value:today?.words.map(Double.init),target:Double(max(1,words)),unit:"字")};private func goal(_ title:String,value:Double?,target:Double,unit:String)->some View{VStack(alignment:.leading,spacing:6){HStack{Text(title);Spacer();Text(value.map{Int($0).formatted()} ?? "暂无记录").fontWeight(.medium);Text("/ \(Int(target).formatted()) \(unit)").foregroundStyle(.secondary)}.font(.subheadline);ProgressView(value:min(max(0,value ?? 0),target),total:target).tint(Design.accent).accessibilityValue(value.map{String(Int($0/target*100))+"%"} ?? "暂无记录")}}}
private struct HeatCell:Identifiable {let day:String,seconds:Int?;var id:String{day}}
private struct ReadingHeatmap:View {let days:[DayTotal],anchor:Date,weeks:Int
    private var cells:[HeatCell] {var cal=Calendar(identifier:.gregorian);cal.firstWeekday=2;let end=cal.startOfDay(for:anchor);let map=Dictionary(uniqueKeysWithValues:days.map{($0.day,$0.seconds)});return (0..<(weeks*7)).compactMap{i in guard let date=cal.date(byAdding:.day,value:i-weeks*7+1,to:end) else{return nil};let k=dayKey(date);return HeatCell(day:k,seconds:map[k])}}
    private func opacity(_ s:Int?)->Double{guard let s,s>0 else{return 0};return s<900 ? 0.25:s<1800 ? 0.45:s<3600 ? 0.7:1}
    var body:some View{ScrollView(.horizontal,showsIndicators:false){LazyHGrid(rows:Array(repeating:GridItem(.fixed(13),spacing:4),count:7),spacing:4){ForEach(cells){cell in RoundedRectangle(cornerRadius:3).fill(cell.seconds==nil ? Color(uiColor:.tertiarySystemFill):cell.seconds==0 ? Color(uiColor:.secondarySystemFill):Design.accent.opacity(opacity(cell.seconds))).frame(width:13,height:13).accessibilityLabel(cell.day).accessibilityValue(cell.seconds.map{duration($0)} ?? "无来源记录")}}}.frame(height:119);HStack{Text("无记录");Spacer();Text("阅读时长");ForEach([0.25,0.45,0.7,1.0],id:\.self){v in RoundedRectangle(cornerRadius:2).fill(Design.accent.opacity(v)).frame(width:10,height:10)}}.font(.caption).foregroundStyle(.secondary)}
}
private struct HeatmapPage:View {@ObservedObject var model:BookModel;@State private var year=Calendar(identifier:.gregorian).component(.year,from:Date());private var end:Date{var c=Calendar(identifier:.gregorian);c.timeZone=TimeZone.current;return c.date(from:DateComponents(year:year,month:12,day:31)) ?? Date()};var body:some View{ScrollView{VStack(alignment:.leading,spacing:16){Surface{HStack{Button{year=max(1900,year-1)}label:{Image(systemName:"chevron.left").accessibilityLabel("上一年")};Spacer();Text(String(year)).font(.headline).monospacedDigit();Spacer();Button{year=min(Calendar(identifier:.gregorian).component(.year,from:Date()),year+1)}label:{Image(systemName:"chevron.right").accessibilityLabel("下一年")}};ReadingHeatmap(days:model.days.filter{$0.day.hasPrefix(String(year)+"-")},anchor:end,weeks:53);NavigationLink("日期记录"){DayList(days:model.days.filter{$0.day.hasPrefix(String(year)+"-")})}}}.padding(Design.spacing)}.background(Color(uiColor:.systemGroupedBackground)).navigationTitle("阅读热力图").bookDetail()}}

private extension ConflictFilter {
    var title: String {
        switch self {
        case .all: return "全部"
        case .books: return "书籍资料"
        case .reading: return "阅读记录"
        case .notes: return "笔记"
        case .other: return "其他"
        }
    }
}

private struct ConflictPage: View {
    @ObservedObject var model: BookModel
    @State private var rows: [ImportConflict] = []
    @State private var more = false
    @State private var failed = false
    @State private var loading = true
    @State private var request = UUID()
    @State private var filter = ConflictFilter.all
    @State private var search = ""

    var body: some View {
        List {
            Picker("记录类型", selection: $filter) {
                ForEach(ConflictFilter.allCases, id: \.self) { kind in Text(kind.title).tag(kind) }
            }
            ForEach(rows) { item in
                NavigationLink {
                    ConflictReviewPage(id: item.id, model: model)
                } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        if let title = item.bookTitle { Text(title).font(.headline) }
                        Text(conflictKind(item.kind))
                        Text(item.receivedRevision).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if loading { ProgressView("读取中…") }
            else if failed { Button("重新读取") { Task { await load(reset: false) } } }
            else if more { Button("加载更多") { Task { await load(reset: false) } } }
            else if rows.isEmpty {
                ContentUnavailableView(search.isEmpty && filter == .all ? "暂无冲突" : "没有匹配的冲突",
                                       systemImage: "checkmark.shield")
            }
        }
        .searchable(text: $search, prompt: "书名或版本时间")
        .navigationTitle("导入冲突").bookDetail()
        .task(id: "\(model.generation)|\(filter.rawValue)|\(search)") { await load(reset: true) }
    }

    @MainActor private func load(reset: Bool) async {
        guard reset || !loading else { return }
        let token = UUID()
        request = token
        loading = true
        failed = false
        if reset { rows = []; more = false }
        defer { if request == token { loading = false } }
        do {
            if reset && !search.isEmpty { try await Task.sleep(for: .milliseconds(180)) }
            let page = try await model.conflicts(offset: rows.count, filter: filter, query: search)
            try Task.checkCancellation()
            guard request == token else { return }
            rows += page
            more = page.count == 100
        } catch { if request == token && !Task.isCancelled { failed = true } }
    }
}

private func conflictKind(_ kind:String)->String {switch kind{case "book":return "书籍资料";case "read_record":return "每日阅读记录";case "read_record_hourly":return "小时阅读记录";case "book_notes":return "笔记";default:return "来源记录"}}
private struct ConflictReviewPage:View {
    let id:String;@ObservedObject var model:BookModel;@Environment(\.dismiss) private var dismiss
    @State private var review: ConflictReview?
    @State private var choice: ConflictChoice?
    @State private var failed = false
    @State private var saving = false
    var body:some View {List{if let review{Section("记录类型"){Text(conflictKind(review.kind));if let title=review.bookTitle{LabeledContent("作品",value:title)}};Section("当前档案"){if let current=review.current{values(current)}else{Text("未匹配记录").foregroundStyle(.secondary)}};Section("新导入版本"){values(review.incoming)};if !review.changedFields.isEmpty{Section("变更字段"){Text(review.changedFields.map(fieldName).joined(separator:" · ")).font(.footnote).foregroundStyle(.secondary)}};if review.canKeepCurrent{Section{Button("保留当前版本"){choice = .keepCurrent};if review.canResolve{Button("采用导入版本",role:.destructive){choice = .acceptIncoming}}else{Text(review.editionMismatch ? "ISBN 指向不同版本，无法覆盖现有作品。" : "此冲突早于当前版本。").foregroundStyle(.secondary)}}.disabled(saving || model.busy)}else{Section{Label("需进一步核对，暂不覆盖",systemImage:"exclamationmark.shield").foregroundStyle(.secondary)}}}else if !failed{ProgressView()};if failed{Button("重新读取"){Task{await load()}}}}.navigationTitle("冲突详情").bookDetail().task{await load()}.confirmationDialog("确认处理此冲突？",isPresented:Binding(get:{choice != nil},set:{if !$0{choice=nil}}),titleVisibility:.visible,presenting:choice){selected in Button(selected == .keepCurrent ? "保留当前版本":"采用导入版本",role:selected == .acceptIncoming ? .destructive:nil){Task{guard let review else{return};saving=true;defer{saving=false};do{try await model.resolve(review,choice:selected);dismiss()}catch{failed=true;self.review=nil}}}}}
    private func fieldName(_ name: String) -> String {
        let titles = ["update_at":"更新时间", "read_seconds":"时长", "read_progress":"进度",
                      "word_count":"字数", "description":"内容", "comment":"想法",
                      "title":"书名", "author":"作者", "publisher":"出版社",
                      "translator":"译者", "isbn":"ISBN", "date":"日期", "hour":"小时"]
        return titles[name] ?? name
    }
    @ViewBuilder private func values(_ value: ConflictValue) -> some View {
        LabeledContent("版本时间", value: value.revision)
        Group {
            if let t = value.title { LabeledContent("书名", value: t) }
            if let a = value.author { LabeledContent("作者", value: a) }
            if let isbn = value.isbn { LabeledContent("ISBN", value: isbn) }
            if let publisher = value.publisher { LabeledContent("出版社", value: publisher) }
            if let translator = value.translator { LabeledContent("译者", value: translator) }
        }
        Group {
            if let d = value.day { LabeledContent("日期", value: d) }
            if let h = value.hour { LabeledContent("小时", value: String(h)) }
            if let s = value.seconds { LabeledContent("时长", value: "\(s) 秒") }
            if let w = value.words { LabeledContent("字数", value: w.formatted()) }
            if let p = value.progress { LabeledContent("进度", value: progress(p)) }
        }
        if let section = value.section { LabeledContent("章节", value: section) }
        if let text = value.excerpt { noteText("摘录", text) }
        if let comment = value.comment { noteText("想法", comment) }
    }
    private func noteText(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func load() async {do{review=try await model.conflictReview(id);failed=false}catch{review=nil;failed=true}}
}

// Personal archive navigation: work -> editions -> explicitly recorded reading rounds.
private func optionalField(_ s:String)->String? {let t=s.trimmingCharacters(in:.whitespacesAndNewlines);return t.isEmpty ? nil:t}
private extension ReadingRoundState {var label:String {switch self{case .active:return "在读";case .finished:return "已读完";case .abandoned:return "已弃读"}}}
private struct FavoriteWorkButton: View {
    let workID: String
    @ObservedObject var model: BookModel
    @State private var enabled: Bool?
    @State private var failed = false
    var body: some View {
        Group {
            if failed { Button("收藏操作失败，重试") { Task { await load() } } }
            else if let enabled {
                Button {
                    Task {
                        do { try await model.setFavorite(workID, enabled: !enabled) }
                        catch { failed = true }
                    }
                } label: {
                    Label(enabled ? "取消收藏" : "收藏作品", systemImage: enabled ? "heart.fill" : "heart")
                }.disabled(model.busy)
            } else { ProgressView() }
        }.task(id: model.generation) { await load() }
    }
    private func load() async {
        do {
            let value = try await model.favorite(workID)
            try Task.checkCancellation()
            enabled = value
            failed = false
        } catch { if !Task.isCancelled { failed = true } }
    }
}

private struct FavoriteWorksPage: View {
    @ObservedObject var model: BookModel
    @State private var works: [LibraryWork] = []
    @State private var more = false
    @State private var loading = true
    @State private var failed = false
    @State private var request = UUID()
    var body: some View {
        List {
            ForEach(works) { work in
                NavigationLink { WorkEditionsPage(work: work, model: model) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(work.title).font(.headline)
                        if let author = work.author { Text(author).foregroundStyle(.secondary) }
                    }
                }
            }
            if loading { ProgressView() }
            else if failed || more {
                Button(failed ? "重试" : "加载更多") { Task { await load(reset: false) } }
            }
        }
        .overlay {
            if works.isEmpty && !loading && !failed {
                ContentUnavailableView("暂无收藏", systemImage: "heart", description: Text("在作品的版本页添加收藏。"))
            }
        }
        .navigationTitle("我的收藏").bookDetail()
        .task(id: model.generation) { await load(reset: true) }
    }
    private func load(reset: Bool) async {
        let token = UUID()
        request = token
        loading = true
        if reset { works = [] }
        defer { if token == request { loading = false } }
        do {
            let page = try await model.favorites(offset: works.count)
            guard token == request, !Task.isCancelled else { return }
            works += page
            more = page.count == 100
            failed = false
        } catch { if token == request && !Task.isCancelled { failed = true } }
    }
}

private struct PositionSection: View {
    let round: PersonalRound
    @ObservedObject var model: BookModel
    @State private var position: ReadingPosition?
    @State private var editing = false
    @State private var loaded = false
    @State private var failed = false
    var body: some View {
        Section("阅读位置") {
            if failed { Button("读取失败，重试") { Task { await reload() } } }
            else if !loaded { ProgressView() }
            else {
                if let page = position?.page { LabeledContent("页码", value: String(page)) }
                if let chapter = position?.chapter { LabeledContent("章节", value: chapter) }
                if round.state == .active {
                    Button(position == nil ? "记录页码或章节" : "更新阅读位置") { editing = true }.disabled(model.busy)
                } else if position == nil { Text("未记录").foregroundStyle(.secondary) }
            }
        }
        .task(id: model.generation) { await reload() }
        .sheet(isPresented: $editing) {
            NavigationStack { PositionEditor(model: model, runID: round.id, expected: position) }
        }
    }
    private func reload() async {
        do {
            let value = try await model.position(round.id)
            try Task.checkCancellation()
            position = value
            loaded = true
            failed = false
        } catch { if !Task.isCancelled { failed = true } }
    }
}

private struct PositionEditor: View {
    @ObservedObject var model: BookModel
    let runID: String, expected: ReadingPosition?
    @Environment(\.dismiss) private var dismiss
    @State private var page: String
    @State private var chapter: String
    @State private var saving = false
    @State private var failed = false
    @State private var clearing = false

    init(model: BookModel, runID: String, expected: ReadingPosition?) {
        self.model = model
        self.runID = runID
        self.expected = expected
        _page = State(initialValue: expected?.page.map(String.init) ?? "")
        _chapter = State(initialValue: expected?.chapter ?? "")
    }
    private var value: ReadingPosition? {
        guard page.isEmpty || Int(page) != nil else { return nil }
        return try? ReadingPosition(page: Int(page), chapter: optionalField(chapter))
    }
    var body: some View {
        Form {
            Section {
                TextField("页码", text: $page).keyboardType(.numberPad)
                TextField("章节名称或编号", text: $chapter)
            } footer: {
                if !page.isEmpty && value == nil { Text("请输入正整数页码和简短的章节名称。") }
            }
            if expected != nil { Button("清除位置", role: .destructive) { clearing = true } }
            if failed { Text("位置未保存，请重新打开此轮次。").foregroundStyle(.secondary) }
        }
        .navigationTitle("阅读位置").navigationBarTitleDisplayMode(.inline)
        .disabled(saving)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(saving) }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { if let value { Task { await save(value) } } }
                    .disabled(value == nil || saving || model.busy)
            }
        }
        .confirmationDialog("清除此轮阅读位置？", isPresented: $clearing, titleVisibility: .visible) {
            Button("清除", role: .destructive) { Task { await save(nil) } }
        }
        .interactiveDismissDisabled(saving)
    }
    @MainActor private func save(_ newValue: ReadingPosition?) async {
        saving = true
        defer { saving = false }
        do {
            try await model.updatePosition(runID, expected: expected, value: newValue)
            dismiss()
        } catch { failed = true }
    }
}

private struct PersonalWorksPage:View {
    @ObservedObject var model:BookModel
    @State private var works: [LibraryWork] = []
    @State private var query = ""
    @State private var failed = false
    @State private var loading = false
    @State private var more = false
    @State private var create = false
    @State private var request = UUID()
    var body:some View {List{ForEach(works){w in NavigationLink{WorkEditionsPage(work:w,model:model)}label:{VStack(alignment:.leading,spacing:4){Text(w.title).font(.headline);if let a=w.author{Text(a).font(.caption).foregroundStyle(.secondary)}}}};if more || failed{Button(failed ? "重试":"加载更多"){Task{await load(reset:failed)}}.disabled(loading)}}.overlay{if works.isEmpty && !loading && !failed{ContentUnavailableView("暂无自建书籍",systemImage:"books.vertical")}}.searchable(text:$query,prompt:"书名、作者、ISBN").navigationTitle("自建书籍").bookDetail().toolbar{ToolbarItem(placement:.topBarTrailing){Button{create=true}label:{Image(systemName:"plus").accessibilityLabel("新建书籍")}}}.sheet(isPresented:$create){NavigationStack{NewWorkPage(model:model)}}.task(id:"\(query)|\(model.generation)"){await load(reset:true)}}
    private func load(reset:Bool) async {if loading && !reset{return};let token=UUID();request=token;loading=true;failed=false;if reset{works=[];more=false};defer{if token==request{loading=false}};do{let next=try await model.localWorks(query:query,offset:works.count);try Task.checkCancellation();guard token==request else{return};works+=next;more=next.count==100}catch{if token==request && !Task.isCancelled{failed=true}}}
}
private struct NewWorkPage:View {
    @ObservedObject var model:BookModel;@Environment(\.dismiss) private var dismiss
    let expected:LibraryWork?
    @State private var title: String
    @State private var author: String
    @State private var saving = false
    @State private var error = false
    init(model:BookModel,expected:LibraryWork?=nil){self.model=model;self.expected=expected;_title=State(initialValue:expected?.title ?? "");_author=State(initialValue:expected?.author ?? "")}
    @State private var choosing = false
    @State private var reading = false
    @State private var fromEPUB = false
    @State private var publisher = ""
    @State private var isbn = ""
    @State private var importError = false
    var body: some View {
        Form {
            if expected == nil {
                Section {
                    Button {
                        choosing = true
                    } label: {
                        Label("从 EPUB 读取书籍资料", systemImage: "doc.badge.plus")
                    }.disabled(reading || saving)
                    if reading { ProgressView("读取资料…") }
                    if importError { Text("未能读取。请选择未加密、100 MB 以内的 EPUB。").foregroundStyle(.secondary) }
                }
            }
            Section("作品") {
                TextField("书名", text: $title)
                TextField("作者（选填）", text: $author)
            }.disabled(reading || saving)
            if fromEPUB {
                Section {
                    TextField("出版社（选填）", text: $publisher)
                    TextField("ISBN（选填）", text: $isbn)
                } header: {
                    Text("EPUB 版本")
                } footer: {
                    Text("只保存已确认的资料，不复制电子书或生成阅读时长。")
                }.disabled(reading || saving)
            }
            if error { Text("未保存，请检查输入或重新打开编辑页。").foregroundStyle(.secondary) }
        }
        .navigationTitle(expected == nil ? "新建书籍" : "编辑作品")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() }.disabled(saving) }
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") { Task { await save() } }
                    .disabled(optionalField(title) == nil || saving || reading || model.busy)
            }
        }
        .interactiveDismissDisabled(saving)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [UTType(filenameExtension: "epub") ?? .data]) { result in
            guard case .success(let url) = result else { return }
            reading = true
            importError = false
            Task {
                defer { reading = false }
                do {
                    let value = try await Task.detached(priority: .userInitiated) {
                        let access = url.startAccessingSecurityScopedResource()
                        defer { if access { url.stopAccessingSecurityScopedResource() } }
                        return try EPUBMetadata.read(BoundedLocalFile.read(url, maxBytes: 100 * 1024 * 1024))
                    }.value
                    title = value.title
                    author = value.author ?? ""
                    publisher = value.publisher ?? ""
                    isbn = value.isbn ?? ""
                    fromEPUB = true
                } catch { importError = true }
            }
        }
    }
    @MainActor private func save() async {
        guard let name = optionalField(title), !saving else { return }
        saving = true
        defer { saving = false }
        do {
            if let expected { try await model.editWork(expected, title: name, author: optionalField(author)) }
            else if fromEPUB {
                try await model.addEPUB(title: name, author: optionalField(author),
                                        publisher: optionalField(publisher), isbn: optionalField(isbn))
            } else { _ = try await model.addWork(title: name, author: optionalField(author)) }
            dismiss()
        } catch { self.error = true }
    }
}
private struct SourceWorkPage:View {
    let sourceID:String;@ObservedObject var model:BookModel;@State private var work: LibraryWork?
    @State private var failed = false
    var body:some View {Group{if let work{WorkEditionsPage(work:work,model:model)}else if failed{ContentUnavailableView("读取失败",systemImage:"exclamationmark.circle")}else{ProgressView()}}.task(id:model.generation){do{work=try await model.work(sourceID);failed=work==nil}catch{failed=true}}.bookDetail()}
}
private struct WorkEditionsPage:View {
    let work:LibraryWork;@ObservedObject var model:BookModel
    @State private var items: [LibraryEdition] = []
    @State private var failed = false
    @State private var adding = false
    @State private var editing = false
    @State private var current: LibraryWork?
    private var display:LibraryWork {current ?? work}
    var body:some View {List{Section{LabeledContent("作品",value:display.title);if let author=display.author{LabeledContent("作者",value:author)};if display.sourceBookID==nil{Button("编辑作品"){editing=true}.disabled(model.busy)}};Section{FavoriteWorkButton(workID:work.id,model:model);NavigationLink("编辑封面"){CoverEditorPage(workID:work.id,model:model)};NavigationLink("个人笔记"){PersonalNotesPage(model:model,workID:work.id)}};Section("版本"){ForEach(items){e in NavigationLink{EditionRoundsPage(edition:e,model:model)}label:{VStack(alignment:.leading,spacing:4){Text(e.label).font(.headline);Text([e.format,e.sourceBookID == nil ? "自建":"Reeden"].compactMap{$0}.joined(separator:" · ")).font(.caption).foregroundStyle(.secondary)}}};Button{adding=true}label:{Label("新增版本",systemImage:"plus")};if failed{Button("重试"){Task{await reload()}}}}}.navigationTitle("作品与版本").bookDetail().sheet(isPresented:$adding){NavigationStack{NewEditionPage(workID:work.id,model:model)}}.sheet(isPresented:$editing){NavigationStack{NewWorkPage(model:model,expected:display)}}.task(id:model.generation){await reload()}}
    private func reload() async {do{current=try await model.workByID(work.id);items=try await model.editions(work.id);failed=current==nil}catch{failed=true}}
}
private struct NewEditionPage:View {
    let workID:String;@ObservedObject var model:BookModel;@Environment(\.dismiss) private var dismiss
    let expected:LibraryEdition?
    @State private var label: String
    @State private var format: String
    @State private var isbn: String
    @State private var publisher: String
    @State private var saving = false
    @State private var error = false
    init(workID:String,model:BookModel,expected:LibraryEdition?=nil){self.workID=workID;self.model=model;self.expected=expected;_label=State(initialValue:expected?.label ?? "");_format=State(initialValue:expected?.format ?? "");_isbn=State(initialValue:expected?.isbn ?? "");_publisher=State(initialValue:expected?.publisher ?? "")}
    private var formats:[String] {let values=["","纸质书","EPUB","TXT","PDF","有声书","其他"];if let old=expected?.format,!values.contains(old){return values+[old]};return values}
    var body:some View {Form{TextField("版本名称",text:$label);Picker("格式",selection:$format){ForEach(formats,id:\.self){Text($0.isEmpty ? "未指定":$0).tag($0)}};TextField("ISBN（选填）",text:$isbn).keyboardType(.asciiCapable);TextField("出版社（选填）",text:$publisher);if error{Text("未保存，请重新检查。").foregroundStyle(.secondary)}}.navigationTitle(expected==nil ? "新增版本":"编辑版本").navigationBarTitleDisplayMode(.inline).toolbar{ToolbarItem(placement:.cancellationAction){Button("取消"){dismiss()}.disabled(saving)};ToolbarItem(placement:.confirmationAction){Button("保存"){Task{saving=true;defer{saving=false};do{let title=label.trimmingCharacters(in:.whitespacesAndNewlines);if let expected{try await model.editEdition(expected,label:title,format:optionalField(format),isbn:optionalField(isbn),publisher:optionalField(publisher))}else{try await model.addEdition(work:workID,label:title,format:optionalField(format),isbn:optionalField(isbn),publisher:optionalField(publisher))};dismiss()}catch{self.error=true}}}.disabled(optionalField(label)==nil || saving || model.busy)}}.interactiveDismissDisabled(saving)}
}
private struct EditionRoundsPage:View {
    let edition:LibraryEdition;@ObservedObject var model:BookModel
    @State private var rounds: [PersonalRound] = []
    @State private var failed = false
    @State private var starting = false
    @State private var day = Date()
    @State private var busy = false
    @State private var editing = false
    @State private var current: LibraryEdition?
    private var display:LibraryEdition {current ?? edition}
    var body:some View {List{Section{if let f=display.format{LabeledContent("格式",value:f)};if let i=display.isbn{LabeledContent("ISBN",value:i)};if let p=display.publisher{LabeledContent("出版社",value:p)};LabeledContent("来源",value:display.sourceBookID == nil ? "自建":"Reeden");if display.sourceBookID==nil{Button("编辑版本"){editing=true}.disabled(model.busy)}};Section("个人阅读轮次 · 手工") {ForEach(rounds){r in NavigationLink{RoundDetailPage(editionID:edition.id,runID:r.id,model:model)}label:{VStack(alignment:.leading,spacing:4){HStack{Text("第 \(r.number) 次").font(.headline);Spacer();Text(r.state.label).font(.caption).foregroundStyle(.secondary)};Text(r.started+" · "+duration(r.seconds)).font(.caption).foregroundStyle(.secondary)}}};if !rounds.contains(where:{$0.state == .active}){Button{starting=true}label:{Label(rounds.isEmpty ? "开始个人阅读":"开始重读",systemImage:"plus")}};if failed{Button("重试"){Task{await reload()}}}}}.navigationTitle(display.label).bookDetail().task(id:model.generation){await reload()}.sheet(isPresented:$editing){NavigationStack{NewEditionPage(workID:edition.workID,model:model,expected:display)}}.sheet(isPresented:$starting){NavigationStack{Form{DatePicker("开始日期",selection:$day,in:...Date(),displayedComponents:.date);if failed{Text("无法创建轮次，请检查日期。").foregroundStyle(.secondary)}}.navigationTitle("开始阅读").navigationBarTitleDisplayMode(.inline).toolbar{ToolbarItem(placement:.cancellationAction){Button("取消"){starting=false}.disabled(busy)};ToolbarItem(placement:.confirmationAction){Button("开始"){Task{busy=true;defer{busy=false};do{try await model.startRound(edition:edition.id,day:dayKey(day));starting=false;await reload()}catch{failed=true}}}.disabled(busy)}}.interactiveDismissDisabled(busy)}}}
    private func reload() async {do{current=try await model.editions(edition.workID).first{$0.id==edition.id};rounds=try await model.rounds(edition.id);failed=current==nil}catch{failed=true}}
}
private struct RoundDetailPage: View {
    let editionID: String
    let runID: String
    @ObservedObject var model: BookModel
    @State private var round: PersonalRound?
    @State private var entries: [ManualReadingEntry] = []
    @State private var adding = false
    @State private var closing = false
    @State private var canReopen = false
    @State private var closeState = ReadingRoundState.finished
    @State private var closeDay = Date()
    @State private var busy = false
    @State private var failed = false
    @State private var reopenCandidate: PersonalRound?
    @State private var actionFailed = false

    var body: some View {
        List {
            if let current = round {
                Section {
                    LabeledContent("状态", value: current.state.label)
                    LabeledContent("开始", value: current.started)
                    if let end = current.ended { LabeledContent("结束", value: end) }
                    LabeledContent("手工时长", value: duration(current.entryCount == 0 ? nil : current.seconds))
                }
                PositionSection(round: current, model: model)
                if current.state == .active {
                    Section {
                        Button { adding = true } label: { Label("补录阅读", systemImage: "plus") }
                        Button("标记读完") { beginClosing(.finished) }
                        Button("结束为弃读", role: .destructive) { beginClosing(.abandoned) }
                    }.disabled(busy || model.busy)
                } else if canReopen {
                    Section {
                        Button { reopenCandidate = current } label: {
                            Label("撤销本次结束", systemImage: "arrow.uturn.backward")
                        }
                    }.disabled(busy || model.busy)
                }
                Section("阅读记录") {
                    ForEach(entries) { entry in
                        NavigationLink {
                            ManualRecordDetailPage(entry: entry, model: model)
                        } label: {
                            LabeledContent(entry.day, value: duration(entry.seconds))
                        }
                    }
                    if entries.isEmpty { Text("本轮暂无手工记录").foregroundStyle(.secondary) }
                }
            } else if !failed { ProgressView("读取中…") }
            if failed { Button("读取失败，重试") { Task { await reload() } } }
        }
        .navigationTitle(round.map { "第 \($0.number) 次阅读" } ?? "阅读轮次").bookDetail()
        .task(id: model.generation) { await reload() }
        .sheet(isPresented: $adding) { NavigationStack { ManualEntryPage(runID: runID, model: model) } }
        .sheet(isPresented: $closing) { closingForm }
        .confirmationDialog("恢复为在读？", isPresented: Binding(get: { reopenCandidate != nil },
            set: { if !$0 { reopenCandidate = nil } }), titleVisibility: .visible, presenting: reopenCandidate) { candidate in
            Button("恢复为在读") {
                Task {
                    busy = true
                    defer { busy = false }
                    do { try await model.reopen(candidate); await reload() }
                    catch { actionFailed = true; await reload() }
                }
            }
        } message: { _ in
            Text("将移除本次结束日期，已有记录和书签保留。如需开始新轮次，请从版本页选择重读。")
        }
        .alert("无法恢复本轮", isPresented: $actionFailed) {
            Button("好", role: .cancel) {}
        } message: { Text("请检查轮次是否已在其他窗口更改。") }
    }

    @State private var closeFailed = false
    private var closingForm: some View {
        NavigationStack {
            Form {
                DatePicker("结束日期", selection: $closeDay, in: ...Date(), displayedComponents: .date)
                if closeFailed { Text("结束日期不能早于本轮已保存的记录。").foregroundStyle(.secondary) }
            }
            .navigationTitle(closeState.label).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { closing = false }.disabled(busy) }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认") {
                        Task {
                            busy = true
                            defer { busy = false }
                            do {
                                try await model.closeRound(id: runID, day: dayKey(closeDay), state: closeState)
                                closing = false
                                await reload()
                            } catch { closeFailed = true }
                        }
                    }.disabled(busy || model.busy)
                }
            }.interactiveDismissDisabled(busy)
        }
    }

    private func beginClosing(_ state: ReadingRoundState) {
        closeFailed = false
        closeState = state
        closeDay = Date()
        closing = true
    }

    @MainActor private func reload() async {
        do {
            let rounds = try await model.rounds(editionID)
            let records = try await model.entries(runID)
            try Task.checkCancellation()
            round = rounds.first { $0.id == runID }
            canReopen = rounds.first?.id == runID && round?.state != .active
            entries = records
            failed = round == nil
        } catch {
            if !Task.isCancelled { failed = true; round = nil; entries = [] }
        }
    }
}
private struct ManualEntryPage:View {
    let runID:String;@ObservedObject var model:BookModel;@Environment(\.dismiss) private var dismiss
    @State private var date = Date()
    @State private var minutes = 30
    @State private var words = ""
    @State private var percent = ""
    @State private var error = false
    @State private var saving = false
    @State private var id = UUID().uuidString
    private var valid:Bool {(words.isEmpty || (Int(words).map{(0...100_000_000).contains($0)} ?? false)) && (percent.isEmpty || (Double(percent).map{$0.isFinite && (0...100).contains($0)} ?? false))}
    var body:some View {Form{DatePicker("日期",selection:$date,in:...Date(),displayedComponents:.date);Stepper("阅读时长 · \(minutes) 分钟",value:$minutes,in:1...1440);TextField("阅读字数（选填）",text:$words).keyboardType(.numberPad);TextField("当前进度 %（选填）",text:$percent).keyboardType(.decimalPad);if error{Text("记录未保存，请检查轮次、日期和时长。").foregroundStyle(.secondary)}}.navigationTitle("补录阅读").navigationBarTitleDisplayMode(.inline).toolbar{ToolbarItem(placement:.cancellationAction){Button("取消"){dismiss()}.disabled(saving)};ToolbarItem(placement:.confirmationAction){Button("保存"){Task{saving=true;defer{saving=false};do{try await model.addEntry(ManualReadingEntry(id:id,runID:runID,day:dayKey(date),zone:TimeZone.current.identifier,seconds:minutes*60,words:Int(words),progress:Double(percent).map{Int(($0*100).rounded())}));dismiss()}catch{self.error=true}}}.disabled(!valid || saving)}}.interactiveDismissDisabled(saving)}
}
private struct ManualRecordDetailPage:View {
    let entry:ManualReadingEntry;@ObservedObject var model:BookModel;@Environment(\.dismiss) private var dismiss
    @State private var current: ManualReadingEntry?
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var saving = false
    @State private var failed = false
    @State private var loaded = false
    var body:some View {List{if let value=current ?? (loaded ? nil:entry){Section{LabeledContent("日期",value:value.day);LabeledContent("时区",value:value.zone);LabeledContent("时长",value:duration(value.seconds));LabeledContent("字数",value:value.words.map{$0.formatted()} ?? "未提供");LabeledContent("进度",value:progress(value.progress))};Section{Button("编辑记录"){editing=true};Button("删除记录",role:.destructive){confirmDelete=true}}.disabled(saving || model.busy)}else{ContentUnavailableView("记录已移除",systemImage:"doc")};if failed{Button("重新读取"){Task{await reload()}}}}.navigationTitle("记录详情").bookDetail().task(id:model.generation){await reload()}.sheet(isPresented:$editing){if let value=current ?? (loaded ? nil:entry){NavigationStack{EditManualRecordPage(entry:value,model:model)}}}.confirmationDialog("删除这条手工记录？",isPresented:$confirmDelete,titleVisibility:.visible){Button("删除",role:.destructive){Task{guard let value=current ?? (loaded ? nil:entry) else{return};saving=true;defer{saving=false};do{try await model.deleteEntry(value);dismiss()}catch{failed=true}}}}}
    private func reload() async {do{current=try await model.entries(entry.runID).first{$0.id==entry.id};loaded=true;failed=false}catch{failed=true}}
}
private struct EditManualRecordPage:View {
    let entry:ManualReadingEntry;@ObservedObject var model:BookModel;@Environment(\.dismiss) private var dismiss
    @State private var day: String
    @State private var seconds: String
    @State private var words: String
    @State private var percent: String
    @State private var failed = false
    @State private var saving = false
    init(entry:ManualReadingEntry,model:BookModel){self.entry=entry;self.model=model;_day=State(initialValue:entry.day);_seconds=State(initialValue:String(entry.seconds));_words=State(initialValue:entry.words.map(String.init) ?? "");_percent=State(initialValue:entry.progress.map{String(format:"%.2f",Double($0)/100)} ?? "")}
    private var valid:Bool {(Int(seconds).map{(1...86400).contains($0)} ?? false) && (words.isEmpty || (Int(words).map{(0...100_000_000).contains($0)} ?? false)) && (percent.isEmpty || (Double(percent).map{$0.isFinite && (0...100).contains($0)} ?? false))}
    var body:some View {Form{TextField("日期 YYYY-MM-DD",text:$day).keyboardType(.numbersAndPunctuation);LabeledContent("时区",value:entry.zone);TextField("阅读时长（秒）",text:$seconds).keyboardType(.numberPad);TextField("字数（选填）",text:$words).keyboardType(.numberPad);TextField("进度 %（选填）",text:$percent).keyboardType(.decimalPad);if failed{Text("未保存。请检查记录日期与时长，或重新打开记录。").foregroundStyle(.secondary)}}.navigationTitle("编辑记录").navigationBarTitleDisplayMode(.inline).toolbar{ToolbarItem(placement:.cancellationAction){Button("取消"){dismiss()}.disabled(saving)};ToolbarItem(placement:.confirmationAction){Button("保存"){Task{guard valid,let seconds=Int(seconds) else{return};saving=true;defer{saving=false};do{let replacement=ManualReadingEntry(id:entry.id,runID:entry.runID,day:day,zone:entry.zone,seconds:seconds,words:Int(words),progress:Double(percent).map{Int(($0*100).rounded())});try await model.editEntry(entry,replacement:replacement);dismiss()}catch{failed=true}}}.disabled(!valid || saving || model.busy)}}.interactiveDismissDisabled(saving)}
}
private extension PersonalNoteKind {var label:String {switch self{case .note:return "笔记";case .quote:return "摘录";case .review:return "书评"}}}
private struct PersonalNotesPage:View {
    @ObservedObject var model:BookModel;let workID:String?
    @State private var items: [PersonalNote] = []
    @State private var query = ""
    @State private var loading = false
    @State private var more = true
    @State private var failed = false
    @State private var adding = false
    @State private var request = UUID()
    var body:some View {List{ForEach(items){note in NavigationLink{PersonalNoteDetailPage(initial:note,model:model)}label:{VStack(alignment:.leading,spacing:4){Text(note.title).font(.headline);Text(note.kind.label).font(.caption).foregroundStyle(.secondary);Text(note.body).lineLimit(2).font(.subheadline).foregroundStyle(.secondary)}}};if more || failed{Button(failed ? "重试":"加载更多"){Task{await load(reset:failed)}}.disabled(loading)}}.overlay{if items.isEmpty && !loading && !more && !failed{ContentUnavailableView("暂无个人笔记",systemImage:"note.text")}}.searchable(text:$query,prompt:"标题、内容").navigationTitle("个人笔记").bookDetail().toolbar{if workID != nil{ToolbarItem(placement:.topBarTrailing){Button{adding=true}label:{Image(systemName:"square.and.pencil").accessibilityLabel("新建笔记")}.disabled(model.busy)}}}.sheet(isPresented:$adding){if let workID{NavigationStack{PersonalNoteEditor(workID:workID,model:model)}}}.task(id:"\(query)|\(model.generation)"){await load(reset:true)}}
    private func load(reset:Bool) async {if loading && !reset{return};let token=UUID();request=token;loading=true;failed=false;if reset{items=[];more=true};defer{if request==token{loading=false}};do{let next=try await model.personalNotes(workID:workID,query:query,offset:items.count);try Task.checkCancellation();guard request==token else{return};items+=next;more=next.count==100}catch{if request==token && !Task.isCancelled{failed=true}}}
}
private struct PersonalNoteDetailPage:View {
    let initial:PersonalNote;@ObservedObject var model:BookModel;@Environment(\.dismiss) private var dismiss
    @State private var current: PersonalNote?
    @State private var loaded = false
    @State private var editing = false
    @State private var remove = false
    @State private var saving = false
    @State private var failed = false
    var body:some View {List{if let note=current ?? (loaded ? nil:initial){Section{Text(note.title).font(.title2.bold());LabeledContent("类型",value:note.kind.label);LabeledContent("更新日期",value:String(note.modified.prefix(10)));Text(note.body).textSelection(.enabled)};Section{Button("编辑"){editing=true};Button("删除",role:.destructive){remove=true}}.disabled(saving || model.busy)}else{ContentUnavailableView("笔记已移除",systemImage:"note.text")};if failed{Button("重新读取"){Task{await reload()}}}}.navigationTitle("笔记详情").bookDetail().task(id:model.generation){await reload()}.sheet(isPresented:$editing){if let note=current ?? (loaded ? nil:initial){NavigationStack{PersonalNoteEditor(workID:note.workID,model:model,expected:note)}}}.confirmationDialog("删除此笔记？",isPresented:$remove,titleVisibility:.visible){Button("删除",role:.destructive){Task{guard let note=current ?? (loaded ? nil:initial) else{return};saving=true;defer{saving=false};do{try await model.deletePersonalNote(note);dismiss()}catch{failed=true}}}}}
    private func reload() async {do{current=try await model.personalNote(initial.id);loaded=true;failed=false}catch{failed=true}}
}
private struct PersonalNoteEditor:View {
    let workID:String,expected:PersonalNote?;@ObservedObject var model:BookModel;@Environment(\.dismiss) private var dismiss
    @State private var kind: PersonalNoteKind
    @State private var title: String
    @State private var content: String
    @State private var saving = false
    @State private var failed = false
    init(workID:String,model:BookModel,expected:PersonalNote?=nil){self.workID=workID;self.model=model;self.expected=expected;_kind=State(initialValue:expected?.kind ?? .note);_title=State(initialValue:expected?.title ?? "");_content=State(initialValue:expected?.body ?? "")}
    private var valid:Bool {optionalField(title) != nil && optionalField(content) != nil && title.utf8.count<=512 && content.utf8.count<=128*1024}
    var body:some View {Form{Picker("类型",selection:$kind){ForEach(PersonalNoteKind.allCases,id:\.self){Text($0.label).tag($0)}};TextField("标题",text:$title);Section("内容"){TextEditor(text:$content).frame(minHeight:220)};if failed{Text("未保存，请检查输入或重新打开笔记。").foregroundStyle(.secondary)}}.navigationTitle(expected==nil ? "新建笔记":"编辑笔记").navigationBarTitleDisplayMode(.inline).toolbar{ToolbarItem(placement:.cancellationAction){Button("取消"){dismiss()}.disabled(saving)};ToolbarItem(placement:.confirmationAction){Button("保存"){Task{saving=true;defer{saving=false};do{if let expected{try await model.editPersonalNote(expected,kind:kind,title:title,body:content)}else{try await model.addPersonalNote(workID:workID,kind:kind,title:title,body:content)};dismiss()}catch{failed=true}}}.disabled(!valid || saving || model.busy)}}.interactiveDismissDisabled(saving)}
}
private struct MonthlyReviewPage: View {
    @ObservedObject var model: BookModel
    @State private var anchor = Date()
    @State private var report: MonthlyReview?
    @State private var failed = false
    @State private var retry = 0
    private let calendar = Calendar(identifier: .gregorian)
    init(model: BookModel, date: Date = Date()) {
        self.model = model
        _anchor = State(initialValue: date)
    }
    private var key: String { String(dayKey(anchor).prefix(7)) }
    private func move(_ step: Int) {
        if let start = calendar.dateInterval(of: .month, for: anchor)?.start,
           let date = calendar.date(byAdding: .month, value: step, to: start) { anchor = date }
    }
    var body: some View {
        List {
            HStack {
                Button { move(-1) } label: { Image(systemName: "chevron.left").frame(width: 44, height: 44) }
                    .accessibilityLabel("上个月").disabled(key <= "1900-01")
                Spacer()
                Text(anchor, format: .dateTime.year().month(.wide)).font(.headline)
                Spacer()
                Button { move(1) } label: { Image(systemName: "chevron.right").frame(width: 44, height: 44) }
                    .accessibilityLabel("下个月").disabled(calendar.isDate(anchor, equalTo: Date(), toGranularity: .month))
            }.buttonStyle(.borderless)
            if let report, report.month == key {
                NavigationLink("查看阅读日历") { ReadingCalendarPage(model: model, date: anchor) }
                Section("Reeden") {
                    LabeledContent("阅读时长", value: duration(report.source.seconds))
                    LabeledContent("阅读天数", value: String(report.source.days))
                    LabeledContent("读过的书", value: String(report.source.books))
                    if !report.source.daily.isEmpty { ReadingChart(days: report.source.daily) }
                    if !report.source.ranking.isEmpty {
                        NavigationLink("阅读排行") { RankingPage(rows: report.source.ranking, model: model) }
                    }
                }
                Section("手工记录") {
                    LabeledContent("阅读时长", value: duration(report.manualSeconds))
                    LabeledContent("阅读天数", value: String(report.manualDays))
                    LabeledContent("作品数", value: String(report.manualWorks))
                    LabeledContent("完成轮次", value: String(report.completedRounds))
                    LabeledContent("其中重读", value: String(report.completedRereads))
                    if report.manualDays > 0 {
                        NavigationLink("查看当月记录") {
                            ReadingActivityPage(model: model, mode: .history(month: report.month))
                        }
                    }
                }
            } else if failed {
                Button("读取失败，重试") { retry += 1 }
            } else { ProgressView("正在读取…") }
        }
        .navigationTitle("月度回顾").bookDetail()
        .task(id: "\(key)|\(model.generation)|\(retry)") {
            failed = false
            report = nil
            do {
                let value = try await model.monthlyReview(calendar.component(.year, from: anchor),
                                                          calendar.component(.month, from: anchor))
                try Task.checkCancellation()
                report = value
            } catch { if !Task.isCancelled { failed = true } }
        }
    }
}

private struct AnnualReviewPage: View {
    @ObservedObject var model: BookModel
    @State private var year = Calendar(identifier: .gregorian).component(.year, from: Date())
    @State private var review: AnnualReview?
    @State private var failed = false
    @State private var retry = 0
    @State private var manual = false
    private var currentYear: Int { Calendar(identifier: .gregorian).component(.year, from: Date()) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Design.spacing) {
                Surface {
                    HStack {
                        Button { year -= 1 } label: {
                            Image(systemName: "chevron.left").frame(width: 44, height: 44)
                        }.accessibilityLabel("上一年").disabled(year <= 1900)
                        Spacer()
                        Text(String(year)).font(.headline).monospacedDigit()
                        Spacer()
                        Button { year += 1 } label: {
                            Image(systemName: "chevron.right").frame(width: 44, height: 44)
                        }.accessibilityLabel("下一年").disabled(year >= currentYear)
                    }
                }
                if let review, review.year == year {
                    overview(review)
                    monthlyChart(review)
                    Surface {
                        NavigationLink("年度书籍排行") { RankingPage(rows: review.statistics.ranking, model: model) }
                        NavigationLink("作者排行") { ReviewGroupsPage(title: "作者排行", groups: review.authors) }
                        NavigationLink("标签排行（可重叠）") {
                            ReviewGroupsPage(title: "标签排行", groups: review.tags)
                        }
                    }
                    Surface {
                        NavigationLink {
                            AnnualPosterPage(data: AnnualPosterData(review: review))
                        } label: { Label("年度海报", systemImage: "photo") }
                        ShareLink(item: review.aggregateReport) {
                            Label("分享年度统计摘要", systemImage: "square.and.arrow.up")
                        }
                    }
                } else if failed { Button("读取失败，重试") { retry += 1 } }
                else { ProgressView("正在读取…") }
            }.padding(Design.spacing)
        }
        .background(Color(uiColor: .systemGroupedBackground)).navigationTitle("年度回顾").bookDetail()
        .task(id: "\(year)|\(model.generation)|\(retry)") {
            review = nil
            failed = false
            do {
                let result = try await model.review(year)
                try Task.checkCancellation()
                manual = result.statistics.seconds == nil && result.manualSeconds != nil
                review = result
            } catch { if !Task.isCancelled { failed = true } }
        }
    }

    @ViewBuilder private func overview(_ review: AnnualReview) -> some View {
        let stats = review.statistics
        if stats.seconds != nil || stats.finished > 0 {
            Surface {
                Text("Reeden 年度阅读").font(.title3.bold())
                Text(duration(stats.seconds)).font(.largeTitle.bold()).monospacedDigit()
                LabeledContent("阅读天数", value: String(stats.days))
                LabeledContent("读过书籍", value: String(stats.books))
                LabeledContent("有完成日期", value: String(stats.finished))
                if let speed = review.wordsPerMinute, speed.isFinite {
                    LabeledContent("有字数记录的阅读速度", value: "\(speed.formatted(.number.precision(.fractionLength(0)))) 字/分钟")
                    LabeledContent("速度统计覆盖时长", value: duration(review.pairedSeconds))
                }
            }
        }
        if review.manualSeconds != nil || review.completedRounds > 0 {
            Surface {
                Text("手工阅读").font(.title3.bold())
                Text(duration(review.manualSeconds)).font(.largeTitle.bold()).monospacedDigit()
                LabeledContent("阅读天数", value: String(review.manualDays))
                LabeledContent("读完轮次", value: String(review.completedRounds))
                LabeledContent("其中重读", value: String(review.completedRereads))
            }
        }
    }

    private func monthlyChart(_ review: AnnualReview) -> some View {
        Surface {
            Text("月度阅读").font(.headline)
            Picker("时长来源", selection: $manual) {
                Text("Reeden").tag(false)
                Text("手工").tag(true)
            }.pickerStyle(.segmented)
            if (manual ? review.manualSeconds : review.statistics.seconds) == nil {
                ContentUnavailableView("本年度暂无该类时长", systemImage: "chart.bar")
            } else {
                Chart(review.months) { month in
                    if let seconds = manual ? month.manualSeconds : month.seconds {
                        BarMark(x: .value("月", String(month.month)), y: .value("小时", Double(seconds)/3600))
                            .foregroundStyle(Design.accent)
                    }
                }
                .chartXScale(domain: (1...12).map(String.init))
                .frame(height: 180)
            }
            NavigationLink("月度详情") {
                List(review.months) { item in
                    if let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: review.year,
                                                                                            month: item.month, day: 1)),
                       date <= Date() {
                        NavigationLink {
                            MonthlyReviewPage(model: model, date: date)
                        } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("\(item.month) 月").font(.headline)
                                LabeledContent("Reeden", value: duration(item.seconds))
                                LabeledContent("手工", value: duration(item.manualSeconds))
                                if item.completedRounds > 0 {
                                    Text("读完 \(item.completedRounds) 次 · 重读 \(item.completedRereads) 次")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }.navigationTitle("月度详情").bookDetail()
            }
        }
    }
}
private struct ReviewGroupsPage:View {let title:String,groups:[ReviewGroup];var body:some View{List(groups){g in LabeledContent(g.name,value:duration(g.seconds))}.overlay{if groups.isEmpty{ContentUnavailableView("暂无记录",systemImage:"chart.bar")}}.navigationTitle(title).bookDetail()}}

private struct BookThumbnail:View {
    let workID:String;@ObservedObject var model:BookModel;let width:CGFloat,height:CGFloat
    @State private var image:UIImage?
    var body:some View {ZStack{RoundedRectangle(cornerRadius:8).fill(Design.accent.opacity(0.13));if let image{Image(uiImage:image).resizable().scaledToFit()}else{Image(systemName:"book.closed").font(.title2).foregroundStyle(Design.accent)}}.frame(width:width,height:height).clipShape(RoundedRectangle(cornerRadius:8)).accessibilityHidden(true).task(id:"\(workID)|\(model.generation)"){let data=try? await model.cover(workID);guard !Task.isCancelled else{return};image=data.flatMap{LocalCoverImage.preview($0)}}}
}
private struct CoverEditorPage:View {
    let workID:String;@ObservedObject var model:BookModel
    @State private var choosing = false
    @State private var busy = false
    @State private var failed = false
    @State private var remove = false
    var body:some View {List{Section{HStack{Spacer();BookThumbnail(workID:workID,model:model,width:148,height:210);Spacer()}.padding(.vertical,12)};Section{Button{choosing=true}label:{Label("选择封面图片",systemImage:"photo")}.disabled(busy || model.busy);Button("移除自定义封面",role:.destructive){remove=true}.disabled(busy || model.busy);if failed{Text("封面未更新，请选择有效图片后重试。") .foregroundStyle(.secondary)}}}.navigationTitle("书籍封面").bookDetail().fileImporter(isPresented:$choosing,allowedContentTypes:[.image],allowsMultipleSelection:false){result in if case .success(let urls)=result,let url=urls.first{Task{busy=true;defer{busy=false};do{try await model.setCover(workID,url:url);failed=false}catch{failed=true}}}}.confirmationDialog("移除自定义封面？",isPresented:$remove,titleVisibility:.visible){Button("移除",role:.destructive){Task{do{try await model.removeCover(workID);failed=false}catch{failed=true}}}}}
}

private struct StatsLoadKey:Equatable {let range:String,from:String?,to:String?,generation:Int,filter:ReadingStatisticsFilter}
private extension StatisticsFacet {
    var label:String {switch self{case .author:return "作者";case .format:return "文件格式";case .category:return "分类";case .tag:return "标签"}}
}
private struct StatisticsFilterPage:View {
    @ObservedObject var model:BookModel;@Binding var filter:ReadingStatisticsFilter
    var body:some View {List {
        Section {ForEach(StatisticsFacet.allCases,id:\.self){facet in NavigationLink{StatisticsOptionPage(model:model,facet:facet,filter:$filter)}label:{LabeledContent(facet.label,value:hasValue(facet) ? "已选择":"全部")}}}
        Section{Button("清除筛选"){filter = .all}.disabled(filter == .all)}
    }.navigationTitle("统计筛选").bookDetail()}
    private func hasValue(_ facet:StatisticsFacet)->Bool {switch facet{case .author:return filter.author != nil;case .format:return filter.format != nil;case .category:return filter.categoryID != nil;case .tag:return filter.tagID != nil}}
}
private struct StatisticsOptionPage:View {
    @ObservedObject var model:BookModel;let facet:StatisticsFacet;@Binding var filter:ReadingStatisticsFilter
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var items: [StatisticsOption] = []
    @State private var more = false
    @State private var failed = false
    @State private var loading = false
    @State private var token = UUID()
    private var selected:String? {switch facet{case .author:return filter.author;case .format:return filter.format;case .category:return filter.categoryID;case .tag:return filter.tagID}}
    var body:some View {List {
        Button{choose(nil)}label:{label("全部",selected==nil)}
        ForEach(items){option in Button{choose(option.id)}label:{label(option.name,selected==option.id)}}
        if more || failed {Button(failed ? "重试":"加载更多"){Task{await load(reset:failed)}}.disabled(loading)}
    }.navigationTitle(facet.label).bookDetail().searchable(text:$query).task(id:query){await load(reset:true)}}
    private func label(_ title:String,_ checked:Bool)->some View {HStack{Text(title).foregroundStyle(.primary);Spacer();if checked{Image(systemName:"checkmark").foregroundStyle(Design.accent)}}}
    private func choose(_ id:String?){switch facet{case .author:filter.author=id;case .format:filter.format=id;case .category:filter.categoryID=id;case .tag:filter.tagID=id};dismiss()}
    private func load(reset:Bool) async {if !reset && loading{return};let request=UUID();token=request;loading=true;failed=false;if reset{items=[];more=false};defer{if token==request{loading=false}};do{let page=try await model.statisticsOptions(facet,query:query,offset:items.count);try Task.checkCancellation();guard token==request else{return};items+=page;more=page.count==100}catch{if token==request && !Task.isCancelled{failed=true}}}
}
private struct SmartShelfPage:View {
    @ObservedObject var model:BookModel;@State private var shelves: [SmartShelf] = []
    @State private var editing: SmartShelf?
    @State private var deleting: SmartShelf?
    @State private var create = false
    @State private var failed = false
    var body:some View {List {
        ForEach(shelves){shelf in NavigationLink{ShelfResults(model:model,heading:shelf.name,category:shelf.categoryID,initialFilter:shelf.filter,initialSort:shelf.sort,initialQuery:shelf.query)}label:{Label(shelf.name,systemImage:"square.stack")}.swipeActions(edge:.trailing,allowsFullSwipe:false){Button("删除",role:.destructive){deleting=shelf};Button("编辑"){editing=shelf}.tint(.indigo)}}
        if failed{Button("重试"){Task{await reload()}}}
    }.overlay{if shelves.isEmpty && !failed{ContentUnavailableView("暂无自定义书架",systemImage:"square.stack")}}.navigationTitle("自定义智能书架").bookDetail().toolbar{ToolbarItem(placement:.topBarTrailing){Button{create=true}label:{Image(systemName:"plus").accessibilityLabel("新建智能书架")}}}.task(id:model.generation){await reload()}.sheet(isPresented:$create){NavigationStack{SmartShelfEditor(model:model,expected:nil)}}.sheet(item:$editing){shelf in NavigationStack{SmartShelfEditor(model:model,expected:shelf)}}.confirmationDialog("删除此书架？",isPresented:Binding(get:{deleting != nil},set:{if !$0{deleting=nil}}),titleVisibility:.visible,presenting:deleting){shelf in Button("删除",role:.destructive){Task{do{try await model.deleteShelf(shelf);await reload()}catch{failed=true}}}}}
    private func reload() async {do{shelves=try await model.smartShelves();failed=false}catch{failed=true}}
}
private struct SmartShelfEditor:View {
    @ObservedObject var model:BookModel;let expected:SmartShelf?
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var query: String
    @State private var filter: ShelfFilter
    @State private var sort: ShelfSort
    @State private var category: String?
    @State private var saving = false
    @State private var failed = false
    init(model:BookModel,expected:SmartShelf?){self.model=model;self.expected=expected;_name=State(initialValue:expected?.name ?? "");_query=State(initialValue:expected?.query ?? "");_filter=State(initialValue:expected?.filter ?? .all);_sort=State(initialValue:expected?.sort ?? .title);_category=State(initialValue:expected?.categoryID)}
    var body:some View {Form {
        Section{TextField("书架名称",text:$name);TextField("书名、作者、ISBN 或标签",text:$query)}
        Section{Picker("阅读状态",selection:$filter){ForEach(ShelfFilter.allCases,id:\.self){Text($0.label).tag($0)}};Picker("排序",selection:$sort){ForEach(ShelfSort.allCases,id:\.self){Text($0.label).tag($0)}};Picker("分类",selection:$category){Text("全部分类").tag(String?.none);ForEach(model.categories){c in Text(c.name).tag(Optional(c.id))}}}
        if failed{Text("未保存，请检查名称或筛选条件。 ").foregroundStyle(.secondary)}
    }.navigationTitle(expected == nil ? "新建书架":"编辑书架").navigationBarTitleDisplayMode(.inline).toolbar{ToolbarItem(placement:.cancellationAction){Button("取消"){dismiss()}.disabled(saving)};ToolbarItem(placement:.confirmationAction){Button("保存"){Task{saving=true;defer{saving=false};do{try await model.saveShelf(expected,name:name,query:query,filter:filter,sort:sort,category:category);dismiss()}catch{failed=true}}}.disabled(saving || model.busy || name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || name.utf8.count>120 || query.utf8.count>2048)}}.interactiveDismissDisabled(saving)}
}
#endif
