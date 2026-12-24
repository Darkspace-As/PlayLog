#if os(iOS)
import Foundation
import Security
import LocalAuthentication
import BookLogCore

// Separate service and archive account. Never store credentials in UserDefaults or SQLite.
enum ConnectionKeychain {
    private static let service="app.darkspace.booklog.webdav.v1"
    enum Failure:Error {case unavailable,invalidArchive}
    private static func query(archive:String)throws->[String:Any] {
        guard archive=="original" || UUID(uuidString:archive)?.uuidString==archive else{throw Failure.invalidArchive}
        return [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:"reeden.local-import/"+archive,kSecAttrSynchronizable as String:false]
    }
    static func load(archive:String, noninteractive:Bool=false)throws->DAVConnectionSettings? {
        var q=try query(archive:archive);q[kSecReturnData as String]=true;q[kSecMatchLimit as String]=kSecMatchLimitOne
        if noninteractive {
            let context = LAContext()
            context.interactionNotAllowed = true
            q[kSecUseAuthenticationContext as String] = context
        }
        var item:CFTypeRef?;let status=SecItemCopyMatching(q as CFDictionary,&item)
        if status==errSecItemNotFound{return nil};guard status==errSecSuccess,let data=item as? Data else{throw Failure.unavailable}
        return try JSONDecoder().decode(DAVConnectionSettings.self,from:data).validated()
    }
    static func save(_ settings:DAVConnectionSettings,archive:String)throws {
        let data=try JSONEncoder().encode(settings.validated()),q=try query(archive:archive)
        let values:[String:Any]=[kSecValueData as String:data,kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let status=SecItemUpdate(q as CFDictionary,values as CFDictionary)
        if status==errSecSuccess{return};guard status==errSecItemNotFound else{throw Failure.unavailable}
        let add=q.merging(values){_,new in new};guard SecItemAdd(add as CFDictionary,nil)==errSecSuccess else{throw Failure.unavailable}
    }
    static func remove(archive:String)throws {let status=SecItemDelete(try query(archive:archive) as CFDictionary);guard status==errSecSuccess || status==errSecItemNotFound else{throw Failure.unavailable}}
}
#endif
