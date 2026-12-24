import Foundation

/// The host's protected item holds this opaque file/pair binding. It is never
/// enough by itself: the host checks the live consent nonce at each write.
struct BookCloudLease: Sendable {
    static let account = "reeden.local-import"
    let location: BookArchiveLocation
    let grant: BookBackgroundGrant
    let manualEpoch: UUID?
    private struct Binding: Codable {
        let grant: BookBackgroundGrant
        let manualEpoch: UUID?
    }

    let authorize: @Sendable () throws -> Void

    func check() throws {
        try Task.checkCancellation()
        guard try grant.matchesFile(location: location) else { throw BookExchangeError.stale }
        try authorize()
        try Task.checkCancellation()
    }

    static func issue(location: BookArchiveLocation) async throws -> Data {
        try Task.checkCancellation()
        let url = try location.activeURL()
        let identity = try BookBackgroundGrant.identity(of: url)
        let cursor = try DatabaseBoundary.cloudCursor(url)
        let grant = try BookBackgroundGrant(location: location, scope: cursor.pair)
        guard try location.activeURL() == url, (grant.device, grant.inode, grant.created) == identity,
              try DatabaseBoundary.cloudCursor(url).token == cursor.token else { throw BookExchangeError.stale }
        try Task.checkCancellation()
        return try BookExchangeFile.encode(Binding(grant: grant, manualEpoch: cursor.manualEpoch))
    }

    static func load(location: BookArchiveLocation, binding: Data,
                     authorize: @escaping @Sendable () throws -> Void) async throws -> Self {
        guard binding.count <= 2048,
              let consent = try? JSONDecoder().decode(Binding.self, from: binding),
              try BookExchangeFile.encode(consent) == binding else { throw BookExchangeError.invalidFile }
        let grant = consent.grant
        let lease = Self(location: location, grant: grant, manualEpoch: consent.manualEpoch, authorize: authorize)
        try lease.check()
        let cursor = try DatabaseBoundary.cloudCursor(location.databaseURL(id: grant.archive))
        guard cursor.pair == grant.scope, cursor.manualEpoch == consent.manualEpoch
        else { throw BookExchangeError.wrongPair }
        try lease.check()
        return lease
    }

    func connect() async throws -> ReedenStore {
        try check()
        let file = try location.databaseURL(id: grant.archive)
        let store = try ReedenStore(path: file.path, existingOnly: true)
        try check()
        return store
    }
}

private enum MailboxAction: Sendable {
    case wait
    case readBack(UUID)
    case retry(UUID)
    case send(previous: UUID, predecessor: String?)
    case acknowledge(ExchangePacket, predecessor: String, previous: UUID)
    case receive(BookExchangePreview)
}

private extension ReedenStore {
    func pairedCursor(_ lease: BookCloudLease) throws -> ExchangeCursor {
        guard let cursor = try exchangeCursor(BookCloudLease.account),
              cursor.turn >= 2, cursor.pair == lease.grant.scope,
              cursor.manualEpoch == lease.manualEpoch else { throw BookExchangeError.wrongPair }
        return cursor
    }

