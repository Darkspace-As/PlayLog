import Foundation
import XCTest
@testable import BookLogCore
@testable import BookLogUI

private let local = "reeden.local-import"

private final class Device: @unchecked Sendable {
    let root: URL
    let file: URL
    let location: BookArchiveLocation
    let store: ReedenStore
    let digest: ReadingDigestChannel

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let directory = root.appendingPathComponent("Database", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        file = directory.appendingPathComponent("test.sqlite")
        location = .init(original: file)
        store = try ReedenStore(path: file.path)
        digest = .init(directory: root.appendingPathComponent("Automation", isDirectory: true))
    }
    deinit { try? FileManager.default.removeItem(at: root) }

    func send() async throws -> Data {
        let draft = try await store.prepareExchangeExport(account: local)
        try await store.confirmExchangeExport(draft, account: local)
        return draft.data
    }

    func receive(_ data: Data, choose: BookExchangeChoice = .acceptPeer) async throws {
        let plan = try await store.previewExchange(data, account: local)
        let choices = Dictionary(uniqueKeysWithValues: plan.conflicts.map { ($0.id, choose) })
        _ = try await store.commitExchange(plan, account: local, location: location, choices: choices, trustNewPair: true)
    }

    func bind() async throws -> Data { try await BookLogCloud.binding(databaseURL: file) }
    func step(_ binding: Data, _ input: Data? = nil,
              check: @escaping @Sendable () throws -> Void = {}) async throws -> Data? {
        try await BookLogCloud.step(databaseURL: file, binding: binding, incoming: input, authorize: check)
    }
    func packet(_ binding: Data, _ input: Data? = nil) async throws -> Data {
        let result = try await step(binding, input)
        return try XCTUnwrap(result)
    }
    func status() async throws -> BookExchangeStatus? { try await store.exchangeStatus(account: local) }
    func work(_ title: String) async throws -> LibraryWork { try await store.createWork(account: local, title: title) }
    func count() async throws -> Int { try await store.localWorkCount(account: local) }
    func valid(_ binding: Data, outgoing: Data? = nil) async throws -> Bool {
        if let outgoing {
            return try await BookLogCloud.validateOutgoing(databaseURL: file, binding: binding, data: outgoing)
        }
        return try await BookLogCloud.validate(databaseURL: file, binding: binding)
    }
    func pair(with other: Device) async throws -> (Data, Data) {
        try await other.receive(send())
        try await receive(other.send())
        return try await (bind(), other.bind())
    }
}

private func rejected<T>(_ expected: BookExchangeError? = nil, _ operation: () async throws -> T,
                         file: StaticString = #filePath, line: UInt = #line) async {
    do {
        _ = try await operation()
        XCTFail("Unexpected acceptance", file: file, line: line)
    } catch {
        if let expected { XCTAssertEqual(error as? BookExchangeError, expected, file: file, line: line) }
    }
}

