import Foundation

/// Stored only inside the archive's protected connection item. A fresh nonce
/// on every grant rejects a delayed result even after revoke and re-enable.
struct BookBackgroundGrant: Codable, Sendable, Equatable {
    let version: Int
    let scope: UUID
    let nonce: UUID
    let archive: String
    let device: UInt64
    let inode: UInt64
    let created: Date?

    static func identity(of url: URL) throws -> (UInt64, UInt64, Date?) {
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let device = attributes[.systemNumber] as? NSNumber,
              let inode = attributes[.systemFileNumber] as? NSNumber
        else { throw ArchiveRecoveryError.missingArchive }
        #if os(iOS)
        guard let date = attributes[.creationDate] as? Date else { throw ArchiveRecoveryError.missingArchive }
        return (device.uint64Value, inode.uint64Value, date)
        #else
        // Linux ctime is a change time. It need not be stable after an import.
        return (device.uint64Value, inode.uint64Value, nil)
        #endif
    }

    init(location: BookArchiveLocation, scope: UUID) throws {
        let id = try location.activeID(), url = try location.databaseURL(id: id)
        let file = try Self.identity(of: url)
        guard try DatabaseBoundary.backgroundEligible(url), try location.activeID() == id
        else { throw ReedenError.sourceHeld }
        version = 1
        self.scope = scope
        nonce = UUID()
        archive = id
        (device, inode, created) = file
    }

    func matchesFile(location: BookArchiveLocation) throws -> Bool {
        guard version == 1, try location.activeID() == archive else { return false }
        let url = try location.databaseURL(id: archive)
        guard FileManager.default.fileExists(atPath: url.path),
              try Self.identity(of: url) == (device, inode, created)
        else { return false }
        return true
    }

    func matches(location: BookArchiveLocation) throws -> Bool {
        guard try matchesFile(location: location) else { return false }
        return try DatabaseBoundary.backgroundEligible(location.databaseURL(id: archive))
    }
}

/// No scheduler, UI or Keychain dependencies. The iOS adapter supplies a
/// noninteractive read of the selected archive's credential at each checkpoint.
@MainActor public enum BookBackgroundWorker {
    public enum Outcome: Equatable, Sendable {
        case updated, unchanged, skipped, unavailable, failed, cancelled
    }
    public typealias Load = @MainActor @Sendable (String) throws -> DAVConnectionSettings?
    private static let account = "reeden.local-import"
    private enum AccessError: Error { case unavailable }
    nonisolated static let maxBytes = 12 * 1024 * 1024

    public static func authorization(location: BookArchiveLocation, load: Load) -> Bool? {
        do {
            let session = BookArchiveSession.shared(for: location)
            let id = try location.activeID()
            try session.check(window: session.generation, archive: id)
            guard FileManager.default.fileExists(atPath: try location.databaseURL(id: id).path),
                  let settings = try load(id) else { return false }
            return try settings.allowsBackgroundRefresh(at: location) && !settings.automaticAccessPaused(at: location)
        } catch { return nil }
    }

    public static func perform(location: BookArchiveLocation, digest: ReadingDigestChannel?,
                               load: @escaping Load) async -> Outcome {
        await run(location: location, digest: digest, load: load,
                  transport: BoundedDAVTransport(maxBytes: maxBytes), deadline: .seconds(18))
    }

    public typealias CommitLoad = @Sendable (String) throws -> DAVConnectionSettings?

    public static func perform(location: BookArchiveLocation, digest: ReadingDigestChannel?,
                               load: @escaping Load, commitLoad: @escaping CommitLoad) async -> Outcome {
        await run(location: location, digest: digest, load: load,
                  transport: BoundedDAVTransport(maxBytes: maxBytes), deadline: .seconds(18), commitLoad: commitLoad)
    }

