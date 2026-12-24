import Foundation
import BookLogCore

/// Shortcuts read only BookLog's short-lived aggregate. The intent never opens an archive.
enum BookLogSummary {
    static func channel(in support: URL) -> ReadingDigestChannel {
        ReadingDigestChannel(directory: support.appendingPathComponent("BookLog/Automation", isDirectory: true))
    }

    static func response(preferences: Data?, channel: ReadingDigestChannel,
                         now: Date = Date(), zone: TimeZone = .current) -> String {
        // A missing or corrupt preference must not silently re-enable the shortcut.
        // Unlike UI recovery, returning a private aggregate requires an intact v1 selection.
        guard let preferences, preferences.count <= 4096,
              let state = try? JSONDecoder().decode(ShellPreferences.self, from: preferences),
              state == ShellPreferences.restore(preferences), state.enabled(.books),
              let fields = try? JSONSerialization.jsonObject(with: preferences) as? [String: Any],
              Set(fields.keys).isSubset(of: ["order", "disabled", "last", "launch"]),
              (fields["disabled"] as? [String])?.count == state.disabled.count,
              // All v1 keys and values are plain module IDs. Extra separators indicate duplicate keys.
              preferences.filter({ $0 == 0x3a }).count == fields.count else { return "请先在应用切换器中启用 BookLog。" }
        switch channel.status(now: now, zone: zone) {
        case .available(let summary): return summary.shortcutText
        case .disabled: return "请先在 BookLog 的阅读偏好中授权今日阅读摘要。"
        case .awaitingRefresh, .stale: return "请在 BookLog 中刷新今日阅读摘要。"
        case .invalid: return "今日阅读摘要暂时不可用。"
        }
    }
}

#if os(iOS)
import AppIntents

struct PlayLogBookSummaryIntent: AppIntent {
    static var title: LocalizedStringResource = "BookLog 今日阅读摘要"
    static var description = IntentDescription("读取已授权的本地阅读汇总。不会同步或修改书籍记录。")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let text = BookLogSummary.response(
            preferences: UserDefaults.standard.data(forKey: ShellPreferences.storageKey),
            channel: BookLogSummary.channel(in: .applicationSupportDirectory))
        return .result(value: text)
    }
}

struct PlayLogShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PlayLogBookSummaryIntent(),
                    phrases: ["在\(.applicationName)查看今日阅读"],
                    shortTitle: "今日阅读摘要", systemImageName: "book")
    }
}
#endif
