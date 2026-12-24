import SwiftUI
import UniformTypeIdentifiers

/// The host supplies purpose-specific protection. The standalone target keeps
/// the legacy JSON path and contains no alternate implementation of encryption.
struct GameRelayProtection: Sendable {
    let seal: @Sendable (Data,String) throws -> Data
    let open: @Sendable (Data,String) throws -> Data
    let recognizes: @Sendable (Data) -> Bool
    let validPassword: @Sendable (String) -> Bool

    static let limit=MobileTransfer.limit+80
    func password(_ raw:String,repeatValue:String?=nil) throws -> String {
        let value=raw.precomposedStringWithCanonicalMapping
        guard value.utf8.count<=1024,value.count>=12,!value.contains("\u{0}"),
              !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
              validPassword(value) else {throw TransferFailure.invalid}
        if let repeatValue {
            guard value.utf8.elementsEqual(repeatValue.precomposedStringWithCanonicalMapping.utf8)
            else {throw TransferFailure.conflict}
        }
        return value
    }
    func protect(_ data:Data,with password:String) throws -> Data {
        try Task.checkCancellation()
        guard !data.isEmpty,data.count<=MobileTransfer.limit else {throw TransferFailure.large}
        let result=try seal(data,self.password(password))
        try Task.checkCancellation()
        guard !result.isEmpty,result.count<=data.count+80,result != data,recognizes(result) else {throw TransferFailure.invalid}
        return result
    }
    func unlock(_ data:Data,with password:String) throws -> GameRelay {
        try Task.checkCancellation()
        guard !data.isEmpty,data.count<=Self.limit,recognizes(data) else {throw TransferFailure.invalid}
        let raw=try open(data,self.password(password))
        try Task.checkCancellation()
        return try GameRelay.decode(raw)
    }
}

private struct GameRelayProtectionKey:EnvironmentKey {
    static let defaultValue:GameRelayProtection?=nil
}
extension EnvironmentValues {
    var gameRelayProtection:GameRelayProtection? {
        get {self[GameRelayProtectionKey.self]}
        set {self[GameRelayProtectionKey.self]=newValue}
    }
}

private struct GameRelayDocument:FileDocument {
    static var readableContentTypes:[UTType] {[.json,.data]}
    let data:Data
    let encrypted:Bool
    init(_ data:Data=Data(),encrypted:Bool=false) {self.data=data;self.encrypted=encrypted}
    init(configuration:ReadConfiguration) throws {
        guard let data=configuration.file.regularFileContents,data.count<=GameRelayProtection.limit else {
            throw TransferFailure.large
        }
        self.init(data,encrypted:configuration.contentType != .json)
    }
    func fileWrapper(configuration:WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents:data)
    }
}

private struct GameRelayExportControl:View {
    let packet:GameRelay
    let complete:(Data?)->Void
    @Environment(\.gameRelayProtection) private var protection
    @Environment(\.scenePhase) private var phase
    @State private var encrypted=true
    @State private var password=""
    @State private var repeated=""
    @State private var warning=false
    @State private var failure=""
    @State private var id:UUID?
    @State private var worker:Task<Data,Error>?

    private func clear() {
        worker?.cancel();worker=nil;id=nil
        password="";repeated="";warning=false
    }
    private func start(_ service:GameRelayProtection) {
        guard phase == .active,id==nil else {return}
        let secret:String
        do {secret=try service.password(password,repeatValue:repeated)}
        catch TransferFailure.conflict {failure="两次输入的密码不同。";repeated="";return}
        catch {failure="密码至少 12 个字符，最多 1024 个 UTF-8 字节，不可全为空白或包含空字符。";return}
        clear();failure=""
        let ticket=UUID(),item=packet
        id=ticket
        let job=Task.detached(priority:.userInitiated) {
            try service.protect(item.encode(),with:secret)
        }
        worker=job
        Task { @MainActor in
            let result=await job.result
            guard ticket==id else {return}
            worker=nil;id=nil
            guard phase == .active,!Task.isCancelled,!job.isCancelled else {return}
            switch result {
            case .success(let data):complete(data)
            case .failure:failure="加密未完成，请重新输入密码。交换轮次未推进。"
            }
        }
    }

