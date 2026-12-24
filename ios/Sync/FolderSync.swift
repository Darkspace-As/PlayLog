import SwiftUI
import UniformTypeIdentifiers
import CryptoKit

struct TransferFile:FileDocument {
    static var readableContentTypes:[UTType] {[.json]}
    var data:Data
    init(_ data:Data=Data()){self.data=data}
    init(configuration:ReadConfiguration) throws {
        guard let data=configuration.file.regularFileContents,data.count<=MobileTransfer.limit else {throw TransferFailure.large}
        self.data=data
    }
    func fileWrapper(configuration:WriteConfiguration) throws -> FileWrapper {FileWrapper(regularFileWithContents:data)}
}

/// Bound reads at the handle as well as at preflight. A dangling link must
/// not be treated as permission to create or replace a missing marker.
enum TransferDisk {
    static func readIfPresent(_ url:URL,limit:Int) throws -> Data? {
        let fm=FileManager.default
        let attributes:[FileAttributeKey:Any]
        do {attributes=try fm.attributesOfItem(atPath:url.path)}
        catch let e as NSError where e.domain==NSCocoaErrorDomain &&
            (e.code==NSFileReadNoSuchFileError || e.code==NSFileNoSuchFileError) {return nil}
        guard attributes[.type] as? FileAttributeType == .typeRegular,
              let size=(attributes[.size] as? NSNumber)?.intValue,size>0 else {throw TransferFailure.invalid}
        guard size<=limit else {throw TransferFailure.large}
        let file=try FileHandle(forReadingFrom:url)
        defer {try? file.close()}
        var result=Data()
        while let bytes=try file.read(upToCount:min(size-result.count+1,256*1024)),!bytes.isEmpty {
            try Task.checkCancellation()
            guard bytes.count<=size-result.count else {throw TransferFailure.changedFile}
            result.append(bytes)
        }
        let final=try fm.attributesOfItem(atPath:url.path)
        guard result.count==size,final[.type] as? FileAttributeType == .typeRegular,
              final[.size] as? NSNumber == attributes[.size] as? NSNumber,
              final[.systemFileNumber] as? NSNumber == attributes[.systemFileNumber] as? NSNumber,
              final[.modificationDate] as? Date == attributes[.modificationDate] as? Date else {throw TransferFailure.changedFile}
        return result
    }
    static func read(_ url:URL,limit:Int) throws -> Data {
        guard let data=try readIfPresent(url,limit:limit) else {throw TransferFailure.offline}
        return data
    }
}

/// Local write-ahead receipt. Only digests are stored, never the exported file.
/// A crash may leave either the exact prior file or the intended replacement.
/// Once verified, narrow acceptance to the new file even if defaults are stale.
struct OutgoingReceipt {
    let url: URL
    let device: UUID

    private struct Marker: Codable {
        let device: UUID
        let previous: Data?
        let intended: Data
    }

    func permits(_ actual: Data?, legacy: Data?) throws -> Bool {
        guard let bytes=try TransferDisk.readIfPresent(url,limit:1024) else {
            // Only a fresh folder without a prior receipt may start empty.
            return actual == legacy
        }
        let marker = try JSONDecoder().decode(Marker.self, from: bytes)
        guard marker.device == device, marker.intended.count == 32,
              marker.previous.map({ $0.count == 32 }) ?? true else { throw TransferFailure.invalid }
        return actual == marker.previous || actual == marker.intended
    }

    func stage(previous: Data?, intended: Data) throws {
        guard intended.count==32,previous.map({$0.count==32}) ?? true else {throw TransferFailure.invalid}
        let marker = Marker(device: device, previous: previous, intended: intended)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(marker).write(to: url, options: [.atomic, .completeFileProtection])
    }

    func confirm(_ digest: Data) throws {
        if let bytes=try TransferDisk.readIfPresent(url,limit:1024) {
            let marker=try JSONDecoder().decode(Marker.self,from:bytes)
            guard marker.device==device,marker.previous==digest || marker.intended==digest else {
                throw TransferFailure.changedFile
            }
            if marker.previous==digest && marker.intended==digest {return}
        }
        try stage(previous: digest, intended: digest)
    }
}

