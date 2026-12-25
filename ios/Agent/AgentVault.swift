import Foundation
import CryptoKit
import JavaScriptCore

// This bundle resource is also executed verbatim by the Node contract tests.
final class AgentCore {
    private let js:JSContext
    init() throws {
        guard let context=JSContext(),let url=Bundle.main.url(forResource:"AgentExchangeCore",withExtension:"js") else {throw AgentImportError.invalid("缺少协议验证器")}
        js=context
        let sha:@convention(block) (String)->String = { agentHash(Data($0.utf8)) }
        js.setObject(sha,forKeyedSubscript:"nativeAgentSHA" as NSString)
        js.evaluateScript(try String(contentsOf:url,encoding:.utf8))
        js.evaluateScript("""
        function agentManifest(raw) { return JSON.stringify(AgentExchangeCore.manifest(raw,nativeAgentSHA)); }
        function agentPlan(ledger,m,r,digest,transport) { const p=AgentExchangeCore.plan(ledger,m,r,digest,nativeAgentSHA,transport); return [JSON.stringify(p.ledger), JSON.stringify(p.preview)]; }
        function agentJSON(raw) { const p=AgentExchangeCore.previewEnvelope(raw,nativeAgentSHA); return [p.manifest,p.records,p.digest]; }
        function agentValidateBackup(raw,objects) { return JSON.stringify(AgentExchangeCore.validateBackup(raw,objects,nativeAgentSHA)); }
        """)
        if js.exception != nil {throw AgentImportError.invalid("协议验证器初始化失败")}
    }
    private func call<T:Decodable>(_ method:String,_ args:[String],_ type:T.Type) throws -> T {
        js.exception=nil
        let result=js.objectForKeyedSubscript(method)?.call(withArguments:args)
        if let e=js.exception {throw AgentImportError.invalid(String((e.toString() ?? "协议错误").prefix(240)))}
        guard let value=result?.toString(),let data=value.data(using:.utf8),data.count<=AgentVault.indexLimit+1_000_000 else {throw AgentImportError.tooLarge}
        return try JSONDecoder().decode(type,from:data)
    }
    func manifest(_ raw:String) throws -> AgentManifest {try call("agentManifest",[raw],AgentManifest.self)}
    func validateBackup(_ raw:String,objects:[AgentBackupObject]) throws {
        let list=String(decoding:try JSONEncoder().encode(objects),as:UTF8.self)
        let valid=try call("agentValidateBackup",[raw,list],Bool.self)
        try agentRequire(valid,"备份索引验证失败")
    }
    // JSONSerialization retains arbitrary validated records for storage without
    // re-encoding them through a lossy UI projection.
    func plan(_ ledger:String,_ manifest:String,_ records:String,_ digest:String,transport:String="zip") throws -> (Data,AgentImportSummary) {
        js.exception=nil
        let result=js.objectForKeyedSubscript("agentPlan")?.call(withArguments:[ledger,manifest,records,digest,transport])
        if let e=js.exception {throw AgentImportError.invalid(String((e.toString() ?? "协议错误").prefix(240)))}
        guard let ledgerJSON=result?.forProperty("0")?.toString(),
              let summaryJSON=result?.forProperty("1")?.toString() else {throw AgentImportError.invalid("不能生成导入预览")}
        let bytes=Data(ledgerJSON.utf8)
        guard bytes.count<=AgentVault.indexLimit else {throw AgentImportError.tooLarge}
        return (bytes,try JSONDecoder().decode(AgentImportSummary.self,from:Data(summaryJSON.utf8)))
    }
    func jsonEnvelope(_ raw:String) throws -> (String,String,String) {
        js.exception=nil
        let result=js.objectForKeyedSubscript("agentJSON")?.call(withArguments:[raw])
        if let e=js.exception {throw AgentImportError.invalid(String((e.toString() ?? "JSON 协议错误").prefix(240)))}
        guard let m=result?.forProperty("0")?.toString(),let r=result?.forProperty("1")?.toString(),
              let digest=result?.forProperty("2")?.toString(),agentSHA(digest),m.utf8.count<=AgentZIP.jsonLimit,r.utf8.count<=AgentZIP.jsonLimit else {throw AgentImportError.invalid("Agent JSON 超出限制")}
        return (m,r,digest)
    }

}

struct AgentImportSummary:Decodable {
    let duplicate:Bool
    let added,updated,older,games,sessions,media,saves,history,files:Int
    var achievements:Int?
}
struct AgentPrepared:Identifiable {
    let id=UUID()
    let directory:URL
    let manifest:AgentManifest
    let manifestText:String,recordsText:String,packageSHA:String,transport:String,baseline:String
    let summary:AgentImportSummary
}

struct AgentRecord<T:Decodable>:Decodable {let cursor:Int,row:T}
struct AgentReceipt:Decodable {
    let sha256:String?,json_sha256:String?,cursor:Int,scope:String
    func matches(scope:String,cursor:Int)->Bool {
        guard self.scope==scope,self.cursor==cursor,sha256 != nil || json_sha256 != nil else {return false}
        return (sha256.map(agentSHA) ?? true) && (json_sha256.map(agentSHA) ?? true)
    }
    // A cursor alone is not proof that earlier packages were received.
    // The same device may have several independent selection scopes.
    static func validateHistory(_ raw:Data) throws {
        struct Device:Decodable {}
        struct History:Decodable {
            let version:Int
            let receipts:[String:AgentReceipt]
            let cursors:[String:Int]
            let devices:[String:Device]
        }
        let saved=try JSONDecoder().decode(History.self,from:raw)
        try agentRequire(saved.version==1 && saved.receipts.count<=10_000,"本机 PC 档案版本或回执数量异常")
        var devices=Set<String>(),latest=[String:Int]()
        for (id,receipt) in saved.receipts {
            let parts=id.components(separatedBy:":")
            try agentRequire(parts.count==2 && parts.allSatisfy(agentUUID) && agentSHA(receipt.scope) &&
                (0...9_007_199_254_740_991).contains(receipt.cursor) &&
                receipt.matches(scope:receipt.scope,cursor:receipt.cursor),"本机 PC 档案回执异常，请保留原件并核对备份")
            devices.insert(parts[0])
            let key=parts[0]+":"+receipt.scope
            latest[key]=max(receipt.cursor,latest[key] ?? 0)
        }
        try agentRequire(saved.cursors==latest && Set(saved.devices.keys)==devices,
                         "PC 档案游标与已接收回执不一致，请保留原件并核对备份")
    }

