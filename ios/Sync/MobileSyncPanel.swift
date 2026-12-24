import SwiftUI
import UniformTypeIdentifiers

struct MobileSyncPanel:View {
    @ObservedObject var sync:FolderSync
    @EnvironmentObject private var personal:PlayerJournalModel
    @State private var folder=false
    @State private var importing=false
    @State private var exporting=false
    @State private var confirmFolder=false
    @State private var confirmStop=false
    @State private var directoryGeneration:UUID?
    @State private var stopGeneration:UUID?
    @State private var revokeGeneration:UUID?
    @State private var exportName=""
    @State private var peerToRevoke:UUID?
    @State private var importTicket=UUID()
    @State private var document=TransferFile()
    @State private var pending:MobileTransfer?
    @State private var review:FolderSync.Review?
    @State private var fromFolder=false
    @State private var details=""
    @State private var notice=""
    @State private var restoringReception=false
    @State private var discardReception=false
    @State private var recoveryPreview:PendingReception?

    private func preview(_ packet:MobileTransfer,fromFolder:Bool,recovery:Bool=false) {
        do {
            let (merge,receipt)=try sync.plan(packet,personal:personal,useBaseline:fromFolder)
            review=receipt
            details=merge.summary
            if !merge.conflicts.isEmpty {details+="\n"+merge.conflicts.prefix(5).joined(separator:"\n")}
            self.fromFolder=fromFolder;restoringReception=recovery;pending=packet
        } catch {notice=error.localizedDescription}
    }
    private func accept(_ packet:MobileTransfer,pair:Bool) {
        defer {review=nil}
        do {
            guard let review else {throw TransferFailure.stalePreview}
            notice=try sync.receive(packet,personal:personal,pair:pair,review:review)
        }
        catch {notice="合并未完成，请重试。"+error.localizedDescription}
    }
    private func revoke(_ id:UUID) {
        revokeGeneration=sync.generation
        peerToRevoke=id
    }
    private func peerRow(_ packet:MobileTransfer)->some View {
        let paired=sync.paired(packet.device)
        return VStack(alignment:.leading,spacing:PlayLogUI.small) {
            Label("设备 "+packet.label,systemImage:paired ? "checkmark.circle":"iphone")
                .font(.headline).accessibilityValue(paired ? "已配对":"待确认")
            Text(packet.summary).font(.subheadline).foregroundStyle(.secondary)
            if let report=sync.reports[packet.device] {
                Text(report).font(.callout).fixedSize(horizontal:false,vertical:true)
            }
            if paired {
                Button("预览并补回缺项") {preview(packet,fromFolder:false)}
                    .disabled(sync.working)
                Button("停止接收这台设备",role:.destructive) {revoke(packet.device)}
            } else {
                Button("查看合并预览") {preview(packet,fromFolder:true)}
                    .disabled(sync.working)
            }
        }.buttonStyle(.borderless).padding(.vertical,PlayLogUI.tiny)
    }
    var body:some View {
        Form {
            Section {
                LabeledContent("本机标识",value:String(MobileTransfer.deviceID.uuidString.prefix(8)))
                if sync.enabled {
                    Label("已授权文件夹",systemImage:"folder.badge.checkmark")
                    if let last=sync.last {LabeledContent("最近检查",value:last.formatted())}
                    if sync.working {
                        ProgressView(sync.progress).accessibilityIdentifier("folder.progress")
                        Button("停止本轮同步") {sync.cancelRun()}.accessibilityIdentifier("folder.cancel")
                    } else {
                        Button("立即同步") {Task {await sync.run(personal)}}
                            .disabled(sync.needsRecovery).accessibilityIdentifier("folder.refresh")
                    }
                    Button("停止文件夹同步",role:.destructive){stopGeneration=sync.generation;confirmStop=true}
                } else {
                    Button {confirmFolder=true} label:{Label("选择 iCloud 云盘或网盘文件夹",systemImage:"folder.badge.plus")}
                        .disabled(sync.working)
                }
                if !sync.status.isEmpty {Text(sync.status).font(.footnote)}
            } header:{Text("文件夹自动同步")} footer:{
                Text("每台设备独立写入快照。首次接收需确认，后续跳过未变化的文件。网盘上传状态请查看“文件”。")
            }
            if sync.needsRecovery {
                Section("上次接收未完成") {
                    Label("已保存原接收文件。完成核对前暂停自动发送。",systemImage:"exclamationmark.arrow.triangle.2.circlepath").font(.footnote)
                    if !sync.recoveryStatus.isEmpty {
                        Label(sync.recoveryStatus,systemImage:"checkmark.circle").font(.subheadline)
                    }
                    Button("重新核对并继续") {
                        do {
                            guard let item=try sync.recovery() else {return}
                            preview(item.packet,fromFolder:sync.canResumePair(item),recovery:true)
                        }catch {notice=error.localizedDescription}
                    }
                    Button("另存原接收文件") {
                        do {
                            guard let item=try sync.recovery() else {return}
                            document=try TransferFile(item.packet.encode())
                            exportName="PlayLog-恢复副本-"+item.packet.label
                            exporting=true
                        }catch {notice=error.localizedDescription}
                    }
                    if sync.enabled {
                        Button("撤销本次恢复的自动接收授权",role:.destructive) {
                            do {
                                guard let item=try sync.recovery(),sync.canResumePair(item) else {
                                    notice="此接收任务没有有效的自动接收授权。"
                                    return
                                }
                                revoke(item.packet.device)
                            }catch {notice=error.localizedDescription}
                        }
                    }
                    Button("保留本机现状，结束恢复",role:.destructive) {
                        do {
                            guard let item=try sync.recovery() else {throw TransferFailure.stalePreview}
                            recoveryPreview=item;discardReception=true
                        } catch {notice=error.localizedDescription}
                    }
                }.disabled(sync.working)
            }
            if !sync.peers.isEmpty && !sync.needsRecovery {
                Section("同目录中的设备") {
                    ForEach(sync.peers) {packet in peerRow(packet)}
                }
            }
            Section {
                Button("导出跨设备文件") {
                    do {
                        document=try TransferFile(MobileTransfer.current().encode())
                        exportName="PlayLog-"+MobileTransfer.deviceID.uuidString
                        exporting=true
                    }
                    catch {notice=error.localizedDescription}
                }
                Button("从文件恢复或接收 Android 数据"){importing=true}.disabled(sync.needsRecovery || sync.working)
                if !notice.isEmpty {Text(notice).font(.footnote)}
            } header:{Text("单次传输")} footer:{
                Text("包含头像、账号预览、游戏库、场次、个人档案及智能列表。周目和 PC 兼容场次回执使用独立备份；PC 游戏档案、媒体与存档不包含在此文件。JSON 未加密，不传输登录凭据。恢复后需重新登录。")
            }
            if !sync.conflicts.isEmpty {
                Section("同步提示记录 · 保留本机内容") {
                    ForEach(Array(sync.conflicts.prefix(50).enumerated()),id:\.offset){_,item in Text(item)}
                    Button("已查看，清除提示"){sync.clearHistory()}
                }
            }
        }.navigationTitle("跨设备同步").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
        .alert("停止文件夹同步？",isPresented:$confirmStop) {
            Button("停止并解除配对",role:.destructive){
                guard stopGeneration==sync.generation else {notice="目录已变化，请重新核对。";return}
                sync.stop()
            }
            Button("取消",role:.cancel){}
        } message:{Text("撤销此目录的后续接收与写入。已开始的原子写入可能完成，本机游戏和目录文件保留。")}
        .alert("停止自动接收？",isPresented:Binding(get:{peerToRevoke != nil},set:{if !$0 {peerToRevoke=nil}}),
               presenting:peerToRevoke) {id in
            Button("停止接收",role:.destructive){
                guard revokeGeneration==sync.generation else {notice="配对已变化，请重新核对。";return}
                sync.unpair(id)
            }
            Button("取消",role:.cancel){}
        } message:{id in Text("撤销设备 "+String(id.uuidString.prefix(8))+" 的配对。已合并内容保留，中断的接收如需继续，请手动核对。")}
        .alert("允许自动写入所选目录？",isPresented:$confirmFolder) {
            Button("选择专用文件夹"){directoryGeneration=sync.generation;folder=true}
            Button("取消",role:.cancel){}
        } message:{Text("该目录的访问者可读取昵称、头像、游戏和笔记。不要使用公开或多人共享的文件夹。")}
        .alert("接收设备 "+(pending?.label ?? "")+" 的数据？",isPresented:Binding(get:{pending != nil},set:{if !$0{pending=nil}}),presenting:pending) { packet in
            if fromFolder {Button("合并并自动接收后续更新"){accept(packet,pair:true)}}
            if !(restoringReception && fromFolder) {Button("仅合并一次"){accept(packet,pair:false)}}
            Button("取消",role:.cancel){}
        } message:{_ in Text(details+"\n冲突保留本机记录，不传播删除。")}
        .alert("结束恢复？",isPresented:$discardReception,presenting:recoveryPreview) { item in
            Button("结束恢复",role:.destructive) {
                defer {recoveryPreview=nil}
                do {try sync.finishRecovery(item)} catch {notice=error.localizedDescription}
            }
            Button("取消",role:.cancel){recoveryPreview=nil}
        } message:{ item in Text("设备 "+item.packet.label+" · "+item.packet.summary+"\n保留已写入的内容，并删除应用内暂存的接收文件。建议先另存原文件。")}
        .task {
            do {_=try sync.recovery()} catch {notice="恢复记录无法读取。"+error.localizedDescription}
        }
        .fileImporter(isPresented:$folder,allowedContentTypes:[.folder]) { result in
            guard directoryGeneration==sync.generation,!sync.enabled else {notice="目录已变化，请重新核对。";return}
            do {try sync.choose(result.get());Task {await sync.run(personal)}} catch {notice=error.localizedDescription}
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            do {
                let url=try result.get()
                let ticket=UUID()
                importTicket=ticket
                Task {
                    do {
                        let packet=try await Task.detached {
                            let scope=url.startAccessingSecurityScopedResource()
                            defer {if scope {url.stopAccessingSecurityScopedResource()}}
                            return try MobileTransfer.decode(TransferFolder.read(url))
                        }.value
                        guard ticket==importTicket,!Task.isCancelled else {return}
                        preview(packet,fromFolder:false)
                    } catch {if ticket==importTicket {notice=error.localizedDescription}}
                }
            } catch {notice=error.localizedDescription}
        }
        .onDisappear {importTicket=UUID()}
        .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:exportName) {result in
            defer {document=TransferFile()}
            switch result {
            case .success: notice="已导出跨设备文件。"
            case .failure(let error): notice=error.localizedDescription
            }
        }
    }
}