/// File coordination callbacks may run outside the original Swift task.
/// Recheck the shared cancellation state before every new external operation.
final class TransferOperation:@unchecked Sendable {
    private let lock=NSLock()
    private var stopped=false
    func cancel() {
        lock.lock();defer {lock.unlock()}
        stopped=true
    }
    func check() throws {
        try Task.checkCancellation()
        lock.lock();defer {lock.unlock()}
        if stopped {throw CancellationError()}
    }
}

enum TransferFolder {
    static func fingerprint(_ data:Data)->Data {Data(SHA256.hash(data:data))}
    static func read(_ file:URL,limit:Int=MobileTransfer.limit,operation:TransferOperation?=nil) throws -> Data {
        try operation?.check()
        let values=try file.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey,.ubiquitousItemDownloadingStatusKey,.ubiquitousItemHasUnresolvedConflictsKey])
        if values.ubiquitousItemHasUnresolvedConflicts==true {throw TransferFailure.conflict}
        if values.ubiquitousItemDownloadingStatus == .notDownloaded {
            try FileManager.default.startDownloadingUbiquitousItem(at:file);throw TransferFailure.offline
        }
        guard values.isRegularFile==true,values.isSymbolicLink != true else {throw TransferFailure.invalid}
        guard let size=values.fileSize,size<=limit else {throw TransferFailure.large}
        var problem:NSError?
        var result:Result<Data,Error> = .failure(TransferFailure.offline)
        NSFileCoordinator().coordinate(readingItemAt:file,options:[],error:&problem) {url in
            result=Result {
                try operation?.check()
                return try TransferDisk.read(url,limit:limit)
            }
        }
        if let problem {throw problem}
        try operation?.check()
        let data=try result.get()
        guard data.count<=limit else {throw TransferFailure.large}
        return data
    }

    static func exchange(_ bookmark:Data,packet:MobileTransfer,previous:Data?,receipt:OutgoingReceipt,
                         operation:TransferOperation=TransferOperation()) throws -> ([MobileTransfer],Int,Data) {
        try operation.check()
        var stale=false
        let root=try URL(resolvingBookmarkData:bookmark,options:[],relativeTo:nil,bookmarkDataIsStale:&stale)
        guard !stale,root.startAccessingSecurityScopedResource() else {throw TransferFailure.permission}
        defer {root.stopAccessingSecurityScopedResource()}
        return try exchange(in:root,packet:packet,previous:previous,receipt:receipt,operation:operation)
    }

    static func exchange(in root:URL,packet:MobileTransfer,previous:Data?=nil,receipt:OutgoingReceipt?=nil,
                         operation:TransferOperation=TransferOperation()) throws -> ([MobileTransfer],Int,Data) {
        try operation.check()
        let fm=FileManager.default
        let own=root.appendingPathComponent(packet.fileName)
        let files=try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)
        let encoded=try packet.encode()
        let digest=fingerprint(encoded)
        guard receipt == nil || receipt?.device == packet.device else {throw TransferFailure.invalid}
        _=try MobileTransfer.decode(encoded)
        var problem:NSError?
        var result:Result<Void,Error> = .failure(TransferFailure.offline)
        try operation.check()
        NSFileCoordinator().coordinate(writingItemAt:own,options:.forReplacing,error:&problem){url in
            result=Result {
                try operation.check()
                var actual: Data?
                if fm.fileExists(atPath:url.path) {
                    let values=try url.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey,.fileSizeKey,.ubiquitousItemHasUnresolvedConflictsKey,.ubiquitousItemDownloadingStatusKey])
                    if values.ubiquitousItemDownloadingStatus == .notDownloaded {
                        try fm.startDownloadingUbiquitousItem(at:url)
                        throw TransferFailure.offline
                    }
                    guard values.isRegularFile==true,values.isSymbolicLink != true,values.ubiquitousItemHasUnresolvedConflicts != true,
                          (values.fileSize ?? Int.max)<=MobileTransfer.limit else {throw TransferFailure.conflict}
                }
                if let prior=try TransferDisk.readIfPresent(url,limit:MobileTransfer.limit) {
                    if prior==encoded {
                        if let receipt {
                            // An identical file can be adopted on first use. Never
                            // overwrite a damaged or foreign pending receipt.
                            guard try receipt.permits(digest,legacy:previous ?? digest) else {throw TransferFailure.changedFile}
                            try operation.check()
                            try receipt.confirm(digest)
                        }
                        return
                    }
                    actual=fingerprint(prior)
                    guard try MobileTransfer.decode(prior).device==packet.device else {throw TransferFailure.conflict}
                }
                if let receipt {
                    guard try receipt.permits(actual,legacy:previous) else {throw TransferFailure.changedFile}
                    try operation.check()
                    try receipt.stage(previous:actual,intended:digest)
                } else if actual != nil && actual != previous { throw TransferFailure.changedFile }
                try operation.check()
                try encoded.write(to:url,options:.atomic)
                guard try TransferDisk.read(url,limit:MobileTransfer.limit)==encoded else {throw TransferFailure.conflict}
                try receipt?.confirm(digest)
            }
        }
        if let problem {throw problem}
        try result.get()
        try operation.check()
        var peers=[MobileTransfer](),skipped=0,bytes=0
        let ordered=files.sorted{$0.lastPathComponent<$1.lastPathComponent}
        for file in ordered where file.lastPathComponent.hasPrefix("PlayLog-") && file.pathExtension=="json" && file.lastPathComponent != packet.fileName {
            try operation.check()
            guard UUID(uuidString:String(file.deletingPathExtension().lastPathComponent.dropFirst(8))) != nil else {continue}
            do {
                guard peers.count<12,bytes<48_000_000 else {throw TransferFailure.large}
                let data=try read(file,limit:min(MobileTransfer.limit,48_000_000-bytes),operation:operation)
                guard data.count<=48_000_000-bytes else {throw TransferFailure.large}
                bytes+=data.count
                let peer=try MobileTransfer.decode(data)
                guard peer.fileName==file.lastPathComponent,peer.device != packet.device else {throw TransferFailure.invalid}
                peers.append(peer)
            } catch is CancellationError {throw CancellationError()}
            catch {skipped+=1}
        }
        try operation.check()
        return (peers,skipped,digest)
    }
}

