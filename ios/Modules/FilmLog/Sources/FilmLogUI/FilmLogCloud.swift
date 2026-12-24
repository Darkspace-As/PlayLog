import Foundation
import FilmLogCore
#if os(iOS)
import SwiftUI
import UIKit

private enum FilmCloudSupported: EnvironmentKey {
    static let defaultValue = false
}
public extension EnvironmentValues {
    var filmLogCloudSupported: Bool {
        get { self[FilmCloudSupported.self] }
        set { self[FilmCloudSupported.self] = newValue }
    }
}
#endif

/// The shell owns the encrypted transport and Keychain. Only this module
/// knows the film schema or the contents of the plaintext record stream.
@MainActor public enum FilmLogCloud {
    public static let pairingRevoked = Notification.Name("app.darkspace.filmlog.cloud.revoked")
    static let changed = Notification.Name("app.darkspace.filmlog.cloud.changed")

    static let statusChanged = Notification.Name("app.darkspace.filmlog.cloud.statusChanged")

    private nonisolated static func open(_ url: URL) async throws -> FilmStore {
        try Task.checkCancellation()
        return try FilmStore(cloudDatabaseURL: url)
    }

    static func store(_ url: URL) async throws -> FilmStore {
        try Task.checkCancellation()
        #if os(iOS)
        guard UIApplication.shared.isProtectedDataAvailable else { throw CancellationError() }
        #endif
        return try await open(url)
    }

    public static func conflictCount(databaseURL: URL) async throws -> Int {
        try await store(databaseURL).cloudConflictCount()
    }

    public static func prepare(databaseURL: URL) async throws -> String {
        try await store(databaseURL).prepareCloud()
    }

    public static func pair(databaseURL: URL, peer: String) async throws {
        guard let id = UUID(uuidString: peer) else { throw FilmError.invalid }
        try await store(databaseURL).pairCloud(peer: id)
    }

    public static func unpair(databaseURL: URL, localID: String) async throws {
        guard let id = UUID(uuidString: localID) else { throw FilmError.invalid }
        try await revoke(store(databaseURL), databaseURL: databaseURL, local: id)
    }

    static func revoke(_ archive: FilmStore, databaseURL: URL, local: UUID,
                       expected: FilmCloudStatus? = nil) async throws {
        try await archive.unpairCloud(localID: local, expected: expected)
        // Post on the main actor immediately after COMMIT, including if
        // cancellation raced the committed write.
        NotificationCenter.default.post(name: pairingRevoked, object: databaseURL)
        NotificationCenter.default.post(name: statusChanged, object: databaseURL)
    }

    public static func binding(databaseURL: URL) async throws -> Data {
        try await store(databaseURL).cloudBinding()
    }

    public static func validate(databaseURL: URL, binding: Data) async throws -> Bool {
        do { return try await store(databaseURL).cloudValid(binding: binding) }
        catch is CancellationError { throw CancellationError() }
        catch { return false }
    }

    public static func validateOutgoing(databaseURL: URL, binding: Data, data: Data) async throws -> Bool {
        do { return try await store(databaseURL).cloudValid(binding: binding, outgoing: data) }
        catch is CancellationError { throw CancellationError() }
        catch { return false }
    }

    public static func step(databaseURL: URL, binding: Data, incoming: Data?,
                            authorize: @escaping @Sendable () throws -> Void) async throws -> Data? {
        try authorize()
        let archive = try await store(databaseURL)
        let task = Task {
            try await archive.cloudStep(binding: binding, incoming: incoming, authorize: authorize)
        }
        #if os(iOS)
        let observer = NotificationCenter.default.addObserver(
            forName: UIApplication.protectedDataWillBecomeUnavailableNotification,
            object: nil, queue: .main) { _ in task.cancel() }
        defer { NotificationCenter.default.removeObserver(observer) }
        #endif
        let (bytes, updated, changedStatus) = try await withTaskCancellationHandler(operation: {
            try await task.value
        }, onCancel: { task.cancel() })
        if updated { NotificationCenter.default.post(name: changed, object: databaseURL) }
        if changedStatus { NotificationCenter.default.post(name: statusChanged, object: databaseURL) }
        try Task.checkCancellation()
        try authorize()
        return bytes
    }
}
