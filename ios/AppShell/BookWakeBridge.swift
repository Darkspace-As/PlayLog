import SwiftUI
import UIKit
import BackgroundTasks
import BookLogUI
import FilmLogUI

/// The application delegate runs even on a cold background launch with no mounted window.
@MainActor final class PlayLogAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        BookWakeBridge.shared.start()
        return true
    }
}

@MainActor final class BookWakeBridge: NSObject, ObservableObject {
    static let shared = BookWakeBridge()
    static var database: URL {
        URL.applicationSupportDirectory.appending(path: "BookLog/Database/reeden-staging.sqlite")
    }

    static var filmDatabase: URL {
        URL.applicationSupportDirectory.appending(path: "FilmLog/film.sqlite")
    }

    @Published private(set) var states = [WakeJob: BookWake.Status]()
    private(set) var registered = false
    private var installed = false
    private var locked = false
    private var filmNotBefore: Date?
    private var foregroundTransition = false
    private lazy var driver = makeDriver()

    private func makeDriver() -> WakePool {
        let service = WakePool(
            defaults: .standard,
            gate: { [weak self] job in self?.permission(job) ?? .unsupported },
            background: { [weak self] in
                self?.foregroundTransition == false && UIApplication.shared.applicationState == .background
            },
            submit: { earliest in
                let request = BGAppRefreshTaskRequest(identifier: BookWake.identifier)
                request.earliestBeginDate = earliest
                try BGTaskScheduler.shared.submit(request)
            },
            cancel: {
                BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: BookWake.identifier)
            },
            operation: { job in
                guard !Task.isCancelled else { return .cancelled }
                switch job {
                case .film:
                    switch await FilmLogBackgroundRefresh.perform() {
                    case .updated, .unchanged: return .completed
                    case .skipped: return .skipped
                    case .unavailable: return .blocked
                    case .failed: return .failed
                    case .cancelled: return .cancelled
                    @unknown default: return .failed
                    }
                case .gameCloud: return await CloudManager.shared.background(.games)
                case .filmCloud: return await CloudManager.shared.background(.film)
                case .bookCloud: return await CloudManager.shared.background(.books)
                case .reading: break
                }
                let result = await BookLogBackgroundRefresh.perform(
                    databaseURL: BookWakeBridge.database,
                    readingDigestChannel: BookLogSummary.channel(in: .applicationSupportDirectory))
                switch result {
                case .updated, .unchanged: return .completed
                case .skipped: return .skipped
                case .unavailable: return .blocked
                case .failed: return .failed
                case .cancelled: return .cancelled
                @unknown default: return .failed
                }
            })
        service.notBefore = { [weak self] job, time in
            if job == .film { return self?.filmNotBefore }
            guard let lane = CloudLane.allCases.first(where: { $0.job == job }),
                  let record = CloudManager.shared.records[lane] else { return nil }
            return record.earliest(.read(.standard, key: job.intervalKey), now: time)
        }
        service.publish = { [weak self] job, state in self?.states[job] = state }
        return service
    }

    private func permission(_ job: WakeJob) -> BookWake.Gate {
        let app = UIApplication.shared
        let defaults = UserDefaults.standard
        if defaults.object(forKey: ShellPreferences.storageKey) == nil { return .unauthorized }
        let saved = AutomaticChecks(stored: defaults.object(forKey: AutomaticChecks.key))
        let memory = AutomaticCheckStore.shared.value
        // A refused write must also stop the runner even if the old preference is still readable.
        let checks = saved == memory ? saved : AutomaticChecks(stored: Data())
        var waitingForReview = false
        if job == .film { filmNotBefore = nil }
        let gate = BookWake.permission(
            module: job.module, registered: registered, systemAllows: app.backgroundRefreshStatus == .available,
            preferences: defaults.data(forKey: ShellPreferences.storageKey),
            checks: checks, protectedData: !locked && app.isProtectedDataAvailable
        ) {
            switch job {
            case .reading: return BookLogBackgroundRefresh.authorization(databaseURL: Self.database)
            case .film:
                guard let schedule = FilmLogBackgroundRefresh.schedule() else { return nil }
                switch schedule {
                case .unauthorized: return false
                case .waitingForReview: waitingForReview = true
                case .ready(let date): self.filmNotBefore = date
                @unknown default: return nil
                }
                return true
            case .gameCloud: return CloudManager.shared.authorized(.games)
            case .filmCloud: return CloudManager.shared.authorized(.film)
            case .bookCloud: return CloudManager.shared.authorized(.books)
            }
        }
        if gate == .ready && waitingForReview { return .waitingForReview }
        if gate == .unauthorized, let lane = CloudLane.allCases.first(where: { $0.job == job }),
           CloudManager.shared.records[lane]?.automaticPaused == true { return .paused }
        return gate
    }

    func start() {
        guard !installed else { return }
        installed = true
        registered = BGTaskScheduler.shared.register(forTaskWithIdentifier: BookWake.identifier,
                                                     using: .main) { task in
            MainActor.assumeIsolated {
                guard let refresh = task as? BGAppRefreshTask else {
                    task.setTaskCompleted(success: false)
                    return
                }
                BookWakeBridge.shared.receive(refresh)
            }
        }
        for name in [UIApplication.didEnterBackgroundNotification,
                     UIApplication.didBecomeActiveNotification,
                     UIApplication.willEnterForegroundNotification,
                     UIApplication.backgroundRefreshStatusDidChangeNotification,
                     UIApplication.protectedDataWillBecomeUnavailableNotification,
                     UIApplication.protectedDataDidBecomeAvailableNotification,
                     FilmLogBackgroundRefresh.authorizationDidChange,
                     FilmLogBackgroundRefresh.scheduleDidChange,
                     GameRelayCloud.pairingRevoked,
                     FilmLogCloud.pairingRevoked,
                     BookLogCloud.pairingRevoked,
                     UIApplication.didReceiveMemoryWarningNotification,
                     BookLogBackgroundRefresh.authorizationDidChange] {
            NotificationCenter.default.addObserver(self, selector: #selector(changed(_:)), name: name, object: nil)
        }
        refresh()
    }

    private func receive(_ refresh: BGAppRefreshTask) {
        let id = driver.deliver { success in
            refresh.expirationHandler = nil
            refresh.setTaskCompleted(success: success)
        }
        guard let id else { return }
        refresh.expirationHandler = {
            Task { @MainActor in BookWakeBridge.shared.driver.expire(id) }
        }
    }

    @objc private func changed(_ event: Notification) {
        switch event.name {
        case UIApplication.protectedDataWillBecomeUnavailableNotification: locked = true
        case UIApplication.protectedDataDidBecomeAvailableNotification: locked = false
        case UIApplication.willEnterForegroundNotification: foregroundTransition = true
        case UIApplication.didBecomeActiveNotification, UIApplication.didEnterBackgroundNotification:
            foregroundTransition = false
        default: break
        }
        var invalidate = Set<WakeJob>()
        if event.name == UIApplication.didReceiveMemoryWarningNotification || locked {
            CloudManager.shared.discardEncryptedCopies()
        }
        let revoked: CloudLane?
        switch event.name {
        case GameRelayCloud.pairingRevoked: revoked = .games
        case FilmLogCloud.pairingRevoked where (event.object as? URL)?.standardizedFileURL == Self.filmDatabase.standardizedFileURL:
            revoked = .film
        case BookLogCloud.pairingRevoked where (event.object as? URL)?.standardizedFileURL == Self.database.standardizedFileURL:
            revoked = .books
        default: revoked = nil
        }
        if let revoked {
            CloudManager.shared.pairingRevoked(revoked)
            invalidate.insert(revoked.job)
        }
        if event.name == BookLogBackgroundRefresh.authorizationDidChange { invalidate.insert(.reading) }
        if event.name == FilmLogBackgroundRefresh.authorizationDidChange { invalidate.insert(.film) }
        CloudManager.shared.reconcile(stopping: locked || foregroundTransition ||
            event.name == UIApplication.didEnterBackgroundNotification)
        driver.reconcile(invalidate: invalidate)
    }

    func setInterval(_ interval: BookWake.Interval, seen: BookWake.Interval, job: WakeJob) -> Bool {
        driver.setInterval(interval, seen: seen, for: job)
    }

    func refresh() {
        guard installed else { return }
        CloudManager.shared.reconcile()
        driver.reconcile()
    }
}