    static func run(location: BookArchiveLocation, digest: ReadingDigestChannel?,
                    load: @escaping Load, transport: any DAVTransport, deadline: Duration,
                    commitLoad: CommitLoad? = nil) async -> Outcome {
        guard !Task.isCancelled else { return .cancelled }
        let session = BookArchiveSession.shared(for: location)
        let window = session.generation, owner = UUID()
        let archive: String, settings: DAVConnectionSettings, store: ReedenStore
        do {
            archive = try location.activeID()
            try session.check(window: window, archive: archive)
            let url = try location.databaseURL(id: archive)
            guard FileManager.default.fileExists(atPath: url.path), let connection = try load(archive),
                  let grant = connection.backgroundGrant, grant.scope == connection.receiptScope,
                  try grant.matchesFile(location: location) else { return .skipped }
            guard try DatabaseBoundary.backgroundEligible(url) else {
                // A preceding process could have committed the hold, then
                // terminated before clearing the old derived summary.
                protect(session: session, window: window, archive: archive, digest: digest)
                return .skipped
            }
            guard try !connection.automaticAccessPaused(at: location) else { return .skipped }
            settings = connection
            store = try ReedenStore(path: url.path, existingOnly: true)
        } catch { return Task.isCancelled ? .cancelled : .unavailable }

        let validate: @Sendable () async throws -> Void = { @MainActor in
            try Task.checkCancellation()
            guard (try? session.check(window: window, archive: archive)) != nil else { throw CancellationError() }
            let loaded: DAVConnectionSettings?
            do { loaded = try load(archive) } catch { throw AccessError.unavailable }
            guard let current = loaded, current.backgroundGrant == settings.backgroundGrant,
                  current.sameResourceAndAuthorization(as: settings),
                  current.allowsCellularForAutomatic == settings.allowsCellularForAutomatic,
                  try current.allowsBackgroundRefresh(at: location)
            else { throw CancellationError() }
        }
        let timeout = Task {
            do { try await Task.sleep(for: deadline) } catch { return }
            session.stopDownload(owner: owner)
        }
        defer { timeout.cancel() }
        do {
            let source = account
            let result = try await session.synchronize(window: window, archive: archive, owner: owner,
                                                       automatic: true, saved: true, background: true) {
                try await validate()
                guard let root = URL(string: settings.root) else { throw DAVError.invalidEndpoint }
                let dav = try WebDAVReadOnly(root: root)
                let credentials = settings.user.isEmpty && settings.password.isEmpty ? nil :
                    try DAVCredentials(username: settings.user, password: settings.password)
                let sync = BackupSynchronizer(store: store, transport: transport)
                return try await sync.synchronizeChecked(dav: dav, segments: settings.path.components(separatedBy: "/"),
                    account: source, credentials: credentials, receiptScope: settings.receiptScope,
                    forceDownload: false, progress: nil, backgroundCheck: validate, commitCheck: {
                        if let commitLoad {
                            try settings.confirmAuthorization(current: commitLoad(archive), at: location, background: true)
                        } else {
                            guard try settings.backgroundGrant?.matchesFile(location: location) == true
                            else { throw CancellationError() }
                        }
                    }, avoidCellular: !settings.allowsCellularForAutomatic,
                    pauseKey: settings.automaticPauseKey, automatic: true)
            }
            guard let result else { return .skipped }
            if let digest, digest.isEnabled() {
                await updateDigest(digest, session: session, window: window, archive: archive, store: store)
            }
            if case .imported(let counts) = result,
               counts.inserted + counts.updated + counts.conflicts > 0 { return .updated }
            return .unchanged
        } catch AccessError.unavailable {
            return .unavailable
        } catch ReedenError.unsupportedPrivacyState {
            if (try? await store.sourcePrivacyHold(account: account)) == nil {
                try? await store.recordFailure(account: account, code: "SYNC_PRIVACY_UNSUPPORTED")
            }
            protect(session: session, window: window, archive: archive, digest: digest)
            return .failed
        } catch ReedenError.sourceHeld {
            protect(session: session, window: window, archive: archive, digest: digest)
            return .failed
        } catch {
            if Task.isCancelled || error is CancellationError || (error as? URLError)?.code == .cancelled {
                return .cancelled
            }
            return .failed
        }
    }

    private static func protect(session: BookArchiveSession, window: UUID, archive: String,
                                digest: ReadingDigestChannel?) {
        guard (try? session.check(window: window, archive: archive)) != nil else { return }
        try? digest?.disable()
        try? session.visibilityChanged(window: window, archive: archive)
    }

    private static func updateDigest(_ channel: ReadingDigestChannel, session: BookArchiveSession,
                                     window: UUID, archive: String, store: ReedenStore) async {
        guard let revision = try? session.beginDigestChange(window: window, archive: archive) else { return }
        do {
            let digest = try await store.readingDigest(account: account)
            try session.checkPublication(window: window, archive: archive, revision: revision)
            try Task.checkCancellation()
            try channel.publish(digest)
        } catch {
            guard (try? session.checkPublication(window: window, archive: archive, revision: revision)) != nil
            else { return }
            try? channel.suspend()
        }
    }
}
