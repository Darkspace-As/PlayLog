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

    private enum Attempt {
        case finished(Result)
        case changed(String?)
    }

    func run(recoveryOnly: Bool = false, automatic: Bool = false) async throws -> Result {
        switch try await attempt(recoveryOnly: recoveryOnly, rechecking: false, rejectedTag: nil) {
        case .finished(let result): return result
        case .changed(let tag):
            guard automatic, !recoveryOnly else { throw CloudFailure.stale }
            try Task.checkCancellation()
            try authorize()
            // A failed create also establishes that an object existed.
            // Never recreate it if the fresh GET subsequently returns 404.
            if tag == nil { try await markObserved() }
            let second = try await attempt(recoveryOnly: false, rechecking: true, rejectedTag: tag)
            guard case .finished(let result) = second else { throw CloudFailure.stale }
            return result
        }
    }

    // Return only the rejected tag so the previous plaintext, outbox and
    // upload buffer can be released before downloading another large object.
    private func attempt(recoveryOnly: Bool, rechecking: Bool, rejectedTag: String?) async throws -> Attempt {
        let purpose = account.lane.purpose
        guard BackupLock.validPassword(account.passphrase) else { throw CloudFailure.configuration }
        let mailbox = CloudMailbox(account: account, limit: purpose.maximum + 60, transport: transport)
        try await check()
        let remote = try await mailbox.fetch(revalidating: rechecking ? nil : previous,
                                             allowReuse: !recoveryOnly && !rechecking && retainIdle != nil)
        try await check()
        let incoming: Data?
        if let remote {
            guard remote.tag != rejectedTag else { throw CloudFailure.stale }
            do { incoming = try BackupLock.open(remote.bytes, password: account.passphrase, for: purpose) }
            catch is CancellationError { throw CancellationError() }
            catch { throw CloudFailure.altered }
            try await check()
            if recoveryOnly { return .finished(.recovery(remote.bytes)) }
            try await markObserved()
        } else {
            guard !observed, !recoveryOnly, !rechecking else { throw CloudFailure.disappeared }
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
            return .finished(.waiting)
        }
        let sealed = try BackupLock.seal(outgoing, password: account.passphrase, for: purpose)
        try await check(outgoing)
        guard try await mailbox.putIfCurrent(sealed, replacing: remote) else { return .changed(remote?.tag) }
        try authorize()
        try await markObserved()
        return .finished(.uploaded)
    }
}