/// Private, device-local replay metadata. Never retain omitted profiles, names,
/// notes, artwork or sessions here. A missing row is not consent to re-import it.
struct PeerCheckpoint:Codable {
    static let limit=24_000_000
    static let window=32
    let recent:[Data]
    let omitted:[String:Int]

    init(digest:Data) throws {
        guard digest.count==32 else {throw TransferFailure.invalid}
        recent=[digest];omitted=[:]
    }

    private init(recent:[Data],omitted:[String:Int]) {
        self.recent=recent;self.omitted=omitted
    }
    var valid:Bool {
        (1...Self.window).contains(recent.count) && recent.allSatisfy{$0.count==32} &&
        Set(recent).count==recent.count && omitted.count<=150_000 &&
        omitted.allSatisfy{$0.key.utf8.count==44 && Data(base64Encoded:$0.key)?.count==32 && $0.value>=0}
    }
    func advancing(from previous:MobileTransfer,to incoming:MobileTransfer,digest:Data,
                   hash:(Data)->Data) throws -> (Self,Set<String>) {
        guard previous.device==incoming.device,digest.count==32 else {throw TransferFailure.invalid}
        if digest==recent.first {return (self,[])}
        guard !recent.contains(digest) else {throw TransferFailure.changedPeer}
        var missing=omitted
        var restored=Set<String>()
        func key(_ name:String)->String {hash(Data((incoming.device.uuidString+"|"+name).utf8)).base64EncodedString()}
        func compare<T>(_ old:[T],_ next:[T],id:(T)->String,revision:(T)->Int={_ in 0}) {
            let ids=Set(next.map(id))
            for item in old where !ids.contains(id(item)) {
                missing[key(id(item))]=revision(item)
            }
            if !omitted.isEmpty {
                let oldIDs=Set(old.map(id))
                for item in next where !oldIDs.contains(id(item)) {
                    let name=id(item),hashed=key(name)
                    if missing.removeValue(forKey:hashed) != nil {restored.insert(name)}
                }
            }
        }
        compare(previous.rows,incoming.rows,id:{TransferKey.row($0.id)},revision:{$0.rev})
        compare(previous.accounts,incoming.accounts,id:{TransferKey.account($0.uid)})
        compare(previous.accounts,incoming.accounts,id:{TransferKey.alias($0)})
        compare(previous.personal.profiles,incoming.personal.profiles,id:{TransferKey.profile($0.identity)})
        compare(previous.personal.shelves,incoming.personal.shelves,id:{TransferKey.shelf($0.id)})
        guard missing.count<=150_000 else {throw TransferFailure.large}
        return (Self(recent:Array(([digest]+recent).prefix(Self.window)),omitted:missing),restored)
    }
}

