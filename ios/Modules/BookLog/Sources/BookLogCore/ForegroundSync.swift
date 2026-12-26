import Foundation

/// User-authorized connection to a specific .red backup, not a Reeden live sync directory.
/// Store this object only in the host's protected credential store; do not serialize to logs/backups.
public struct DAVConnectionSettings: Codable, Sendable, Equatable {
    public let root:String,path:String,user:String,password:String,autoRefresh:Bool
    public let receiptScope:UUID
    public let refreshWhileOpen: Bool
    public private(set) var allowsCellularForAutomatic = true
    private(set) var backgroundGrant: BookBackgroundGrant?
    private(set) var foregroundGrant: BookBackgroundGrant?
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
        var value = try Self(root:root,path:path,user:user,password:password,autoRefresh:autoRefresh,receiptScope:old.receiptScope,refreshWhileOpen:refreshWhileOpen)
        value.allowsCellularForAutomatic = old.allowsCellularForAutomatic
        value.backgroundGrant = old.backgroundGrant
        if autoRefresh && old.autoRefresh && refreshWhileOpen == old.refreshWhileOpen {
            value.foregroundGrant = old.foregroundGrant
        }
        return value
    }
    public func validated() throws -> Self {
        var value = try Self(root: root, path: path, user: user, password: password, autoRefresh: autoRefresh,
                             receiptScope: receiptScope, refreshWhileOpen: refreshWhileOpen)
        value.allowsCellularForAutomatic = allowsCellularForAutomatic
        if backgroundGrant?.scope == receiptScope { value.backgroundGrant = backgroundGrant }
        if autoRefresh && foregroundGrant?.scope == receiptScope { value.foregroundGrant = foregroundGrant }
        return value
    }
    /// The grant lives only with the existing device-only Keychain item.
    /// A restored database, new account or replacement of the selected file
    /// requires fresh consent even when the archive selector reads "original".
    public func settingBackgroundRefresh(_ enabled: Bool, location: BookArchiveLocation) throws -> Self {
        var copy = self
        copy.backgroundGrant = enabled ? try BookBackgroundGrant(location: location, scope: receiptScope) : nil
        return copy
    }
    public func allowsBackgroundRefresh(at location: BookArchiveLocation) throws -> Bool {
        guard let backgroundGrant, backgroundGrant.scope == receiptScope else { return false }
        return try backgroundGrant.matches(location: location)
    }
    public func settingForegroundRefresh(_ enabled: Bool, whileOpen: Bool,
                                         location: BookArchiveLocation) throws -> Self {
        var changed = try Self(root: root, path: path, user: user, password: password, autoRefresh: enabled,
                               receiptScope: receiptScope, refreshWhileOpen: whileOpen)
        changed.allowsCellularForAutomatic = allowsCellularForAutomatic
        changed.backgroundGrant = backgroundGrant
        changed.foregroundGrant = enabled ? try BookBackgroundGrant(location: location, scope: receiptScope) : nil
        return changed
    }

    public func settingAutomaticCellularAccess(_ allowed: Bool) -> Self {
        var copy = self
        copy.allowsCellularForAutomatic = allowed
        return copy
    }

    public func allowsForegroundRefresh(at location: BookArchiveLocation) throws -> Bool {
        guard autoRefresh, let foregroundGrant, foregroundGrant.scope == receiptScope else { return false }
        return try foregroundGrant.matches(location: location)
    }

    // Persist only a local scope fingerprint, never an endpoint or credential.
    var automaticPauseKey: String {
        get throws { "booklog:reeden-denied:1:" + (try BookExchangeFile.fingerprint(Data(receiptScope.uuidString.utf8))) }
    }

    public func automaticAccessPaused(at location: BookArchiveLocation, account: String = "reeden.local-import") throws -> Bool {
        try DatabaseBoundary.hasReceipt(location.activeURL(), account: account, resource: automaticPauseKey)
    }

    /// Called from the writer immediately before COMMIT. Never prompt for
    /// access here. Revocation and re-enabling issue distinct consent nonces.
    func confirmAuthorization(current: Self?, at location: BookArchiveLocation, background: Bool) throws {
        try Task.checkCancellation()
        guard let current, current.receiptScope == receiptScope,
              current.sameResourceAndAuthorization(as: self),
              current.allowsCellularForAutomatic == allowsCellularForAutomatic,
              let grant = background ? backgroundGrant : foregroundGrant,
              grant.scope == receiptScope,
              (background ? current.backgroundGrant : current.foregroundGrant) == grant,
              background || (autoRefresh && current.autoRefresh && current.refreshWhileOpen == refreshWhileOpen),
              try grant.matchesFile(location: location)
        else { throw CancellationError() }
    }

    // Old Keychain blobs without a scope are deliberately given a fresh cache namespace.
    private enum CodingKeys:String,CodingKey {case root,path,user,password,autoRefresh,receiptScope,refreshWhileOpen,backgroundGrant,foregroundGrant,allowsCellularForAutomatic}
    public init(from decoder:Decoder)throws {
        let c=try decoder.container(keyedBy:CodingKeys.self)
        try self.init(root:c.decode(String.self,forKey:.root),path:c.decode(String.self,forKey:.path),user:c.decode(String.self,forKey:.user),password:c.decode(String.self,forKey:.password),autoRefresh:c.decode(Bool.self,forKey:.autoRefresh),receiptScope:c.decodeIfPresent(UUID.self,forKey:.receiptScope) ?? UUID(),refreshWhileOpen:c.decodeIfPresent(Bool.self,forKey:.refreshWhileOpen) ?? false)
        allowsCellularForAutomatic = try c.decodeIfPresent(Bool.self, forKey: .allowsCellularForAutomatic) ?? true
        if let grant = try? c.decode(BookBackgroundGrant.self, forKey: .backgroundGrant), grant.scope == receiptScope {
            backgroundGrant = grant
        }
        if autoRefresh, let grant = try? c.decode(BookBackgroundGrant.self, forKey: .foregroundGrant), grant.scope == receiptScope {
            foregroundGrant = grant
        }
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
    public func forgetSyncReceipts(account: String) throws {
        try exec("""
            DELETE FROM sync_receipts WHERE account=? AND resource NOT IN (?,?)
                AND substr(resource,1,length(?))<>?
            """, [account, ExchangeCursor.resource, PendingBookExchange.resource,
                  ExchangeCursor.retiredPrefix, ExchangeCursor.retiredPrefix])
    }
}