    var body:some View {
        Section {
            if let protection {
                Toggle("加密交换文件",isOn:$encrypted)
                    .disabled(id != nil).accessibilityIdentifier("games.relay.encrypted")
                if encrypted {
                    if id==nil {
                        SecureField("密码，至少 12 个字符",text:$password)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("games.relay.password")
                        SecureField("再次输入密码",text:$repeated)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("games.relay.repeat")
                        Button("加密并选择保存位置") {start(protection)}
                            .disabled(password.isEmpty || repeated.isEmpty)
                            .accessibilityIdentifier("games.relay.confirm")
                    } else {
                        ProgressView("正在加密")
                        Button("取消加密",role:.cancel){clear()}
                    }
                } else {
                    Button("导出未加密的 JSON") {warning=true}
                        .accessibilityIdentifier("games.relay.confirm")
                }
            } else {
                Button("选择保存位置") {complete(nil)}.accessibilityIdentifier("games.relay.confirm")
            }
            if !failure.isEmpty {Text(failure).font(.callout)}
        } footer:{
            if protection != nil && encrypted {
                Text("只加密本次导出的文件。密码不会随文件保存，请通过其他方式告知对方。")
            } else {
                Text("JSON 未加密，可能包含头像、账号资料和笔记。请只交给可信设备。")
            }
        }
        .alert("确认导出未加密文件？",isPresented:$warning) {
            Button("仍然导出明文",role:.destructive) {
                if phase == .active && !encrypted {complete(nil)}
            }
            Button("取消",role:.cancel){}
        } message:{Text("能取得这份文件的人可以读取其中的账号资料、游戏和笔记。")}
        .onChange(of:encrypted) {_,_ in clear();failure=""}
        .onChange(of:phase) {_,value in if value != .active {clear()}}
        .onDisappear {clear()}
    }
}

private struct GameRelayUnlock:View {
    let service:GameRelayProtection
    let data:Data
    let finish:(GameRelay?)->Void
    @Environment(\.scenePhase) private var phase
    @State private var password=""
    @State private var failure=false
    @State private var id:UUID?
    @State private var worker:Task<GameRelay,Error>?
    private func clear() {
        password="";worker?.cancel();worker=nil;id=nil
    }
    private func start() {
        guard phase == .active,id==nil else {return}
        let secret:String
        do {secret=try service.password(password)}
        catch {failure=true;password="";return}
        clear();failure=false
        let ticket=UUID(),service=self.service,bytes=data
        id=ticket
        let job=Task.detached(priority:.userInitiated) {
            try service.unlock(bytes,with:secret)
        }
        worker=job
        Task { @MainActor in
            let result=await job.result
            guard id==ticket else {return}
            worker=nil;id=nil
            guard phase == .active,!Task.isCancelled,!job.isCancelled else {return}
            switch result {
            case .success(let packet):finish(packet)
            case .failure:failure=true
            }
        }
    }
    var body:some View {
        Section("加密交换文件") {
            if id==nil {
                SecureField("输入文件密码",text:$password)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .accessibilityIdentifier("games.relay.unlock.password")
                Button("解锁并核对"){start()}.disabled(password.isEmpty)
                    .accessibilityIdentifier("games.relay.unlock")
            } else {ProgressView("正在解锁")}
            if failure {Text("密码不正确或文件无法核对。请重试或向对方索取原包。").font(.callout)}
            Button("取消",role:.cancel) {clear();finish(nil)}
        }
        .onChange(of:phase) {_,value in if value != .active {clear()}}
        .onDisappear {clear()}
    }
}

/// A view owns one cancellable file read. Dropping the completion releases
/// preview state even while a file provider is still finishing its request.
@MainActor final class GameFileReader<Value:Sendable>:ObservableObject {
    @Published private(set) var active=false
    private var ticket:UUID?
    private var job:Task<Value,Error>?
    private var completion:((Result<Value,Error>)->Void)?

