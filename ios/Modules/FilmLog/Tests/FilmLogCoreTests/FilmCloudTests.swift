import XCTest
@testable import FilmLogCore
import FilmLogUI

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
}
