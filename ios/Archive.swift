import Foundation
import Security

enum Archive {
    private static var url: URL {
        URL.applicationSupportDirectory.appending(path:"playlog-cache.json")
    }
    struct Cache: Codable { let host: String; let rows: [Session] }
    static func read(_ host: String) -> [Session] {
        guard let data = try? Data(contentsOf:url),
              let cache = try? JSONDecoder().decode(Cache.self,from:data),
              cache.host == host else { return [] }
        return cache.rows
    }
    static func write(_ host: String, _ rows: [Session]) throws {
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(Cache(host:host,rows:rows)).write(to:url,options:[.atomic,.completeFileProtection])
    }
    static let query: [String:Any] = [
        kSecClass as String:kSecClassGenericPassword,
        kSecAttrService as String:"app.darkspace.playlog.sync",
        kSecAttrAccount as String:"owner"
    ]
    static func remember(_ host: String,_ key: String) throws {
        var q = query
        q[kSecValueData as String] = try JSONEncoder().encode([host,key])
        q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        SecItemDelete(query as CFDictionary)
        guard SecItemAdd(q as CFDictionary,nil) == errSecSuccess else { throw CocoaError(.fileWriteUnknown) }
    }
    static func credentials(_ host: String) -> String? {
        var q = query
        q[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary,&item) == errSecSuccess,
              let data = item as? Data,
              let values = try? JSONDecoder().decode([String].self,from:data),
              values.count == 2, values[0] == host else { return nil }
        return values[1]
    }
    static func clear() {
        SecItemDelete(query as CFDictionary)
        try? FileManager.default.removeItem(at:url)
    }
}

// Independent from the disposable server cache, including on disconnect.
enum LocalJournal {
    static let url = URL.applicationSupportDirectory.appending(path:"playlog-local.json")

    static func read() throws -> [Session] {
        do { return try JSONDecoder().decode([Session].self,from:Data(contentsOf:url)) }
        catch CocoaError.fileReadNoSuchFile { return [] }
    }

    static func save(_ changes: [Session]) throws -> [Session] {
        let saved = try read()
        var index = Dictionary(uniqueKeysWithValues:saved.map { ($0.id,$0) })
        for var row in changes {
            let previous = index[row.id]?.rev ?? 0
            if row.kind != "library" && previous != row.rev { throw SyncProblem.conflict }
            row.rev = previous + 1
            if row.deleted == true { index.removeValue(forKey:row.id) }
            else { index[row.id] = row }
        }
        let result = index.values.sorted { $0.start == $1.start ? $0.id < $1.id : $0.start > $1.start }
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(result).write(to:url,options:[.atomic,.completeFileProtection])
        return result
    }
}
