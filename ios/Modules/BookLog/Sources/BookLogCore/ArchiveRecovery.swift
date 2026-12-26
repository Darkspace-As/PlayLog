import Foundation

public struct RecoveryPreview: Identifiable,Sendable {
    public let id:UUID,sourceBooks:Int?,personalWorks:Int?,notes:Int?,sourceSeconds:Int?,manualSeconds:Int?
    public let privacyHeld:Bool
}
public struct ArchiveChoice: Identifiable,Sendable,Equatable {
    public let id:String,created:Date?,isActive:Bool
    public var isOriginal:Bool {id=="original"}
}
public struct BookArchiveInventory: Sendable {
    public let choices: [ArchiveChoice]
    /// A file-size snapshot only. WAL, caches and temporary files are excluded.
    public let mainFileBytes: [String: Int64]
}

public enum ArchiveRecoveryError:Error,Equatable {case invalidSelection,missingArchive,busy,integrity}

/// Local archive selection never replaces an open SQLite file. The pointer contains
/// only an original/UUID identifier, not an arbitrary path. This is module-owned.
public struct BookArchiveLocation:Sendable {
    // The app is the sole writer. Different recovery actors may stage files
    // concurrently, but the final compare-and-select must be process-wide.
    private static let selectionLock = NSLock()
    public let original:URL
    private var root:URL{original.deletingLastPathComponent()}
    private var pointer:URL{root.appendingPathComponent("booklog-active-archive.txt")}
    public var recoveredDirectory:URL{root.appendingPathComponent("RecoveredArchives",isDirectory:true)}
    public init(original:URL){self.original=original.standardizedFileURL}
    private func rejectLink(_ url: URL) throws {
        guard url.isFileURL,
              (try? FileManager.default.destinationOfSymbolicLink(atPath: url.path)) == nil
        else { throw ArchiveRecoveryError.invalidSelection }
    }

    func prepareRecoveredDirectory() throws {
        try rejectLink(root)
        try rejectLink(recoveredDirectory)
        try FileManager.default.createDirectory(at: recoveredDirectory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try rejectLink(recoveredDirectory)
    }

    public func activeID()throws->String {
        try rejectLink(root)
        try rejectLink(pointer)
        guard FileManager.default.fileExists(atPath:pointer.path) else{return "original"}
        let values=try pointer.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]);guard values.isRegularFile==true,values.isSymbolicLink != true,(values.fileSize ?? 1000)<=64 else{throw ArchiveRecoveryError.invalidSelection}
        let id=try String(contentsOf:pointer,encoding:.utf8);guard id=="original" || UUID(uuidString:id)?.uuidString==id else{throw ArchiveRecoveryError.invalidSelection};return id
    }
    public func databaseURL(id:String)throws->URL {
        try rejectLink(root)
        if id=="original" {try rejectLink(original);return original}
        guard UUID(uuidString:id)?.uuidString==id else{throw ArchiveRecoveryError.invalidSelection}
        let folder=recoveredDirectory.appendingPathComponent(id,isDirectory:true),url=folder.appendingPathComponent("BookLog.sqlite")
        for dir in [recoveredDirectory,folder] {let v=try dir.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]);guard v.isDirectory==true,v.isSymbolicLink != true else{throw ArchiveRecoveryError.missingArchive}}
        let v=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey]);guard v.isRegularFile==true,v.isSymbolicLink != true else{throw ArchiveRecoveryError.missingArchive};return url
    }
    public func activeURL()throws->URL {let id=try activeID(),url=try databaseURL(id:id);if FileManager.default.fileExists(atPath:pointer.path),!FileManager.default.fileExists(atPath:url.path){throw ArchiveRecoveryError.missingArchive};return url}
    public func choices()throws->[ArchiveChoice] {
        try rejectLink(recoveredDirectory)
        let active=try activeID();var result=[ArchiveChoice(id:"original",created:nil,isActive:active=="original")]
        guard FileManager.default.fileExists(atPath:recoveredDirectory.path) else{return result}
        for folder in try FileManager.default.contentsOfDirectory(at:recoveredDirectory,includingPropertiesForKeys:[.creationDateKey],options:[.skipsHiddenFiles]) {
            let id=folder.lastPathComponent;guard (try? databaseURL(id:id)) != nil else{continue};let date=try? folder.resourceValues(forKeys:[.creationDateKey]).creationDate;result.append(ArchiveChoice(id:id,created:date,isActive:active==id))
        }
        return [result[0]]+result.dropFirst().sorted{($0.created ?? .distantPast)>($1.created ?? .distantPast)}
    }
    func withSelectionLocked<T>(_ action: () throws -> T) rethrows -> T {
        Self.selectionLock.lock()
        defer { Self.selectionLock.unlock() }
        return try action()
    }
    func select(_ id:String, expected: String)throws {
        Self.selectionLock.lock()
        defer { Self.selectionLock.unlock() }
        try Task.checkCancellation()
        guard try activeID() == expected else { throw ArchiveRecoveryError.invalidSelection }
        let url=try databaseURL(id:id);guard FileManager.default.fileExists(atPath:url.path) else{throw ArchiveRecoveryError.missingArchive}
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true)
        try Data(id.utf8).write(to:pointer,options:.atomic)
    }
}

