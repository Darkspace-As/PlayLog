import Foundation

/// All windows for one archive directory share a session. Only this process may
/// change the selected archive or write a digest. App Intents remain read-only.
@MainActor
public final class BookArchiveSession {
    private final class WeakSession {
        weak var value: BookArchiveSession?
        init(_ session: BookArchiveSession) { value = session }
    }
    private static var sessions: [URL: WeakSession] = [:]
    private let location: BookArchiveLocation
    public private(set) var generation = UUID()
    public private(set) var changingArchive = false
    private var digestRevision = UUID()
    private var mailboxBusy = false
    private var gate = ForegroundSyncGate()
    private var limitedUntil: [String: Date] = [:]
    private var download: (owner: UUID, automatic: Bool, background: Bool, task: Task<BackupSyncResult, Error>)?

    private init(location: BookArchiveLocation) { self.location = location }

    public static func shared(for location: BookArchiveLocation) -> BookArchiveSession {
        let key = location.original.deletingLastPathComponent().standardizedFileURL
        if let existing = sessions[key]?.value { return existing }
        sessions = sessions.filter { $0.value.value != nil }
        let session = BookArchiveSession(location: location)
        sessions[key] = WeakSession(session)
        return session
    }

    public func check(window: UUID, archive: String) throws {
        guard !changingArchive, window == generation, try location.activeID() == archive
        else { throw ArchiveRecoveryError.invalidSelection }
    }

    /// Disable consent synchronously before releasing the main actor to perform
    /// recovery. A failed recovery leaves consent disabled and the window usable.
    public func change(window: UUID, archive: String, disable: () throws -> Void,
                       operation: () async throws -> Void) async throws {
        try check(window: window, archive: archive)
        guard !mailboxBusy else { throw ArchiveRecoveryError.busy }
        try disable()
        download?.task.cancel()
        changingArchive = true
        digestRevision = UUID()
        defer { changingArchive = false }
        try await operation()
        generation = UUID()
    }

    /// Once a privacy hold or its acknowledgement is committed, drop every
    /// scene's old navigation and in-flight publication, even for the same ID.
    public func visibilityChanged(window: UUID, archive: String) throws {
        try check(window: window, archive: archive)
        download?.task.cancel()
        digestRevision = UUID()
        generation = UUID()
    }

    /// A publication ticket belongs to a particular consent cycle. It cannot
    /// survive a newer refresh, a suspension or a revoke/re-enable in any window.
    public func beginDigestChange(window: UUID, archive: String) throws -> UUID {
        try check(window: window, archive: archive)
        digestRevision = UUID()
        return digestRevision
    }

    public func checkPublication(window: UUID, archive: String, revision: UUID) throws {
        try check(window: window, archive: archive)
        guard digestRevision == revision else { throw ReadingDigestError.disabled }
    }

    /// Only guards the local mailbox step, never the network round trip.
    func claimMailbox(window: UUID, archive: String) throws {
        try check(window: window, archive: archive)
        guard !mailboxBusy else { throw ArchiveRecoveryError.busy }
        mailboxBusy = true
    }

    func releaseMailbox() { mailboxBusy = false }

    /// A single read may be underway for this archive across all scenes.
    /// Only the scene that started a read can cancel it by becoming inactive.
    public func synchronize(window: UUID, archive: String, owner: UUID, automatic: Bool,
                            saved: Bool, now: Date = Date(), background: Bool = false,
                            operation: @escaping @Sendable () async throws -> BackupSyncResult)
    async throws -> BackupSyncResult? {
        try check(window: window, archive: archive)
        try Task.checkCancellation()
        if background && !(saved && automatic) { throw BackupSyncError.unsupportedResource }
        guard download == nil else {
            if automatic { return nil }
            throw BackupSyncError.busy
        }
        if let expiry = limitedUntil[archive], now < expiry { throw BackupSyncError.httpStatus(429) }
        if automatic {
            guard saved, gate.begin(archive: archive, enabled: true, now: now) else { return nil }
        } else if saved {
            _ = gate.begin(archive: archive, enabled: true, now: now)
        }
        let task = Task {
            try Task.checkCancellation()
            return try await operation()
        }
        download = (owner, automatic, background, task)
        defer { download = nil }
        do {
            let result = try await withTaskCancellationHandler(operation: { try await task.value },
                                                                onCancel: { task.cancel() })
            guard !task.isCancelled else { throw CancellationError() }
            try check(window: window, archive: archive)
            return result
        } catch {
            if (error as? BackupSyncError) == .httpStatus(429) {
                limitedUntil[archive] = Date().addingTimeInterval(60)
            }
            throw error
        }
    }

    public func stopDownload(owner: UUID) {
        if owner == download?.owner { download?.task.cancel() }
    }

    public func stopAutomaticRefresh(owner: UUID? = nil) {
        guard let download, download.automatic, !download.background, owner == nil || owner == download.owner else { return }
        download.task.cancel()
    }

    public func stopBackgroundRefresh() {
        if let download, download.background { download.task.cancel() }
    }

    public func connectionChanged(window: UUID, archive: String) throws {
        try check(window: window, archive: archive)
        download?.task.cancel()
        gate.forget(archive: archive)
    }
}
