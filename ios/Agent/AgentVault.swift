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
}
struct AgentPrepared:Identifiable {
    let id=UUID()
    let directory:URL
    let manifest:AgentManifest
    let manifestText:String,recordsText:String,packageSHA:String,transport:String,baseline:String
    let summary:AgentImportSummary
}

struct AgentRecord<T:Decodable>:Decodable {let cursor:Int,row:T}
struct AgentReceipt:Decodable {let sha256:String?,json_sha256:String?,cursor:Int,scope:String}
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
struct AgentDeviceArchive:Decodable {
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
    var id:String {relative}
}
struct AgentFolderListing {let items:[AgentFolderItem];let pending:Int}

actor AgentVault {
    static let shared=AgentVault(root:URL.applicationSupportDirectory.appending(path:"PlayLogAgent-v1",directoryHint:.isDirectory))
    static let indexLimit=64*1024*1024
    let root:URL
    private var indexURL:URL {root.appending(path:"index.json")}
    private var objects:URL {root.appending(path:"objects",directoryHint:.isDirectory)}
    private let fm=FileManager.default
    init(root:URL) {self.root=root}

    private func rawIndex() throws -> Data {
        do {
            let v=try indexURL.resourceValues(forKeys:[.fileSizeKey,.isRegularFileKey,.isSymbolicLinkKey])
            guard let size=v.fileSize,size>0,size<=Self.indexLimit,v.isRegularFile==true,v.isSymbolicLink != true else {throw AgentImportError.invalid("本机 Agent 索引无效")}
            let data=try Data(contentsOf:indexURL)
            guard data.count==size,data.count<=Self.indexLimit else {throw AgentImportError.tooLarge}
            return data
        } catch let e as NSError where e.domain==NSCocoaErrorDomain && (e.code==NSFileReadNoSuchFileError || e.code==NSFileNoSuchFileError) {return Data()}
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
                let source=try FileHandle(forReadingFrom:coordinated);defer{try? source.close()}
                try agentRequire(fm.createFile(atPath:dest.path,contents:nil,attributes:[.protectionKey:FileProtectionType.complete]),"不能创建暂存包")
                let output=try FileHandle(forWritingTo:dest);defer{try? output.close()}
                var count=0
                while let bytes=try source.read(upToCount:AgentZIP.chunk),!bytes.isEmpty {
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
        return AgentFolderListing(items:items.sorted {
            if $0.ready.device_id != $1.ready.device_id {return $0.ready.device_id<$1.ready.device_id}
            if $0.ready.scope_sha256 != $1.ready.scope_sha256 {return $0.ready.scope_sha256<$1.ready.scope_sha256}
            if $0.ready.through_cursor != $1.ready.through_cursor {return $0.ready.through_cursor<$1.ready.through_cursor}
            return $0.ready.kindOrder<$1.ready.kindOrder
        },pending:pending)
    }
    func prepareFolder(_ bookmark:Data,item:AgentFolderItem) throws -> AgentPrepared {
        let root=try rootURL(bookmark);defer{root.stopAccessingSecurityScopedResource()}
        let (zip,r)=try readyIn(root,relative:item.relative)
        try agentRequire(r.sha256==item.ready.sha256 && r.package_id==item.ready.package_id,"完成标记已更新，请重新扫描")
        return try prepare(zip,marker:r)
    }
    func exportObject(_ digest:String,ext:String) throws -> URL {
        try agentRequire(agentSHA(digest) && ext.utf8.count<=16 && ext.utf8.allSatisfy{(48...57).contains($0)||(65...90).contains($0)||(97...122).contains($0)},"无效文件 ID")
        let source=objects.appending(path:digest), (actual,_)=try AgentZIP.hashFile(source,limit:1024*1024*1024)
        try agentRequire(actual==digest,"本机资源损坏")
        let dir=fm.temporaryDirectory.appending(path:"PlayLog-Agent-Share-"+UUID().uuidString,directoryHint:.isDirectory)
        try fm.createDirectory(at:dir,withIntermediateDirectories:false,attributes:[.protectionKey:FileProtectionType.complete])
        let file=dir.appending(path:String(digest.prefix(20))+(ext.isEmpty ? "" : "."+ext))
        try fm.copyItem(at:source,to:file)
        return file
    }
    nonisolated func objectURL(_ digest:String) -> URL? {
        guard agentSHA(digest) else {return nil}
        return root.appending(path:"objects").appending(path:digest)
    }
}
private extension AgentReady {var kindOrder:Int {from_cursor==nil ? 0:1}}
