import Foundation
import BookLogCore
@main struct Demo {
    static func main() async throws {
        let store = try ReadingStore(path:":memory:")
        let data = try Data(contentsOf:URL(fileURLWithPath:"Fixtures/synthetic-daily.json"))
        let first = try await store.importJSON(data)
        let second = try await store.importJSON(data)
        let total = try await store.totalSeconds(account:"synthetic-a",day:"2026-12-24",timeZone:"Asia/Tokyo")
        print("SYNTHETIC ONLY; not Reeden data")
        print("First import: \(first.map(\.rawValue).joined(separator:", "))")
        print("Second import: \(second.map(\.rawValue).joined(separator:", "))")
        print("Daily total seconds: \(total.map(String.init) ?? "unknown")")
        print("Raw events: \(try await store.rawCount())")
    }
}