    // A ZIP may follow a metadata-only JSON for the same device/package.
    // The transport digests differ, but the scope and end cursor cannot change.
    static func checkReplay(_ raw:Data,manifest:AgentManifest) throws {
        struct Saved:Decodable {let receipts:[String:AgentReceipt]}
        let known=try JSONDecoder().decode(Saved.self,from:raw)
        let key=manifest.device_id+":"+manifest.package_id
        guard let saved=known.receipts[key], saved.matches(scope:manifest.scope_sha256,cursor:manifest.through_cursor)
        else {throw AgentImportError.invalid("同一设备和包的范围或游标不一致，已保留原档案")}
    }
}
struct AgentGame:Decodable,Identifiable {let id,title,platform:String;let enabled:Bool}
struct AgentInstallation:Decodable {let id,game_id:String;let profile_id:String?}
struct AgentProduct:Decodable {let game_id,provider,product_id:String;let profile_id:String?}
struct AgentObservedSession:Decodable,Identifiable {
    let id,game_id,installation_id,end_reason:String
    let start_ms,end_ms,observed_run_ms,foreground_observed_ms,foreground_known_ms:Int64
    var exactLegacy:Bool {start_ms%1000==0 && end_ms%1000==0 && end_ms>start_ms &&
        end_ms-start_ms==observed_run_ms && end_ms/1000<253402300800}
}
struct AgentAsset:Decodable,Identifiable {
    let id,game_id,kind,sha256,file_ext:String
    let bytes,created_at:Int64
    let installation_id,profile_id,session_id,object,thumbnail:String?
}
struct AgentMediaEvent:Decodable,Identifiable {
    let id,game_id,asset_id,time_source:String
    let captured_at:Int64?,observed_at:Int64
}
struct AgentSave:Decodable,Identifiable {
    struct File:Decodable,Identifiable {let id,asset_id:String}
    let id,game_id,source_id:String
    let created_at,total_bytes:Int64
    let file_count:Int,files:[File]
}
struct AgentHistory:Decodable {let game_id:String?;let profile_id:String;let app_id:Int;let cumulative_minutes,last_played_unix:Int64?;let observed_at:Int64}
struct AgentBuild:Decodable {let game_id:String?;let app_id:Int;let build_id,last_updated_unix:Int64?;let observed_at:Int64}
struct AgentShortcut:Decodable {let game_id:String?;let profile_id,shortcut_game_id,title:String;let last_played_unix:Int64?;let observed_at:Int64}
struct AgentDetails:Decodable {let game_id:String?;let app_id:Int;let title,source,store_page:String;let developers,publishers,genres:[String];let release_date,header_image:String?;let observed_at:Int64}
struct AgentLegacy:Decodable {let id,kind,title,platform:String;let game_id:String?;let start_unix,end_unix,cumulative_minutes:Int64?;let imported_at:Int64}
struct AgentMedal:Decodable,Identifiable {
    let id,name,description,progress:String
    let state:String,hidden:Bool,observed_at:Int64
    let unlocked_at:Int64?
}
struct AgentMedalSheet:Decodable,Identifiable {
    let game_id,profile_id,product_id,source:String
    let observed_at,read_at:Int64
    let earned,total:Int
    let complete:Bool
    let entries:[AgentMedal]
    var id:String {game_id+":"+product_id+":"+profile_id}
}
struct AgentDeviceArchive:Decodable {
    var achievements:[String:AgentRecord<AgentMedalSheet>]?
    func medals(for game:String)->[AgentMedalSheet] {
        (achievements ?? [:]).values.map(\.row).filter{$0.game_id==game}.sorted{$0.id<$1.id}
    }
    let games:[String:AgentRecord<AgentGame>],installations:[String:AgentRecord<AgentInstallation>],products:[String:AgentRecord<AgentProduct>]
    let sessions:[String:AgentRecord<AgentObservedSession>],assets:[String:AgentRecord<AgentAsset>],media_events:[String:AgentRecord<AgentMediaEvent>]
    let save_versions:[String:AgentRecord<AgentSave>],steam_history:[String:AgentRecord<AgentHistory>],steam_builds:[String:AgentRecord<AgentBuild>]
    let steam_shortcuts:[String:AgentRecord<AgentShortcut>],steam_details:[String:AgentRecord<AgentDetails>],legacy:[String:AgentRecord<AgentLegacy>]
    var gameList:[AgentGame] {games.values.map(\.row).sorted {$0.title.localizedStandardCompare($1.title) == .orderedAscending}}
}
struct AgentArchiveIndex:Decodable {
    let version:Int
    let receipts:[String:AgentReceipt],cursors:[String:Int],devices:[String:AgentDeviceArchive]
    static var empty:Self {Self(version:1,receipts:[:],cursors:[:],devices:[:])}
}

