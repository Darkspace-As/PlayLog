import Foundation

@main
struct ShellContract {
    static func main() throws {
        let all = ModuleDescriptor.installed.map(\.id)
        precondition(Set(all) == [.games, .books, .film] && all.count == 3)
        let initial = ShellPreferences()
        precondition(initial.current == .games)
        precondition(ShellPreferences.restore(Data("corrupt".utf8)) == initial)
        let obsolete = Data(#"{"order":["music","film","film"],"disabled":["music","games"],"last":"unknown"}"#.utf8)
        let repaired = ShellPreferences.restore(obsolete)
        precondition(repaired.order == ["film","games","books"] && repaired.current == .film)
        precondition(repaired.disabled == ["games"])
        let otherWindow = initial.forWindow("books")
        precondition(otherWindow.current == .books && initial.current == .games)
        precondition(repaired.forWindow("games").current == .film)
        precondition(repaired.forWindow("future").current == .film)
        precondition(repaired.startup == nil)
        var pinned = otherWindow
        pinned.setStartup(.film)
        let persisted = try JSONEncoder().encode(pinned)
        let boot = ShellPreferences.restore(persisted)
        precondition(boot.last == "books" && boot.forWindow("").current == .film)
        precondition(boot.forWindow("games").current == .games)
        precondition(boot.forWindow("unknown").current == .film)
        // Opening elsewhere does not reset the default. Editing the default does not switch this scene.
        let preserved = boot.applying(boot.forWindow("games"), from: boot, opening: .games)
        precondition(preserved?.last == "games" && preserved?.startup == .film)
        var changed = boot
        changed.setStartup(.books)
        let newSetting = boot.applying(changed, from: boot, opening: nil)
        precondition(newSetting?.startup == .books && newSetting?.last == "books")
        var concurrent = boot
        concurrent.setStartup(.games)
        precondition(concurrent.applying(changed, from: boot, opening: nil) == nil)
        var unavailable = boot
        unavailable.setEnabled(false, for: .books)
        precondition(unavailable.applying(changed, from: boot, opening: nil) == nil)
        precondition(changed.applying(unavailable, from: boot, opening: nil) == nil)
        changed.setEnabled(false, for: .books)
        precondition(changed.startup == nil && changed.enabled(changed.forWindow("").current))
        changed.setStartup(.books)
        changed.setStartup(.music)
        precondition(changed.startup == nil)
        let unsupported = Data(#"{"order":["games","books","film"],"last":"film","disabled":["books"],"launch":"books"}"#.utf8)
        precondition(ShellPreferences.restore(unsupported).startup == nil)
        precondition(ShellPreferences.restore(unsupported).last == "film")
        var reordered = boot
        precondition(!reordered.step(.games, up: true))
        precondition(!reordered.step(.film, up: false))
        precondition(!reordered.step(.music, up: true))
        precondition(reordered.step(.film, up: true) && reordered.step(.film, up: true))
        precondition(reordered.order == ["film","games","books"] && reordered.startup == .film)
        precondition(reordered.step(.film, up: false) && reordered.step(.film, up: false))
        precondition(reordered == boot)
        print("PASS: v1 launch migration, independent restored routes, launch conflicts and accessible ordering")
        var left = otherWindow
        left.reorder(["film", "games", "books"])
        var right = initial
        right.select(.film)
        right.setEnabled(false, for: .books)
        let merged = right.applying(left, from: otherWindow, opening: nil)
        precondition(merged?.order == left.order && merged?.last == "film" && merged?.disabled == ["books"])
        precondition(right.applying(left, from: otherWindow, opening: .books) == nil)
        precondition(right.applying(left, from: otherWindow, opening: .games)?.last == "games")
        right.reorder(["games", "film", "books"])
        precondition(right.applying(left, from: otherWindow, opening: nil) == nil)
        right.reorder(left.order)
        precondition(right.applying(left, from: otherWindow, opening: nil) == right)
        left.setEnabled(false, for: .games)
        right.setEnabled(false, for: .film)
        precondition(right.applying(left, from: otherWindow, opening: nil) == nil)
        let keepLatest = initial.forWindow("film")
        precondition(keepLatest.applying(otherWindow, from: otherWindow, opening: nil) == keepLatest)
        precondition(keepLatest.applying(otherWindow, from: otherWindow, opening: .books) == otherWindow)

        // Exhaust all pairs of independently edited enable sets, orders and explicit selections.
        var combinations = 0
        let orders = [["games","books","film"], ["film","games","books"], ["books","games","film"]]
        let states = orders.flatMap { order in (0..<7).map { mask in
            ShellPreferences(order: order, disabled: Set(all.enumerated().compactMap { index, id in
                (mask & (1 << index)) == 0 ? nil : id.rawValue
            }))
        }}
        for base in states {
            for latest in states {
                for draft in states {
                    let expected = Set(all.filter { id in
                        base.enabled(id) == draft.enabled(id) ? latest.enabled(id) : draft.enabled(id)
                    })
                    let collision = draft.order != base.order && latest.order != base.order && draft.order != latest.order
                    for target in [nil, ModuleID.games, .books, .film] {
                        let result = latest.applying(draft, from: base, opening: target)
                        if collision || expected.isEmpty || target.map({ !expected.contains($0) }) == true {
                            precondition(result == nil)
                        } else {
                            guard let result else { preconditionFailure("Lost an independent edit") }
                            precondition(Set(all.filter(result.enabled)) == expected)
                            precondition(result.order == (draft.order == base.order ? latest.order : draft.order))
                            precondition(expected.contains(result.current))
                            if let target { precondition(result.current == target) }
                            else if expected.contains(latest.current) { precondition(result.current == latest.current) }
                        }
                        combinations += 1
                    }
                }
            }
        }
        print("PASS: \(combinations) concurrent window updates, conflicting orders and disabled targets")
        var checks = 0
        for order in [["film","books","games"], ["games","books"], ["bad","film","film"], []] {
            for mask in 0..<8 {
                let disabled = Set(all.enumerated().compactMap { index, id in
                    (mask & (1 << index)) == 0 ? nil : id.rawValue
                })
                for id in ModuleID.allCases {
                    var value = ShellPreferences(order: order, disabled: disabled, last: id.rawValue)
                    let original = value
                    value.normalize()
                    precondition(original == value)
                    for selection in ModuleID.allCases {
                        var next = value
                        next.select(selection)
                        precondition(next.current == (value.enabled(selection) ? selection : value.current))
                        let stored = try JSONEncoder().encode(next)
                        precondition(ShellPreferences.restore(stored) == next)
                        let current = next.current
                        next.reorder(Array(next.order.reversed()))
                        precondition(next.current == current)
                        for module in all {
                            next.setEnabled(false, for: module)
                            precondition(next.enabled(next.current))
                        }
                        precondition(next.disabled.count == 2)
                        next.setEnabled(true, for: .music)
                        precondition(!next.enabled(.music))
                        for module in all { next.setEnabled(true, for: module) }
                        precondition(next.disabled.isEmpty)
                        checks += 1
                    }
                }
            }
        }
        print("PASS: \(checks) registry, recovery, ordering and activation cases")
    }
}
