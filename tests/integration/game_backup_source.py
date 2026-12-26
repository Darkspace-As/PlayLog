"""Stage the actual game wire fields, codecs and validation bodies for portable joint tests.

Only the main app builds the real SwiftUI view, account adapters, crypto and live store.
The portable binary excludes their initializers. It creates fixtures from synthetic values.
A changed source boundary fails extraction instead of testing a fallback implementation.
"""
from tests.integration.game_recovery import ROOT, declaration


def member(path, key):
    code = (ROOT / path).read_text(encoding="utf8")
    token = "\n    " + key
    if code.count(token) != 1:
        raise ValueError(f"Expected exactly one {key} in {path}")
    start = code.index(token) + 1
    return code[start:code.index("\n    }", start) + 6]


def source():
    mobile = "Sync/MobileTransfer.swift"
    journal = "Journal/PlayerJournal.swift"
    account = declaration(mobile, "struct PortableAccount:")
    # A synthesized memberwise initializer allows a fixture without reading real accounts.
    account = account[:account.index("    init(_ account:")] + member(mobile, "var valid:Bool") + "\n}"
    packet = declaration(mobile, "struct MobileTransfer:")
    packet = packet[:packet.index("    static var deviceID:")] + packet[packet.index("    func encode()"):]
    relay = declaration("Sync/FolderSync.swift", "struct GameRelay:")
    relay = relay[:relay.index("    struct Index:Codable")] + "}"
    parts = [
        (ROOT / "Session.swift").read_text(encoding="utf8"),
        declaration("Library/Editor.swift", "enum SyncProblem:"),
        declaration("AccountLedger.swift", "enum LibrarySite:"),
        declaration("AccountLedger.swift", "struct Candidate:"),
        declaration(mobile, "enum TransferFailure:"),
        account,
        packet,
        declaration(mobile, "struct GameRelayHeader:"),
        "enum TransferFolder { static func fingerprint(_ data: Data) -> Data { BackupTests.hash(data) } }",
        relay,
        "#if CHECK_BACKUP_LOCK",
        "import BookLogUI",
        "import FilmLogUI",
        declaration("Sync/MobileSyncPanel.swift", "struct GameRelayProtection:"),
        declaration("AppShell/PlayLogHost.swift", "enum HostFileProtection"),
        "#endif",
        *(declaration(journal, name) for name in (
            "struct PersonalIdentity:", "struct PersonalChallenge:", "struct PersonalProfile:",
            "struct SmartShelf:", "struct PersonalBundle:",
        )),
        "enum PlayerJournalModel {",
        member(journal, "nonisolated private static func validShelves("),
        member(journal, "nonisolated static func validTransferBundle("),
        "}",
        "enum BackupCenter {",
        member("AppShell/BackupCenter.swift", "nonisolated static func verifyTransfer("),
        "}",
    ]
    return "\n".join(parts)


if __name__ == "__main__":
    print(source())
