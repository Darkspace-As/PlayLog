import Foundation
import XCTest
@testable import BookLogCore

private struct Peer {
    let root: URL
    let location: BookArchiveLocation
    let store: ReedenStore
    let account: String

    init(_ name: String) throws {
        account = name
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        location = .init(original: root.appendingPathComponent("test.sqlite"))
        store = try ReedenStore(path: location.original.path)
    }

    func clean() { try? FileManager.default.removeItem(at: root) }
    func send() async throws -> BookExchangeDraft {
        let draft = try await store.prepareExchangeExport(account: account)
        try await store.confirmExchangeExport(draft, account: account)
        return draft
    }
    func preview(_ draft: BookExchangeDraft) async throws -> BookExchangePreview {
        try await store.previewExchange(draft.data, account: account)
    }
    @discardableResult func receive(_ draft: BookExchangeDraft, choice: BookExchangeChoice? = nil) async throws -> BookExchangeResult {
        let plan = try await preview(draft)
        var decisions: [String: BookExchangeChoice] = [:]
        if let choice {
            for difference in plan.conflicts { decisions[difference.id] = choice }
        }
        return try await store.commitExchange(plan, account: account, location: location, choices: decisions,
                                              trustNewPair: true)
    }
    func status() async throws -> BookExchangeStatus? { try await store.exchangeStatus(account: account) }
    func seed() async throws -> (LibraryWork, LibraryEdition, PersonalRound, ManualReadingEntry, PersonalNote) {
        let work = try await store.createWork(account: account, title: "本地书名", author: "作者")
        let edition = try await store.createEdition(account: account, workID: work.id, label: "版本甲",
                                                    format: "EPUB", isbn: "9780141439518", publisher: "测试")
        let round = try await store.startRound(account: account, editionID: edition.id, day: "2026-01-01")
        let entry = ManualReadingEntry(runID: round.id, day: "2026-01-02", zone: "Asia/Shanghai",
                                       seconds: 1200, words: 1500, progress: 750)
        try await store.addManualEntry(account: account, entry: entry)
        try await store.setPosition(account: account, runID: round.id, expected: nil,
                                    value: .init(page: 12, chapter: "第一章"))
        try await store.setFavorite(account: account, workID: work.id, enabled: true)
        let note = try await store.createPersonalNote(account: account, workID: work.id, kind: .review,
                                                     title: "书评", body: "合成笔记")
        return (work, edition, round, entry, note)
    }
}

final class BookExchangeTests: XCTestCase {
    func testManualMergeWithoutSpaceKeepsCursorAndAllowsSamePreviewRetry() async throws {
        let sender = try Peer("A"), receiver = try Peer("B")
        defer { sender.clean(); receiver.clean() }
        _ = try await sender.seed()
        let draft = try await sender.send()
        let plan = try await receiver.preview(draft)
        let before = try receiver.location.choices()
        do {
            _ = try await receiver.store.commitExchange(plan, account: receiver.account,
                location: receiver.location, choices: [:], trustNewPair: true, cloud: nil, capacity: { _ in 0 })
            XCTFail()
        } catch BookCloudStorageIssue.insufficient {}
        XCTAssertEqual(try receiver.location.choices(), before)
        let status = try await receiver.status()
        XCTAssertNil(status)
        let empty = try await receiver.store.works(account: receiver.account)
        XCTAssertTrue(empty.isEmpty)
        _ = try await receiver.store.commitExchange(plan, account: receiver.account, location: receiver.location,
                                                    choices: [:], trustNewPair: true)
        XCTAssertEqual(try receiver.location.choices().count, before.count + 1)
        let works = try await receiver.store.works(account: receiver.account)
        XCTAssertEqual(works.count, 1)
    }

