import Foundation

enum ModuleID: String, CaseIterable, Identifiable {
    case games, books, film, music
    var id: String { rawValue }
}

struct ModuleDescriptor: Identifiable {
    let id: ModuleID
    let name: String
    let icon: String
    let backupLocation: String

    static let installed = [
        Self(id: .games, name: "PlayLog", icon: "gamecontroller.fill", backupLocation: "我的 · 同步与备份 · 跨设备同步（本机）"),
        Self(id: .books, name: "BookLog", icon: "books.vertical.fill", backupLocation: "我的 · 连接与导入 · 备份与恢复"),
        Self(id: .film, name: "FilmLog", icon: "film.stack.fill", backupLocation: "档案 · 设置 · 数据库备份")
    ]
}

/// Decode individual identifiers tolerantly across upgrades and module removal.
struct ShellPreferences: Codable, Equatable {
    static let storageKey = "app.darkspace.shell.preferences.v1"
    private(set) var order: [String]
    private(set) var disabled: Set<String>
    private(set) var last: String

    init(order: [String] = [], disabled: Set<String> = [], last: String = "") {
        self.order = order
        self.disabled = disabled
        self.last = last
        normalize()
    }

    mutating func normalize() {
        let ids = ModuleDescriptor.installed.map { $0.id.rawValue }
        var seen = Set<String>()
        order = (order + ids).filter { ids.contains($0) && seen.insert($0).inserted }
        disabled.formIntersection(ids)
        if disabled.count == ids.count { disabled.remove(ModuleID.games.rawValue) }
        if !order.contains(last) || disabled.contains(last) {
            last = order.first { !disabled.contains($0) } ?? ModuleID.games.rawValue
        }
    }

    static func restore(_ bytes: Data) -> Self {
        guard var value = try? JSONDecoder().decode(Self.self, from: bytes) else { return Self() }
        value.normalize()
        return value
    }

    /// A second iPad window can keep its own route while sharing module availability.
    func forWindow(_ restored: String) -> Self {
        var copy = self
        if let id = ModuleID(rawValue: restored) { copy.select(id) }
        return copy
    }

    /// Apply only the edits from this window. Selecting an app in another scene is
    /// independent of reordering and toggling. Never override a concurrent disable.
    func applying(_ draft: Self, from base: Self, opening: ModuleID?) -> Self? {
        var shared = self
        if draft.order != base.order {
            guard order == base.order || order == draft.order else { return nil }
            shared.order = draft.order
        }
        shared.disabled.formUnion(draft.disabled.subtracting(base.disabled))
        shared.disabled.subtract(base.disabled.subtracting(draft.disabled))
        guard shared.order.contains(where: { !shared.disabled.contains($0) }) else { return nil }
        shared.normalize()
        if let opening {
            guard shared.enabled(opening) else { return nil }
            shared.select(opening)
        }
        return shared
    }

    var current: ModuleID { ModuleID(rawValue: last) ?? .games }
    func enabled(_ id: ModuleID) -> Bool {
        order.contains(id.rawValue) && !disabled.contains(id.rawValue)
    }
    mutating func select(_ id: ModuleID) {
        if enabled(id) { last = id.rawValue }
    }
    mutating func setEnabled(_ on: Bool, for id: ModuleID) {
        guard order.contains(id.rawValue) else { return }
        if on { disabled.remove(id.rawValue) }
        else if order.contains(where: { $0 != id.rawValue && !disabled.contains($0) }) {
            disabled.insert(id.rawValue)
        }
        normalize()
    }
    mutating func reorder(_ ids: [String]) {
        order = ids
        normalize()
    }
}
