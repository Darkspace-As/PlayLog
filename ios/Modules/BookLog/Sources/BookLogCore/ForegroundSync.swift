import Foundation

/// User-authorized connection to a specific .red backup, not a Reeden live sync directory.
/// Store this object only in the host's protected credential store; do not serialize to logs/backups.
public struct DAVConnectionSettings: Codable, Sendable, Equatable {
    public let root:String,path:String,user:String,password:String,autoRefresh:Bool
    public let receiptScope:UUID
    public let refreshWhileOpen: Bool
    public init(root:String,path:String,user:String,password:String,autoRefresh:Bool,receiptScope:UUID=UUID(),refreshWhileOpen:Bool=false)throws {
        guard root.utf8.count<=4096,path.utf8.count<=4096,let url=URL(string:root),path.lowercased().hasSuffix(".red") else{throw BackupSyncError.unsupportedResource}
        let dav=try WebDAVReadOnly(root:url);_ = try dav.download(segments:path.components(separatedBy:"/"))
        if !user.isEmpty || !password.isEmpty {_ = try DAVCredentials(username:user,password:password)}
        self.refreshWhileOpen = autoRefresh && refreshWhileOpen
        self.root=root;self.path=path;self.user=user;self.password=password;self.autoRefresh=autoRefresh;self.receiptScope=receiptScope
    }
    /// A change of endpoint, selected object, identity or secret always starts a fresh namespace.
    public func sameResourceAndAuthorization(as old:Self)->Bool {
        root==old.root && path==old.path && user==old.user && password==old.password
    }
    public func retainingScope(from old:Self?)throws->Self {
        guard let old, sameResourceAndAuthorization(as:old) else{return try .init(root:root,path:path,user:user,password:password,autoRefresh:autoRefresh,refreshWhileOpen:refreshWhileOpen)}
        return try .init(root:root,path:path,user:user,password:password,autoRefresh:autoRefresh,receiptScope:old.receiptScope,refreshWhileOpen:refreshWhileOpen)
    }
    public func validated()throws->Self {try .init(root:root,path:path,user:user,password:password,autoRefresh:autoRefresh,receiptScope:receiptScope,refreshWhileOpen:refreshWhileOpen)}
    // Old Keychain blobs without a scope are deliberately given a fresh cache namespace.
    private enum CodingKeys:String,CodingKey {case root,path,user,password,autoRefresh,receiptScope,refreshWhileOpen}
    public init(from decoder:Decoder)throws {
        let c=try decoder.container(keyedBy:CodingKeys.self)
        try self.init(root:c.decode(String.self,forKey:.root),path:c.decode(String.self,forKey:.path),user:c.decode(String.self,forKey:.user),password:c.decode(String.self,forKey:.password),autoRefresh:c.decode(Bool.self,forKey:.autoRefresh),receiptScope:c.decodeIfPresent(UUID.self,forKey:.receiptScope) ?? UUID(),refreshWhileOpen:c.decodeIfPresent(Bool.self,forKey:.refreshWhileOpen) ?? false)
    }
}
public extension DAVConnectionSettings {
    /// A saved connection alone never implies permission for periodic checks.
    func permitsAutomaticRefresh(hostAllowed: Bool, active: Bool, periodic: Bool) -> Bool {
        hostAllowed && active && autoRefresh && (!periodic || refreshWhileOpen)
    }
}

/// In-memory per-archive throttle. No promise of background scheduling or real-time sync.
public struct ForegroundSyncGate:Sendable {
    public static let defaultInterval: TimeInterval = 15 * 60
    private var attempts:[String:Date]=[:]
    public let minimumInterval:TimeInterval
    public init(minimumInterval:TimeInterval=ForegroundSyncGate.defaultInterval){self.minimumInterval=max(60,minimumInterval)}
    public mutating func begin(archive:String,enabled:Bool,now:Date=Date())->Bool {
        guard enabled,!archive.isEmpty else{return false}
        if let last=attempts[archive],now>=last,now.timeIntervalSince(last)<minimumInterval{return false}
        attempts[archive]=now;return true
    }
    public mutating func forget(archive:String){attempts.removeValue(forKey:archive)}
}
extension ReedenStore {
    public func forgetSyncReceipts(account:String)throws {try exec("DELETE FROM sync_receipts WHERE account=?",[account])}
}
