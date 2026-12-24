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
        try stage(previous: digest, intended: digest)
    }
}

enum TransferFolder {
    static func fingerprint(_ data:Data)->Data {Data(SHA256.hash(data:data))}
    static func read(_ file:URL) throws -> Data {
        let values=try file.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey,.ubiquitousItemDownloadingStatusKey,.ubiquitousItemHasUnresolvedConflictsKey])
        if values.ubiquitousItemHasUnresolvedConflicts==true {throw TransferFailure.conflict}
        if values.ubiquitousItemDownloadingStatus == .notDownloaded {
            try FileManager.default.startDownloadingUbiquitousItem(at:file);throw TransferFailure.offline
        }
        guard values.isRegularFile==true,values.isSymbolicLink != true else {throw TransferFailure.invalid}
        guard let size=values.fileSize,size<=MobileTransfer.limit else {throw TransferFailure.large}
        var problem:NSError?
        var result:Result<Data,Error> = .failure(TransferFailure.offline)
        NSFileCoordinator().coordinate(readingItemAt:file,options:[],error:&problem) {url in
            result=Result {try TransferDisk.read(url,limit:MobileTransfer.limit)}
        }
        if let problem {throw problem}
        let data=try result.get()
        guard data.count<=MobileTransfer.limit else {throw TransferFailure.large}
        return data
    }

    static func exchange(_ bookmark:Data,packet:MobileTransfer,previous:Data?,receipt:OutgoingReceipt) throws -> ([MobileTransfer],Int,Data) {
        var stale=false
        let root=try URL(resolvingBookmarkData:bookmark,options:[],relativeTo:nil,bookmarkDataIsStale:&stale)
        guard !stale,root.startAccessingSecurityScopedResource() else {throw TransferFailure.permission}
        defer {root.stopAccessingSecurityScopedResource()}
        return try exchange(in:root,packet:packet,previous:previous,receipt:receipt)
    }

    static func exchange(in root:URL,packet:MobileTransfer,previous:Data?=nil,receipt:OutgoingReceipt?=nil) throws -> ([MobileTransfer],Int,Data) {
        let fm=FileManager.default
        let own=root.appendingPathComponent(packet.fileName)
        let files=try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)
        let encoded=try packet.encode()
        let digest=fingerprint(encoded)
        guard receipt == nil || receipt?.device == packet.device else {throw TransferFailure.invalid}
        _=try MobileTransfer.decode(encoded)
        var problem:NSError?
        var result:Result<Void,Error> = .failure(TransferFailure.offline)
        NSFileCoordinator().coordinate(writingItemAt:own,options:.forReplacing,error:&problem){url in
            result=Result {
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
                            try receipt.confirm(digest)
                        }
                        return
                    }
                    actual=fingerprint(prior)
                    guard try MobileTransfer.decode(prior).device==packet.device else {throw TransferFailure.conflict}
                }
                if let receipt {
                    guard try receipt.permits(actual,legacy:previous) else {throw TransferFailure.changedFile}
                    try receipt.stage(previous:actual,intended:digest)
                } else if actual != nil && actual != previous { throw TransferFailure.changedFile }
                try encoded.write(to:url,options:.atomic)
                guard try TransferDisk.read(url,limit:MobileTransfer.limit)==encoded else {throw TransferFailure.conflict}
                try receipt?.confirm(digest)
            }
        }
        if let problem {throw problem}
        try result.get()
        var peers=[MobileTransfer](),skipped=0,bytes=0
        let ordered=files.sorted{$0.lastPathComponent<$1.lastPathComponent}
        for file in ordered where file.lastPathComponent.hasPrefix("PlayLog-") && file.pathExtension=="json" && file.lastPathComponent != packet.fileName {
            guard UUID(uuidString:String(file.deletingPathExtension().lastPathComponent.dropFirst(8))) != nil else {continue}
            do {
                guard peers.count<12,bytes<48_000_000 else {throw TransferFailure.large}
                let data=try read(file)
                guard data.count<=48_000_000-bytes else {throw TransferFailure.large}
                bytes+=data.count
                let peer=try MobileTransfer.decode(data)
                guard peer.fileName==file.lastPathComponent,peer.device != packet.device else {throw TransferFailure.invalid}
                peers.append(peer)
            } catch {skipped+=1}
        }
        return (peers,skipped,digest)
    }
}