    /// No first contact by automation. Compare the full canonical packet, not
    /// just its token, before an echo or an interrupted PUT can be accepted.
    func plan(_ lease: BookCloudLease, incoming: Data?) throws -> MailboxAction {
        try lease.check()
        let account = BookCloudLease.account
        let origin: ExchangeCursor? = try withExchange(account) {
            let active = try pairedCursor(lease)
            // A manual save may already have written a file. Wait for the user
            // to verify or discard the interrupted save before reserving a turn.
            return try stagedExchange(account) == nil ? active : nil
        }
        guard let origin else { return .wait }
        guard let incoming else {
            if !origin.sent { return .send(previous: origin.token, predecessor: nil) }
            guard let outbox = origin.outbox else { return .wait }
            guard outbox.predecessor == nil, !outbox.readBack else { throw BookExchangeError.stale }
            return .retry(origin.token)
        }
        let packet = try BookExchangeFile.unpack(incoming)
        guard packet.pair == origin.pair else { throw BookExchangeError.wrongPair }
        let stamp = try BookExchangeFile.fingerprint(incoming)
        if packet.token == origin.token {
            guard origin.packetStamp == stamp else { throw BookExchangeError.stale }
            if !origin.sent {
                // A previous receive committed, then the process exited before
                // reserving its reply. Manual conflict resolution also lands here.
                return .send(previous: origin.token, predecessor: stamp)
            }
            // A manual file receipt is not an authorized cloud reservation.
            guard let outbox = origin.outbox else { throw BookExchangeError.stale }
            return !outbox.readBack ? .readBack(origin.token) : .wait
        }
        guard origin.sent else { throw BookExchangeError.unexpectedTurn }
        if packet.token == origin.replyTo, let outbox = origin.outbox {
            guard !outbox.readBack, outbox.predecessor == stamp else { throw BookExchangeError.stale }
            return .retry(origin.token)
        }
        guard packet.turn == origin.turn + 1, packet.replyTo == origin.token else {
            throw BookExchangeError.unexpectedTurn
        }
        guard packet.changes.allSatisfy({ $0.fields != nil }) else { throw BookExchangeError.unresolved }
        if packet.changes.isEmpty {
            return .acknowledge(packet, predecessor: stamp, previous: origin.token)
        }
        let preview = try previewValidatedPacket(packet, data: incoming, account: account, manualReview: false)
        guard preview.conflicts.isEmpty, !preview.pendingLocalDeletion, preview.deleted == 0 else {
            throw BookExchangeError.unresolved
        }
        return .receive(preview)
    }

    /// Only message identity, fingerprints and row keys survive termination.
    /// A deleted or edited row can never be recovered from a plaintext outbox.
    func outgoing(_ lease: BookCloudLease, token: UUID? = nil) throws -> Data {
        try lease.check()
        let current = try withExchange(BookCloudLease.account) { try pairedCursor(lease) }
        guard current.outbox?.consent == lease.grant.nonce else { throw BookExchangeError.cannotResend }
        let draft = try prepareExchangeExport(account: BookCloudLease.account, resend: true)
        guard current.token == draft.id, draft.cursor.pair == lease.grant.scope, let outbox = draft.cursor.outbox,
              !outbox.readBack, draft.deletions == 0, token == nil || draft.id == token,
              try draft.cursor.packetStamp == BookExchangeFile.fingerprint(draft.data)
        else { throw BookExchangeError.cannotResend }
        try validateExchangeExport(draft, account: BookCloudLease.account)
        try lease.check()
        return draft.data
    }

    func reserve(_ lease: BookCloudLease, previous: UUID, predecessor: String?,
                 acknowledging: ExchangePacket? = nil) throws -> Data {
        try lease.check()
        let account = BookCloudLease.account
        let draft = try prepareExchangeExport(account: account, resend: false, acknowledging: acknowledging)
        guard draft.previous == previous, draft.cursor.pair == lease.grant.scope else { throw BookExchangeError.stale }
        guard draft.deletions == 0 else { throw BookExchangeError.unresolved }
        var cursor = draft.cursor
        cursor.packetStamp = try BookExchangeFile.fingerprint(draft.data)
        cursor.manualEpoch = lease.manualEpoch
        cursor.outbox = .init(predecessor: predecessor, consent: lease.grant.nonce)
        try withExchange(account, writing: true, cloud: lease) {
            guard try stagedExchange(account) == nil, try pairedCursor(lease).token == previous else { throw BookExchangeError.stale }
            try requireCurrentDraft(draft, account: account)
            try saveExchange(cursor, account: account)
            if acknowledging != nil { try exchangeEvent("EXCHANGE_APPLIED", account: account) }
            try exchangeEvent("CLOUD_RESERVED", account: account)
        }
        return draft.data
    }

    func apply(_ action: MailboxAction, lease: BookCloudLease) throws -> Data? {
        try lease.check()
        let account = BookCloudLease.account
        switch action {
        case .wait:
            return nil
        case .readBack(let token):
            try withExchange(account, writing: true, cloud: lease) {
                var cursor = try pairedCursor(lease)
                guard cursor.token == token, cursor.outbox != nil else { throw BookExchangeError.stale }
                cursor.outbox?.readBack = true
                try saveExchange(cursor, account: account)
                try exchangeEvent("CLOUD_VERIFIED", account: account)
            }
            return nil
        case .retry(let token):
            return try outgoing(lease, token: token)
        case .send(let previous, let predecessor):
            return try reserve(lease, previous: previous, predecessor: predecessor)
        case .acknowledge(let packet, let predecessor, let previous):
            return try reserve(lease, previous: previous, predecessor: predecessor, acknowledging: packet)
        case .receive(let plan):
            _ = try commitExchange(plan, account: account, location: lease.location,
                                   choices: [:], trustNewPair: false, cloud: lease)
            return try reserve(lease, previous: plan.cursor.token, predecessor: plan.cursor.packetStamp)
        }
    }
}