struct ServerTransfers:View {
    let base:URL
    let key:String
    @Environment(\.playlogArchive) private var archive
    @Environment(\.playlogProof) private var proof
    struct Entry:Decodable,Identifiable {let id:String;let revision:Int;let saved:Int}
    @State private var entries:[Entry]=[]
    @State private var loaded=false
    @State private var busy=false
    @State private var confirm=false
    @State private var message=""
    @State private var file=TransferFile()
    @State private var exporting=false
    @State private var name="PlayLog"

    private func request(_ id:String?=nil,body:Data?=nil) async throws -> Data {
        guard base.scheme=="https" else {throw TransferFailure.permission}
        var url=base.appending(path:"mobile/snapshots")
        if let id {guard UUID(uuidString:id) != nil else {throw TransferFailure.invalid};url=url.appending(path:id)}
        var req=URLRequest(url:url,timeoutInterval:40)
        try Archive.protectVerified(&req,archive,proof)
        req.setValue("Bearer "+key,forHTTPHeaderField:"Authorization")
        if let body {
            req.httpMethod="POST";req.httpBody=body
            let revision=entries.first{$0.id==id}?.revision ?? 0
            req.setValue(String(revision),forHTTPHeaderField:"X-PlayLog-Revision")
            req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        }
        let (data,reply)=try await URLSession.shared.data(for:req)
        switch (reply as? HTTPURLResponse)?.statusCode {
        case 200:return data
        case 409,412:throw TransferFailure.conflict
        default:throw TransferFailure.offline
        }
    }
    private func run(_ action:String,id:String?=nil) async {
        guard !busy else {return}
        busy=true;defer {busy=false}
        do {
            if action=="save" {
                let packet=try MobileTransfer.current()
                _=try await request(packet.device.uuidString,body:packet.encode())
                message="本机快照已保存到服务器。"
            } else if let id {
                let data=try await request(id)
                guard try MobileTransfer.decode(data).device.uuidString==id else {throw TransferFailure.invalid}
                file=TransferFile(data);name="PlayLog-"+id;exporting=true;return
            }
            let data=try await request()
            entries=try JSONDecoder().decode([Entry].self,from:data);loaded=true
        } catch {loaded=false;message="请核对服务版本、档案与所有者权限。"+error.localizedDescription}
    }
    var body:some View {
        Form {
            Section {
                Button("刷新设备列表"){Task {await run("list")}}
                Button("上传本机快照"){confirm=true}.disabled(!loaded)
                if busy {ProgressView()}
                if !message.isEmpty {Text(message)}
            } footer:{Text("仅档案所有者可用。上传的是本机档案，与服务器当前事件记录分开。下载后请切回本机，在跨设备同步中预览并导入。")}
            Section("下载到文件") {
                ForEach(entries) { entry in
                    Button {Task {await run("download",id:entry.id)}} label:{
                        VStack(alignment:.leading){
                            Text(String(entry.id.prefix(8))+" · 第 \(entry.revision) 版")
                            Text(Date(timeIntervalSince1970:Double(entry.saved)).formatted()).font(.caption)
                        }
                    }
                }
            }
        }.disabled(busy).navigationTitle("服务器快照").toolbar(.hidden,for:.tabBar).task {await run("list")}
        .alert("更新此设备的服务器快照？",isPresented:$confirm){
            Button("上传"){Task {await run("save")}}
            Button("取消",role:.cancel){}
        } message:{Text("包含本机账号资料、游戏、场次与笔记。服务器会保存此设备的最新版本，不含网页登录数据。")}
        .fileExporter(isPresented:$exporting,document:file,contentType:.json,defaultFilename:name){_ in}
    }
}