final class BookCloudTests: XCTestCase {
    func testUnpairedAndFirstTurnCannotBindAndNoMissingFileCreated() async throws {
        let a = try Device(), b = try Device()
        let missing = a.root.appendingPathComponent("missing.sqlite")
        await rejected { try await BookLogCloud.binding(databaseURL: missing) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: missing.path))
        await rejected { try await a.bind() }
        try await b.receive(a.send())
        await rejected { try await a.bind() }
        await rejected { try await b.bind() }
        try await a.receive(b.send())
        let binding = try await a.bind()
        let eligible = try await a.valid(binding)
        let cross = try await b.valid(binding)
        let truncated = try await a.valid(Data(binding.dropLast()))
        XCTAssertTrue(eligible)
        XCTAssertFalse(cross)
        XCTAssertFalse(truncated)
    }

    func testMailboxLostPUTReadBackAndBidirectionalChanges() async throws {
        let a = try Device(), b = try Device()
        let (left, right) = try await a.pair(with: b)
        let waiting = try await b.step(right)
        XCTAssertNil(waiting)
        _ = try await a.work("A")
        _ = try await b.work("B")
        let first = try await a.packet(left)
        let retry = try await a.packet(left)
        XCTAssertEqual(first, retry)
        let allowed = try await a.valid(left, outgoing: first)
        XCTAssertTrue(allowed)
        let echo = try await a.step(left, first)
        let echoAgain = try await a.step(left, first)
        XCTAssertNil(echo)
        XCTAssertNil(echoAgain)
        let receipt = try await a.status()
        XCTAssertEqual(receipt?.cloudReadBack, true)
        let recent = try await a.store.diagnostics(account: local)
        XCTAssertEqual(recent.prefix(2).map(\.code), ["CLOUD_VERIFIED", "CLOUD_RESERVED"])
        await rejected(.stale) { try await a.step(left) }
        let reply = try await b.packet(right, first)
        let retriedReply = try await b.packet(right, first)
        XCTAssertEqual(reply, retriedReply)
        XCTAssertEqual(try BookExchangeFile.unpack(reply).changes.count, 1)
        let empty = try await a.packet(left, reply)
        XCTAssertEqual(try BookExchangeFile.unpack(empty).changes.count, 0)
        let next = try await b.packet(right, empty)
        XCTAssertEqual(try BookExchangeFile.unpack(next).turn, 6)
        let countA = try await a.count(), countB = try await b.count()
        XCTAssertEqual(countA, 2)
        XCTAssertEqual(countB, 2)
        XCTAssertEqual(try b.location.choices().count, 2)
        XCTAssertEqual(try a.location.choices().count, 2)
    }

    func testRejectsReplacedEchoPredecessorAndAnotherPair() async throws {
        let a = try Device(), b = try Device(), c = try Device(), d = try Device()
        let (left, right) = try await a.pair(with: b)
        let (foreign, _) = try await c.pair(with: d)
        _ = try await a.work("A")
        let first = try await a.packet(left)
        let packet = try BookExchangeFile.unpack(first)
        let changed = try BookExchangeFile.pack(.init(pair: packet.pair, turn: packet.turn, token: packet.token,
                                                        replyTo: packet.replyTo, changes: []))
        await rejected(.stale) { try await a.step(left, changed) }
        await rejected(.wrongPair) { try await c.step(foreign, first) }
        let response = try await b.packet(right, first)
        await rejected(.stale) { try await b.step(right, changed) }
        await rejected(.stale) { try await b.step(right) }
        _ = try await b.step(right, response)
        await rejected(.stale) { try await b.step(right, first) }
    }

    func testRemovedPrivateNoteCannotBeReconstructedForRetryOrPut() async throws {
        let a = try Device(), b = try Device()
        let (left, _) = try await a.pair(with: b)
        let work = try await a.work("A")
        let note = try await a.store.createPersonalNote(account: local, workID: work.id, kind: .review,
                                                         title: "合成", body: "临时内容")
        let packet = try await a.packet(left)
        try await a.store.deletePersonalNote(account: local, expected: note)
        let allowed = try await a.valid(left, outgoing: packet)
        XCTAssertFalse(allowed)
        await rejected(.cannotResend) { try await a.step(left) }
        let echo = try await a.step(left, packet)
        XCTAssertNil(echo)
        let receipt = try await a.store.receipt(account: local, resource: ExchangeCursor.resource)
        XCTAssertFalse(try XCTUnwrap(receipt).contains("临时内容"))
    }

    func testConcurrentNoteConflictStaysFrozenUntilUserChooses() async throws {
        let a = try Device(), b = try Device()
        let work = try await a.work("A")
        let note = try await a.store.createPersonalNote(account: local, workID: work.id, kind: .review,
                                                         title: "合成", body: "原稿")
        let (left, right) = try await a.pair(with: b)
        for (device, body) in [(a, "左"), (b, "右")] {
            try await device.store.updatePersonalNote(account: local, expected: note, kind: .review, title: "合成", body: body)
        }
        let first = try await a.packet(left)
        let previousCopies = try b.location.choices()
        await rejected(.unresolved) { try await b.step(right, first) }
        let before = try await b.status()
        XCTAssertEqual(before?.turn, 2)
        XCTAssertEqual(try b.location.choices(), previousCopies)
        try await b.receive(first, choose: .keepBothNotes)
        let stillBound = try await b.valid(right)
        XCTAssertFalse(stillBound)
        await rejected { try await b.step(right, first) }
        let reply = try await b.packet(b.bind(), first)
        _ = try await a.packet(left, reply)
        let notes = try await a.store.personalNotes(account: local)
        XCTAssertEqual(Set(notes.map(\.body)), ["左", "右"])
    }

    func testLocalAndIncomingDeletionsRequireManualConfirmation() async throws {
        let a = try Device(), b = try Device()
        let work = try await a.work("A")
        try await a.store.setFavorite(account: local, workID: work.id, enabled: true)
        let (left, right) = try await a.pair(with: b)
        try await a.store.setFavorite(account: local, workID: work.id, enabled: false)
        await rejected(.unresolved) { try await a.step(left) }
        let manual = try await a.send()
        await rejected(.unresolved) { try await b.step(right, manual) }
        let before = try await b.status()
        XCTAssertEqual(before?.turn, 2)
        try await b.receive(manual)
        let stillBound = try await a.valid(left)
        XCTAssertFalse(stillBound)
        let reply = try await b.packet(b.bind(), manual)
        XCTAssertEqual(try BookExchangeFile.unpack(reply).turn, 4)
    }

    func testPendingLocalDeletionBlocksIncomingUnrelatedRows() async throws {
        let a = try Device(), b = try Device()
        let work = try await a.work("A")
        try await a.store.setFavorite(account: local, workID: work.id, enabled: true)
        let (left, right) = try await a.pair(with: b)
        try await b.store.setFavorite(account: local, workID: work.id, enabled: false)
        _ = try await a.work("B")
        let first = try await a.packet(left)
        await rejected(.unresolved) { try await b.step(right, first) }
        let count = try await b.count()
        XCTAssertEqual(count, 1)
    }

    func testRevocationAtCommitRollsBackAndDiscardsRecoveryCopy() async throws {
        let a = try Device(), b = try Device()
        let (left, right) = try await a.pair(with: b)
        _ = try await a.work("A")
        let packet = try await a.packet(left)
        let recovered = b.location.recoveredDirectory
        do {
            _ = try await b.step(right, packet) {
                if let children = try? FileManager.default.contentsOfDirectory(atPath: recovered.path), !children.isEmpty {
                    throw CancellationError()
                }
            }
            XCTFail("Revoked commit succeeded")
        } catch { XCTAssertTrue(error is CancellationError) }
        let count = try await b.count(), status = try await b.status()
        XCTAssertEqual(count, 0)
        XCTAssertEqual(status?.turn, 2)
        XCTAssertEqual(try b.location.choices().count, 1)
    }

    func testOldBindingDoesNotFollowDisconnectRePairOrReplacementFile() async throws {
        let a = try Device(), b = try Device(), c = try Device()
        let (old, _) = try await a.pair(with: b)
        let cursor = try await a.status()
        try await a.store.disconnectExchange(account: local, expected: XCTUnwrap(cursor).token)
        let detached = try await a.valid(old)
        XCTAssertFalse(detached)
        let (new, _) = try await a.pair(with: c)
        let reconnected = try await a.valid(old)
        XCTAssertFalse(reconnected)
        let coordinator = ArchiveRecoveryCoordinator(location: a.location, account: local)
        _ = try await coordinator.createEmptyArchive()
        let switched = try await a.valid(new)
        XCTAssertFalse(switched)
        await rejected { try await a.step(new) }
    }

    func testReauthorizationCanVerifyOldDeliveryButCannotRetryItAtANewLocation() async throws {
        let a = try Device(), b = try Device()
        let (left, right) = try await a.pair(with: b)
        _ = try await a.work("A")
        let packet = try await a.packet(left)
        let newGrant = try await a.bind()
        XCTAssertNotEqual(left, newGrant)
        let allowed = try await a.valid(newGrant, outgoing: packet)
        XCTAssertFalse(allowed)
        await rejected(.cannotResend) { try await a.step(newGrant) }
        let copy = try await a.store.prepareExchangeExport(account: local, resend: true)
        XCTAssertEqual(copy.data, packet)
        let echo = try await a.step(newGrant, packet)
        XCTAssertNil(echo)
        let reply = try await b.packet(right, packet)
        _ = try await a.packet(newGrant, reply)
        let status = try await a.status()
        XCTAssertEqual(status?.turn, 5)
    }

    func testCommittedReceiveAfterCancellationCanResumeWithoutApplyingTwice() async throws {
        let a = try Device(), b = try Device()
        let (left, right) = try await a.pair(with: b)
        _ = try await a.work("A")
        let packet = try await a.packet(left)
        let recovered = b.location.recoveredDirectory
        final class Once: @unchecked Sendable {
            private let lock = NSLock()
            private var done = false
            func check() throws {
                lock.lock()
                defer { lock.unlock() }
                if done { throw CancellationError() }
                done = true
            }
        }
        let first = Once()
        do {
            _ = try await b.step(right, packet) {
                if let children = try? FileManager.default.contentsOfDirectory(atPath: recovered.path), !children.isEmpty {
                    try first.check()
                }
            }
            XCTFail("Could not interrupt reply")
        } catch { XCTAssertTrue(error is CancellationError) }
        let accepted = try await b.status()
        XCTAssertEqual(accepted?.turn, 3)
        XCTAssertEqual(accepted?.waitingForReply, false)
        let snapshots = try b.location.choices()
        let reply = try await b.packet(right, packet)
        XCTAssertEqual(try BookExchangeFile.unpack(reply).turn, 4)
        XCTAssertEqual(try b.location.choices(), snapshots)
        let count = try await b.count()
        XCTAssertEqual(count, 1)
    }

    func testHeldArchiveCannotUploadAndAcknowledgmentDoesNotResurrectBinding() async throws {
        let a = try Device(), b = try Device()
        let (left, _) = try await a.pair(with: b)
        let packet = try await a.packet(left)
        try await a.store.holdSource(account: local)
        let blocked = try await a.valid(left, outgoing: packet)
        XCTAssertFalse(blocked)
        await rejected { try await a.bind() }
        let hold = try await a.store.sourcePrivacyHold(account: local)
        try await a.store.acknowledgeSourceHold(account: local, expected: XCTUnwrap(hold))
        let valid = try await a.valid(left)
        XCTAssertFalse(valid)
        await rejected { try await a.step(left) }
    }

    func testLowOrUnknownSpaceStopsBeforeCreatingCopyChangingDigestOrAdvancing() async throws {
        let a = try Device(), b = try Device()
        let (left, right) = try await a.pair(with: b)
        _ = try await a.work("A")
        let packet = try await a.packet(left)
        try b.digest.enable()
        try await b.digest.publish(b.store.readingDigest(account: local))
        let digest = b.digest.status()
        let initial = try await b.status(), archives = try b.location.choices()
        for issue in [BookLogCloud.StorageIssue.insufficient, .unavailable] {
            do {
                _ = try await BookCloudWorker.step(location: b.location, binding: right, incoming: packet,
                    digest: b.digest, capacity: { _ in
                        if issue == .unavailable { throw BookCloudStorageIssue.unavailable }
                        return 1
                    }, authorize: {})
                XCTFail("No capacity for snapshot")
            } catch { XCTAssertEqual(error as? BookLogCloud.StorageIssue, issue) }
            let cursor = try await b.status(), count = try await b.count()
            XCTAssertEqual(initial, cursor)
            XCTAssertEqual(count, 0)
            XCTAssertEqual(try b.location.choices(), archives)
            XCTAssertEqual(b.digest.status(), digest)
        }
        let response = try await b.packet(right, packet)
        XCTAssertEqual(try BookExchangeFile.unpack(response).turn, 4)
        let after = try await b.status()
        XCTAssertEqual(after?.cloudCopyCount, 1)
        XCTAssertEqual(try b.location.choices().count, archives.count + 1)
    }

    func testEmptyTurnsEchoAndRetryDoNotCreateRecoveryFilesOrChargeSnapshotSpace() async throws {
        let a = try Device(), b = try Device()
        let (left, right) = try await a.pair(with: b)
        let initialA = try a.location.choices(), initialB = try b.location.choices()
        var packet = try await a.packet(left)
        for turn in 4...12 {
            let device = turn.isMultiple(of: 2) ? b : a
            let binding = turn.isMultiple(of: 2) ? right : left
            let response = try await BookCloudWorker.step(location: device.location, binding: binding,
                incoming: packet, digest: device.digest, capacity: { _ in
                    XCTFail("An empty turn never needs a full recovery copy")
                    return 0
                }, authorize: {})
            let data = try XCTUnwrap(response)
            let retry = try await device.packet(binding, packet)
            XCTAssertEqual(retry, data)
            let echo = try await device.step(binding, data)
            XCTAssertNil(echo)
            packet = data
            let status = try await device.status()
            XCTAssertEqual(status?.turn, turn)
            XCTAssertEqual(status?.cloudCopyCount, 0)
            XCTAssertEqual(try BookExchangeFile.unpack(packet).changes.count, 0)
        }
        XCTAssertEqual(try a.location.choices(), initialA)
        XCTAssertEqual(try b.location.choices(), initialB)
    }

    func testStorageEstimateIncludesWALPagesVacuumAndDeltaSize() async throws {
        let mib: UInt64 = 1024 * 1024
        let large = try BookCloudStorage.needed(pages: 4096, pageSize: 4096, incoming: 1, receipt: 1)
        XCTAssertGreaterThanOrEqual(large, 3 * 16 * mib)
        let small = try BookCloudStorage.needed(pages: 50, pageSize: 4096, incoming: 1, receipt: 1)
        let increment = try BookCloudStorage.needed(pages: 50, pageSize: 4096, incoming: 8_000_000, receipt: 1)
        XCTAssertGreaterThan(increment, small)
        XCTAssertThrowsError(try BookCloudStorage.needed(pages: .max, pageSize: 4096, incoming: 0, receipt: 0))
        let device = try Device()
        let warning = try await device.store.cloudStorageWarning()
        XCTAssertNil(warning)
        try await device.store.checkCloudStorage(incoming: 1, available: { _ in UInt64.max })
    }

    func testCloudFreezesConcurrentRereadsUntilManualConsentThenRequiresFreshAuthorization() async throws {
        let a = try Device(), b = try Device()
        let work = try await a.work("重读")
        let edition = try await a.store.createEdition(account: local, workID: work.id, label: "合成版本")
        let first = try await a.store.startRound(account: local, editionID: edition.id, day: "2026-01-01")
        try await a.store.closeRound(account: local, runID: first.id, day: "2026-01-02", state: .finished)
        let (left, right) = try await a.pair(with: b)
        let sent = try await a.store.startRound(account: local, editionID: edition.id, day: "2026-01-03")
        let unsent = try await b.store.startRound(account: local, editionID: edition.id, day: "2026-01-03")
        let initial = try b.location.choices()
        let packet = try await a.packet(left)
        await rejected(.parallelRounds) { try await b.step(right, packet) }
        XCTAssertEqual(try b.location.choices(), initial)
        let reviewed = try await b.store.reviewParallelExchange(packet, account: local)
        let alignment = try XCTUnwrap(reviewed.conflicts.first)
        XCTAssertTrue(alignment.alignsRound)
        try await b.store.addManualEntry(account: local, entry: .init(runID: unsent.id, day: "2026-01-04",
                                                                       zone: "Asia/Shanghai", seconds: 540))
        await rejected(.stale) {
            try await b.store.commitExchange(reviewed, account: local, location: b.location,
                                               choices: [alignment.id: .acceptPeer])
        }
        let fresh = try await b.store.reviewParallelExchange(packet, account: local)
        _ = try await b.store.commitExchange(fresh, account: local, location: b.location,
                                              choices: [alignment.id: .acceptPeer])
        let old = try await b.valid(right)
        XCTAssertFalse(old)
        let reply = try await b.packet(b.bind(), packet)
        _ = try await a.packet(left, reply)
        for d in [a, b] {
            let history = try await d.store.rounds(account: local, editionID: edition.id)
            XCTAssertEqual(history.first?.id, sent.id)
            XCTAssertEqual(history.first?.seconds, 540)
            XCTAssertEqual(history.count, 2)
        }
    }

    func testAppliedChangeSuspendsOnlyAuthorizedDigest() async throws {
        let a = try Device(), b = try Device()
        let (left, right) = try await a.pair(with: b)
        try b.digest.enable()
        try await b.digest.publish(b.store.readingDigest(account: local))
        _ = try await a.work("A")
        let first = try await a.packet(left)
        _ = try await b.packet(right, first)
        XCTAssertEqual(b.digest.status(), .awaitingRefresh)
        XCTAssertEqual(a.digest.status(), .disabled)
    }
}


