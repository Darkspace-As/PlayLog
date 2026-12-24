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