    func cancel() {
        ticket=nil;completion=nil
        job?.cancel();job=nil
        active=false
    }
    func start(_ work:@escaping @Sendable () throws -> Value,
               complete:@escaping (Result<Value,Error>)->Void) {
        cancel()
        let id=UUID()
        ticket=id;completion=complete;active=true
        let worker=Task.detached(priority:.userInitiated) {
            try Task.checkCancellation()
            let value=try work()
            try Task.checkCancellation()
            return value
        }
        job=worker
        Task { @MainActor [weak self] in
            let result=await worker.result
            guard let self,self.ticket==id else {return}
            let callback=self.completion
            self.ticket=nil;self.job=nil;self.completion=nil;self.active=false
            guard !Task.isCancelled,!worker.isCancelled else {return}
            callback?(result)
        }
    }
    nonisolated static func bytes(_ url:URL,limit:Int) throws -> Data {
        try Task.checkCancellation()
        let scoped=url.startAccessingSecurityScopedResource()
        defer {if scoped {url.stopAccessingSecurityScopedResource()}}
        let data=try TransferFolder.read(url,limit:limit)
        try Task.checkCancellation()
        return data
    }
}

private enum GameRelayInput:Sendable {
    case locked(Data),plain(GameRelay),unrecognized
}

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
    @Environment(\.scenePhase) private var phase
    @StateObject private var fileReader=GameFileReader<MobileTransfer>()
    @State private var document=GameRelayDocument()
    @State private var pending:MobileTransfer?
    @State private var review:FolderSync.Review?
    @State private var fromFolder=false
    @State private var details=""
    @State private var notice=""
    @State private var restoringReception=false
    @State private var discardReception=false
    @State private var recoveryPreview:PendingReception?
    @State private var recoveryCopy:PendingReception?
    @State private var stagedCopy:PendingReception?

    private func readSnapshot(_ url:URL) {
        guard phase == .active,!sync.needsRecovery,!sync.working else {notice="请回到前台并完成当前同步后再选择文件。";return}
        notice=""
        let generation=sync.generation
        fileReader.start({
            try MobileTransfer.decode(GameFileReader<MobileTransfer>.bytes(url,limit:MobileTransfer.limit))
        }) {result in
            guard phase == .active,generation==sync.generation,!sync.needsRecovery,!sync.working else {
                notice="同步状态已变化，请重新选择文件。";return
            }
            do {preview(try result.get(),fromFolder:false)}
            catch is DecodingError {notice="无法读取快照，请核对文件格式。双向交换文件请从“双向增量交换”打开。"}
            catch {notice=error.localizedDescription}
        }
    }
    private func stageCopy(_ item:PendingReception,packet:GameRelay,protected:Data?) {
        defer {recoveryCopy=nil}
        do {
            guard recoveryCopy?.transaction==item.transaction,!sync.working,
                  let current=try sync.recovery(),try current.matches(item) else {throw TransferFailure.stalePreview}
            document=try GameRelayDocument(protected ?? packet.encode(),encrypted:protected != nil)
            exportName=packet.name+"-恢复副本"+(protected==nil ? "":".gamerelay")
            stagedCopy=current
        } catch {notice=error.localizedDescription}
    }
    private func presentCopy() {
        guard let stagedCopy else {return}
        self.stagedCopy=nil
        do {
            guard !sync.working,let current=try sync.recovery(),try current.matches(stagedCopy) else {
                throw TransferFailure.stalePreview
            }
            exporting=true
        } catch {document=GameRelayDocument();notice=error.localizedDescription}
    }

    private func preview(_ packet:MobileTransfer,fromFolder:Bool,recovery:Bool=false,relay:GameRelayHeader?=nil) {
        do {
            let (merge,receipt)=try sync.plan(packet,personal:personal,useBaseline:fromFolder,relay:relay)
            review=receipt
            details=merge.summary
            if let relay {
                details="手动交换 · 第 "+String(relay.turn)+" 轮"+(receipt.keepExisting ? " · 仅新增":"")+"\n"+details
            }
            if let uncertain=receipt.uncertain {details=uncertain.caution+"\n"+details}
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
    @ViewBuilder private var folderSection:some View {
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
    }

    @ViewBuilder private var recoverySection:some View {
        if sync.needsRecovery {
            Section("上次接收未完成") {
                Label("已保存原接收文件。完成核对前暂停自动发送。",systemImage:"exclamationmark.arrow.triangle.2.circlepath").font(.footnote)
                if !sync.recoveryStatus.isEmpty {
                    Label(sync.recoveryStatus,systemImage:"info.circle").font(.subheadline)
                }
                Button("重新核对并继续") {
                    do {
                        guard let item=try sync.recovery() else {return}
                        preview(item.packet,fromFolder:sync.canResumePair(item),recovery:true,relay:item.relay)
                    }catch {notice=error.localizedDescription}
                }
                Button("另存原接收文件") {
                    do {
                        guard let item=try sync.recovery() else {return}
                        if item.relay != nil {
                            recoveryCopy=item
                            return
                        } else {
                            document=try GameRelayDocument(item.packet.encode())
                            exportName="PlayLog-恢复副本-"+item.packet.label
                        }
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
    }

    @ViewBuilder private var transferSections:some View {
        if !sync.peers.isEmpty && !sync.needsRecovery {
            Section("同目录中的设备") {
                ForEach(sync.peers) {packet in peerRow(packet)}
            }
        }
        Section {
            NavigationLink {
                GameRelayPanel(sync:sync)
            } label:{
                Label("双向增量交换",systemImage:"arrow.left.arrow.right")
            }.accessibilityIdentifier("games.relay")
        } footer:{Text("两台设备轮流导出和接收文件。每轮由你确认，无需共享目录。")}
        Section {
            Button("导出跨设备文件") {
                do {
                    guard try sync.recovery()==nil else {throw TransferFailure.unfinished}
                    document=try GameRelayDocument(MobileTransfer.current().encode())
                    exportName="PlayLog-"+MobileTransfer.deviceID.uuidString
                    exporting=true
                }
                catch {notice=error.localizedDescription}
            }
            .disabled(fileReader.active || sync.needsRecovery || sync.working)
            if fileReader.active {
                HStack {
                    ProgressView("正在核对快照")
                    Spacer()
                    Button("停止") {fileReader.cancel();notice="已停止读取，未合并。"}
                        .accessibilityIdentifier("games.snapshot.stop")
                }
            } else {
                Button("从文件恢复或接收 Android 数据"){importing=true}.disabled(sync.needsRecovery || sync.working)
            }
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
    }

    private var syncForm:some View {
        Form {
            folderSection
            recoverySection
            transferSections
        }.navigationTitle("跨设备同步").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    }

    private var folderPrompts:some View {
        syncForm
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
    }

    private var receptionPrompts:some View {
        folderPrompts
        .alert("接收设备 "+(pending?.label ?? "")+" 的数据？",isPresented:Binding(get:{pending != nil},set:{if !$0{pending=nil}}),presenting:pending) { packet in
            if fromFolder {Button("合并并自动接收后续更新"){accept(packet,pair:true)}}
            if review?.relay != nil {Button("继续本轮交换"){accept(packet,pair:false)}}
            else if !(restoringReception && fromFolder) {Button("仅合并一次"){accept(packet,pair:false)}}
            Button("取消",role:.cancel){}
        } message:{_ in Text(details+"\n冲突保留本机记录，不传播删除。")}
        .alert("结束恢复？",isPresented:$discardReception,presenting:recoveryPreview) { item in
            Button("结束恢复",role:.destructive) {
                defer {recoveryPreview=nil}
                do {try sync.finishRecovery(item)} catch {notice=error.localizedDescription}
            }
            Button("取消",role:.cancel){recoveryPreview=nil}
        } message:{ item in Text("设备 "+item.packet.label+" · "+item.packet.summary+(item.relay==nil ? "":"\n此操作会同时结束本次双向交换。")+"\n保留已写入的内容，并删除应用内暂存的接收文件。建议先另存原文件。")}
    }

    private var recoveryForm:some View {
        receptionPrompts
        .task {
            do {_=try sync.recovery()} catch {notice="恢复记录无法读取。"+error.localizedDescription}
        }
        .sheet(isPresented:Binding(get:{recoveryCopy != nil},set:{if !$0 {recoveryCopy=nil}}),onDismiss:presentCopy) {
            if let item=recoveryCopy,let header=item.relay {
                let packet=GameRelay(header:header,changes:item.packet)
                NavigationStack {
                    Form {
                        Text(packet.changes.summary)
                        GameRelayExportControl(packet:packet) {data in
                            stageCopy(item,packet:packet,protected:data)
                        }
                    }
                    .navigationTitle("另存恢复副本").navigationBarTitleDisplayMode(.inline)
                    .toolbar {ToolbarItem(placement:.cancellationAction){Button("取消"){recoveryCopy=nil}}}
                }
            }
        }
    }

    var body:some View {
        recoveryForm
        .fileImporter(isPresented:$folder,allowedContentTypes:[.folder]) { result in
            guard directoryGeneration==sync.generation,!sync.enabled else {notice="目录已变化，请重新核对。";return}
            do {try sync.choose(result.get());Task {await sync.run(personal)}} catch {notice=error.localizedDescription}
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
            do {readSnapshot(try result.get())}
            catch let error as CocoaError where error.code == .userCancelled {notice="已取消选择。"}
            catch {notice=error.localizedDescription}
        }
        .onDisappear {fileReader.cancel()}
        .onChange(of:phase) {_,value in
            guard value != .active else {return}
            fileReader.cancel()
            pending=nil;review=nil;details="";stagedCopy=nil;recoveryCopy=nil
            recoveryPreview=nil;discardReception=false
            if !exporting {document=GameRelayDocument()}
        }
        .fileExporter(isPresented:$exporting,document:document,contentType:document.encrypted ? .data:.json,defaultFilename:exportName) {result in
            defer {document=GameRelayDocument()}
            switch result {
            case .success: notice="已导出跨设备文件。"
            case .failure(let error): notice=error.localizedDescription
            }
        }
    }
}

private struct GameRelayPanel:View {
    struct Preview:Identifiable {
        let id=UUID()
        let packet:GameRelay
        let outgoing:FolderSync.RelayDraft?
        let incoming:Decision?
        let additions:Decision?
    }
    struct Decision {
        let review:FolderSync.Review
        let summary:String
        let conflicts:[String]
        init(_ plan:(TransferMerge,FolderSync.Review)) {
            review=plan.1;summary=plan.0.summary
            conflicts=Array(plan.0.conflicts.prefix(20))
        }
    }

    @ObservedObject var sync:FolderSync
    @EnvironmentObject private var personal:PlayerJournalModel
    @Environment(\.gameRelayProtection) private var protection
    @Environment(\.scenePhase) private var phase
    @State private var locked:Data?
    @State private var readGeneration:UUID?
    @State private var status:FolderSync.RelayStatus?
    @State private var closing:FolderSync.RelayStatus?
    @State private var inspection:Preview?
    @State private var pendingExport:FolderSync.RelayStatus?
    @State private var activeExport:FolderSync.RelayStatus?
    @StateObject private var fileReader=GameFileReader<GameRelayInput>()
    @State private var importing=false
    @State private var exporting=false
    @State private var document=GameRelayDocument()
    @State private var name=""
    @State private var message=""
    @State private var blocked=false
    @State private var canReviewRelay=false

    private func refresh() {
        canReviewRelay=sync.needsRecovery && (try? sync.recovery()?.relay) != nil
        do {status=try sync.relayStatus();blocked=false}
        catch {blocked=true;message="暂存的交换记录无法核对。已停止写入，请保留原件。"}
        if let ticket=activeExport,blocked || ticket != status {
            exporting=false;activeExport=nil;document=GameRelayDocument()
            message="交换已变化，已停止后续导出。系统已保存的文件可能仍在。"
        }
    }
    private func explain(_ error:Error) {
        if error is DecodingError {
            message="请核对交换文件是否完整。普通快照可以返回跨设备同步，从单次传输入口接收。"
            return
        }
        if let reason=error as? TransferFailure {
            switch reason {
            case .changedPeer,.permission:
                message="设备或轮次不匹配。请核对交换编号，并向对方索取紧接上轮的回包。"
                return
            default:break
            }
        }
        message=error.localizedDescription
    }
    private func previewRecovery() {
        guard phase == .active else {return}
        do {
            let (packet,merge,review)=try sync.relayRecoveryPlan(personal)
            inspection=Preview(packet:packet,outgoing:nil,incoming:Decision((merge,review)),additions:nil)
        } catch {refresh();explain(error)}
    }
    private func previewExport() {
        do {
            let draft=try sync.relayDraft(personal)
            inspection=Preview(packet:draft.packet,outgoing:draft,incoming:nil,additions:nil)
        } catch {explain(error)}
    }
    private func review(_ packet:GameRelay,generation:UUID) throws {
        guard generation==sync.generation,!sync.needsRecovery,!sync.working else {throw TransferFailure.stalePreview}
        let incoming=Decision(try sync.plan(packet.changes,personal:personal,useBaseline:false,relay:packet.header))
        let additions=Decision(try sync.plan(packet.changes,personal:personal,useBaseline:false,
                                              relay:packet.header,keepExisting:true))
        inspection=Preview(packet:packet,outgoing:nil,incoming:incoming,additions:additions)
    }
    private func stopReading() {
        fileReader.cancel();locked=nil;readGeneration=nil
    }
    private func open(_ url:URL) {
        guard phase == .active,!sync.working,!sync.needsRecovery else {
            message="请回到前台并完成当前同步后再选择文件。";return
        }
        let generation=sync.generation,service=protection
        message="";readGeneration=generation
        fileReader.start({
            let bytes=try GameFileReader<GameRelayInput>.bytes(url,limit:GameRelayProtection.limit)
            if service?.recognizes(bytes)==true {return .locked(bytes)}
            if url.pathExtension.lowercased()=="gamerelay" {return .unrecognized}
            return .plain(try GameRelay.decode(bytes))
        }) {result in
            defer {if locked==nil {readGeneration=nil}}
            guard phase == .active,readGeneration==generation,generation==sync.generation,
                  !sync.working,!sync.needsRecovery else {explain(TransferFailure.stalePreview);return}
            do {
                switch try result.get() {
                case .locked(let bytes):locked=bytes
                case .plain(let packet):try review(packet,generation:generation)
                case .unrecognized:
                    message=service==nil ? "请在支持加密交换的宿主中打开此文件。":"无法识别加密交换文件。"
                }
            } catch {explain(error)}
        }
    }
    private func unlock(_ packet:GameRelay?) {
        defer {locked=nil;readGeneration=nil}
        guard let packet,let readGeneration,locked != nil,phase == .active else {return}
        do {try review(packet,generation:readGeneration)}
        catch {explain(error)}
    }
    private func confirm(_ item:Preview,keepExisting:Bool,protected:Data?) {
        guard phase == .active,inspection?.id==item.id else {return}
        inspection=nil
        defer {refresh()}
        do {
            if let outgoing=item.outgoing {
                // The worker must finish before advancing. issueRelay now checks
                // the live session, local records and the exact reviewed bytes.
                let raw=try sync.issueRelay(outgoing,personal:personal)
                document=GameRelayDocument(protected ?? raw,encrypted:protected != nil)
                name=item.packet.name+(protected==nil ? "":".gamerelay")
                pendingExport=try sync.relayStatus()
            } else if let approval=keepExisting ? item.additions:item.incoming {
                let result=try sync.receive(item.packet.changes,personal:personal,pair:false,review:approval.review)
                message="本轮已接收。"+result
            }
        } catch {explain(error)}
    }
    var body:some View {
        Form {
            Section {
                LabeledContent("本机",value:String(MobileTransfer.deviceID.uuidString.prefix(8)))
                if let status {
                    LabeledContent("交换编号",value:String(status.id.uuidString.prefix(8)))
                    LabeledContent("对方设备",value:status.partner.map{String($0.uuidString.prefix(8))} ?? "等待首次回包")
                    let waiting=status.deliveryConfirmed ? "已确认投递，等待回包" :
                        (status.hasCloudReceipt ? "等待确认投递":"等待对方回复")
                    Label("第 \(status.turn) 轮 · "+(status.waiting ? waiting:"轮到本机回复"),
                          systemImage:status.waiting ? "hourglass":"arrow.up.doc")
                } else if !blocked {
                    Label("当前没有交换",systemImage:"iphone.gen3")
                }
            } header:{Text("双向增量交换")} footer:{
                if protection != nil,let status,status.turn>=2,status.partner != nil {
                    if status.legacyPairing {
                        Text("旧版交换未记录游戏和挑战清单。若档案有变动，请先核对并手动回包，再开启云同步。")
                            .accessibilityIdentifier("games.relay.legacy")
                    }
                    Text("完成一次手动往返后，可在应用切换器的“加密云同步”中管理授权。")
                        .accessibilityIdentifier("games.relay.cloud")
                }
            }
            if sync.needsRecovery {
                Section {
                    if canReviewRelay {
                        Label("上轮接收中断",systemImage:"exclamationmark.triangle")
                        if !sync.recoveryStatus.isEmpty {Text(sync.recoveryStatus).font(.subheadline)}
                        Button(action:previewRecovery) {
                            Label("核对待恢复的交换",systemImage:"doc.text.magnifyingglass")
                        }
                        .disabled(sync.working)
                        .accessibilityIdentifier("games.relay.resume")
                    } else {
                        Label("上轮接收中断，请返回跨设备同步核对恢复。",systemImage:"exclamationmark.triangle")
                    }
                }
            } else if fileReader.active {
                Section {
                    HStack {
                        ProgressView("正在核对交换文件")
                        Spacer()
                        Button("停止") {stopReading();message="已停止读取，交换轮次未变。"}
                            .accessibilityIdentifier("games.relay.stopReading")
                    }
                }
            } else if let locked,let protection {
                GameRelayUnlock(service:protection,data:locked,finish:unlock)
            } else if !blocked {
                Section {
                    Button(action:previewExport) {
                        Label(status==nil ? "预览首包":(status?.waiting==true ? "重新导出上一包":"预览本轮回包"),
                              systemImage:"square.and.arrow.up")
                    }.accessibilityIdentifier("games.relay.export")
                    if status==nil || status?.waiting==true {
                        Button {importing=true} label:{
                            Label(status==nil ? "接收对方的首包":"接收下一包",systemImage:"square.and.arrow.down")
                        }.accessibilityIdentifier("games.relay.import")
                    }
                } footer:{
                    if status?.hasCloudReceipt==true {
                        Text("手动推进轮次后，需要重新授权云同步。重新导出同一包不改变轮次。")
                    } else {
                        Text("首包包含本机档案。之后只传新增与变更，没有变化也可回包。不传播删除。")
                    }
                }.disabled(sync.working || fileReader.active)
                if let status {
                    Button("结束本次交换",role:.destructive) {closing=status}
                        .disabled(sync.working || fileReader.active).accessibilityIdentifier("games.relay.end")
                }
            }
            if !message.isEmpty {
                Section {Text(message).font(.callout).textSelection(.enabled)}
            }
        }
        .navigationTitle("双向交换").navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
        .task(id:sync.generation) {
            if let readGeneration,readGeneration != sync.generation {
                stopReading();message="交换状态已变化，请重新选择文件。"
            }
            refresh()
        }
        .onChange(of:sync.needsRecovery) {_,needed in
            if needed {stopReading()}
            refresh()
        }
        .onChange(of:phase) {_,value in
            guard value != .active else {return}
            stopReading();inspection=nil;pendingExport=nil;closing=nil
            if !exporting {document=GameRelayDocument()}
        }
        .onDisappear {stopReading()}
        .alert("结束本次交换？",isPresented:Binding(get:{closing != nil},set:{if !$0 {closing=nil}}),presenting:closing) {ticket in
            Button("结束交换",role:.destructive) {
                do {try sync.closeRelay(ticket);message="已结束交换，游戏记录已保留。"}
                catch {explain(error)}
                refresh()
            }
            Button("取消",role:.cancel){}
        } message:{_ in Text("清除暂存回包并停用此编号的后续交换。已导出、上传或被对方保存的文件无法撤回。")}
        .sheet(item:$inspection,onDismiss:{
            guard let expected=pendingExport else {return}
            pendingExport=nil
            guard (try? sync.relayStatus())==expected else {
                document=GameRelayDocument();message="交换状态已变化，请重新核对。";return
            }
            activeExport=expected;exporting=true
        }) {item in
            GameRelayInspector(item:item,folderEnabled:sync.enabled) {keep,data in
                confirm(item,keepExisting:keep,protected:data)
            }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json,.data]) {result in
            do {open(try result.get())}
            catch let error as CocoaError where error.code == .userCancelled {message="已取消选择。"}
            catch {explain(error)}
        }
        .fileExporter(isPresented:$exporting,document:document,contentType:document.encrypted ? .data:.json,defaultFilename:name) {result in
            defer {document=GameRelayDocument();activeExport=nil}
            guard let expected=activeExport,(try? sync.relayStatus())==expected else {
                message="交换状态已变化。请在“文件”中核对已保存的副本。";return
            }
            switch result {
            case .success:message="文件已导出，请自行交给另一台设备。"
            case .failure:message="未能完成导出。可以重新导出相同的文件。"
            }
        }
    }
}

private struct GameRelayInspector:View {
    let item:GameRelayPanel.Preview
    let folderEnabled:Bool
    let confirm:(Bool,Data?)->Void
    @Environment(\.dismiss) private var dismiss
    @State private var keepExisting=false
    private var decision:GameRelayPanel.Decision? {keepExisting ? item.additions:item.incoming}
    var body:some View {
        let changes=item.packet.changes
        NavigationStack {
            Form {
                Section {
                    LabeledContent("交换编号",value:String(item.packet.header.session.uuidString.prefix(8)))
                    LabeledContent("来源设备",value:changes.label)
                    if let target=item.packet.header.recipient {
                        LabeledContent("目标设备",value:String(target.uuidString.prefix(8)))
                    }
                    Text(changes.summary).foregroundStyle(.secondary)
                    if !changes.rows.isEmpty || !changes.accounts.isEmpty || changes.personal.hasData {
                        NavigationLink("查看文件内容") {GameRelayContents(changes:changes)}
                    }
                } header:{Text("第 \(item.packet.header.turn) 轮")}
                if let decision {
                    Section {
                        if decision.review.interrupted {
                            Label(decision.review.keepExisting ? "继续仅接收新增内容":"沿用上次确认的合并方式",systemImage:"lock")
                            if let uncertain=decision.review.uncertain {
                                Label(uncertain.caution,systemImage:"exclamationmark.triangle")
                                    .accessibilityIdentifier("games.relay.uncertain")
                            } else if let step=decision.review.through {Text(step.label).font(.subheadline)}
                        } else {
                            Toggle("只接收新增，保留本机已有内容",isOn:$keepExisting)
                                .accessibilityIdentifier("games.relay.additionsOnly")
                        }
                        Text(decision.summary)
                    } header:{Text("预计合并")} footer:{
                        Text("两端都编辑过的项目保留本机版本。下次回包时可将本机版本交给对方核对。")
                    }
                    if !decision.conflicts.isEmpty {
                        Section("保留本机 · 最多显示 20 项") {
                            ForEach(decision.conflicts.indices,id:\.self) {i in Text(decision.conflicts[i])}
                        }
                    }
                    if folderEnabled {
                        Section {Label("本机已启用文件夹自动同步，合并的资料也会按原授权同步。",systemImage:"folder")}
                    }
                }
                if item.outgoing != nil {
                    GameRelayExportControl(packet:item.packet) {data in confirm(false,data)}
                } else {
                    Section {
                        Button(decision?.review.uncertain != nil ? "保留待核对项并继续" :
                               (decision?.review.interrupted==true ? "确认继续恢复":"确认接收")) {confirm(keepExisting,nil)}
                            .accessibilityIdentifier("games.relay.confirm")
                    } footer:{
                        if decision?.review.interrupted==true {
                            Text("如已启用云同步，手动恢复后需要重新授权。")
                        } else {
                            Text("请向对方核对来源设备和交换编号。文件校验无法证明发送者身份。")
                        }
                    }
                }
            }.navigationTitle(item.outgoing==nil ? "接收预览":"导出预览").navigationBarTitleDisplayMode(.inline)
            .toolbar {ToolbarItem(placement:.cancellationAction){Button("取消"){dismiss()}}}
        }
    }
}

private struct GameRelayContents:View {
    let changes:MobileTransfer
    var body:some View {
        List {
            if !changes.accounts.isEmpty {
                Section("账号及其游戏库") {
                    ForEach(changes.accounts,id:\.uid) {value in
                        LabeledContent(value.site.rawValue+" · "+value.alias,value:"\(value.games.count) 款")
                    }
                }
            }
            if !changes.rows.isEmpty {
                Section("游戏与场次") {
                    ForEach(changes.rows) {row in
                        VStack(alignment:.leading) {
                            Text(row.title)
                            Text(row.platform+" · "+(row.account ?? row.device)).foregroundStyle(.secondary).font(.caption)
                            if let note=row.note,!note.isEmpty {Text(note).font(.callout)}
                        }
                    }
                }
            }
            if !changes.personal.profiles.isEmpty {
                Section("个人档案") {
                    ForEach(changes.personal.profiles) {value in
                        VStack(alignment:.leading) {
                            Text(value.identity.platform+" · "+value.identity.value)
                            Text(value.status).font(.caption).foregroundStyle(.secondary)
                            if !value.note.isEmpty {Text(value.note).font(.callout)}
                        }
                    }
                }
            }
            if !changes.personal.shelves.isEmpty {
                Section("智能列表") {
                    ForEach(changes.personal.shelves) {item in Text(item.name)}
                }
            }
        }.privacySensitive().navigationTitle("文件内容").navigationBarTitleDisplayMode(.inline)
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
