import Foundation

// Same platform + store ID is authoritative. Legacy records without an ID
// attach only when the same platform/title has exactly one known ID.
struct GameIdentity {
    private var links: [GroupMember:String] = [:]
    private var names: [String:String] = [:]
    private var candidates: [String:Set<String>] = [:]
    private static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in:.whitespacesAndNewlines).precomposedStringWithCompatibilityMapping.lowercased()
    }
    private static func join(_ values:[String]) -> String {
        values.map { "\($0.utf8.count):\($0)" }.joined()
    }
    private static func titleKey(_ row:Session) -> String {
        join([normalized(row.platform),normalized(row.title)])
    }
    init(_ rows:[Session],links:[GameGroup] = []) {
        for group in links {
            names["group:"+group.id] = group.title
            for member in group.members { self.links[member] = "group:"+group.id }
        }
        for row in rows where row.deleted != true {
            if let value = row.appId?.trimmingCharacters(in:.whitespacesAndNewlines),!value.isEmpty {
                candidates[Self.titleKey(row),default:[]].insert(value)
            }
        }
    }
    func appID(_ row:Session) -> String? {
        if let value = row.appId?.trimmingCharacters(in:.whitespacesAndNewlines),!value.isEmpty { return value }
        let matches = candidates[Self.titleKey(row)] ?? []
        return matches.count == 1 ? matches.first : nil
    }
    func member(_ row:Session) -> GroupMember? {
        appID(row).map { GroupMember(platform:Self.normalized(row.platform),appId:$0) }
    }
    func title(_ rows:[Session]) -> String {
        if let first = rows.first, let title = names[key(first)] { return title }
        return rows.first(where:{$0.kind == "library"})?.title ?? rows.first?.title ?? ""
    }
    func key(_ row:Session) -> String {
        let platform = Self.normalized(row.platform)
        if let member = member(row) { return links[member] ?? Self.join([platform,"id",member.appId]) }
        return Self.join([platform,"title",Self.normalized(row.title)])
    }
    func groups(_ rows:[Session]) -> [String:[Session]] { Dictionary(grouping:rows,by:key) }
}
