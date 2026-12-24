import Foundation

/// A local veto only. No account, token, provider, clock or sync cursor belongs here.
struct AutomaticChecks: Equatable {
    static let key = "app.darkspace.shell.automaticChecks.v1"
    private static let registered = Set(ModuleDescriptor.installed.map(\.id))

    private struct Record: Codable {
        let version: Int
        let revision: UUID
        let pauseAll: Bool
        let paused: [String]
    }

    private(set) var revision: UUID?
    private(set) var pauseAll = false
    private(set) var paused = Set<ModuleID>()
    private(set) var needsRepair = false

    init(stored: Any? = nil) {
        // Upgrading a client with no host setting leaves existing module choices intact.
        guard let stored else { return }
        guard let data = stored as? Data, data.count <= 4096,
              let record = try? JSONDecoder().decode(Record.self, from: data),
              record.version == 1, (try? Self.encode(record)) == data else {
            failClosed()
            return
        }
        let modules = Set(record.paused.compactMap(ModuleID.init(rawValue:)))
        guard modules.isSubset(of: Self.registered),
              record.paused == modules.map(\.rawValue).sorted() else {
            failClosed()
            return
        }
        revision = record.revision
        pauseAll = record.pauseAll
        paused = modules
    }

    private static func encode(_ record: Record) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(record)
    }

    private mutating func failClosed() {
        pauseAll = true
        paused = Self.registered
        needsRepair = true
    }

    func permits(_ id: ModuleID, in window: ShellPreferences, active: Bool) -> Bool {
        active && window.current == id && window.enabled(id) && Self.registered.contains(id)
            && !needsRepair && !pauseAll && !paused.contains(id)
    }

    /// A system browser can make its presenting scene temporarily inactive.
    /// This only allows continuation of an existing session; starting still requires active.
    func permitsBrowserSession(_ id: ModuleID, in window: ShellPreferences, background: Bool) -> Bool {
        id == .film && permits(id, in: window, active: !background)
    }

    /// Serialize read, comparison and publication on the same actor as the
    /// UI. A failed write must not grant access even for the current scene.
    @MainActor static func persist(_ change: Change, seen: Self, in defaults: UserDefaults)
        -> (state: Self, saved: Bool) {
        let latest = Self(stored: defaults.object(forKey: key))
        guard let bytes = latest.updating(change, seen: seen) else { return (latest, false) }
        defaults.set(bytes, forKey: key)
        guard (defaults.object(forKey: key) as? Data) == bytes else {
            return (Self(stored: Data()), false)
        }
        let next = Self(stored: bytes)
        return (next, !next.needsRepair)
    }

    enum Change {
        case pause(ModuleID?)
        case resume(ModuleID?)
        case repair
    }

    /// A stale confirmation must never restart traffic paused by a different window.
    /// Pausing remains safe even with a stale view, because the latest restrictions are kept.
    func updating(_ change: Change, seen: Self) -> Data? {
        var all = pauseAll
        var individual = paused
        switch change {
        case .repair:
            guard needsRepair, seen == self else { return nil }
            all = true
            individual = Self.registered
        case .pause(let id):
            guard !needsRepair else { return nil }
            if let id {
                guard Self.registered.contains(id) else { return nil }
                individual.insert(id)
            } else { all = true }
        case .resume(let id):
            guard !needsRepair, seen == self else { return nil }
            if let id {
                guard !all, individual.remove(id) != nil else { return nil }
            } else {
                guard all else { return nil }
                all = false
            }
        }
        return try? Self.encode(Record(version: 1, revision: UUID(), pauseAll: all,
                                       paused: individual.map(\.rawValue).sorted()))
    }
}
