import XCTest
import CSQLite
@testable import FilmLogCore
import FilmLogUI

private extension FilmStore {
    func resolveCloud(_ conflict: FilmCloudConflict, acceptRemote: Bool) throws {
        try resolveCloud(reviewCloud(conflict, acceptRemote: acceptRemote))
    }
}

final class FilmCloudTests: XCTestCase {
    private let profile = FilmCloudShelf.profile

    private struct Side {
        let url: URL
        let store: FilmStore
        let local: String
        let grant: Data

        func step(_ data: Data? = nil, authorize: @escaping @Sendable () throws -> Void = {}) async throws -> Data? {
            try await FilmLogCloud.step(databaseURL: url, binding: grant, incoming: data, authorize: authorize)
        }

        func send(_ data: Data? = nil) async throws -> Data {
            let result = try await step(data)
            return try XCTUnwrap(result)
        }

        func expectIdle(_ data: Data? = nil) async throws {
            let result = try await step(data)
            XCTAssertNil(result)
        }
    }

    private func pair() async throws -> (Side, Side) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        let a = base.appendingPathComponent("a.sqlite"), b = base.appendingPathComponent("b.sqlite")
        let left = try FilmStore(url: a), right = try FilmStore(url: b)
        let local = try await FilmLogCloud.prepare(databaseURL: a)
        let other = try await FilmLogCloud.prepare(databaseURL: b)
        try await FilmLogCloud.pair(databaseURL: a, peer: other)
        try await FilmLogCloud.pair(databaseURL: b, peer: local)
        let one = try await Side(url: a, store: left, local: local, grant: FilmLogCloud.binding(databaseURL: a))
        let two = try await Side(url: b, store: right, local: other, grant: FilmLogCloud.binding(databaseURL: b))
        return local < other ? (one, two) : (two, one)
    }

    private func rejected(_ work: () async throws -> Void,
                          file: StaticString = #filePath, line: UInt = #line) async {
        do { try await work(); XCTFail("expected rejection", file: file, line: line) } catch {}
    }

    func testTwoWayDeltasEpisodeDiaryPersonalArchiveAndNoProviderLeak() async throws {
        let (a, b) = try await pair()
        let show = try CatalogItem.manual(title: "Synthetic", kind: .series)
        let film = try CatalogItem(source: .tmdbMovie, externalID: "87", title: "Demo", kind: .movie)
        let left = try await a.store.save(item: show, status: .watching, profile: profile)
        let right = try await b.store.save(item: film, status: .planned, profile: profile)
        try await a.store.addLocalEpisode(work: left.id, profile: profile, season: 1, number: 2, title: "Offline")
        let episodes = try await a.store.allSeasons(profile: profile)
        let ep = try XCTUnwrap(episodes.first?.episodes.first)
        try await a.store.recordEpisodeWatch(work: left.id, episode: ep.id, profile: profile,
                                             watchedAt: Date(timeIntervalSince1970: 700), diary: "Synthetic diary")
        var personal = try await a.store.personalArchive(profile: profile)
        personal.notes[left.id] = PersonalNote(rating: 7, review: "Synthetic", tags: ["demo"], favorite: true)
        personal.collections = [FilmCollection(name: "List", works: [left.id])]
        try await a.store.savePersonalArchive(personal, profile: profile, expectedRevision: personal.revision)
        let source = Source(.simkl, connection: UUID(), profile: profile)
        _ = try await b.store.ingest([WatchEvent(source: source, externalID: "private-simkl-event",
                                                target: Target(work: right.id), watchedAt: nil, observedSeconds: nil)])
        try await b.store.recordMovieWatch(entryID: right.id, profile: profile, watchedAt: Date(timeIntervalSince1970: 500))
        try await a.store.save(item: film, status: .completed, profile: UUID())
        try await b.expectIdle()
        let first = try await a.send()
        XCTAssertEqual(try FilmCloudFrame.read(first).rows.count, 5)
        let reply = try await b.send(first)
        XCTAssertEqual(try FilmCloudFrame.read(reply).rows.count, 2)
        let text = String(decoding: reply, as: UTF8.self)
        for forbidden in [source.connection.uuidString, profile.uuidString, "private-simkl-event", "simkl", "connection"] {
            XCTAssertFalse(text.contains(forbidden))
        }
        let receipt = try await a.send(reply)
        XCTAssertTrue(try FilmCloudFrame.read(receipt).receipt)
        try await b.expectIdle(receipt)
        try await a.expectIdle(receipt)
        let watches = try await a.store.events(profile: profile)
        XCTAssertEqual(watches.count, 2)
        let other = try await b.store.library(profile: profile)
        let copy = try XCTUnwrap(other.first(where: { $0.item == show }))
        XCTAssertNotEqual(copy.id, left.id)
        let archive = try await b.store.personalArchive(profile: profile)
        XCTAssertEqual(archive.collections.first?.works, [copy.id])
        XCTAssertEqual(archive.notes[copy.id], personal.notes[left.id])
        let seasons = try await b.store.allSeasons(profile: profile)
        let events = try await b.store.events(profile: profile)
        XCTAssertEqual(events.first(where: { $0.diary != nil })?.target.episode, seasons.first?.episodes.first?.id)
        try await b.store.save(item: show, status: .completed, profile: profile)
        let delta = try await b.send(receipt)
        XCTAssertEqual(try FilmCloudFrame.read(delta).rows, [.work(show, .completed)])
        let confirmed = try await a.send(delta)
        try await b.expectIdle(confirmed)
        let changes = try await a.store.library(profile: profile)
        XCTAssertEqual(changes.first(where: { $0.id == left.id })?.status, .completed)
    }

    func testLostPutLostReceiptStaleReplayMissingAndReauthorization() async throws {
        let (a, b) = try await pair()
        let first = try await a.send()
        let retry = try await a.send()
        XCTAssertEqual(first, retry)
        let valid = try await FilmLogCloud.validateOutgoing(databaseURL: a.url, binding: a.grant, data: first)
        XCTAssertTrue(valid)
        let rotated = try await FilmLogCloud.binding(databaseURL: a.url)
        XCTAssertNotEqual(a.grant, rotated)
        let old = try await FilmLogCloud.validate(databaseURL: a.url, binding: a.grant)
        let moved = try await FilmLogCloud.validateOutgoing(databaseURL: a.url, binding: rotated, data: first)
        XCTAssertFalse(old)
        XCTAssertFalse(moved)
        await rejected { _ = try await a.step() }
        let reconnected = Side(url: a.url, store: a.store, local: a.local, grant: rotated)
        await rejected { _ = try await reconnected.step() }
        try await reconnected.expectIdle(first)
        await rejected { _ = try await reconnected.step() }
        let ack = try await b.send(first)
        let retried = try await b.send(first)
        XCTAssertEqual(ack, retried)
        try await reconnected.expectIdle(ack)
        try await b.expectIdle(ack)
        await rejected { _ = try await reconnected.step(first) }
        await rejected { _ = try await b.step(first) }
        await rejected { _ = try await b.step() }
        try await FilmLogCloud.unpair(databaseURL: b.url, localID: b.local)
        let revoked = try await FilmLogCloud.validate(databaseURL: b.url, binding: b.grant)
        XCTAssertFalse(revoked)
        let count = try await FilmLogCloud.conflictCount(databaseURL: b.url)
        XCTAssertEqual(count, 0)
        await rejected { _ = try await b.step(ack) }
        let replacement = try await FilmLogCloud.prepare(databaseURL: b.url)
        XCTAssertNotEqual(replacement, b.local)
        await rejected { try await FilmLogCloud.pair(databaseURL: b.url, peer: replacement) }
    }

    private final class Gate: @unchecked Sendable {
        private var calls = 0
        private let lock = NSLock()
        func check() throws {
            lock.lock()
            defer { lock.unlock() }
            calls += 1
            if calls == 3 { throw CancellationError() }
        }
    }

    func testRevocationBeforeCommitRollsBackBothStoresAndAllowsRetry() async throws {
        let (a, b) = try await pair()
        try await a.store.save(item: .manual(title: "Pending", kind: .movie), status: .planned, profile: profile)
        let packet = try await a.send()
        let gate = Gate()
        await rejected { _ = try await b.step(packet) { try gate.check() } }
        let untouched = try await b.store.library(profile: profile)
        let progress = try await b.store.cloudStatus()
        XCTAssertTrue(untouched.isEmpty)
        XCTAssertEqual(progress?.received, 0)
        XCTAssertEqual(progress?.waiting, false)
        _ = try await b.send(packet)
        let committed = try await b.store.library(profile: profile)
        XCTAssertEqual(committed.count, 1)
    }

    func testConflictReviewBothChoicesAndStalePreview() async throws {
        for accept in [false, true] {
            let (a, b) = try await pair()
            let item = try CatalogItem(source: .tmdbMovie, externalID: "1", title: "Demo", kind: .movie)
            try await a.store.save(item: item, status: .watching, profile: profile)
            try await b.store.save(item: item, status: .planned, profile: profile)
            let data = try await a.send()
            let receipt = try await b.send(data)
            try await a.expectIdle(receipt)
            let initial = try await b.store.cloudStatus()
            let pending = try await FilmLogCloud.conflictCount(databaseURL: b.url)
            XCTAssertEqual(pending, 1)
            let review = try XCTUnwrap(initial?.conflicts.first)
            XCTAssertEqual(review.local, .work(item, .planned))
            XCTAssertEqual(review.remote, .work(item, .watching))
            try await b.store.save(item: item, status: .paused, profile: profile)
            await rejected { try await b.store.resolveCloud(review, acceptRemote: accept) }
            let refreshed = try await b.store.cloudStatus()
            try await b.store.resolveCloud(XCTUnwrap(refreshed?.conflicts.first), acceptRemote: accept)
            if accept { try await b.expectIdle(receipt) }
            else {
                let data = try await b.send(receipt)
                let ack = try await a.send(data)
                try await b.expectIdle(ack)
            }
            for side in [a, b] {
                let works = try await side.store.library(profile: profile)
                let status = try await side.store.cloudStatus()
                XCTAssertEqual(works.first?.status, accept ? .watching : .paused)
                XCTAssertEqual(status?.conflicts.count, 0)
            }
        }
    }

    func testSimklPreviewMustBeRecomputedAfterCloudWrite() async throws {
        let (a, b) = try await pair()
        let item = try CatalogItem(source: .tmdbMovie, externalID: "7", title: "Synthetic title", kind: .movie)
        try await a.store.save(item: item, status: .paused, profile: profile)
        let activity = try JSONDecoder().decode(SimklActivity.self, from: Data(#"{"movies":{},"tv_shows":{},"anime":{}}"#.utf8))
        let batch = SimklBatch(account: 10, position: activity, prior: nil,
                               items: [.init(title: item, status: .completed)], parts: 1, received: 1, skipped: 0, removals: false)
        let before = try await b.store.previewSimkl(batch, profile: profile)
        XCTAssertEqual(before.additions.count, 1)
        let first = try await a.send()
        let receipt = try await b.send(first)
        XCTAssertTrue(try FilmCloudFrame.read(receipt).receipt)
        await rejected {
            _ = try await b.store.commitSimkl(before, profile: profile, account: 10, selectedChanges: [], allowSkipping: false)
        }
        let after = try await b.store.previewSimkl(batch, profile: profile)
        XCTAssertTrue(after.additions.isEmpty)
        XCTAssertEqual(Array(after.originalStatuses.values), [.paused])
    }

    func testConcurrentETagRaceRebasesDifferentLocalEdits() async throws {
        let (a, b) = try await pair()
        let hello = try await a.send()
        let ack = try await b.send(hello)
        try await a.expectIdle(ack)
        try await b.expectIdle(ack)
        try await a.store.save(item: .manual(title: "A", kind: .movie), status: .planned, profile: profile)
        try await b.store.save(item: .manual(title: "B", kind: .movie), status: .planned, profile: profile)
        let winningPUT = try await a.send(ack)
        let rejectedPUT = try await b.send(ack)
        let rebased = try await b.send(winningPUT)
        XCTAssertNotEqual(try FilmCloudFrame.read(rejectedPUT).id, try FilmCloudFrame.read(rebased).id)
        let obsolete = try await FilmLogCloud.validateOutgoing(databaseURL: b.url, binding: b.grant, data: rejectedPUT)
        XCTAssertFalse(obsolete)
        let receipt = try await a.send(rebased)
        try await b.expectIdle(receipt)
        try await a.expectIdle(receipt)
        for side in [a, b] {
            let works = try await side.store.library(profile: profile)
            XCTAssertEqual(works.map(\.item.title).sorted(), ["A", "B"])
        }
    }

    func testBlankRestoreRequiresUnpairAndBackupExcludesPairing() async throws {
        let (a, b) = try await pair()
        try await a.store.save(item: .manual(title: "Backup", kind: .movie), status: .completed, profile: profile)
        let backup = a.url.appendingPathExtension("backup")
        try await a.store.backup(to: backup)
        let bytes = try Data(contentsOf: backup)
        XCTAssertNil(bytes.range(of: Data(a.local.utf8)))
        XCTAssertNil(bytes.range(of: Data(b.local.utf8)))
        let plan = try FilmRestorePlan(bytes: bytes, profile: profile)
        await rejected { try await b.store.restoreIntoEmptyArchive(plan, profile: profile) }
        try await FilmLogCloud.unpair(databaseURL: b.url, localID: b.local)
        try await b.store.restoreIntoEmptyArchive(plan, profile: profile)
        let restored = try await b.store.library(profile: profile)
        XCTAssertEqual(restored.map(\.item.title), ["Backup"])
        await rejected { _ = try await b.step() }
    }

    func testMalformedWrongPeerMissingReferencesAndOversizeCannotAdvance() async throws {
        let (a, b) = try await pair()
        let first = try await a.send()
        let header = try FilmCloudFrame.read(first)
        func packet(_ rows: [FilmCloudRow], from: UUID? = nil, sequence: Int = 1) throws -> Data {
            try FilmCloudFrame(format: header.format, from: from ?? header.from, to: header.to, id: header.id,
                               sequence: sequence, acknowledges: nil, receipt: false, rows: rows).encoded()
        }
        let movie = try CatalogItem.manual(title: "Example", kind: .movie)
        let row = FilmCloudRow.work(movie, .planned)
        for data in try [packet([row, row]), packet([row], from: UUID()), packet([row], sequence: 2),
                         packet([row, .note(work: movie.id, value: .init(rating: 12))]),
                         packet([.collection(id: UUID(), name: "Bad", works: [movie.id])]),
                         first + Data(" ".utf8), Data(repeating: 32, count: 8_000_001)] {
            await rejected { _ = try await b.step(data) }
        }
        let entries = try await b.store.library(profile: profile)
        XCTAssertTrue(entries.isEmpty)
        _ = try await b.send(first)
    }

    func testRowPagingAndEditsDuringFlightDoNotLoseChanges() async throws {
        let (a, b) = try await pair()
        let movie = try CatalogItem.manual(title: "Example", kind: .movie)
        let item = try await a.store.save(item: movie, status: .watching, profile: profile)
        let events = try (0..<270).map { seconds in
            try WatchEvent(source: FilmCloudShelf.source, externalID: UUID().uuidString, target: Target(work: item.id),
                           watchedAt: Date(timeIntervalSince1970: Double(seconds)), observedSeconds: seconds)
        }
        _ = try await a.store.ingest(events)
        let first = try await a.send()
        XCTAssertEqual(try FilmCloudFrame.read(first).rows.count, 256)
        try await a.store.save(item: movie, status: .completed, profile: profile)
        let receipt = try await b.send(first)
        let second = try await a.send(receipt)
        XCTAssertEqual(try FilmCloudFrame.read(second).rows.count, 16)
        let next = try await b.send(second)
        try await a.expectIdle(next)
        try await b.expectIdle(next)
        let saved = try await b.store.events(profile: profile)
        XCTAssertEqual(Set(saved.map(\.externalID)), Set(events.map(\.externalID)))
        let copied = try await b.store.library(profile: profile)
        XCTAssertEqual(copied.first?.status, .completed)
    }

    func testReviewDoesNotModifyEitherStoreAndGrantChangeInvalidatesChoice() async throws {
        let (a, b) = try await pair()
        let item = try CatalogItem.manual(title: "Review", kind: .movie)
        try await a.store.save(item: item, status: .completed, profile: profile)
        try await b.store.save(item: item, status: .planned, profile: profile)
        let data = try await a.send()
        let reply = try await b.send(data)
        let pending = try await b.store.cloudStatus()
        let conflict = try XCTUnwrap(pending?.conflicts.first)
        XCTAssertEqual(pending?.pendingBytes, reply.count)
        let before = try sidecar(b) { try value($0, "SELECT payload FROM pairing") }
        let choice = try await b.store.reviewCloud(conflict, acceptRemote: true)
        XCTAssertTrue(choice.retired.isEmpty)
        XCTAssertEqual(try sidecar(b) { try value($0, "SELECT payload FROM pairing") }, before)
        _ = try await FilmLogCloud.binding(databaseURL: b.url)
        await rejected { try await b.store.resolveCloud(choice) }
        let unchanged = try await b.store.library(profile: profile)
        XCTAssertEqual(unchanged.first?.status, .planned)
        let current = try await b.store.cloudStatus()
        let updated = try await b.store.reviewCloud(XCTUnwrap(current?.conflicts.first), acceptRemote: false)
        try await b.store.resolveCloud(updated)
        let reviewed = try await b.store.cloudStatus()
        XCTAssertEqual(reviewed?.recoveryCount, 1)
        XCTAssertEqual(reviewed?.recoveryBytes, try FilmCloudState.data(conflict.remote).count)
        XCTAssertEqual(reviewed?.previous?.remote, conflict.remote)
        await rejected { try await b.store.resolveCloud(updated) }
    }

    func testChangedLocalValueAfterChoiceDoesNotLoseRemoteAlternative() async throws {
        let (a, b) = try await pair()
        let item = try CatalogItem.manual(title: "Review", kind: .movie)
        try await a.store.save(item: item, status: .completed, profile: profile)
        try await b.store.save(item: item, status: .planned, profile: profile)
        let data = try await a.send()
        _ = try await b.send(data)
        let pending = try await b.store.cloudStatus()
        let conflict = try XCTUnwrap(pending?.conflicts.first)
        let review = try await b.store.reviewCloud(conflict, acceptRemote: true)
        let writer = try FilmStore(url: b.url)
        try await writer.save(item: item, status: .paused, profile: profile)
        await rejected { try await b.store.resolveCloud(review) }
        let current = try await b.store.cloudStatus()
        XCTAssertEqual(current?.conflicts.first?.local, .work(item, .paused))
        XCTAssertEqual(current?.conflicts.first?.remote, conflict.remote)
        XCTAssertEqual(current?.recoveryCount, 0)
    }

    func testRecoverDisplacedVersionAfterResolutionAndRepeatSync() async throws {
        let (a, b) = try await pair()
        let item = try CatalogItem.manual(title: "Demo", kind: .movie)
        try await a.store.save(item: item, status: .planned, profile: profile)
        try await b.store.save(item: item, status: .completed, profile: profile)
        let first = try await a.send()
        let receipt = try await b.send(first)
        try await a.expectIdle(receipt)
        let preview = try await b.store.cloudStatus()
        try await b.store.resolveCloud(XCTUnwrap(preview?.conflicts.first), acceptRemote: true)
        let selected = try await b.store.cloudStatus()
        let previous = try XCTUnwrap(selected?.previous)
        XCTAssertEqual(previous.remote, .work(item, .completed))
        XCTAssertEqual(previous.local, .work(item, .planned))
        try await b.store.resolveCloud(previous, acceptRemote: true)
        await rejected { try await b.store.resolveCloud(previous, acceptRemote: true) }
        let change = try await b.send(receipt)
        let ack = try await a.send(change)
        try await b.expectIdle(ack)
        let updated = try await a.store.library(profile: profile)
        XCTAssertEqual(updated.first?.status, .completed)
    }

    func testStaleResetCannotRemoveAnotherPairAndSuccessfulRevocationNotifies() async throws {
        let (a, b) = try await pair()
        let state = try await b.store.cloudStatus()
        let expected = try XCTUnwrap(state)
        let first = try await a.send()
        _ = try await b.send(first)
        await rejected { try await b.store.unpairCloud(localID: expected.local, expected: expected) }
        let revoked = expectation(description: "committed local revocation")
        let name = await FilmLogCloud.pairingRevoked
        let observer = NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { note in
            if note.object as? URL == b.url { revoked.fulfill() }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        try await FilmLogCloud.unpair(databaseURL: b.url, localID: b.local)
        await fulfillment(of: [revoked], timeout: 1)
        try await FilmLogCloud.pair(databaseURL: b.url, peer: a.local)
        await rejected { try await FilmLogCloud.unpair(databaseURL: b.url, localID: b.local) }
        let updated = try await b.store.cloudStatus()
        XCTAssertEqual(updated?.peer?.uuidString, a.local)
    }

    func testEmptyInterruptedSidecarAndMissingArchiveNeverAuthorizeSilently() async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sidecar = file.appendingPathExtension("cloud.sqlite")
        defer {
            try? FileManager.default.removeItem(at: sidecar)
            try? FileManager.default.removeItem(at: file)
        }
        await rejected { _ = try await FilmLogCloud.prepare(databaseURL: file) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: file.path))
        let store = try FilmStore(url: file)
        try Data().write(to: sidecar)
        let empty = try await store.cloudStatus()
        XCTAssertNil(empty)
        await rejected { _ = try await FilmLogCloud.binding(databaseURL: file) }
        let code = try await FilmLogCloud.prepare(databaseURL: file)
        let ready = try await store.cloudStatus()
        XCTAssertEqual(ready?.local.uuidString, code)
        XCTAssertNil(ready?.peer)
    }

    func testObservedAndIdleCheckpointsStillHonorRevocationAndMissingRemote() async throws {
        let (a, b) = try await pair()
        let item = try CatalogItem.manual(title: "Gate", kind: .movie)
        try await a.store.save(item: item, status: .planned, profile: profile)
        let data = try await a.send()
        try await a.expectIdle(data)
        let observed = try sidecar(a) { try value($0, "SELECT payload FROM pairing") }
        let gate = Gate()
        await rejected { _ = try await a.step(data) { try gate.check() } }
        await rejected { _ = try await a.step(nil) }
        XCTAssertEqual(try sidecar(a) { try value($0, "SELECT payload FROM pairing") }, observed)
        let ack = try await b.send(data)
        try await a.expectIdle(ack)
        let idle = try sidecar(a) { try value($0, "SELECT payload FROM pairing") }
        let next = Gate()
        await rejected { _ = try await a.step(ack) { try next.check() } }
        await rejected { _ = try await a.step(nil) }
        XCTAssertEqual(try sidecar(a) { try value($0, "SELECT payload FROM pairing") }, idle)
        _ = try await FilmLogCloud.binding(databaseURL: a.url)
        await rejected { _ = try await a.step(ack) }
    }

    func testScheduledOpenRefusesFileSymlinks() async throws {
        let (a, _) = try await pair()
        let link = a.url.deletingLastPathComponent().appendingPathComponent("alias.sqlite")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: a.url)
        XCTAssertThrowsError(try FilmStore(cloudDatabaseURL: link))
        let valid = try await FilmLogCloud.validate(databaseURL: a.url, binding: a.grant)
        XCTAssertTrue(valid)
    }

    func testPacketByteLimitSplitsBeforeRowLimitAndLostReceiptResumesOnReopen() async throws {
        let (a, b) = try await pair()
        let item = try CatalogItem.manual(title: "Boundary", kind: .movie)
        let entry = try await a.store.save(item: item, status: .planned, profile: profile)
        let diary = String(repeating: "s", count: 32_768)
        let watches = try (0..<255).map { i in
            try WatchEvent(source: FilmCloudShelf.source, externalID: UUID().uuidString, target: Target(work: entry.id),
                           watchedAt: nil, observedSeconds: i, diary: diary)
        }
        _ = try await a.store.ingest(watches)
        let first = try await a.send()
        let count = try FilmCloudFrame.read(first).rows.count
        XCTAssertLessThan(count, FilmCloudFrame.maxRows)
        XCTAssertGreaterThan(first.count, 7_950_000)
        XCTAssertLessThanOrEqual(first.count, FilmCloudFrame.limit)
        try await a.expectIdle(first)
        try await a.expectIdle(first)
        let lost = try await b.send(first)
        let repeated = try await b.send(first)
        XCTAssertEqual(repeated, lost)
        let reopened = try FilmStore(cloudDatabaseURL: a.url)
        let (part, _, _) = try await reopened.cloudStep(binding: a.grant, incoming: repeated, authorize: {})
        let last = try XCTUnwrap(part)
        let remainder = try FilmCloudFrame.read(last).rows.count
        XCTAssertEqual(count + remainder, 256)
        let confirmed = try await b.send(last)
        try await a.expectIdle(confirmed)
        let actual = try await b.store.events(profile: profile)
        let durations = Dictionary(uniqueKeysWithValues: watches.map { ($0.externalID, $0.observedSeconds) })
        XCTAssertTrue(actual.allSatisfy { (durations[$0.externalID] ?? nil) == $0.observedSeconds })
        XCTAssertEqual(actual.count, watches.count)
        XCTAssertEqual(Set(actual.map(\.externalID)), Set(watches.map(\.externalID)))
        XCTAssertTrue(actual.allSatisfy { $0.diary == diary && $0.watchedAt == nil })
        print("FilmCloud-byteLimit first=\(first.count) rows=\(count) remainder=\(remainder)")
    }

    func testLargeArchiveIdleAndRetry() async throws {
        let (a, b) = try await pair()
        let movie = try CatalogItem.manual(title: "Scale", kind: .movie)
        let item = try await a.store.save(item: movie, status: .planned, profile: profile)
        let note = String(repeating: "example", count: 100)
        let input = try (0..<2048).map { n in
            try WatchEvent(source: FilmCloudShelf.source, externalID: UUID().uuidString, target: Target(work: item.id),
                           watchedAt: Date(timeIntervalSince1970: Double(n)), observedSeconds: n, diary: note)
        }
        _ = try await a.store.ingest(input)
        let start = Date()
        var part = try await a.send()
        let prepared = Date()
        try await a.expectIdle(part)
        try await a.expectIdle(part)
        let retried = Date()
        var finished: Data?
        for _ in 0..<10 {
            let receipt = try await b.send(part)
            if let next = try await a.step(receipt) { part = next }
            else { finished = receipt; break }
        }
        let ack = try XCTUnwrap(finished)
        let copied = try await b.store.events(profile: profile)
        XCTAssertEqual(copied.count, input.count)
        let exchanged = Date()
        for _ in 0..<3 { try await a.expectIdle(ack) }
        let end = Date()
        print("FilmCloud-2048 prepare=\(prepared.timeIntervalSince(start)) wait2=\(retried.timeIntervalSince(prepared)) transfer=\(exchanged.timeIntervalSince(retried)) idle3=\(end.timeIntervalSince(exchanged))")
        try await a.store.save(item: movie, status: .watching, profile: profile)
        let delta = try await a.send(ack)
        XCTAssertEqual(try FilmCloudFrame.read(delta).rows, [.work(movie, .watching)])
    }

    private func sidecar<T>(_ side: Side, _ body: (OpaquePointer) throws -> T) throws -> T {
        var h: OpaquePointer?
        let file = side.url.appendingPathExtension("cloud.sqlite")
        guard sqlite3_open_v2(file.path, &h, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK,
              let db = h else { throw FilmError.invalid }
        defer { sqlite3_close(db) }
        return try body(db)
    }

    private func sql(_ db: OpaquePointer, _ query: String) throws {
        guard sqlite3_exec(db, query, nil, nil, nil) == SQLITE_OK else { throw FilmError.invalid }
    }

    private func value(_ db: OpaquePointer, _ query: String) throws -> Data {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &s, nil) == SQLITE_OK, let stmt = s else { throw FilmError.invalid }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW, let ptr = sqlite3_column_blob(stmt, 0) else { throw FilmError.invalid }
        return Data(bytes: ptr, count: Int(sqlite3_column_bytes(stmt, 0)))
    }

    func testVersionOneLedgerUpgradeIsTransactionalAndResumesWithSameBinding() async throws {
        let (a, b) = try await pair()
        let movie = try CatalogItem.manual(title: "Upgrade", kind: .movie)
        try await a.store.save(item: movie, status: .watching, profile: profile)
        let data = try await a.send()
        let receipt = try await b.send(data)
        try await a.expectIdle(receipt)
        // Simulate an existing v1 sidecar, including a confirmed baseline.
        let legacy = try sidecar(a) { db -> Data in
            let payload = try value(db, "SELECT payload FROM pairing")
            var state = try JSONDecoder().decode(FilmCloudControl.self, from: payload).state
            state.checkpoint = nil
            let row = try JSONDecoder().decode(FilmCloudRow.self, from: value(db, "SELECT payload FROM baseline"))
            state.agreed[row.key] = row
            let bytes = try FilmCloudState.data(state)
            let hex = bytes.map { String(format: "%02x", $0) }.joined()
            try sql(db, "DROP TABLE baseline; PRAGMA user_version=0; UPDATE pairing SET payload=x'\(hex)'")
            return bytes
        }
        let valid = try await FilmLogCloud.validate(databaseURL: a.url, binding: a.grant)
        XCTAssertTrue(valid)
        let gate = Gate()
        await rejected { _ = try await a.step(receipt) { try gate.check() } }
        try sidecar(a) { db in
            XCTAssertEqual(try value(db, "PRAGMA user_version"), Data("0".utf8))
            XCTAssertEqual(try value(db, "SELECT payload FROM pairing"), legacy)
        }
        try await a.expectIdle(receipt)
        try sidecar(a) { db in
            XCTAssertEqual(try value(db, "PRAGMA user_version"), Data("2".utf8))
            XCTAssertEqual(try value(db, "SELECT count(*) FROM baseline"), Data("1".utf8))
            let bytes = try value(db, "SELECT payload FROM pairing")
            XCTAssertThrowsError(try JSONDecoder().decode(FilmCloudState.self, from: bytes))
            XCTAssertNotNil(try JSONDecoder().decode(FilmCloudControl.self, from: bytes).state.checkpoint)
        }
        let other = try CatalogItem.manual(title: "New", kind: .series)
        try await a.store.save(item: other, status: .planned, profile: profile)
        let packet = try await a.send(receipt)
        XCTAssertEqual(try FilmCloudFrame.read(packet).rows, [.work(other, .planned)])
        try await FilmLogCloud.unpair(databaseURL: a.url, localID: a.local)
        try sidecar(a) { db in
            XCTAssertEqual(try value(db, "SELECT count(*) FROM baseline"), Data("0".utf8))
        }
    }

    func testUnknownSidecarSchemaAndWrongBaselineCannotClaimSuccess() async throws {
        let (a, b) = try await pair()
        let movie = try CatalogItem.manual(title: "Example", kind: .movie)
        try await a.store.save(item: movie, status: .planned, profile: profile)
        let first = try await a.send()
        let ack = try await b.send(first)
        try await a.expectIdle(ack)
        try sidecar(a) { db in try sql(db, "CREATE TABLE foreign_state(value TEXT)") }
        let invalid = try await FilmLogCloud.validate(databaseURL: a.url, binding: a.grant)
        XCTAssertFalse(invalid)
        await rejected { _ = try await a.step(ack) }
        try sidecar(a) { db in
            try sql(db, "DROP TABLE foreign_state; UPDATE baseline SET payload=x'3031'")
        }
        try await a.store.save(item: movie, status: .watching, profile: profile)
        await rejected { _ = try await a.step(ack) }
        let entries = try await a.store.library(profile: profile)
        XCTAssertEqual(entries.first?.status, .watching)
    }

    func testTransportOnlyStepsDoNotLoadBusinessRowsOrBaseline() throws {
        let stamp = FilmCloudStamp(header: Data([1]), size: 1, modified: Date(timeIntervalSince1970: 1))
        var state = FilmCloudState(archive: 1)
        let local = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
        let peer = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
        state.local = local
        state.peer = peer
        state.nonce = UUID()
        func unavailable(_ rows: [FilmCloudRow]) throws -> FilmCloudShelf { throw FilmError.storage("unexpected read") }
        func persist(_ shelf: FilmCloudShelf) throws { throw FilmError.storage("unexpected write") }
        func scan(_ key: String?, _ emit: (FilmCloudRow) throws -> Bool) throws { throw FilmError.storage("unexpected scan") }
        func baseline(_ id: String) throws -> FilmCloudRow? { throw FilmError.storage("unexpected lookup") }
        let (first, _) = try state.step(incoming: nil, stamp: stamp, load: unavailable,
                                        persist: persist, scan: { _,_ in }, baseline: baseline)
        let bytes = try XCTUnwrap(first)
        let original = try FilmCloudFrame.read(bytes)
        let (retry, _) = try state.step(incoming: nil, stamp: stamp, load: unavailable, persist: persist, scan: scan, baseline: baseline)
        XCTAssertEqual(retry, bytes)
        for _ in 0..<2 {
            let (reply, _) = try state.step(incoming: bytes, stamp: nil, load: unavailable, persist: persist, scan: scan, baseline: baseline)
            XCTAssertNil(reply)
        }
        let receipt = try FilmCloudFrame(format: original.format, from: peer, to: local, id: UUID(),
                                         sequence: 0, acknowledges: original.id, receipt: true, rows: []).encoded()
        for _ in 0..<2 {
            let (reply, _) = try state.step(incoming: receipt, stamp: stamp, load: unavailable, persist: persist, scan: scan, baseline: baseline)
            XCTAssertNil(reply)
        }
        XCTAssertThrowsError(try state.step(incoming: receipt, stamp: nil, load: unavailable, persist: persist, scan: scan, baseline: baseline))
        let changed = FilmCloudStamp(header: Data([2]), size: stamp.size, modified: stamp.modified)
        XCTAssertThrowsError(try state.step(incoming: receipt, stamp: changed, load: unavailable, persist: persist, scan: scan, baseline: baseline))
        XCTAssertThrowsError(try state.step(incoming: nil, stamp: stamp, load: unavailable, persist: persist, scan: scan, baseline: baseline))
    }

    func testMatchingNewRemoteValueDoesNotDiscardUnreviewedAlternative() async throws {
        let (a, b) = try await pair()
        let work = try CatalogItem.manual(title: "Demo", kind: .movie)
        try await a.store.save(item: work, status: .watching, profile: profile)
        try await b.store.save(item: work, status: .planned, profile: profile)
        let first = try await a.send()
        let receipt = try await b.send(first)
        try await a.store.save(item: work, status: .planned, profile: profile)
        let next = try await a.send(receipt)
        await rejected { _ = try await b.step(next) }
        let before = try await b.store.cloudStatus()
        let item = try XCTUnwrap(before?.conflicts.first)
        XCTAssertEqual(item.remote, .work(work, .watching))
        try await b.store.resolveCloud(item, acceptRemote: false)
        _ = try await b.send(next)
        let after = try await b.store.cloudStatus()
        XCTAssertTrue(after?.conflicts.isEmpty == true)
        XCTAssertEqual(after?.previous?.remote, .work(work, .watching))
    }

    func testTenRecentChoicesSurviveReopeningAndResetIsRevisionChecked() async throws {
        let (a, b) = try await pair()
        for i in 1...12 {
            let item = try CatalogItem(source: .tmdbMovie, externalID: String(i), title: "Film \(i)", kind: .movie)
            try await a.store.save(item: item, status: .completed, profile: profile)
            try await b.store.save(item: item, status: .paused, profile: profile)
        }
        let first = try await a.send()
        let ack = try await b.send(first)
        try await a.expectIdle(ack)
        let pending = try await b.store.cloudStatus()
        let all = try XCTUnwrap(pending?.conflicts)
        XCTAssertEqual(all.count, 12)
        for (index, item) in all.enumerated() {
            let latest = try await b.store.cloudStatus()
            let candidate = try XCTUnwrap(latest?.conflicts.first(where: { $0.id == item.id }))
            let choice = try await b.store.reviewCloud(candidate, acceptRemote: true)
            XCTAssertEqual(choice.retired.count, index < 10 ? 0 : 1)
            if index >= 10 { XCTAssertEqual(choice.retired.first, all[index-10].local) }
            if index > 0 { await rejected { _ = try await b.store.reviewCloud(item, acceptRemote: true) } }
            try await b.store.resolveCloud(choice)
        }
        let reopened = try FilmStore(cloudDatabaseURL: b.url)
        let saved = try await reopened.cloudStatus()
        let state = try XCTUnwrap(saved)
        let retained = [state.previous].compactMap { $0 } + state.earlier
        XCTAssertEqual(retained.map(\.id), all.suffix(10).reversed().map(\.id))
        let earlier = try XCTUnwrap(state.earlier.last)
        try await reopened.resolveCloud(earlier, acceptRemote: true)
        await rejected { try await b.store.unpairCloud(localID: state.local, expected: state) }
        let changed = try await b.send(ack)
        XCTAssertEqual(try FilmCloudFrame.read(changed).rows, [earlier.remote])
        let latest = try await reopened.cloudStatus()
        XCTAssertEqual(latest?.previous?.remote, earlier.local)
        XCTAssertEqual(latest?.earlier.count, 9)
    }

    func testReservationChecksRecipientBeforeRetryAndRejectsTooManyRows() async throws {
        let (a, b) = try await pair()
        let first = try await a.send()
        let frame = try FilmCloudFrame.read(first)
        let wrong = try FilmCloudFrame(format: frame.format, from: frame.from, to: UUID(), id: frame.id,
                                       sequence: frame.sequence, acknowledges: nil, receipt: false, rows: []).encoded()
        try sidecar(a) { db in
            var state = try JSONDecoder().decode(FilmCloudControl.self, from: value(db, "SELECT payload FROM pairing")).state
            state.pending = try FilmCloudState.Reservation(bytes: wrong, nonce: XCTUnwrap(state.nonce))
            let control = try FilmCloudState.data(FilmCloudControl(state: state))
            let hex = control.map { String(format: "%02x", $0) }.joined()
            try sql(db, "UPDATE pairing SET payload=x'\(hex)'")
        }
        await rejected { _ = try await a.step() }
        let publish = try await FilmLogCloud.validateOutgoing(databaseURL: a.url, binding: a.grant, data: wrong)
        XCTAssertFalse(publish)
        let rows = try (0...256).map { i in
            try FilmCloudRow.work(.manual(title: "Fixture \(i)", kind: .movie), .planned)
        }.sorted { $0.key < $1.key }
        let large = try FilmCloudFrame(format: frame.format, from: frame.from, to: frame.to, id: frame.id,
                                       sequence: frame.sequence, acknowledges: nil, receipt: false, rows: rows).encoded()
        XCTAssertThrowsError(try JSONDecoder().decode(FilmCloudFrame.self, from: large))
        await rejected { _ = try await b.step(large) }
        let untouched = try await b.store.hasArchiveData()
        XCTAssertFalse(untouched)
    }

    func testUnchangedIdleStepDoesNotRepublishStatusOrAlterStoredVersions() async throws {
        let (a, b) = try await pair()
        let initial = try await a.send()
        let ack = try await b.send(initial)
        try await a.expectIdle(ack)
        let before = try sidecar(a) { try value($0, "SELECT payload FROM pairing") }
        let reopened = try FilmStore(cloudDatabaseURL: a.url)
        let (bytes, changed, notified) = try await reopened.cloudStep(binding: a.grant, incoming: ack, authorize: {})
        XCTAssertNil(bytes)
        XCTAssertFalse(changed)
        XCTAssertFalse(notified)
        XCTAssertEqual(try sidecar(a) { try value($0, "SELECT payload FROM pairing") }, before)
        try await a.store.save(item: .manual(title: "Only local", kind: .movie), status: .completed, profile: profile)
        let (update, _, observed) = try await reopened.cloudStep(binding: a.grant, incoming: ack, authorize: {})
        XCTAssertNotNil(update)
        XCTAssertTrue(observed)
    }

    func testAcknowledgedCursorSeeksAcrossRestartAndInvalidatesOnEditOrRenewal() throws {
        let stamp = FilmCloudStamp(header: Data([1]), size: 1, modified: Date(timeIntervalSince1970: 1))
        let other = FilmCloudStamp(header: Data([2]), size: stamp.size, modified: stamp.modified)
        let rows = try (1...530).map { i in
            try FilmCloudRow.work(.init(source: .tmdbMovie, externalID: String(i), title: "Item \(i)", kind: .movie), .planned)
        }.sorted { $0.key < $1.key }
        var initial = FilmCloudState(archive: 1)
        initial.local = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
        let peer = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
        initial.peer = peer
        initial.nonce = UUID()
        func produce(_ state: inout FilmCloudState, ack: Data?, file: FilmCloudStamp?,
                     expected: String?, source: [FilmCloudRow]) throws -> FilmCloudFrame {
            let (packet, _) = try state.step(incoming: ack, stamp: file,
                load: { _ in throw FilmError.invalid }, persist: { _ in throw FilmError.invalid },
                scan: { lower, emit in
                    XCTAssertEqual(lower, expected)
                    for row in source where row.key > (lower ?? "") {
                        if try !emit(row) { break }
                    }
                }, baseline: { _ in nil })
            return try FilmCloudFrame.read(XCTUnwrap(packet))
        }
        let one = try produce(&initial, ack: nil, file: stamp, expected: nil, source: rows)
        XCTAssertEqual(one.rows.count, 256)
        let receipt = try FilmCloudFrame(format: one.format, from: peer, to: initial.local, id: UUID(),
                                         sequence: 0, acknowledges: one.id, receipt: true, rows: []).encoded()
        let saved = try FilmCloudState.data(initial)
        var resumed = try JSONDecoder().decode(FilmCloudState.self, from: saved)
        let next = try produce(&resumed, ack: receipt, file: stamp, expected: one.rows.last?.key, source: rows)
        XCTAssertEqual(next.rows, Array(rows[256..<512]))
        var edited = initial
        var changed = rows
        guard case let .work(movie, _) = changed[0] else { return XCTFail() }
        changed[0] = .work(movie, .completed)
        let refresh = try produce(&edited, ack: receipt, file: other, expected: nil, source: changed)
        XCTAssertEqual(refresh.rows.first, changed.first)
        var renewed = initial
        renewed.nonce = UUID()
        let replay = try produce(&renewed, ack: receipt, file: stamp, expected: nil, source: rows)
        XCTAssertEqual(replay.rows, next.rows)
        var noProof = initial
        let safe = try produce(&noProof, ack: receipt, file: nil, expected: nil, source: rows)
        XCTAssertEqual(safe.rows, next.rows)
    }

    func testOrderedPagesAcrossWorksSeasonsNotesWatchesAndListsWithInterruptedAck() async throws {
        let (a, b) = try await pair()
        let works = try (1...260).map { index in
            try CatalogItem(source: .tmdbMovie, externalID: String(index), title: "T\(index)", kind: .movie)
        }
        for work in works { _ = try await a.store.save(item: work, status: .planned, profile: profile) }
        let series = try await a.store.save(item: .manual(title: "Series", kind: .series), status: .watching, profile: profile)
        try await a.store.addLocalEpisode(work: series.id, profile: profile, season: 1, number: 1, title: "Pilot")
        let all = try await a.store.allSeasons(profile: profile)
        let episode = try XCTUnwrap(all.first?.episodes.first)
        let history = try (0..<300).map { seconds in
            try WatchEvent(source: FilmCloudShelf.source, externalID: UUID().uuidString,
                           target: Target(work: series.id, episode: episode.id),
                           watchedAt: Date(timeIntervalSince1970: Double(seconds)), observedSeconds: seconds)
        }
        _ = try await a.store.ingest(history)
        var personal = try await a.store.personalArchive(profile: profile)
        personal.notes[series.id] = PersonalNote(rating: 9, review: "Series note")
        personal.collections = [FilmCollection(name: "Series", works: [series.id])]
        try await a.store.savePersonalArchive(personal, profile: profile, expectedRevision: personal.revision)
        let first = try await a.send()
        let ack = try await b.send(first)
        let before = try sidecar(a) { try value($0, "SELECT payload FROM pairing") }
        let gate = Gate()
        await rejected { _ = try await a.step(ack) { try gate.check() } }
        XCTAssertEqual(try sidecar(a) { try value($0, "SELECT payload FROM pairing") }, before)
        let repeated = try await b.send(first)
        XCTAssertEqual(ack, repeated)
        let second = try await a.send(repeated)
        let acknowledgement = try await b.send(second)
        let third = try await a.send(acknowledgement)
        let last = try await b.send(third)
        try await a.expectIdle(last)
        let keys = try [first, second, third].flatMap { try FilmCloudFrame.read($0).rows.map(\.key) }
        XCTAssertEqual(keys, keys.sorted())
        XCTAssertEqual(Set(keys).count, 564)
        XCTAssertTrue(keys.last?.hasPrefix("4:") == true)
        let persisted = try await b.store.library(profile: profile)
        let linked = try XCTUnwrap(persisted.first { $0.item == series.item })
        let events = try await b.store.events(profile: profile)
        let archive = try await b.store.personalArchive(profile: profile)
        let seasons = try await b.store.allSeasons(profile: profile)
        XCTAssertEqual(events.count, 300)
        XCTAssertEqual(Set(events.map(\.target.work)), [linked.id])
        XCTAssertEqual(Set(events.compactMap(\.target.episode)), Set(seasons.flatMap(\.episodes).map(\.id)))
        XCTAssertEqual(archive.collections.first?.works, [linked.id])
        XCTAssertEqual(archive.notes[linked.id]?.rating, 9)
    }

    func testInboundReceiptWitnessDoesNotHideLocalEditOnEarlierPage() async throws {
        let (a, b) = try await pair()
        let item = try CatalogItem.manual(title: "Local", kind: .movie)
        let saved = try await a.store.save(item: item, status: .planned, profile: profile)
        let events = try (0..<270).map { seconds in
            try WatchEvent(source: FilmCloudShelf.source, externalID: UUID().uuidString, target: Target(work: saved.id),
                           watchedAt: Date(timeIntervalSince1970: Double(seconds)), observedSeconds: seconds)
        }
        _ = try await a.store.ingest(events)
        let first = try await a.send()
        let receipt = try await b.send(first)
        let second = try await a.send(receipt)
        try await b.store.save(item: item, status: .watching, profile: profile)
        let changed = try await b.send(second)
        XCTAssertEqual(try FilmCloudFrame.read(changed).rows, [.work(item, .watching)])
        let last = try await a.send(changed)
        try await b.expectIdle(last)
        let records = try await a.store.library(profile: profile)
        XCTAssertEqual(records.first?.status, .watching)
    }

    func testTargetedWatchConflictWithDifferentWorkKeepsBothTargetsRecoverable() async throws {
        let (a, b) = try await pair()
        let movie = try await a.store.save(item: .manual(title: "A", kind: .movie), status: .watching, profile: profile)
        let alternate = try await b.store.save(item: .manual(title: "B", kind: .movie), status: .watching, profile: profile)
        let eventID = UUID()
        let date = Date(timeIntervalSince1970: 5)
        try await a.store.recordMovieWatch(entryID: movie.id, profile: profile, watchedAt: date, eventID: eventID)
        try await b.store.recordMovieWatch(entryID: alternate.id, profile: profile, watchedAt: date, eventID: eventID)
        let data = try await a.send()
        _ = try await b.send(data)
        let status = try await b.store.cloudStatus()
        let conflict = try XCTUnwrap(status?.conflicts.first)
        XCTAssertEqual(status?.titles[movie.item.id], movie.item.title)
        XCTAssertEqual(status?.titles[alternate.item.id], alternate.item.title)
        try await b.store.resolveCloud(conflict, acceptRemote: true)
        let prior = try await b.store.cloudStatus()
        let saved = try XCTUnwrap(prior?.previous)
        try await b.store.resolveCloud(saved, acceptRemote: true)
        let history = try await b.store.events(profile: profile)
        XCTAssertEqual(history.map(\.target.work), [alternate.id])
    }

    func testVerifiedInboxSkipsEnumerationButNeverSkipsValidatingNewRows() throws {
        var state = FilmCloudState(archive: 1)
        state.local = UUID(uuidString: "00000000-0000-4000-8000-000000000002")!
        let peer = UUID(uuidString: "00000000-0000-4000-8000-000000000001")!
        state.peer = peer
        state.nonce = UUID()
        let row = try FilmCloudRow.work(.manual(title: "One", kind: .movie), .planned)
        let bytes = try FilmCloudFrame(format: FilmCloudFrame.version, from: peer, to: state.local, id: UUID(),
                                       sequence: 1, acknowledges: nil, receipt: false, rows: [row]).encoded()
        let stamp = FilmCloudStamp(header: Data([4]), size: 1, modified: Date(timeIntervalSince1970: 1))
        var writes = 0
        let (reply, capture) = try state.step(incoming: bytes, stamp: stamp, verifiedAfterCommit: true, load: { targets in
            XCTAssertEqual(targets, [row])
            return try FilmCloudShelf(works: [], seasons: [], personal: PersonalArchive(), events: [])
        }, persist: { update in
            XCTAssertEqual(update.dirtyWorks.count, 1)
            writes += 1
        }, scan: { _, _ in throw FilmError.invalid }, baseline: { _ in nil })
        XCTAssertEqual(writes, 1)
        XCTAssertTrue(capture)
        XCTAssertTrue(try FilmCloudFrame.read(XCTUnwrap(reply)).receipt)
        XCTAssertNil(state.checkpoint)
    }

    func testLargeBidirectionalFlowConvergesAfterDataAcknowledgements() async throws {
        let (a, b) = try await pair()
        var ids = Set<String>()
        for side in [a, b] {
            let item = try await side.store.save(item: .manual(title: "Same label", kind: .movie), status: .planned, profile: profile)
            let history = try (0..<520).map { idx in
                try WatchEvent(source: FilmCloudShelf.source, externalID: UUID().uuidString, target: Target(work: item.id),
                               watchedAt: Date(timeIntervalSince1970: Double(idx)), observedSeconds: idx)
            }
            _ = try await side.store.ingest(history)
            ids.formUnion(history.map(\.externalID))
        }
        var packet = try await a.send()
        for index in 0..<6 {
            let frame = try FilmCloudFrame.read(packet)
            XCTAssertFalse(frame.receipt)
            XCTAssertEqual(frame.rows.count, index < 4 ? 256 : 9)
            packet = try await (index.isMultiple(of: 2) ? b : a).send(packet)
        }
        XCTAssertTrue(try FilmCloudFrame.read(packet).receipt)
        for side in [a, b] {
            try await side.expectIdle(packet)
            let history = try await side.store.events(profile: profile)
            XCTAssertEqual(Set(history.map(\.externalID)), ids)
            XCTAssertEqual(Set(history.map(\.target.work)).count, 2)
        }
    }

    func testSeasonReviewWarnsAboutSiblingsAndMatchingConflictDoesNotEvictRecovery() async throws {
        let (a, b) = try await pair()
        let work = try CatalogItem(source: .tmdbTV, externalID: "33", title: "Review", kind: .series)
        let episodes = [1, 2, 3].map {
            RemoteEpisode(id: Int64($0), number: $0, title: "Part \($0)", airDate: nil, runtimeMinutes: nil, special: false)
        }
        for (side, name) in [(a, "Incoming"), (b, "Original")] {
            let entry = try await side.store.save(item: work, status: .watching, profile: profile)
            let season = RemoteSeason(id: 7, number: 1, title: name, episodes: episodes)
            try await side.store.cacheSeason(season, work: entry.id, profile: profile, seriesID: 33)
        }
        let packet = try await a.send()
        _ = try await b.send(packet)
        let before = try await b.store.cloudStatus()
        let first = try await b.store.reviewCloud(XCTUnwrap(before?.conflicts.first), acceptRemote: true)
        XCTAssertEqual(first.siblingCount, 2)
        try await b.store.resolveCloud(first)
        let after = try await b.store.cloudStatus()
        let sibling = try XCTUnwrap(after?.conflicts.first)
        XCTAssertEqual(sibling.remote, sibling.local)
        let same = try await b.store.reviewCloud(sibling, acceptRemote: false)
        XCTAssertTrue(same.retired.isEmpty)
        try await b.store.resolveCloud(same)
        let refreshed = try await b.store.cloudStatus()
        XCTAssertEqual(refreshed?.recoveryCount, 1)
        XCTAssertEqual(refreshed?.previous?.remote, first.item.local)
        XCTAssertEqual(refreshed?.conflicts.count, 1)
    }

    func testSeasonTitleChangeInvalidatesCoveredSiblingRows() async throws {
        let (a, b) = try await pair()
        let item = try CatalogItem(source: .tmdbTV, externalID: "33", title: "Season", kind: .series)
        let entry = try await a.store.save(item: item, status: .watching, profile: profile)
        let episodes = [1, 2].map {
            RemoteEpisode(id: Int64($0), number: $0, title: "Part \($0)", airDate: nil, runtimeMinutes: nil, special: false)
        }
        let season = RemoteSeason(id: 7, number: 1, title: "Before", episodes: episodes)
        try await a.store.cacheSeason(season, work: entry.id, profile: profile, seriesID: 33)
        let first = try await a.send()
        let receipt = try await b.send(first)
        try await a.expectIdle(receipt)
        try await b.expectIdle(receipt)
        let header = try FilmCloudFrame.read(first)
        let update = FilmCloudRow.episode(work: item.id, season: 1, seasonID: 7, title: "After",
                                          item: episodes[1], active: true)
        let data = try FilmCloudFrame(format: header.format, from: header.from, to: header.to, id: UUID(),
                                      sequence: 2, acknowledges: nil, receipt: false, rows: [update]).encoded()
        let changed = try await b.send(data)
        XCTAssertEqual(try FilmCloudFrame.read(changed).rows, [
            .episode(work: item.id, season: 1, seasonID: 7, title: "After", item: episodes[0], active: true)
        ])
    }
}
