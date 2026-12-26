import SwiftUI
import PhotosUI
import Vision
import CryptoKit

struct AccountPanel:View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.gameAutomaticRefreshAllowed) private var automaticAllowed
    @State private var profile:BrowserProfile
    let base:URL?
    let key:String
    let viewer:GamePublicRunner.Viewer
    let ledgerIsCurrent:()->Bool
    let save:(BrowserProfile)->Bool
    @State private var web:Bool
    @State private var nickname:String
    @State private var region:String
    @State private var player:String
    @State private var photo:PhotosPickerItem?
    @State private var message=""
    @State private var editingGame:Candidate?
    @State private var search=""
    @State private var timeFilter: AccountLibraryOverview.TimeFilter = .all
    private var searchTerm: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var filtering: Bool { !searchTerm.isEmpty || timeFilter != .all }
    @State private var confirm=false
    @State private var plan:AccountImport?
    @State private var comparison=0
    @State private var profileGeneration = UUID()
    @State private var compareFailed=false

    init(profile:BrowserProfile,base:URL?,key:String,startWeb:Bool,viewer:GamePublicRunner.Viewer,isCurrent:@escaping ()->Bool,save:@escaping (BrowserProfile)->Bool) {
        self.viewer=viewer;self.base=base;self.key=key;self.ledgerIsCurrent=isCurrent;self.save=save
        _profile=State(initialValue:profile)
        _nickname=State(initialValue:profile.nickname ?? "")
        _region=State(initialValue:profile.declaredRegion ?? "")
        _player=State(initialValue:profile.externalID ?? "")
        _web=State(initialValue:startWeb)
    }
    private var needsID:Bool {profile.site == .psn || profile.site == .xbox}
    private var filtered:[Candidate] {
        AccountLibraryQuery.filtered(profile.library,search:search,time:timeFilter)
    }
    @discardableResult private func accept(_ value:BrowserProfile,compare:Bool=true) -> Bool {
        guard value.id == profile.id,save(value) else {message="保存失败，请重新进入账号页。";return false}
        profile=value
        profileGeneration = UUID()
        if compare {plan=nil;comparison+=1}
        return true
    }
    private func details() {
        var copy=profile
        copy.nickname=String(nickname.trimmingCharacters(in:.whitespacesAndNewlines).prefix(40))
        copy.declaredRegion=BrowserProfile.regions.contains(region) ? region:nil
        if needsID && copy.externalID==nil {
            guard let id=profile.site.publicPlayer(player) else {message="请输入有效的玩家 ID 或个人主页链接";return}
            copy.externalID=id
        }
        if accept(copy) {message="资料已保存到此 iPhone。"}
    }
    private func openWeb() {
        if needsID && profile.externalID==nil {
            guard let owner=profile.site.publicPlayer(player) else {message="请输入有效玩家 ID 或个人主页链接。";return}
            var copy=profile;copy.externalID=owner
            guard accept(copy) else {return}
        }
        web=true
    }
    private var canReadPublic:Bool {base==nil && profile.hasPublicRefresh}
    private func refreshAccount() {
        if canReadPublic {lookup=profile.externalID}
        else {openWeb()}
    }
    @State private var lookup:String?
    @State private var publicAssociation:String?
    @State private var askPublicAssociation=false
    @ViewBuilder private var publicLookup:some View {
        if base==nil && profile.externalID==nil && (profile.site == .gog || profile.site == .steam) {
            Section {
                TextField(profile.site == .gog ? "GOG 用户名或公开主页链接":"SteamID64 或 Steam 社区资料链接",text:$player)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                if lookup != nil {
                    HStack {ProgressView();Text("正在检查公开游戏…");Spacer();Button("停止"){lookup=nil;publicAssociation=nil}}
                } else {
                    Button("读取公开游戏") {
                        guard let owner=(profile.site == .gog ? GOGPublic.username(player):LibrarySite.steam.publicPlayer(player)) else {
                            message=profile.site == .gog ? "请输入 GOG 用户名或 https://www.gog.com/u/ 下的公开主页链接。":"请填写 17 位 SteamID64，或粘贴 Steam 社区玩家资料链接。";return
                        }
                        message=""
                        if !profile.library.isEmpty {
                            publicAssociation=owner;askPublicAssociation=true
                        } else {lookup=owner}
                    }.disabled(player.isEmpty)
                }
            } header: {Text("公开资料")}
        }
    }
    @MainActor private func checkPublic() async {
        guard let owner=lookup else {return}
        guard !Task.isCancelled,scene == .active,ledgerIsCurrent() else {
            lookup=nil;publicAssociation=nil
            message="账号或页面已变化，请重新核对。"
            return
        }
        let generation = profileGeneration
        defer {if !Task.isCancelled && lookup==owner {lookup=nil;publicAssociation=nil}}
        @MainActor func isCurrent() -> Bool {
            guard !Task.isCancelled, lookup == owner, scene == .active else { return false }
            guard profileGeneration == generation else {
                GameDiagnostics.shared.record(.accountChanged)
                message = "读取期间账号已修改，保留最新选择，请重新读取。"
                return false
            }
            return true
        }
        let result: AccountReading
        do {
            let original=profile.externalID
            guard original==owner || (original==nil && (profile.library.isEmpty || publicAssociation==owner)) else {throw LedgerError.identity}
            if profile.site == .gog {result=try await profile.publicGOGPreview(owner:owner)}
            else {result=try await profile.publicSteamPreview(owner:owner)}
        } catch let delay as GOGPublic.Delay {
            guard isCurrent() else {return}
            message=delay.localizedDescription
            return
        } catch {
            guard isCurrent() else {return}
            GameDiagnostics.shared.record(.accountReadFailed)
            if profile.externalID==owner {
                var copy=profile
                let reason=ProfileAccess.reason(for:error)
                copy.failed(reason,message:"本次公开读取失败，已有游戏和时长保留。")
                _=accept(copy)
            }
            message="未读取到匹配的公开游戏。请检查用户名、游戏可见性与网络后重试。"
            return
        }
        guard isCurrent() else { return }
        var copy = result.profile
        guard accept(copy) else { return }
        do {
            let plan=result.automaticPlan(existing:try LocalJournal.read())
            guard plan.conflicts == 0 else { throw LedgerError.invalid }
            if !plan.changes.isEmpty { _ = try LocalJournal.save(plan.rowsForSave()) }
            copy.acknowledge(plan)
            guard accept(copy) else {
                GameDiagnostics.shared.record(.accountImportFailed)
                message = "游戏库已更新，入库状态未保存。请重新进入账号页。"
                return
            }
            message = "本次读取 \(result.rows.count) 款 · 新增 \(plan.inserted) 款 · 更新 \(plan.updated) 款"
        } catch {
            GameDiagnostics.shared.record(.accountImportFailed)
            message = "已保存公开预览，游戏库写入未完成。请核对本机游戏或重试。"
        }
    }
    private var header:some View {
        Section {
            HStack(spacing:14) {
                PhotosPicker(selection:$photo,matching:.images) {
                    VStack {AccountBadge(profile:profile);Text("换头像").font(.caption)}
                }.buttonStyle(.borderless)
                VStack(alignment:.leading,spacing:4) {
                    Text(profile.display).font(.headline)
                    Text(profile.site.rawValue+" · "+profile.alias).font(.subheadline).foregroundStyle(.secondary)
                    Text(profile.status).font(.caption).foregroundStyle(profile.issue==nil ? Color.secondary : .orange)
                }
            }
            if let owner=profile.externalID {LabeledContent("玩家标识",value:owner)}
            if needsID && profile.externalID==nil {
                TextField(profile.site == .psn ? "PSN 在线 ID 或 PSNProfiles 链接" : "Xbox 玩家代号或主页链接",text:$player)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
            }
            TextField("为这个账号起个昵称",text:$nickname)
            Picker("账号地区（自填）",selection:$region) {
                Text("未提供").tag("")
                ForEach(BrowserProfile.regions,id:\.self){Text($0).tag($0)}
            }
            Button("保存昵称与资料") {details()}
            if profile.portrait != nil {
                Button("恢复默认头像") {var copy=profile;copy.portrait=nil;accept(copy)}
            }
        }
    }
    private var actions:some View {
        Section {
            if let date=profile.lastRead {LabeledContent("最近成功读取",value:date.formatted())}
            if let date=profile.lastAttempt,profile.issue != nil {LabeledContent("最近尝试",value:date.formatted())}
            if let date=profile.lastImport {LabeledContent("最近入库",value:date.formatted())}
            Button {refreshAccount()} label:{
                Label(canReadPublic ? "更新公开游戏与时长":(profile.site == .psn ? "读取公开奖杯与游戏" :
                    (profile.site == .nintendo ? "登录 Nintendo 并读取购买记录" : (profile.site == .gog ? "登录 GOG 读取购买库":"打开网页并更新"))),systemImage:"arrow.clockwise")
            }.disabled(lookup != nil)
            if canReadPublic && profile.site == .steam {
                Button {openWeb()} label:{Label("登录 Steam 读取私人游戏库",systemImage:"person.crop.circle.badge.checkmark")}.disabled(lookup != nil)
            }
            if base==nil && profile.hasPublicRefresh {
                Toggle("自动更新公开游戏",isOn:Binding(get:{profile.publicRefreshEnabled},set:{ enabled in
                    guard !enabled || (!profile.needsPublicIdentity && profile.accessIssue?.requiresConfirmation != true) else {return}
                    var copy=profile;copy.automatic=enabled;accept(copy)
                })).disabled(profile.needsPublicIdentity || profile.accessIssue?.requiresConfirmation == true)
                    .accessibilityIdentifier("account.public.automatic")
                if profile.needsPublicIdentity {
                    Label("GOG 尚未返回玩家编号，请手动更新公开游戏",systemImage:"person.crop.circle.badge.questionmark")
                        .foregroundStyle(.secondary).font(.subheadline)
                } else if profile.accessIssue?.requiresConfirmation == true {
                    Label("请先手动更新并核对玩家，再重新开启",systemImage:"lock.circle")
                        .foregroundStyle(.orange).font(.subheadline)
                } else if profile.publicRefreshEnabled {
                    GamePublicStatusLabel(account:profile).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            if profile.site.console && base==nil && !profile.library.isEmpty {
                manualEntry
            }
            if base==nil && !profile.library.isEmpty {
                Button("核对已选的 \(profile.checked.count) 款游戏") {reviewImport()}
                    .disabled(profile.checked.isEmpty)
            }
        } footer: {
            if profile.site == .psn {Text("打开网页时，玩家 ID 会发送给第三方 PSNProfiles。仅可读取其公开展示的数据。")}
            else if profile.site.console { Text("打开平台页面后读取可见游戏。无法读取的项目可从截图或手动核对。公开资料不是账号所有权证明。") }
        }
    }
    @AppStorage("playerGrid.v6") private var grid=true
    @State private var ordering="时长"
    @State private var manage=false
    @State private var retryArt = Date.distantPast
    @State private var batch=false
    @State private var matchingArt=false
    @State private var artMessage=""
    @State private var artGeneration=0
    @State private var consumedArtGeneration=0
    @State private var cataloguePaused=false
    @State private var manualArtwork=false
    @State private var automaticArtworkTicket=UUID()
    @Environment(\.scenePhase) private var scene
    @MainActor private func fillEpicArtwork() async {
        guard base==nil,profile.site == .epic,!web,scene == .active,!matchingArt,!cataloguePaused else {return}
        let force=artGeneration != consumedArtGeneration
        guard (automaticAllowed && profile.mayAutoMatchCatalogue) || force else {return}
        guard ledgerIsCurrent() else {artMessage="账号已变化，请重新进入。";return}
        consumedArtGeneration=artGeneration
        let candidates=profile.catalogueCandidates(force:force)
        guard !candidates.isEmpty else {return}
        let read=profile.lastRead
        let ticket=automaticArtworkTicket
        manualArtwork=force
        matchingArt=true
        var solved=0,failures=0
        var changed=false
        defer {matchingArt=false;manualArtwork=false;if changed {plan=nil;comparison+=1}}
        for (index,candidate) in candidates.enumerated() {
            guard !Task.isCancelled,!web,!cataloguePaused,scene == .active,profile.lastRead==read,
                  force || (automaticAllowed && ticket==automaticArtworkTicket) else {return}
            artMessage="自动匹配资料 \(index+1)/\(candidates.count) · 已匹配 \(solved)"
            do {
                let generation=profileGeneration
                let (id,image,native,name)=try await candidate.resolveEpicCatalogue()
                guard !Task.isCancelled,!web,!cataloguePaused,scene == .active,profile.lastRead==read,
                  force || (automaticAllowed && ticket==automaticArtworkTicket) else {return}
                guard generation==profileGeneration else {
                    artMessage="账号或选择已变化，请重新匹配。"
                    return
                }
                var copy=profile
                try copy.completeCatalogue(candidate,steamID:id,artwork:image,nativeArtwork:native,steamTitle:name)
                let artwork=copy.catalogueArtwork(existing:try LocalJournal.read(),product:candidate.id)
                guard accept(copy,compare:false) else {
                    GameDiagnostics.shared.record(.accountChanged)
                    artMessage="账号已变化，游戏库封面未改动。"
                    return
                }
                changed=true
                if !artwork.isEmpty {
                    do {_=try LocalJournal.save(artwork)}
                    catch {
                        GameDiagnostics.shared.record(.accountImportFailed)
                        artMessage="资料已保存到账号。请核对已选游戏，重试写入游戏库封面。"
                        return
                    }
                }
                failures=0
                if (id != nil && candidate.steamMetadataID==nil) || (name != nil && candidate.steamMetadataTitle==nil) || native != nil {solved+=1}
            }catch{
                if Task.isCancelled {return}
                failures+=1
                if failures>=3 {artMessage="匹配暂停（网络或保存不可用），已匹配 \(solved) 款。可重试。";return}
            }
            do {try await Task.sleep(for:.milliseconds(500))}catch{return}
        }
        artMessage="本次已匹配 \(solved) 款；待补资料可稍后重试。"
    }
    @State private var selectingGames=false
    @State private var selectedGame:Candidate?
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.horizontalSizeClass) private var widthClass
    private var showingGrid:Bool {grid && !textSize.isAccessibilitySize}
    private var results:[Candidate] {AccountLibraryQuery.ordered(filtered,by:ordering)}
    private func choose(_ game:Candidate) {
        var copy=profile;var ids=copy.checked
        if !ids.insert(game.id).inserted {ids.remove(game.id)}
        copy.selectedIDs=ids;accept(copy)
    }
    private var libraryControls:some View {
        VStack(spacing:PlayLogUI.small) {
            AccountLibraryToolbar(count:filtered.count,total:profile.library.filter(AccountLibraryOverview.included).count,
                                  search:$search,timeFilter:$timeFilter,ordering:$ordering,grid:$grid)
            HStack {
                Button(selectingGames ? "完成选择":"选择入库 · \(profile.checked.count)") {selectingGames.toggle()}
                Spacer()
                if !selectingGames && profile.site != .steam && profile.library.contains(where:{$0.cover.isEmpty}) {
                    Button {batch=true} label:{Label("批量补图",systemImage:"photo.stack")}
                }
                if selectingGames {
                    Button("全选当前结果") {
                        var copy=profile;copy.selectedIDs=copy.checked.union(filtered.map(\.id));accept(copy)
                    }
                    Button("清空") {var copy=profile;copy.selectedIDs=[];accept(copy)}
                }
            }.font(.caption.bold())
        }.buttonStyle(.borderless)
    }
    private var collection:some View {
        let items=results
        let longest=profile.library.filter(AccountLibraryOverview.included).compactMap(\.minutes).max() ?? 0
        let expanded=selectingGames || filtering
        let columnCount=GameShelfDensity.columns(grid:showingGrid,portrait:true,regular:widthClass == .regular,accessibility:textSize.isAccessibilitySize)
        let visible=expanded ? items : Array(items.prefix(showingGrid ? 2*columnCount : 5))
        let columns=Array(repeating:GridItem(.flexible(),spacing:PlayLogUI.tight),count:columnCount)
        return LazyVGrid(columns:columns,spacing:showingGrid ? PlayLogUI.tight:PlayLogUI.standard){
            ForEach(visible) { game in
                Button {
                    if selectingGames {choose(game)} else {selectedGame=game}
                } label:{
                    AccountGameTile(game:game,site:profile.site,grid:showingGrid,maxMinutes:longest,showAchievementBadge:!selectingGames)
                        .overlay(alignment:.topTrailing) {
                            if selectingGames {
                                Image(systemName:profile.checked.contains(game.id) ? "checkmark.circle.fill":"circle")
                                    .symbolRenderingMode(.palette).foregroundStyle(.white,profile.site.ink)
                                    .font(.title2).background(.black.opacity(0.55),in:Circle()).padding(5)
                            }
                        }.contentShape(Rectangle())
                }.buttonStyle(.plain).contextMenu {
                    Button(profile.checked.contains(game.id) ? "取消选择":"选择入库"){choose(game)}
                    if profile.site.console {Button("编辑"){editingGame=game}}
                }
            }
            if items.isEmpty {Text("没有匹配的游戏").font(.footnote).foregroundStyle(.secondary)}
        }
    }
    private func missingData(_ title:String,rows:[Candidate])->some View {
        NavigationLink {
            List(rows) {game in
                NavigationLink {
                    PlayerGamePage(profile:profile,game:game,local:base==nil) {candidate in
                        match([candidate.id:candidate.cover])
                    }
                } label:{
                    HStack(spacing:PlayLogUI.small) {
                        if !textSize.isAccessibilitySize {
                            game.artwork(profile.site,resolution:.thumbnail).frame(width:74,height:42)
                                .clipShape(.rect(cornerRadius:PlayLogUI.coverRadius)).accessibilityHidden(true)
                        }
                        VStack(alignment:.leading,spacing:PlayLogUI.tiny) {
                            Text(game.displayTitle).fixedSize(horizontal:false,vertical:true)
                            Text(game.id).font(.caption.monospaced()).foregroundStyle(.secondary)
                        }
                    }.padding(.vertical,2)
                }
            }.navigationTitle(title).navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
        } label:{LabeledContent(title,value:rows.count.formatted())}
        .disabled(rows.isEmpty)
    }
    private var dataCoverage:some View {
        let games=profile.library
        let total=games.count
        let nativeArt=games.filter{!$0.cover.isEmpty && (profile.site == .steam || GameImages.steamID($0.cover)==nil)}.count
        let derivedArt=games.filter{!$0.cover.isEmpty && profile.site != .steam && GameImages.steamID($0.cover) != nil}.count
        let times=games.filter{$0.minutes != nil}.count
        let achievements=games.filter{$0.earned != nil}.count
        return List {
            Section("读取覆盖范围") {
                LabeledContent("已保存条目",value:total.formatted())
                if let count=profile.count {LabeledContent("最近成功读取",value:count.formatted())}
                if let date=profile.lastRead {LabeledContent("读取时间",value:date.formatted())}
                LabeledContent("时长",value:"\(times) / \(total)")
                LabeledContent(profile.site == .psn ? "奖杯":"成就",value:"\(achievements) / \(total)")
                LabeledContent("平台封面地址",value:nativeArt.formatted())
                if profile.site == .steam {Text("无原始地址时可按 Steam AppID 尝试公共封面。").font(.caption)}
                else {LabeledContent("匹配的 Steam 封面地址",value:derivedArt.formatted())}
            }
            Section("待核对") {
                missingData("未提供时长",rows:games.filter{$0.minutes==nil})
                missingData("未提供成就",rows:games.filter{$0.earned==nil || $0.total==nil})
                missingData("缺少封面",rows:games.filter{$0.cover.isEmpty && (profile.site != .steam || Int($0.appId)==nil)})
            }
            if profile.site == .epic {
                Section("Epic 订单商品") {
                    LabeledContent("明确为游戏",value:games.filter{$0.productKind=="game"}.count.formatted())
                    LabeledContent("明确为 DLC",value:games.filter{$0.productKind=="dlc"}.count.formatted())
                    LabeledContent("其他商品",value:games.filter{$0.productKind=="other"}.count.formatted())
                    LabeledContent("类型未提供",value:games.filter{$0.productKind==nil}.count.formatted())
                    LabeledContent("已匹配公共资料",value:games.filter{$0.steamMetadataID != nil}.count.formatted())
                    Text("订单不代表完整授权库。Steam 公共资料不提供 Epic 的拥有权、时长或成就。").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("数据来源") {
                Text(profile.site.hint)
                Text("数字表示本机已保存的字段覆盖范围，不是平台总数；有封面地址也不保证图片下载成功。").font(.caption).foregroundStyle(.secondary)
            }
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"资料覆盖"))
    }

    private var dashboard:some View {
        let overview=AccountLibraryOverview(profile.library)
        return ScrollView {
            LazyVStack(alignment:.leading,spacing:PlayLogUI.standard) {
                PlayerBanner(profile)
                if base == nil { importSummary }
                if !profile.library.isEmpty {
                    NavigationLink {dataCoverage} label:{
                        PlayLogDisclosureRow(title:"资料覆盖与缺失项",symbol:"chart.bar.xaxis")
                    }.buttonStyle(.plain)
                }
                HStack {
                    Text(profile.readStatus).font(.caption.bold()).foregroundStyle(profile.issue==nil ? Color.secondary : .orange)
                    Spacer()
                    Button { retryArt = Date();cataloguePaused=false;artGeneration+=1 } label: {
                        Label(profile.site == .epic && base==nil ? "匹配公开资料":"重试图片",systemImage:"arrow.clockwise")
                            .font(.caption).frame(minHeight:PlayLogUI.touchTarget)
                    }.disabled(matchingArt)
                }
                if !artMessage.isEmpty {
                    HStack(alignment:.top) {
                        if matchingArt {ProgressView()}
                        Text(artMessage).font(.caption).foregroundStyle(.secondary)
                        Spacer(minLength:4)
                        if matchingArt && !cataloguePaused {Button("暂停"){cataloguePaused=true;artMessage="已暂停；可继续匹配。"}.font(.caption)}
                        else if cataloguePaused {Button("继续"){cataloguePaused=false;artGeneration+=1}.font(.caption)}
                        else if profile.site == .epic {Button("重试"){artGeneration+=1}.font(.caption)}
                    }
                }
                if lookup != nil {HStack {ProgressView();Text("正在读取公开游戏库");Spacer();Button("停止"){lookup=nil;publicAssociation=nil}}.font(.caption)}
                if !message.isEmpty {Text(message).font(.footnote).foregroundStyle(.secondary)}
                if let issue=profile.issue {Label(issue,systemImage:"exclamationmark.triangle").font(.caption).foregroundStyle(.orange)}
                HStack {
                    Button {refreshAccount()} label:{Label(lookup != nil ? "更新中…":(profile.issue != nil ? "重试":(canReadPublic ? "更新数据":(profile.accessIssue == .signIn ? "重新登录":"更新"))),systemImage:"arrow.clockwise").frame(maxWidth:.infinity)}
                        .disabled(lookup != nil)
                        .buttonStyle(.borderedProminent)
                    Button {manage=true} label:{Label("管理",systemImage:"slider.horizontal.3").frame(maxWidth:.infinity)}
                        .buttonStyle(.bordered).accessibilityIdentifier("account.manage")
                    if profile.site.console {
                        Button {editingGame=Candidate(title:"",appId:"",cover:"")} label:{Image(systemName:"text.viewfinder")}.accessibilityLabel("截图或补录")
                    }
                }
                if profile.site == .steam && profile.issue != nil {
                    Button {openWeb()} label:{Label("通过 Steam 登录更新",systemImage:"person.crop.circle.badge.checkmark")}
                        .disabled(lookup != nil)
                }
                if profile.site == .psn {Text("更新会将此 ID 发送给第三方 PSNProfiles。").font(.caption).foregroundStyle(.secondary)}
                let extras=profile.library.filter{$0.productKind=="dlc" || $0.productKind=="other"}
                if !extras.isEmpty {
                    NavigationLink {
                        List(extras) { game in
                            NavigationLink {
                                PlayerGamePage(profile:profile,game:game,local:base==nil) {candidate in
                                    match([candidate.id:candidate.cover])
                                }
                            } label:{
                                HStack {
                                    game.artwork(profile.site).frame(width:80,height:45).clipShape(.rect(cornerRadius:PlayLogUI.coverRadius))
                                    Text(game.displayTitle)
                                    Spacer()
                                    Text(game.productKind=="dlc" ? "DLC":"其他").font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"扩展与其他商品"))
                    } label:{PlayLogDisclosureRow(title:"扩展与其他商品",symbol:"square.on.square",detail:"\(extras.count) 项")}.buttonStyle(.plain)
                }
                libraryControls
                collection
                if !filtering && !selectingGames && !overview.games.isEmpty {
                    NavigationLink {
                        AccountFullLibraryPage(profile:$profile,grid:$grid,local:base==nil,update:{candidate in
                            match([candidate.id:candidate.cover])
                        })
                    } label:{
                        PlayLogDisclosureRow(title:"全部游戏",symbol:"square.grid.2x2",detail:"\(overview.games.count) 款")
                    }.buttonStyle(.plain).accessibilityIdentifier("account.games.expand")
                }
                if !overview.games.isEmpty && !filtering && !selectingGames {
                    Text("游戏卡片中的条形表示相对本账号最长的已知平台时长。")
                        .font(.caption2).foregroundStyle(.secondary)
                    AccountTimeDistribution(overview: overview)
                    AccountAchievementSummary(overview: overview, site: profile.site)
                    NavigationLink {
                        AccountAchievementList(profile: profile, local: base == nil, update: { candidate in
                            match([candidate.id:candidate.cover])
                        })
                    } label: {
                        PlayLogDisclosureRow(title:profile.site == .psn ? "全部游戏奖杯进度":"全部游戏成就进度",symbol:"trophy")
                    }.buttonStyle(.plain).accessibilityIdentifier("account.achievements.all")
                }
            }.padding(.horizontal,PlayLogUI.pageMargin).padding(.bottom,PlayLogUI.section)
        }.modifier(PlayLogPageSurface()).environment(\.artworkRetry,retryArt)
        .safeAreaInset(edge:.bottom) {
            if base==nil && selectingGames {
                Button("加入或更新到游戏库 · \(profile.checked.count)") {reviewImport()}
                    .buttonStyle(.borderedProminent).disabled(profile.checked.isEmpty)
                    .frame(maxWidth:.infinity).padding(10).background(.ultraThinMaterial)
            }
        }
    }
    @ViewBuilder private var importSummary:some View {
        if let plan {
            if !plan.changes.isEmpty || plan.conflicts>0 {
                ImportSummary(plan:plan,selected:profile.checked.count,site:profile.site,review:reviewImport)
            } else {
                Label("已选游戏无需更新",systemImage:"checkmark.circle")
                    .font(.caption).foregroundStyle(.secondary).accessibilityIdentifier("account.synced")
            }
        } else if compareFailed {
            Button("本机游戏库暂不可读取，点此重试") {comparison+=1}
        } else { ProgressView("正在核对游戏库") }
    }
    @MainActor private func compareLibrary() async {
        guard base==nil,!profile.library.isEmpty else {return}
        let snapshot=profile, generation=comparison
        compareFailed=false
        do {
            let value=try await Task.detached(priority:.userInitiated) {
                snapshot.importPlan(existing:try LocalJournal.read())
            }.value
            guard !Task.isCancelled,generation==comparison else {return}
            plan=value
        } catch {
            guard !Task.isCancelled,generation==comparison else {return}
            compareFailed=true
        }
    }
    private func reviewImport() {
        guard let plan else {comparison+=1;return}
        if plan.conflicts>0 {message="本机有重复或冲突的商品标识，已停止写入。";return}
        if plan.changes.isEmpty {message="已选游戏都已保存，无需重复入库。";return}
        confirm=true
    }
    private func commitImport(onlyArt:Bool) {
        guard base==nil,let plan,plan.conflicts==0 else {return}
        do {
            guard ledgerIsCurrent() else {
                GameDiagnostics.shared.record(.accountChanged)
                message="账号已变化，游戏库未写入。请重新进入账号后核对。"
                self.plan=nil
                return
            }
            let current=profile.importPlan(existing:try LocalJournal.read())
            guard current==plan else {
                self.plan=current
                message="本机游戏库已变化，请重新核对。"
                return
            }
            let rows=onlyArt ? current.artworkOnly : current.rowsForSave()
            guard !rows.isEmpty else {return}
            _=try LocalJournal.save(rows)
            var copy=profile;copy.acknowledge(current,onlyArt:onlyArt)
            if accept(copy) {
                message=onlyArt ? "已更新 \(rows.count) 张封面，其他数据保持原样。" : "已保存 \(rows.count) 款，其他账号没有改动。"
                selectingGames=false
            } else {
                message="游戏已写入，入库时间未能保存。请重新进入账号。"
                self.plan=nil;comparison+=1
            }
        } catch {message="写入游戏库失败，账号预览已保留。"}
    }
    private func match(_ art:[String:String])->Bool {
        var copy=profile
        do {
            guard art.values.allSatisfy({GameImages.steamID($0) != nil}) else {throw LedgerError.invalid}
            try copy.matchCovers(art)
            guard accept(copy) else {return false}
            message=base==nil ? "封面已保存到账号。核对入库后可单独更新已选游戏的封面。" : "封面已保存到此设备的账号预览。"
            return true
        } catch {message="无法保存所选封面。";return false}
    }
    private var manualEntry:some View {
        Button {editingGame=Candidate(title:"",appId:"",cover:"")} label:{
            Label("从截图识别或手动补充",systemImage:"text.viewfinder")
        }.disabled(needsID && profile.externalID==nil).accessibilityIdentifier("account.manual")
    }

    private var management:some View {
        List {
            header.disabled(lookup != nil)
            publicLookup
            if !message.isEmpty {Text(message).font(.footnote)}
            actions
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"管理账号"))
    }

    private var emptyAccount:some View {
        List {
            Section {
                PlayerBanner(profile).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
            }
            if needsID && profile.externalID==nil {
                Section("玩家标识") {
                    TextField(profile.site == .psn ? "PSN 在线 ID 或主页链接":"Xbox 玩家代号或主页链接",text:$player)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                }
            }
            if profile.site.console && base==nil {Section {manualEntry}}
            publicLookup
            if !message.isEmpty {Text(message).font(.footnote)}
            actions
            NavigationLink {management} label:{Label("管理账号",systemImage:"slider.horizontal.3")}
                .accessibilityIdentifier("account.manage")
        }.modifier(PlayLogListChrome())
    }

    var body:some View {
        Group {
            if profile.library.isEmpty {emptyAccount}
            else {dashboard}
        }.modifier(PlayLogPageChrome(title:profile.alias))
        .navigationDestination(isPresented:$manage) {management}
        .navigationDestination(isPresented:Binding(get:{selectedGame != nil},set:{if !$0 {selectedGame=nil}})) {
            if let game=selectedGame {
                PlayerGamePage(profile:profile,game:game,local:base==nil) { candidate in
                    match([candidate.id:candidate.cover])
                }.toolbar(.hidden,for:.tabBar)
            }
        }
        .fullScreenCover(isPresented:$web) {
            LoginSheet(profile:profile,base:base,key:key,isCurrent:ledgerIsCurrent,save:{accept($0)}).id(profile.id)
        }
        .sheet(isPresented:$batch) {
            CoverBatch(games:profile.library.filter{$0.cover.isEmpty}) {art in
                let missing=Set(profile.library.filter{$0.cover.isEmpty}.map(\.id))
                return match(art.filter{missing.contains($0.key)})
            }
        }
        .sheet(item:$editingGame) { game in
            ConsoleEntry(game:game,site:profile.site) { entry in
                var copy=profile
                do { try copy.receive([entry]);return accept(copy) }
                catch {return false}
            }
        }
        .alert("关联已有 \(profile.site.rawValue) 账号？",isPresented:$askPublicAssociation) {
            Button("确认是同一个玩家") {lookup=publicAssociation}
            Button("取消",role:.cancel){publicAssociation=nil}
        } message:{Text("将按平台游戏 ID 补充此账号已有游戏和公开时长。不同玩家请新建账号；不会清空历史记录。")}
        .alert("更新 \(profile.alias) 的本机游戏库？",isPresented:$confirm) {
            Button("保存已选变更") {commitImport(onlyArt:false)}
            if let plan,plan.covers>0 {
                Button("仅更新 \(plan.covers) 张封面") {commitImport(onlyArt:true)}
            }
            Button("取消",role:.cancel){}
        } message:{ Text((plan?.summary ?? "")+"。不删除旧游戏，不改动游玩场次。") }
        .task(id:comparison) {await compareLibrary()}
        .task(id:[String(web),String(artGeneration),String(cataloguePaused),automaticArtworkTicket.uuidString,String(describing:scene),profile.lastRead.map{String($0.timeIntervalSince1970)} ?? ""]) {
            while matchingArt && !Task.isCancelled {
                do {try await Task.sleep(for:.milliseconds(100))}catch{return}
            }
            guard !Task.isCancelled else {return}
            await fillEpicArtwork()
        }
        .onChange(of:automaticAllowed) { _,allowed in
            if !manualArtwork {
                automaticArtworkTicket=UUID()
                if !allowed && matchingArt {artMessage="自动检查已暂停，已保存的匹配保留。"}
            }
        }
        .task(id:lookup) {await checkPublic()}
        .onChange(of: scene) { _, phase in
            if phase == .active && base==nil {
                GamePublicRunner.shared.register(viewer,editing:true)
                if !ledgerIsCurrent() {message="另一窗口已更新账号。请返回重新进入，原记录保留。"}
            } else {GamePublicRunner.shared.unregister(viewer)}
            if phase != .active && lookup != nil {
                lookup = nil
                publicAssociation = nil
                message = "已暂停公开读取，可重新更新。"
            }
        }
        .task(id:photo) {
            guard let photo else {return}
            do {
                guard let data=try await photo.loadTransferable(type:Data.self),data.count<=20_000_000,
                      let image=UIImage(data:data),!Task.isCancelled else {throw LedgerError.invalid}
                let size=CGSize(width:96,height:96)
                let picture=UIGraphicsImageRenderer(size:size).image { _ in image.draw(in:CGRect(origin:.zero,size:size)) }
                var copy=profile;copy.portrait=picture.jpegData(compressionQuality:0.8)
                accept(copy)
            } catch {message="请换用小于 20 MB 的照片。"}
        }
    }
}

private struct ConsoleEntry:View {
    @Environment(\.dismiss) private var dismiss
    let game:Candidate
    let site:LibrarySite
    let submit:(Candidate)->Bool
    @State private var title=""
    @State private var minutes=""
    @State private var earned=""
    @State private var total=""
    @State private var image:PhotosPickerItem?
    @State private var lines:[String]=[]
    @State private var error=""
    @State private var scanning=false

    private static func recognize(_ data:Data) async throws -> [String] {
        let request=VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages=["zh-Hans","en-US","ja-JP"]
        try VNImageRequestHandler(data:data,options:[:]).perform([request])
        return (request.results ?? []).prefix(100).compactMap{$0.topCandidates(1).first?.string}
    }
    private func save() {
        let name=title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !name.isEmpty, [minutes,earned,total].allSatisfy({$0.isEmpty || Int($0) != nil}) else {error="请核对游戏名和数字";return}
        let digest=SHA256.hash(data:Data(name.lowercased().utf8)).map{String(format:"%02x",$0)}.joined()
        let updated=Candidate(title:name,appId:game.id.isEmpty ? "manual-"+digest:game.id,cover:game.cover,
                              minutes:Int(minutes),earned:Int(earned),total:Int(total))
        guard updated.valid,submit(updated) else { error="无法保存，请检查数据和已解锁数量。";return }
        dismiss()
    }
    var body:some View {
        NavigationStack {
            Form {
                Section {
                    PhotosPicker(selection:$image,matching:.images) {Label("选取游戏或成就截图",systemImage:"photo")}
                    if scanning {ProgressView()}
                    ForEach(Array(lines.enumerated()),id:\.offset) { _,line in
                        Button(line) {
                            if let range=line.range(of:#"\d+\s*/\s*\d+"#,options:.regularExpression),site != .nintendo {
                                let parts=line[range].replacingOccurrences(of:" ",with:"").split(separator:"/")
                                earned=String(parts[0]);total=String(parts[1])
                            } else {title=line}
                        }
                    }
                } footer:{Text("截图只在本机识别。点游戏名或 12/30 形式的进度填入下方，核对后保存。")}
                Section("核对数据") {
                    TextField("游戏名称",text:$title).accessibilityIdentifier("console.title")
                    TextField("累计分钟（可选）",text:$minutes).keyboardType(.numberPad)
                    if site != .nintendo {
                        TextField(site == .psn ? "已获得奖杯":"已解锁成就",text:$earned).keyboardType(.numberPad)
                        TextField("总数",text:$total).keyboardType(.numberPad)
                    }
                    if !error.isEmpty {Text(error).foregroundStyle(.orange)}
                }
            }.navigationTitle(site.rawValue).toolbar {
                ToolbarItem(placement:.cancellationAction) {Button("取消"){dismiss()}}
                ToolbarItem(placement:.confirmationAction) {Button("保存"){save()}.accessibilityIdentifier("console.save")}
            }.onAppear {
                title=game.title;minutes=game.minutes.map(String.init) ?? ""
                earned=game.earned.map(String.init) ?? "";total=game.total.map(String.init) ?? ""
            }.task(id:image) {
                guard let image else {return}
                scanning=true;defer {scanning=false}
                do {
                    guard let data=try await image.loadTransferable(type:Data.self),data.count<=20_000_000 else {throw LedgerError.invalid}
                    let result=try await Self.recognize(data)
                    guard !Task.isCancelled else {return}
                    lines=result;error=result.isEmpty ? "未识别到文字，可手动填写。" : ""
                } catch {self.error="图片无法读取，请换一张截图。"}
            }
        }
    }
}

struct ImportSummary:View {
    let plan:AccountImport
    let selected:Int
    let site:LibrarySite
    let review:()->Void
    @Environment(\.dynamicTypeSize) private var type
    private func metric(_ title:String,_ value:Int)->some View {
        VStack(alignment:.leading,spacing:3) {
            Text(value.formatted()).font(.title3.bold().monospacedDigit())
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Label("本机游戏库",systemImage:"books.vertical.fill").font(.subheadline.bold())
                Spacer()
                Text("已选 \(selected)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            let layout=type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment:.leading)) : AnyLayout(HStackLayout())
            layout {
                metric("已入库",plan.saved)
                metric("待新增",plan.inserted)
                metric("待更新",plan.updated)
            }
            if plan.conflicts>0 {
                Label("\(plan.conflicts) 项标识冲突，已暂停写入",systemImage:"exclamationmark.triangle").foregroundStyle(.orange).font(.footnote)
            } else if !plan.changes.isEmpty {
                Button(action:review) {
                    Label(plan.covers>0 ? "核对入库 · 含 \(plan.covers) 张新封面" : "核对入库",systemImage:"tray.and.arrow.down")
                        .font(.subheadline.bold()).frame(maxWidth:.infinity)
                }.buttonStyle(.borderedProminent).tint(site.ink).accessibilityIdentifier("account.review")
            } else {
                Text(selected==0 ? "选择游戏后可以核对入库。" : "已选游戏无需更新").font(.footnote).accessibilityIdentifier("account.synced").foregroundStyle(.secondary)
            }
        }.padding(15).background(site.ink.opacity(0.08),in:.rect(cornerRadius:16))
    }
}