@MainActor struct BookWakeStatusSection: View {
    @ObservedObject var bridge: BookWakeBridge
    let job: WakeJob
    @State private var intervalChanged = false
    private var state: BookWake.Status { bridge.states[job] ?? .init() }
    private var key: String { job == .reading ? "shell.background" : "shell.background." + job.rawValue }
    private var title: String {
        switch job {
        case .reading: return "BookLog · Reeden"
        case .film: return "FilmLog · Simkl"
        case .gameCloud: return "PlayLog · 云同步"
        case .filmCloud: return "FilmLog · 云同步"
        case .bookCloud: return "BookLog · 云同步"
        }
    }

    private func intervalTitle(_ interval: BookWake.Interval) -> String {
        switch interval {
        case .halfHour: return "30 分钟"
        case .twoHours: return "2 小时"
        case .sixHours: return "6 小时"
        case .daily: return "24 小时"
        }
    }

    private var detail: String {
        let status = state
        if status.draining { return "正在结束上次检查" }
        if status.waitingForArchive { return "等待本应用的另一项检查结束" }
        if status.running { return "正在检查" }
        if status.submissionFailed { return "请求未提交" }
        switch status.gate {
        case .unsupported: return "此安装不支持"
        case .restricted: return "系统已限制"
        case .invalid: return "请检查应用设置"
        case .disabled: return "已停用"
        case .paused: return "已暂停"
        case .unauthorized: return "未授权"
        case .waitingForReview: return "请先在 FilmLog 核对 Simkl 变化"
        case .locked: return "等待设备或连接可用"
        case .ready: return status.queued == nil ? "等待提交" : "已请求系统安排"
        }
    }