struct AgentFolderItem:Identifiable {
    let relative:String,ready:AgentReady
    var alternatives=[String]()
    var id:String {relative}
    var packageKey:String {ready.device_id+":"+ready.package_id}
    var cursorKey:String {ready.device_id+":"+ready.scope_sha256}
    func samePayload(as other:Self)->Bool {
        packageKey==other.packageKey && ready.scope_sha256==other.ready.scope_sha256 &&
        ready.from_cursor==other.ready.from_cursor && ready.through_cursor==other.ready.through_cursor &&
        ready.sha256==other.ready.sha256 && ready.bytes==other.ready.bytes
    }

    // A cloud provider can expose both identical markers before both ZIPs
    // arrive. All scanned markers must still agree, even the unchosen copy.
    func verifiedSource(read:(String)throws->(URL,AgentReady),exists:(URL)->Bool) throws -> (URL,AgentReady) {
        let candidates=try ([relative]+alternatives).map {path in
            let (url,fresh)=try read(path)
            try agentRequire(samePayload(as:Self(relative:path,ready:fresh)) &&
                (path != relative || fresh.filename==ready.filename),"完成标记已更新，请重新扫描")
            return (url,fresh)
        }
        // Preserve the coordinated provider download path if no file is
        // visible yet. Staging still verifies the full ZIP before preview.
        return candidates.first(where:{exists($0.0)}) ?? candidates[0]
    }
}

struct AgentFolderListing {
    let items:[AgentFolderItem]
    let pending,conflicts,duplicates:Int

    init(_ source:[AgentFolderItem],pending:Int) {
        self.pending=pending
        var unique=[String:AgentFolderItem]()
        var blocked=Set<String>()
        // The same package may appear in both the root and device directory.
        // Neither location wins when markers disagree.
        for item in source.sorted(by:{$0.relative<$1.relative}) {
            if let prior=unique[item.packageKey] {
                if !item.samePayload(as:prior) {blocked.insert(item.packageKey)}
                else {unique[item.packageKey]?.alternatives.append(item.relative)}
            } else {unique[item.packageKey]=item}
        }
        conflicts=blocked.count
        duplicates=source.filter{!blocked.contains($0.packageKey)}.count-(unique.count-blocked.count)
        items=unique.values.filter{!blocked.contains($0.packageKey)}.sorted {a,b in
            if a.cursorKey != b.cursorKey {return a.cursorKey<b.cursorKey}
            if a.ready.through_cursor != b.ready.through_cursor {return a.ready.through_cursor<b.ready.through_cursor}
            if a.ready.kindOrder != b.ready.kindOrder {return a.ready.kindOrder<b.ready.kindOrder}
            return a.packageKey<b.packageKey
        }
    }
}

/// ZIP receipts are separate from metadata-only JSON receipts.
enum AgentFolderReceiptState: Equatable {
    case new, metadataOnly, received, conflict, needsHistory
    static func resolve(_ receipt:AgentReceipt?,marker:AgentReady,cursor:Int?=nil)->Self {
        guard let receipt else {
            if let from=marker.from_cursor, (cursor ?? -1)<from {return .needsHistory}
            return .new
        }
        guard receipt.matches(scope:marker.scope_sha256,cursor:marker.through_cursor) else {return .conflict}
        guard let zip=receipt.sha256 else {return receipt.json_sha256 != nil ? .metadataOnly:.conflict}
        return zip==marker.sha256 ? .received:.conflict
    }
}

/// Local snapshot metadata, not an Agent exchange package. No absolute paths.
struct AgentBackupObject: Codable, Equatable {
    let digest:String
    let bytes:Int
}
struct AgentObjectReference: Equatable {
    let digest:String
    let bytes:Int?
    let limit:Int
}
struct AgentBackupManifest: Codable, Equatable {
    static let maxObjects=20000
    static let maxBytes:Int64=8*1024*1024*1024
    static let manifestLimit=4*1024*1024
    var format="playlog-agent-vault-backup"
    var version=1
    let indexSHA:String
    let indexBytes:Int
    let objects:[AgentBackupObject]

    var totalBytes:Int64 {objects.reduce(Int64(indexBytes)){$0+Int64($1.bytes)}}
    func validated(references:[String:AgentObjectReference]) throws {
        try agentRequire(format=="playlog-agent-vault-backup" && version==1 && agentSHA(indexSHA) &&
            indexBytes>0 && indexBytes<=64*1024*1024 && objects.count<=Self.maxObjects &&
            Set(objects.map(\.digest)).count==objects.count && Set(objects.map(\.digest))==Set(references.keys),"备份清单或索引范围无效")
        for item in objects {
            guard let ref=references[item.digest] else {throw AgentImportError.invalid("未知备份对象")}
            try agentRequire(agentSHA(item.digest) && item.bytes>0 && item.bytes<=ref.limit &&
                (ref.bytes==nil || ref.bytes==item.bytes),"备份对象大小无效")
        }
        try agentRequire(totalBytes<=Self.maxBytes,"备份超过 8 GiB")
    }
}
struct AgentVaultInventory {
    let references:[String:AgentObjectReference]
    let metadataOnly:Int
    init(_ index:AgentArchiveIndex) throws {
        var refs=[String:AgentObjectReference](),unavailable=0
        func add(_ digest:String,bytes:Int?,limit:Int) throws {
            try agentRequire(agentSHA(digest) && (bytes.map{$0>0 && $0<=limit} ?? true),"本机对象引用无效")
            if let old=refs[digest] {
                if let a=old.bytes,let b=bytes {try agentRequire(a==b,"同一摘要大小不一致")}
                let maxSize=min(old.limit,limit),size=old.bytes ?? bytes
                try agentRequire(size.map{$0<=maxSize} ?? true,"对象大小超过引用限制")
                refs[digest]=AgentObjectReference(digest:digest,bytes:size,limit:maxSize)
            }else {
                refs[digest]=AgentObjectReference(digest:digest,bytes:bytes,limit:limit)
            }
        }
        for device in index.devices.values {
            for record in device.assets.values {
                let asset=record.row
                if let digest=asset.object {
                    try agentRequire(digest==asset.sha256 && asset.bytes>0 && asset.bytes<=1024*1024*1024,"原件引用无效")
                    try add(digest,bytes:Int(asset.bytes),limit:1024*1024*1024)
                }else {unavailable+=1}
                if let digest=asset.thumbnail {try add(digest,bytes:nil,limit:524288)}
            }
        }
        references=refs;metadataOnly=unavailable
    }
}
struct AgentVaultAudit {
    let verified,missing,invalid,metadataOnly:Int
    let bytes:Int64
    var complete:Bool {missing==0 && invalid==0}
}
struct AgentBackupInspection {
    let manifest:AgentBackupManifest
    let fingerprint:String
    let matchesLocal:Bool
    let missingLocal:Int
    let canRestore:Bool
    let devices,games,sessions,saves,receipts:Int
}

