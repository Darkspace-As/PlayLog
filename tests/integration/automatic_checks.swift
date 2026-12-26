import Foundation

@main struct CheckAutomaticChecks {
    // A managed preference can refuse a write. Exercise the read-back check
    // without changing any real defaults domain or requiring an Apple SDK.
    final class RefusingDefaults: UserDefaults, @unchecked Sendable {
        override func set(_ value: Any?, forKey defaultName: String) {}
    }

    @MainActor static func main() throws {
        let suite = "shell.portable." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let first = AutomaticChecks.persist(.pause(.books), seen: .init(), in: defaults)
        precondition(first.saved)
        let reopened = UserDefaults(suiteName: suite)!
        let old = AutomaticChecks(stored: reopened.object(forKey: AutomaticChecks.key))
        precondition(old == first.state && old.paused == [.books])
        let later = AutomaticChecks.persist(.pause(.film), seen: old, in: reopened)
        precondition(later.saved)
        let stale = AutomaticChecks.persist(.resume(.books), seen: old, in: defaults)
        precondition(!stale.saved && stale.state.paused == [.books, .film])
        let refusing = RefusingDefaults(suiteName: suite)!
        let denied = AutomaticChecks.persist(.resume(.film), seen: later.state, in: refusing)
        precondition(!denied.saved && denied.state.pauseAll && denied.state.needsRepair)
        precondition(AutomaticChecks(stored: defaults.object(forKey: AutomaticChecks.key)) == later.state)
        defaults.set("invalid", forKey: AutomaticChecks.key)
        let invalid = AutomaticChecks(stored: defaults.object(forKey: AutomaticChecks.key))
        let repaired = AutomaticChecks.persist(.repair, seen: invalid, in: defaults)
        precondition(repaired.saved && repaired.state.pauseAll && repaired.state.paused.count == 3)
        print("PASS: isolated defaults, reopen, stale confirmation, refused write and repair")
        let normal = AutomaticChecks()
        func change(_ state: AutomaticChecks, _ action: AutomaticChecks.Change) -> AutomaticChecks {
            guard let data = state.updating(action, seen: state) else { preconditionFailure("unexpected refusal") }
            let next = AutomaticChecks(stored: data)
            precondition(!next.needsRepair && next.revision != state.revision)
            return next
        }
        let local = change(normal, .pause(.books))
        let suspended = change(local, .pause(nil))
        let resumed = change(suspended, .resume(nil))
        precondition(resumed.paused == [.books] && !resumed.pauseAll)
        precondition(suspended.updating(.resume(.books), seen: suspended) == nil)
        precondition(resumed.updating(.resume(.books), seen: local) == nil)
        precondition(change(resumed, .resume(.books)).paused.isEmpty)
        let merged = AutomaticChecks(stored: resumed.updating(.pause(.games), seen: normal))
        precondition(merged.paused == [.books, .games])
        precondition(normal.updating(.pause(.music), seen: normal) == nil)
        precondition(local.updating(.repair, seen: local) == nil)

        let valid = normal.updating(.pause(.books), seen: normal)!
        let json = String(decoding: valid, as: UTF8.self)
        let variants = [
            json.replacingOccurrences(of: "books", with: "future"),
            json.replacingOccurrences(of: "books", with: "music"),
            json.replacingOccurrences(of: "\"books\"", with: "\"books\",\"books\""),
            json.replacingOccurrences(of: "\"version\":1", with: "\"version\":2"),
            json.replacingOccurrences(of: "{", with: "{\"pauseAll\":true,"),
            json.replacingOccurrences(of: "{", with: "{\"provider\":\"unexpected\",")
        ]
        let malformed: [Any] = [false, "wrong type", Data(), Data(repeating: 1, count: 4097)] +
            variants.map { Data($0.utf8) as Any }
        for raw in malformed {
            let invalid = AutomaticChecks(stored: raw)
            precondition(invalid.needsRepair && invalid.pauseAll)
            precondition(invalid.updating(.resume(nil), seen: invalid) == nil)
            let safe = change(invalid, .repair)
            let global = change(safe, .resume(nil))
            precondition(global.paused == [.games, .books, .film])
        }

        let ids = ModuleDescriptor.installed.map(\.id)
        var count = 0
        func subset(_ mask: Int) -> Set<ModuleID> {
            Set(ids.enumerated().compactMap { mask & (1 << $0.offset) != 0 ? $0.element : nil })
        }
        for disabled in 0..<8 {
            for mask in 0..<8 {
                let individual = subset(mask)
                let policy = individual.reduce(normal) { change($0, .pause($1)) }
                for all in [true, false] {
                    let setting = all ? change(policy, .pause(nil)) : policy
                    for selected in ModuleID.allCases {
                        let window = ShellPreferences(disabled: Set(subset(disabled).map(\.rawValue)), last: selected.rawValue)
                        for active in [true, false] {
                            let allowed = ModuleID.allCases.filter { setting.permits($0, in: window, active: active) }
                            let expected = active && !all && !individual.contains(window.current) ? [window.current] : []
                            precondition(allowed == expected)
                            let continuing = ModuleID.allCases.filter {
                                setting.permitsBrowserSession($0, in: window, background: !active)
                            }
                            precondition(continuing == expected.filter { $0 == .film })
                            count += 1
                        }
                    }
                }
            }
        }
        print("PASS: \(count) automatic-check and browser states, stale resume, concurrent suspension and fail-closed repair")
    }
}