@MainActor public enum BookCloudWorker {
    public static func binding(location: BookArchiveLocation) async throws -> Data {
        let session = BookArchiveSession.shared(for: location)
        let generation = session.generation, archive = try location.activeID()
        try session.check(window: generation, archive: archive)
        let data = try await BookCloudLease.issue(location: location)
        try session.check(window: generation, archive: archive)
        return data
    }

    public static func validate(location: BookArchiveLocation, binding: Data, outgoing: Data? = nil) async throws -> Bool {
        do {
            let session = BookArchiveSession.shared(for: location)
            let generation = session.generation
            let lease = try await BookCloudLease.load(location: location, binding: binding, authorize: {})
            try session.check(window: generation, archive: lease.grant.archive)
            if let outgoing {
                guard outgoing.count <= BookExchangeFile.maximumBytes else { return false }
                let store = try await lease.connect()
                guard try await store.outgoing(lease) == outgoing else { return false }
            }
            try session.check(window: generation, archive: lease.grant.archive)
            try lease.check()
            return true
        } catch {
            try Task.checkCancellation()
            return false
        }
    }

    public static func step(location: BookArchiveLocation, binding: Data, incoming: Data?,
                            digest: ReadingDigestChannel?, authorize: @escaping @Sendable () throws -> Void) async throws -> Data? {
        try await step(location: location, binding: binding, incoming: incoming, digest: digest,
                       capacity: { try BookCloudStorage.available($0) }, authorize: authorize)
    }

    /// Notify the UI only for a new receipt or a possible content change.
    /// A repeated GET of an already verified packet leaves every view intact.
    public static func step(location: BookArchiveLocation, binding: Data, incoming: Data?,
                            digest: ReadingDigestChannel?, didUpdate: @MainActor @Sendable (Bool) -> Void,
                            authorize: @escaping @Sendable () throws -> Void) async throws -> Data? {
        try await step(location: location, binding: binding, incoming: incoming, digest: digest,
                       didUpdate: didUpdate, capacity: { try BookCloudStorage.available($0) }, authorize: authorize)
    }

    static func step(location: BookArchiveLocation, binding: Data, incoming: Data?,
                     digest: ReadingDigestChannel?, didUpdate: @MainActor @Sendable (Bool) -> Void = { _ in },
                     capacity: @escaping BookCloudStorage.Capacity,
                     authorize: @escaping @Sendable () throws -> Void) async throws -> Data? {
        let session = BookArchiveSession.shared(for: location)
        let generation = session.generation
        let lease = try await BookCloudLease.load(location: location, binding: binding, authorize: authorize)
        let archive = lease.grant.archive
        try session.claimMailbox(window: generation, archive: archive)
        defer { session.releaseMailbox() }
        let store = try await lease.connect()
        let action = try await store.plan(lease, incoming: incoming)
        try session.check(window: generation, archive: archive)
        try lease.check()
        var affected = false
        if case .receive(let preview) = action, !preview.differences.isEmpty {
            try await store.checkCloudStorage(incoming: incoming?.count ?? 0,
                                              preview: preview,
                                              available: capacity)
            try session.check(window: generation, archive: archive)
            try lease.check()
            affected = true
            _ = try session.beginDigestChange(window: generation, archive: archive)
            try digest?.suspend()
        }
        defer {
            // A receive may have committed even if sending the reply failed.
            // Invalidate any refresh that raced it. Active windows reload on
            // notification; dormant windows wait until the next foreground.
            if affected, (try? session.beginDigestChange(window: generation, archive: archive)) != nil {
                try? digest?.suspend()
            }
            switch action {
            case .wait, .retry: break
            case .receive, .readBack, .acknowledge, .send: didUpdate(affected)
            }
        }
        let data = try await store.apply(action, lease: lease)
        try session.check(window: generation, archive: archive)
        try lease.check()
        return data
    }
}
