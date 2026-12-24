import SwiftUI
import BookLogUI
import FilmLogUI

private enum GameSwitcherKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

extension EnvironmentValues {
    var gameSwitcher: (() -> Void)? {
        get { self[GameSwitcherKey.self] }
        set { self[GameSwitcherKey.self] = newValue }
    }
}

struct GameSwitcherButton: View {
    @Environment(\.gameSwitcher) private var present
    var body: some View {
        if let present {
            Button(action: present) {
                Label("切换应用", systemImage: "square.grid.2x2")
            }.accessibilityIdentifier("shell.switch.games")
        }
    }
}

@MainActor
struct PlayLogHost: View {
    var body: some View {
        MultiAppShell(automatic: .shared) { id, permitted, present in
            switch id {
            case .games:
                Home().environment(\.gameSwitcher, present)
                    .environment(\.gameAutomaticRefreshAllowed, permitted)
            case .books:
                BookLogRoot(
                    databaseURL: BookWakeBridge.database,
                    readingDigestChannel: BookLogSummary.channel(in: .applicationSupportDirectory),
                    presentSwitcher: present
                )
                .environment(\.bookLogAutomaticRefreshAllowed, permitted)
                .environment(\.bookLogBackgroundRefreshSupported, BookWakeBridge.shared.registered)
            case .film:
                FilmLogRoot(presentSwitcher: present)
                    .environment(\.filmLogAutomaticRefreshAllowed, permitted)
            case .music:
                // Not registered. Keep a recovery path if a future entry has no factory.
                VStack(spacing: 16) {
                    Label("此应用尚不可用", systemImage: "square.dashed")
                    Button("切换应用", action: present)
                }
            }
        }
        .background { ScenePrivacy().frame(width: 0, height: 0) }
    }
}
