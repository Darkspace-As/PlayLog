import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum CatalogError: Error, Equatable {
    case invalidQuery, unavailable, rateLimited, duplicate
}

public struct CatalogEdition: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let author: String?
    public let editionTitle: String?
    public let publisher: String?
    public let isbn: String?
    public var label: String { (editionTitle ?? title) + " · Open Library " + id }
}

public enum CatalogField: String, Sendable { case title, isbn }

/// The caller supplies a deliberate user query. No access to a store or credentials.
public actor OpenLibrarySearch {
    public static let shared = OpenLibrarySearch()
    private var nextAttempt = Date.distantPast
    private var active = false
    private let send: @Sendable (URLRequest) async throws -> Data
    private static let maxBytes = 512 * 1024

    private init() {
        send = { request in
            let transfer = BoundedDAVTransport.Transfer(limit: Self.maxBytes, statuses: [200], resourceTimeout: 20)
            return try await transfer.start(request).data
        }
    }

    init(send: @escaping @Sendable (URLRequest) async throws -> Data) { self.send = send }

    static func isbn(_ raw: String) -> String? {
        let value = raw.replacingOccurrences(of: "-", with: "").replacingOccurrences(of: " ", with: "").uppercased()
        let bytes = Array(value.utf8)
        guard [10,13].contains(bytes.count) else { return nil }
        var sum = 0
        for (index, byte) in bytes.enumerated() {
            if index == 9, bytes.count == 10, byte == 88 { sum += 10; continue }
            guard (48...57).contains(byte) else { return nil }
            let weight = bytes.count == 10 ? 10-index : (index.isMultiple(of: 2) ? 1 : 3)
            sum += Int(byte-48) * weight
        }
        if bytes.count == 10 { return sum.isMultiple(of: 11) ? value : nil }
        guard value.hasPrefix("978") || value.hasPrefix("979"), sum.isMultiple(of: 10) else { return nil }
        return value
    }

    /// ISBN-10 and its corresponding 978 ISBN-13 describe one edition.
    /// An ISBN-13 with prefix 979 has no ISBN-10 equivalent.
    static func editionCodes(_ raw: String?) -> (primary: String?, alternate: String?) {
        guard let raw, let code = isbn(raw) else { return (nil, nil) }
        if code.count == 13 {
            guard code.hasPrefix("978") else { return (code, nil) }
            let body = String(code.dropFirst(3).prefix(9))
            let sum = body.utf8.enumerated().reduce(0) { total, pair in
                total + Int(pair.element - 48) * (10 - pair.offset)
            }
            let check = (11 - sum % 11) % 11
            return (code, body + (check == 10 ? "X" : String(check)))
        }
        let body = "978" + String(code.prefix(9))
        let sum = body.utf8.enumerated().reduce(0) { total, pair in
            total + Int(pair.element - 48) * (pair.offset.isMultiple(of: 2) ? 1 : 3)
        }
        return (body + String((10 - sum % 10) % 10), code)
    }

    static func request(field: CatalogField, text: String) throws -> URLRequest {
        var query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, query.utf8.count <= 256, !query.unicodeScalars.contains(where: {
            CharacterSet.controlCharacters.contains($0)
        }) else { throw CatalogError.invalidQuery }
        if field == .isbn {
            guard let value = isbn(query) else { throw CatalogError.invalidQuery }
            query = value
        }
        var parts = URLComponents()
        parts.scheme = "https"
        parts.host = "openlibrary.org"
        parts.path = "/search.json"
        parts.queryItems = [
            .init(name: field.rawValue, value: query),
            .init(name: "fields", value: "key,title,author_name,editions,editions.key,editions.title,editions.publisher,editions.isbn"),
            .init(name: "limit", value: "10")
        ]
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        guard let url = parts.url else { throw CatalogError.invalidQuery }
        var request = URLRequest(url: url, timeoutInterval: 12)
        request.httpMethod = "GET"
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("BookLog/1.0 (https://github.com/Darkspace-As/PlayLog)", forHTTPHeaderField: "User-Agent")
        return request
    }

    public func search(field: CatalogField, text: String) async throws -> [CatalogEdition] {
        let request = try Self.request(field: field, text: text)
        try Task.checkCancellation()
        guard !active, Date() >= nextAttempt else { throw CatalogError.rateLimited }
        active = true
        nextAttempt = Date().addingTimeInterval(2)
        defer { active = false }
        do {
            let data = try await send(request)
            try Task.checkCancellation()
            return try Self.decode(data, requiredISBN: field == .isbn ? Self.isbn(text.trimmingCharacters(in: .whitespacesAndNewlines)) : nil)
        } catch BackupSyncError.httpStatus(429) {
            nextAttempt = Date().addingTimeInterval(60)
            throw CatalogError.rateLimited
        } catch {
            try Task.checkCancellation()
            throw CatalogError.unavailable
        }
    }

    static func decode(_ data: Data, requiredISBN: String? = nil) throws -> [CatalogEdition] {
        guard data.count <= maxBytes,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let docs = root["docs"] as? [[String: Any]] else { throw CatalogError.unavailable }
        func clean(_ value: Any?) -> String? {
            guard let raw = value as? String else { return nil }
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !value.isEmpty, value.utf8.count <= 1024, !value.contains("\0") else { return nil }
            return value
        }
        var seen = Set<String>(), results = [CatalogEdition]()
        for work in docs.prefix(10) {
            guard let title = clean(work["title"]),
                  let editions = work["editions"] as? [String: Any],
                  let rows = editions["docs"] as? [[String: Any]] else { continue }
            let authors = (work["author_name"] as? [String] ?? []).compactMap(clean).joined(separator: "、")
            for row in rows.prefix(10) {
                guard let key = clean(row["key"]), key.range(of: #"^/books/OL[0-9]{1,20}M$"#, options: .regularExpression) != nil else { continue }
                let codes = (row["isbn"] as? [String] ?? []).compactMap(isbn)
                if let requiredISBN, !codes.contains(requiredISBN) { continue }
                guard seen.insert(key).inserted else { continue }
                // Never attach a work-wide ISBN or publisher to a specific edition.
                let publishers = (row["publisher"] as? [String] ?? []).compactMap(clean).joined(separator: "、")
                let code = requiredISBN ?? codes.first(where: { $0.count == 13 }) ?? codes.first
                results.append(CatalogEdition(id: String(key.dropFirst(7)), title: title,
                    author: clean(authors), editionTitle: clean(row["title"]), publisher: clean(publishers), isbn: code))
                if results.count == 10 { return results }
            }
        }
        return results
    }
}

extension ReedenStore {
    /// Save only on explicit confirmation. Existing editions and source metadata stay untouched.
    public func addCatalogEdition(account: String, item: CatalogEdition) throws -> LibraryWork {
        try exec("BEGIN IMMEDIATE")
        do {
            try requireSourceAvailable(account: account)
            let codes = OpenLibrarySearch.editionCodes(item.isbn)
            let duplicates = try rows("""
                SELECT 1 FROM editions_v5 WHERE account=?
                AND (substr(label,-length(?))=? OR replace(replace(upper(isbn),'-',''),' ','') IN (?,?)) LIMIT 1
                """, [account, " · Open Library " + item.id, " · Open Library " + item.id, codes.primary, codes.alternate]) { _ in true }
            guard duplicates.isEmpty else { throw CatalogError.duplicate }
            let work = try createWork(account: account, title: item.title, author: item.author)
            _ = try createEdition(account: account, workID: work.id, label: item.label, isbn: item.isbn, publisher: item.publisher)
            try Task.checkCancellation()
            try exec("COMMIT")
            return work
        } catch {
            try? exec("ROLLBACK")
            throw error
        }
    }
}
