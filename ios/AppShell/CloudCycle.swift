import Foundation

extension CloudLane {
    var purpose: BackupLock.Purpose {
        switch self {
        case .games: .gameRelay
        case .books: .bookExchange
        case .film: .filmExchange
        }
    }
}

/// A cycle can send at most one reply. The module commits a replayable
/// outbox before returning bytes. A failed PUT is never retried against a
/// different version without a fresh GET and a new module decision.
struct CloudCycle: Sendable {
    enum Result: Equatable, Sendable { case waiting, uploaded, recovery(Data) }
    let account: CloudAccount
    let observed: Bool
    let transport: any CloudTransport
    let authorize: @Sendable () throws -> Void
    let validate: @MainActor @Sendable (Data?) async throws -> Bool
    let step: @MainActor @Sendable (Data?) async throws -> Data?
    let markObserved: @MainActor @Sendable () throws -> Void

    var previous: CloudMailbox.Object?
    var retainIdle: (@MainActor @Sendable (CloudMailbox.Object) throws -> Void)?

    private func check(_ outgoing: Data? = nil) async throws {
        try Task.checkCancellation()
        try authorize()
        guard try await validate(outgoing) else { throw CloudFailure.conflict }
        try Task.checkCancellation()
        try authorize()
    }

    func run(recoveryOnly: Bool = false) async throws -> Result {
        let purpose = account.lane.purpose
        guard BackupLock.validPassword(account.passphrase) else { throw CloudFailure.configuration }
        let mailbox = CloudMailbox(account: account, limit: purpose.maximum + 60, transport: transport)
        try await check()
        let remote = try await mailbox.fetch(revalidating: previous, allowReuse: !recoveryOnly && retainIdle != nil)
        try await check()
        let incoming: Data?
        if let remote {
            do { incoming = try BackupLock.open(remote.bytes, password: account.passphrase, for: purpose) }
            catch is CancellationError { throw CancellationError() }
            catch { throw CloudFailure.altered }
            try await check()
            if recoveryOnly { return .recovery(remote.bytes) }
            try await markObserved()
        } else {
            guard !observed, !recoveryOnly else { throw CloudFailure.disappeared }
            incoming = nil
        }
        try authorize()
        let outgoing: Data?
        do { outgoing = try await step(incoming) }
        catch is CancellationError { throw CancellationError() }
        catch let cause as CloudFailure { throw cause }
        catch { throw CloudFailure.conflict }
        try Task.checkCancellation()
        try authorize()
        guard let outgoing else {
            // A 304 still went through authenticated decryption and the full
            // module decision. New local edits can therefore initiate a turn.
            if let remote, remote.reusable { try await retainIdle?(remote) }
            return .waiting
        }
        let sealed = try BackupLock.seal(outgoing, password: account.passphrase, for: purpose)
        try await check(outgoing)
        try await mailbox.put(sealed, replacing: remote)
        try authorize()
        try await markObserved()
        return .uploaded
    }
}
