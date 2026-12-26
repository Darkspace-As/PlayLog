#if os(iOS) || os(Linux)
import XCTest
@testable import FilmLogCore
@testable import FilmLogUI

@MainActor private final class MemoryVault: SimklVault {
    let slot = UUID().uuidString
    var data: Data?
    var rejectWrite = false
    func read() throws -> Data? { data }
    func save(_ input: Data, new: Bool) throws {
        guard !rejectWrite else { throw FilmError.storage("synthetic keychain write failure") }
        guard new == (data == nil) else { throw FilmError.conflict }
        data = input
    }
    func remove() throws { data = nil }
}

@MainActor private final class ScratchArchive: SimklArchive {
    let profile = UUID()
    var busy = false
    let store: FilmStore
    let file: URL
    init(_ file: URL) throws { self.file = file; store = try FilmStore(url: file) }
    func checkSimkl(_ cursor: SimklCursor, account: Int64) async throws {
        try await store.checkSimklCursor(cursor, account: account, profile: profile)
    }
    func previewSimkl(_ batch: SimklBatch) async throws -> SimklPreview {
        try await store.previewSimkl(batch, profile: profile)
    }
    func commitSimkl(_ preview: SimklPreview, account: Int64, changes: Set<UUID>, skip: Bool) async throws -> SimklCursor {
        try await store.commitSimkl(preview, profile: profile, account: account, selectedChanges: changes, allowSkipping: skip)
    }
}

