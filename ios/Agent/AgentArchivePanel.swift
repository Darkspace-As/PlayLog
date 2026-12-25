import SwiftUI
import UniformTypeIdentifiers
import ImageIO
import UIKit
import AVKit

private func agentTotal(_ rows:[AgentObservedSession],_ field:KeyPath<AgentObservedSession,Int64>)->Int64 {
    rows.reduce(0){total,row in
        let (result,overflow)=total.addingReportingOverflow(row[keyPath:field])
        return overflow ? Int64.max:result
    }
}
private func agentTime(_ ms:Int64)->String {
    if ms==Int64.max{return "超过统计上限"}
    let seconds=ms/1000
    if seconds<60 {return String(format:"%.3f 秒",Double(ms)/1000)}
    let tail=String(format:"%02d.%03d",Int(seconds%60),Int(ms%1000))
    return "\(seconds/3600) 小时 \(seconds%3600/60) 分 \(tail) 秒"
}
private func agentDate(_ seconds:Int64)->String {
    guard seconds>=0,seconds<253402300800 else {return "未知日期"}
    return Date(timeIntervalSince1970:Double(seconds)).formatted(date:.abbreviated,time:.shortened)
}
private func agentBytes(_ n:Int64)->String {ByteCountFormatter.string(fromByteCount:n,countStyle:.file)}

private struct AgentShelfRow:Identifiable {
    let device:String,game:AgentGame,archive:AgentDeviceArchive
    let latest:Int64?,total:Int64,count:Int,present:Int,receiptOnly:Int
    var id:String {device+":"+game.id}
}

private extension AgentVault {
    func shelf(_ identity:AgentShelfIdentity,receipts:Set<String>) throws -> [AgentShelfRow] {
        let index=try read()
        var result=[AgentShelfRow]()
        for (device,archive) in index.devices {
            try Task.checkCancellation()
            let matched=Set(archive.products.values.map(\.row).filter {
                identity.matches(provider:$0.provider,product:$0.product_id,profile:$0.profile_id)
            }.map(\.game_id))
            let games=archive.gameList.filter{matched.contains($0.id) || identity.matches(device:device,game:$0.id)}
            guard !games.isEmpty else{continue}
            let sessions=Dictionary(grouping:archive.sessions.values.map(\.row),by:\.game_id)
            for game in games {
                let rows=sessions[game.id] ?? []
                let copies=identity.copyCounts(Set(rows.map{agentProjectionID(device,$0.id)}),receipts:receipts)
                result.append(AgentShelfRow(device:device,game:game,archive:archive,
                    latest:rows.map(\.start_ms).max(),total:agentTotal(rows,\.observed_run_ms),
                    count:rows.count,present:copies.present,receiptOnly:copies.receiptOnly))
            }
        }
        return result.sorted{($0.latest ?? -1) > ($1.latest ?? -1)}
    }
}

struct AgentShelfHistory:View {
    let entries:[Session]
    @State private var matches=[AgentShelfRow]()
    @State private var warning=""
    var body:some View {
        VStack(alignment:.leading,spacing:10) {
            if !matches.isEmpty {
                Label("PC 原始记录",systemImage:"desktopcomputer").font(.headline)
                Text("按设备单列，包含兼容副本的原始场次。这里的时长不会再加到上方统计。")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(matches){row in
                    NavigationLink {
                        AgentGamePage(device:row.device,game:row.game,archive:row.archive,allowProjection:false,onProject:{})
                    } label:{
                        VStack(alignment:.leading,spacing:5) {
                            Text(row.game.title+" · "+row.game.platform).font(.headline)
                            Text("设备 "+String(row.device.prefix(8))+" · \(row.count) 场 · "+agentTime(row.total))
                            if let ms=row.latest {Text("最近 "+agentDate(ms/1000)+"  ›  场次、素材与存档").font(.subheadline)}
                            if row.present+row.receiptOnly>0 {
                                Text("本页已有 \(row.present) 场兼容记录，另有 \(row.receiptOnly) 场仅匹配到历史回执。").font(.caption)
                            }
                        }.multilineTextAlignment(.leading)
                    }
                    AgentMedalLinks(sheets:row.archive.medals(for:row.game.id))
                }
            }
            if !warning.isEmpty {Text(warning).font(.footnote).foregroundStyle(.secondary)}
        }
        .task(id:entries) {
            matches=[];warning=""
            do {
                let receipts=try? ProjectionReceiptStore.local.read()
                let found=try await AgentVault.shared.shelf(AgentShelfIdentity(entries),receipts:receipts ?? [])
                try Task.checkCancellation()
                matches=found
                if receipts==nil && !found.isEmpty {warning="兼容回执暂不可读，仅核对了本页记录。"}
            } catch is CancellationError {} catch {warning="PC 档案读取失败，请在游戏库的 PC 游戏档案中检查。"}
        }
    }
}

struct AgentArchivePanel:View {
    let allowProjection:Bool
    let onProject:()->Void
    @AppStorage("agent.folder.bookmark.v1") private var bookmark=Data()
    @State private var index=AgentArchiveIndex.empty
    @State private var items=[AgentFolderItem]()
    @State private var pendingMarkers=0
    @State private var conflictingPackages=0
    @State private var scannedBookmark:Data?
    @State private var previewBookmark:Data?
    @State private var prepared:AgentPrepared?
    @State private var importing=false
    @State private var selectFolder=false
    @State private var busy=false
    @State private var notice=""
    private var vault:AgentVault { .shared }

