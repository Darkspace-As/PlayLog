import SwiftUI
import UIKit
import BackgroundTasks
import BookLogUI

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

    @Published private(set) var status = BookWake.Status()
    private(set) var registered = false
    private var installed = false
    private var locked = false
    private var foregroundTransition = false
    private lazy var driver = makeDriver()

    private func makeDriver() -> BookWakeDriver {
        let service = BookWakeDriver(
            defaults: .standard,
            permission: { [weak self] in self?.permission() ?? .unsupported },
            background: { [weak self] in
                self?.foregroundTransition == false && UIApplication.shared.applicationState == .background
            },
            submit: { earliest in
                let request = BGAppRefreshTaskRequest(identifier: BookWake.identifier)
                request.earliestBeginDate = earliest
                try BGTaskScheduler.shared.submit(request)
            },
            unschedule: {
                BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: BookWake.identifier)
            },
            operation: {
                guard !Task.isCancelled else { return .cancelled }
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
        service.publish = { [weak self] state in self?.status = state }
        return service
    }

    private func permission() -> BookWake.Gate {
        let app = UIApplication.shared
        let defaults = UserDefaults.standard
        if defaults.object(forKey: ShellPreferences.storageKey) == nil { return .unauthorized }
        let saved = AutomaticChecks(stored: defaults.object(forKey: AutomaticChecks.key))
        let memory = AutomaticCheckStore.shared.value
        // A refused write must also stop the runner even if the old preference is still readable.
        let checks = saved == memory ? saved : AutomaticChecks(stored: Data())
        return BookWake.permission(
            registered: registered, systemAllows: app.backgroundRefreshStatus == .available,
            preferences: defaults.data(forKey: ShellPreferences.storageKey),
            checks: checks, protectedData: !locked && app.isProtectedDataAvailable
        ) { BookLogBackgroundRefresh.authorization(databaseURL: Self.database) }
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
        driver.reconcile(invalidate: event.name == BookLogBackgroundRefresh.authorizationDidChange)
    }

    func setInterval(_ interval: BookWake.Interval, seen: BookWake.Interval) -> Bool {
        driver.setInterval(interval, seen: seen)
    }

    func refresh() {
        guard installed else { return }
        driver.reconcile()
    }
}

@MainActor struct BookWakeStatusSection: View {
    @ObservedObject var bridge: BookWakeBridge
    @State private var intervalChanged = false

    private func intervalTitle(_ interval: BookWake.Interval) -> String {
        switch interval {
        case .halfHour: return "30 分钟"
        case .twoHours: return "2 小时"
        case .sixHours: return "6 小时"
        case .daily: return "24 小时"
        }
    }

    private var detail: String {
        let status = bridge.status
        if status.draining { return "正在结束上次检查" }
        if status.running { return "正在检查" }
        if status.submissionFailed { return "请求未提交" }
        switch status.gate {
        case .unsupported: return "此安装不支持"
        case .restricted: return "系统已限制"
        case .invalid: return "请检查应用设置"
        case .disabled: return "已停用"
        case .paused: return "已暂停"
        case .unauthorized: return "未授权"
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
        case .expired: return "运行时间已到"
        case .cancelled: return "已取消"
        case .interrupted: return "上次运行未正常结束"
        }
    }

    var body: some View {
        Section {
            LabeledContent("BookLog", value: detail)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("shell.background.books")
            let seen = bridge.status.interval
            Picker("最短检查间隔", selection: Binding(
                get: { bridge.status.interval },
                set: { intervalChanged = !bridge.setInterval($0, seen: seen) }
            )) {
                ForEach(BookWake.Interval.allCases, id: \.self) { interval in
                    Text(intervalTitle(interval)).tag(interval)
                }
            }
            .accessibilityIdentifier("shell.background.interval")
            if intervalChanged {
                Text("设置已变化或未保存，请核对后重试。").foregroundStyle(.secondary)
            }
            if bridge.status.gate == .ready, let date = bridge.status.queued {
                LabeledContent("最早请求时间") {
                    Text(date, format: .dateTime.month().day().hour().minute())
                }.accessibilityIdentifier("shell.background.earliest")
            }
            if let last = bridge.status.last {
                LabeledContent("上次检查") {
                    VStack(alignment: .trailing, spacing: 3) {
                        Text(description(last.result))
                        Text(last.date, format: .dateTime.month().day().hour().minute())
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            if bridge.status.submissionFailed || bridge.status.gate == .locked {
                Button("重新检查调度状态") { bridge.refresh() }
                    .accessibilityIdentifier("shell.background.retry")
            }
        } header: {
            Text("后台刷新")
        } footer: {
            Text("在 BookLog 的 WebDAV 设置中单独授权。系统决定实际运行时间，失败后会延长重试间隔。暂停自动检查也会暂停后台刷新。")
        }
    }
}