    func testTwoDevicesSendDeltasBothWaysAndRecoverPreviousArchive() async throws {
        let a = try Peer("PRIVATE_ACCOUNT_A"), b = try Peer("PRIVATE_ACCOUNT_B")
        defer { a.clean(); b.clean() }
        let (work, edition, run, entry, _) = try await a.seed()
        let first = try await a.send()
        XCTAssertEqual(first.count, 7)
        XCTAssertFalse(String(decoding: first.data, as: UTF8.self).contains(a.account))
        let result = try await b.receive(first)
        XCTAssertEqual(result.applied, 7)
        let old = try XCTUnwrap(result.recoveryID)
        let backup = try ReedenStore(path: b.location.databaseURL(id: old).path)
        let prior = try await backup.works(account: b.account)
        XCTAssertTrue(prior.isEmpty)
        let active = try await b.store.works(account: b.account)
        let entries = try await b.store.manualEntries(account: b.account, runID: run.id)
        let bookmark = try await b.store.position(account: b.account, runID: run.id)
        let favorite = try await b.store.favorite(account: b.account, workID: work.id)
        XCTAssertEqual(active, [work])
        XCTAssertEqual(entries, [entry])
        XCTAssertEqual(bookmark?.page, 12)
        XCTAssertTrue(favorite)
        try await b.store.editWork(account: b.account, expected: work, title: "乙方改名", author: work.author)
        try await b.store.closeRound(account: b.account, runID: run.id, day: "2026-01-03", state: .finished)
        let secondRun = try await b.store.startRound(account: b.account, editionID: edition.id, day: "2026-01-04")
        let reply = try await b.send()
        XCTAssertEqual(reply.count, 3)
        XCTAssertLessThan(reply.data.count, first.data.count)
        let plan = try await a.preview(reply)
        XCTAssertEqual(plan.updated, 2)
        XCTAssertTrue(plan.conflicts.isEmpty)
        let accepted = try await a.receive(reply)
        let current = try await a.store.workByID(account: a.account, id: work.id)
        XCTAssertEqual(current?.title, "乙方改名")
        let history = try await a.store.rounds(account: a.account, editionID: edition.id)
        XCTAssertEqual(history.first?.id, secondRun.id)
        XCTAssertEqual(history.last?.seconds, 1200)
        let unchanged = try await a.send()
        XCTAssertEqual(unchanged.count, 0)
        let empty = try await b.receive(unchanged)
        XCTAssertNil(empty.recoveryID)
        let previous = try XCTUnwrap(accepted.recoveryID)
        let recovery = ArchiveRecoveryCoordinator(location: a.location, account: a.account)
        try await recovery.switchTo(previous)
        let restored = try ReedenStore(path: a.location.activeURL().path)
        let earlier = try await restored.workByID(account: a.account, id: work.id)
        let status = try await restored.exchangeStatus(account: a.account)
        XCTAssertEqual(earlier, work)
        XCTAssertNil(status)
    }

    func testConcurrentNotesKeepBothAndConverge() async throws {
        let a = try Peer("A"), b = try Peer("B")
        defer { a.clean(); b.clean() }
        let (work, _, _, _, note) = try await a.seed()
        try await b.receive(a.send())
        try await a.store.updatePersonalNote(account: a.account, expected: note, kind: .note, title: "A", body: "first")
        try await b.store.updatePersonalNote(account: b.account, expected: note, kind: .quote, title: "B", body: "second")
        let draft = try await b.send()
        let plan = try await a.preview(draft)
        XCTAssertEqual(plan.conflicts.count, 1)
        XCTAssertTrue(plan.conflicts[0].canKeepBoth)
        XCTAssertEqual(plan.conflicts[0].context, work.title)
        do { try await a.receive(draft); XCTFail() } catch BookExchangeError.unresolved {}
        let merged = try await a.receive(draft, choice: .keepBothNotes)
        XCTAssertEqual(merged.copied, 1)
        let back = try await a.send()
        XCTAssertEqual(back.count, 1)
        try await b.receive(back)
        let mine = try await a.store.personalNotes(account: a.account)
        let theirs = try await b.store.personalNotes(account: b.account)
        XCTAssertEqual(Set(mine.map(\.id)), Set(theirs.map(\.id)))
        XCTAssertEqual(Set(theirs.map(\.body)), ["first", "second"])
    }

    func testDeletionsNeedExplicitChoiceAndKeptEntriesReturnAsNew() async throws {
        let a = try Peer("A"), b = try Peer("B")
        defer { a.clean(); b.clean() }
        let (work, _, run, entry, note) = try await a.seed()
        try await b.receive(a.send())
        try await b.store.deleteManualEntry(account: b.account, expected: entry)
        try await b.store.setFavorite(account: b.account, workID: work.id, enabled: false)
        let position = try await b.store.position(account: b.account, runID: run.id)
        try await b.store.setPosition(account: b.account, runID: run.id, expected: position, value: nil)
        try await b.store.deletePersonalNote(account: b.account, expected: note)
        let draft = try await b.send()
        XCTAssertEqual(draft.deletions, 4)
        let plan = try await a.preview(draft)
        XCTAssertEqual(plan.conflicts.count, 4)
        let decisions = Dictionary(uniqueKeysWithValues: plan.conflicts.map {
            ($0.id, $0.kind == .entry ? BookExchangeChoice.keepLocal : BookExchangeChoice.acceptPeer)
        })
        let result = try await a.store.commitExchange(plan, account: a.account, location: a.location, choices: decisions)
        XCTAssertEqual(result.applied, 3)
        XCTAssertEqual(result.kept, 1)
        let noteAfter = try await a.store.personalNote(account: a.account, id: note.id)
        XCTAssertNil(noteAfter)
        let reply = try await a.send()
        XCTAssertEqual(reply.count, 1)
        try await b.receive(reply)
        let seconds = try await b.store.manualSeconds(account: b.account)
        XCTAssertEqual(seconds, 1200)
    }

