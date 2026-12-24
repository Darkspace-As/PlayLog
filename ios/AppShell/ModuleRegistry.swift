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
    // Optional so v1 preferences and last-used behaviour survive the upgrade.
    private(set) var launch: String?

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
        if let launch, !order.contains(launch) || disabled.contains(launch) {
            self.launch = nil
        }
        if !order.contains(last) || disabled.contains(last) {
            last = order.first { !disabled.contains($0) } ?? ModuleID.games.rawValue
        }
    }

    /// Privileged requests cannot use the tolerant repair path used by the UI.
    static func validated(_ preferences: Data?) -> Self? {
        guard let preferences, preferences.count <= 4096,
              let state = try? JSONDecoder().decode(ShellPreferences.self, from: preferences),
              state == ShellPreferences.restore(preferences),
              let fields = try? JSONSerialization.jsonObject(with: preferences) as? [String: Any],
              Set(fields.keys).isSubset(of: ["order", "disabled", "last", "launch"]),
              (fields["disabled"] as? [String])?.count == state.disabled.count,
              // All v1 keys and values are plain module IDs. Extra separators indicate duplicate keys.
              preferences.filter({ $0 == 0x3a }).count == fields.count else { return nil }
        return state
    }

    static func restore(_ bytes: Data) -> Self {
        guard var value = try? JSONDecoder().decode(Self.self, from: bytes) else { return Self() }
        value.normalize()
        return value
    }

    /// A second iPad window can keep its own route while sharing module availability.
    func forWindow(_ restored: String) -> Self {
        var copy = self
        if let id = ModuleID(rawValue: restored), enabled(id) {
            copy.select(id)
        } else if let startup {
            copy.select(startup)
        }
        return copy
    }

    var startup: ModuleID? { launch.flatMap(ModuleID.init(rawValue:)) }

    mutating func setStartup(_ id: ModuleID?) {
        if let id, !enabled(id) { return }
        launch = id?.rawValue
    }

    /// A single step has the same semantics for VoiceOver and keyboard users.
    @discardableResult
    mutating func step(_ id: ModuleID, up: Bool) -> Bool {
        guard let index = order.firstIndex(of: id.rawValue) else { return false }
        let target = index + (up ? -1 : 1)
        guard order.indices.contains(target) else { return false }
        order.swapAt(index, target)
        return true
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
        if draft.launch != base.launch {
            guard launch == base.launch || launch == draft.launch else { return nil }
            shared.launch = draft.launch
        }
        // A conflicting launch choice must not be silently dropped by normalize().
        if let startup = shared.startup, !shared.enabled(startup) { return nil }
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