private extension ReedenStore {
    func fillSyntheticCloudLibrary(count: Int) throws {
        try exec("BEGIN IMMEDIATE")
        do {
            for index in 0..<count {
                let work = "local:" + UUID().uuidString
                try exec("INSERT INTO works_v5(account,id,title) VALUES(?,?,?)", [local, work, "书籍 \(index)"])
                try exec("""
                    INSERT INTO personal_notes_v6(account,id,work_id,kind,title,body,created,modified,revision)
                    VALUES(?,?,?,'note','合成笔记',?,'2026-01-01T00:00:00Z','2026-01-02T00:00:00Z',1)
                    """, [local, UUID().uuidString, work, "笔记 \(index) " + String(repeating: "样本", count: 32)])
            }
            try exec("COMMIT")
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }
}

extension BookCloudTests {
    func testLargePairingAndNoChangeRoundTrips() async throws {
        guard ProcessInfo.processInfo.environment["BOOKLOG_SCALE"] == "1" else {
            throw XCTSkip("Set BOOKLOG_SCALE=1 for the paired-library workload")
        }
        let a = try Device(), b = try Device(), count = 3000
        try await a.store.fillSyntheticCloudLibrary(count: count)
        let start = Date()
        let (left, right) = try await a.pair(with: b)
        let paired = Date()
        let initialA = try a.location.choices(), initialB = try b.location.choices()
        let first = try await a.packet(left)
        let reserved = Date()
        XCTAssertEqual(try BookExchangeFile.unpack(first).changes.count, 0)
        let retry = try await a.packet(left)
        let valid = try await a.valid(left, outgoing: first)
        XCTAssertTrue(valid)
        XCTAssertEqual(first, retry)
        let validated = Date()
        let echo = try await a.step(left, first)
        XCTAssertNil(echo)
        let observed = Date()
        let packet = try await b.packet(right, first)
        let returned = Date()
        XCTAssertTrue(try BookExchangeFile.unpack(packet).changes.isEmpty)
        XCTAssertEqual(try a.location.choices(), initialA)
        XCTAssertEqual(try b.location.choices(), initialB)
        let source = try await a.store.personalNotes(account: local, limit: 1)
        let note = try XCTUnwrap(source.first)
        try await a.store.updatePersonalNote(account: local, expected: note, kind: note.kind,
                                              title: note.title, body: "单条更新")
        let delta = try await a.packet(left, packet)
        XCTAssertEqual(try BookExchangeFile.unpack(delta).changes.count, 1)
        let deltaAllowed = try await a.valid(left, outgoing: delta)
        XCTAssertTrue(deltaAllowed)
        let changed = Date()
        _ = try await b.packet(right, delta)
        let results = try await b.store.personalNotes(account: local, query: "单条更新")
        XCTAssertEqual(results.count, 1)
        XCTAssertEqual(try b.location.choices().count, initialB.count + 1)
        print(String(format: "BOOK-CLOUD 3000 works+3000 notes pair %.3f reserve %.3f retry+validate %.3f echo %.3f empty-reply %.3f one-change+validate %.3f apply+reply %.3f",
            paired.timeIntervalSince(start), reserved.timeIntervalSince(paired), validated.timeIntervalSince(reserved),
            observed.timeIntervalSince(validated), returned.timeIntervalSince(observed), changed.timeIntervalSince(returned),
            Date().timeIntervalSince(changed)))
    }
}

extension BookCloudTests {
    func testLocalRevocationOnlyAnnouncesCommittedDisconnectAndRejectsOldFirstFile() async throws {
        let a = try Device(), b = try Device(), c = try Device()
        let first = try await a.send()
        try await b.receive(first)
        let snapshot = try await b.status()
        let token = try XCTUnwrap(snapshot).token
        let published = expectation(description: "only a committed local revocation is announced")
        published.assertForOverFulfill = true
        let observer = NotificationCenter.default.addObserver(forName: BookLogCloud.pairingRevoked, object: nil,
                                                              queue: nil) { note in
            guard note.object as? URL == b.location.original else { return }
            MainActor.preconditionIsolated()
            published.fulfill()
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        await rejected(.stale) {
            try await BookLogCloud.disconnect(store: b.store, account: local, location: b.location, expected: UUID())
        }
        try await BookLogCloud.disconnect(store: b.store, account: local, location: b.location, expected: token)
        await fulfillment(of: [published], timeout: 1)
        try await b.store.forgetSyncReceipts(account: local)
        await rejected(.repeatedFile) { try await b.receive(first) }
        try await b.receive(c.send())
        let status = try await b.status()
        XCTAssertNotEqual(status?.token, token)
        XCTAssertEqual(status?.turn, 1)
    }

    func testHoldAcknowledgementDoesNotReactivateOldPairViaArchivedFirstFile() async throws {
        let a = try Device(), b = try Device()
        let first = try await a.send()
        try await b.receive(first)
        try await b.store.holdSource(account: local)
        let hold = try await b.store.sourcePrivacyHold(account: local)
        try await b.store.acknowledgeSourceHold(account: local, expected: XCTUnwrap(hold))
        await rejected(.repeatedFile) { try await b.receive(first) }
        let state = try await b.status()
        XCTAssertNil(state)
    }
}


extension BookCloudTests {
    func testEmptyPeerTurnWithLocalDeletionDoesNotAdvanceEitherReceipt() async throws {
        let a = try Device(), b = try Device()
        let work = try await a.work("本机待删除")
        try await a.store.setFavorite(account: local, workID: work.id, enabled: true)
        let (left, right) = try await a.pair(with: b)
        let empty = try await a.packet(left)
        XCTAssertTrue(try BookExchangeFile.unpack(empty).changes.isEmpty)
        try await b.store.setFavorite(account: local, workID: work.id, enabled: false)
        let before = try await b.status(), copies = try b.location.choices()
        await rejected(.unresolved) { try await b.step(right, empty) }
        let after = try await b.status()
        XCTAssertEqual(before, after)
        XCTAssertEqual(copies, try b.location.choices())
        try await b.receive(empty)
        let manual = try await b.send()
        XCTAssertEqual(try BookExchangeFile.unpack(manual).changes.filter { $0.fields == nil }.count, 1)
    }

