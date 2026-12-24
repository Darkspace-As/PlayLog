"""Opt-in Swift Foundation tests for Games. No app, credentials, or live archives.

Run from the repository with python3 -m tests.integration.game_recovery.
Extract complete, unmodified declarations from the iOS sources so a Linux
Swift toolchain can exercise them without SwiftUI, Keychain or CryptoKit.
"""
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[2] / "ios"


def declaration(file, start):
    source = (ROOT / file).read_text(encoding="utf-8")
    offset = source.index("\n" + start) + 1
    end = source.index("\n}", offset) + 2
    return source[offset:end]


def main():
    parts = [
        (ROOT / "Session.swift").read_text(encoding="utf-8"),
        declaration("Sync/MobileTransfer.swift", "enum TransferFailure:"),
        declaration("Sync/FolderSync.swift", "struct OutgoingReceipt "),
        declaration("App/HelpCenter.swift", "struct GameDiagnosticLog "),
        declaration("Agent/AgentZIP.swift", "enum AgentImportError:"),
        declaration("Agent/AgentZIP.swift", "func agentRequire("),
        declaration("Agent/AgentZIP.swift", "func agentSHA("),
        declaration("Agent/AgentProjection.swift", "struct ProjectionReceiptBackup:"),
        declaration("Agent/AgentProjection.swift", "struct ProjectionReceiptStore "),
        r"""
#if os(Linux)
// Only the explicit temporary URL initializer may be used in these tests.
extension URL {
    static var applicationSupportDirectory: URL { fatalError("unexpected production path") }
}
#endif
let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: temp) }
func check(_ passed: Bool) { precondition(passed) }
func rejects(_ operation: () throws -> Void) {
    do { try operation(); fatalError("unexpected success") } catch {}
}
let old = Data(repeating: 1, count: 32)
let new = Data(repeating: 2, count: 32)
let other = Data(repeating: 3, count: 32)
let url = temp.appendingPathComponent("outgoing.json")
let receipt = OutgoingReceipt(url: url, device: UUID())
check(try receipt.permits(nil, legacy: nil))
check(try receipt.permits(old, legacy: old))
check(try !receipt.permits(other, legacy: old))
try receipt.stage(previous: old, intended: new)
check(try receipt.permits(old, legacy: nil))
check(try receipt.permits(new, legacy: old))
check(try !receipt.permits(other, legacy: other))
check(try !receipt.permits(nil, legacy: nil))
rejects { _ = try OutgoingReceipt(url: url, device: UUID()).permits(old, legacy: old) }
try receipt.confirm(new)
check(try !receipt.permits(old, legacy: old))
check(try receipt.permits(new, legacy: nil))
try Data("corrupt".utf8).write(to: url)
rejects { _ = try receipt.permits(new, legacy: new) }
print("PASS: outgoing receipt before/after interruption, external change, wrong device, corrupt marker")

let store = ProjectionReceiptStore(url: temp.appendingPathComponent("projection.json"))
let id = "agent-" + String(repeating: "a", count: 64)
let row = Session(id: id, title: "Synthetic", platform: "Steam", device: "test", start: 1, end: 5, rev: 1)
var deletion = row
deletion.deleted = true
try store.rememberRemoved([deletion], existing: [row])
check(try store.read() == [id])
check(try store.append([id]) == 0)
rejects { _ = try store.append([id], expected: []) }
check(try ProjectionReceiptBackup.decode(ProjectionReceiptBackup.make([id]).encode()).ids == [id])
let ids = Set((0..<100000).map { "agent-" + String(format: "%064x", $0) })
check(try ProjectionReceiptBackup.decode(ProjectionReceiptBackup.make(ids).encode()).ids.count == 100000)
rejects { _ = try ProjectionReceiptBackup.combined(ids, [id]) }
print("PASS: projection deletion, replay, stale preview and 100000-ID portable round trip")

var log = GameDiagnosticLog()
for i in 0...50 { log.record(.folderSynced, at: Date(timeIntervalSince1970: Double(i))) }
check(log.entries.count == 50 && log.entries.last?.date.timeIntervalSince1970 == 1)
log.record(.accountChanged)
check(log.entries.first?.event == .accountChanged && Set(log.entries.map(\.id)).count == 50)
log.clear()
check(log.entries.isEmpty)
print("PASS: diagnostics retention and clear")
""",
    ]
    subprocess.run(["swift", "-"], input="\n".join(parts), text=True,
                   encoding="utf-8", check=True, timeout=120)


if __name__ == "__main__":
    main()