    private func description(_ result: BookWake.Result) -> String {
        switch result {
        case .completed: return "已完成"
        case .skipped: return "已跳过"
        case .blocked: return "暂不可用"
        case .failed: return "未完成"
        case .deferred: return "排队时系统时间已到，已延后"
        case .expired: return "运行时间已到"
        case .cancelled: return "已取消"
        case .interrupted: return "上次运行未正常结束"
        }
    }

    var body: some View {
        Section {
            LabeledContent(title, value: detail)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(job == .reading ? "shell.background.books" : key + ".status")
            let seen = state.interval
            Picker("最短检查间隔", selection: Binding(
                get: { state.interval },
                set: { intervalChanged = !bridge.setInterval($0, seen: seen, job: job) }
            )) {
                ForEach(BookWake.Interval.allCases, id: \.self) { interval in
                    Text(intervalTitle(interval)).tag(interval)
                }
            }
            .accessibilityIdentifier(key + ".interval")
            if intervalChanged {
                Text("设置已变化或未保存，请核对后重试。").foregroundStyle(.secondary)
            }
            if state.gate == .ready, let date = state.queued {
                LabeledContent("最早请求时间") {
                    Text(date, format: .dateTime.month().day().hour().minute())
                }.accessibilityIdentifier(key + ".earliest")
            }
            if let last = state.last {
                LabeledContent("上次检查") {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(description(last.result))
                        Text(last.date, format: .dateTime.month().day().hour().minute())
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            if state.submissionFailed || state.gate == .locked {
                Button("重新检查调度状态") { bridge.refresh() }
                    .accessibilityIdentifier(key + ".retry")
            }
        } header: {
            Text("后台刷新")
        } footer: {
            switch job {
            case .reading: Text("在 BookLog 的 WebDAV 设置中单独授权。系统决定实际运行时间，失败后会延长重试间隔。")
            case .film: Text("在 FilmLog 的 Simkl 连接中授权。后台只检查变化，确认后才会入库。")
            case .bookCloud, .gameCloud, .filmCloud: Text("此间隔也用于前台自动同步。锁屏、停用或暂停自动检查时不收发。")
            }
        }
    }
}