/// Stage both sides of a baseline transition. If power fails during either
/// atomic replacement, the actual legacy packet determines which side applies.
struct PeerCheckpointStore {
    let url:URL
    let device:UUID
    private struct Marker:Codable {
        let version:Int
        let device:UUID
        let states:[PeerCheckpoint]
    }
    func read(digest:Data,required:Bool) throws -> PeerCheckpoint {
        guard let data=try TransferDisk.readIfPresent(url,limit:PeerCheckpoint.limit) else {
            guard !required else {throw TransferFailure.changedPeer}
            return try PeerCheckpoint(digest:digest)
        }
        let marker=try JSONDecoder().decode(Marker.self,from:data)
        guard marker.version==1,marker.device==device,(1...2).contains(marker.states.count),
              marker.states.allSatisfy(\.valid),
              Set(marker.states.compactMap{$0.recent.first}).count==marker.states.count,
              let found=marker.states.first(where:{$0.recent.first==digest}) else {throw TransferFailure.changedPeer}
        return found
    }
    func stage(previous:PeerCheckpoint?,next:PeerCheckpoint) throws {
        let states=previous.flatMap{$0.recent.first==next.recent.first ? nil:[$0,next]} ?? [next]
        guard states.allSatisfy(\.valid) else {throw TransferFailure.invalid}
        let bytes=try JSONEncoder().encode(Marker(version:1,device:device,states:states))
        guard bytes.count<=PeerCheckpoint.limit else {throw TransferFailure.large}
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try bytes.write(to:url,options:[.atomic,.completeFileProtection])
    }
}

/// Before changing multiple stores, retain the exact accepted source. A replay
/// is a fresh merge against current data, never a replacement of the archive.
struct PendingReception:Codable {
    let packet:MobileTransfer
    let folderID:String?
    let paired:Bool
    var transaction:UUID?
    var authorization:UUID?
    enum Step:Int,Codable {
        case accounts=1,journal=2,personal=3
        var label:String {
            switch self {
            case .accounts:return "账号已写入，继续核对游戏库和个人资料。"
            case .journal:return "游戏库已写入，继续核对个人资料。"
            case .personal:return "个人资料已写入，继续核对接收回执。"
            }
        }
    }
    var through:Step?
    func finished(_ step:Step)->Bool {(through?.rawValue ?? 0)>=step.rawValue}

    func matches(_ other:Self) throws -> Bool {
        guard transaction==other.transaction,authorization==other.authorization,
              folderID==other.folderID,paired==other.paired,through==other.through else {return false}
        return try packet.encode()==other.packet.encode()
    }
    func mayResume(enabled:Bool,folder:String?,authorization:UUID?) -> Bool {
        paired && enabled && folder != nil && folder==folderID && self.authorization==authorization
    }
}

struct ReceptionStore {
    var url:URL = URL.applicationSupportDirectory.appendingPathComponent("mobile-reception.v1.json")
    private struct Progress:Codable {let transaction:UUID;let through:PendingReception.Step}
    private func marker(_ id:UUID)->URL {url.appendingPathExtension(id.uuidString+".step")}
    func read() throws -> PendingReception? {
        guard let bytes=try TransferDisk.readIfPresent(url,limit:MobileTransfer.limit+2048) else {return nil}
        var item=try JSONDecoder().decode(PendingReception.self,from:bytes)
        _=try MobileTransfer.decode(item.packet.encode())
        guard item.through==nil,!item.paired || item.folderID != nil else {throw TransferFailure.invalid}
        if let id=item.transaction,let data=try TransferDisk.readIfPresent(marker(id),limit:512) {
            let progress=try JSONDecoder().decode(Progress.self,from:data)
            guard progress.transaction==id else {throw TransferFailure.invalid}
            item.through=progress.through
        }
        return item
    }
    func begin(_ item:PendingReception) throws {
        if let prior=try read() {
            guard try prior.matches(item) else {throw TransferFailure.unfinished}
            return
        }
        guard item.through==nil else {throw TransferFailure.stalePreview}
        _=try MobileTransfer.decode(item.packet.encode())
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
        let bytes=try encoder.encode(item)
        guard bytes.count<=MobileTransfer.limit+2048 else {throw TransferFailure.large}
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try bytes.write(to:url,options:[.atomic,.completeFileProtection])
    }
    // A small atomic marker avoids rewriting the source packet after every
    // store. A legacy transaction without an ID uses the original replay path.
    func advance(_ item:PendingReception,through step:PendingReception.Step) throws -> PendingReception {
        guard let id=item.transaction else {return item}
        guard !item.finished(step),let current=try read(),try current.matches(item) else {
            throw TransferFailure.stalePreview
        }
        try JSONEncoder().encode(Progress(transaction:id,through:step))
            .write(to:marker(id),options:[.atomic,.completeFileProtection])
        var next=item;next.through=step
        return next
    }
    func complete(expected:PendingReception?=nil) throws {
        if let expected {
            guard let current=try read(),try current.matches(expected) else {throw TransferFailure.stalePreview}
        }
        do {try FileManager.default.removeItem(at:url)}
        catch let error as CocoaError where error.code == .fileNoSuchFile {}
        if let id=expected?.transaction {try? FileManager.default.removeItem(at:marker(id))}
    }
}

