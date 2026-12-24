import Foundation
import BookLogCore

#if os(iOS)
import UIKit
import SwiftUI

private struct BookLogCloudKey: EnvironmentKey {
    static let defaultValue = false
}

public extension EnvironmentValues {
    var bookLogCloudSupported: Bool {
        get { self[BookLogCloudKey.self] }
        set { self[BookLogCloudKey.self] = newValue }
    }
}
#endif

/// The host owns the single encrypted mailbox, HTTPS conditional requests,
/// key storage and scheduling. The module handles only the local half-turn.
@MainActor public enum BookLogCloud {
    public typealias StorageIssue = BookCloudStorageIssue
    nonisolated static let cursorChanged = Notification.Name("BookLog.exchangeCursorChanged")
    public nonisolated static let pairingRevoked = Notification.Name("BookLog.pairingRevoked")

    /// Notify only after the local disconnection has committed. The URL
    /// identifies the root, including when a recovered archive was selected.
    static func disconnect(store: ReedenStore, account: String, location: BookArchiveLocation,
                           expected: UUID) async throws {
        try await store.disconnectExchange(account: account, expected: expected)
        NotificationCenter.default.post(name: pairingRevoked, object: location.original)
        NotificationCenter.default.post(name: .init("BookLog.exchangeChanged"), object: nil)
    }

    private static func checkAvailable() throws {
        try Task.checkCancellation()
        #if os(iOS)
        guard UIApplication.shared.isProtectedDataAvailable else { throw BookExchangeError.unavailable }
        #endif
    }

    public static func binding(databaseURL: URL) async throws -> Data {
        try checkAvailable()
        let result = try await BookCloudWorker.binding(location: .init(original: databaseURL))
        try checkAvailable()
        return result
    }

    public static func validate(databaseURL: URL, binding: Data) async throws -> Bool {
        try checkAvailable()
        return try await BookCloudWorker.validate(location: .init(original: databaseURL), binding: binding)
    }

    public static func validateOutgoing(databaseURL: URL, binding: Data, data: Data) async throws -> Bool {
        try checkAvailable()
        let current = try await BookCloudWorker.validate(location: .init(original: databaseURL),
                                                         binding: binding, outgoing: data)
        try checkAvailable()
        return current
    }

    public static func step(databaseURL: URL, binding: Data, incoming: Data?,
                            authorize: @escaping @Sendable () throws -> Void) async throws -> Data? {
        try checkAvailable()
        try authorize()
        // A standalone caller with a custom database layout must never touch
        // another module's sibling directory.
        let folder = databaseURL.deletingLastPathComponent()
        let directory = folder.deletingLastPathComponent().appendingPathComponent("Automation", isDirectory: true)
        let digest = folder.lastPathComponent == "Database" ? ReadingDigestChannel(directory: directory) : nil
        let job = Task {
            try await BookCloudWorker.step(location: .init(original: databaseURL), binding: binding,
                                           incoming: incoming, digest: digest, didUpdate: { content in
                let center = NotificationCenter.default
                if content {
                    center.post(name: .init("BookLog.exchangeChanged"), object: databaseURL)
                    center.post(name: .init("BookLog.readingDigestChanged"), object: databaseURL)
                } else {
                    center.post(name: cursorChanged, object: databaseURL)
                }
            }, authorize: authorize)
        }
        #if os(iOS)
        let center = NotificationCenter.default
        let lock = center.addObserver(forName: UIApplication.protectedDataWillBecomeUnavailableNotification,
                                      object: nil, queue: .main) { _ in job.cancel() }
        defer { center.removeObserver(lock) }
        #endif
        let result = try await withTaskCancellationHandler {
            try await job.value
        } onCancel: {
            job.cancel()
        }
        try checkAvailable()
        try authorize()
        return result
    }
}
