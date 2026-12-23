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
    return "\(seconds/3600) 小时 \(seconds%3600/60) 分 \(seconds%60) 秒"
}
private func agentDate(_ seconds:Int64)->String {
    guard seconds>=0,seconds<253402300800 else {return "未知日期"}
    return Date(timeIntervalSince1970:Double(seconds)).formatted(date:.abbreviated,time:.shortened)
}
private func agentBytes(_ n:Int64)->String {ByteCountFormatter.string(fromByteCount:n,countStyle:.file)}

struct AgentArchivePanel:View {
    let allowProjection:Bool
    let onProject:()->Void
    @AppStorage("agent.folder.bookmark.v1") private var bookmark=Data()
    @State private var index=AgentArchiveIndex.empty
    @State private var items=[AgentFolderItem]()
    @State private var pendingMarkers=0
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
            items=result.items;pendingMarkers=result.pending
            notice=items.isEmpty ? "未发现完整的 Agent 完成标记。" : "发现 \(items.count) 个完成标记，请按顺序预览。"
        }catch{notice=error.localizedDescription}
    }
    private func file(_ url:URL) async {
        guard !busy else{return}
        busy=true;defer{busy=false}
        do {prepared=try await vault.prepareFile(url);notice=""}catch{notice=error.localizedDescription}
    }
    private func folderItem(_ item:AgentFolderItem) async {
        guard !busy else{return}
        busy=true;defer{busy=false}
        do{prepared=try await vault.prepareFolder(bookmark,item:item);notice=""}
        catch{notice=error.localizedDescription}
    }
    private func accept(_ item:AgentPrepared) async {
        guard !busy else{return}
        busy=true;defer{busy=false}
        do{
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
            if !items.isEmpty || pendingMarkers>0 {
                Section("同步目录") {
                    ForEach(items){item in
                        let received=index.receipts[item.ready.device_id+":"+item.ready.package_id] != nil
                        Button{Task{await folderItem(item)}} label:{
                            VStack(alignment:.leading,spacing:5){
                                HStack{
                                    Text(String(item.ready.device_id.prefix(8))).font(.headline)
                                    Spacer()
                                    if received {Label("已接收",systemImage:"checkmark.circle").font(.caption).foregroundStyle(.secondary)}
                                }
                                Text((item.ready.from_cursor==nil ? "全量":"增量")+" · "+String(item.ready.through_cursor)+" · "+agentBytes(Int64(item.ready.bytes))).font(.caption).foregroundStyle(.secondary)
                                Text("范围 "+String(item.ready.scope_sha256.prefix(8))).font(.caption2).foregroundStyle(.secondary)
                            }
                        }.disabled(received || busy)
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
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"PC 游戏档案"))
        .disabled(busy && prepared==nil)
        .task {await reload();if !bookmark.isEmpty {await scan(bookmark)}}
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