@MainActor final class FolderSync:ObservableObject {
    // Bookmarks, outgoing receipts and interrupted transfers are device-wide.
    static let shared=FolderSync()
    private var nextAutomatic:ContinuousClock.Instant?
    @Published var peers:[MobileTransfer]=[]
    @Published var status=""
    @Published var working=false
    @Published private(set) var progress=""
    @Published private(set) var reports=[UUID:String]()
    private var operation:TransferOperation?
    private var cleanupAfterStop:URL?
    @Published var last:Date?
    @Published var enabled=UserDefaults.standard.data(forKey:"playlog.folder") != nil
    @Published var changed=0
    private let reception=ReceptionStore()
    @Published private(set) var recoveryStatus=""
    @Published private(set) var needsRecovery=FileManager.default.fileExists(atPath:ReceptionStore().url.path)
    private var folderID:String? {
        guard let raw=UserDefaults.standard.string(forKey:"playlog.folder.id"),UUID(uuidString:raw) != nil else {return nil}
        return raw
    }
    func recovery() throws -> PendingReception? {
        do {
            let item=try reception.read()
            needsRecovery=item != nil
            recoveryStatus=item?.through?.label ?? ""
            return item
        } catch {
            needsRecovery=true
            throw error
        }
    }
    func canResumePair(_ item:PendingReception)->Bool {
        item.mayResume(enabled:enabled,folder:folderID,authorization:authorization(item.packet.device))
    }
    func finishRecovery(_ reviewed:PendingReception) throws {
        guard !working else {throw TransferFailure.busy}
        try reception.complete(expected:reviewed)
        needsRecovery=false
        status="已保留当前本机内容。目录和原始备份未更改。"
    }
    @Published private(set) var conflicts=UserDefaults.standard.stringArray(forKey:"mobile.conflicts.v1") ?? []
    func clearHistory() {
        conflicts=[];UserDefaults.standard.removeObject(forKey:"mobile.conflicts.v1")
    }
    private func remember(_ reports:[String]) {
        guard !reports.isEmpty else {return}
        var unique=Set<String>()
        conflicts=Array((reports+conflicts).filter{unique.insert($0).inserted}.prefix(50))
        UserDefaults.standard.set(conflicts,forKey:"mobile.conflicts.v1")
    }
    private(set) var generation=UUID()
    private var prefix:String {"mobile.paired."+(folderID ?? "")+"."}
    func paired(_ id:UUID)->Bool {UserDefaults.standard.bool(forKey:prefix+id.uuidString)}
    private func baseline(_ id:UUID)->URL {URL.applicationSupportDirectory.appendingPathComponent(prefix+id.uuidString+".json")}
    private func authorization(_ id:UUID)->UUID? {
        UserDefaults.standard.string(forKey:prefix+"revoked."+id.uuidString).flatMap(UUID.init(uuidString:))
    }
    private func checkpoint(_ id:UUID)->PeerCheckpointStore {
        let file=URL.applicationSupportDirectory.appendingPathComponent(prefix+id.uuidString+".history.json")
        return PeerCheckpointStore(url:file,device:id)
    }
    private func requiresCheckpoint(_ id:UUID)->Bool {
        UserDefaults.standard.bool(forKey:prefix+"history."+id.uuidString)
    }
    func cancelRun() {
        guard working else {return}
        operation?.cancel()
        generation=UUID()
        progress="正在停止…"
        status="已停止本轮后续处理。已完成的写入会保留。"
    }
    func unpair(_ id:UUID){
        guard folderID != nil else {return}
        cancelRun()
        generation=UUID()
        reports[id]="已停止自动接收"
        status="已停止接收设备 "+String(id.uuidString.prefix(8))+"，本机记录保留。"
        UserDefaults.standard.set(UUID().uuidString,forKey:prefix+"revoked."+id.uuidString)
        UserDefaults.standard.removeObject(forKey:prefix+id.uuidString)
        UserDefaults.standard.removeObject(forKey:prefix+"history."+id.uuidString)
        try? FileManager.default.removeItem(at:checkpoint(id).url)
        try? FileManager.default.removeItem(at:baseline(id))
        objectWillChange.send()
    }
    private var outgoingURL: URL? {
        guard let folderID, let id=UUID(uuidString:folderID) else {return nil}
        return URL.applicationSupportDirectory.appendingPathComponent("playlog-outgoing-"+id.uuidString+".json")
    }
    func stop(){
        cancelRun()
        nextAutomatic=nil
        if working {cleanupAfterStop=outgoingURL}
        else if let outgoingURL {try? FileManager.default.removeItem(at:outgoingURL)}
        generation=UUID()
        UserDefaults.standard.removeObject(forKey:prefix+"outgoing")
        let keys=UserDefaults.standard.dictionaryRepresentation().keys.filter{$0.hasPrefix(prefix)}
        for key in keys {
            if let id=UUID(uuidString:String(key.dropFirst(prefix.count))) {unpair(id)}
        }
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            UserDefaults.standard.removeObject(forKey:key)
        }
        UserDefaults.standard.removeObject(forKey:"playlog.folder")
        UserDefaults.standard.removeObject(forKey:"playlog.folder.id")
        enabled=false;peers=[];reports=[:];clearHistory();last=nil;status="已停止，原目录中的文件仍保留。"
    }
    func choose(_ url:URL) throws {
        guard !working else {throw TransferFailure.busy}
        guard url.startAccessingSecurityScopedResource() else {throw TransferFailure.permission}
        defer {url.stopAccessingSecurityScopedResource()}
        let bookmark=try url.bookmarkData(options:.minimalBookmark,includingResourceValuesForKeys:nil,relativeTo:nil)
        stop()
        UserDefaults.standard.set(UUID().uuidString,forKey:"playlog.folder.id")
        UserDefaults.standard.set(bookmark,forKey:"playlog.folder")
        enabled=true;status="已选择目录，等待首次同步。"
    }
    struct Review:Equatable {
        let generation:UUID
        let revision:Int
        let local:Data
        let incoming:Data
        let baseline:Data?
        let recovery:UUID?
        let through:PendingReception.Step?
        let interrupted:Bool
        let resumePaired:Bool
        let permission:UUID?
    }
    private struct Preparation {
        let merge:TransferMerge
        let review:Review
        let prior:PeerCheckpoint?
        let next:PeerCheckpoint?
        let pending:PendingReception?
    }
    private func prepare(_ peer:MobileTransfer,personal:PlayerJournalModel,useBaseline:Bool) throws -> Preparation {
        guard personal.canMergeLocal,personal.reloadCache() else {throw TransferFailure.busy}
        guard !useBaseline || peer.device != MobileTransfer.deviceID else {throw TransferFailure.invalid}
        let pending=try recovery()
        if let pending {
            guard try pending.packet.encode()==peer.encode() else {throw TransferFailure.unfinished}
            guard useBaseline==canResumePair(pending) else {throw TransferFailure.permission}
        }
        guard personal.validBundle(peer.personal) else {throw TransferFailure.invalid}
        let digest=TransferFolder.fingerprint(try peer.encode())
        var old:MobileTransfer?
        var prior:PeerCheckpoint?,next:PeerCheckpoint?
        var restored=Set<String>()
        if useBaseline {
            if paired(peer.device) {
                let data=try TransferDisk.read(baseline(peer.device),limit:MobileTransfer.limit)
                let known=try MobileTransfer.decode(data)
                guard known.device==peer.device,personal.validBundle(known.personal) else {throw TransferFailure.invalid}
                old=known
                let start=try checkpoint(peer.device).read(digest:TransferFolder.fingerprint(data),
                                                            required:requiresCheckpoint(peer.device))
                let result=try start.advancing(from:known,to:peer,digest:digest,hash:TransferFolder.fingerprint)
                prior=start;next=result.0;restored=result.1
            } else {next=try PeerCheckpoint(digest:digest)}
        }
        let book=try AccountLedger(scope:"local").load()
        let now=try MobileTransfer.current()
        guard personal.validBundle(now.personal) else {throw TransferFailure.invalid}
        var merge=try TransferMerge(peer,current:now,book:book,previous:old,reappeared:restored)
        if let pending,pending.finished(.accounts) {
            // An edit or removal made after a committed step wins on resume.
            // Sessions cannot be linked to an account removed in the meantime.
            merge.profiles=book.accounts;merge.changedAccounts=0
            if pending.finished(.journal) {merge.events=[]}
            else {
                let missing=Set(peer.accounts.filter{source in
                    !now.accounts.contains{$0.uid==source.uid && $0.key==source.key}
                }.map(\.key))
                merge.events.removeAll{missing.contains([$0.platform,$0.account ?? ""])}
            }
            if pending.finished(.personal) {merge.personal=now.personal;merge.changedPersonal=0}
        }
        guard personal.validBundle(merge.personal) else {throw TransferFailure.invalid}
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
        let review=Review(generation:generation,revision:book.revision,
                          local:TransferFolder.fingerprint(try now.encode()),incoming:digest,
                          baseline:try prior.map{TransferFolder.fingerprint(try encoder.encode($0))},
                          recovery:pending?.transaction,through:pending?.through,interrupted:pending != nil,
                          resumePaired:pending != nil && useBaseline,permission:authorization(peer.device))
        return Preparation(merge:merge,review:review,prior:prior,next:next,pending:pending)
    }
    func plan(_ peer:MobileTransfer,personal:PlayerJournalModel,useBaseline:Bool) throws -> (TransferMerge,Review) {
        let item=try prepare(peer,personal:personal,useBaseline:useBaseline)
        return (item.merge,item.review)
    }
    private func alreadyAccepted(_ peer:MobileTransfer) throws -> Bool {
        let previous=try TransferDisk.read(baseline(peer.device),limit:MobileTransfer.limit)
        guard try previous==peer.encode() else {return false}
        _=try checkpoint(peer.device).read(digest:TransferFolder.fingerprint(previous),
                                            required:requiresCheckpoint(peer.device))
        return true
    }

    func receive(_ peer:MobileTransfer,personal:PlayerJournalModel,pair:Bool,review:Review?=nil) throws -> String {
        guard review==nil || !working else {throw TransferFailure.busy}
        let prepared=try prepare(peer,personal:personal,useBaseline:pair)
        let merge=prepared.merge,current=prepared.review
        if let review {
            guard review==current else {throw TransferFailure.stalePreview}
        } else {
            guard pair && paired(peer.device),prepared.pending==nil else {throw TransferFailure.stalePreview}
        }
        if pair {
            guard enabled,folderID != nil else {throw TransferFailure.permission}
            if prepared.pending==nil {
                guard let latest=peers.first(where:{$0.device==peer.device}),
                      try latest.encode()==peer.encode() else {throw TransferFailure.stalePreview}
            }
        }
        var operation=prepared.pending ?? PendingReception(packet:peer,folderID:pair ? folderID:nil,paired:pair,
                                                           transaction:UUID(),authorization:pair ? authorization(peer.device):nil)
        // Never commit even one local store under an expired grant. Switching
        // a pending paired request to a one-off needs a separate preview.
        if pair && !canResumePair(operation) {throw TransferFailure.permission}
        try reception.begin(operation)
        needsRecovery=true
        // A paired import can be explicitly resumed as a one-off after
        // revocation. Only an unchanged authorization can advance its baseline.
        defer {changed+=1}
        func committed(_ step:PendingReception.Step) throws {
            operation=try reception.advance(operation,through:step)
            recoveryStatus=operation.through?.label ?? ""
        }
        if merge.changedAccounts>0 {
            _=try AccountLedger(scope:"local").commit(merge.profiles,at:current.revision)
            try committed(.accounts)
        }
        if !merge.events.isEmpty {
            _=try LocalJournal.save(merge.events)
            try committed(.journal)
        }
        if merge.changedPersonal>0 {
            try personal.applyTransfer(merge.personal)
            try committed(.personal)
        }
        if pair {
            guard canResumePair(operation),let next=prepared.next else {throw TransferFailure.permission}
            let history=checkpoint(peer.device)
            try history.stage(previous:prepared.prior,next:next)
            try peer.encode().write(to:baseline(peer.device),options:[.atomic,.completeFileProtection])
            UserDefaults.standard.set(true,forKey:prefix+"history."+peer.device.uuidString)
            UserDefaults.standard.set(true,forKey:prefix+peer.device.uuidString)
            try history.stage(previous:nil,next:next)
        }
        if !merge.conflicts.isEmpty {
            remember([peer.label+" · 已保留本机内容，冲突 "+String(merge.conflicts.count)+" 项"])
        }
        try reception.complete(expected:operation)
        needsRecovery=false
        return merge.summary
    }

    func run(_ personal:PlayerJournalModel,automatic:Bool=false) async {
        let clock=ContinuousClock()
        guard !Task.isCancelled else {return}
        if automatic,let nextAutomatic,clock.now<nextAutomatic {return}
        guard !working,enabled,personal.canMergeLocal,let bookmark=UserDefaults.standard.data(forKey:"playlog.folder") else {return}
        let operation=TransferOperation()
        self.operation=operation
        working=true;progress="正在核对本机档案"
        defer {
            nextAutomatic=enabled ? clock.now.advanced(by:.seconds(60)):nil
            if let cleanupAfterStop {try? FileManager.default.removeItem(at:cleanupAfterStop)}
            cleanupAfterStop=nil
            self.operation=nil
            working=false;progress=""
        }
        let token=generation
        do {
            guard try recovery()==nil else {
                GameDiagnostics.shared.record(.folderInterrupted)
                status="上次接收未完成。请先核对恢复；不会自动发送中间数据。"
                return
            }
            let packet=try MobileTransfer.current()
            guard personal.validBundle(packet.personal) else {throw TransferFailure.invalid}
            let previous=UserDefaults.standard.data(forKey:prefix+"outgoing")
            guard let outgoingURL else {throw TransferFailure.permission}
            let receipt=OutgoingReceipt(url:outgoingURL,device:packet.device)
            progress="正在核对目录文件"
            let worker=Task.detached(priority:.utility) {
                try TransferFolder.exchange(bookmark,packet:packet,previous:previous,receipt:receipt,operation:operation)
            }
            let (inbox,bad,digest)=try await withTaskCancellationHandler(operation:{
                try await worker.value
            },onCancel:{operation.cancel();worker.cancel()})
            try operation.check()
            guard token==generation,enabled else {return}
            if digest != previous {UserDefaults.standard.set(digest,forKey:prefix+"outgoing")}
            guard personal.canMergeLocal else {throw TransferFailure.busy}
            peers=inbox;reports=[:]
            var failures=bad,unchanged=0
            let accepted=peers.filter{paired($0.device)}
            for (index,peer) in accepted.enumerated() {
                progress="正在核对设备 \(index+1)/\(accepted.count)"
                await Task.yield()
                try operation.check()
                guard token==generation,enabled,paired(peer.device) else {return}
                do {
                    if try alreadyAccepted(peer) {unchanged+=1;reports[peer.device]="与上次一致";continue}
                    reports[peer.device]=try receive(peer,personal:personal,pair:true)
                } catch is CancellationError {throw CancellationError()}
                catch {
                    let issue=(error as? TransferFailure)?.errorDescription ?? "未完成合并，请核对本机回执"
                    reports[peer.device]=issue
                    failures+=1;remember([peer.label+" · "+issue])
                    if needsRecovery {break}
                }
            }
            last=Date()
            status="本机文件已核对 · 其他设备 \(peers.count) 台"
            if unchanged>0 {status+=" · 未变化 "+String(unchanged)+" 台"}
            if failures>0 {status+=" · \(failures) 个文件待下载或合并"}
            if needsRecovery {status+=" · 请先核对恢复"}
            if !conflicts.isEmpty {status+=" · 待查看提示 \(conflicts.count) 项"}
            GameDiagnostics.shared.record(needsRecovery ? .folderInterrupted :
                (failures > 0 || !conflicts.isEmpty ? .folderPartial : .folderSynced))
        } catch {
            if token == generation && !Task.isCancelled {
                GameDiagnostics.shared.record(.folderFailed)
                status="同步未完成。"+error.localizedDescription
            }
        }
    }
}
