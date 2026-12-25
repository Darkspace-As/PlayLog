# PlayLog · AI 接手说明

## Games · 第二十一批（2026-12-24）

- 基线 `b097882`。`4d16a57` 为接收过程增加本机写入意图。若发现 `.writing`，只能由用户重新核对，继续表示该项保留当前本机版本。不要将不确定的步骤当成尚未执行的任务直接重试。
- `eaee967` 在后台准备云端账号账本，写盘前验证原始字节和授权。`a38358b` 可在账号页单独关闭公开检查，失败时暂停受影响的请求并允许再次关闭。宿主接口和交换格式保持不变。
- 本机 `.step`、`.writing` 和 `playlog.games.public.pendingRevocation.v1` 均不属于可携带授权。下一步验证系统终止、接近磁盘上限、偏好落盘和多窗口。命令、结果和局限见 `GAMES_TEST_REPORT.md`。

## Games · 第二十批（2026-12-24）

- 以 `af03642` 为基线。`bcbc8d0` 和 `d9113cb` 减少收件进度与本机游戏记录的主线程重复处理。接收时如果某库已经写成功，先记录该步完成，再检查是否应停止下一步。恢复时仍核对原事务、原文件和授权。
- `9deb034` 与 `cdffc1a` 请一同接入。公开 GOG 暂停时间在本设备各游戏账号间共用，读取历史异常日期会修正并保存一次。`114b29f` 允许停止文件读取，视图失活时清除临时预览。
- 宿主接口、原有配对、v1 包、PC 和 Agent 格式均保留。见 `GAMES_TEST_REPORT.md` 第二十批。下一步优先测真机强制终止、内存与多窗口、真实限流提示和文件提供商迟到回调。

## Games · 第十九批（2026-12-24）

从 78bf703 接续至 9858e99。原有 `GameRelayCloud` 四个异步入口的签名保持不变。读取、校验、合并比较和编码可暂停，主执行器在来源未变且授权有效时提交。宿主收到 `GameRelayCloud.pairingRevoked` 时应立即取消在途许可、冻结旧授权。`GameRelayCloud.RetryableChange` 仅表示后台核对期间来源发生变化，可在下一次调度中从头读取。原有拒绝、内容冲突、配对失效和中断回执继续执行各自的保护逻辑。

账号页有两个以上可检查账号时，可以从“仅检查一个账号”点选。只更新该账号已入库的项目。批量关闭会先停止当前公开更新任务，再读取最新账本，保留其他窗口的编辑。失败时需核对实际开关状态。

[测试与完整提交](GAMES_TEST_REPORT.md) · [待验收事项](NEXT_WORK_PLAN.md) · [并发与授权边界](../research/GAMES_RESEARCH.md)

## Games · 第十八批（2026-12-24）

从 121fb7d 接续至 9668acd。宿主继续调用 `GameRelayCloud` 的 `binding`、`validate`、`step`、`validateOutgoing`，仅在用户配置时申请一次绑定。云端文件、手动文件和 v1 快照格式未变。新增的成员摘要、收件交易编号都只写入设备所在的交换状态文件。

- GOG 缺少稳定玩家编号时，先手动更新，核对后重新开启自动更新。批量关闭只影响本机 Steam 与 GOG 公开游戏更新。账号和已有记录保留。
- 旧配对若已有账号或个人档案发生变化，请先核对原档案，按原轮次手动回包，再重新授权。不要直接重置配对或删除本机状态。
- 中断后若原交易和云端内容仍然一致，已完整提交的接收可在下次检查时收尾。其余中断在“双向交换”中核对，或从“跨设备同步”另存原文件。确认手动恢复会使旧云同步授权失效。过大的合并结果需要先单独备份，保留各版本。

[测试结果与精确提交](GAMES_TEST_REPORT.md) · [验证路径](NEXT_WORK_PLAN.md) · [业务约定](../research/GAMES_RESEARCH.md)

## Games · 第十七批（2026-12-24）

从 bb0eef9 接续至 6daf03e。`GameRelayCloud` 只处理已往返配对的本机档案。首次授权必须由宿主在用户配置时调用一次 `binding()`，保存该值及独立授权凭据，运行期间原样传入。切勿为每轮重新生成绑定。撤销时先失效宿主许可，另行配置时申请新绑定。游戏端不保存云端密码和凭据。

用户先手动完成首包及回包，再从应用切换器配置加密云同步。文件投递、条件请求、密码派生与调度由宿主管理。本分支没有启动自动上传。冲突时可取回密文并走手动核对，推进轮次后需重新授权。中断恢复优先保留两端及云端文件。详见[协议与边界](../research/GAMES_RESEARCH.md)和[测试记录](GAMES_TEST_REPORT.md)。

## Windows Agent 0.7.1 · 2026-12-25

从 44b3095 接续，50cffba 修复时钟回拨时的退出回执、备份历史离线和空间预检，限制相册预览并提示旧自启动路径。2ea7c2e 增加隔离 v1/v2 样本生成与校验。保留快捷助手自愿开启和原高级入口。未改手机业务、自动交换格式或签名。 仅限 feat/agent-windows-ready，草稿 #17 → Games。详见[验证和未验范围](../../agent/docs/WINDOWS_RC.md)。停止扩展，保留重要缺陷、兼容维护与手机联调。

## Windows Agent 0.7 · 2026-12-25

45c0249、e274501 在 feat/agent-windows-ready 接续 0fe2f96，草稿 #17 仍以 Games 为目标。可选快捷方案、按作品相册、逐款存档处理、分账号成就与独立 v2 档案见[交接](../../agent/docs/WINDOWS_RC.md)。Windows 隔离实跑及接收逻辑通过，保留 v1。真实账号、整库、iOS 编译和真机仍待核验。

## Windows Agent 0.6

接续 ea8b711，Windows x64 候选见草稿 #17。注意原采集器 v5 与 Ludusavi 原生历史并存，迁移需保留整个数据根。未改动手机端。[验证与限制](../../agent/docs/LUDUSAVI.md)。

## Windows 档案中心 0.5

沿用 feat/agent-windows-ready 与草稿 #17，目标 Games。f05d4ec、e50fc8b 处理检查与存档，b431cab 处理 WPF 与验证。手机和交换无变化。整库报告只在本机，真实账户和文件不得提交。最新验证范围见 [交接](../../agent/docs/WINDOWS_RC.md)。

## Windows 档案中心 0.4

沿用 feat/agent-windows-ready 对 Games 的草稿 #17。先看 [候选交接](../../agent/docs/WINDOWS_RC.md)。历史与素材的编号关联不证明拥有或游玩。保留所有来源授权和用户编辑。新包入口仅做当前用户身份识别。重跑打包 EXE 的 verify.py 和两代升级测试，未经授权不触发其他产品构建。

## Windows Agent 接续 · 2026-12-25

0.3 接续 1d4b2e7。联网选项在「资料与进度」，Steam 商店、Wikidata 与 Steam 本地缓存分别处理。商店匹配不补造账号身份，个人成就与存档解析只读本机，新增缓存仅通过桌面备份迁移。先复跑 windows/tests/verify.py，再按 [使用指南](../../agent/docs/USAGE.md) 验证真实平台格式，保持现有手机协议。

0.2 体验版接续 f61f186。优先核验本地 EXE 换目录后保持同一作品、截图与存档回顾、文件夹增量接收。桌面个人资料仅随「设置 → 备份与迁移」保留，手机在本机游戏概览单列准确匹配的 PC 来源。Swift 逻辑与语法已检查，仍需 Xcode、真机和云盘验证。勿用发布游标充当手机回执。

最新 Windows 入口为 PlayLog.exe。agent/windows 下的 WPF 从本机库和用户补选目录识别游戏，嵌入同版 Rust 引擎。先复跑 windows/tests/verify.py，另在 Windows 交互桌面运行 desktop.py。四平台、截图录像与恢复均使用隔离合成资料，需继续实际平台和 Apple 验收。