    func testLargeRetryChecksEachBatchAndDoesNotReloadContentForEmptyTurns() async throws {
        let a = try Device(), b = try Device()
        let (left, right) = try await a.pair(with: b)
        let root = b.file
        let unexpected = expectation(description: "a receipt is not a bookshelf change")
        unexpected.isInverted = true
        let observer = NotificationCenter.default.addObserver(forName: .init("BookLog.exchangeChanged"),
                                                              object: nil, queue: nil) { note in
            if note.object as? URL == root { unexpected.fulfill() }
        }
        let empty = try await a.packet(left)
        let reply = try await b.packet(right, empty)
        _ = try await b.step(right, reply)
        _ = try await b.step(right, reply)
        NotificationCenter.default.removeObserver(observer)
        await fulfillment(of: [unexpected], timeout: 0.02)
        try await a.store.fillSyntheticCloudLibrary(count: 522)
        let packet = try await a.packet(left, reply)
        let repeated = try await a.packet(left, reply)
        XCTAssertEqual(repeated, packet)
        let valid = try await a.valid(left, outgoing: packet)
        XCTAssertTrue(valid)
        let records = try BookExchangeFile.unpack(packet).changes
        XCTAssertEqual(records.count, 1044)
        let lastNote = try XCTUnwrap(records.last { $0.kind == .note })
        let old = try await a.store.personalNote(account: local, id: lastNote.id)
        try await a.store.deletePersonalNote(account: local, expected: XCTUnwrap(old))
        let revoked = try await a.valid(left, outgoing: packet)
        XCTAssertFalse(revoked)
        await rejected(.cannotResend) { try await a.step(left, reply) }
    }
}

private extension ReedenStore {
    func fillBatchLibrary(count: Int, body: String) throws -> [String] {
        let work = "local:" + UUID().uuidString
        var ids: [String] = []
        try exec("BEGIN IMMEDIATE")
        do {
            try exec("INSERT INTO works_v5(account,id,title) VALUES(?,?,?)", [local, work, "大书库"])
            for index in 0..<count {
                let id = UUID().uuidString
                try exec("""
                    INSERT INTO personal_notes_v6(account,id,work_id,kind,title,body,created,modified,revision)
                    VALUES(?,?,?,'note',?,?,'2026-01-01T00:00:00Z','2026-01-02T00:00:00Z',1)
                    """, [local, id, work, "第 \(index) 项", body])
                ids.append(id)
            }
            try exec("COMMIT")
            return ids.sorted()
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }

    func batchNoteCount() throws -> Int {
        try rows("SELECT count(*) FROM personal_notes_v6 WHERE account=?", [local]) { int($0, 0) ?? -1 }.first ?? -1
    }
}

extension BookCloudTests {
    func testLargeNotesUseExistingTurnsAndRecoverRetriesWithoutAcknowledgingDeferredEdits() async throws {
        guard ProcessInfo.processInfo.environment["BOOKLOG_SCALE"] == "1" else {
            throw XCTSkip("Set BOOKLOG_SCALE=1 for multi-packet libraries")
        }
        let a = try Device(), b = try Device()
        let started = Date()
        let ids = try await a.store.fillBatchLibrary(count: 265, body: String(repeating: "x", count: 128 * 1024))
        let first = try await a.store.prepareExchangeExport(account: local)
        let initialNotes = first.count - 1
        XCTAssertGreaterThan(initialNotes, 100)
        XCTAssertGreaterThan(first.deferredNotes, 100)
        XCTAssertEqual(initialNotes + first.deferredNotes, ids.count)
        XCTAssertLessThanOrEqual(first.data.count, BookExchangeFile.maximumBytes)
        let initialState = try await a.status()
        XCTAssertNil(initialState)
        try await a.store.confirmExchangeExport(first, account: local)
        let beforeResend = try await a.status()
        XCTAssertEqual(beforeResend?.deferredNotes, first.deferredNotes)
        let pending = try await a.store.personalNote(account: local, id: ids[initialNotes])
        let removed = try await a.store.personalNote(account: local, id: ids[initialNotes + 1])
        try await a.store.updatePersonalNote(account: local, expected: XCTUnwrap(pending), kind: .note,
                                             title: "最新版本", body: "分批期间的修改")
        try await a.store.deletePersonalNote(account: local, expected: XCTUnwrap(removed))
        let replay = try await a.store.prepareExchangeExport(account: local, resend: true)
        XCTAssertEqual(replay.data, first.data)
        try await b.receive(first.data)
        let count1 = try await b.store.batchNoteCount()
        XCTAssertEqual(count1, initialNotes)
        try await a.receive(b.send())
        let left = try await a.bind(), right = try await b.bind()
        let middle = try await a.packet(left)
        let midStatus = try await a.status()
        XCTAssertGreaterThan(midStatus?.deferredNotes ?? 0, 0)
        let retry = try await a.packet(left)
        XCTAssertEqual(retry, middle)
        let accepted = try await a.valid(left, outgoing: middle)
        XCTAssertTrue(accepted)
        let reply = try await b.packet(right, middle)
        XCTAssertTrue(try BookExchangeFile.unpack(reply).changes.isEmpty)
        let edited = try await b.store.personalNote(account: local, id: ids[initialNotes])
        XCTAssertEqual(edited?.body, "分批期间的修改")
        let notSent = try await b.store.personalNote(account: local, id: ids[initialNotes + 1])
        XCTAssertNil(notSent)
        let last = try await a.packet(left, reply)
        let status = try await a.status()
        XCTAssertEqual(status?.deferredNotes, 0)
        let end = try await b.packet(right, last)
        let after = try await a.packet(left, end)
        XCTAssertTrue(try BookExchangeFile.unpack(after).changes.isEmpty)
        let actual = try await b.store.batchNoteCount()
        XCTAssertEqual(actual, ids.count - 1)
        XCTAssertEqual(try b.location.choices().count, 4)
        XCTAssertEqual(try a.location.choices().count, 1)
        print("BOOK-BATCH \(ids.count) notes, first=\(first.data.count), next=\(middle.count), final=\(last.count), seconds=\(Date().timeIntervalSince(started))")
    }

