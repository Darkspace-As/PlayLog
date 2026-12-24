import Foundation

/// Identity-based relationships; names are labels and are never used as keys.
public struct CharacterEdge: Identifiable, Sendable, Equatable {
    public let id: String
    public let fromID: String
    public let toID: String
    public let kind: String?
    public let comment: String?
}
public struct CharacterNeighbor: Identifiable, Sendable {
    public var id: String { person.id }
    public let person: NovelCharacter
    public let edges: [CharacterEdge]
}
public struct CharacterNeighborhood: Sendable {
    public let center: NovelCharacter
    public let neighbors: [CharacterNeighbor]
    public let selfEdges: [CharacterEdge]
    public let remainingNeighborCount: Int
}
public struct CharacterNetwork: Sendable {
    public let people: [NovelCharacter]
    public let edges: [CharacterEdge]
    /// Relations with absent or foreign-book endpoints are never drawn or guessed.
    public let unresolvedCount: Int

    public func neighborhood(focusID: String, limit: Int = 6) throws -> CharacterNeighborhood? {
        guard (1...12).contains(limit) else { throw ReedenError.invalidMetadata }
        guard let center = people.first(where: { $0.id == focusID }) else { return nil }
        var grouped: [String: [CharacterEdge]] = [:]
        var selfEdges: [CharacterEdge] = []
        for edge in edges {
            if edge.fromID == focusID && edge.toID == focusID { selfEdges.append(edge) }
            else if edge.fromID == focusID { grouped[edge.toID, default: []].append(edge) }
            else if edge.toID == focusID { grouped[edge.fromID, default: []].append(edge) }
        }
        let order = Dictionary(uniqueKeysWithValues: people.enumerated().map { ($0.element.id, $0.offset) })
        // Keep all directed edges between a pair; only cap the diagram's neighbors.
        let connected = people.compactMap { p -> CharacterNeighbor? in
            guard let matches = grouped[p.id] else { return nil }
            return CharacterNeighbor(person: p, edges: matches)
        }.sorted { a, b in
            if a.edges.count != b.edges.count { return a.edges.count > b.edges.count }
            return order[a.id, default: Int.max] < order[b.id, default: Int.max]
        }
        return CharacterNeighborhood(center: center, neighbors: Array(connected.prefix(limit)), selfEdges: selfEdges, remainingNeighborCount: max(0, connected.count - limit))
    }

    public func people(matching query: String) -> [NovelCharacter] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return people }
        return people.filter { $0.name.localizedCaseInsensitiveContains(q) || ($0.aliases?.localizedCaseInsensitiveContains(q) ?? false) }
    }
}

extension ReedenStore {
    public func characterNetwork(account: String, bookID: String) throws -> CharacterNetwork {
        let people = try characters(account: account, bookID: bookID)
        let ids = Set(people.map(\.id))
        // Never join by name, or use endpoints from another account/book.
        let records = try rows("""
            SELECT id,json_extract(payload,'$.from_role_id'),json_extract(payload,'$.to_role_id'),json_extract(payload,'$.relation_type'),json_extract(payload,'$.comment')
            FROM source_rows WHERE account=? AND kind='book_character_relation' AND book_id=? ORDER BY id
            """, [account, bookID]) { s in
            (str(s,0),str(s,1),str(s,2),str(s,3),str(s,4))
        }
        var edges: [CharacterEdge] = []
        var unresolved = 0
        for (id, from, to, kind, comment) in records {
            guard let id, let from, let to, ids.contains(from), ids.contains(to) else { unresolved += 1; continue }
            edges.append(.init(id: id, fromID: from, toID: to, kind: kind, comment: comment))
        }
        return CharacterNetwork(people: people, edges: edges, unresolvedCount: unresolved)
    }
}
