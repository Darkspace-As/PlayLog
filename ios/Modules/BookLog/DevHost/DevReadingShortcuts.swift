#if os(iOS)
import Foundation
import AppIntents
import BookLogCore

/// The development app and its app-target intent share their own sandbox only.
/// Never resolve a production app group or read the SQLite archive from an intent.
enum DevReadingDigest {
    static func channel() throws -> ReadingDigestChannel {
        let support = try FileManager.default.url(for:.applicationSupportDirectory,in:.userDomainMask,appropriateFor:nil,create:false)
        return ReadingDigestChannel(directory:support.appendingPathComponent("BookLog/Automation",isDirectory:true))
    }
}

struct BookLogTodayDigestIntent: AppIntent {
    static var title: LocalizedStringResource = "BookLog 今日阅读摘要"
    static var description = IntentDescription("读取已授权的近期阅读汇总，不启动同步或修改档案。")
    static var openAppWhenRun: Bool = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        // Test runs must not touch the normal app's digest.
        guard !ProcessInfo.processInfo.arguments.contains("--booklog-ui-test"),let channel=try? DevReadingDigest.channel() else {
            return .result(value:"阅读摘要不可用。")
        }
        switch channel.status() {
        case .available(let digest): return .result(value:digest.shortcutText)
        case .disabled: return .result(value:"阅读摘要未启用。")
        case .awaitingRefresh,.stale: return .result(value:"阅读摘要需要在 BookLog 中刷新。")
        case .invalid: return .result(value:"阅读摘要不可用。")
        }
    }
}
struct BookLogDevelopmentShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent:BookLogTodayDigestIntent(), phrases:["在\(.applicationName)查看今日阅读"],shortTitle:"今日阅读摘要",systemImageName:"book.open")
    }
}
#endif