    func testEscapedNotesRespectPacketBudgetAndPendingDeletionsStillFreezeAutomaticTurns() async throws {
        let a = try Device(), b = try Device()
        let work = try await a.work("先共享的书")
        let prior = try await a.store.createPersonalNote(account: local, workID: work.id, kind: .note, title: "早期记录", body: "合成")
        let (left, _) = try await a.pair(with: b)
        let before = try await a.status()
        // One UTF-8 byte that expands to six bytes in canonical JSON.
        _ = try await a.store.fillBatchLibrary(count: 23, body: String(repeating: "\u{1}", count: 128 * 1024))
        try await a.store.deletePersonalNote(account: local, expected: prior)
        await rejected(.unresolved) { _ = try await a.packet(left) }
        let after = try await a.status()
        XCTAssertEqual(after, before)
        let draft = try await a.store.prepareExchangeExport(account: local)
        XCTAssertEqual(draft.deletions, 1)
        XCTAssertGreaterThan(draft.deferredNotes, 0)
        XCTAssertLessThanOrEqual(draft.data.count, BookExchangeFile.maximumBytes)
        XCTAssertTrue(try BookExchangeFile.unpack(draft.data).changes.contains { $0.id == prior.id && $0.fields == nil })
    }
}

extension BookCloudTests {
    func testInterruptedFirstExportRequiresSameEnvelopeAndPlaintextAndExplicitConfirmationAfterRestart() async throws {
        let a = try Device(), b = try Device()
        _ = try await a.work("合成秘密")
        let draft = try await a.store.prepareExchangeExport(account: local)
        // Synthetic transport bytes exercise the separate outer-file check.
        let file = Data(repeating: 45, count: draft.data.count + 60)
        _ = try await a.store.stageExchangeExport(draft, file: file, account: local)
        let restarted = try ReedenStore(path: a.file.path)
        let marker = try await restarted.pendingExchangeExport(account: local)
        XCTAssertEqual(marker?.id, draft.id)
        let raw = try await restarted.receipt(account: local, resource: PendingBookExchange.resource)
        XCTAssertFalse(try XCTUnwrap(raw).contains("合成秘密"))
        let status = try await a.status()
        XCTAssertNil(status)
        let snapshot = try await restarted.exportSnapshot(directory: a.root)
        let restored = try ReedenStore(path: snapshot.path)
        let other = try await restored.pendingExchangeExport(account: local)
        XCTAssertNil(other)
        try await restarted.forgetSyncReceipts(account: local)
        await rejected(.stale) {
            _ = try await restarted.reviewPendingExchange(file: draft.data, plaintext: draft.data, expected: draft.id, account: local)
        }
        await rejected(.stale) {
            _ = try await restarted.reviewPendingExchange(file: file, plaintext: Data(), expected: draft.id, account: local)
        }
        let repair = try await restarted.reviewPendingExchange(file: file, plaintext: draft.data, expected: draft.id, account: local)
        let before = try await restarted.exchangeStatus(account: local)
        XCTAssertNil(before)
        try await restarted.confirmExchangeExport(repair, account: local)
        let after = try await restarted.pendingExchangeExport(account: local)
        XCTAssertNil(after)
        let retry = try await restarted.prepareExchangeExport(account: local, resend: true)
        XCTAssertEqual(retry.data, draft.data)
        try await b.receive(repair.data)
        try await a.receive(b.send())
        let eligible = try await a.bind()
        let active = try await a.valid(eligible)
        XCTAssertTrue(active)
        await rejected(.stale) {
            _ = try await restarted.reviewPendingExchange(file: file, plaintext: draft.data, expected: draft.id, account: local)
        }
    }

