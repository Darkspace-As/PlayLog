import SwiftUI
import UniformTypeIdentifiers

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

enum TransferFolder {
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
            result=Result {try Data(contentsOf:url)}
        }
        if let problem {throw problem}
        let data=try result.get()
        guard data.count<=MobileTransfer.limit else {throw TransferFailure.large}
        return data
    }

    static func exchange(_ bookmark:Data,packet:MobileTransfer) throws -> ([MobileTransfer],Int) {
        var stale=false
        let root=try URL(resolvingBookmarkData:bookmark,options:[],relativeTo:nil,bookmarkDataIsStale:&stale)
        guard !stale,root.startAccessingSecurityScopedResource() else {throw TransferFailure.permission}
        defer {root.stopAccessingSecurityScopedResource()}
        return try exchange(in:root,packet:packet)
    }

    static func exchange(in root:URL,packet:MobileTransfer) throws -> ([MobileTransfer],Int) {
        let fm=FileManager.default
        let own=root.appendingPathComponent(packet.fileName)
        let files=try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil)
        let encoded=try packet.encode()
        var problem:NSError?
        var result:Result<Void,Error> = .failure(TransferFailure.offline)
        NSFileCoordinator().coordinate(writingItemAt:own,options:.forReplacing,error:&problem){url in
            result=Result {
                if fm.fileExists(atPath:url.path) {
                    let values=try url.resourceValues(forKeys:[.isSymbolicLinkKey,.fileSizeKey,.ubiquitousItemHasUnresolvedConflictsKey])
                    guard values.isSymbolicLink != true,values.ubiquitousItemHasUnresolvedConflicts != true,
                          (values.fileSize ?? Int.max)<=MobileTransfer.limit else {throw TransferFailure.conflict}
                    let prior=try Data(contentsOf:url)
                    if prior==encoded {return}
                    guard try MobileTransfer.decode(prior).device==packet.device else {throw TransferFailure.conflict}
                }
                try encoded.write(to:url,options:.atomic)
            }
        }
        if let problem {throw problem}
        try result.get()
        var peers=[MobileTransfer](),skipped=0,bytes=0
        for file in files where file.lastPathComponent.hasPrefix("PlayLog-") && file.pathExtension=="json" && file.lastPathComponent != packet.fileName {
            guard UUID(uuidString:String(file.deletingPathExtension().lastPathComponent.dropFirst(8))) != nil else {continue}
            do {
                guard peers.count<12,bytes<48_000_000 else {throw TransferFailure.large}
                let data=try read(file);bytes+=data.count
                let peer=try MobileTransfer.decode(data)
                guard peer.fileName==file.lastPathComponent,peer.device != packet.device else {throw TransferFailure.invalid}
                peers.append(peer)
            } catch {skipped+=1}
        }
        return (peers,skipped)
    }
}

@MainActor final class FolderSync:ObservableObject {
    @Published var peers:[MobileTransfer]=[]
    @Published var status=""
    @Published var working=false
    @Published var last:Date?
    @Published var enabled=UserDefaults.standard.data(forKey:"playlog.folder") != nil
    @Published var changed=0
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
        UserDefaults.standard.removeObject(forKey:prefix+id.uuidString)
        try? FileManager.default.removeItem(at:baseline(id))
        objectWillChange.send()
    }
    func stop(){
        generation=UUID()
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix(prefix) {
            if let id=UUID(uuidString:String(key.suffix(36))) {unpair(id)}
        }
        UserDefaults.standard.removeObject(forKey:"playlog.folder")
        UserDefaults.standard.removeObject(forKey:"playlog.folder.id")
        enabled=false;peers=[];clearHistory();last=nil;status="已停止，原目录中的文件仍保留。"
    }
    func choose(_ url:URL) throws {
        guard url.startAccessingSecurityScopedResource() else {throw TransferFailure.permission}
        defer {url.stopAccessingSecurityScopedResource()}
        let bookmark=try url.bookmarkData(options:.minimalBookmark,includingResourceValuesForKeys:nil,relativeTo:nil)
        stop()
        UserDefaults.standard.set(UUID().uuidString,forKey:"playlog.folder.id")
        UserDefaults.standard.set(bookmark,forKey:"playlog.folder")
        enabled=true;status="已选择目录，等待首次同步。"
    }
    func plan(_ peer:MobileTransfer,personal:PlayerJournalModel,useBaseline:Bool) throws -> (TransferMerge,Int) {
        guard personal.canMergeLocal else { throw TransferFailure.busy }
        guard personal.validBundle(peer.personal) else {throw TransferFailure.invalid}
        let book=try AccountLedger(scope:"local").load()
        let now=try MobileTransfer.current()
        guard personal.validBundle(now.personal) else {throw TransferFailure.invalid}
        var old:MobileTransfer?
        if useBaseline && paired(peer.device) {
            let known=try MobileTransfer.decode(Data(contentsOf:baseline(peer.device)))
            guard personal.validBundle(known.personal) else {throw TransferFailure.invalid}
            old=known
        }
        let merge=try TransferMerge(peer,current:now,book:book,previous:old)
        guard personal.validBundle(merge.personal) else {throw TransferFailure.invalid}
        return (merge,book.revision)
    }

    func receive(_ peer:MobileTransfer,personal:PlayerJournalModel,pair:Bool) throws -> String {
        let (merge,revision)=try plan(peer,personal:personal,useBaseline:pair)
        if merge.changedAccounts>0 {_=try AccountLedger(scope:"local").commit(merge.profiles,at:revision)}
        if !merge.events.isEmpty {_=try LocalJournal.save(merge.events)}
        if merge.changedPersonal>0 {try personal.applyTransfer(merge.personal)}
        if merge.changedAccounts+merge.changedPersonal+merge.events.count>0 {changed+=1}
        if pair {
            try peer.encode().write(to:baseline(peer.device),options:[.atomic,.completeFileProtection])
            UserDefaults.standard.set(true,forKey:prefix+peer.device.uuidString)
        }
        // Retain a bounded history instead of erasing a warning on the next empty pass.
        remember(merge.conflicts.map{peer.label+" · "+$0})
        return merge.summary
    }

    func run(_ personal:PlayerJournalModel) async {
        guard !working,enabled,personal.canMergeLocal,let bookmark=UserDefaults.standard.data(forKey:"playlog.folder") else {return}
        working=true;defer {working=false}
        let token=generation
        do {
            let packet=try MobileTransfer.current()
            guard personal.validBundle(packet.personal) else {throw TransferFailure.invalid}
            let (inbox,bad)=try await Task.detached(priority:.utility) {try TransferFolder.exchange(bookmark,packet:packet)}.value
            guard token==generation,enabled,personal.canMergeLocal,!Task.isCancelled else {return}
            peers=inbox
            var failures=bad
            for peer in peers where paired(peer.device) {
                do {_=try receive(peer,personal:personal,pair:true)}
                catch {failures+=1;remember([peer.label+" · 未完成合并，请保留源文件后重试"])}
            }
            last=Date()
            status="本机文件已写入 · 其他设备 \(peers.count) 台"
            if failures>0 {status+=" · \(failures) 个文件待下载或合并"}
            if !conflicts.isEmpty {status+=" · 待查看提示 \(conflicts.count) 项"}
        } catch {if token==generation {status="同步未完成。"+error.localizedDescription}}
    }
}
