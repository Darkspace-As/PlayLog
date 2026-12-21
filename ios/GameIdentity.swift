import Foundation

// Same platform + store ID is authoritative. Legacy records without an ID
// attach only when the same platform/title has exactly one known ID.
struct GameIdentity {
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
    init(_ rows:[Session]) {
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
    func key(_ row:Session) -> String {
        let platform = Self.normalized(row.platform)
        if let id = appID(row) { return Self.join([platform,"id",id]) }
        return Self.join([platform,"title",Self.normalized(row.title)])
    }
    func groups(_ rows:[Session]) -> [String:[Session]] { Dictionary(grouping:rows,by:key) }
}
