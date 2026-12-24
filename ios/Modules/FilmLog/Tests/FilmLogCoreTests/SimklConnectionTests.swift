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
        guard !rejectWrite, new == (data == nil) else { throw FilmError.conflict }
        data = input
    }
    func remove() throws { data = nil }
}

@MainActor private final class ScratchArchive: SimklArchive {
    let profile = UUID()
    var busy = false
    let store: FilmStore
    init(_ file: URL) throws { store = try FilmStore(url: file) }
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
            return identities == 1 ? 1 : 2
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
        XCTAssertEqual(identities, 2)
        XCTAssertNil(client.pending)
        XCTAssertNotEqual(original, vault.data)
        XCTAssertTrue(client.suspended)
        XCTAssertFalse(client.automatic)
        other.load()
        XCTAssertTrue(other.suspended)
        XCTAssertTrue(other.message?.contains("另一个窗口") == true)
    }
}
#endif
