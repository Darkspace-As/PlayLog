#if os(iOS) || os(Linux)
import Foundation
import FilmLogCore
#if os(iOS)
import SwiftUI
import UIKit

private struct FilmBackgroundSupportKey: EnvironmentKey {
    static let defaultValue = false
}

public extension EnvironmentValues {
    var filmLogBackgroundRefreshSupported: Bool {
        get { self[FilmBackgroundSupportKey.self] }
        set { self[FilmBackgroundSupportKey.self] = newValue }
    }
}
#endif

@MainActor public enum FilmLogBackgroundRefresh {
    public enum Outcome: Equatable, Sendable {
        case updated, unchanged, skipped, unavailable, failed, cancelled
    }

    // Only the device-local scheduling decision leaves this module.
    public enum Schedule: Equatable, Sendable {
        case unauthorized, waitingForReview, ready(notBefore: Date?)
    }
    public static let scheduleDidChange = Notification.Name("FilmLog.Simkl.ScheduleChanged")
    public static let authorizationDidChange = Notification.Name("FilmLog.Simkl.BackgroundAuthorizationChanged")

    #if os(iOS)
    public static func authorization() -> Bool {
        guard let state = schedule() else { return false }
        return state != .unauthorized
    }

    public static func schedule() -> Schedule? {
        guard UIApplication.shared.isProtectedDataAvailable else { return nil }
        guard FileManager.default.fileExists(atPath: URL.applicationSupportDirectory.appending(path: "FilmLog/film.sqlite").path)
        else { return .unauthorized }
        return SimklConnection(profile: LibraryModel.localProfile, directory: nil).backgroundSchedule
    }

    public static func perform() async -> Outcome {
        guard !Task.isCancelled else { return .cancelled }
        let app = UIApplication.shared
        guard app.applicationState == .background, app.isProtectedDataAvailable,
              app.backgroundRefreshStatus == .available else { return .unavailable }
        let profile = LibraryModel.localProfile
        let file = URL.applicationSupportDirectory.appending(path: "FilmLog/film.sqlite")
        let connection = SimklConnection(profile: profile, directory: nil)
        return await connection.runBackground(profile: profile, check: { cursor, account in
            try await cursor.checkArchive(file, account: account, profile: profile)
        }, permitted: {
            app.isProtectedDataAvailable && app.applicationState == .background && app.backgroundRefreshStatus == .available
        })
    }
    #endif
}
#endif
