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