/// Before changing multiple stores, retain the exact accepted source. A replay
/// is a fresh merge against current data, never a replacement of the archive.
struct PendingReception:Codable {
    let packet:MobileTransfer
    let folderID:String?
    let paired:Bool
}

struct ReceptionStore {
    var url:URL = URL.applicationSupportDirectory.appendingPathComponent("mobile-reception.v1.json")
    func read() throws -> PendingReception? {
        guard let bytes=try TransferDisk.readIfPresent(url,limit:MobileTransfer.limit+2048) else {return nil}
        let item=try JSONDecoder().decode(PendingReception.self,from:bytes)
        _=try MobileTransfer.decode(item.packet.encode())
        if item.paired && item.folderID==nil {throw TransferFailure.invalid}
        return item
    }
    func begin(_ item:PendingReception) throws {
        if let prior=try read() {
            guard try prior.packet.encode()==item.packet.encode() else {throw TransferFailure.unfinished}
            return
        }
        _=try MobileTransfer.decode(item.packet.encode())
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
        let bytes=try encoder.encode(item)
        guard bytes.count<=MobileTransfer.limit+2048 else {throw TransferFailure.large}
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        try bytes.write(to:url,options:[.atomic,.completeFileProtection])
    }
    func complete(expected:PendingReception?=nil) throws {
        if let expected {
            guard let current=try read(),current.folderID==expected.folderID,current.paired==expected.paired,
                  try current.packet.encode()==expected.packet.encode() else {throw TransferFailure.stalePreview}
        }
        do {try FileManager.default.removeItem(at:url)}
        catch let error as CocoaError where error.code == .fileNoSuchFile {}
    }
}

@MainActor final class FolderSync:ObservableObject {
    // Bookmarks, outgoing receipts and interrupted transfers are device-wide.
    static let shared=FolderSync()
    private var nextAutomatic:ContinuousClock.Instant?
    @Published var peers:[MobileTransfer]=[]
    @Published var status=""
    @Published var working=false
    @Published var last:Date?
    @Published var enabled=UserDefaults.standard.data(forKey:"playlog.folder") != nil
    @Published var changed=0
    private let reception=ReceptionStore()
    @Published private(set) var needsRecovery=FileManager.default.fileExists(atPath:ReceptionStore().url.path)
    private var folderID:String? {UserDefaults.standard.string(forKey:"playlog.folder.id")}
    func recovery() throws -> PendingReception? {
        do {
            let item=try reception.read()
            needsRecovery=item != nil
            return item
        } catch {
            needsRecovery=true
            throw error
        }
    }
    func canResumePair(_ item:PendingReception)->Bool {
        item.paired && enabled && folderID != nil && folderID==item.folderID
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
    private var generation=UUID()
    private var prefix:String {"mobile.paired."+(UserDefaults.standard.string(forKey:"playlog.folder.id") ?? "")+"."}
    func paired(_ id:UUID)->Bool {UserDefaults.standard.bool(forKey:prefix+id.uuidString)}
    private func baseline(_ id:UUID)->URL {URL.applicationSupportDirectory.appendingPathComponent(prefix+id.uuidString+".json")}
    func unpair(_ id:UUID){
        guard !working else {return}
        UserDefaults.standard.removeObject(forKey:prefix+id.uuidString)
        try? FileManager.default.removeItem(at:baseline(id))
        objectWillChange.send()
    }
    private var outgoingURL: URL? {
        guard let folderID, let id=UUID(uuidString:folderID) else {return nil}
        return URL.applicationSupportDirectory.appendingPathComponent("playlog-outgoing-"+id.uuidString+".json")
    }
    func stop(){
        guard !working else {return}
        nextAutomatic=nil
        if let outgoingURL {try? FileManager.default.removeItem(at:outgoingURL)}
        generation=UUID()
        UserDefaults.standard.removeObject(forKey:prefix+"outgoing")
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            if let id=UUID(uuidString:String(key.suffix(36))) {unpair(id)}
        }
        UserDefaults.standard.removeObject(forKey:"playlog.folder")
        UserDefaults.standard.removeObject(forKey:"playlog.folder.id")
        enabled=false;peers=[];clearHistory();last=nil;status="已停止，原目录中的文件仍保留。"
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
    }
    func plan(_ peer:MobileTransfer,personal:PlayerJournalModel,useBaseline:Bool) throws -> (TransferMerge,Review) {
        guard personal.canMergeLocal,personal.reloadCache() else { throw TransferFailure.busy }
        guard !useBaseline || peer.device != MobileTransfer.deviceID else { throw TransferFailure.invalid }
        if let pending=try recovery() {
            guard try pending.packet.encode()==peer.encode() else {throw TransferFailure.unfinished}
        }
        guard personal.validBundle(peer.personal) else {throw TransferFailure.invalid}
        let book=try AccountLedger(scope:"local").load()
        let now=try MobileTransfer.current()
        guard personal.validBundle(now.personal) else {throw TransferFailure.invalid}
        var old:MobileTransfer?
        if useBaseline && paired(peer.device) {
            let known=try MobileTransfer.decode(TransferDisk.read(baseline(peer.device),limit:MobileTransfer.limit))
            guard personal.validBundle(known.personal) else {throw TransferFailure.invalid}
            old=known
        }
        let merge=try TransferMerge(peer,current:now,book:book,previous:old)
        guard personal.validBundle(merge.personal) else {throw TransferFailure.invalid}
        let review=Review(generation:generation,revision:book.revision,
                          local:TransferFolder.fingerprint(try now.encode()),
                          incoming:TransferFolder.fingerprint(try peer.encode()),
                          baseline:try old.map {TransferFolder.fingerprint(try $0.encode())})
        return (merge,review)
    }