    private func reload() async {
        do {index=try await vault.read()} catch{notice=error.localizedDescription}
    }
    private func scan(_ data:Data) async {
        guard !busy else{return}
        busy=true;defer{busy=false}
        do {
            let result=try await vault.listFolder(data)
            guard bookmark==data,!Task.isCancelled else {return}
            index=try await vault.read()
            guard bookmark==data,!Task.isCancelled else {return}
            scannedBookmark=data
            items=result.items;pendingMarkers=result.pending;conflictingPackages=result.conflicts
            notice=items.isEmpty ? "未发现可预览的交换包。" : "发现 "+String(items.count)+" 个交换包，请按顺序预览。"
            if result.duplicates>0 {notice+=" 已合并 "+String(result.duplicates)+" 个重复标记。"}
        }catch{
            if bookmark==data {items=[];pendingMarkers=0;conflictingPackages=0;notice=error.localizedDescription}
        }
    }
    private func file(_ url:URL) async {
        guard !busy else{return}
        busy=true;defer{busy=false}
        do {previewBookmark=nil;prepared=try await vault.prepareFile(url);notice=""}catch{notice=error.localizedDescription}
    }
    private func folderItem(_ item:AgentFolderItem) async {
        guard !busy else{return}
        busy=true;defer{busy=false}
        let source=bookmark
        do{
            guard !source.isEmpty,source==scannedBookmark else {throw AgentImportError.stale}
            let candidate=try await vault.prepareFolder(source,item:item)
            guard bookmark==source,!Task.isCancelled else {
                await vault.discard(candidate)
                throw AgentImportError.stale
            }
            previewBookmark=source;prepared=candidate;notice=""
        }
        catch{notice=error.localizedDescription}
    }
    private func accept(_ item:AgentPrepared) async {
        guard !busy else{return}
        busy=true;defer{busy=false}
        do{
            if let previewBookmark,previewBookmark != bookmark {throw AgentImportError.stale}
            index=try await vault.commit(item)
            prepared=nil;notice=item.summary.duplicate ? "此包已接收，未重复增加记录。" : "已接收 Agent 档案；本机手工记录未改动。"
        } catch{notice=error.localizedDescription;await vault.discard(item);prepared=nil}
    }
    var body:some View {
        List {
            Section {
                Button {selectFolder=false;importing=true} label:{Label("导入电脑 ZIP 或 JSON",systemImage:"doc.zipper")}
                    .accessibilityIdentifier("agent.importZIP")
                Button {selectFolder=true;importing=true} label:{Label(bookmark.isEmpty ? "选择云盘同步文件夹":"更换云盘同步文件夹",systemImage:"folder.badge.plus")}
                if !bookmark.isEmpty {
                    Button {Task{await scan(bookmark)}} label:{Label("检查新交换包",systemImage:"arrow.clockwise.icloud")}
                    Button("取消目录授权",role:.destructive){bookmark=Data();items=[];pendingMarkers=0}
                }
                if busy {ProgressView("校验文件…")}
                if !notice.isEmpty {Text(notice).font(.footnote)}
            } header:{Text("接收数据")} footer:{
                Text("支持 PlayLog Agent v1 ZIP 或仅索引的 JSON。可从“文件”选择 iCloud、坚果云或其他文件提供器中的包。同步目录只读取完成标记和对应 ZIP；不会上传、覆盖或删除电脑文件。导入前须确认预览。")
            }
            if scannedBookmark==bookmark && (!items.isEmpty || pendingMarkers>0 || conflictingPackages>0) {
                Section("同步目录") {
                    if conflictingPackages>0 {
                        Label(String(conflictingPackages)+" 组同一包的标记互相冲突，已暂停接收。请核对电脑导出和云盘版本。",systemImage:"exclamationmark.triangle")
                            .font(.subheadline).foregroundStyle(.orange)
                    }
                    ForEach(items){item in
                        let state=AgentFolderReceiptState.resolve(index.receipts[item.packageKey],marker:item.ready,cursor:index.cursors[item.cursorKey])
                        Button{Task{await folderItem(item)}} label:{
                            VStack(alignment:.leading,spacing:5){
                                HStack{
                                    Text(String(item.ready.device_id.prefix(8))).font(.headline)
                                    Spacer()
                                    switch state {
                                    case .received: Label("已接收",systemImage:"checkmark.circle").font(.caption).foregroundStyle(.secondary)
                                    case .metadataOnly: Label("仅索引",systemImage:"doc.text").font(.caption).foregroundStyle(.secondary)
                                    case .conflict: Label("包冲突",systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                                    case .needsHistory: Label("缺少前序",systemImage:"clock.badge.exclamationmark").font(.caption).foregroundStyle(.orange)
                                    case .new: EmptyView()
                                    }
                                }
                                Text((item.ready.from_cursor==nil ? "全量":"增量")+" · "+String(item.ready.through_cursor)+" · "+agentBytes(Int64(item.ready.bytes))).font(.caption).foregroundStyle(.secondary)
                                Text("范围 "+String(item.ready.scope_sha256.prefix(8))+" · 包 "+String(item.ready.package_id.prefix(8))).font(.caption2).foregroundStyle(.secondary)
                                if state == .needsHistory,let start=item.ready.from_cursor {
                                    Text("请先导入同范围全量包，或补齐至游标 "+String(start))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }.disabled(state == .received || state == .conflict || state == .needsHistory || busy)
                    }
                    if pendingMarkers>0 {Text("\(pendingMarkers) 个标记尚未下载或无法验证，请检查后刷新。").font(.caption)}
                }
            }
            Section("电脑档案") {
                if index.devices.isEmpty {ContentUnavailableView("暂无电脑记录",systemImage:"desktopcomputer")}
                ForEach(index.devices.keys.sorted(),id:\.self){device in
                    if let archive=index.devices[device] {
                        NavigationLink {
                            AgentDevicePage(device:device,archive:archive,allowProjection:allowProjection,onProject:onProject)
                        } label:{
                            VStack(alignment:.leading,spacing:5) {
                                Label("电脑 "+String(device.prefix(8)),systemImage:"desktopcomputer")
                                Text("\(archive.games.count) 款游戏 · \(archive.sessions.count) 场次 · \(archive.assets.count) 资源").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                LabeledContent("已校验数据包",value:String(index.receipts.count))
            }
            Section("档案维护") {
                NavigationLink {
                    AgentBackupPage(onRestored:{index=$0})
                }label:{Label("档案备份与校验",systemImage:"externaldrive.badge.checkmark")}
                if allowProjection {
                    NavigationLink {
                        ProjectionReceiptPage()
                    }label:{Label("兼容场次回执",systemImage:"checkmark.shield")}
                }
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"PC 游戏档案"))
        .disabled(busy && prepared==nil)
        .task {await reload();if !bookmark.isEmpty {await scan(bookmark)}}
        .onChange(of:bookmark) { _,newValue in
            if scannedBookmark != newValue {items=[];pendingMarkers=0;conflictingPackages=0;scannedBookmark=nil}
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:selectFolder ? [.folder]:[.zip,.json]) {result in
            do {
                let url=try result.get()
                if selectFolder {
                    let access=url.startAccessingSecurityScopedResource()
                    defer{if access {url.stopAccessingSecurityScopedResource()}}
                    guard access else{throw AgentImportError.unavailable}
                    let data=try url.bookmarkData(options:[],includingResourceValuesForKeys:nil,relativeTo:nil)
                    bookmark=data;items=[];pendingMarkers=0
                    Task{await scan(data)}
                } else {Task{await file(url)}}
            }catch{notice=error.localizedDescription}
        }
        .sheet(item:$prepared){item in
            NavigationStack {
                Form {
                    Section("导入预览") {
                        LabeledContent("来源设备",value:String(item.manifest.device_id.prefix(8)))
                        LabeledContent("数据类型",value:(item.manifest.kind=="full" ? "全量":"增量")+" · "+item.transport.uppercased())
                        LabeledContent("游标",value:"\(item.manifest.from_cursor.map{String($0)} ?? "初始") → \(item.manifest.through_cursor)")
                        LabeledContent("游戏",value:String(item.summary.games))
                        LabeledContent("游玩场次",value:String(item.summary.sessions))
                        LabeledContent("媒体索引",value:String(item.summary.media))
                        LabeledContent("存档版本",value:String(item.summary.saves))
                        LabeledContent("平台历史",value:String(item.summary.history))
                        if item.manifest.schema_version==2 {
                            LabeledContent("来自 PC 的成就明细",value:String(item.summary.achievements ?? 0))
                            LabeledContent("v2 游标",value:String(item.manifest.through_cursor))
                        }
                        LabeledContent("文件对象",value:String(item.summary.files))
                    }
                    Section("合并结果") {
                        if item.summary.duplicate {Label("已导入过此包，不重复计时",systemImage:"checkmark.circle")}
                        LabeledContent("新增索引",value:String(item.summary.added))
                        LabeledContent("更新来源资料",value:String(item.summary.updated))
                        LabeledContent("保留较新资料",value:String(item.summary.older))
                        Text("包未加密且摘要不是签名。确认来源可信后接收。原有手机记录、账号、存档与日记不被覆盖。").font(.footnote).foregroundStyle(.secondary)
                    }
                    Button("确认导入"){Task{await accept(item)}}.disabled(busy).accessibilityIdentifier("agent.confirm")
                }.navigationTitle("校验与预览").navigationBarTitleDisplayMode(.inline)
                    .toolbar{ToolbarItem(placement:.cancellationAction){Button("取消"){Task{await vault.discard(item);prepared=nil}}.disabled(busy)}}
            }.interactiveDismissDisabled()
        }
    }
}

private struct ProjectionReceiptPage:View {
    @State private var count:Int?
    @State private var notice=""
    @State private var document=TransferFile()
    @State private var exporting=false
    @State private var importing=false
    @State private var pending:ProjectionReceiptBackup?
    @State private var baseline:Set<String>?
    @State private var journalBaseline:Set<String>?
    @State private var additions=0
    private var store:ProjectionReceiptStore {.local}

    private func refresh() {
        do {count=try store.snapshot(existing:LocalJournal.read()).count}
        catch {count=nil;notice=error.localizedDescription}
    }
    private func preview(_ data:Data) throws {
        let packet=try ProjectionReceiptBackup.decode(data)
        let old=try store.read()
        let journal=Set(try LocalJournal.read().map(\.id).filter(ProjectionReceiptBackup.validID))
        let current=try ProjectionReceiptBackup.combined(old,journal)
        let merged=try ProjectionReceiptBackup.combined(current,Set(packet.ids))
        baseline=old;journalBaseline=journal;additions=merged.count-current.count
        pending=packet
    }
    private func restore(_ packet:ProjectionReceiptBackup) {
        defer {pending=nil;baseline=nil;journalBaseline=nil}
        do {
            guard let baseline,let journalBaseline else {throw AgentImportError.stale}
            let current=Set(try LocalJournal.read().map(\.id).filter(ProjectionReceiptBackup.validID))
            guard current==journalBaseline else {throw AgentImportError.stale}
            let incoming=try ProjectionReceiptBackup.combined(current,Set(packet.ids))
            _=try store.append(incoming,expected:baseline)
            notice="已合并 \(additions) 条新回执。手机游玩记录未修改。"
            refresh()
        }catch {notice=error.localizedDescription}
    }

    var body:some View {
        List {
            Section {
                LabeledContent("已知兼容场次",value:count.map(String.init) ?? "—")
                Button("重新读取"){refresh()}
            }footer:{Text("回执只记录已投影的 PC 场次身份，防止再次生成相同记录。它不是删除指令，也不包含游玩时间。")}
            Section {
                Button {
                    do {
                        let packet=try ProjectionReceiptBackup.make(store.snapshot(existing:LocalJournal.read()))
                        document=TransferFile(try packet.encode());exporting=true
                    }catch {notice=error.localizedDescription}
                }label:{Label("导出回执 JSON",systemImage:"square.and.arrow.up")}
                Button {importing=true}label:{Label("恢复回执",systemImage:"square.and.arrow.down")}
            }footer:{Text("更换手机时，先恢复实际游玩记录，再合并此回执与 PC 档案。回执只能追加，不会自动恢复、删除或改写场次。仅接收自己可信的备份。")}
            if !notice.isEmpty {Text(notice).font(.footnote).foregroundStyle(.secondary)}
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"兼容场次回执"))
        .task {refresh()}
        .fileExporter(isPresented:$exporting,document:document,contentType:.json,defaultFilename:"PlayLog-Projection-Receipts") {result in
            switch result {
            case .success:notice="已导出兼容场次回执。"
            case .failure(let error):notice=error.localizedDescription
            }
        }
        .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) {result in
            do {
                let url=try result.get()
                let access=url.startAccessingSecurityScopedResource()
                defer {if access {url.stopAccessingSecurityScopedResource()}}
                try preview(TransferFolder.read(url))
            }catch {notice=error.localizedDescription}
        }
        .alert("合并兼容场次回执？",isPresented:Binding(get:{pending != nil},set:{if !$0{pending=nil}}),presenting:pending) {packet in
            Button("合并"){restore(packet)}
            Button("取消",role:.cancel){baseline=nil;journalBaseline=nil}
        }message:{packet in Text("文件含 \(packet.ids.count) 条回执，其中 \(additions) 条此前未知。合并不修改现有场次。")}
    }
}

private struct AgentBackupPage:View {
    private enum Selection {case export,inspect}
    let onRestored:(AgentArchiveIndex)->Void
    @State private var audit:AgentVaultAudit?
    @State private var inspection:AgentBackupInspection?
    @State private var selection:Selection = .export
    @State private var choosing=false
    @State private var busy=false
    @State private var message=""
    @State private var repairConfirmation=false
    @State private var restoreConfirmation=false
    @State private var sourceBookmark:Data?
    private let vault=AgentVault.shared

    @MainActor private func check() async {
        guard !busy else{return}
        busy=true;message="";audit=nil;defer{busy=false}
        do {audit=try await vault.audit()}
        catch{message=error.localizedDescription}
    }
    @MainActor private func selected(_ folder:URL,action:Selection) async {
        guard !busy else{return}
        busy=true;message="";inspection=nil;sourceBookmark=nil;audit=nil;defer{busy=false}
        do {
            switch action {
            case .export:
                let name=try await vault.exportBackup(to:folder)
                message="已导出 "+name
            case .inspect:
                let access=folder.startAccessingSecurityScopedResource()
                defer{if access{folder.stopAccessingSecurityScopedResource()}}
                guard access else{throw AgentImportError.unavailable}
                let bookmark=try folder.bookmarkData(options:[],includingResourceValuesForKeys:nil,relativeTo:nil)
                let result=try await vault.inspectBackup(folder)
                inspection=result;sourceBookmark=bookmark
            }
        }catch{message=error.localizedDescription}
    }
    @MainActor private func repair() async {
        guard !busy,let inspection,inspection.matchesLocal,let bookmark=sourceBookmark else{return}
        busy=true;message="";defer{busy=false}
        do {
            var stale=false
            let folder=try URL(resolvingBookmarkData:bookmark,options:[],relativeTo:nil,bookmarkDataIsStale:&stale)
            guard !stale,folder.startAccessingSecurityScopedResource() else{throw AgentImportError.unavailable}
            defer{folder.stopAccessingSecurityScopedResource()}
            let restored=try await vault.repairBackup(folder,expected:inspection)
            self.inspection=nil;sourceBookmark=nil
            audit=try await vault.audit()
            message="已补回 \(restored) 个缺失文件，未替换已有文件或索引。"
        }catch{
            // Some verified objects may already have been installed. Re-audit
            // before offering any further repair, never promise a rollback.
            self.inspection=nil;sourceBookmark=nil;audit=nil
            message=error.localizedDescription+" 请重新校验本机档案。"
        }
    }
    @MainActor private func restore() async {
        guard !busy,let inspection,inspection.canRestore,let bookmark=sourceBookmark else{return}
        busy=true;message="";defer{busy=false}
        do {
            var stale=false
            let folder=try URL(resolvingBookmarkData:bookmark,options:[],relativeTo:nil,bookmarkDataIsStale:&stale)
            guard !stale,folder.startAccessingSecurityScopedResource() else{throw AgentImportError.unavailable}
            defer{folder.stopAccessingSecurityScopedResource()}
            let restored=try await vault.restoreBackup(folder,expected:inspection)
            onRestored(restored)
            self.inspection=nil;sourceBookmark=nil
            message="已恢复 PC 档案及接收回执。手机游玩记录未修改。"
            do {audit=try await vault.audit()}
            catch {message+=" 完整性复核失败，请重新校验。"}
        }catch{
            self.inspection=nil;sourceBookmark=nil;audit=nil
            message=error.localizedDescription+" 请重新选择备份校验。"
        }
    }
    var body:some View {
        List {
            Section("本机完整性") {
                if let audit {
                    PlayLogDetailMetrics(values:[
                        (String(audit.verified),"校验通过"),
                        (String(audit.missing),"缺失对象"),
                        (String(audit.invalid),"异常对象"),
                        (String(audit.metadataOnly),"未含原件的索引")
                    ]).modifier(PlayLogModuleRow())
                    LabeledContent("已校验文件大小",value:agentBytes(audit.bytes))
                }
                Button{Task{await check()}}label:{Label("校验本机档案",systemImage:"checkmark.shield")}
                    .accessibilityIdentifier("agent.backup.audit")
            }
            Section {
                Button{selection = .export;choosing=true}label:{Label("导出到文件夹",systemImage:"folder.badge.plus")}
                    .accessibilityIdentifier("agent.backup.export")
                Button{selection = .inspect;choosing=true}label:{Label("选择并校验备份文件夹",systemImage:"doc.text.magnifyingglass")}
                    .accessibilityIdentifier("agent.backup.inspect")
            }header:{Text("本机档案备份")}footer:{Text("备份包含已接收索引及其引用的本地对象，未加密。仅索引记录不会凭空生成原件。每次创建新目录，索引与对象最多 8 GiB。")}
            if let inspection {
                Section {
                    Label("清单与文件摘要一致",systemImage:"checkmark.seal").foregroundStyle(.secondary)
                    Text("摘要用于完整性校验，不证明来源可信。").font(.caption).foregroundStyle(.secondary)
                    LabeledContent("对象",value:String(inspection.manifest.objects.count))
                    LabeledContent("大小",value:agentBytes(inspection.manifest.totalBytes))
                    PlayLogDetailMetrics(values:[
                        (String(inspection.devices),"电脑"),
                        (String(inspection.games),"游戏"),
                        (String(inspection.sessions),"场次"),
                        (String(inspection.saves),"存档版本")
                    ]).modifier(PlayLogModuleRow())
                    LabeledContent("接收回执",value:String(inspection.receipts))
                    LabeledContent("与本机索引",value:inspection.matchesLocal ? "完全相同":inspection.canRestore ? "本机尚无索引":"不同")
                    if inspection.matchesLocal {
                        LabeledContent("可补回缺失对象",value:String(inspection.missingLocal))
                        Button("补回缺失文件"){repairConfirmation=true}
                            .disabled(inspection.missingLocal==0)
                    } else if inspection.canRestore {
                        Button("恢复到空档案"){restoreConfirmation=true}
                            .accessibilityIdentifier("agent.backup.restore")
                    }
                }header:{Text("备份校验结果")}footer:{Text("仅相同索引可补回缺失对象；只有本机尚无 PC 索引时可恢复整个档案。不会覆盖现有记录。兼容场次回执请在上一级单独备份；其他手机业务数据不包含在此备份。")}
            }
            if busy {ProgressView("正在校验或复制…")}
            if !message.isEmpty {Text(message).font(.footnote).foregroundStyle(.secondary)}
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"档案备份与校验"))
        .disabled(busy)
        .fileImporter(isPresented:$choosing,allowedContentTypes:[.folder]) { result in
            do {let folder=try result.get(),action=selection;Task{await selected(folder,action:action)}}
            catch{message=error.localizedDescription}
        }
        .alert("补回缺失的档案对象？",isPresented:$repairConfirmation) {
            Button("补回"){Task{await repair()}}
            Button("取消",role:.cancel){}
        }message:{Text("重新校验备份与本机索引，仅添加经过校验的缺失文件，不修改已有记录。")}
        .alert("恢复 PC 档案？",isPresented:$restoreConfirmation) {
            Button("恢复"){Task{await restore()}}
            Button("取消",role:.cancel){}
        }message:{Text("仅恢复到没有 PC 档案索引的设备。先确认备份来源可信；摘要不是签名。恢复不会创建手机场次或覆盖其他记录。")}
    }
}

struct AgentDevicePage:View {
    let device:String,archive:AgentDeviceArchive
    let allowProjection:Bool
    let onProject:()->Void
    @State private var query=""
    private var filtered:[AgentGame] {archive.gameList.filter{query.isEmpty || $0.title.localizedCaseInsensitiveContains(query)}}
    var body:some View {
        let counts=Dictionary(grouping:archive.sessions.values.map(\.row),by:{$0.game_id}).mapValues{$0.count}
        List {
            Section {
                LabeledContent("游戏",value:String(archive.games.count))
                LabeledContent("真实记录场次",value:String(archive.sessions.count))
                LabeledContent("场次运行时长之和",value:agentTime(agentTotal(archive.sessions.values.map(\.row),\.observed_run_ms)))
                Text("这里仅统计电脑实际观测的时长之和。不同游戏或设备可能同时运行，平台累计分钟另列，不相加。").font(.caption).foregroundStyle(.secondary)
            }
            Section("游戏") {
                ForEach(filtered){game in
                    NavigationLink {
                        AgentGamePage(device:device,game:game,archive:archive,allowProjection:allowProjection,onProject:onProject)
                    } label:{
                        HStack{
                            Image(systemName:"gamecontroller").foregroundStyle(.secondary)
                            VStack(alignment:.leading){
                                Text(game.title).font(.headline)
                                Text(game.platform).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(counts[game.id] ?? 0) 场").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            let unknown=archive.steam_history.values.filter{$0.row.game_id==nil}.count+archive.steam_shortcuts.values.filter{$0.row.game_id==nil}.count+archive.steam_builds.values.filter{$0.row.game_id==nil}.count+archive.steam_details.values.filter{$0.row.game_id==nil}.count+archive.legacy.values.filter{$0.row.game_id==nil}.count
            if unknown>0 {
                NavigationLink{AgentUnmatchedPage(archive:archive)} label:{LabeledContent("未关联来源资料",value:String(unknown))}
            }
        }.searchable(text:$query,prompt:"搜索电脑游戏")
            .modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"电脑 "+String(device.prefix(8))))
    }
}

struct AgentGamePage:View {
    let device:String,game:AgentGame,archive:AgentDeviceArchive
    let allowProjection:Bool
    let onProject:()->Void
    @State private var confirmProjection=false
    @State private var projectionNotice=""
    @State private var copyCount=0
    private var sessions:[AgentObservedSession] {archive.sessions.values.map(\.row).filter{$0.game_id==game.id}.sorted{$0.start_ms>$1.start_ms}}
    private var assets:[AgentAsset] {archive.assets.values.map(\.row).filter{$0.game_id==game.id}.sorted{$0.created_at>$1.created_at}}
    private var versions:[AgentSave] {archive.save_versions.values.map(\.row).filter{$0.game_id==game.id}.sorted{$0.created_at>$1.created_at}}
    private var media:[AgentAsset] {assets.filter{["screenshot","recording","artwork"].contains($0.kind)}}
    var body:some View {
        let details=archive.steam_details.values.map(\.row).filter{$0.game_id==game.id}
        List {
            Section {
                Text(game.title).font(.title2.bold())
                LabeledContent("来源",value:game.platform)
                LabeledContent("观测运行时长之和",value:agentTime(agentTotal(sessions,\.observed_run_ms)))
                LabeledContent("已知前台时长",value:agentTime(agentTotal(sessions,\.foreground_observed_ms)))
                LabeledContent("场次",value:String(sessions.count))
                if let d=details.first {
                    if !d.developers.isEmpty {LabeledContent("开发商",value:d.developers.joined(separator:"、"))}
                    if !d.genres.isEmpty {LabeledContent("类型",value:d.genres.joined(separator:"、"))}
                    if let date=d.release_date {LabeledContent("发行日期",value:date)}
                    Text("本地导入商店资料，未在线核验").font(.caption).foregroundStyle(.secondary)
                }
            }
            if !archive.medals(for:game.id).isEmpty {
                Section("来自 PC · Steam 成就") {
                    AgentMedalLinks(sheets:archive.medals(for:game.id))
                }
            }
            Section("实时记录") {
                NavigationLink {AgentSessionList(sessions:sessions)} label:{LabeledContent("全部场次",value:String(sessions.count))}
                if allowProjection {
                    Button("添加兼容场次到本机游戏记录"){
                        do {
                            let result=try AgentProjection.plan(device:device,game:game,archive:archive,existing:LocalJournal.read())
                            copyCount=result.count
                            if copyCount>0{confirmProjection=true}
                            else{projectionNotice="没有新的兼容完整场次（已添加、存在重叠或观测时长不等于连续整数秒）。"}
                        }catch{projectionNotice=error.localizedDescription}
                    }.disabled(sessions.isEmpty)
                }
                if !projectionNotice.isEmpty {Text(projectionNotice).font(.caption)}
                Text("完整原始场次全部保存在电脑档案。只有可无损映射的整秒连续场次才可手动加入旧式本机记录，其他不伪造时间。").font(.caption).foregroundStyle(.secondary)
            }
            Section("截图与录像") {
                ForEach(["screenshot","recording","artwork"],id:\.self){kind in
                    let rows=media.filter{$0.kind==kind}
                    NavigationLink {
                        AgentMediaPage(kind:kind,assets:rows,events:archive.media_events.values.map(\.row).filter{$0.game_id==game.id})
                    } label:{LabeledContent(kind=="screenshot" ? "截图":kind=="recording" ? "录像":"素材",value:String(rows.count))}
                }
            }
            Section("存档版本") {
                if versions.isEmpty{Text("暂无完整版本").foregroundStyle(.secondary)}
                ForEach(versions){v in
                    NavigationLink {AgentSavePage(version:v,assets:assets)} label:{
                        VStack(alignment:.leading){Text(agentDate(v.created_at));Text("\(v.file_count) 个文件 · "+agentBytes(v.total_bytes)).font(.caption).foregroundStyle(.secondary)}
                    }
                }
            }
            Section("独立平台历史") {
                AgentHistoryRows(archive:archive,gameID:game.id)
                Text("Steam 平台累计时间和构建版本为本机历史观察，不与 Agent 场次相加，不代表平台拥有权。").font(.caption).foregroundStyle(.secondary)
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:game.title))
        .alert("添加 \(copyCount) 个完整场次？",isPresented:$confirmProjection) {
            Button("添加到本机记录"){
                do{
                    let count=try AgentProjection.add(device:device,game:game,archive:archive)
                    projectionNotice="已添加 \(count) 个兼容场次。";onProject()
                }catch{projectionNotice=error.localizedDescription}
            }
            Button("取消",role:.cancel){}
        } message:{Text("保留原始电脑记录；仅复制精确整秒且无重叠的场次，不修改已有手工数据。")}
    }
}

struct AgentSessionList:View {
    let sessions:[AgentObservedSession]
    var body:some View {
        List(sessions){s in
            VStack(alignment:.leading,spacing:6){
                Text(agentDate(s.start_ms/1000)).font(.headline)
                Text("实际观测 "+agentTime(s.observed_run_ms))
                Text("前台 "+agentTime(s.foreground_observed_ms)+" · 前台状态已知 "+agentTime(s.foreground_known_ms)).font(.caption).foregroundStyle(.secondary)
                Text("结束 "+agentDate(s.end_ms/1000)+" · "+s.end_reason).font(.caption).foregroundStyle(.secondary)
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"全部 PC 场次"))
    }
}

struct AgentMediaPage:View {
    let kind:String,assets:[AgentAsset],events:[AgentMediaEvent]
    var body:some View {
        List(assets){asset in
            NavigationLink {
                AgentAssetPage(asset:asset,events:events.filter{$0.asset_id==asset.id})
            } label:{
                HStack(spacing:12){
                    AgentThumbnail(digest:asset.thumbnail)
                    VStack(alignment:.leading){
                        Text(agentDate(asset.created_at))
                        Text(agentBytes(asset.bytes)+" · "+(asset.object==nil ? "仅索引":"已接收原件")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:kind=="screenshot" ? "截图":kind=="recording" ? "录像":"素材"))
    }
}

struct AgentThumbnail:View {
    let digest:String?
    @State private var image:UIImage?
    var body:some View {
        Group {
            if let image{Image(uiImage:image).resizable().scaledToFill()}
            else{Image(systemName:"photo").foregroundStyle(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity)}
        }.frame(width:74,height:54).background(.quaternary).clipShape(RoundedRectangle(cornerRadius:8))
            .task(id:digest){
                image=nil
                guard let digest,let url=AgentVault.shared.objectURL(digest),
                      let size=try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<=524288,
                      let data=try? Data(contentsOf:url),data.count<=524288,agentHash(data)==digest,
                      let source=CGImageSourceCreateWithData(data as CFData,nil),
                      let cg=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:480,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) else{return}
                image=UIImage(cgImage:cg)
            }
    }
}

struct AgentAssetPage:View {
    let asset:AgentAsset,events:[AgentMediaEvent]
    @State private var sharing:URL?
    @State private var player:AVPlayer?
    @State private var photo:UIImage?
    @State private var busy=false
    @State private var message=""
    var body:some View {
        List {
            Section {
                if let photo {Image(uiImage:photo).resizable().scaledToFit().frame(maxHeight:320)}
                else {AgentThumbnail(digest:asset.thumbnail)}
                if let player {VideoPlayer(player:player).frame(height:220)}
                LabeledContent("归档时间",value:agentDate(asset.created_at))
                LabeledContent("文件大小",value:agentBytes(asset.bytes))
                LabeledContent("类型",value:asset.file_ext.isEmpty ? asset.kind:asset.file_ext)
                LabeledContent("原文件",value:asset.object==nil ? "未包含":"已接收")
                if let digest=asset.object {
                    if let sharing {
                        if asset.kind=="recording" && player==nil && ["mp4","mov","m4v"].contains(asset.file_ext.lowercased()) {
                            Button("播放本地录像"){player=AVPlayer(url:sharing);player?.play()}
                        }
                        ShareLink(item:sharing){Label("分享或存储文件",systemImage:"square.and.arrow.up")}
                    } else {Button("校验并准备原件"){Task{
                        busy=true;defer{busy=false}
                        do{
                            sharing=try await AgentVault.shared.exportObject(digest,ext:asset.file_ext)
                            if ["screenshot","artwork"].contains(asset.kind),asset.bytes<=32*1024*1024,let sharing,
                               let source=CGImageSourceCreateWithURL(sharing as CFURL,nil),
                               let cg=CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,kCGImageSourceThumbnailMaxPixelSize:1600,kCGImageSourceCreateThumbnailWithTransform:true] as CFDictionary) {
                                photo=UIImage(cgImage:cg)
                            }
                        } catch{message=error.localizedDescription}
                    }}.disabled(busy)}
                }
                if busy{ProgressView()}
                if !message.isEmpty{Text(message).font(.caption)}
            }
            if !events.isEmpty {
                Section("采集事件") {
                    ForEach(events.sorted{$0.observed_at>$1.observed_at}){event in
                        VStack(alignment:.leading){
                            Text(event.captured_at.map{agentDate($0)} ?? "拍摄时间未知")
                            Text((event.time_source=="steam_index" ? "Steam 索引":"文件修改时间，非确定拍摄时间")+" · 观察 "+agentDate(event.observed_at)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"文件详情"))
            .onDisappear {player?.pause()}
    }
}
struct AgentSavePage:View {
    let version:AgentSave,assets:[AgentAsset]
    var body:some View {
        List {
            Section {
                LabeledContent("备份时间",value:agentDate(version.created_at))
                LabeledContent("总大小",value:agentBytes(version.total_bytes))
                Text("便携存档不含电脑原始路径。可分享已接收文件，不进行原位恢复。").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(version.files){file in
                if let asset=assets.first(where:{$0.id==file.asset_id}) {
                    NavigationLink {AgentAssetPage(asset:asset,events:[])} label:{
                        LabeledContent("文件 "+String(file.id.prefix(8)),value:agentBytes(asset.bytes))
                    }
                }
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"存档版本"))
    }
}
struct AgentHistoryRows:View {
    let archive:AgentDeviceArchive,gameID:String?
    var body:some View {
        ForEach(archive.steam_history.keys.sorted(),id:\.self){key in
            if let h=archive.steam_history[key]?.row,h.game_id==gameID {
                VStack(alignment:.leading){Text("Steam "+String(h.app_id)+" · "+String(h.profile_id.prefix(8)))
                    Text(h.cumulative_minutes.map{"平台累计 \($0) 分钟"} ?? "累计时长未知").font(.caption)
                    Text(h.last_played_unix.map{"最后游玩 "+agentDate($0)} ?? "最后游玩未知").font(.caption).foregroundStyle(.secondary)}
            }
        }
        ForEach(archive.steam_builds.keys.sorted(),id:\.self){key in
            if let h=archive.steam_builds[key]?.row,h.game_id==gameID {
                LabeledContent("安装 Build · \(h.app_id)",value:h.build_id.map{String($0)} ?? "未知")
            }
        }
        ForEach(archive.steam_shortcuts.keys.sorted(),id:\.self){key in
            if let h=archive.steam_shortcuts[key]?.row,h.game_id==gameID {
                VStack(alignment:.leading){Text(h.title);Text("Steam 快捷方式 · "+h.shortcut_game_id).font(.caption).foregroundStyle(.secondary)}
            }
        }
        ForEach(archive.steam_details.keys.sorted(),id:\.self){key in
            if let h=archive.steam_details[key]?.row,h.game_id==gameID {
                VStack(alignment:.leading){Text(h.title);Text("Steam 商店资料 · "+agentDate(h.observed_at)).font(.caption).foregroundStyle(.secondary)}
            }
        }
        ForEach(archive.legacy.keys.sorted(),id:\.self){key in
            if let h=archive.legacy[key]?.row,h.game_id==gameID {
                VStack(alignment:.leading){Text(h.title+" · 旧记录");Text(h.cumulative_minutes.map{"累计 \($0) 分"} ?? (h.start_unix.map{agentDate($0)} ?? "时间未知")).font(.caption).foregroundStyle(.secondary)}
            }
        }
    }
}
struct AgentUnmatchedPage:View {
    let archive:AgentDeviceArchive
    var body:some View {
        List{AgentHistoryRows(archive:archive,gameID:nil)}
            .modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"待关联来源"))
    }
}


private struct AgentMedalLinks:View {
    let sheets:[AgentMedalSheet]
    var body:some View {
        ForEach(sheets) { sheet in
            NavigationLink {
                AgentMedalPage(sheet:sheet)
            } label:{
                VStack(alignment:.leading,spacing:5) {
                    Label("来自 PC · 成就 \(sheet.earned) / \(sheet.total)",systemImage:"trophy")
                    Text("Steam \(sheet.product_id) · 档案 \(String(sheet.profile_id.prefix(8))) · \(agentDate(sheet.read_at))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}
private struct AgentMedalPage:View {
    let sheet:AgentMedalSheet
    @State private var mode="all"
    @State private var query=""
    @State private var reveal=false
    @State private var byName=false
    private func masked(_ e:AgentMedal)->Bool {e.hidden && e.state != "unlocked" && !reveal}
    private func name(_ e:AgentMedal)->String {masked(e) ? "隐藏成就":e.name}
    private var rows:[AgentMedal] {
        sheet.entries.filter { item in
            (mode=="all" || mode==item.state) && AchievementRate.all.matches(nil,name:name(item),description:masked(item) ? "":item.description,term:query)
        }.sorted{ a,b in
            if byName {return name(a).localizedStandardCompare(name(b)) == .orderedAscending}
            if a.unlocked_at==b.unlocked_at {return a.id<b.id}
            return (a.unlocked_at ?? 0)>(b.unlocked_at ?? 0)
        }
    }
    var body:some View {
        List {
            Section("来自 PC · \(sheet.source=="server" ? "PlayLog 服务":"Steam 本机缓存")") {
                LabeledContent("Steam \(sheet.product_id)",value:"档案 "+String(sheet.profile_id.prefix(8)))
                LabeledContent("快照读取",value:agentDate(sheet.read_at))
                LabeledContent("来源时间",value:sheet.observed_at>0 ? agentDate(sheet.observed_at):"未知")
                if sheet.total>0 {
                    ProgressView(value:Double(sheet.earned),total:Double(sheet.total)) {Text("已解锁 \(sheet.earned) / \(sheet.total)")}
                } else {Text("来源报告无成就")}
                if !sheet.complete {Text("局部快照，未列出的状态保持未知。").font(.footnote)}
                Toggle("显示隐藏成就信息",isOn:$reveal)
                Toggle("按名称排序",isOn:$byName)
            }
            Section {
                Picker("状态",selection:$mode) {
                    Text("全部").tag("all")
                    Text("已解锁").tag("unlocked")
                    Text("未解锁").tag("locked")
                    Text("未知").tag("unknown")
                }.pickerStyle(.segmented)
                ForEach(rows) { item in
                    VStack(alignment:.leading,spacing:6) {
                        Label(name(item),systemImage:item.state=="unlocked" ? "trophy.fill":item.state=="locked" ? "lock":"questionmark.circle")
                            .font(.headline)
                        if !masked(item) && !item.description.isEmpty {Text(item.description)}
                        if item.state=="unlocked" {
                            Text("已解锁 · "+(item.unlocked_at.map(agentDate) ?? "时间未知"))
                        } else if item.state=="locked" {
                            Text(masked(item) || item.progress.isEmpty ? "未解锁":"未解锁 · "+item.progress)
                        } else { Text("状态未知") }
                        if item.observed_at>0 && item.observed_at<sheet.observed_at {
                            Text("保留快照 · "+agentDate(item.observed_at)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .searchable(text:$query,prompt:"搜索成就")
        .navigationTitle("PC 成就").navigationBarTitleDisplayMode(.inline)
    }
}
