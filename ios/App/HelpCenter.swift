import SwiftUI

// Both levels use the root NavigationPath, including interactive back.
enum GameSettingsRoute: Hashable { case help, diagnostics }

struct PlayLogSettingsHelp: View {
    var body: some View {
        List {
            GameSwitcherButton()
            NavigationLink(value: GameSettingsRoute.help) {
                Label("帮助与常见问题",systemImage:"questionmark.circle")
            }.accessibilityIdentifier("settings.help")
            NavigationLink(value: GameSettingsRoute.diagnostics) {
                Label("诊断日志", systemImage: "waveform.path.ecg")
            }.accessibilityIdentifier("settings.diagnostics")
        }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"设置"))
    }
}

enum GameHelpRoute: Hashable {
    case capabilities
    case article(String, question:Int?)
}

struct GameHelpTopic: Identifiable {
    let id:String
    let title:String
    let symbol:String
    let questions:[(String,String)]

    func matches(_ query:String) -> [Int] {
        let terms=query.split(whereSeparator:\.isWhitespace)
        return questions.indices.filter { index in
            let text=title+" "+questions[index].0+" "+questions[index].1
            return terms.allSatisfy {text.localizedCaseInsensitiveContains(String($0))}
        }
    }

    static let all:[Self]=[
        Self(id:"account",title:"账号与授权",symbol:"person.crop.circle",questions:[
            ("账号登录会自动更新吗？","已确认身份并获得授权后会尝试读取；平台登录失效或限制读取时需要重新登录。每个账号独立保留上次成功的记录。"),
            ("公开资料与私有游戏库有什么区别？","公开分享内容不证明账号归属，也可能不包含私有游戏、时长或成就。Steam 的商店地区也与社区资料隐私独立。"),
            ("资料昵称会改变游戏归属吗？","不会。不同玩家应单独添加账号；不要把不同玩家的游戏合并。"),
            ("Epic 为什么只显示部分游戏？","当前订单读取是可见购买与领取记录，不是已验证的完整授权库；订单也可能包含扩展内容。"),
            ("自动检查会增加游戏或游玩记录吗？","Steam 和 GOG 需在各自账号中开启。游戏在前台时，通常每 30 分钟核对一次公开资料，只更新已入库且勾选的商品。未见过的商品保留在账号预览，累计时长不会生成场次。"),
            ("为什么自动更新暂停了？","连接暂时失败会在 5 分钟后尝试。登录失效、公开内容受限或身份变化时，请先在账号页手动核对，再自行开启自动更新。临时暂停自动检查会保留各账号开关。"),
            ("公开时长比本机短怎么办？","自动检查保留原时长。确认平台确实修正了累计值后，可在该账号中手动更新公开资料。"),
            ("恢复的账号会自动查询吗？","新恢复或身份变化的账号需在本机重新确认。恢复 Epic 订单后，可选择“匹配公开资料”查询已选游戏的公开资料，或在本机重新读取账号。")
        ]),
        Self(id:"backup",title:"导入与备份",symbol:"square.and.arrow.down",questions:[
            ("支持导入什么？","通过同步与备份选择相应的 PlayLog 个人档案文件或互传文件，不接收其他应用的通用存档格式。小程序在小程序页面导入。"),
            ("重复导入会覆盖数据吗？","导入先核对文件、身份及差异；系统保留独立账号和原始场次，不应把错误或不完整读取当作删除。恢复前请预览并确认影响。"),
            ("怎样保留数据？","先导出可读取的个人档案并检查备份，再执行升级、移除账号或恢复操作。"),
            ("不同备份包含哪些内容？","个人档案备份保存进度、评分、收藏、笔记、挑战和智能列表，不包含账号凭据、平台授权或游玩场次。本机游戏库与场次需要单独导出，恢复前切回本机。"),
            ("换机怎样恢复电脑记录？","先恢复本机游戏库与场次，再在同步与备份中的 PC 游戏档案恢复兼容场次回执和 PC 档案。回执可避免重复生成已删除的兼容场次。周目需从对应游戏单独恢复，原始交换包请留存。"),
            ("导入来源为什么不显示国区？","账号地区与商店报价地区不同。可在账号资料中自行标注地区，未提供的显示未知；昵称不会被推断为地区。成功入库时间仅显示已记录的成功时间，不用尝试时间代替。"),
            ("文件放在哪里？","通过文件选择器保存到我的 iPhone、iCloud 云盘或已接入的网盘；手动导出的文件需要自行更新。"),
            ("PC 增量包提示缺少前序怎么办？","先核对来源设备和档案，再按顺序补齐前面的交换包。同一批次存在冲突时，请保留所有原件，在单独的目录核对后再接收。")
        ]),
        Self(id:"cover",title:"封面与缺失资料",symbol:"photo.stack",questions:[
            ("封面为什么缺失？","游戏平台可能未提供封面，或元数据尚未匹配、链接无法访问。图片可重试；错误匹配应手动核对而不是强行关联。"),
            ("时长与成就显示横线是什么意思？","表示未获得可验证的数据，不是零。资料覆盖页可查看哪些条目缺失。"),
            ("怎样区分同名游戏？","在账号游戏库搜索完整商品 ID，再核对标题和版本。缺少商品 ID 且同名记录对应多个版本时，详情不会把它归到其中一款。")
        ]),
        Self(id:"timeline",title:"足迹与统计",symbol:"chart.bar.xaxis",questions:[
            ("为什么累计平台时长不出现在足迹？","足迹只显示已记录的真实游玩区间，不根据累计时长倒推出启动或结束时间。跨午夜场次会在相交日期显示。"),
            ("成就日期是什么意思？","已同步的 Steam 解锁时间来自平台；手动记录显示对应场次结束时间，不声称真实解锁。平台未提供的时间保持未知。"),
            ("设备与平台统计为什么不一样？","入库版本按账号和作品去重；设备只统计实际游玩记录。不同设备或平台同时游玩时，全局时长取区间并集，分组时长可能相加更大。"),
            ("地区筛选会改变账号归属吗？","收藏与提醒中的地区仅筛选报价和提醒，不改变游戏归属或账号地区。")
        ]),
        Self(id:"sync",title:"连接与排障",symbol:"wrench.and.screwdriver",questions:[
            ("更新失败怎么办？","检查网络、账号隐私、授权是否过期及商店地区，然后重试。应用应保留上次成功的数据。"),
            ("如何排查同步失败？","在设置的诊断日志中查看本次运行的事件。遇到档案身份或历史变化，请先保留本机数据、核对原服务器和备份，再决定是否重连。目录接收中断可在跨设备同步中重新核对。"),
            ("商店列表与游戏库一样吗？","商店为地区公开商品列表；个人游戏库是账号已读取资料，两者应分别验证。"),
            ("两台设备怎样轮流传送变化？","在跨设备同步中打开“双向增量交换”。第一台预览首包并保存，第二台核对编号后接收，再导出回包交给第一台。没有变化也可以回包。双方均需支持此功能。旧设备仍用单次传输。"),
            ("交换时两台设备都改了同一条记录怎么办？","接收预览会列出分歧。保留本机版本后，再回包给对方选择。只想添加新项目时勾选“只接收新增”。要结束交换，请在两台设备分别结束，另行保管或清理已导出的文件。"),
            ("两台设备如何开启加密云同步？","支持云同步的宿主需要先完成一轮手动往返。确认双方显示同一交换编号后，再从应用切换器进入“加密云同步”单独授权。仅同步已配对的本机游戏档案。"),
            ("云同步因冲突暂停怎么办？","先保留两端档案和云端文件，再用双向增量交换预览对方的包。发现删除或两端同时修改时，自动接收会暂停。请在确认内容后手动恢复或重新配对，必要时重新授权。"),
            ("怎样保护双向交换的文件？","支持加密的版本默认导出 .gamerelay。密码至少 12 个字符，最多 1024 个 UTF-8 字节。只通过其他渠道告知对方。应用不保存密码，忘记后可请发送方重新导出上一包。普通 JSON、已授权的目录快照和系统已保存的旧文件不受此密码保护。"),
            ("交换文件丢失、保存取消或顺序不对怎么办？","请发送方重新导出上一包。等待回复期间，重新导出的内容不会包含后来编辑的记录。不要跳过轮次，也不要手改文件。若无法核对，请保留两端档案后结束交换并重新开始。"),
            ("自动接收为何没有补回已删除的内容？","为保留本机删除操作，自动接收会略过曾经缺失又再次出现的记录。需要找回时，在对应设备选择“预览并补回缺项”，核对来源后再确认。"),
            ("接收中断后怎样继续？","在跨设备同步中选择“重新核对并继续”。已记下进度的步骤不会重复写入。撤销配对后需要重新确认单次接收，不会恢复自动接收。"),
            ("怎样使用原生悬浮导航？","iOS 26 及以后采用系统 Liquid Glass；旧版系统遵循原生外观。一级导航常驻，进入详情或管理页面隐藏。"),
            ("同步目录中的文件已变化怎么办？","先单独导出本机档案，保留目录中的各个版本。确认其他设备已写入的内容，再选择空文件夹同步。不要直接替换来源不明的文件。")
        ]),
    ]
}