    func testPairIdentityReplayOldPreviewAndReset() async throws {
        let a = try Peer("A"), b = try Peer("B"), c = try Peer("C")
        defer { a.clean(); b.clean(); c.clean() }
        _ = try await a.seed()
        let draft = try await a.store.prepareExchangeExport(account: a.account)
        let before = try await a.status()
        XCTAssertNil(before)
        try await a.store.confirmExchangeExport(draft, account: a.account)
        do { _ = try await a.send(); XCTFail() } catch BookExchangeError.unexpectedTurn {}
        let plan = try await b.preview(draft)
        do {
            _ = try await b.store.commitExchange(plan, account: b.account, location: b.location, choices: [:])
            XCTFail()
        } catch BookExchangeError.wrongPair {}
        let secondConnection = try ReedenStore(path: b.location.original.path)
        _ = try await secondConnection.createWork(account: b.account, title: "unrelated write")
        do {
            _ = try await b.store.commitExchange(plan, account: b.account, location: b.location, choices: [:], trustNewPair: true)
            XCTFail()
        } catch BookExchangeError.stale {}
        try await b.receive(draft)
        do { _ = try await b.preview(draft); XCTFail() } catch BookExchangeError.repeatedFile {}
        do { try await b.receive(c.send()); XCTFail() } catch BookExchangeError.wrongPair {}
        let token = try await b.status()?.token
        try await b.store.disconnectExchange(account: b.account, expected: XCTUnwrap(token))
        let after = try await b.status()
        let preserved = try await b.store.works(account: b.account)
        XCTAssertNil(after)
        XCTAssertEqual(preserved.count, 2)
    }