actor AgentVault {
    static let shared=AgentVault(root:URL.applicationSupportDirectory.appending(path:"PlayLogAgent-v1",directoryHint:.isDirectory))
    static let indexLimit=64*1024*1024
    let root:URL
    private var indexURL:URL {root.appending(path:"index.json")}
    private var objects:URL {root.appending(path:"objects",directoryHint:.isDirectory)}
    private let fm=FileManager.default
    init(root:URL) {self.root=root}

    private func rawIndex() throws -> Data {
        let data:Data
        do {
            guard let bytes=try TransferDisk.readIfPresent(indexURL,limit:Self.indexLimit) else {return Data()}
            data=bytes
        } catch TransferFailure.large {throw AgentImportError.tooLarge}
        catch is TransferFailure {throw AgentImportError.invalid("本机 PC 档案索引已变化或无效，请重新核对")}
        try AgentReceipt.validateHistory(data)
        return data
    }
    func read() throws -> AgentArchiveIndex {
        let raw=try rawIndex()
        if raw.isEmpty {return .empty}
        let decoded=try JSONDecoder().decode(AgentArchiveIndex.self,from:raw)
        try agentRequire(decoded.version==1,"Agent 索引版本无效")
        return decoded
    }
    private func text(_ data:Data) throws -> String {
        guard let s=String(data:data,encoding:.utf8) else {throw AgentImportError.invalid("JSON 不是 UTF-8")}
        return s
    }
    private func readyFile(_ url:URL) throws -> AgentReady {
        try ensureDownloaded(url,max:65536)
        var failure:NSError?
        var result:Result<Data,Error> = .failure(AgentImportError.unavailable)
        NSFileCoordinator().coordinate(readingItemAt:url,options:[],error:&failure) { coordinated in
            result=Result {
                let h=try FileHandle(forReadingFrom:coordinated);defer{try? h.close()}
                let bytes=try h.read(upToCount:65537) ?? Data()
                guard bytes.count<=65536 else {throw AgentImportError.tooLarge}
                return bytes
            }
        }
        if let failure {throw failure}
        return try AgentReady.parse(result.get())
    }
    private func ensureDownloaded(_ url:URL,max:Int) throws {
        let v=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey,.ubiquitousItemDownloadingStatusKey,.ubiquitousItemHasUnresolvedConflictsKey])
        if v.ubiquitousItemHasUnresolvedConflicts==true {throw AgentImportError.invalid("网盘文件有冲突版本")}
        if v.ubiquitousItemDownloadingStatus == .notDownloaded {
            try? fm.startDownloadingUbiquitousItem(at:url);throw AgentImportError.unavailable
        }
        guard v.isRegularFile==true,v.isSymbolicLink != true,let size=v.fileSize,size>0,size<=max else {throw AgentImportError.invalid("不支持的文件类型或大小")}
    }
    private func stagedCopy(_ url:URL,_ dest:URL,max:Int=AgentZIP.limit) throws {
        try ensureDownloaded(url,max:max)
        var problem:NSError?
        var result:Result<Void,Error> = .failure(AgentImportError.unavailable)
        NSFileCoordinator().coordinate(readingItemAt:url,options:[],error:&problem) { coordinated in
            result=Result {
                // Explicit bounded copy protects against a file growing between
                // resource-value check and copying, including cloud placeholders.
                let values=try coordinated.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
                try agentRequire(values.isRegularFile==true && values.isSymbolicLink != true &&
                    (values.fileSize.map{$0>0 && $0<=max} ?? false),"暂存文件已变化")
                let source=try FileHandle(forReadingFrom:coordinated);defer{try? source.close()}
                try agentRequire(fm.createFile(atPath:dest.path,contents:nil,attributes:[.protectionKey:FileProtectionType.complete]),"不能创建暂存包")
                let output=try FileHandle(forWritingTo:dest);defer{try? output.close()}
                var count=0
                while let bytes=try source.read(upToCount:AgentZIP.chunk),!bytes.isEmpty {
                    try Task.checkCancellation()
                    count+=bytes.count;guard count<=max else {throw AgentImportError.tooLarge}
                    try output.write(contentsOf:bytes)
                }
                try output.synchronize()
            }
        }
        if let problem {throw problem}
        try result.get()
    }
    private func prepare(_ url:URL,marker:AgentReady?) throws -> AgentPrepared {
        let directory=fm.temporaryDirectory.appending(path:"PlayLog-Agent-Preview-"+UUID().uuidString,directoryHint:.isDirectory)
        try fm.createDirectory(at:directory,withIntermediateDirectories:false,attributes:[.protectionKey:FileProtectionType.complete])
        do {
            let zipURL=directory.appending(path:"package.zip")
            try stagedCopy(url,zipURL)
            let (zipSHA,bytes)=try AgentZIP.hashFile(zipURL)
            let zip=try AgentZIP(zipURL)
            let core=try AgentCore()
            let mText=try text(zip.json("manifest.json")),m=try core.manifest(mText)
            try marker?.verify(m,sha:zipSHA,bytes:bytes)
            try agentRequire(zip.entries.count==m.files.count+1 && m.files.allSatisfy{zip.entries[$0.path]?.size==$0.size},"文件清单与 ZIP 不匹配")
            let rData=try zip.json("records.json")
            try agentRequire(m.files.first(where:{$0.path=="records.json"})?.sha256==agentHash(rData),"记录摘要不符")
            let rText=try text(rData),base=try rawIndex()
            let (_,summary)=try core.plan(text(base),mText,rText,zipSHA)
            if summary.duplicate {try AgentReceipt.checkReplay(base,manifest:m)}
            for f in m.files where f.path != "records.json" {try zip.stage(f,at:directory)}
            try fm.removeItem(at:zipURL)
            return AgentPrepared(directory:directory,manifest:m,manifestText:mText,recordsText:rText,packageSHA:zipSHA,transport:"zip",baseline:agentHash(base),summary:summary)
        } catch {
            try? fm.removeItem(at:directory)
            throw error
        }
    }
    func prepareFile(_ url:URL) throws -> AgentPrepared {
        let scoped=url.startAccessingSecurityScopedResource()
        defer{if scoped {url.stopAccessingSecurityScopedResource()}}
        if url.pathExtension.lowercased()=="json" {return try prepareJSON(url)}
        return try prepare(url,marker:nil)
    }
    private func prepareJSON(_ url:URL) throws -> AgentPrepared {
        let directory=fm.temporaryDirectory.appending(path:"PlayLog-Agent-Preview-"+UUID().uuidString,directoryHint:.isDirectory)
        try fm.createDirectory(at:directory,withIntermediateDirectories:false,attributes:[.protectionKey:FileProtectionType.complete])
        do {
            let staged=directory.appending(path:"preview.json")
            try stagedCopy(url,staged,max:Self.indexLimit)
            let core=try AgentCore()
            let (mText,rText,digest)=try core.jsonEnvelope(text(Data(contentsOf:staged)))
            let m=try core.manifest(mText),base=try rawIndex()
            try agentRequire(m.files.count==1 && m.files[0].path=="records.json" && m.files[0].size==rText.utf8.count,"纯 JSON 记录长度不符")
            let (_,summary)=try core.plan(text(base),mText,rText,digest,transport:"json")
            if summary.duplicate {try AgentReceipt.checkReplay(base,manifest:m)}
            try fm.removeItem(at:staged)
            return AgentPrepared(directory:directory,manifest:m,manifestText:mText,recordsText:rText,packageSHA:digest,transport:"json",baseline:agentHash(base),summary:summary)
        } catch {
            try? fm.removeItem(at:directory);throw error
        }
    }
    func discard(_ prepared:AgentPrepared) {
        // Only the privately created preview directory; never the source.
        if prepared.directory.deletingLastPathComponent()==fm.temporaryDirectory &&
            prepared.directory.lastPathComponent.hasPrefix("PlayLog-Agent-Preview-") {try? fm.removeItem(at:prepared.directory)}
    }
    func commit(_ prepared:AgentPrepared) throws -> AgentArchiveIndex {
        let current=try rawIndex()
        guard agentHash(current)==prepared.baseline else {throw AgentImportError.stale}
        if prepared.summary.duplicate {try AgentReceipt.checkReplay(current,manifest:prepared.manifest)}
        let (next,_)=try AgentCore().plan(text(current),prepared.manifestText,prepared.recordsText,prepared.packageSHA,transport:prepared.transport)
        // Content is published before the atomic index. A disk failure may
        // leave unreferenced verified content, but cannot publish a partial index.
        try fm.createDirectory(at:objects,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
        var available=Set<String>()
        for f in prepared.manifest.files where f.path != "records.json" && available.insert(f.sha256).inserted {
            let source=prepared.directory.appending(path:f.sha256),dest=objects.appending(path:f.sha256)
            let (sha,size)=try AgentZIP.hashFile(source,limit:1024*1024*1024)
            try agentRequire(sha==f.sha256 && size==f.size,"预览文件已变动")
            if fm.fileExists(atPath:dest.path) {
                let (old,n)=try AgentZIP.hashFile(dest,limit:1024*1024*1024)
                try agentRequire(old==sha && n==size,"本机已有的对象损坏，保留原件")
            } else {
                let partial=objects.appending(path:".partial-"+UUID().uuidString)
                defer{try? fm.removeItem(at:partial)}
                try fm.copyItem(at:source,to:partial)
                let (copied,n)=try AgentZIP.hashFile(partial,limit:1024*1024*1024)
                try agentRequire(copied==sha && n==size,"复制后校验失败")
                try fm.moveItem(at:partial,to:dest)
            }
        }
        let decoded=try JSONDecoder().decode(AgentArchiveIndex.self,from:next)
        try next.write(to:indexURL,options:[.atomic,.completeFileProtection])
        discard(prepared)
        return decoded
    }
    /// Only missing files may be repaired. Unreadable or corrupt files are
    /// never classified as missing, replaced, or silently removed.
    private func objectPresent(_ url:URL) throws -> Bool {
        do {
            // A fresh attributes lookup also treats a dangling symlink as an
            // existing entry, so repair cannot replace it as a missing object.
            _=try fm.attributesOfItem(atPath:url.path)
            return true
        }catch let e as NSError where e.domain==NSCocoaErrorDomain &&
            (e.code==NSFileReadNoSuchFileError || e.code==NSFileNoSuchFileError) {return false}
    }
    private func checkedObject(_ url:URL,reference:AgentObjectReference) throws -> AgentBackupObject {
        let (hash,size)=try AgentZIP.hashFile(url,limit:reference.limit)
        try agentRequire(hash==reference.digest && (reference.bytes==nil || reference.bytes==size),"文件摘要或大小不符")
        return AgentBackupObject(digest:hash,bytes:size)
    }
    private func ordinaryDirectory(_ url:URL) throws {
        let v=try url.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
        try agentRequire(v.isDirectory==true && v.isSymbolicLink != true,"备份目录不是普通目录")
    }
    func audit() throws -> AgentVaultAudit {
        let inventory=try AgentVaultInventory(read())
        if try objectPresent(objects) {try ordinaryDirectory(objects)}
        var verified=0,missing=0,invalid=0,bytes:Int64=0
        for ref in inventory.references.values {
            try Task.checkCancellation()
            let url=objects.appending(path:ref.digest)
            do {
                if try !objectPresent(url) {missing+=1;continue}
                let entry=try checkedObject(url,reference:ref)
                verified+=1;bytes+=Int64(entry.bytes)
            }catch {invalid+=1}
        }
        return AgentVaultAudit(verified:verified,missing:missing,invalid:invalid,metadataOnly:inventory.metadataOnly,bytes:bytes)
    }
    /// Copy the byte-exact ledger and every referenced local object. The
    /// manifest is written last; incomplete folders are not valid backups.
    func exportBackup(to folder:URL) throws -> String {
        let access=folder.startAccessingSecurityScopedResource()
        defer{if access {folder.stopAccessingSecurityScopedResource()}}
        let raw=try rawIndex()
        try agentRequire(!raw.isEmpty,"暂无可备份的 PC 档案")
        let index=try JSONDecoder().decode(AgentArchiveIndex.self,from:raw)
        try agentRequire(index.version==1,"本机索引版本不支持")
        let inventory=try AgentVaultInventory(index)
        let refs=inventory.references.values.sorted{$0.digest<$1.digest}
        try agentRequire(refs.count<=AgentBackupManifest.maxObjects,"备份对象超过 20000 个")
        if !refs.isEmpty {try ordinaryDirectory(objects)}
        var entries=[AgentBackupObject](),total=Int64(raw.count)
        for ref in refs {
            try Task.checkCancellation()
            let entry=try checkedObject(objects.appending(path:ref.digest),reference:ref)
            total+=Int64(entry.bytes)
            try agentRequire(total<=AgentBackupManifest.maxBytes,"备份超过 8 GiB")
            entries.append(entry)
        }
        let manifest=AgentBackupManifest(indexSHA:agentHash(raw),indexBytes:raw.count,objects:entries)
        try manifest.validated(references:inventory.references)
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        let manifestData=try encoder.encode(manifest)
        try agentRequire(manifestData.count<=AgentBackupManifest.manifestLimit,"备份清单过大")
        let name="PlayLog-PC-Backup-"+UUID().uuidString
        var problem:NSError?
        var result:Result<Void,Error> = .failure(AgentImportError.unavailable)
        NSFileCoordinator().coordinate(writingItemAt:folder,options:[],error:&problem) { parent in
            result=Result {
                try ordinaryDirectory(parent)
                let target=parent.appending(path:name,directoryHint:.isDirectory)
                try fm.createDirectory(at:target,withIntermediateDirectories:false)
                do {
                    let files=target.appending(path:"objects",directoryHint:.isDirectory)
                    try fm.createDirectory(at:files,withIntermediateDirectories:false)
                    for entry in entries {
                        try Task.checkCancellation()
                        let source=objects.appending(path:entry.digest),dest=files.appending(path:entry.digest)
                        try fm.copyItem(at:source,to:dest)
                        let (hash,size)=try AgentZIP.hashFile(dest,limit:entry.bytes)
                        try agentRequire(hash==entry.digest && size==entry.bytes,"备份复制校验失败")
                    }
                    let ledger=target.appending(path:"index.json")
                    try raw.write(to:ledger,options:[.atomic])
                    let (sha,size)=try AgentZIP.hashFile(ledger,limit:Self.indexLimit)
                    try agentRequire(sha==manifest.indexSHA && size==manifest.indexBytes,"备份索引校验失败")
                    try Task.checkCancellation()
                    try manifestData.write(to:target.appending(path:"backup.json"),options:[.atomic])
                } catch {
                    // This directory was created exclusively by this operation.
                    try? fm.removeItem(at:target)
                    throw error
                }
            }
        }
        if let problem {throw problem}
        try result.get()
        return name
    }
    /// Coordinate cloud reads into bounded private staging. Verify all bytes
    /// before offering repair or explicitly requested empty-vault restore.
    private func readBackup(_ folder:URL,stage:URL,expected:AgentBackupInspection?=nil,restoreEmpty:Bool=false) throws -> AgentBackupInspection {
        try ordinaryDirectory(folder)
        let files=folder.appending(path:"objects",directoryHint:.isDirectory)
        try ordinaryDirectory(files)
        let localManifest=stage.appending(path:"backup.json"),localIndex=stage.appending(path:"index.json")
        try stagedCopy(folder.appending(path:"backup.json"),localManifest,max:AgentBackupManifest.manifestLimit)
        let rawManifest=try Data(contentsOf:localManifest)
        let manifest=try JSONDecoder().decode(AgentBackupManifest.self,from:rawManifest)
        let fingerprint=agentHash(rawManifest)
        if let expected {
            guard fingerprint==expected.fingerprint,manifest==expected.manifest else {throw AgentImportError.stale}
        }
        try stagedCopy(folder.appending(path:"index.json"),localIndex,max:Self.indexLimit)
        let raw=try Data(contentsOf:localIndex)
        try agentRequire(raw.count==manifest.indexBytes && agentHash(raw)==manifest.indexSHA,"备份索引摘要不符")
        let decoded=try JSONDecoder().decode(AgentArchiveIndex.self,from:raw)
        try agentRequire(decoded.version==1,"备份索引版本不支持")
        let refs=try AgentVaultInventory(decoded).references
        try manifest.validated(references:refs)
        if try objectPresent(root) {try ordinaryDirectory(root)}
        let local=try rawIndex()
        let matches=local==raw
        let indexExists=try objectPresent(indexURL)
        let canRestore=local.isEmpty && !indexExists
        if let expected {
            if restoreEmpty {
                guard expected.canRestore,canRestore else {throw AgentImportError.stale}
            } else {
                guard expected.matchesLocal,matches else {throw AgentImportError.stale}
            }
        }
        // A same-index repair retains the pre-existing compatible path.
        // Installing a ledger into an empty vault requires complete semantic
        // validation (including fields not represented by the Swift UI).
        if canRestore {try AgentCore().validateBackup(text(raw),objects:manifest.objects)}
        if (matches || canRestore),try objectPresent(objects) {try ordinaryDirectory(objects)}
        var missing=0
        for entry in manifest.objects {
            try Task.checkCancellation()
            let source=files.appending(path:entry.digest),copy=stage.appending(path:entry.digest)
            try stagedCopy(source,copy,max:entry.bytes)
            let (sha,size)=try AgentZIP.hashFile(copy,limit:entry.bytes)
            try agentRequire(sha==entry.digest && size==entry.bytes,"备份对象校验失败")
            let target=objects.appending(path:entry.digest)
            let absent = (matches || canRestore) ? try !objectPresent(target):false
            if absent {missing+=1}
            if canRestore && !absent {
                let (existing,n)=try AgentZIP.hashFile(target,limit:entry.bytes)
                try agentRequire(existing==entry.digest && n==entry.bytes,"本机已有对象不匹配，不能恢复")
            }
            // Only retain files that are needed by the confirmed operation.
            if expected==nil || !absent {try fm.removeItem(at:copy)}
        }
        return AgentBackupInspection(manifest:manifest,fingerprint:fingerprint,matchesLocal:matches,missingLocal:missing,
            canRestore:canRestore,devices:decoded.devices.count,
            games:decoded.devices.values.reduce(0){$0+$1.games.count},
            sessions:decoded.devices.values.reduce(0){$0+$1.sessions.count},
            saves:decoded.devices.values.reduce(0){$0+$1.save_versions.count},receipts:decoded.receipts.count)
    }
    private func backupStage() throws -> URL {
        let stage=fm.temporaryDirectory.appending(path:"PlayLog-Agent-Backup-"+UUID().uuidString,directoryHint:.isDirectory)
        try fm.createDirectory(at:stage,withIntermediateDirectories:false,attributes:[.protectionKey:FileProtectionType.complete])
        return stage
    }
    func inspectBackup(_ folder:URL) throws -> AgentBackupInspection {
        let access=folder.startAccessingSecurityScopedResource()
        defer{if access {folder.stopAccessingSecurityScopedResource()}}
        let stage=try backupStage()
        defer{try? fm.removeItem(at:stage)}
        return try readBackup(folder,stage:stage)
    }
    func repairBackup(_ folder:URL,expected:AgentBackupInspection) throws -> Int {
        let access=folder.startAccessingSecurityScopedResource()
        defer{if access {folder.stopAccessingSecurityScopedResource()}}
        let stage=try backupStage()
        defer{try? fm.removeItem(at:stage)}
        let verified=try readBackup(folder,stage:stage,expected:expected)
        guard verified.matchesLocal else {throw AgentImportError.stale}
        if verified.missingLocal==0 {return 0}
        try fm.createDirectory(at:objects,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
        try ordinaryDirectory(objects)
        var repaired=0
        for item in verified.manifest.objects {
            try Task.checkCancellation()
            let staged=stage.appending(path:item.digest),dest=objects.appending(path:item.digest)
            guard try objectPresent(staged),try !objectPresent(dest) else {continue}
            let partial=objects.appending(path:".partial-"+UUID().uuidString)
            defer{try? fm.removeItem(at:partial)}
            try fm.copyItem(at:staged,to:partial)
            let (sha,size)=try AgentZIP.hashFile(partial,limit:item.bytes)
            try agentRequire(sha==item.digest && size==item.bytes,"修复复制校验失败")
            // moveItem fails rather than replacing any newly existing file.
            try fm.moveItem(at:partial,to:dest)
            repaired+=1
        }
        return repaired
    }
    /// Explicit restore only into an absent index, never an existing empty
    /// or non-empty index. Content is installed first, then a no-replace
    /// rename publishes the byte-exact validated ledger.
    func restoreBackup(_ folder:URL,expected:AgentBackupInspection) throws -> AgentArchiveIndex {
        guard expected.canRestore else {throw AgentImportError.stale}
        let access=folder.startAccessingSecurityScopedResource()
        defer{if access {folder.stopAccessingSecurityScopedResource()}}
        let stage=try backupStage()
        defer{try? fm.removeItem(at:stage)}
        let verified=try readBackup(folder,stage:stage,expected:expected,restoreEmpty:true)
        guard verified.canRestore,try !objectPresent(indexURL) else {throw AgentImportError.stale}
        let raw=try Data(contentsOf:stage.appending(path:"index.json"))
        try agentRequire(raw.count==verified.manifest.indexBytes && agentHash(raw)==verified.manifest.indexSHA,"暂存索引已变动")
        let decoded=try JSONDecoder().decode(AgentArchiveIndex.self,from:raw)
        try fm.createDirectory(at:objects,withIntermediateDirectories:true,attributes:[.protectionKey:FileProtectionType.complete])
        try ordinaryDirectory(root);try ordinaryDirectory(objects)
        for item in verified.manifest.objects {
            try Task.checkCancellation()
            let dest=objects.appending(path:item.digest)
            if try !objectPresent(dest) {
                let source=stage.appending(path:item.digest)
                let partial=objects.appending(path:".partial-"+UUID().uuidString)
                defer{try? fm.removeItem(at:partial)}
                try fm.copyItem(at:source,to:partial)
                let (sha,size)=try AgentZIP.hashFile(partial,limit:item.bytes)
                try agentRequire(sha==item.digest && size==item.bytes,"恢复文件校验失败")
                try fm.moveItem(at:partial,to:dest)
            }
            let (sha,size)=try AgentZIP.hashFile(dest,limit:item.bytes)
            try agentRequire(sha==item.digest && size==item.bytes,"已存在文件不匹配")
        }
        try Task.checkCancellation()
        let pending=root.appending(path:".index-"+UUID().uuidString)
        defer{try? fm.removeItem(at:pending)}
        try raw.write(to:pending,options:[.atomic,.completeFileProtection])
        guard try !objectPresent(indexURL) else {throw AgentImportError.stale}
        try fm.moveItem(at:pending,to:indexURL)
        return decoded
    }
    private func rootURL(_ bookmark:Data) throws -> URL {
        var stale=false
        let url=try URL(resolvingBookmarkData:bookmark,options:[],relativeTo:nil,bookmarkDataIsStale:&stale)
        guard !stale,url.startAccessingSecurityScopedResource() else {throw AgentImportError.unavailable}
        return url
    }
    private func readyIn(_ root:URL,relative:String) throws -> (URL,AgentReady) {
        let components=relative.components(separatedBy:"/")
        guard (1...2).contains(components.count),components.last!.hasSuffix(".ready.json"),
              components.count==1 || agentUUID(components[0]) else {throw AgentImportError.invalid("无效同步目录")}
        let name=components.last!,stem=String(name.dropLast(".ready.json".count))
        let remote=stem.count==73 && agentUUID(String(stem.prefix(36))) && stem.dropFirst(36).first=="-" && agentUUID(String(stem.suffix(36)))
        try agentRequire(agentUUID(stem) || remote,"无效完成标记名称")
        if components.count==2 {
            let nested=root.appending(path:components[0])
            let v=try nested.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            try agentRequire(v.isDirectory==true && v.isSymbolicLink != true,"同步目录不是普通目录")
        }
        let file=components.reduce(root){$0.appending(path:$1)}
        let r=try readyFile(file)
        try agentRequire(file.lastPathComponent==String(r.filename.dropLast(4))+".ready.json" &&
            (components.count==1 || components[0]==r.device_id),"完成标记名称或设备不匹配")
        return (file.deletingLastPathComponent().appending(path:r.filename),r)
    }
    func listFolder(_ bookmark:Data) throws -> AgentFolderListing {
        let root=try rootURL(bookmark);defer{root.stopAccessingSecurityScopedResource()}
        var relative=[String](),pending=0
        let top=try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey],options:[.skipsHiddenFiles])
        guard top.count<=2000 else {throw AgentImportError.tooLarge}
        for file in top {
            let v=try file.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey])
            if v.isSymbolicLink==true {continue}
            if v.isDirectory==true && agentUUID(file.lastPathComponent) {
                let nested=try fm.contentsOfDirectory(at:file,includingPropertiesForKeys:nil,options:[.skipsHiddenFiles])
                guard nested.count<=2000 else {throw AgentImportError.tooLarge}
                relative += nested.filter{$0.lastPathComponent.hasSuffix(".ready.json")}.map{file.lastPathComponent+"/"+$0.lastPathComponent}
            } else if file.lastPathComponent.hasSuffix(".ready.json"){relative.append(file.lastPathComponent)}
            guard relative.count<=2000 else {throw AgentImportError.tooLarge}
        }
        var items=[AgentFolderItem]()
        for rel in relative {
            do {let (_,r)=try readyIn(root,relative:rel);items.append(AgentFolderItem(relative:rel,ready:r))}
            catch {pending+=1}
        }
        return AgentFolderListing(items,pending:pending)
    }
    func prepareFolder(_ bookmark:Data,item:AgentFolderItem) throws -> AgentPrepared {
        let root=try rootURL(bookmark);defer{root.stopAccessingSecurityScopedResource()}
        let (zip,r)=try item.verifiedSource(read:{try readyIn(root,relative:$0)},
                                            exists:{fm.fileExists(atPath:$0.path)})
        return try prepare(zip,marker:r)
    }
    func exportObject(_ digest:String,ext:String) throws -> URL {
        try agentRequire(agentSHA(digest) && ext.utf8.count<=16 && ext.utf8.allSatisfy{(48...57).contains($0)||(65...90).contains($0)||(97...122).contains($0)},"无效文件 ID")
        try ordinaryDirectory(objects)
        let source=objects.appending(path:digest), (actual,expectedSize)=try AgentZIP.hashFile(source,limit:1024*1024*1024)
        try agentRequire(actual==digest,"本机资源损坏")
        let dir=fm.temporaryDirectory.appending(path:"PlayLog-Agent-Share-"+UUID().uuidString,directoryHint:.isDirectory)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.protectionKey:FileProtectionType.complete])
        let file=dir.appending(path:String(digest.prefix(20))+(ext.isEmpty ? "" : "."+ext))
        do {
            try fm.copyItem(at:source,to:file)
            let (copied,size)=try AgentZIP.hashFile(file,limit:expectedSize)
            try agentRequire(copied==digest && size==expectedSize,"分享文件复制校验失败")
            return file
        }catch {
            try? fm.removeItem(at:dir)
            throw error
        }
    }
    nonisolated func objectURL(_ digest:String) -> URL? {
        guard agentSHA(digest) else {return nil}
        return root.appending(path:"objects").appending(path:digest)
    }
}
private extension AgentReady {
    var kindOrder:Int {from_cursor==nil ? 0:1}
}