struct PlayLogHelpCenter: View {
    @State private var query=""
    var body: some View {
        let term=query.trimmingCharacters(in:.whitespacesAndNewlines)
        List {
            if term.isEmpty {
                NavigationLink(value:GameHelpRoute.capabilities) {
                    Label("各平台数据支持",systemImage:"gamecontroller")
                }.accessibilityIdentifier("help.capabilities")
                ForEach(GameHelpTopic.all) { topic in
                    NavigationLink(value:GameHelpRoute.article(topic.id,question:nil)) {
                        Label(topic.title,systemImage:topic.symbol)
                    }.accessibilityIdentifier("help."+topic.id)
                }
            } else {
                ForEach(GameHelpTopic.all) { topic in
                    let matches=topic.matches(term)
                    if !matches.isEmpty {
                        Section(topic.title) {
                            ForEach(matches,id:\.self) { index in
                                NavigationLink(value:GameHelpRoute.article(topic.id,question:index)) {
                                    Text(topic.questions[index].0).fixedSize(horizontal:false,vertical:true)
                                }
                            }
                        }
                    }
                }
                if GameHelpTopic.all.allSatisfy({$0.matches(term).isEmpty}) {
                    ContentUnavailableView.search(text:term)
                }
            }
        }.searchable(text:$query,prompt:"搜索问题或答案")
         .modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:"帮助与常见问题"))
    }
}