    func testNoSourceIdentityCredentialOrOtherAccountAndNoReceiptInBackups() async throws {
        let a = try Peer("A")
        defer { a.clean() }
        let source = try ReedenBackup.decodeRow(table: "book", payload:
            Data(#"{"title":"PRIVATE_SOURCE","id":"PRIVATE_ID","update_at":"2026-01-01 11:00:00"}"#.utf8))
        _ = try await a.store.apply(.init(rows: [source]), account: a.account,
                                    receipt: .init(resource: "PRIVATE_HOST", etag: "PRIVATE_ETAG"))
        _ = try await a.store.createPersonalNote(account: a.account, workID: "source:PRIVATE_ID", kind: .note,
                                                title: "PRIVATE_NOTE", body: "PRIVATE_TEXT")
        _ = try await a.store.createWork(account: "other", title: "PRIVATE_OTHER")
        _ = try await a.seed()
        let packet = try await a.send()
        XCTAssertEqual(packet.count, 7)
        XCTAssertFalse(String(decoding: packet.data, as: UTF8.self).contains("PRIVATE_"))
        try await a.store.forgetSyncReceipts(account: a.account)
        let current = try await a.status()
        XCTAssertNotNil(current)
        let copy = try await a.store.exportSnapshot(directory: a.root)
        let restored = try ReedenStore(path: copy.path)
        let saved = try await restored.exchangeStatus(account: a.account)
        XCTAssertNil(saved)
        try await a.store.holdSource(account: a.account)
        do { _ = try await a.status(); XCTFail() } catch BookExchangeError.held {}
        let receipt = try await a.store.receipt(account: a.account, resource: ExchangeCursor.resource)
        XCTAssertNil(receipt)
    }

    func testInvalidDayAggregateRollsBackEveryWriteAndRecoveryCopy() async throws {
        let a = try Peer("A"), b = try Peer("B")
        defer { a.clean(); b.clean() }
        let (_, _, run, _, _) = try await a.seed()
        try await b.receive(a.send())
        for peer in [a,b] {
            try await peer.store.addManualEntry(account: peer.account,
                entry: .init(runID: run.id, day: "2026-01-02", zone: "Asia/Shanghai", seconds: 45_000))
        }
        let reply = try await b.send()
        let before = try await a.status()
        do { try await a.receive(reply); XCTFail() } catch BookExchangeError.invalidHistory {}
        let seconds = try await a.store.manualSeconds(account: a.account)
        let after = try await a.status()
        XCTAssertEqual(before, after)
        XCTAssertEqual(seconds, 46_200)
        XCTAssertEqual(try a.location.choices().count, 1)
    }

    func testTamperingInvalidReferencesAndDuplicateIdentityAreRejected() async throws {
        let a = try Peer("A"), b = try Peer("B")
        defer { a.clean(); b.clean() }
        _ = try await a.seed()
        let draft = try await a.send()
        var damaged = draft.data
        damaged[damaged.count-1] ^= 1
        do { _ = try await b.store.previewExchange(damaged, account: b.account); XCTFail() }
        catch BookExchangeError.invalidFile {}
        let bad = ExchangeRecord(kind: .work, id: "source:fake", fields: ["fake", nil])
        let missing = ExchangeRecord(kind: .favorite, id: "local:" + UUID().uuidString, fields: [])
        let removed = ExchangeRecord(kind: .work, id: "local:" + UUID().uuidString, fields: nil)
        for changes in [[bad], [missing], [missing,missing], [removed]] {
            let data = try BookExchangeFile.pack(.init(pair: UUID(), turn: 1, token: UUID(), replyTo: nil, changes: changes))
            do { _ = try await b.store.previewExchange(data, account: b.account); XCTFail() }
            catch is BookExchangeError {}
        }
        XCTAssertEqual(try b.location.choices().count, 1)
    }
}

extension BookExchangeTests {
    func testFingerprintsStableAcrossProcessesAndNoPlaintextInCursor() async throws {
        let record = ExchangeRecord(kind: .work, id: "example", fields: ["example", nil])
        XCTAssertEqual(try record.stamp(), "BMeErAs6eRjiiij90LUZroMO0knbDZCxCns+iCNxMNw=")
        let a = try Peer("A")
        defer { a.clean() }
        _ = try await a.seed()
        let packet = try await a.send()
        let cursor = try await a.store.receipt(account: a.account, resource: ExchangeCursor.resource)
        let saved = try XCTUnwrap(cursor)
        XCTAssertFalse(saved.contains("合成笔记"))
        XCTAssertFalse(saved.contains("本地书名"))
        XCTAssertFalse(saved.contains("作者"))
        let reopened = try ReedenStore(path: a.location.original.path)
        let state = try await reopened.exchangeStatus(account: a.account)
        XCTAssertEqual(state?.turn, packet.turn)
        XCTAssertTrue(state?.waitingForReply == true)
    }
}

extension BookExchangeTests {
    func testReplacedDatabaseAndStaleSavedFileCannotAdvance() async throws {
        let a = try Peer("A")
        defer { a.clean() }
        let draft = try await a.store.prepareExchangeExport(account: a.account)
        _ = try await a.seed()
        do { try await a.store.confirmExchangeExport(draft, account: a.account); XCTFail() }
        catch BookExchangeError.stale {}
        let status = try await a.status()
        XCTAssertNil(status)
        let latest = try await a.store.prepareExchangeExport(account: a.account)
        // Synthetic file only. A different inode at the same path must not
        // accept the result of a previous document-picker session.
        let copy = try await a.store.exportSnapshot(directory: a.root)
        try FileManager.default.moveItem(at: a.location.original, to: a.root.appendingPathComponent("old.sqlite"))
        try FileManager.default.copyItem(at: copy, to: a.location.original)
        do { try await a.store.confirmExchangeExport(latest, account: a.account); XCTFail() }
        catch BookExchangeError.stale {}
    }

    func testConcurrentEditsRequireExactChoiceAndStayScopedToArchive() async throws {
        let a = try Peer("A"), b = try Peer("B")
        defer { a.clean(); b.clean() }
        let (work,_,_,_,_) = try await a.seed()
        try await b.receive(a.send())
        try await a.store.editWork(account: a.account, expected: work, title: "A-side", author: nil)
        try await b.store.editWork(account: b.account, expected: work, title: "B-side", author: nil)
        let reply = try await b.send()
        let review = try await a.preview(reply)
        let conflict = try XCTUnwrap(review.conflicts.first)
        XCTAssertEqual(conflict.kind, .work)
        do {
            _ = try await a.store.commitExchange(review, account: a.account, location: a.location,
                                                 choices: [conflict.id: .keepBothNotes])
            XCTFail()
        } catch BookExchangeError.unresolved {}
        do {
            _ = try await a.store.commitExchange(review, account: a.account, location: b.location,
                                                 choices: [conflict.id: .acceptPeer])
            XCTFail()
        } catch BookExchangeError.stale {}
        try await a.receive(reply, choice: .keepLocal)
        let back = try await a.send()
        XCTAssertEqual(back.count, 1)
        try await b.receive(back)
        let title = try await b.store.workByID(account: b.account, id: work.id)?.title
        XCTAssertEqual(title, "A-side")
        let logs = try await b.store.diagnostics(account: b.account)
        XCTAssertEqual(logs.first?.code, "EXCHANGE_APPLIED")
    }

    #if os(Linux)
    func testIndependentProcessReopensPeerAndReturnsOnlyChanges() async throws {
        let childKey = "BOOKLOG_SYNTHETIC_PEER"
        if let token = ProcessInfo.processInfo.environment[childKey] {
            let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            guard UUID(uuidString: token)?.uuidString == token, root.lastPathComponent == token,
                  root.deletingLastPathComponent().standardizedFileURL.path == FileManager.default.temporaryDirectory.standardizedFileURL.path
            else { throw BookExchangeError.invalidFile }
            let location = BookArchiveLocation(original: root.appendingPathComponent("test.sqlite"))
            let store = try ReedenStore(path: location.original.path, existingOnly: true)
            let data = try BoundedLocalFile.read(root.appendingPathComponent("in.booklogsync"), maxBytes: BookExchangeFile.maximumBytes)
            let plan = try await store.previewExchange(data, account: "B")
            _ = try await store.commitExchange(plan, account: "B", location: location, choices: [:], trustNewPair: true)
            if plan.turn == 1 { _ = try await store.createWork(account: "B", title: "Child added") }
            let reply = try await store.prepareExchangeExport(account: "B")
            try reply.data.write(to: root.appendingPathComponent("out-\(reply.turn).booklogsync"), options: .withoutOverwriting)
            try await store.confirmExchangeExport(reply, account: "B")
            return
        }
        let a = try Peer("A"), b = try Peer("B")
        defer { a.clean(); b.clean() }
        _ = try await a.seed()
        for expectedTurn in [2,4] {
            let sent = try await a.send()
            try sent.data.write(to: b.root.appendingPathComponent("in.booklogsync"), options: .atomic)
            let child = Process()
            child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0])
            child.currentDirectoryURL = b.root
            child.arguments = ["BookLogCoreTests.BookExchangeTests/testIndependentProcessReopensPeerAndReturnsOnlyChanges"]
            var environment = ProcessInfo.processInfo.environment
            environment[childKey] = b.root.lastPathComponent
            child.environment = environment
            child.standardOutput = FileHandle.nullDevice
            try child.run()
            child.waitUntilExit()
            XCTAssertEqual(child.terminationStatus, 0)
            let response = try Data(contentsOf: b.root.appendingPathComponent("out-\(expectedTurn).booklogsync"))
            let preview = try await a.store.previewExchange(response, account: a.account)
            XCTAssertEqual(preview.turn, expectedTurn)
            XCTAssertEqual(preview.differences.count, expectedTurn == 2 ? 1 : 0)
            XCTAssertEqual(preview.unchanged, 0)
            _ = try await a.store.commitExchange(preview, account: a.account, location: a.location, choices: [:])
        }
    }
    #endif
}