    func testPendingSaveStopsAutomaticReservationAndDisconnectRemovesOnlyThisMarkersReceipt() async throws {
        let a = try Device(), b = try Device()
        let (left, _) = try await a.pair(with: b)
        let status = try await a.status()
        _ = try await a.work("自建作品")
        let draft = try await a.store.prepareExchangeExport(account: local)
        let staged = try await a.store.stageExchangeExport(draft, file: draft.data, account: local)
        let waiting = try await a.step(left)
        XCTAssertNil(waiting)
        let unchanged = try await a.status()
        XCTAssertEqual(status, unchanged)
        let replacement = try await a.store.prepareExchangeExport(account: local)
        await rejected(.stale) {
            _ = try await a.store.stageExchangeExport(replacement, file: replacement.data, account: local)
        }
        await rejected(.stale) { try await a.store.discardPendingExchange(id: UUID(), account: local) }
        try await a.store.discardPendingExchange(id: draft.id, account: local)
        await rejected(.stale) { try await a.store.confirmExchangeExport(staged, account: local) }
        let next = try await a.store.prepareExchangeExport(account: local)
        _ = try await a.store.stageExchangeExport(next, file: next.data, account: local)
        try await a.store.disconnectExchange(account: local, expected: XCTUnwrap(status?.token))
        let cleared = try await a.store.pendingExchangeExport(account: local)
        XCTAssertNil(cleared)
        await rejected(.stale) {
            _ = try await a.store.reviewPendingExchange(file: next.data, plaintext: next.data, expected: next.id, account: local)
        }
    }

