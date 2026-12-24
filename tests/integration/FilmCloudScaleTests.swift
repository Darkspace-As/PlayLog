import Foundation
import XCTest
import FilmLogUI
@testable import FilmLogCore

/// Standalone synthetic load check. Each step reopens the device archive
/// via its normal public API. This measures local work, not network latency.
final class FilmCloudScaleTests: XCTestCase {
    func testLargeHistoryConvergesAfterEditDuringFirstUpload() async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: base) }
        let left = base.appendingPathComponent("a.sqlite")
        let right = base.appendingPathComponent("b.sqlite")
        let x = try FilmStore(url: left), y = try FilmStore(url: right)
        let id = try await FilmLogCloud.prepare(databaseURL: left)
        let other = try await FilmLogCloud.prepare(databaseURL: right)
        try await FilmLogCloud.pair(databaseURL: left, peer: other)
        try await FilmLogCloud.pair(databaseURL: right, peer: id)
        let (a, b) = id < other ? (left, right) : (right, left)
        let (first, second) = id < other ? (x, y) : (y, x)
        let profile = FilmCloudShelf.profile
        let ga = try await FilmLogCloud.binding(databaseURL: a)
        let gb = try await FilmLogCloud.binding(databaseURL: b)
        let movie = try CatalogItem.manual(title: "Synthetic", kind: .movie)
        let item = try await first.save(item: movie, status: .watching, profile: profile)
        let events = try (0..<4096).map { n in
            try WatchEvent(source: FilmCloudShelf.source, externalID: UUID().uuidString, target: Target(work: item.id),
                           watchedAt: Date(timeIntervalSince1970: Double(n)), observedSeconds: n)
        }
        _ = try await first.ingest(events)
        var packet: Data?
        var sizes = [Int]()
        let start = Date()
        for n in 0..<20 {
            guard let next = try await FilmLogCloud.step(databaseURL: a, binding: ga, incoming: packet, authorize: {}) else { break }
            let frame = try FilmCloudFrame.read(next)
            sizes.append(frame.rows.count)
            if n == 0 { try await first.save(item: movie, status: .completed, profile: profile) }
            packet = try await FilmLogCloud.step(databaseURL: b, binding: gb, incoming: next, authorize: {})
            let receipt = try FilmCloudFrame.read(XCTUnwrap(packet))
            XCTAssertTrue(receipt.receipt)
        }
        let elapsed = Date().timeIntervalSince(start)
        let idle = try await FilmLogCloud.step(databaseURL: b, binding: gb, incoming: packet, authorize: {})
        XCTAssertNil(idle)
        let rows = try await second.events(profile: profile)
        XCTAssertEqual(rows.count, events.count)
        XCTAssertEqual(Set(rows.map(\.externalID)), Set(events.map(\.externalID)))
        let works = try await second.library(profile: profile)
        XCTAssertEqual(works.first?.status, .completed)
        XCTAssertEqual(sizes, Array(repeating: 256, count: 16) + [2])
        print("PASS: film scale 4096 in 17 pages, late edit, no duplicates, idle, elapsed=\(elapsed)s")
    }
}