extension BookExchangeTests {
    func testLostFileCanBeSavedAgainWithoutAdvancingOrRecoveringDeletedText() async throws {
        let a = try Peer("A"), b = try Peer("B")
        defer { a.clean(); b.clean() }
        let (_, _, _, _, note) = try await a.seed()
        let first = try await a.send()
        let reopened = try ReedenStore(path: a.location.original.path)
        _ = try await reopened.createWork(account: a.account, title: "outside prior batch")
        let again = try await reopened.prepareExchangeExport(account: a.account, resend: true)
        XCTAssertEqual(first.data, again.data)
        try await reopened.confirmExchangeExport(again, account: a.account)
        let status = try await a.status()
        XCTAssertEqual(status?.turn, 1)
        try await b.receive(again)
        try await reopened.deletePersonalNote(account: a.account, expected: note)
        do { _ = try await reopened.prepareExchangeExport(account: a.account, resend: true); XCTFail() }
        catch BookExchangeError.cannotResend {}
        let back = try await b.send()
        try await a.receive(back)
        let third = try await a.send()
        XCTAssertEqual(third.count, 2)
        XCTAssertEqual(third.deletions, 1)
        let thirdCopy = try await a.store.prepareExchangeExport(account: a.account, resend: true)
        XCTAssertEqual(thirdCopy.data, third.data)
        XCTAssertFalse(String(decoding: thirdCopy.data, as: UTF8.self).contains("合成笔记"))
    }
}

extension BookExchangeTests {
    func testConcurrentRereadsAreNotMergedByOrdinalOrDay() async throws {
        let a = try Peer("A"), b = try Peer("B")
        defer { a.clean(); b.clean() }
        let (_, edition, first, _, _) = try await a.seed()
        try await a.store.closeRound(account: a.account, runID: first.id, day: "2026-01-02", state: .finished)
        try await b.receive(a.send())
        let left = try await a.store.startRound(account: a.account, editionID: edition.id, day: "2026-01-03")
        let right = try await b.store.startRound(account: b.account, editionID: edition.id, day: "2026-01-03")
        XCTAssertNotEqual(left.id, right.id)
        let before = try await a.status()
        let next = try await b.send()
        do { _ = try await a.preview(next); XCTFail() }
        catch BookExchangeError.parallelRounds {}
        let after = try await a.status()
        let history = try await a.store.rounds(account: a.account, editionID: edition.id)
        XCTAssertEqual(before, after)
        XCTAssertEqual(history.first?.id, left.id)
        XCTAssertEqual(history.count, 2)
    }

    func testPrivacyHoldInvalidatesOpenReviewAndActivePairing() async throws {
        let a = try Peer("A"), b = try Peer("B")
        defer { a.clean(); b.clean() }
        _ = try await a.seed()
        try await b.receive(a.send())
        _ = try await b.store.createWork(account: b.account, title: "new on B")
        let reply = try await b.send()
        let review = try await a.preview(reply)
        try await a.store.holdSource(account: a.account)
        do {
            _ = try await a.store.commitExchange(review, account: a.account, location: a.location, choices: [:])
            XCTFail()
        } catch BookExchangeError.held {}
        let receipt = try await a.store.receipt(account: a.account, resource: ExchangeCursor.resource)
        XCTAssertNil(receipt)
        XCTAssertEqual(try a.location.choices().count, 1)
    }
}