    func testInterruptedManualReplyDetectsLocalEditsBeforeAndAfterReviewAndPrivacyHoldClearsMarker() async throws {
        let a = try Device(), b = try Device()
        _ = try await a.work("第一轮")
        try await b.receive(a.send())
        let draft = try await b.store.prepareExchangeExport(account: local)
        _ = try await b.store.stageExchangeExport(draft, file: draft.data, account: local)
        let review = try await b.store.reviewPendingExchange(file: draft.data, plaintext: draft.data, expected: draft.id, account: local)
        _ = try await b.work("又添加的书")
        await rejected(.stale) { try await b.store.confirmExchangeExport(review, account: local) }
        await rejected(.stale) {
            _ = try await b.store.reviewPendingExchange(file: draft.data, plaintext: draft.data, expected: draft.id, account: local)
        }
        let before = try await b.status()
        XCTAssertEqual(before?.turn, 1)
        try await b.store.holdSource(account: local)
        let marker = try await b.store.receipt(account: local, resource: PendingBookExchange.resource)
        XCTAssertNil(marker)
    }

    func testForegroundSuccessfulExportClearsMarkerAndResendNeverStagesOne() async throws {
        let a = try Device()
        let draft = try await a.store.prepareExchangeExport(account: local)
        let confirmed = try await a.store.stageExchangeExport(draft, file: draft.data, account: local)
        try await a.store.confirmExchangeExport(confirmed, account: local)
        let replay = try await a.store.prepareExchangeExport(account: local, resend: true)
        let again = try await a.store.stageExchangeExport(replay, file: replay.data, account: local)
        try await a.store.confirmExchangeExport(again, account: local)
        let marker = try await a.store.pendingExchangeExport(account: local)
        XCTAssertNil(marker)
        let after = try await a.status()
        XCTAssertEqual(after?.token, draft.id)
    }
}

private extension ReedenStore {
    /// Over 32 MiB of structural text. Every field fits its normal byte limit.
    func fillLargeCatalog(_ count: Int) throws -> (work: String, edition: String) {
        let field = String(repeating: "w", count: 2040)
        try exec("BEGIN IMMEDIATE")
        do {
            try exec("""
                WITH RECURSIVE ids(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM ids WHERE i<CAST(? AS INTEGER))
                INSERT INTO works_v5(account,id,title,author)
                SELECT ?,printf('local:10000000-0000-0000-0000-%012d',i),?,? FROM ids
                """, [String(count), local, field, field])
            try exec("""
                INSERT INTO editions_v5(account,id,work_id,label,format,publisher)
                SELECT account,replace(id,'local:1','local:2'),id,?,'Print',? FROM works_v5 WHERE account=?
                """, [field, field, local])
            try exec("COMMIT")
            let suffix = String(format: "%012d", count)
            return ("local:10000000-0000-0000-0000-" + suffix, "local:20000000-0000-0000-0000-" + suffix)
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }
}

extension BookCloudTests {
    func testStructuralBatchRestartsWithCompleteDependenciesAndNoEarlyReceiptForDeferredRows() async throws {
        guard ProcessInfo.processInfo.environment["BOOKLOG_SCALE"] == "1" else {
            throw XCTSkip("Set BOOKLOG_SCALE=1 to exercise a large structural library")
        }
        let a = try Device(), b = try Device()
        let started = Date(), count = 4200
        let last = try await a.store.fillLargeCatalog(count)
        let firstRound = try await a.store.startRound(account: local, editionID: last.edition, day: "2026-01-01")
        try await a.store.addManualEntry(account: local, entry: .init(runID: firstRound.id, day: "2026-01-02",
                                                                      zone: "UTC", seconds: 120))
        try await a.store.closeRound(account: local, runID: firstRound.id, day: "2026-01-03", state: .finished)
        let secondRound = try await a.store.startRound(account: local, editionID: last.edition, day: "2026-01-04")
        try await a.store.setPosition(account: local, runID: secondRound.id, expected: nil, value: .init(page: 20, chapter: nil))
        try await a.store.setFavorite(account: local, workID: last.work, enabled: true)
        _ = try await a.store.createPersonalNote(account: local, workID: last.work, kind: .note, title: "Test", body: "合成")
        var delivered = Set<String>(), sizes: [Int] = []
        func inspect(_ data: Data) throws {
            let rows = try BookExchangeFile.unpack(data).changes
            XCTAssertLessThanOrEqual(data.count, BookExchangeFile.maximumBytes)
            let current = Set(rows.map(\.key))
            XCTAssertTrue(current.isDisjoint(with: delivered))
            delivered.formUnion(current)
            for row in rows {
                if let parent = row.parent { XCTAssertTrue(delivered.contains(parent)) }
            }
            let history = rows.filter { [.round, .position, .entry].contains($0.kind) }
            if !history.isEmpty { XCTAssertEqual(history.count, 4) }
            sizes.append(data.count)
        }
        let first = try await a.store.prepareExchangeExport(account: local)
        XCTAssertGreaterThan(first.deferredRecords, 0)
        XCTAssertEqual(first.deferredNotes, 1)
        XCTAssertFalse(first.cursor.stamps.keys.contains("edition|" + last.edition))
        try inspect(first.data)
        _ = try await a.store.stageExchangeExport(first, file: first.data, account: local)
        let restarted = try ReedenStore(path: a.file.path, existingOnly: true)
        let restored = try await restarted.reviewPendingExchange(file: first.data, plaintext: first.data,
                                                                  expected: first.id, account: local)
        XCTAssertEqual(restored.deferredRecords, first.deferredRecords)
        try await restarted.confirmExchangeExport(restored, account: local)
        try await b.receive(first.data)
        try await a.receive(b.send())
        let left = try await a.bind(), right = try await b.bind()
        let middle = try await a.packet(left)
        try inspect(middle)
        let midStatus = try await a.status()
        XCTAssertGreaterThan(midStatus?.deferredRecords ?? 0, 0)
        let editionList = try await a.store.editions(account: local, workID: last.work)
        try await a.store.editEdition(account: local, expected: XCTUnwrap(editionList.first),
                                      label: "修订版本", format: "Print", isbn: nil, publisher: nil)
        let retry = try await a.packet(left)
        XCTAssertEqual(retry, middle)
        let valid = try await a.valid(left, outgoing: middle)
        XCTAssertTrue(valid)
        let response = try await b.packet(right, middle)
        let final = try await a.packet(left, response)
        try inspect(final)
        let paired = try await a.status()
        XCTAssertEqual(paired?.deferredRecords, 0)
        XCTAssertEqual(paired?.deferredNotes, 0)
        let end = try await b.packet(right, final)
        let empty = try await a.packet(left, end)
        XCTAssertTrue(try BookExchangeFile.unpack(empty).changes.isEmpty)
        let titles = try await b.count()
        XCTAssertEqual(titles, count)
        XCTAssertEqual(delivered.count, count * 2 + 6)
        let versions = try await b.store.editions(account: local, workID: last.work)
        XCTAssertEqual(versions.first?.label, "修订版本")
        let history = try await b.store.rounds(account: local, editionID: last.edition)
        XCTAssertEqual(history.count, 2)
        XCTAssertEqual(history.last?.seconds, 120)
        XCTAssertEqual(try b.location.choices().count, 4)
        print("BOOK-STRUCTURAL \(count) works+editions, bytes=\(sizes), seconds=\(Date().timeIntervalSince(started))")
    }
}

private extension ReedenStore {
    func removeLegacyDigest() throws {
        try withExchange(local, writing: true) {
            guard var cursor = try exchangeCursor(local) else { throw BookExchangeError.invalidFile }
            cursor.packetStamp = nil
            try saveExchange(cursor, account: local)
        }
    }
}

extension BookCloudTests {
    func testManualReceiptDistinguishesDirectionChangedNotesAndStaleTurnWithoutWrites() async throws {
        let a = try Device(), b = try Device()
        let work = try await a.work("Receipt")
        let note = try await a.store.createPersonalNote(account: local, workID: work.id, kind: .note, title: "Reader", body: "Synthetic")
        let first = try await a.send()
        try await b.receive(first)
        let original = try await a.status(), remote = try await b.status()
        let token = try XCTUnwrap(original?.token)
        let before = try b.location.choices()
        let sent = try await a.store.checkExchangeReceipt(first, expected: token, account: local)
        let received = try await b.store.checkExchangeReceipt(first, expected: token, account: local)
        XCTAssertEqual(sent, .sent(turn: 1))
        XCTAssertEqual(received, .received(turn: 1))
        try await a.store.deletePersonalNote(account: local, expected: note)
        let stale = try await a.store.checkExchangeReceipt(first, expected: token, account: local)
        XCTAssertEqual(stale, .sentBeforeLocalChanges(turn: 1))
        let finalA = try await a.status(), finalB = try await b.status()
        XCTAssertEqual(finalA, original)
        XCTAssertEqual(finalB, remote)
        XCTAssertEqual(try b.location.choices(), before)
        await rejected(.cannotResend) { _ = try await a.store.prepareExchangeExport(account: local, resend: true) }
        let reply = try await b.send()
        await rejected(.unexpectedTurn) { _ = try await a.store.checkExchangeReceipt(reply, expected: token, account: local) }
        await rejected(.stale) { _ = try await b.store.checkExchangeReceipt(first, expected: token, account: local) }
    }

