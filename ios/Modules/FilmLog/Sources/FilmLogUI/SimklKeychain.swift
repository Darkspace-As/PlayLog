#if os(iOS)
import Foundation
import Security
import FilmLogCore

extension LibraryModel: SimklArchive {}

extension SimklConnection {
    convenience init(profile: UUID, directory: URL?) {
        let namespace = directory.map { filmSourceID(provider: .simkl, identity: $0.standardizedFileURL.path).uuidString }
        let keychain = SimklKeychain(slot: profile.uuidString + "." + (namespace ?? "primary"))
        self.init(vault: keychain)
    }
}

private struct SimklKeychain: SimklVault {
    let slot: String
    private var key: [String:Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "app.darkspace.filmlog.simkl.oauth2",
         kSecAttrAccount as String: slot,
         kSecAttrSynchronizable as String: false]
    }
    func read() throws -> Data? {
        var query = key
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let bytes = result as? Data else { throw FilmError.storage("simkl read") }
        return bytes
    }

    func save(_ data: Data, new: Bool) throws {
        if new {
            var query = key
            query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            query[kSecValueData as String] = data
            guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else { throw FilmError.storage("simkl create") }
        } else {
            let attributes = [kSecValueData as String: data]
            guard SecItemUpdate(key as CFDictionary, attributes as CFDictionary) == errSecSuccess else {
                throw FilmError.storage("simkl update")
            }
        }
    }

    func remove() throws {
        let status = SecItemDelete(key as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw FilmError.storage("simkl delete") }
    }
}
#endif