extension BookExchangeTests {
    func testManualParallelRoundReviewPreservesChildrenAcrossBothDevicesAndRollbackCopy() async throws {
        let a = try Peer("A"), b = try Peer("B")
        defer { a.clean(); b.clean() }
        let (_, edition, first, _, _) = try await a.seed()
        try await a.store.closeRound(account: a.account, runID: first.id, day: "2026-01-02", state: .finished)
        try await b.receive(a.send())
        let left = try await a.store.startRound(account: a.account, editionID: edition.id, day: "2026-01-03")
        let right = try await b.store.startRound(account: b.account, editionID: edition.id, day: "2026-01-03")
        try await a.store.addManualEntry(account: a.account, entry: .init(runID: left.id, day: "2026-01-03",
                                                                         zone: "Asia/Shanghai", seconds: 110))
        try await b.store.addManualEntry(account: b.account, entry: .init(runID: right.id, day: "2026-01-04",
                                                                         zone: "Asia/Shanghai", seconds: 220))
        try await a.store.setPosition(account: a.account, runID: left.id, expected: nil,
                                      value: .init(page: 5, chapter: "左侧"))
        try await b.store.setPosition(account: b.account, runID: right.id, expected: nil,
                                      value: .init(page: 7, chapter: "右侧"))
        let incoming = try await b.send()
        do { _ = try await a.preview(incoming); XCTFail() }
        catch BookExchangeError.parallelRounds {}
        let plan = try await a.store.reviewParallelExchange(incoming.data, account: a.account)
        XCTAssertEqual(plan.conflicts.count, 2)
        let merge = try XCTUnwrap(plan.conflicts.first(where: \.alignsRound))
        let bookmark = try XCTUnwrap(plan.conflicts.first { $0.kind == .position })
        XCTAssertTrue(merge.local?.contains("110") == true)
        XCTAssertTrue(merge.incoming?.contains("220") == true)
        do {
            _ = try await a.store.commitExchange(plan, account: a.account, location: a.location,
                choices: [merge.id: .keepLocal, bookmark.id: .acceptPeer])
            XCTFail("Implicit identity mapping")
        } catch BookExchangeError.unresolved {}
        let receipt = try await a.store.commitExchange(plan, account: a.account, location: a.location,
            choices: [merge.id: .acceptPeer, bookmark.id: .keepLocal])
        let original = try ReedenStore(path: a.location.databaseURL(id: XCTUnwrap(receipt.recoveryID)).path)
        let archived = try await original.rounds(account: a.account, editionID: edition.id)
        XCTAssertEqual(archived.first?.id, left.id)
        XCTAssertEqual(archived.first?.seconds, 110)
        let reply = try await a.send()
        try await b.receive(reply, choice: .acceptPeer)
        for peer in [a, b] {
            let rounds = try await peer.store.rounds(account: peer.account, editionID: edition.id)
            let position = try await peer.store.position(account: peer.account, runID: right.id)
            let report = try await peer.store.integrity(account: peer.account)
            XCTAssertTrue(report.healthy)
            XCTAssertEqual(rounds.count, 2)
            XCTAssertEqual(rounds.first?.id, right.id)
            XCTAssertEqual(rounds.first?.seconds, 330)
            XCTAssertEqual(rounds.first?.entryCount, 2)
            XCTAssertEqual(position?.page, 5)
        }
    }

    func testOverlappingDaysOrDifferentDatesCannotBeAligned() async throws {
        for sameStart in [true, false] {
            let a = try Peer("A"), b = try Peer("B")
            defer { a.clean(); b.clean() }
            let (_, edition, first, _, _) = try await a.seed()
            try await a.store.closeRound(account: a.account, runID: first.id, day: "2026-01-02", state: .finished)
            try await b.receive(a.send())
            let left = try await a.store.startRound(account: a.account, editionID: edition.id, day: "2026-01-03")
            let right = try await b.store.startRound(account: b.account, editionID: edition.id,
                                                       day: sameStart ? "2026-01-03" : "2026-01-04")
            if sameStart {
                for (peer, round) in [(a, left), (b, right)] {
                    try await peer.store.addManualEntry(account: peer.account, entry: .init(runID: round.id,
                        day: "2026-01-04", zone: "Asia/Shanghai", seconds: 100))
                }
            }
            let incoming = try await b.send()
            let before = try await a.status()
            do { _ = try await a.store.reviewParallelExchange(incoming.data, account: a.account); XCTFail() }
            catch BookExchangeError.parallelRounds {}
            let after = try await a.status()
            XCTAssertEqual(before, after)
            XCTAssertEqual(try a.location.choices().count, 1)
        }
    }
}

private extension ReedenStore {
    func fillNoteRowsToProjectionLimit(account: String, work: String) throws {
        try exec("""
            WITH RECURSIVE ids(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM ids WHERE i<49999)
            INSERT INTO personal_notes_v6(account,id,work_id,kind,title,body,created,modified,revision)
            SELECT ?,printf('00000000-0000-0000-0000-%012d',i),?,'note','Title','Body',
                   '2026-01-01T00:00:00Z','2026-01-02T00:00:00Z',1 FROM ids
            """, [account, work])
    }
}