    func testOlderManualReceiptRequiresOrderedRowsAndOriginalContentEvenWithValidChecksum() async throws {
        let a = try Device()
        _ = try await a.work("A")
        _ = try await a.work("B")
        let original = try await a.send()
        let packet = try BookExchangeFile.unpack(original)
        try await a.store.removeLegacyDigest()
        let actual = try await a.store.checkExchangeReceipt(original, expected: packet.token, account: local)
        XCTAssertEqual(actual, .sent(turn: 1))
        let first = try XCTUnwrap(packet.changes.first)
        let replacement = ExchangeRecord(kind: .work, id: first.id, fields: ["changed", nil])
        for changes in [[replacement] + Array(packet.changes.dropFirst()), Array(packet.changes.reversed()), []] {
            let forged = try BookExchangeFile.pack(.init(pair: packet.pair, turn: 1, token: packet.token,
                                                         replyTo: nil, changes: changes))
            await rejected(.invalidFile) {
                _ = try await a.store.checkExchangeReceipt(forged, expected: packet.token, account: local)
            }
        }
    }

    func testVerifyingAnOutgoingPacketCannotMarkItDeliveredOrConvertAManualFileIntoAMailboxUpload() async throws {
        let a = try Device(), b = try Device()
        let (left, right) = try await a.pair(with: b)
        let second = try await b.store.prepareExchangeExport(account: local, resend: true)
        await rejected(.stale) { _ = try await b.step(right, second.data) }
        _ = try await a.work("New")
        let packet = try await a.packet(left)
        let before = try await a.status()
        XCTAssertEqual(before?.cloudReadBack, false)
        let token = try XCTUnwrap(before?.token)
        let proof = try await a.store.checkExchangeReceipt(packet, expected: token, account: local)
        XCTAssertEqual(proof, .sent(turn: 3))
        let after = try await a.status()
        XCTAssertEqual(before, after)
        let repeated = try await a.packet(left)
        XCTAssertEqual(packet, repeated)
    }
}