从 Games bb0eef9 接续 A1–A8，用 feat/agent-windows-ready 交付独立 Windows 候选。[PR #17](https://github.com/Darkspace-As/PlayLog/pull/17) 指向 Games。验证范围、回滚、用户步骤与待办见 [Windows 交接](../../agent/docs/WINDOWS_RC.md)。保留既有 iOS、旧备份及投影回执，未授权跨产品 CI、合并 main、签名或发布。

## Games · 第十六批（2026-12-24）

补充 G-058，efadae5。宿主通过 `EnvironmentValues.gameRelayProtection` 注入手动交换专用保护。开启后，默认导出 `.gamerelay`，明文 JSON 需再次确认。两端必须用支持此保护的版本才能打开加密交换文件。独立分支没有宿主时沿用旧 JSON。不要为导入或分享生成额外的明文中间文件。

从 8c0b341 接续到 046c6ab。在本机模式进入「跨设备同步 → 双向增量交换」。两台设备都要使用支持此功能的版本。第一台预览并导出首包，第二台核对、确认接收后导出回包，第一台接收后再回传。只有已确认的系统文件导出会把交换包交给文件提供者。首包未指定接收设备，务必核对首次回复来自预期设备。旧设备和 Android 仍走原 v1 单次传输。

一次保留一个手动交换。勿将 `GameExchange-*.json` 纳入自动目录、后台作业或服务器上传。现有授权目录可继续独立同步已合并的本机档案。结束交换会撤销本机对应编号并移除本机待发包，另一端也要单独结束。接收中断从上级页面核对恢复，优先保留原件。新的检查入口为 `python3 -m tests.integration.game_relay`。参阅[回归](GAMES_TEST_REPORT.md)及[边界与故障处理](../research/GAMES_RESEARCH.md)。

## Games · 第十五批（2026-12-24）

从 a049b43 接续到 62a848f。跨设备目录继续使用原 v1 整包快照，增量合并与接收进度由 `FolderSync.shared` 统一协调。收到未完成记录时先核对设备和已完成的步骤，必要时另存来源。撤销目录或配对会使旧预览失效，单次恢复需要重新确认。不要手改回执或把接收中的档案发回目录。

宿主可通过取消父任务停止自动轮询，手动操作仍有独立的停止入口。取消后已开始的原子写入可能完成。目录授权、逐账号公开资料授权及服务器账本继续各自独立。保留宿主与平台检查开关的现有边界。参见[回归](GAMES_TEST_REPORT.md)和[设计与限制](../research/GAMES_RESEARCH.md)。

## Games · 第十四批（2026-12-24）

从 848f332 接续到业务 b5b31b3。宿主通过 `EnvironmentValues.gameAutomaticRefreshAllowed` 临时暂停游戏自动采集，游戏独立运行默认开启检查能力，实际 Steam 或 GOG 公开刷新仍须逐账号选择。请把非当前游戏窗口切为非活动状态。保留 Home 的独立前台定时器、账号页注册与退出、登录页的页面票据、账号档案修订检查。账号详情的主动读取、已确认的手动入库、文件夹同步及服务器账本仍保持独立。

切换器回归应覆盖游戏首页、账号列表、账号管理和网页读取中的暂停。用两个 iPad 窗口测试可见编辑者阻止其他窗口自动写入，隐藏后释放，返回识别旧草稿。账号权限消失后先手动确认身份，再自行开启自动更新。PC 回执异常先保留目录及本机原件，不要直接改游标。详见 [本轮回归](GAMES_TEST_REPORT.md) 和 [研究记录](../research/GAMES_RESEARCH.md)。

## Games · 第十三批（2026-12-24）

起点 d64020c，业务至 2ae3f60。Home()、主题、五标签排序键、账号账本路径及协议保持原状。宿主在设置页增加入口时保留 PlayLogRootStack 中两个设置与帮助目的地注册，避免重建 NavigationPath。帮助默认分类标识为 help.account、help.backup、help.cover、help.timeline、help.sync，平台说明为 help.capabilities。返回应依次经过“帮助与常见问题”“设置”“我的”。

生产接收入口仍走 MobileTransfer.decode 与个人包预检。旧版勾选由集合导出，重复选中同一个 ID 属于不合法输入。传输文件不授予新账号自动更新权限，也不构成本机已读取的 Epic 订单。PC 目录只读，遇到同一来源包摘要冲突先保留原件，另选目录核对。未改独立 Agent、工程、签名和发行。

[回归记录](GAMES_TEST_REPORT.md) 包含四组可复跑入口和苹果平台未验项。原生侧滑历史失败仍待复跑。

## Games · 第十二批（2026-12-24）

游戏业务从 0df32e3 接续至 bfcef51，保留 Home()、原始存储键和全部主题。备份中心可在后台调用 PlayerJournalModel.validTransferBundle 校验已解码的个人部分，不创建读写模型。宿主继续传递活动阶段，隐藏游戏时使用 inactive。各窗口独立持有连接编辑和导航，游戏窗口共享文件夹同步对象。服务器地址仍记在原 host 键，仅在成功记住已验证连接时修改。切回本机仅移除匹配的凭据，保留待同步队列。

合并后执行 [本轮回归](GAMES_TEST_REPORT.md) 和 [风险核查](../research/GAMES_RESEARCH.md)。新增的 game_journal 与 game_recovery 是可独立执行的 Swift 合成合同。还需在 Apple 环境检查同一设备两个窗口、真实 Keychain 与云盘、不同账户及原有侧滑返回。N1、N3、N5 保持开放；未授权 CI、签名、发行、main 或独立 Agent。

## Games · 第十一批（2026-12-24）

游戏独立工作树从 f4eaa07 接续至 4229cdb。总控接入 Home()，隐藏游戏时传入非活动 scenePhase。切换保留编辑和导航，不再重复初始化账号或立即重发轮询。同一业务域内仍需按档案身份核对回执。游戏日志只在内存保留固定事件，不包含账号、URL 或游戏内容。目录写入恢复用当前文件夹 UUID 下的本地摘要，手机和 PC 仍分别备份。

先读 [验证报告](GAMES_TEST_REPORT.md) 和 [风险分析](../research/GAMES_RESEARCH.md)。当前 Windows + WSL 已能运行合成测试、Linux Swift 解析及公开 Steam 查询；历史 clone DNS 失败已无碍本轮。未运行完整 iOS SDK 编译、XCTest 或真实账号与双端验收。禁止以本机结果关闭原生阻塞，不改 Agent A9/A10、CI、主线、签名和发行。

## Games · 第十批（2026-12-24）
从 29a2b38 接续。旧兼容场次回执独立备份/追加恢复、删除前记忆、预览基线校验已实现候选源码，旧裸数组存储不变。回执只防 PC 重复投影，不阻止显式手机记录恢复，不传播删除。Linux Swift 23/23 独立断言通过，含真实文件系统及 100000 ID；四个 XCTest 待运行。换机需分别恢复手机记录、回执、PC 档案及周目。N1/N3/N5 真实账号、原生、云盘及 Windows 联验仍 P0；clone DNS 失败且无 Xcode，完整测试未运行。保留全部主题、小程序和既有功能；不擅自远端 CI、签名、发行或合并总控。


## Games · 第九批（2026-12-24）
从 c8ee75b 接续。空 PC 档案恢复新增完整聚合索引语义校验、对象验证、回执/游标保留、预览与确认；已有索引不覆盖，相同索引仍可修复缺失对象。真实生产端夹具独立 JS 20/20 断言通过；两个新增 JS 回归与两个 XCTest 待完整执行。独立旧投影回执迁移、真实云盘/Windows 联验仍待完成；严格关系不一致的旧备份须重新导入原 Agent 包。N1/N3 原生、真机及真实 Steam/Epic 等账号仍 P0。保留六布局八配色、小程序、原功能；不触发未经授权的 CI、签名、发行或合并总控。


## Games · 第八批（2026-12-24）
从 c935750 接续。iOS AgentVault/AgentArchivePanel 新增对象审计、文件夹备份、备份校验和相同索引缺失对象修复；区分 ZIP/JSON 回执，复核完成标记。35/35 Linux Swift 隔离断言通过，四个 XCTest 待执行。N5 仍需新设备完整索引恢复、兼容投影回执、真实云盘与 Windows 联验。N1/N3 原生、真机、真实账号仍 P0。保留六布局八配色、小程序、原有功能；禁止擅自 CI、签名、发行或合并总控。


## Games · 第七批（2026-12-24）
从 de50831 接续。周目编辑、历史详情、独立备份预览/合并及月度回顾均为源码候选，保留旧存储键、字段和功能。Linux Swift 合成模型 33/33 断言通过，三个新增 XCTest 未运行。N1 原生验收仍 P0；N3 真实 Steam/Epic 与 N5 PC vault 完整独立备份、恢复及跨设备实测仍待完成。保留六布局八配色、小程序和既有数据；不擅自触发远端 CI、签名、发行或合并总控。尚未达到宣布游戏模块接近完成的标准。


## Games · 第六批（2026-12-24）
从 a61d4af 接续。商店请求隔离、收藏范围校验及无效记录排除为源码候选，17/17 独立 Swift 断言通过，两个 XCTest 待运行。N1 仍 P0，优先解决原生导航及 AX 初始化并验证真实 Steam/Epic、慢网和地区/账号切换；继续足迹、PC vault 与跨设备原路线。保留六布局八配色、小程序及原有功能。不得擅自触发 CI、签名或发行。只有真实验收通过后才能称接近完成。


## Games · 第五批（2026-12-24）
从 1d9d8ac 接续。产品长期约束：UI统一、原生液态悬浮栏、多级页面、保留全部既有业务与六布局八配色/小程序，不因重构减少功能。账号完整库改为独立 push 页面，账号预览和全库共用 AccountLibraryQuery/AccountLibraryToolbar，PlayLogDisclosureRow 用于下级入口，保留原有批量选择/补图/入库。Linux Swift 合成查询12/12通过；新增 XCTest 与扩展现有 UI 测试未运行。下一步以 N1 原生门槛、真实 Steam/Epic、详情/足迹及 PC vault 为主。未经授权不触发远端 CI、构建、签名或发布；不改总控宿主及其他模块。


## Games · 第四批（2026-12-24）
从 c4fa8d9 接续 N0–N8。账号库时长筛选和宽屏、逐项成就搜索/排序/分批、账号统计与成就中心隔离均为源码候选。Linux Swift 隔离18/18断言通过；新增3个XCTest待运行，原生编译/真机/全仓未验证。N1保留P0，继续原生问题诊断、Steam/Epic账号、详情、足迹及游戏侧PC vault；总控合同未确认，不改宿主入口、公共工程、Agent或其他模块，不擅自远端CI/发行。


## Games · 当前交接（2026-12-24）
用户指定 Games 为游戏专属分支，继承 97c9937；旧 work/ios-recovery 停止写入。先核对实际 Games/main/integration/multi-app、PR、CI、本地状态。遵循总控文件归属，合同未确认不改宿主入口/工程。第三批改游戏库密度与搜索：Linux Swift 隔离函数 16/16 组合通过，XCTest、Xcode、真机及全仓未执行。N1 仍 P0 阻塞，后续按 N0–N8 推进；Agent 独立，禁止擅自 CI、签名、发行。


## N1/N2 第二批
以 e6ff987 为父提交，继续独立 work/ios-recovery；账号与成就中心共用 AccountLibraryOverview/AccountAchievementList，Steam 已同步数据、账号导入计数、公共目录三者独立。Discover/SteamDetail 价格行、详情范围、图片列表已改源码；新增 XCTest 未运行。N1 增加返回手势前后截图以区分应用与 runner 问题，仍须同 SHA 九组验证。不要扩大为 Agent、其他端、CI、签名或发布；先修复原生阻塞并验收。


## N0/N2 · 恢复开发（2026-12-24）
用户授权继续，独立 work/ios-recovery 从 d0a4bc0 开始；主线封存记录保留，参考图不入 Git。见 [新路线](NEXT_WORK_PLAN.md) 与 [UI 规范](../architecture/UI_SPEC.md)。首批账号展示源码待原生验证；独立计算断言通过，新增 XCTest 未运行，全仓回归待环境。下一步核对分支、优先处理 N1 AX 与设置返回问题，再完成 N2 视觉和账号验收；不擅自发布。


> 以下为历史检查点。Windows Agent 已恢复，当前范围与验证见 [Windows 交接](../../agent/docs/WINDOWS_RC.md)。

## A8 · Agent ↔ iOS 对接（2026-12-24，独立分支）

- 用户明确授权在当前 Agent 分支直接修改必要 iOS 和 Agent 接口；基于 feat/agent-a1 的 3edd9fdf4260b5984b75da9b75ad12fac6679465 与最新 main 08556b06f3dd8584aa728e31a51498fae3b47b63 的合并基线，保留 V4 最新代码。main、版本、CI、Android/Web/服务端不修改；PR #10 保持草稿，A9 未授权未触发。
- 新 iOS 原生 PC 游戏档案入口、ZIP/索引 JSON、Files ready、验证/预览/事务式私有 vault、独立游戏/场次/资源/存档及历史页，可选旧本机无损整秒场次投影，旧账号/个人数据及备份不变。新增 ios/AgentExchangeCore.js 供 JavaScriptCore/Node 共用，Agent 纯 JSON 安全导出助手与实际生成合成资源。
- 本轮 Node 九项新测试通过，31 个 JS 回归脚本与 135 Python 测试通过；复用上一阶段编译的 Linux Agent 生成真实合成 ZIP/ready/JSON、截图缩略图、存档，经 JS 核心验证。4 个 XCTest 源码新增；当前 Linux 环境无 Swift/Xcode，未执行原生编译、XCTest、实机、真实云盘或 Windows。实际 A8 收尾需要 Xcode/真机和 Android；A9 构建发布另等授权。详见 agent/CONTRACT.md 与 agent/DEVELOPMENT_LOG.md。原有 V4 真实账号、导航、视觉及候选失败事项继续独立处理。


## V4-13 候选复验 · 导航响应（2026-12-23）

- 上一轮 [51361105096](https://github.com/Darkspace-As/PlayLog/actions/runs/51361105096) 同 SHA 编译、共享源、单元及游戏库导航通过；根导航组失败。实际日志中「我的」导航栏、游戏库布局「平台树」菜单 AX 查询超时，收缩开关及原生返回手势通过。尚不能确定所有超时是模拟器或产品问题。
- 将布局菜单改为原生直接 Button，保留自动、列表、封面墙、平台树及选择持久化；无障碍选中值使用实际布局。UI 测试仍执行三级返回、筛选、真实菜单动作并核对实际布局选中值，不跳过断言。
- 两个超时场景独立 runner，收缩和手势单独一组，完整原生矩阵由 7 增至 9 组，原有 16 个 UI 用例和完整单元仍全部必需；不改候选门槛。保留 Intel/Xcode 26.3 runner，实际根导航及视觉需再次验证。
- 仅 iOS 候选，未生成 IPA、未正式 Release；其他端与 agent/ 不构建。待复验结果和真实账号、真机验收。

## V4-10–13 · 主线候选整改（2026-12-23）

- 基线 `bf4f385`，仅 PlayLog iOS；独立 agent/ 和历史 Release 不变。用户授权本轮验证并在全量同 SHA 原生通关后打包未签名 IPA，暂不正式发行。
- V4-10：保留 V4-09 七组独立 runner、完整单元/导航/视觉验证和候选门槛。本地验证计划列出 7 组；macOS/Xcode 26.3 尚需实际运行。
- V4-11：Steam 同源游戏页增加仅 JSON 解析的显式 `rgGames` / `g_rgGames` 旧版载荷回退（参考 Playnite 插件社区读取策略，不执行页面代码），保留现代 DOM 回退；补充简繁时长、懒加载图片、零进展、停止读取、旧库补绑确认和公开读取身份校验。无真实国区账号验证，隐私/地区/网页更新仍可能限制。
- V4-12：唯一同名 Steam 元数据使用真实搜索或详情图 URL、已匹配 ID 的多尺寸回退、等价标点匹配；保留原 Epic 商品 ID、手选封面、时长及真实成就。中文资料失败 15 分钟后可重试，未匹配仍 24 小时；减少逐条触发库对照的频率。Steam 公共成就目录不当作 Epic 个人成就。
- V4-13：账号详情/管理/卡片/列表的共享间距、圆角、触控高度、横滑边距与进度提示，列表未知成就明确占位；不改原生五栏/二三级隐藏合同，未执行实际截图审核。
- 本地 `python verify_source.py --integration --recorder --performance` 成功（135 Python、30 Node 脚本、实际 Linux 记录器、HTTP/恢复集成及性能）；新增结构化 Steam 合成回归、重复拒绝、可取消及滚动恢复；新增 Swift 精确匹配和计时重试契约待原生 runner。没有本地 Swift/Xcode；不可宣称已验证真实账号、完整 UI 或 IPA。
- 需候选后本人核对 Steam 可见列表数量、Epic 封面与中文名、各级底栏和屏幕截图；不要提供凭据或上传私人数据。


## V4-09 · main 主线续接：原生收缩开关与分段验证（2026-12-23）

- 用户确认今后本对话专注 PlayLog 游迹本体、从最新 `main` 续接；独立 agent/ 不动。基线 `9817cde`，保留所有已有数据、六布局八配色及原生五栏导航。
- [第四轮失败日志](https://github.com/Darkspace-As/PlayLog/actions/runs/51332880150/job/158584323904) 显示收缩开关点击后未改变值；连续导航测试还遇到事件循环未空闲、AX 查询超时、应用启动/终止超时，不能据此断言根因是产品还是模拟器。
- 外观收缩设置使用单个原生 SwiftUI Toggle 列表行，系统标签、点击与无障碍语义统一；UI 测试点击开关实际尾部控件、验证切换与恢复、三级隐藏、返回及冷启动后持久保存。二三级隐藏检测改为一次查询集合，不删除断言。
- Actions 以 main 的 `PlayLog iOS unified validation` 手动入口为主：共享回归后按 7 个独立 macOS/Xcode 26.3 runner 作业运行全量单元、3 组导航、3 组视觉测试；每组独立日志/xcresult，最多 3 组并行，任何失效都阻断候选。Python 验证计划覆盖每个 UI 测试恰好一次；证据必须包含对应通过记录。历史开源分支触发仅验证；默认不生成 IPA，显式选择 `build_candidate` 且所有组成功才打包。main 的 IPA 同样校验实际 arm64 和未签名/ad-hoc 状态。
- 合并候选的必要源码按远端 blob 重建后，执行 `python verify_source.py --integration --recorder --performance` 退出码 0；135 项 Python、30 个 Node 脚本、DST、JS 语法、实际 Linux 记录器、HTTP 同步/恢复及性能基准通过；YAML/Bash 语法与 16 个 UI 测试无遗漏/重复验证通过。使用第四轮实际测试结果复测门槛，未通过的根页/记录与视觉组均正确拒绝。
- 尚未实际运行本轮 macOS/XCTest/视觉或真机，未生成 IPA、未正式发行。当前优先完成同 SHA 测试、再逐项实测 Steam 国区读取、Epic 自动匹配、真实成就与 GOG，未知值不伪造。不需要新增截图；待有新候选时按实机清单提供脱敏结果。

## 2026-12-23 · 三分支源代码整合 / 第四轮 iOS 实际结果

- 用户明确批准只将新 Agent（PR #7，bdd383f）、目录整理（PR #8，a36db44）、iOS V4（efee4cc）源码汇入默认 main。保持两个独立项目、全部历史分支和旧产物；不正式 Release、不新建安装包。诊断分支不作为产品源码合并。
- [第四轮 iOS #51332880150](https://github.com/Darkspace-As/PlayLog/actions/runs/51332880150)：共享源回归、Xcode 26.3 编译及 **63 项 XCTest 单元测试全通过**。账号/收藏、外观三级和库筛选、足迹日历/日期选择、发现搜索、库工具栏、原生返回手势通过；足迹此前闪退场景本次通过。收缩开关未改变、根页查询超时、若干应用启动/终止超时，导航作业仍失败；视觉证据作业被取消，未生成 V4 IPA，不能当完整测试或真机通过。
- 合并基线 f428792，目录移动后 V4 新增文档/测试同步至 docs/ 与 tests/，iOS/Android/Web 源码及根运行/打包路径保留；新 Agent 仅 A0 文档骨架，仍无实现或独立可执行文件。下一轮以实际 main HEAD 继续；[Agent 合同](../../agent/CONTRACT.md) 为待协商提案。
- 合并候选所需源码按远端 blob 重建后执行 `python verify_source.py --integration --recorder --performance`，退出码 0；132 项 Python、30 个 Node 脚本、DST、JS 语法、实际 Linux 记录器、HTTP 同步/恢复集成与性能基准通过。此为共享源码回归，不是合并提交的 Xcode、完整浏览器或真机验收。
- 真实账号、完整视觉、真机、签名升级与发行仍待验收。历史章节所写的旧工作分支、路径和当时的授权仅供追溯。

## V4-08 · 第三轮实际失败与第四轮修复（2026-12-23）

- [第三轮 #51319867735](https://github.com/Darkspace-As/PlayLog/actions/runs/51319867735) 源码 61fe627：共享回归、Xcode 26.3 原生编译与 62 项 iOS 单元测试成功；导航测试失败，25 分钟步骤超时，未启动 device，未生成 V4 IPA。
- 实际 xcresult 录像确认点击足迹后应用意外退出到系统主屏幕；两次复现。报告没有崩溃堆栈，尚不能确定根因。将 List 内嵌日期选择器与 LazyVGrid 重构为稳定的周行日历、原生独立日期选择弹层、明确的前后月份，并测试闰年、周对齐与边界；保留当天统计及下钻。
- 账号、外观和搜索控件在录像中可见，但原有 AX 复合谓词短超时或错误命中元素；改为实际控件点击、等待目标页面、检查根栏选中并验证多级隐藏。记录时间/手动展开改成明确可点击控件；收缩开关使用单独可访问的原生 Switch，并等待变化和恢复。既有断言不删除；新增月份与日期弹层交互回归。
- 八配色截图测试真实超过三分钟。导航与三项视觉证据分步、单项合理时限、独立报告；所有测试仍是同 SHA 必过门槛，新增合成应用崩溃报告附件。固定 Xcode 26.3，保持共享布局、五栏/二三级隐藏、原记录和其他平台不变。
- 本轮 Linux 可做 YAML/Bash、源码和测试覆盖审阅；新版本的原生编译、61fe627 已复现崩溃是否消失、全部 XCTest、实际视觉和真实平台/真机仍需远端与本人确认。候选未签名，未正式 Release，不合并 main。

## V4-07 接续 · 源码复查和质量门槛（2026-12-23）
基于 373bd0b，分支 fix/ios-v4-ui-foundation；main f428792 不变。详见开发日志。新增 ShelfPresentationPreference、限定平台和别名的账号选择、请求票据、平台活动与成就快照合法性、PriceWatchScope 隔离及统一封面；新增两条单元场景及三个模拟器视觉证据测试，截图保存在导航 xcresult 附件。Node 两套通过，待同 SHA 远端验证，独立 unified validation 的 push 仅限 V4 分支；旧 release 和 device-preview 均排除 V4，device job 保持跳过。不得把已启动/排队或旧 Build 9 当本轮通过；无新 IPA，不合并、不正式发行。

- 实际验证：[V4-07 Actions #51313141023](https://github.com/Darkspace-As/PlayLog/actions/runs/51313141023) 针对源码 `fda819b9d4c68b371db9cb3d4468dc06dfc3ebc2`。shared-source 全部通过，132 项 Python、30 个 Node 脚本、DST、真实 Linux 记录器及 HTTP/恢复集成通过；1 万条合成记录年报中位数 63.68 ms（Web/Node 基准，不代表 iPhone 性能）。iPhone Xcode 26.3、Swift Foundation 契约和 iOS 26 模拟器选择已通过，原生编译及 XCTest/截图待最终结果。未生成 IPA；下一轮从此运行核实实际结果再决定 V4-08。

- 19:10 CST：上次 [原生验证](https://github.com/Darkspace-As/PlayLog/actions/runs/51313141023) 的编译失败（PlayerJournal.swift:636，catch 隐式 error 遮蔽 UI 状态变量）。仅将成就中心状态改名为 refreshError，保持失败时保留旧数据的行为，重新启动相同原生门槛。上次共享回归通过，XCTest 未运行；未发布。

- 19:13 CST：修复提交 6587b1a（[第二轮原生与共享验证 #51317703806](https://github.com/Darkspace-As/PlayLog/actions/runs/51317703806)），共享回归再次通过，原生编译中。新增独立 V4 gated iOS IPA candidate 工作流，固定检验 run ID、workflow ID、源码 SHA、成功的 shared-source / iPhone 单元和导航步骤及三个结果附件；失败、取消、缺附件、超时或 SHA 不符均阻断打包。门控脚本用六类本地合成响应测试通过，YAML/bash 语法通过。门控通过后仅用 Xcode 26.3/arm64 编译该精确源码，核验版本、Build、Bundle ID、签名状态、IPA 结构、SHA256，上传候选 ZIP；保留 0.4 Build 9 不变，不正式发布、不构建其他端、不改 main。此工作流提交只变更 CI 和记录，实际源仍是 6587b1a。真实设备与逐图视觉验收仍待进行。

- [V4-08 自动门控候选 #51318347282](https://github.com/Darkspace-As/PlayLog/actions/runs/51318347282) 已实际启动（门控 job 正在运行，设备编译尚未开始）；CI 配置提交 f72d88c，验证目标仍为 6587b1a。后续先读原生结果，再检查候选任务与产物附件；如任何原生测试失败，门控将拒绝并跳过设备作业。

- 19:21 CST：第二轮 [#51317703806](https://github.com/Darkspace-As/PlayLog/actions/runs/51317703806) 的 shared-source 和 Swift 契约成功，但 Library.swift 519、562 两处类型缺少 layout 环境属性，原生编译失败。上次成就 error 遮蔽没有再出现。补齐 SteamPlatformActivityCard / AccountProgressList 的同一 @Environment 布局（不硬编码圆角）；复查其他 layout/palette 访问和 catch 状态。上一轮 [独立门控 #51318347282](https://github.com/Darkspace-As/PlayLog/actions/runs/51318347282) 按设计拒绝打包。现在统一验证工作流直接通过 needs=[shared-source,iphone] 和 success() 后调用原有独立 device job，V4 仅有 simulator_validated=true 才可运行；验证/打包同 SHA，原生结果附件存在检查，macOS 26/Xcode 26.3 与 IPA 签名状态核验。保留旧门控记录，无额外触发、无正式发行。不改 Build 9 或 main。

- [第三轮统一验证与条件候选 #51319867735](https://github.com/Darkspace-As/PlayLog/actions/runs/51319867735)，固定源码 61fe627。shared-source 已通过；iPhone 原生仍运行，device 必须等待共享和原生均 success 才开始。完整 IPA 尚未生成，不称验收通过。

## V4-05 / V4-06 接续（2026-12-23）
基于 V4-04 7865339。DayActivitySnapshot/DayActivityPage、RecordedPlatformStatistics、AchievementTotals 与成就中心为新增核心；真实时间、半开日边界、重叠区间并集、各账号版本计数、未知保持未知。游戏库根页菜单直筛并增加平台树（跨平台组只显示一次）；深层路由按原生栈隐藏底栏。我的去掉独立周报入口但保留小程序；收藏与提醒地区顶置；导入来源增加三级详情，地区为 BrowserProfile 可选自填字段（旧数据兼容，不推断，不承诺云端同步），本机成功入库用明确 lastImport，服务端保留原 source/synced。集中 FAQ，备份导入确认与合并保护不改。仅静态核对；新增 XCTest 与 UI 测试待 macOS，未运行真机、无新 IPA。下一阶段 V4-07；不合并、不发行。

## V4-04 接续 · 核心页（2026-12-23）
基于 V4-03 ecf1028 继续 iOS。TodayModules/PlayLog：最近游玩按真实已记录场次倒序，前三项与独立全列表，原有首页组件顺序和数据保留。Appearance 新增共享 PlayLogSectionHeading/PlayLogDetailMetrics/PlayLogDetailArtwork；Discover 推荐/榜单/搜索统一价格块、真实类型或已知 Steam 标签、空词不请求榜单、搜索框下直接菜单筛选、请求票据与上限；公共 Steam 成就读取独立入口，无账号解锁语义，失效可重试/打开官方网页。Library 和 PlayerShelf 使用相同详情卡片、指标、页面 chrome；Epic 中文名仅按账号与商品 ID 展示及搜索，自定义组名/原始记录保留。已新增 Swift 搜索/成就与 UI/首页/账号名称契约，Python 仅验证源码与合成正则夹具，未运行 Swift/XCTest/实际渲染。公开成就页面是基于公开社区 DOM 结构参考的保守实现（实际接口未验证）。下一阶段 V4-05 足迹、真实个人成就/里程碑、游戏库交互和设备数据；不构建、不合并、不发布。

## V4-03 接续 · 平台数据（2026-12-23）
基于 V4-02（1354c31）更新 Steam 受限 DOM 回退：可信 CDN App ID、单游戏祖先、可见总时长/成就标志、内部滚动容器、4 次零项无进展/10 次已有项无新增截止，原位置恢复。登录页 Steam 自动读取最多两次后交给用户；零项映射 noResults。GOG 读取限定购买库入口，不从商店首页或设置读取。Epic 移除总览匹配任务，详情页自动顺序匹配，可暂停/继续/重试；原生封面命中后仍查 Steam，已确认 App ID 后请求简中详情，新增可选 steamMetadataTitle，仅在账号视图使用，保留原始商品名/ID/时长/成就。历史无本地化名的记录可逐步补齐，24h 冷却防止重复。两套 Node 夹具通过，Swift 契约/XCTest 新增但未运行；实际账号、游戏数量、国区网页和覆盖率待验。不改 main、不构建、不发布，V4-04 继续首页、发现、搜索与统一详情，后续整合游戏库中文名称显示和真实成就。

## V4-02 接续 · 原生导航（2026-12-23）
以 V4-01 提交 40cc25e 续接 fix/ios-v4-ui-foundation；main f428792 未改。已迁移实际五根导航栈和根级首次推入：NavigationGlyph.swift PlayLogRootRoute、PlayLogRootStack、PlayLogRootLink、PlayLogTabVisibility 和 PlayLogTabPolicy；PlayLog.swift（含账号卡片程序化入栈）、Discover.swift、Library.swift、RecorderStatus.swift。深层原生 NavigationLink 与 item/isPresented 保留，根路由仍在时系统底栏请求隐藏；根 path 清空显式恢复，避免仅靠每页的局部偏好。外观与主题新增滚动时收缩悬浮栏（默认关闭、iOS 26 iPhone 支持），顺序设置及旧 SDK 降级不变。新增 NavigationTests 与 NavigationUITests 回归，账户管理与收藏测试用标识；统一工作流 V4 分支可手动模拟器编译/测试，V4 分支禁 device 作业和正式发行。仅静态差异与路由迁移检查，未执行 Xcode/模拟器/真机；切忌把预期写成实际成功。下一阶段 V4-03 真实 Steam/Epic/GOG 读库与来源匹配；候选阶段需补齐 V4-01/02 实际测试，保留用户隐私和旧数据，其他端暂停。

## V4 当前接手点（优先于下方历史记录）
以 GitHub main f428792 为基线，单独审阅分支 fix/ios-v4-ui-foundation。用户批准逐步执行 [V4 计划](../mobile/IOS_REDESIGN_PLAN.md)，统一 UI 为硬性验收。阶段 01 已完成第一批源码：Appearance.swift 共享 PlayLogUI、PlayLogCard、PlayLogModuleRow、等高指标 Layout；PlayLog.swift/TodayModules.swift/Insights.swift 今日首页、PlayerShelf.swift 账号摘要轨道，以及 TodayTests 中新增几何规范断言。Linux 执行静态核对，未做 Swift 编译或 UI 渲染；先核对本分支真实 HEAD，再在 V4-02 修复导航并安排 iOS 26 测试，禁止把旧测试结果作为 V4 通过证据。后续按看板顺序，候选 IPA 优先、正式发布另确认、暂停其他端。不改变历史授权和已有档案，不提交隐私材料。

## 目录整理候选（2026-12-23）

本分支 chore/repository-layout 仅整理文档和测试路径，现有移动工程与构建路径保持。先阅 [目录整理指南](REPOSITORY_LAYOUT.md)、[文档中心](../README.md)、[测试入口](../../tests/README.md)。不要取代正在编译的 iOS 分支。真实设备、账号、签名和后续核心源码迁移待验证；Agent PR #7 独立。

## 当前接续 · S0

先核对 `main` 与 `fix/ios-unified-experience` 实际远端。以 [任务看板](TASK_BOARD.md) 分配下一批工作，优先处理 iOS 导航、CI 与共享数据回归。已核验 `5856875` 的 [iOS 26 设备 IPA](https://github.com/Darkspace-As/PlayLog/actions/runs/51171377030/artifacts/17595838768)。同 SHA 的 [模拟器运行](https://github.com/Darkspace-As/PlayLog/actions/runs/51171376917) 54 项单元通过，导航失败。保留真实设备和账号、原签名升级的验收门槛，完成后再合并与发行。下方记录供历史追溯。

当前在 `fix/ios-unified-experience` 继续 Build 9。已获授权运行 iOS Actions 和交付 IPA，沿用既有测试与发布门槛。旧 arm64 作业因 runner 容量未启动，现用 Intel runner 进行验证。工作流、结果与 Windows 限制见 [开发日志](DEVELOPMENT_LOG.md)。以实际提交和 Actions 产物为准。

当前接续 fix/ios-unified-experience（基线 ec9ed7f）。先读 IOS_REDESIGN_PLAN.md、UI_SPEC.md 和 AGENTS.md。R1–R4 首批源码及 R5 验证流程已准备，等待明确授权启动 release.yml（选择 fix/ios-unified-experience，独立 iOS 验证、不发布）。先核对真实 HEAD、固定 Xcode 26.3 与 iOS 26 模拟器；先契约/单元/导航通过才生成未签名候选 IPA。真实账号、设备、完整 UI 与图片命中均未验收；禁止把旧验证升级为当前状态。


## 最新接手点 · iOS Build 9

先核对 fix/p0-p1-quality 远端 HEAD 以及 ios-only-release.yml 实际运行记录。前次 51123152845 取消且未开始；此次先设备编译上传 IPA，模拟器全部成功后自动创建预发行，其他端暂停。未经验证不宣称成功；#2 保持开放，未签名 IPA 需本人签名验收。

## 最新接手点 · P4 受限验收

用户已授权按 P3 报告进入 P4。接续远端 fix/p0-p1-quality 的 5ad6ff8；先查 p4-simulator.yml 的独立编译、单元与导航日志，以及 Chromium。只执行测试编译并处理真实失败，不生成 IPA、APK、portable，不合并、不发版。132 Python、30 Node 与实际 HTTP/记录器/性能已通过；[5a2fb92 的 Chromium](https://github.com/Darkspace-As/PlayLog/actions/runs/51123497384) 全部通过，修正 GOG 原封面地址的旧 DOM 断言并新增第二页失败数据保护。[扩展真实浏览器](https://github.com/Darkspace-As/PlayLog/actions/runs/51124929249)（00f7f6a）八色深浅、模糊开关及全部回归通过。iOS 070dc57 的 [独立测试](https://github.com/Darkspace-As/PlayLog/actions/runs/51123152845) 仍待运行。真实六平台账号/设备/签名升级留在 IOS_ACCEPTANCE.md，Issue #2 继续开放。

## 最新接手点 · P3 核心源码收尾

2026-12-23 接续审阅分支 `8e03c01`，用户确认完成 P3。Steam/GOG 已绑定公开玩家直接更新、来源覆盖与失败状态；个人档案新增可选 `pastCompletions`，server/iOS/Web/Android 文件口径兼容，重复读/旧客户端提交不抹去旧轮次；年度通关次数和里程碑纳入历史。iOS 本地缓存损坏阻止写入；Web 冲突比较仅取经保护 GET 的记录，重载继续读取，iOS 从 confirmedRows 展示，Android 无配对冲突提示。Web 壳 v34。同一源码版本测试、更新 Issue #2，未构建、发行或合并。下一轮先核对远端、计划/日志，再由用户明确授权受限模拟器测试。真实账号、真实平台、浏览器、签名升级、双机尚待验证；不可宣称 1.0 已完成。

## 最新接手点 · P2/P3 六平台导入优先

2026-12-23 接续 `fix/p0-p1-quality` 的 addf9e5。新增 `ios/GOGPublic.swift`、`library_sync.public_gog_games`、`POST /gog/public/import`、原子来源回执与可选公开玩家 ID，iOS 本机/服务器与 Web 更新入口；原 GOG 购买库不移除。Android transfer 对可选 ID 保真。Steam 未知总量滚动、PSN 显式连续分页、PSN/Xbox 简化 ID 流程，Switch 不自动认定所有权；资料能力及待核对二三级页。Web v33 全套资源一起变更，旧用户存档仍保持。不启动 Build/Release/合并；独立模拟器测试仍需明确许可。先查远端、Issue #2 和最新回归记录，实际账号、iOS 与 Chromium 尚未验证。

## 最新接手点 · P2 源码精修

接续远端 fix/p0-p1-quality 18c285e 并更新审阅分支；先核对实际 HEAD。P2 源码实现首页/七天/年度任务隔离、日区间扫过、排行预计算、外观三级导航、共享半透明材质、库筛选、账号/商店自适应、图像分辨率缓存和评价字段。122 Python、30 Node、HTTP/记录器/性能、Android transfer、静态清单、YAML/Git 检查通过。iOS 和 Chromium 未执行。仅在用户明确允许后，手动 dispatch 已存在 release.yml 到 fix/p0-p1-quality；该分支只编译模拟器测试目标，测试与结果分离，禁止 portable/IPA，不合并、不 Release。#2 继续打开。详见 [计划](NEXT_WORK_PLAN.md)、[验收](../mobile/IOS_ACCEPTANCE.md)、[规范](../architecture/UI_SPEC.md)。

## 最新接手点 · P0/P1 源码审阅

用户已授权 P0/P1 开发，仍未授权新 Build/Release。从 main f5d275a 派生 fix/p0-p1-quality，先核对远端实际提交与 [计划](NEXT_WORK_PLAN.md)、[日志](DEVELOPMENT_LOG.md)、[验收](../mobile/IOS_ACCEPTANCE.md)。本轮公共 Steam 搜索/详情分页、DLC/Deck、七天、选库、图片、Epic 覆盖与导航源码已整改；122 Python、30 Node、进程/HTTP/性能与 Android transfer 通过。无 Swift/Xcode 且 Chromium 二进制缺失，新增原生测试待运行。不能拿既往 Build 8 自动化结果作为本轮结果。保护真实账号、签名与历史数据；不自动启动 CI、合并或发布，#2 未关闭。

## 最新接手点 · Build 8 暂停构建 / PR #4

用户最新要求只归并本轮产品改动至默认分支 main 并重写 README，暂不 Build、不发布。先核对实际 main 与 [PR #4](https://github.com/Darkspace-As/PlayLog/pull/4)。此授权替代旧「全部验证通过才合并」门槛，但不替代发布/实机验收。#2 保持打开，诊断分支不合并。

- Build 8 已实施多级导航、自动入库、Steam 滚动读取、Epic 精确匹配和前台补图续跑、应用内 DLC/类似游戏、平台版本及入库足迹。保留平台和账号身份、旧封面及历史值，未知不当零。没有系统后台长期补图。
- 本地 120 Python、30 Node、HTTP 集成/记录器/性能通过。[Chromium](https://github.com/Darkspace-As/PlayLog/actions/runs/51054349985) 与 [Android APK/模拟器](https://github.com/Darkspace-As/PlayLog/actions/runs/51054349893) 通过。
- [iOS 复测](https://github.com/Darkspace-As/PlayLog/actions/runs/51069052192) 的 Swift 契约、跨端夹具和 Release 模拟器编译通过；iPhone 单元导航测试取消。[独立设备构建](https://github.com/Darkspace-As/PlayLog/actions/runs/51076191133) 取消。未验证 Build 8 IPA、真实账号、实机、签名及升级。
- 下次用户明确同意 Build 时，先检查两个独立 CI 的实际日志及产物，再执行完整验收。不重做已完成的源码功能，不把历史 Build 7 冒充 Build 8。见 [接续计划](NEXT_WORK_PLAN.md) 与 [实机表](../mobile/IOS_ACCEPTANCE.md)。

## 当前审阅 · 真机反馈第二轮

`fix/ios-build7-quality` 从 main 开始，#2 保持打开。优先看 NEXT_WORK_PLAN。新增的 Steam DOM / 自动本机入库 / Epic 精确匹配、搜索及导航尚须模拟器与真实账号复验。不以本次源码编辑冒充发布。匹配独立于付费权益、平台时长和商品身份；旧日期不造数。已增加单独平台与账号版本页、明确 DLC 分类和导入来源分步选择。真实 Steam 现代 DOM、全量数量、Epic 匹配覆盖率及全部设备布局仍待验；不自动发布。


> **本轮交付入口**：[PR #3](https://github.com/Darkspace-As/PlayLog/pull/3) 已获用户授权并合入主分支 3f7898f；[统一构建](https://github.com/Darkspace-As/PlayLog/actions/workflows/mobile.yml?query=branch%3Amain) 验证全部平台候选。以 main、BUILD_INFO.txt 和最新 CI 证据为准；不假定旧 Review 分支或历史 Release 为最新。真实授权、原签名及实际设备仍需要用户验收。

## 2026-12-22 · 当前接手点

最终 main 候选自动化验收：iOS 43 单元 + 5 界面、Chromium 六平台离线 DOM 和 Web、Android 14 个恢复逻辑用例 + APK 模拟器、Python 120 和 30 个 Node 脚本均通过。候选汇总 job 未启动两次，实际三个 CI 产物已下载并使用 verify_candidate.py 校验全部五个文件。见 [候选下载与证据](../builds/3f7898f/README.md)。证据及提交见 [最新计划](NEXT_WORK_PLAN.md)。真实账号、iCloud/网盘双机和固定签名升级仍未验证。

继续本轮时优先检查 `BrowserProfile.acknowledge`（消费已确认字段）、`ReceptionStore`（iOS 接收恢复）和 Android 的 `FolderStore` / `FolderRecovery` / `MobileControls.chooseGame`。不要清空恢复记录或把未完成的合并自动发送。Android 通过 [独立 CI](https://github.com/Darkspace-As/PlayLog/actions/workflows/android-review.yml) 复用临时构建和模拟器流程，不需要发布权限。

先看 [三个 P0 的执行结果](NEXT_WORK_PLAN.md)、[开发日志的最新条目](DEVELOPMENT_LOG.md) 和 [iPhone 实机表](../mobile/IOS_ACCEPTANCE.md)。从先前发布分支 `c9d94b5` 继续的整改现已通过 PR #3 合并 main。历史 Release 下载页的 Build 7 仍为此前版本。下一位开发者先核对 main HEAD 与候选构建来源，不要覆盖本轮工作。

- 账号预览和本机游戏库分开保存。查看 `BrowserProfile.importPlan`、`AccountPanel`、`AccountReading` 和 `SavedProgress`。恢复的旧快照不能据此回写时长，封面可以单独确认。变更平台、账号或商品 ID 时禁止按同名游戏串联。
- 组件入口在「今天」左上角。布局按本机或已验证档案保存。游戏库查询与版本索引不依赖当前导航状态。保留原六种布局、八套配色、权限开关和历史数据。
- 常规回归运行 `python3 verify_source.py --integration --recorder --performance` 及 `node android/transfer.test.js`。安装好 Chromium 和 Playwright 后用 `python3 verify_source.py --browser` 复查 Web 与六平台离线页面样本。iPhone 模拟器的单元、界面测试和图片预览见 GitHub Actions。
- [#2](https://github.com/Darkspace-As/PlayLog/issues/2) 保留待验。先检查真实登录、授权变化、Epic 数量、缺图与重启，记录脱敏结果后再评估后续发布。下方构建授权及测试数字只属于历史版本。

## 2026-12-22 · 0.4 构建 7

从 7aa8e99 继续，用户已授权 Build 与 Release。使用独立发布分支 release/0.4.0-rc.2。核对 [最新开发记录](DEVELOPMENT_LOG.md)、[预发布说明](../../RELEASE_NOTES.md) 和 [实机验收](../mobile/IOS_ACCEPTANCE.md)。构建 5 链接与早期计划仅供追溯。

本轮收紧账号部分读取、时长识别、合并确认和文件版本检查。按顺序继续真实多账号登录、双机与网盘延迟、撤销授权、原签名升级。模拟器验证与真实设备分开记录。未完成这些验收前维持 0.4 候选，不进入 1.0。

> **2026-12-22 · 移动构建 5**　[iPhone ZIP](https://github.com/Darkspace-As/PlayLog/actions/runs/50958506022/artifacts/17504373402) · [Android ZIP](https://github.com/Darkspace-As/PlayLog/actions/runs/50958506022/artifacts/17504964502) · [安装](../mobile/MOBILE.md) · [同步与备份](../mobile/MOBILE_SYNC.md) · [账号说明](../mobile/IOS_ACCOUNTS.md)。iOS 未签名，Android 临时签名。升级前请先导出并核对备份。

### 构建 5 交接

- iOS 账号页允许手动刷新、停止和自动检查选定的 Steam 玩家。通过 `AccountPanel.swift` 的公开资料入口或原登录入口添加。PSN、Xbox 只提取玩家标识，Switch 需要主动读取。所有真实账号验收仍待完成。
- Android 的 `MobileControls.java` 负责原生记录与同步入口，`FolderStore.java` 负责目录操作。数据由 `android/transfer.js` 通过原档案写入器保存。前台可自动写出，接收需预览确认。Android 平台登录与全原生界面仍未实现。
- Web 壳为 v32。保留原存储字段，通过 Storage 方法读写连接信息。避免再把浏览器内置方法当作连接状态。
- 最新验证集中在 [同步与测试记录](../mobile/MOBILE_SYNC.md)，下一项见 [执行顺序](NEXT_WORK_PLAN.md)。下方历史记录仅作追溯。



> **历史版本 · 手机优先**　[移动预发布 v0.4.0-mobile.1](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-mobile.1) 已基于 853b804 发布。[工作流](https://github.com/Darkspace-As/PlayLog/actions/runs/50945890224) 验证 Android 本地 WebView APK 的临时 v3 签名、入口与资源，以及 iPhoneOS 未签名 IPA 的 arm64 与归档。下一步按优先级验证 Android 真机离线新增、重启与导出恢复，确定长期签名，再用 Apple 开发团队签名验证 iPhone 真机及 TestFlight。未经验证不得宣称真机通过。详见 [安装说明](../mobile/MOBILE.md)。

> **2026-12-22 · 发布结果**　[PR #1](https://github.com/Darkspace-As/PlayLog/pull/1) 已合入 main。[v0.4.0-rc.1](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-rc.1) 基于 5e1a8b2，三个 Python/Web 包与本地 SHA-256 一致。iOS 请取 main 的 d729b16 或后续版本，标签源码未含编译修复。[模拟器 Release 编译](https://github.com/Darkspace-As/PlayLog/actions/runs/50944312162) 和 Swift 契约通过。尚无签名 IPA，下一步为真机、真实浏览器及桌面 GUI 验收。下文旧状态仅作历史记录。

> **2026-12-22 · 合并后**　PR #1 已合并，Web 与桌面预发布已上线。iOS 修复跟踪见开发日志末尾。

> **2026-12-22 · v0.4.0-rc.1**　用户已授权合并 PR #1、构建和预发布。Web 单文件、桌面 Python 包与自托管整合包使用 python build_release.py 构建。以 [版本说明](../../RELEASE_NOTES.md) 和 [GitHub Releases](https://github.com/Darkspace-As/PlayLog/releases) 为准。下文的早期冻结状态保留作历史记录，iOS 无签名发行包。

> **2026-12-22 · 组件与小程序**　[近期计划 M0–M7](COMPONENT_PLAN.md) · [作者手册与示例](../../miniapps/README.md)。M7 已接入待玩、回忆、月报、年卡及快捷补录等功能。M6、M7 验收见 [验证记录](../acceptance/M7_ACCEPTANCE.md)。浏览器、iOS 编译与真机、真实公网及玩家任务仍待验证。

> **后续规划更新** · 2026-12-22 以 21c9f00 为研究基线。见 [未来规划及 A1–D1 任务](FUTURE_PLAN.md) 和 [11 个开源项目调研](../research/OPEN_SOURCE_RESEARCH.md)。原交接保留 0.4 的验收证据。实施状态见上方更新。

**本轮接手**　Web 壳 v30，先看 [M7 验证记录](../acceptance/M7_ACCEPTANCE.md)、web/recaps.js、ios/Recaps.swift、web-recaps.test.js。已跑 Node、Python、Linux 进程、回环 HTTP、万场模拟、JavaScriptCoreGTK 脚本夹具。下一步在有 Swift、Xcode 和浏览器的环境运行 --swift-contract、--browser，核验实际文件下载、公开链接、iOS、无障碍、升级与跨设备竞争。没有实机或用户任务数据，不据此改变默认布局或发布。

最后更新时间：2026-12-22（北京时间）  
适用：下一位开发者或 AI。先确认实际 HEAD 与 PR，分支内容优先于旧聊天。

**最终交接入口：[FINAL_HANDOFF.md](FINAL_HANDOFF.md)**。此处记录 0.4 收尾，后续以本文顶部更新为准。不要将 R5/R6 外部验收虚报为完成，也不要反复重复同一源码重构。

## 当前基线与证据

- 私有仓库 Darkspace-As/PlayLog；工作分支 `fix/web-storage-durability`，开放 [PR #1](https://github.com/Darkspace-As/PlayLog/pull/1)，未合并。进入本轮 HEAD `1a9eabc`，main `ea6b48c`。最新开发版本以本文件所在分支 Git 日志为准。
- 用户确认继续开发剩余既有范围。R2 五栏 Web 源码、R3 小步核心与页面拆分、R4 既有功能可靠性收尾已实施并通过下述回归。新增大功能候选 C01–C06 未逐项确认；iOS Xcode、安装、版本号、发布与 main 合并未授权。
- 本轮测试：114 Python、24 Node（22 Web）、纽约 DST、Web 语法、独立 Linux 实际进程、真实回环 HTTP/SQLite 恢复演练（独立 Web VM 与记录器队列）通过。真实浏览器启动器报 `/usr/lib/chromium/chromium: not found`，未获得 UI 渲染或 PWA/真实 Web Locks 证据。iOS 源码及项目清单已完整检出并校验但 Swift CLI/Xcode 缺失、未编译；平台真实账号、多设备仍待测试。

## 阶段进度

| 阶段 | 真实状态 | 本轮与既有成果 |
|---|---|---|
| R0 基线审查 | 源码通过 | 130 个已有 Web/Python/测试/文档与远端 blob 一致，开始时确认 HEAD |
| R1 数据安全 | 源码与夹具通过；多页面实测待办 | Web Locks、快照比较、存储事件、BFCache、档案身份与历史证明、离线恢复；桌面和 Web 补传只在确认匹配回执后清理 |
| R2 UI 信息架构 | 五栏 Web 源码及夹具通过；真实视觉待办 | 今天、发现、游戏库/详情、足迹/统计、我的/设置；保留 6 布局、8 配色 |
| R3 模块化 | Web 核心与页面、服务端小边界、跨端文档完成第一轮 | core/sync/personal/profile/pages.js；journal_schema.py、web_shell.py；仍为经典脚本共享状态，iOS、桌面更深拆分与后端大路由未贸然重写 |
| R4 既有功能精修 | 本轮确认范围源码/夹具通过；集成实测仍待 | 账号/设备请求隔离、回执与记录校验、个人备份计数、页面状态、统一验证命令；已知平台能力限制不变 |
| R5 外部验收 | 部分（Linux 实进程、真实回环 HTTP/SQLite 恢复演练），其余受环境和许可限制 | Chromium/Safari、PWA、真实账号、Windows/macOS、iOS、多端 HTTPS、生产副本恢复/升级 |
| R6 发布评审 | 待 R5 且用户明确授权 | 不改版本、不 Build/签名/安装、不 Release、不合并 main |

## 下一位 AI 的具体顺序

1. 确认 PR 当前 HEAD、阅读 [ARCHITECTURE.md](../architecture/ARCHITECTURE.md)、[RELEASE_CHECKLIST.md](../../RELEASE_CHECKLIST.md) 和最新 [DEVELOPMENT_LOG.md](DEVELOPMENT_LOG.md)。不要重复改造已实现的五栏。部署必须包含新 `web_shell.py`、`journal_schema.py` 模块和更新后的 Compose；桌面完整目录必须有 journal_schema.py。
2. 有可运行真实 Chromium/Safari 时，运行 `python verify_source.py --browser`（隔离回环静态服务器，无账号），完成三宽/六布局、搜索、详情草稿、足迹、我的/设置、真实两页 Web Locks、SW 安装/接管/断网补录保留脚本；继续实测旧/新缓存混合、BFCache、焦点、缩放、对比度。**无 Web Locks 的 raw 比较 + storage 事件不是原子事务，旧客户端不遵循锁**；不要宣布 P0 已全部解决，也不要清除站点数据。升级时关闭旧页面。个人草稿与一次性设备码不保证刷新/崩溃恢复。v30 代际 URL 与完整安装已实现，但 v23 旧 worker 不遵守新策略，旧新升级仍未实测。不要清除站点数据；整体部署、关闭旧页面后联网重开。
3. 在用户授权并提供真实设备/账号和合法测试环境后，从 RELEASE_CHECKLIST.md 的 R5 项逐个核实。Linux 隔离进程仅证明该测试进程检测和本机落盘，不等于真实 Steam/Windows/macOS/多端运行。iOS Swift 源码与工程清单已核对，后续先运行 --swift-contract，再确认 XcodeGen / 工程，明确 Build 许可后方始编译。
4. R3/R4 后续工程工作以实测证据为准：进一步将共享全局依赖显式化、拆后端业务路由和桌面 UI 仅在行为测试覆盖足够时进行；iOS 分层迁移结合 Xcode。禁止整库重写、破坏性迁移或自动新增 C01–C06。真实验收通过后才讨论 R6、版本号与发布。

## 最终新增证据

- iOS Session.swift 纯数据模型，历史与回执校验、重复 ID 缓存/outbox 防护、个人及本机合并回执范围校验，project.yml 静态清单测试。Swift CLI/Xcode 不可用，代码未编译；接手先走 --swift-contract。
- Web interval union 统计：独立参考实现等价测试 + 一万条固定样本全年 5026.18→74.97ms（当前环境五次中位数，非手机或 UI 延迟）。--performance 可重跑。SW v30，并补合成次代升级自动化入口；真实浏览器仍未启动。
- 最终阶段按 FINAL_HANDOFF.md 表格逐条在具备环境时验收；无权限/环境则保留阻塞，不自动发布。

## R5 新增证据和下一步

- `python verify_source.py --integration`：真实本地 API + 临时 SQLite + 两个独立 Web VM + recorder store；断网、回执丢失、去重、成功编辑与 409 保留、真实 backup.py CLI 在线快照/隔离恢复；3 事件 / 2 场次一致、原文件字节未变、旧设备撤销、旧 Web/桌面队列拒绝误传。不是实际浏览器或真实设备，不触及生产。
- PWA v30：HTML/manifest/所有静态资源版本化；精确白名单仅接受本代请求及旧式无查询路径；SW 完整预缓存后正常激活，缓存优先，无运行时写入；缺失网络降级不混入旧 cache。需在部署时整体替换文件与 Python 注册表，有旧 worker 的浏览器仍待实测。
- 下一步在可用 Chromium 机器运行 --browser；再 Safari/iOS、实际账号/平台、Win/macOS、跨设备 HTTPS 和生产备份副本演练。真实 UI/PWA/跨端没通过前不进入发布阶段。

## R2–R4 已落实边界

- `web-profile-settings.test.js`：本机/服务器状态、授权所有者/独立设备、发码去重、迟到响应、跨档案 412、确认离开、备份计数、非法时间以及缺模块时禁止启动。设备码仅在当前页面内存/DOM 展示，未保存离开有确认；请求失败可能服务器已签发，刷新列表、撤销未保存连接码而非盲目重复。
- `web-sync-receipt.test.js`：不完整历史、相同 ID 不同内容的成功响应、有效回执、损坏附加快照；Web 不清待传队列。桌面 `test_recorder_resilience.py` 新增异样回执和并发替换本地队列条目的保留测试；提交 receipt 必须对齐业务字段和 revision，保留历史证明。
- `web_shell.py` 与 `test_web_shell.py` 对照脚本顺序、Service Worker 缓存清单、静态白名单和 Compose 模块路径；应用壳已从 v29 升为 v30；参见上面的部署与升级限制。
- [ARCHITECTURE.md](../architecture/ARCHITECTURE.md) 记录 Web 各模块、后端/桌面/iOS 边界、HTTP/JSON 字段、安全及时间口径、验收。API、档案数据格式和产品版本不改。

## 回归入口（仓库根目录）

```sh
python3 verify_source.py
python3 verify_source.py --recorder --integration --performance # 最终本地回归
python3 verify_source.py --swift-contract # 需要 Swift CLI，非应用 Build
python3 verify_source.py --integration # 临时真实 HTTP 与恢复演练
python3 verify_source.py --browser    # 需要 Playwright 和可用 Chromium；本环境阻塞
```

也可单独运行：

```sh
python3 -m unittest discover -p 'test*.py'
for f in *.test.js; do node "$f" || exit; done
TZ=America/New_York node tests/javascript/stats.test.js
for f in web/*.js; do node --check "$f" || exit; done
python3 -m tests.integration.recorder_smoke
```

真实脚本只允许回环地址、隔离 context，阻止外部请求，常规页面/多标签 context 禁用 SW，新增独立允许 SW 的 PWA 测试；真实浏览器未启动，BFCache/混合版本仍需单独验证。支持 CHROMIUM_PATH 指定浏览器。未在真实账号、线上数据库或真实个人记录上试验。

## 交接纪律

继续遵循 AGENTS.md、NEXT_WORK_PLAN.md、UI_SPEC.md、PLAN.md。每阶段以实际提交与证据更新日志、README 和验收状态；没有持续任务时日志由每次实施者更新。未达条件不得标记全部发布就绪。