    func receive(_ peer:MobileTransfer,personal:PlayerJournalModel,pair:Bool,review:Review?=nil) throws -> String {
        guard review==nil || !working else {throw TransferFailure.busy}
        let (merge,current)=try plan(peer,personal:personal,useBaseline:pair)
        if let review {
            guard review==current else {throw TransferFailure.stalePreview}
        } else {
            guard pair && paired(peer.device) else {throw TransferFailure.stalePreview}
        }
        if pair {
            guard enabled,folderID != nil else {throw TransferFailure.permission}
            if !needsRecovery {
                guard let latest=peers.first(where:{$0.device==peer.device}),
                      try latest.encode()==peer.encode() else {throw TransferFailure.stalePreview}
            }
        }
        try reception.begin(PendingReception(packet:peer,folderID:pair ? folderID:nil,paired:pair))
        needsRecovery=true
        // Refresh the UI even when an earlier store was written and a later
        // write fails. On restart re-preview the retained packet to finish.
        defer {changed+=1}
        if merge.changedAccounts>0 {_=try AccountLedger(scope:"local").commit(merge.profiles,at:current.revision)}
        if !merge.events.isEmpty {_=try LocalJournal.save(merge.events)}
        if merge.changedPersonal>0 {try personal.applyTransfer(merge.personal)}
        if pair {
            guard enabled,folderID != nil else {throw TransferFailure.permission}
            try peer.encode().write(to:baseline(peer.device),options:[.atomic,.completeFileProtection])
            UserDefaults.standard.set(true,forKey:prefix+peer.device.uuidString)
        }
        remember(merge.conflicts.map{peer.label+" · "+$0})
        try reception.complete()
        needsRecovery=false
        return merge.summary
    }

    func run(_ personal:PlayerJournalModel,automatic:Bool=false) async {
        let clock=ContinuousClock()
        guard !Task.isCancelled else {return}
        if automatic,let nextAutomatic,clock.now<nextAutomatic {return}
        guard !working,enabled,personal.canMergeLocal,let bookmark=UserDefaults.standard.data(forKey:"playlog.folder") else {return}
        working=true
        defer {
            nextAutomatic=clock.now.advanced(by:.seconds(60))
            working=false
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
            let (inbox,bad,digest)=try await Task.detached(priority:.utility) {
                try TransferFolder.exchange(bookmark,packet:packet,previous:previous,receipt:receipt)
            }.value
            guard token==generation,enabled else {return}
            UserDefaults.standard.set(digest,forKey:prefix+"outgoing")
            guard personal.canMergeLocal,!Task.isCancelled else {return}
            peers=inbox
            var failures=bad
            for peer in peers where paired(peer.device) {
                do {_=try receive(peer,personal:personal,pair:true)}
                catch {
                    failures+=1;remember([peer.label+" · 未完成合并，请核对恢复"])
                    if needsRecovery {break}
                }
            }
            last=Date()
            status="本机文件已写入 · 其他设备 \(peers.count) 台"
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