/// One recovery preview at a time. The original and all activated recoveries are kept.
public actor ArchiveRecoveryCoordinator {
    private let location:BookArchiveLocation,account:String
    private struct Pending: Sendable {
        let id: UUID
        let url: URL
        let folder: URL
        let previous: String
    }
    private var pending: Pending?
    deinit {
        if let pending { try? FileManager.default.removeItem(at: pending.folder) }
    }
    private var busy=false
    let capacity: BookCloudStorage.Capacity
    public init(location: BookArchiveLocation, account: String) {
        self.init(location: location, account: account, capacity: { try BookCloudStorage.available($0) })
    }

    init(location: BookArchiveLocation, account: String, capacity: @escaping BookCloudStorage.Capacity) {
        self.location = location
        self.account = account
        self.capacity = capacity
    }

    public func inventory() throws -> BookArchiveInventory {
        let choices = try location.choices()
        var sizes: [String: Int64] = [:]
        for choice in choices {
            try Task.checkCancellation()
            guard let url = try? location.databaseURL(id: choice.id),
                  let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
                  info.isRegularFile == true, info.isSymbolicLink != true, let size = info.fileSize else { continue }
            sizes[choice.id] = Int64(size)
        }
        guard try location.activeID() == choices.first(where: \.isActive)?.id else {
            throw ArchiveRecoveryError.invalidSelection
        }
        return BookArchiveInventory(choices: choices, mainFileBytes: sizes)
    }

    public func prepare(from input:URL,using current:ReedenStore) async throws->RecoveryPreview {
        guard !busy else{throw ArchiveRecoveryError.busy};busy=true;defer{busy=false};cancelPending()
        let previous = try location.activeID()
        try Task.checkCancellation()
        // A staged candidate coexists with the vacuumed snapshot and its working files.
        try BookCloudStorage.preflight(bytes: PortableBackup.selectedSize(input), copies: 4,
                                       directory: FileManager.default.temporaryDirectory, available: capacity)
        let folder=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        do {
            let raw=try PortableBackup.isPackage(input) ? PortableBackup.unpack(input,directory:folder):input
            let staged=try await current.stageRecovery(from:raw,directory:folder)
            if raw != input {try? FileManager.default.removeItem(at:raw.deletingLastPathComponent())}
            // Open only the staged copy, migrating older supported versions if necessary.
            let candidate=try ReedenStore(path:staged.path),report=try await candidate.integrity(account:account)
            guard report.healthy else{throw ArchiveRecoveryError.integrity}
            let held=try await candidate.sourcePrivacyHold(account:account) != nil
            let summary=held ? nil : try await candidate.summary(account:account)
            let personal=held ? nil : try await candidate.localWorkCount(account:account)
            let manual=held ? nil : try await candidate.manualSeconds(account:account)
            // Export a standalone copy to eliminate all live WAL dependency before activation.
            let export=try await candidate.exportSnapshot(directory:folder)
            try Task.checkCancellation()
            guard try location.activeID() == previous else { throw ArchiveRecoveryError.invalidSelection }
            let id = UUID()
            pending = Pending(id: id, url: export, folder: folder, previous: previous)
            return RecoveryPreview(id:id,sourceBooks:summary?.books,personalWorks:personal,notes:summary?.notes,sourceSeconds:summary?.seconds,manualSeconds:manual,privacyHeld:held)
        }catch{try? FileManager.default.removeItem(at:folder);throw error}
    }
    public func activate(previewID:UUID,using current:ReedenStore) async throws->String {
        guard !busy else{throw ArchiveRecoveryError.busy};guard let pending,pending.id==previewID else{throw ArchiveRecoveryError.invalidSelection};busy=true;defer{busy=false}
        guard try location.activeID() == pending.previous else {
            cancelPending()
            throw ArchiveRecoveryError.invalidSelection
        }
        try location.prepareRecoveredDirectory()
        try BookCloudStorage.preflight(bytes: PortableBackup.selectedSize(pending.url), copies: 1,
                                       directory: location.recoveredDirectory, available: capacity)
        let staged=try await current.stageRecovery(from:pending.url,directory:location.recoveredDirectory)
        let id=staged.deletingLastPathComponent().lastPathComponent
        do{let candidate=try ReedenStore(path:staged.path),report=try await candidate.integrity(account:account);guard report.healthy else{throw ArchiveRecoveryError.integrity};try location.select(id,expected:pending.previous);cancelPending();return id}
        catch{try? FileManager.default.removeItem(at:staged.deletingLastPathComponent());throw error}
    }
    /// A new empty archive has no inherited source credentials, consent, or records.
    /// Keeps the current archive intact, including any privacy hold.
    public func createEmptyArchive() async throws -> String {
        guard !busy else{throw ArchiveRecoveryError.busy};busy=true;defer{busy=false}
        cancelPending();try Task.checkCancellation()
        let previous = try location.activeID()
        try location.prepareRecoveredDirectory()
        let id=UUID().uuidString,folder=location.recoveredDirectory.appendingPathComponent(id,isDirectory:true)
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:false)
        do {
            let url=folder.appendingPathComponent("BookLog.sqlite"),candidate=try ReedenStore(path:url.path)
            let report=try await candidate.integrity(account:account)
            guard report.healthy else{throw ArchiveRecoveryError.integrity}
            try Task.checkCancellation();try location.select(id,expected:previous);return id
        }catch{try? FileManager.default.removeItem(at:folder);throw error}
    }
    public func switchTo(_ id:String) async throws {
        guard !busy else{throw ArchiveRecoveryError.busy};busy=true;defer{busy=false}
        let previous = try location.activeID()
        try Task.checkCancellation()
        let url=try location.databaseURL(id:id);guard FileManager.default.fileExists(atPath:url.path) else{throw ArchiveRecoveryError.missingArchive}
        let candidate=try ReedenStore(path:url.path),report=try await candidate.integrity(account:account);guard report.healthy else{throw ArchiveRecoveryError.integrity};try location.select(id,expected:previous);cancelPending()
    }
    public func cancel(){if !busy{cancelPending()}}
    private func cancelPending(){if let pending{try? FileManager.default.removeItem(at:pending.folder)};pending=nil}
}
extension ReedenStore {
    public func localWorkCount(account:String)throws->Int {try rows("SELECT COUNT(*) FROM works_v5 WHERE account=? AND source_book_id IS NULL",[account]){int($0,0) ?? 0}.first ?? 0}
}
