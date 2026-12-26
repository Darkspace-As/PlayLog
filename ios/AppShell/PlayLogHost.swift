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

enum HostFileProtection {
    // Only stateless functions cross the host boundary. Authentication and file selection
    // remain scoped to the module's sheet. Never store a password on behalf of either app.
    static let gameFiles = GameRelayProtection(
        seal: { try BackupLock.seal($0, password: $1, for: .gameRelay) },
        open: { try BackupLock.open($0, password: $1, for: .gameRelay) },
        recognizes: { BackupLock.Purpose.gameRelay.recognizes($0) },
        validPassword: { BackupLock.validPassword($0) })
    static let filmBackup = FilmLogBackupProtection(
        seal: { try BackupLock.seal($0, password: $1, for: .filmBackup) },
        open: { try BackupLock.open($0, password: $1, for: .filmBackup) },
        recognizes: { BackupLock.Purpose.filmBackup.recognizes($0) },
        validPassword: { BackupLock.validPassword($0) })
    static let bookBackup = BookLogExchangeProtection(
        seal: { try BackupLock.seal($0, password: $1, for: .bookBackup) },
        open: { try BackupLock.open($0, password: $1, for: .bookBackup) },
        recognizes: { BackupLock.Purpose.bookBackup.recognizes($0) },
        validPassword: { BackupLock.validPassword($0) })
    static let bookFiles = BookLogExchangeProtection(
        seal: { try BackupLock.seal($0, password: $1, for: .bookExchange) },
        open: { try BackupLock.open($0, password: $1, for: .bookExchange) },
        recognizes: { BackupLock.Purpose.bookExchange.recognizes($0) },
        validPassword: { BackupLock.validPassword($0) })
}

@MainActor
struct PlayLogHost: View {
    var body: some View {
        MultiAppShell(automatic: .shared) { id, permitted, interactive, present in
            switch id {
            case .games:
                Home().environment(\.gameSwitcher, present)
                    .environment(\.gameAutomaticRefreshAllowed, permitted)
                    .environment(\.gameRelayProtection, HostFileProtection.gameFiles)
                    .task(id: permitted) {
                        if permitted { await CloudManager.shared.foreground(.games) }
                    }
            case .books:
                BookLogRoot(
                    databaseURL: BookWakeBridge.database,
                    readingDigestChannel: BookLogSummary.channel(in: .applicationSupportDirectory),
                    presentSwitcher: present
                )
                .environment(\.bookLogAutomaticRefreshAllowed, permitted)
                .environment(\.bookLogCloudSupported, true)
                .environment(\.bookLogBackupProtection, HostFileProtection.bookBackup)
                .task(id: permitted) {
                    if permitted { await CloudManager.shared.foreground(.books) }
                }
                .environment(\.bookLogExchangeProtection, HostFileProtection.bookFiles)
                .environment(\.bookLogBackgroundRefreshSupported, BookWakeBridge.shared.registered)
            case .film:
                FilmLogRoot(presentSwitcher: present)
                    .environment(\.filmLogAutomaticRefreshAllowed, permitted)
                    .environment(\.filmLogCloudSupported, true)
                    .environment(\.filmLogBackupProtection, HostFileProtection.filmBackup)
                    .task(id: permitted) {
                        if permitted { await CloudManager.shared.foreground(.film) }
                    }
                    .environment(\.filmLogBackgroundRefreshSupported, BookWakeBridge.shared.registered)
                    .environment(\.filmLogInteractiveAuthorizationAllowed, interactive)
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