final class SimklConnectionTests: XCTestCase {
    @MainActor private func archive() throws -> ScratchArchive {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: file) }
        return try ScratchArchive(file)
    }

    // Every network operation is replaced. The real controller, mapping,
    // serialization and SQLite transactions still run.
    private func service() -> SimklService {
        var api = SimklService()
        api.begin = { client in
            let payload = Data(#"{"device_code":"fixture","user_code":"TEST-0001","verification_uri":"https://simkl.com/pin","expires_in":900,"interval":5}"#.utf8)
            return try SimklOAuth.device(payload, clientID: client, now: Date())
        }
        api.authorize = { _, allowed in
            guard await allowed() else { throw CancellationError() }
            let payload = Data(#"{"access_token":"fixture-a","refresh_token":"fixture-b","scope":"media:read","token_type":"Bearer","expires_in":604800}"#.utf8)
            return try SimklOAuth.token(payload, clientID: "synthetic", now: Date())
        }
        api.identify = { _ in 1 }
        api.refresh = { grant in grant }
        api.revoke = { _ in }
        api.verify = { _,_,_ in }
        api.fetch = { _,account,profile,cursor,allowed in
            try await SimklSync.read(account: account, profile: profile, cursor: cursor) { endpoint, _ in
                guard await allowed() else { throw CancellationError() }
                if endpoint == .activity {
                    return Data(#"{"all":"2026-01-01T00:00:00Z","movies":{"completed":"2026-01-01T00:00:00Z"},"anime":{},"tv_shows":{}}"#.utf8)
                }
                return Data(#"{"movies":[{"status":"completed","movie":{"title":"Synthetic","ids":{"simkl":1,"tmdb":"7"}}}]}"#.utf8)
            }
        }
        return api
    }

    @MainActor func testPauseInitialReviewResumeAndRevocationAcrossWindows() async throws {
        let vault = MemoryVault(), model = try archive()
        var api = service()
        var calls = 0, revoked = 0
        let fetch = api.fetch
        api.fetch = { grant, account, profile, cursor, allowed in
            calls += 1
            return try await fetch(grant, account, profile, cursor, allowed)
        }
        api.revoke = { _ in revoked += 1 }
        let first = SimklConnection(vault: vault, service: api)
        await first.connect(clientID: "synthetic")
        XCTAssertNil(vault.data)
        first.available = true
        await first.connect(clientID: "synthetic")
        XCTAssertTrue(first.connected)
        first.setAutomatic(true)
        await first.foreground(model)
        XCTAssertFalse(first.automatic)
        XCTAssertEqual(calls, 0, "no unsolicited full-library pulls")
        await first.read(model, restart: false)
        XCTAssertEqual(first.pending?.additions.count, 1)
        let untouched = try await model.store.library(profile: model.profile)
        XCTAssertTrue(untouched.isEmpty)
        first.available = false
        await first.apply(model, changes: [], skip: false)
        XCTAssertFalse(first.hasCursor)
        first.available = true
        await first.apply(model, changes: [], skip: false)
        XCTAssertTrue(first.hasCursor)
        first.setAutomatic(true)
        let next = SimklConnection(vault: vault, service: api)
        await next.foreground(model)
        XCTAssertEqual(calls, 1)
        next.available = true
        await next.foreground(model)
        await next.foreground(model)
        let another = SimklConnection(vault: vault, service: api)
        another.available = true
        await another.foreground(model)
        XCTAssertEqual(calls, 2, "cross-window automatic pulls must observe the same cooldown")
        XCTAssertNil(next.pending)
        await next.disconnect(remote: true)
        XCTAssertEqual(revoked, 1)
        XCTAssertNil(vault.data)
        await first.read(model, restart: false)
        XCTAssertEqual(calls, 2)
        let preserved = try await model.store.library(profile: model.profile)
        XCTAssertEqual(preserved.count, 1)
    }

    @MainActor func testDifferentSessionCannotCommitOrDisconnectAfterReauthorization() async throws {
        let vault = MemoryVault(), model = try archive()
        let first = SimklConnection(vault: vault, service: service())
        first.available = true
        await first.connect(clientID: "synthetic")
        await first.read(model, restart: false)
        XCTAssertNotNil(first.pending)
        let next = SimklConnection(vault: vault, service: service())
        next.available = true
        next.load()
        await next.disconnect(remote: false)
        await next.connect(clientID: "synthetic")
        let fresh = try XCTUnwrap(vault.data)
        await first.apply(model, changes: [], skip: false)
        await first.disconnect(remote: false)
        XCTAssertNil(first.pending)
        XCTAssertEqual(vault.data, fresh)
        let unchanged = try await model.store.library(profile: model.profile)
        XCTAssertTrue(unchanged.isEmpty)
    }

    @MainActor func testRevocationFailureSuspendsOtherWindowsAndRelaunchUntilRemoval() async throws {
        let vault = MemoryVault(), model = try archive()
        var api = service()
        api.revoke = { _ in throw SimklFailure.unavailable }
        let client = SimklConnection(vault: vault, service: api)
        client.available = true
        await client.connect(clientID: "synthetic")
        let old = SimklConnection(vault: vault, service: api)
        old.available = true
        old.load()
        await old.read(model, restart: false)
        XCTAssertNotNil(old.pending)
        await client.disconnect(remote: true)
        XCTAssertNotNil(vault.data)
        XCTAssertTrue(client.suspended)
        await old.apply(model, changes: [], skip: false)
        XCTAssertNil(old.pending)
        let untouched = try await model.store.library(profile: model.profile)
        XCTAssertTrue(untouched.isEmpty)
        let next = SimklConnection(vault: vault, service: api)
        next.available = true
        next.load()
        XCTAssertTrue(next.suspended)
        await next.read(model, restart: false)
        XCTAssertNil(next.pending)
        await next.disconnect(remote: false)
        XCTAssertNil(vault.data)
    }

    @MainActor func testCursorSaveFailureDoesNotHideCommit() async throws {
        let vault = MemoryVault(), model = try archive()
        let client = SimklConnection(vault: vault, service: service())
        client.available = true
        await client.connect(clientID: "synthetic")
        await client.read(model, restart: false)
        vault.rejectWrite = true
        await client.apply(model, changes: [], skip: false)
        XCTAssertTrue(client.message?.contains("同步位置未确认") == true)
        XCTAssertFalse(client.hasCursor)
        XCTAssertNil(client.pending)
        let saved = try await model.store.library(profile: model.profile)
        XCTAssertEqual(saved.count, 1)
        await client.disconnect(remote: false)
        XCTAssertNil(vault.data)
    }

    @MainActor func testForbiddenVerificationStopsFutureAutomaticReadsWithoutCommitting() async throws {
        let vault = MemoryVault(), model = try archive()
        var api = service()
        var refreshed = false
        api.verify = { _,_,_ in throw SimklFailure.scope }
        api.refresh = { grant in refreshed = true; return grant }
        let client = SimklConnection(vault: vault, service: api)
        client.available = true
        await client.connect(clientID: "synthetic")
        await client.read(model, restart: false)
        XCTAssertNotNil(client.pending)
        await client.apply(model, changes: [], skip: false)
        XCTAssertNil(client.pending)
        XCTAssertTrue(client.suspended)
        XCTAssertFalse(refreshed)
        let local = try await model.store.library(profile: model.profile)
        XCTAssertTrue(local.isEmpty)
        let next = SimklConnection(vault: vault, service: api)
        next.load()
        XCTAssertTrue(next.suspended)
        XCTAssertFalse(next.hasCursor)
    }

    @MainActor func testBrowserGrantRollsBackOnPauseOrKeychainFailure() async throws {
        let grant = try SimklOAuth.token(Data(#"{"access_token":"fixture-web","refresh_token":"fixture-refresh","scope":"media:read","token_type":"Bearer","expires_in":604800}"#.utf8), clientID: "fixture", now: Date())
        let vault = MemoryVault()
        var api = service()
        var revoked = 0
        api.begin = { _ in XCTFail("never downgrade to device login"); throw FilmError.invalid }
        api.revoke = { _ in revoked += 1 }
        let connection = SimklConnection(vault: vault, service: api)
        await connection.connectBrowser { XCTFail("must not open when paused"); return grant }
        connection.available = true
        await connection.connectBrowser { connection.available = false; return grant }
        XCTAssertNil(vault.data)
        XCTAssertFalse(connection.connected)
        XCTAssertEqual(revoked, 1)
        connection.available = true
        vault.rejectWrite = true
        await connection.connectBrowser { grant }
        XCTAssertNil(vault.data)
        XCTAssertFalse(connection.connected)
        XCTAssertEqual(revoked, 2)
        vault.rejectWrite = false
        await connection.connectBrowser { grant }
        XCTAssertTrue(connection.connected)
        XCTAssertFalse(connection.automatic)
        XCTAssertFalse(connection.hasCursor)
        await connection.connectBrowser { XCTFail("must not replace an active grant"); return grant }
        await connection.disconnect(remote: true)
        XCTAssertNil(vault.data)
        XCTAssertEqual(revoked, 3)
    }

    @MainActor func testRenewalCannotChangeAccountOrReenterFromAnotherWindow() async throws {
        let vault = MemoryVault(), model = try archive()
        let other = SimklConnection(vault: vault, service: service())
        var api = service()
        var attempts = 0, identities = 0
        api.identify = { _ in
            identities += 1
            return identities <= 2 ? 1 : 2
        }
        api.fetch = { _,_,_,_,_ in
            attempts += 1
            await other.disconnect(remote: false)
            throw SyncReadError.unauthorized
        }
        let client = SimklConnection(vault: vault, service: api)
        client.available = true
        await client.connect(clientID: "synthetic")
        let original = try XCTUnwrap(vault.data)
        other.load()
        await client.read(model, restart: false)
        XCTAssertEqual(attempts, 1)
        XCTAssertEqual(identities, 3, "binding, read, then renewed grant")
        XCTAssertNil(client.pending)
        XCTAssertNotEqual(original, vault.data)
        XCTAssertTrue(client.suspended)
        XCTAssertFalse(client.automatic)
        other.load()
        XCTAssertTrue(other.suspended)
        XCTAssertTrue(other.message?.contains("另一个窗口") == true)
    }
}

extension SimklConnectionTests {
    private func deltaService(count: Int = 1) -> SimklService {
        var api = service()
        let first = api.fetch
        api.fetch = { grant, account, profile, cursor, permitted in
            guard let cursor else { return try await first(grant, account, profile, nil, permitted) }
            return try await SimklSync.read(account: account, profile: profile, cursor: cursor) { endpoint, since in
                guard await permitted() else { throw CancellationError() }
                if endpoint == .activity {
                    return Data(#"{"all":"2026-01-03T00:00:00Z","movies":{"completed":"2026-01-03T00:00:00Z"},"anime":{},"tv_shows":{}}"#.utf8)
                }
                XCTAssertEqual(since, "2026-01-01T00:00:00Z")
                let entries = (1...count).map { index in
                    """
                    {"status":"completed","movie":{"title":"Offline \(index)","ids":{"simkl":\(index+50),"tmdb":"\(index+50)"}}}
                    """
                }
                return Data("{\"movies\":[\(entries.joined(separator: ","))]}".utf8)
            }
        }
        return api
    }

    @MainActor private func authorized() async throws -> (MemoryVault, ScratchArchive, SimklConnection) {
        let vault = MemoryVault(), model = try archive()
        let connection = SimklConnection(vault: vault, service: service())
        connection.available = true
        await connection.connect(clientID: "synthetic")
        connection.setBackground(true)
        XCTAssertFalse(connection.backgroundAuthorized, "must confirm a first read")
        await connection.read(model, restart: false)
        await connection.apply(model, changes: [], skip: false)
        XCTAssertTrue(connection.canEnableBackground)
        XCTAssertFalse(connection.backgroundAuthorized)
        connection.setBackground(true)
        XCTAssertTrue(connection.backgroundAuthorized)
        XCTAssertFalse(connection.automatic, "independent foreground preference")
        return (vault, model, connection)
    }

    @MainActor private func background(_ client: SimklConnection, _ model: ScratchArchive,
                                       allowed: Bool = true) async -> FilmLogBackgroundRefresh.Outcome {
        await client.runBackground(profile: model.profile, check: { cursor, account in
            try await cursor.checkArchive(model.file, account: account, profile: model.profile)
        }, permitted: { allowed })
    }

    @MainActor func testBackgroundOnlyStagesNormalizedDeltaAndResumesAfterRestart() async throws {
        let (vault, model, _) = try await authorized()
        let offline = SimklConnection(vault: vault, service: deltaService())
        let before = try Data(contentsOf: model.file)
        let result = await background(offline, model)
        XCTAssertEqual(result, .updated)
        XCTAssertEqual(try Data(contentsOf: model.file), before)
        XCTAssertEqual(offline.reviewCount, 1)
        XCTAssertNil(offline.pending)
        let again = await background(offline, model)
        XCTAssertEqual(again, .skipped)
        var api = service()
        api.fetch = { _,_,_,_,_ in XCTFail("resume must not fetch"); throw FilmError.invalid }
        let restored = SimklConnection(vault: vault, service: api)
        restored.available = true
        await restored.foreground(model)
        XCTAssertEqual(restored.pending?.additions.first?.item.title, "Offline 1")
        XCTAssertEqual(try Data(contentsOf: model.file), before)
        await restored.apply(model, changes: [], skip: false)
        XCTAssertNil(restored.reviewCount)
        let works = try await model.store.library(profile: model.profile)
        let history = try await model.store.events(profile: model.profile)
        XCTAssertEqual(works.count, 2)
        XCTAssertTrue(history.isEmpty)
        let reopened = SimklConnection(vault: vault, service: deltaService())
        reopened.load()
        XCTAssertNil(reopened.reviewCount)
        XCTAssertTrue(reopened.backgroundAuthorized)
    }

    @MainActor func testLargeBackgroundDeltaRequiresReReadAndCannotApplySubset() async throws {
        let (vault, model, _) = try await authorized()
        let client = SimklConnection(vault: vault, service: deltaService(count: 17))
        let result = await background(client, model)
        XCTAssertEqual(result, .updated)
        let next = SimklConnection(vault: vault, service: deltaService(count: 17))
        next.available = true
        await next.foreground(model)
        XCTAssertEqual(next.reviewCount, 17)
        XCTAssertNil(next.pending)
        XCTAssertLessThan(try XCTUnwrap(vault.data).count, 3_900)
        await next.read(model, restart: false)
        XCTAssertEqual(next.pending?.additions.count, 17)
        next.clearReview()
        XCTAssertNil(next.reviewCount)
        XCTAssertNil(next.pending)
        let saved = try await model.store.library(profile: model.profile)
        XCTAssertEqual(saved.count, 1)
    }

    @MainActor func testMissingOrCopiedArchiveAndLockedGateCannotReadNetwork() async throws {
        let (vault, model, _) = try await authorized()
        var api = service()
        api.fetch = { _,_,_,_,_ in XCTFail("network must be blocked"); throw FilmError.invalid }
        let client = SimklConnection(vault: vault, service: api)
        let locked = await background(client, model, allowed: false)
        XCTAssertEqual(locked, .unavailable)
        let copy = model.file.appendingPathExtension("copy")
        defer { try? FileManager.default.removeItem(at: copy) }
        let missing = await client.runBackground(profile: model.profile, check: { cursor, account in
            try await cursor.checkArchive(copy, account: account, profile: model.profile)
        }, permitted: { true })
        XCTAssertEqual(missing, .unavailable)
        XCTAssertFalse(client.backgroundAuthorized, "an absent archive must not retain automatic permission")
        XCTAssertFalse(FileManager.default.fileExists(atPath: copy.path))
        client.setBackground(true)
        XCTAssertFalse(client.backgroundAuthorized)
        let resumed = SimklConnection(vault: vault, service: service())
        resumed.available = true
        resumed.load()
        XCTAssertTrue(resumed.needsRestart)
        XCTAssertFalse(resumed.canEnableBackground)
        await resumed.read(model, restart: true)
        await resumed.apply(model, changes: [], skip: false)
        XCTAssertFalse(resumed.needsRestart)
        XCTAssertFalse(resumed.backgroundAuthorized, "reconfirmation does not opt back in")
        let (otherVault, otherModel, _) = try await authorized()
        let other = SimklConnection(vault: otherVault, service: api)
        try await otherModel.store.backup(to: copy)
        let replaced = await other.runBackground(profile: otherModel.profile, check: { cursor, account in
            try await cursor.checkArchive(copy, account: account, profile: otherModel.profile)
        }, permitted: { true })
        XCTAssertEqual(replaced, .unavailable)
        XCTAssertFalse(other.backgroundAuthorized)
        XCTAssertNil(other.reviewCount)
    }

    @MainActor func testStopDuringReadBlocksLateResultAndAnotherWindowCannotCommit() async throws {
        let (vault, model, foreground) = try await authorized()
        var api = deltaService()
        let original = api.fetch
        api.fetch = { grant, account, profile, cursor, permitted in
            let delta = try await original(grant, account, profile, cursor, permitted)
            foreground.setBackground(false)
            return delta
        }
        let worker = SimklConnection(vault: vault, service: api)
        let stopped = await background(worker, model)
        XCTAssertEqual(stopped, .cancelled)
        XCTAssertFalse(worker.backgroundAuthorized)
        let before = try await model.store.library(profile: model.profile)
        XCTAssertEqual(before.count, 1)
        let next = await background(worker, model)
        XCTAssertEqual(next, .skipped)
        worker.load()
        XCTAssertNil(worker.reviewCount)
    }

    @MainActor func testStagedReviewIsInvalidAfterAnotherWindowClearsIt() async throws {
        let (vault, model, foreground) = try await authorized()
        let worker = SimklConnection(vault: vault, service: deltaService())
        let result = await background(worker, model)
        XCTAssertEqual(result, .updated)
        await foreground.foreground(model)
        XCTAssertNotNil(foreground.pending)
        worker.load()
        worker.clearReview()
        await foreground.apply(model, changes: [], skip: false)
        XCTAssertNil(foreground.pending)
        let library = try await model.store.library(profile: model.profile)
        XCTAssertEqual(library.count, 1)
    }

    @MainActor func testRevokedAndExpiredBackgroundWorkNeverStageOrAdvance() async throws {
        for revoke in [true, false] {
            let (vault, model, _) = try await authorized()
            var api = service()
            api.fetch = { _,_,_,_,_ in
                if revoke { throw SimklFailure.scope }
                throw CancellationError()
            }
            let worker = SimklConnection(vault: vault, service: api)
            let result = await background(worker, model)
            XCTAssertEqual(result, revoke ? .unavailable : .cancelled)
            worker.load()
            XCTAssertEqual(worker.backgroundAuthorized, !revoke)
            XCTAssertEqual(worker.suspended, revoke)
            XCTAssertNil(worker.reviewCount)
            let works = try await model.store.library(profile: model.profile)
            XCTAssertEqual(works.count, 1)
        }
    }
}

extension SimklConnectionTests {
    @MainActor func testRebaseUsesCurrentLocalRowsAndRequiresNewConsent() async throws {
        let (vault, model, foreground) = try await authorized()
        let worker = SimklConnection(vault: vault, service: deltaService())
        let result = await background(worker, model)
        XCTAssertEqual(result, .updated)
        await foreground.foreground(model)
        let stale = try XCTUnwrap(foreground.pending)
        let addition = try XCTUnwrap(stale.additions.first)
        let local = try await model.store.save(item: addition.item, status: .planned, profile: model.profile)
        await foreground.apply(model, changes: [], skip: false, expected: stale.id)
        let revised = try XCTUnwrap(foreground.pending)
        XCTAssertNotEqual(stale.id, revised.id)
        XCTAssertTrue(revised.additions.isEmpty)
        XCTAssertEqual(revised.originalStatuses[local.id], .planned)
        XCTAssertEqual(revised.changes.first?.status, .completed)
        await foreground.apply(model, changes: [local.id], skip: false, expected: stale.id)
        let before = try await model.store.library(profile: model.profile)
        XCTAssertEqual(before.first(where: { $0.id == local.id })?.status, .planned)
        await foreground.apply(model, changes: [local.id], skip: false, expected: revised.id)
        let updated = try await model.store.library(profile: model.profile)
        XCTAssertEqual(updated.first(where: { $0.id == local.id })?.status, .completed)
        XCTAssertNil(foreground.reviewCount)
    }

    @MainActor func testStaleRemoteReviewIsClearedWithoutAdvancingPosition() async throws {
        let (vault, model, _) = try await authorized()
        var api = deltaService()
        api.verify = { _,_,_ in throw FilmError.conflict }
        let worker = SimklConnection(vault: vault, service: api)
        let result = await background(worker, model)
        XCTAssertEqual(result, .updated)
        worker.available = true
        await worker.foreground(model)
        await worker.apply(model, changes: [], skip: false)
        XCTAssertNil(worker.pending)
        let next = SimklConnection(vault: vault, service: api)
        next.available = true
        await next.foreground(model)
        XCTAssertNil(next.reviewCount)
        XCTAssertNil(next.pending)
        // The synthetic service verifies date_from remained at the first confirmation.
        await next.read(model, restart: false)
        XCTAssertEqual(next.pending?.additions.count, 1)
        let library = try await model.store.library(profile: model.profile)
        XCTAssertEqual(library.count, 1)
    }
}

extension SimklConnectionTests {
    @MainActor func testExpiredWakeAndFailedStageWriteNeverAdvanceConfirmedCursor() async throws {
        for expiry in [true, false] {
            let (vault, model, _) = try await authorized()
            var api = deltaService()
            let original = api.fetch
            api.fetch = { grant, account, profile, cursor, permitted in
                let delta = try await original(grant, account, profile, cursor, permitted)
                if expiry { withUnsafeCurrentTask { $0?.cancel() } }
                else { vault.rejectWrite = true }
                return delta
            }
            let client = SimklConnection(vault: vault, service: api)
            let operation = Task { await self.background(client, model) }
            let result = await operation.value
            XCTAssertEqual(result, expiry ? .cancelled : .failed)
            vault.rejectWrite = false
            let resumed = SimklConnection(vault: vault, service: deltaService())
            resumed.available = true
            resumed.load()
            XCTAssertNil(resumed.reviewCount)
            XCTAssertTrue(resumed.backgroundAuthorized)
            await resumed.read(model, restart: false)
            XCTAssertEqual(resumed.pending?.additions.count, 1)
        }
    }

    @MainActor func testSecondArchiveCheckPreventsStagingAfterReplacement() async throws {
        let (vault, model, _) = try await authorized()
        let client = SimklConnection(vault: vault, service: deltaService())
        var checks = 0
        let outcome = await client.runBackground(profile: model.profile, check: { _,_ in
            checks += 1
            if checks == 2 { throw FilmError.conflict }
        }, permitted: { true })
        XCTAssertEqual(checks, 2)
        XCTAssertEqual(outcome, .unavailable)
        let next = SimklConnection(vault: vault, service: service())
        next.load()
        XCTAssertFalse(next.backgroundAuthorized)
        XCTAssertTrue(next.needsRestart)
        XCTAssertNil(next.reviewCount)
    }

    @MainActor func testDisablingBackgroundPurgesReviewWithoutDeletingGrantOrLocalLibrary() async throws {
        let (vault, model, foreground) = try await authorized()
        let worker = SimklConnection(vault: vault, service: deltaService())
        let result = await background(worker, model)
        XCTAssertEqual(result, .updated)
        await foreground.foreground(model)
        XCTAssertNotNil(foreground.pending)
        foreground.setBackground(false)
        XCTAssertNil(foreground.pending)
        let next = SimklConnection(vault: vault, service: service())
        next.load()
        XCTAssertNil(next.reviewCount)
        XCTAssertTrue(next.connected)
        XCTAssertTrue(next.hasCursor)
        XCTAssertFalse(next.backgroundAuthorized)
        let works = try await model.store.library(profile: model.profile)
        XCTAssertEqual(works.count, 1)
    }
}
extension SimklConnectionTests {
    @MainActor func testForegroundWithdrawalAcrossWindowsBlocksLatePageAndPreview() async throws {
        let (vault, model, owner) = try await authorized()
        owner.setAutomatic(true)
        var api = deltaService()
        let fetch = api.fetch
        var calls = 0
        api.fetch = { grant, account, profile, cursor, permitted in
            calls += 1
            let result = try await fetch(grant, account, profile, cursor, permitted)
            owner.setAutomatic(false)
            let allowed = await permitted()
            XCTAssertFalse(allowed)
            return result
        }
        let worker = SimklConnection(vault: vault, service: api)
        worker.available = true
        await worker.foreground(model)
        XCTAssertFalse(worker.checkingAutomatically)
        XCTAssertFalse(worker.automatic)
        XCTAssertNil(worker.pending)
        XCTAssertTrue(worker.backgroundAuthorized)
        let next = SimklConnection(vault: vault, service: api)
        next.available = true
        await next.foreground(model)
        XCTAssertFalse(next.automatic)
        XCTAssertEqual(calls, 1)
        let library = try await model.store.library(profile: model.profile)
        XCTAssertEqual(library.count, 1)
    }

    @MainActor func testCancelledAutomaticReadDoesNotRenewAfterLateUnauthorized() async throws {
        let (vault, model, owner) = try await authorized()
        owner.setAutomatic(true)
        var api = deltaService()
        var refresh = 0
        api.fetch = { _,_,_,_,_ in
            owner.setAutomatic(false)
            throw SyncReadError.unauthorized
        }
        api.refresh = { value in refresh += 1; return value }
        let worker = SimklConnection(vault: vault, service: api)
        worker.available = true
        await worker.foreground(model)
        XCTAssertEqual(refresh, 0)
        owner.load()
        XCTAssertTrue(owner.connected && owner.backgroundAuthorized)
        XCTAssertFalse(owner.automatic || owner.suspended)
    }

    @MainActor func testReplacementGrantDuringRenewalCannotBeOverwrittenOrUsed() async throws {
        let (vault, model, owner) = try await authorized()
        owner.setAutomatic(true)
        var api = deltaService()
        var identities = 0
        var calls = 0
        api.fetch = { _,_,_,_,_ in calls += 1; throw SyncReadError.unauthorized }
        api.refresh = { value in
            let original = try XCTUnwrap(vault.data)
            let changed = String(decoding: original, as: UTF8.self)
                .replacingOccurrences(of: "fixture-a", with: "fixture-replacement")
            XCTAssertNotEqual(original, Data(changed.utf8))
            vault.data = Data(changed.utf8)
            return value
        }
        api.identify = { _ in identities += 1; return 1 }
        let worker = SimklConnection(vault: vault, service: api)
        worker.available = true
        await worker.foreground(model)
        XCTAssertEqual(identities, 1, "only the initial read, never the replaced grant")
        XCTAssertEqual(calls, 1)
        XCTAssertTrue(String(decoding: try XCTUnwrap(vault.data), as: UTF8.self).contains("fixture-replacement"))
        XCTAssertNil(worker.pending)
    }

    @MainActor func testLateScopeFailureAfterForegroundStopDoesNotSuspendBackground() async throws {
        let (vault, model, owner) = try await authorized()
        owner.setAutomatic(true)
        var api = deltaService()
        api.fetch = { _,_,_,_,_ in
            owner.setAutomatic(false)
            throw SimklFailure.scope
        }
        let worker = SimklConnection(vault: vault, service: api)
        worker.available = true
        await worker.foreground(model)
        owner.load()
        XCTAssertFalse(owner.automatic || owner.suspended)
        XCTAssertTrue(owner.backgroundAuthorized)
    }

    @MainActor func testBackgroundStopsBeforeNextPageWhenSlotChanges() async throws {
        let (vault, model, _) = try await authorized()
        var api = deltaService()
        let original = api.fetch
        api.fetch = { grant, account, profile, cursor, permitted in
            let delta = try await original(grant, account, profile, cursor, permitted)
            vault.data = nil
            let allowed = await permitted()
            XCTAssertFalse(allowed)
            return delta
        }
        let worker = SimklConnection(vault: vault, service: api)
        let result = await background(worker, model)
        XCTAssertEqual(result, .cancelled)
        XCTAssertNil(vault.data)
        XCTAssertNil(worker.pending)
        XCTAssertFalse(worker.backgroundAuthorized)
    }
}

extension SimklConnectionTests {
    @MainActor func testForegroundIntervalSurvivesRelaunchAndStaleWindowsCannotReplaceIt() async throws {
        let (vault, model, owner) = try await authorized()
        owner.setAutomatic(true)
        let other = SimklConnection(vault: vault, service: service())
        other.load()
        owner.setForegroundInterval(.sixHours)
        other.setForegroundInterval(.day)
        XCTAssertEqual(other.foregroundInterval, .sixHours)
        var time = Date()
        let start = time
        var count = 0
        var api = service()
        api.fetch = { _,_,_,_,_ in count += 1; return .unchanged }
        func window() -> SimklConnection {
            let client = SimklConnection(vault: vault, service: api, now: { time })
            client.available = true
            return client
        }
        await window().foreground(model)
        time = start.addingTimeInterval(21_599)
        await window().foreground(model)
        XCTAssertEqual(count, 1)
        time = start.addingTimeInterval(21_600)
        await window().foreground(model)
        XCTAssertEqual(count, 2)
        time = time.addingTimeInterval(900)
        let outcome = await background(window(), model)
        XCTAssertEqual(outcome, .unchanged, "the separate background gate retains its own interval")
        XCTAssertEqual(count, 3)
        time = start.addingTimeInterval(-60)
        await window().foreground(model)
        XCTAssertEqual(count, 4, "a clock correction cannot lock out future checks indefinitely")
    }

    @MainActor func testAutomaticRateLimitIsSharedAcrossReadersCappedAndClearedOnSuccess() async throws {
        let (vault, model, owner) = try await authorized()
        owner.setAutomatic(true)
        var api = service()
        var time = Date()
        var count = 0
        api.fetch = { _,_,_,_,_ in
            count += 1
            switch count {
            case 1: throw SyncReadError.rateLimited
            case 2: throw URLError(.timedOut)
            case 3: throw SimklFailure.rateLimited
            case 4, 5: throw SyncReadError.response(503)
            default: return .unchanged
            }
        }
        func reader() -> SimklConnection {
            let c = SimklConnection(vault: vault, service: api, now: { time })
            c.available = true
            c.load()
            return c
        }
        let original = try Data(contentsOf: model.file)
        for (index, seconds) in [1800,3600,7200,14400,14400].enumerated() {
            if index.isMultiple(of: 2) { await reader().foreground(model) }
            else {
                let result = await background(reader(), model)
                XCTAssertEqual(result, .failed)
            }
            let next = reader()
            XCTAssertTrue(next.retrying)
            XCTAssertEqual(next.earliestForeground, time.addingTimeInterval(Double(seconds)))
            time = time.addingTimeInterval(Double(seconds - 1))
            let early = await background(reader(), model)
            XCTAssertEqual(early, .skipped)
            await reader().foreground(model)
            XCTAssertEqual(count, index + 1)
            time = time.addingTimeInterval(1)
        }
        let success = await background(reader(), model)
        XCTAssertEqual(success, .unchanged)
        let resumed = reader()
        XCTAssertFalse(resumed.retrying)
        XCTAssertEqual(resumed.earliestForeground, time.addingTimeInterval(900))
        XCTAssertEqual(count, 6)
        XCTAssertEqual(try Data(contentsOf: model.file), original)
    }

    @MainActor func testAutomaticRateLimitDoesNotPreventExplicitPreviewOrCarryAcrossDisconnect() async throws {
        let (vault, model, owner) = try await authorized()
        owner.setAutomatic(true)
        var api = service()
        api.fetch = { _,_,_,_,_ in throw SimklFailure.unavailable }
        let check = await background(SimklConnection(vault: vault, service: api), model)
        XCTAssertEqual(check, .failed)
        let manual = SimklConnection(vault: vault, service: deltaService())
        manual.available = true
        manual.load()
        XCTAssertTrue(manual.retrying)
        await manual.read(model, restart: false)
        XCTAssertNotNil(manual.pending)
        XCTAssertFalse(manual.retrying)
        await owner.disconnect(remote: false)
        manual.load()
        XCTAssertFalse(manual.connected)
        XCTAssertNil(manual.lastAutomaticAttempt)
        XCTAssertNil(manual.pending)
    }

    @MainActor func testDisconnectDuringForegroundCancelsBothAutomaticGatesAndLateFailure() async throws {
        let (vault, model, owner) = try await authorized()
        owner.setAutomatic(true)
        let original = try Data(contentsOf: model.file)
        var entered = false
        var api = service()
        api.fetch = { _,_,_,_,permission in
            entered = true
            while await permission() { await Task.yield() }
            throw SyncReadError.rateLimited
        }
        let worker = SimklConnection(vault: vault, service: api)
        worker.available = true
        let operation = Task { await worker.foreground(model) }
        for _ in 0..<1000 where !entered { await Task.yield() }
        XCTAssertTrue(entered)
        await owner.disconnect(remote: false)
        operation.cancel()
        await operation.value
        XCTAssertNil(vault.data)
        XCTAssertFalse(worker.backgroundAuthorized)
        XCTAssertNil(worker.pending)
        XCTAssertEqual(try Data(contentsOf: model.file), original)
    }
}

extension SimklConnectionTests {
    @MainActor func testStaleDisconnectCannotInterruptReplacementAutomaticReader() async throws {
        let (vault, model, current) = try await authorized()
        let previous = SimklConnection(vault: vault, service: service())
        previous.load()
        await current.disconnect(remote: false)
        await current.connect(clientID: "synthetic")
        await current.read(model, restart: false)
        await current.apply(model, changes: [], skip: false)
        current.setAutomatic(true)
        var api = service()
        var checked = false
        api.fetch = { _,_,_,_,permission in
            await previous.disconnect(remote: false)
            let stillPermitted = await permission()
            XCTAssertTrue(stillPermitted)
            checked = true
            return .unchanged
        }
        let worker = SimklConnection(vault: vault, service: api)
        worker.available = true
        await worker.foreground(model)
        XCTAssertTrue(checked)
        current.load()
        XCTAssertTrue(current.automatic)
        XCTAssertFalse(current.suspended)
    }
}

extension SimklConnectionTests {
    @MainActor func testAutomaticIdentityDriftStopsBeforeAnyLibraryRequest() async throws {
        let (vault, model, owner) = try await authorized()
        owner.setAutomatic(true)
        var api = deltaService()
        var fetches = 0
        api.identify = { _ in 2 }
        api.fetch = { _,_,_,_,_ in fetches += 1; return .unchanged }
        let worker = SimklConnection(vault: vault, service: api)
        let result = await background(worker, model)
        XCTAssertEqual(result, .unavailable)
        owner.load()
        XCTAssertTrue(owner.suspended)
        XCTAssertFalse(owner.automatic)
        XCTAssertEqual(worker.backgroundSchedule, .unauthorized)
        XCTAssertEqual(fetches, 0)
        XCTAssertNil(owner.reviewCount)
    }

    @MainActor func testAccountSwitchBetweenPreviewAndApplyDoesNotVerifyOrCommit() async throws {
        let (vault, model, _) = try await authorized()
        var api = deltaService()
        var account: Int64 = 1, verifies = 0
        api.identify = { _ in account }
        api.verify = { _,_,_ in verifies += 1 }
        let client = SimklConnection(vault: vault, service: api)
        client.available = true
        client.load()
        await client.read(model, restart: false)
        XCTAssertNotNil(client.pending)
        account = 2
        await client.apply(model, changes: [], skip: false)
        XCTAssertEqual(verifies, 0)
        XCTAssertTrue(client.suspended)
        XCTAssertNil(client.pending)
        XCTAssertTrue(client.hasCursor)
    }

    @MainActor func testIdentity401RenewsOnceThenUsesCheckedGrant() async throws {
        let (vault, model, _) = try await authorized()
        var api = deltaService()
        var identities = 0, renewals = 0
        api.identify = { _ in
            identities += 1
            if identities == 1 { throw SyncReadError.unauthorized }
            return 1
        }
        api.refresh = { grant in renewals += 1; return grant }
        let worker = SimklConnection(vault: vault, service: api)
        let result = await background(worker, model)
        XCTAssertEqual(result, .updated)
        XCTAssertEqual(identities, 2)
        XCTAssertEqual(renewals, 1)
        XCTAssertEqual(worker.backgroundSchedule, .waitingForReview)
    }

    @MainActor func testIdentityReplyAfterWithdrawalCannotStartCollection() async throws {
        let (vault, model, owner) = try await authorized()
        var api = deltaService()
        var calls = 0
        api.identify = { _ in owner.setBackground(false); return 1 }
        api.fetch = { _,_,_,_,_ in calls += 1; return .unchanged }
        let worker = SimklConnection(vault: vault, service: api)
        let result = await background(worker, model)
        XCTAssertEqual(result, .cancelled)
        XCTAssertEqual(calls, 0)
        XCTAssertFalse(worker.backgroundAuthorized)
        XCTAssertNil(worker.reviewCount)
    }

    @MainActor func testSchedulingHintHonorsBackoffAndReviewAcrossRestart() async throws {
        let (vault, model, _) = try await authorized()
        var time = Date()
        var api = deltaService()
        var attempts = 0
        api.identify = { _ in
            attempts += 1
            if attempts < 3 { throw SyncReadError.rateLimited }
            return 1
        }
        func fresh() -> SimklConnection { SimklConnection(vault: vault, service: api, now: { time }) }
        let worker = fresh()
        XCTAssertEqual(worker.backgroundSchedule, .ready(notBefore: nil))
        for delay: TimeInterval in [1800, 3600] {
            let result = await background(worker, model)
            XCTAssertEqual(result, .failed)
            let due = time.addingTimeInterval(delay)
            XCTAssertEqual(fresh().backgroundSchedule, .ready(notBefore: due))
            time = due.addingTimeInterval(-1)
            let early = await background(fresh(), model)
            XCTAssertEqual(early, .skipped)
            time = due
        }
        let result = await background(fresh(), model)
        XCTAssertEqual(result, .updated)
        let reader = fresh()
        reader.load()
        XCTAssertEqual(reader.backgroundSchedule, .waitingForReview)
        XCTAssertTrue(reader.backgroundAuthorized)
        reader.clearReview()
        XCTAssertEqual(fresh().backgroundSchedule, .ready(notBefore: time.addingTimeInterval(900)))
        XCTAssertEqual(attempts, 3)
        vault.data = Data([0])
        XCTAssertNil(reader.backgroundSchedule)
    }
}
#endif