extension BookExchangeTests {
    func testMergeRefusesToExceedRowBudgetEvenWhenPeerReceiptIsSmall() async throws {
        guard ProcessInfo.processInfo.environment["BOOKLOG_SCALE"] == "1" else {
            throw XCTSkip("Set BOOKLOG_SCALE=1 for the 50,000-row boundary")
        }
        let a = try Peer("A"), b = try Peer("B")
        defer { a.clean(); b.clean() }
        _ = try await a.store.createWork(account: "A", title: "Peer")
        let work = try await b.store.createWork(account: "B", title: "Local")
        try await b.store.fillNoteRowsToProjectionLimit(account: "B", work: work.id)
        let draft = try await a.send()
        let preview = try await b.preview(draft)
        XCTAssertEqual(preview.localRecordCount, BookExchangeFile.maximumRows)
        XCTAssertEqual(preview.inserted, 1)
        do {
            _ = try await b.store.commitExchange(preview, account: "B", location: b.location,
                                                 choices: [:], trustNewPair: true)
            XCTFail("Accepted a library that could no longer return a reply")
        } catch BookExchangeError.tooLarge {}
        let unchanged = try await b.status()
        XCTAssertNil(unchanged)
        XCTAssertEqual(try b.location.choices().count, 1)
        let works = try await b.store.works(account: "B")
        XCTAssertEqual(works.map(\.title), ["Local"])
    }
}

extension BookExchangeTests {
    func testReviewFiltersNeverHideOutstandingDecisionsOrChangeDeleteTotals() async throws {
        let a = try Peer("A"), b = try Peer("B")
        defer { a.clean(); b.clean() }
        let (work, _, _, entry, note) = try await a.seed()
        try await b.receive(a.send())
        try await b.store.deleteManualEntry(account: b.account, expected: entry)
        try await b.store.deletePersonalNote(account: b.account, expected: note)
        try await b.store.setFavorite(account: b.account, workID: work.id, enabled: false)
        _ = try await b.store.createWork(account: b.account, title: "新增作品")
        let draft = try await b.send()
        let preview = try await a.preview(draft)
        let one = preview.review(.all, decisions: [:], limit: 1)
        XCTAssertEqual(one.choices.count, 1)
        XCTAssertEqual(one.matchingChoices, 3)
        XCTAssertEqual(one.matchingAutomatic, 1)
        XCTAssertEqual(one.unresolved, 3)
        XCTAssertFalse(one.complete)
        let entryKey = "entry|" + entry.id
        let partial = preview.review(.notes, decisions: [entryKey: .acceptPeer])
        XCTAssertEqual(partial.choices.map(\.kind), [.note])
        XCTAssertEqual(partial.unresolved, 2)
        XCTAssertEqual(partial.deletions, 1)
        XCTAssertFalse(partial.complete)
        XCTAssertFalse(preview.review(.all, decisions: [entryKey: .keepBothNotes]).complete)
        let decisions = Dictionary(uniqueKeysWithValues: preview.conflicts.map {
            ($0.id, $0.kind == .note ? BookExchangeChoice.keepLocal : BookExchangeChoice.acceptPeer)
        })
        for filter in BookExchangeReviewFilter.allCases {
            let subset = preview.review(filter, decisions: decisions, limit: 1)
            XCTAssertTrue(subset.complete)
            XCTAssertEqual(subset.deletions, 2)
            XCTAssertEqual(subset.kept, 1)
            XCTAssertEqual(subset.applied, 3)
            if filter == .unresolved { XCTAssertTrue(subset.choices.isEmpty) }
            if filter == .selected || filter == .deletions { XCTAssertEqual(subset.matchingChoices, 3) }
            if filter == .history { XCTAssertEqual(subset.choices.map(\.kind), [.entry]) }
        }
        let result = try await a.store.commitExchange(preview, account: a.account, location: a.location, choices: decisions)
        XCTAssertEqual(result.applied, 3)
        XCTAssertEqual(result.kept, 1)
        let saved = try await a.store.personalNote(account: a.account, id: note.id)
        XCTAssertEqual(saved, note)
    }