struct GameHelpDestination: View {
    let route:GameHelpRoute
    @State private var expanded=false

    var body: some View {
        switch route {
        case .capabilities:
            PlatformCapabilitiesPage()
        case let .article(key,question):
            if let topic=GameHelpTopic.all.first(where:{$0.id==key}) {
                let selected=question.flatMap { topic.questions.indices.contains($0) ? $0 : nil }
                List {
                    ForEach(topic.questions.indices,id:\.self) { index in
                        if selected==nil || selected==index || expanded {
                            Section {
                                Text(topic.questions[index].1).textSelection(.enabled)
                            } header: {
                                Text(topic.questions[index].0).font(.headline).textCase(nil)
                                    .foregroundStyle(.primary).accessibilityAddTraits(.isHeader)
                            }
                        }
                    }
                    if selected != nil && !expanded {
                        Button("查看此分类全部问题") { expanded=true }
                    }
                }.modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title:topic.title))
            } else {
                ContentUnavailableView("未找到此分类",systemImage:"questionmark.circle")
            }
        }
    }
}

// An allowlist keeps request URLs, credentials, account names, file paths and
// record contents out of diagnostics. Never persist or upload these events.
struct GameDiagnosticLog {
    enum Event: String {
        case localReadFailed = "本机档案读取失败"
        case publicAccessPaused = "公开资料更新因权限或身份变化暂停"
        case publicLibraryUpdated = "公开游戏库已更新"
        case accountReadFailed = "公开游戏读取失败"
        case accountChanged = "账号资料发生变化，已保留本机修改"
        case accountImportFailed = "入库未完成，已保留预览"
        case storeFailed = "商店请求失败"
        case serverSynced = "服务器同步完成"
        case serverUnavailable = "服务器同步未完成"
        case pendingConflict = "待同步记录存在冲突"
        case archiveChanged = "档案身份变化，同步已暂停"
        case historyChanged = "档案历史变化，同步已暂停"
        case folderSynced = "目录同步完成"
        case folderPartial = "目录同步有待核对项目"
        case folderInterrupted = "目录接收未完成，等待恢复"
        case folderFailed = "目录同步未完成"
    }
    struct Entry: Identifiable {
        let id = UUID()
        let date: Date
        let event: Event
    }
    static let limit = 50
    private(set) var entries = [Entry]()

    mutating func record(_ event: Event, at date: Date = .now) {
        entries.insert(Entry(date: date, event: event), at: 0)
        if entries.count > Self.limit { entries.removeLast() }
    }

    mutating func clear() { entries.removeAll() }
}

@MainActor final class GameDiagnostics: ObservableObject {
    static let shared = GameDiagnostics()
    @Published private(set) var log = GameDiagnosticLog()
    func record(_ event: GameDiagnosticLog.Event) { log.record(event) }
    func clear() { log.clear() }
}

@MainActor struct GameDiagnosticsPage: View {
    @ObservedObject private var diagnostics = GameDiagnostics.shared
    @State private var confirming = false
    var body: some View {
        List {
            Section {
                if diagnostics.log.entries.isEmpty {
                    ContentUnavailableView("暂无诊断记录", systemImage: "checkmark.circle")
                } else {
                    ForEach(diagnostics.log.entries) { item in
                        VStack(alignment: .leading, spacing: PlayLogUI.tiny) {
                            Text(item.event.rawValue)
                            Text(item.date, format: .dateTime.month().day().hour().minute().second())
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }.accessibilityElement(children: .combine)
                    }
                }
            } header: {
                Text("本次运行")
            } footer: {
                Text("仅在内存保留最近 50 条状态，不包含账号或游戏内容。")
            }
        }
        .modifier(PlayLogListChrome()).modifier(PlayLogPageChrome(title: "诊断日志"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("清空") { confirming = true }.disabled(diagnostics.log.entries.isEmpty)
            }
        }
        .confirmationDialog("清空本次诊断日志？", isPresented: $confirming, titleVisibility: .visible) {
            Button("清空日志", role: .destructive) { diagnostics.clear() }
        }
    }
}
