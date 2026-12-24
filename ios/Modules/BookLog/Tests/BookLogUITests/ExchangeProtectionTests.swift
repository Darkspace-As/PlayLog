import Foundation
import XCTest
import BookLogCore
@testable import BookLogUI

// Fixed, opaque fixture bytes exercise host dispatch only. The actual envelope
// implementation and wrong-purpose rejection belong to the host's tests.
private let fixture = Data([0xf0, 4, 7, 8])
private let phrase = "test-fixture-é"
private func provider(_ payload: Data = Data([1])) -> BookLogExchangeProtection {
    .init(seal: { input, password in
        guard input == payload, Array(password.utf8) == Array(phrase.utf8) else { throw BookExchangeError.invalidFile }
        return fixture
    }, open: { envelope, password in
        guard envelope == fixture, password == phrase else { throw BookExchangeError.invalidFile }
        return payload
    }, recognizes: { $0.first == 0xf0 }, validPassword: { !$0.hasPrefix("banned") })
}

final class ExchangeProtectionTests: XCTestCase {
    func testPasswordBoundariesAndCanonicalConfirmation() async throws {
        let host = provider()
        XCTAssertNil(host.accepted("12345678901"))
        XCTAssertNil(host.accepted("12345678901\0"))
        XCTAssertNil(host.accepted(String(repeating: "\u{3000}\n", count: 10)))
        XCTAssertNil(host.accepted("banned-password"))
        XCTAssertNotNil(host.accepted("123456789012"))
        XCTAssertNotNil(host.accepted(String(repeating: "é", count: 512)))
        XCTAssertNil(host.accepted(String(repeating: "é", count: 512) + "a"))
        let bytes = try await host.protectedData(Data([1]), password: "test-fixture-e\u{301}", confirmation: phrase)
        XCTAssertEqual(bytes, fixture)
        do {
            _ = try await host.protectedData(Data([1]), password: phrase, confirmation: phrase + "x")
            XCTFail("Accepted mismatched confirmation")
        } catch { XCTAssertEqual(error as? BookExchangeError, .invalidFile) }
    }

    func testCannotFallBackToUnprotectedOutput() async throws {
        for bytes in [Data(), Data([1]), Data([0xf0]), Data(repeating: 0xf0, count: 82)] {
            let host = BookLogExchangeProtection(seal: { _, _ in bytes }, open: { _, _ in Data() },
                recognizes: { $0.first == 0xf0 }, validPassword: { _ in true })
            do {
                _ = try await host.protectedData(Data([0xf0]), password: phrase, confirmation: phrase)
                XCTFail("Accepted unrecognized or oversized envelope")
            } catch { XCTAssertEqual(error as? BookExchangeError, .invalidFile) }
        }
    }

    func testOnlyRecognizedBoundedInputsReachOpen() async throws {
        let host = provider(Data(repeating: 0, count: BookExchangeFile.maximumBytes + 1))
        for bytes in [Data([3]), Data(repeating: 0xf0, count: BookLogExchangeProtection.maximumBytes + 1), fixture] {
            do {
                _ = try await host.unlocked(bytes, password: phrase)
                XCTFail("Accepted invalid envelope or oversized output")
            } catch { XCTAssertEqual(error as? BookExchangeError, .invalidFile) }
        }
    }

    func testCancelledDetachedOperationDiscardsLateOutput() async throws {
        let signal = AsyncStream<Void>.makeStream()
        let gate = DispatchSemaphore(value: 0)
        let host = BookLogExchangeProtection(seal: { _, _ in
            signal.continuation.yield()
            _ = gate.wait(timeout: .now() + 5)
            return fixture
        }, open: { _, _ in Data() }, recognizes: { _ in true }, validPassword: { _ in true })
        let job = Task { try await host.protectedData(Data([1]), password: phrase, confirmation: phrase) }
        for await _ in signal.stream { break }
        job.cancel()
        gate.signal()
        do {
            _ = try await job.value
            XCTFail("Cancelled seal returned bytes")
        } catch { XCTAssertTrue(error is CancellationError) }
    }

    func testRetryAndPreviewNeverAdvanceEitherCursor() async throws {
        let a = try ReedenStore(path: ":memory:"), b = try ReedenStore(path: ":memory:")
        _ = try await a.createWork(account: "a", title: "合成书籍", author: "A")
        let draft = try await a.prepareExchangeExport(account: "a")
        let host = provider(draft.data)
        let bytes = try await host.protectedData(draft.data, password: phrase, confirmation: phrase)
        try await a.validateExchangeExport(draft, account: "a")
        do {
            _ = try await host.unlocked(bytes, password: phrase + "x")
            XCTFail("Unexpected unlock")
        } catch { XCTAssertEqual(error as? BookExchangeError, .invalidFile) }
        let payload = try await host.unlocked(bytes, password: phrase)
        _ = try await b.previewExchange(payload, account: "b")
        let sender = try await a.exchangeStatus(account: "a")
        let receiver = try await b.exchangeStatus(account: "b")
        XCTAssertNil(sender)
        XCTAssertNil(receiver)
    }

    func testChangedArchiveRevokesPendingDraftBeforeFiles() async throws {
        let a = try ReedenStore(path: ":memory:")
        let draft = try await a.prepareExchangeExport(account: "a")
        _ = try await a.createWork(account: "a", title: "合成变更", author: "A")
        do {
            try await a.validateExchangeExport(draft, account: "a")
            XCTFail("Accepted expired draft")
        } catch { XCTAssertEqual(error as? BookExchangeError, .stale) }
        let cursor = try await a.exchangeStatus(account: "a")
        XCTAssertNil(cursor)
    }
}