    func testBatchLimitsSentKeysIndependentlyOfSmallPayloadAndRejectsUnrepresentableBaseline() throws {
        guard ProcessInfo.processInfo.environment["BOOKLOG_SCALE"] == "1" else {
            throw XCTSkip("Set BOOKLOG_SCALE=1 to exercise an almost-full 16 MiB cursor")
        }
        // Pure budget fixture: large reader-assigned identity strings and a
        // small update payload. No library is opened or persisted.
        let stamp = String(repeating: "x", count: 44)
        let suffix = String(repeating: "i", count: 991)
        let base = Dictionary(uniqueKeysWithValues: (0..<15_500).map {
            ("entry|" + String(format: "%05d", $0) + suffix, stamp)
        })
        let additions = (0..<4500).map { _ in
            ExchangeRecord(kind: .work, id: "local:" + UUID().uuidString, fields: ["Title", nil])
        }
        var local = Set(base.keys).union(additions.map(\.key))
        let packet = ExchangePacket(pair: UUID(), turn: 3, token: UUID(), replyTo: UUID(), changes: [])
        var batch = try ExchangeBatch(packet: packet, base: base, local: local)
        for row in additions { try batch.append(row) }
        let changes = try batch.orderedChanges()
        XCTAssertGreaterThan(changes.count, 0)
        XCTAssertGreaterThan(batch.deferredRecords, 0)
        XCTAssertEqual(changes.count + batch.deferredRecords, additions.count)
        let cursor = ExchangeCursor(pair: packet.pair, turn: packet.turn, token: packet.token, sent: true,
                                    stamps: batch.stamps, sentKeys: changes.map(\.key), replyTo: packet.replyTo,
                                    deferredRecords: batch.deferredRecords)
        let bytes = try BookExchangeFile.encode(cursor).count
        XCTAssertLessThanOrEqual(bytes, BookExchangeFile.maximumBytes)
        print("BOOK-CURSOR \(bytes) bytes, selected=\(changes.count), deferred=\(batch.deferredRecords)")
        for i in 0..<100 { local.insert("entry|extra\(i)" + suffix) }
        XCTAssertThrowsError(try ExchangeBatch(packet: packet, base: base, local: local)) {
            XCTAssertEqual($0 as? BookExchangeError, .tooLarge)
        }
    }
}

private extension ReedenStore {
    func fillLongEntryKeys(account: String, work: String) throws {
        try exec("""
            WITH RECURSIVE ids(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM ids WHERE i<157)
            INSERT INTO editions_v5(account,id,work_id,label)
            SELECT ?,printf('local:20000000-0000-0000-0000-%012d',i),?,'Paper' FROM ids
            """, [account, work])
        try exec("""
            WITH RECURSIVE ids(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM ids WHERE i<157)
            INSERT INTO runs_v5(account,id,edition_id,number,started,state)
            SELECT ?,printf('30000000-0000-0000-0000-%012d',i),
                printf('local:20000000-0000-0000-0000-%012d',i),1,'2026-01-01','active' FROM ids
            """, [account])
        try exec("""
            WITH RECURSIVE ids(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM ids WHERE i<15700)
            INSERT INTO manual_entries_v5(account,id,run_id,day,zone,seconds)
            SELECT ?,printf('%05d',i)||?,printf('30000000-0000-0000-0000-%012d',1+(i-1)/100),
                '2026-01-01','UTC',1 FROM ids
            """, [account, String(repeating: "x", count: 991)])
    }

    func addSyntheticReceiptWorks(account: String) throws {
        try exec("""
            WITH RECURSIVE ids(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM ids WHERE i<3000)
            INSERT INTO works_v5(account,id,title)
            SELECT ?,printf('local:00000000-0000-0000-0000-%012d',i),'Small' FROM ids
            """, [account])
    }
}

extension BookExchangeTests {
    func testTwoValidLibrariesCannotMergeIntoAnUnrepresentableFutureCursor() async throws {
        guard ProcessInfo.processInfo.environment["BOOKLOG_SCALE"] == "1" else {
            throw XCTSkip("Set BOOKLOG_SCALE=1 to exercise cross-device receipt capacity")
        }
        let a = try Peer("A"), b = try Peer("B")
        defer { a.clean(); b.clean() }
        try await a.store.addSyntheticReceiptWorks(account: a.account)
        let work = try await b.store.createWork(account: b.account, title: "B")
        try await b.store.fillLongEntryKeys(account: b.account, work: work.id)
        let independentlySendable = try await b.store.prepareExchangeExport(account: b.account)
        XCTAssertGreaterThan(independentlySendable.count, 0)
        XCTAssertGreaterThan(independentlySendable.deferredRecords, 0)
        let receipt = try await a.send()
        let plan = try await b.preview(receipt)
        XCTAssertGreaterThan(plan.localReceiptRoom, 0)
        XCTAssertEqual(plan.localRecordCount, 16015)
        XCTAssertEqual(plan.inserted, 3000)
        XCTAssertLessThan(plan.localRecordCount + plan.inserted, BookExchangeFile.maximumRows)
        do {
            _ = try await b.store.commitExchange(plan, account: b.account, location: b.location, choices: [:], trustNewPair: true)
            XCTFail("An accepted packet would have exhausted the next turn's receipt budget")
        } catch BookExchangeError.tooLarge {}
        XCTAssertEqual(try b.location.choices().count, 1)
        let status = try await b.status()
        let actual = try await b.store.localWorkCount(account: b.account)
        let seconds = try await b.store.manualSeconds(account: b.account)
        XCTAssertNil(status)
        XCTAssertEqual(actual, 1)
        XCTAssertEqual(seconds, 15700)
    }
}
