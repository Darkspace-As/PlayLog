# Windows x64 便携候选交接 · 桌面 0.7.1

## 0.7.1 独立候选

从 44b3095 接续，50cffba 修复时钟回拨时的退出回执、备份历史离线和空间预检，限制相册预览并提示旧自启动路径。2ea7c2e 增加隔离 v1/v2 样本生成与校验。保留快捷助手自愿开启和原高级入口。未改手机业务、自动交换格式或签名。

- 以[草稿 #17](https://github.com/Darkspace-As/PlayLog/pull/17)当前 SHA 对应的 Agent 工作流、下载校验值与构建有效期为准。只分发 Windows x64 单文件候选，未签名。保留旧版。[升级和回退](USAGE.md) · [独立交换样本](PHONE_FIXTURES.md)。
- 复验使用隔离目录和合成来源。managed.py 模拟目录中断、丢失映射、写入锁和空间不足。features.py 覆盖场次乱序、开机命令、相册与账号隔离。图库偶发焦点问题本轮重复测试未复现，保留观察。
- 真实游戏与 Steam 账号、开机断电、睡眠与锁屏、物理磁盘拔插或写满、多屏 DPI、长期驻留、云服务及 iPhone 真机仍待现场验收。保持独立候选，未合并或正式发布。

## 0.7 交接

- Windows x64 0.7.0，接续 0fe2f96。分支 feat/agent-windows-ready，草稿 #17 → Games。最终提交、校验、保留期和日志以[草稿](https://github.com/Darkspace-As/PlayLog/pull/17)中对应构建为准。单文件未签名。升级、撤销与兼容范围见[使用说明](USAGE.md)。
- 本地 Windows 的 Rust 测试 62 通过，1 个专用子进程夹具忽略。执行 fmt、Clippy、release、verify.py、managed.py、live_window.py、features.py。测试使用临时目录、合成账号、注册表及存档，保留独立 Ludusavi 的现用配置。模拟进程和自动按键不代表玩家实测。
- 原有接收端 11 项 Node 回归、A8 生产者回放、v2 全量和增量、缺前序、乱序、重复、双账号与备份索引校验通过。WSL 中用 Swift Foundation 解码合成档案，语法检查包含 Games 的预合并树。未用 Xcode 编译 SwiftUI。
- 待确认真实库的账户分组、存档覆盖、服务授权及限流、长期定时、实际鼠标和高 DPI、iPhone 安装、导入和整机备份恢复。未测试云端写入。不可据此宣布正式发布。

## 0.6 交接

沿用 feat/agent-windows-ready 和草稿 #17。下载件最终摘要和运行号见 PR。WPF 交互用 tests/live_window.py，独立存档引擎回归用 tests/managed.py，均在 agent/windows 下。按 [能力表](LUDUSAVI.md) 复测。下方保留历次记录。

[下载与入门](../README.md) · [随包说明](START.txt) · [使用与恢复](USAGE.md) · [草稿 PR #17](https://github.com/Darkspace-As/PlayLog/pull/17)

## 0.5 整库检查与桌面窗口

从 84eeb86 接续。版本、构建及发行附件以 [草稿 PR #17](https://github.com/Darkspace-As/PlayLog/pull/17) 的 SHA 和作业为准。未签名，沿用 .NET Framework 4.8、v5 和 v1。位置资料和许可见 [来源](../ARCHIVE_SOURCES.md)。

| 阶段 | 当前验证 | 未验证或限制 |
| --- | --- | --- |
| 存档 | Windows 11 26100 本机在 SQLite 备份副本上逐项检查。独立目录试备份与恢复，逐文件比对。SaveRules.cs 覆盖多账号、GOG、混入相同文件、重定向目录参数、未知成员、离线和重复检查 | 位置证据不能证明每个文件属于真实游玩。存在身份冲突时需要确认。暂无注册表、所有模式、规则在线更新与完整反向重绑 |
| 计时 | 真实启动合成外部进程、详情更新、托盘、暂停继续及退出落盘。窗口和数据库独立 | 未代用户启动真实游戏或改变账号时长。真实客户端、锁屏、睡眠及 24/72 小时仍需实测 |
| 桌面 | 根 Grid、虚拟化游戏库、页内平台、设置和详情。10 个页面，5 种尺寸的根布局与 4 种发现页位图 DPI，隔离桌面最大化还原。背景与偏好重新读取 | 部分旧页仍为居中固定宽度内容，可滚动。系统材质、高对比、跨屏和真实 Xbox 容器待验 |
| 手机 | 保留原交换与接收格式。全量、增量、回执重放走现有测试 | 本轮无手机端改动。实际文件提供器、Xcode 和实体 iPhone 未验收 |

可运行 python -X utf8 windows/tests/live_window.py PlayLog.exe 在交互式 Windows 创建隔离测试桌面验证。常规回归运行 windows/tests/verify.py。使用记录器脚本可做长时间合成进程观察。请勿提交真实档案、原始路径和截图。

## 历史 0.4 档案中心 · 2026-12-25

基线为草稿 #17 的 37485b2。Games 没有新增 agent 路径冲突。0.4 沿用 v5 数据库与 v1 交换。对主分支、签名、其他应用构建和正式发行没有操作。打包使用 agent/scripts/package.ps1 和 agent/windows/build.ps1，含 Rust 引擎、指南与许可声明。窗口「设置」标明构建，状态页显示随包规则 2026.12-r1。发布凭据以 [PR #17](https://github.com/Darkspace-As/PlayLog/pull/17) 的提交、运行和 SHA-256 为准。

| 范围 | 已实现与本轮验证 | 限制 |
| --- | --- | --- |
| P0 | 范围引导、脱敏数量报告、来源状态、未知时长、未登记项和作品诊断 | 不含逐字段永久变更审计 |
| P1 | 由 Steam 历史、明确编号的截图和特定专属存档建立无安装作品。重复扫描、重装、程序失效测试。游戏未启动不生成场次 | 非 Steam 短号或身份冲突需人工复核。没有自动跨平台合并、拆分与撤销 |
| P2 | 授权目录、单文件追加、7 组样本版本、占用保护、恢复到新目录。2,514 个共享素材的游标续读、缩略图损坏重建和原盘离线。Windows 11 本机对合成 MP4 成功抽帧 | 不是通用存档清单。无清理回收站、注册表保护、通用 XGS、规则独立热更新和跨盘云恢复。索引枚举仍需读取目录项，批量处理文件元数据，不能任意时点取消 |
| P3 | Steam 累计、当前设备观察和个人补录分别显示，选择历史来源。Steam 按账号和商品读取本地缓存，列表分页 | 只展示客户端提供的明细。无远端个人成就、成就定义和常规存档时长解析。进度只含两种旧适配 |
| P4 | Steam 真实缓存中的普通与哈希子目录、EXE 图标、商店竖图与横图。当前用户 Store 包枚举、应用入口、系统图标、手动确认及 Xbox 关联 | 注册包本身不计时。WGS 仅按明确选择的标准布局验证文件组，未实测真实游戏容器、云同步和 Xbox 个人历史。Epic、GOG、Amazon 为本机清单或目录，缺少云端数据。EA、Ubisoft、Battle.net、itch.io、WeGame 及 HoYoPlay 尚无专用适配 |
| P5 | 发现页虚拟化、筛选、搜索、侧栏和批量登记。Smoke.cs 覆盖 0、1、2、150 条，96、120、144、192 DPI 位图渲染 | 其他页面仍有固定布局，暂未整体替换主题、Mica、屏幕阅读器和混合 DPI 真机验证 |
| P6 | Windows 11 26100 本机只读验证安装、真实图标、成就缓存及存档预览。旧库仅用 SQLite 备份 API 的隔离副本测试，程序未对该库运行归档复制和联网补全 | 不将真实资料放入 CI。平台客户端真实游玩、真实设备 iPhone、Windows 10 与 24/72 小时验收待执行 |

本机测试请先用隔离的合成账号运行 python -X utf8 agent/windows/tests/verify.py PlayLog.exe。测试从 EXE 加载嵌入的运行文件，进行实际子进程启动、全量和增量导出、iOS 同源 JS 重放与界面测量。长时方法见下方 recording.py。桌面恢复到空目录，先验证对象、作品、别名、来源和时长，再启用记录与同步。未完成真实设备验证前保留旧版本与独立完整备份。

包枚举使用 [Windows 当前用户接口](https://learn.microsoft.com/en-us/uwp/api/windows.management.deployment.packagemanager.findpackagesforuser) 与 [应用入口](https://learn.microsoft.com/en-us/uwp/api/windows.applicationmodel.package.getapplistentries)。系统不提供访问时只报告限制。没有额外依赖第三方存档清单或游戏服务密钥。

## 历史 · 资料体验版 0.3 · 2026-12-25

接续 1d4b2e7，WPF 侧的 Store.cs 只访问固定 HTTPS 端点。按 [Steam 商品](https://store.steampowered.com/app/2358720/) 的确切编号取简中资料，缺中文名时查询 [Wikidata Steam ID](https://www.wikidata.org/wiki/Property:P1733)，同名结果与正式平台身份分开。公开商店接口、CDN 图名和本机缓存均可能变化。只把本机应用读到的真实字段显示在界面。Steam Web API 的个人成就接口需要密钥，本版仅使用本机可读的成就缓存，无需输入密码、Cookie 或 API 密钥。

- Windows 11 26100 使用已编译界面对公开的《黑神话：悟空》《星露谷物语》做资料、封面和中文标签验证，另用 WPF 控件模拟本地同名游戏的一键启用、查阅、停用和备份。只向外部服务发送公开商品标识和预设游戏名称。
- CI 中的 tests/Enrichment.cs 用合成响应检查不可用网络、同名候选、编号错配、图片来源、两个独立账号、异常缓存、存档 XML 拒绝外部实体与只读性。缓存示例见 [Steam 客户端问题记录](https://github.com/ValveSoftware/steam-for-linux/issues/10521)，存档格式参考 [Stardew Checkup](https://github.com/MouseyPounds/stardew-checkup) 和 [Celeste Saves](https://github.com/frissyn/celeste-saves/blob/master/savedata.md)。
- 个人账号与存档只用合成样本，尚待真实玩家验收。不是所有游戏都有成就缓存。存档只支持指南中列明的格式，没有通用通关百分比、自动成就解锁、云端账号访问或新增手机字段。旧版资源数据仅用于对应的历史构建。

## 历史 · 档案体验版 0.2 · 2026-12-25

接续 f61f186，复查 Games ee0e103。d0a34d5 为采集与规则更新，cde8272 为 iOS 游戏库和匹配测试，83db3ee 为桌面与完整流程测试。SQLite 仍为 v5，交换协议仍为 v1。新 EXE 的「设置」显示构建提交前十位。下载前按 [PR #17](https://github.com/Darkspace-As/PlayLog/pull/17) 的 head 和运行日志核对。未签名。

| 旅程 | 已运行 | 尚需验收 |
| --- | --- | --- |
| 认出作品 | Windows 11 x64 26100 生成临时本地程序，在两个位置分别运行，重扫后一个作品、两次安装、两场时长准确相加。验证个人封面与别名、平台清单、Steam Build 缓存和历史分离。 | 真实游戏、各平台版本、启动器与用户实际库，Steam 哈希文件名封面未通用适配。 |
| 本次回顾 | 本地编译的单文件运行 windows/tests/verify.py。验证活跃场次归档图片、无证据素材待整理、缩略图、存档校验与版本差异、恢复到新目录、270 条附加历史和桌面备份。八页 WPF 离屏渲染。 | 热键实际截取、遮挡、视频解码、真实存档、长时与高 DPI。回顾中的最近备份仅指作品，关联需要证据或用户选择。 |
| 电脑到手机 | 真正生成的文件夹全量和增量 ZIP、完成标记，iOS 同源 JS 序列化后重复导入。Swift Foundation 三套测试和原生源文件语法解析覆盖精确身份、旧回执、重放、备份与个人资料保护。 | 未在 Xcode 构建或真机运行。需用真实文件提供器和测试档案验证预览、备份与恢复。未实现电脑侧手机收讫回执。 |

在交互式 Windows 测试桌面上运行 `python -B -X utf8 agent/windows/tests/recording.py PlayLog.exe --seconds 60`，使用隔离档案、后台窗口和两个重叠的合成游戏进程。每秒读取 WPF 和记录器工作集，按两进程内核及用户时间除以实测墙钟秒数报告单逻辑 CPU 占比。工作集包含共享页。参数可改为 86400 或 259200，机器应保持唤醒。短测不能替代长测。

桌面使用操作详见 [使用指南](USAGE.md)。迁移入口在「设置」，需暂停后复制到独立位置，校验后在目标电脑的空目录恢复。封面、备注、排除项、手动素材关联仅在本机和桌面备份，禁止同步运行中的数据库。图形页支持文件夹，WebDAV 新建及凭据仍通过原 CLI。保留预览不会自动删除。在线资料补全、成就、通用剧情进度、日记关联及新增平台不在本版。

## 历史 · 0.1 单文件图形版

- 延续下方基线，远端 Games 复查至 b097882，相关 Agent 接收和协议源码未变。保留 Games 后续更新，未替换手机目录。12bbf51 和 35cbc99 增加桌面发现、授权路径、重复登记复用、记录期间添加归档来源及共享目录单文件选择。原生采集器见 [Windows MSVC 运行](https://github.com/Darkspace-As/PlayLog/actions/runs/51606154425)。旧多文件附件仅用于工程复验。
- 新版 Agent Windows 作业在打包后还会编译并测试单文件，上传内容仅 PlayLog.exe，归档名 PlayLog-Windows-x64。改在该运行的单文件步骤核对 SHA-256、提交和 EXE。完整资源、代码、使用说明均随文件嵌入。第三方说明可从使用说明页打开。GitHub 运行附件保留 30 天。
- Windows 11 x64 26100 本地合成验证覆盖多库索引、中文空格目录、Steam v41 和 v42 合成缓存、Epic、Amazon、Xbox、混合 EXE、Steam 历史与 Build 分离、损坏清单、重复扫描、已授权 Steam 截图、游戏专属与共享成片、存档恢复、独立 Windows 进程、带和不带原件的 ZIP、iOS 同源导入和重复回放、八页离屏渲染。用同一卷的两个临时目录模拟多库。未读取真实用户游戏或媒体。
- 本机桌面测试由独立 desktop.py 执行，使用真实 EXE 的后台打开方式，在全新临时档案关闭平台扫描、登录启动及热键，验证托盘模式初始化、窗口关闭和进程退出。人工确认仍需覆盖真实平台布局、登录启动、热键与独占全屏、托盘菜单、真实录像以及下方待设备项目。旧版时长与内存数据不能替代图形版测量。
- 格式参考包括 [Steam 本地缓存](https://github.com/xPaw/SteamAppInfo#appinfovdf)、[Amazon 安装索引](https://github.com/JosefNemec/PlayniteExtensions/blob/master/source/Libraries/AmazonGamesLibrary/AmazonGamesLibrary.cs)、[Amazon 启动文件](https://github.com/JosefNemec/PlayniteExtensions/blob/master/source/Libraries/AmazonGamesLibrary/Models/GameConfiguration.cs) 和 [MicrosoftGame.config](https://learn.microsoft.com/en-us/gaming/gdk/docs/reference/system/microsoftgameconfig/microsoftgameconfig-schema?view=gdk-2510)。只提取本机名称、类型、版本、厂商和程序路径等可用字段，不执行清单中的命令行，也不查询在线所有权。格式不能识别时保留提示或退回手动选择。

## 基线和隔离

- 2026-12-24 开工，远端 main d0a4bc0 已合入 feat/agent-a1 e6c45da，包括 b2bc5e7。Games bb0eef9 领先 main 46 个提交。integration/multi-app 2d12e58 包含该 Games 快照，相关 iOS Agent、同步与测试路径一致。四线 agent/ 相同。以 Games 为父线，不回拷 iOS；PR 仅贡献本轮变动。
- 推送 67b1700 后复核，Games 已推进到 121fb7d，integration/multi-app 到 47a6fea。同步 Games 新增的四个提交，保留 G-059–061 的云端配对工作，协调两个共享 Markdown 章节。该检查点 Games 和本分支的 iOS、ios-tests 保持一致。
- 既有工作流没有匹配本分支的 push 或 PR 触发器。新增 agent-windows.yml 用 windows-2025 和只读仓库权限，仅本分支 Agent 路径和显式提交标记 [agent-rc] 触发，也支持工作流注册后的手工调度。未改 main、Tags、Release、签名身份及手机构建。日后合入主线前另查 mobile.yml 对工作流文件路径的匹配。
- 旧版多文件包每次核对 PR 最新 SHA、Actions 的 head_sha、产物 BUILD.txt 与 SHA256。只采用对应成功运行的附件。30 天后附件可能过期，保留自己的下载副本。未签名，不使用身份或证书。依赖清单和第三方声明随包提供，完整发行许可审查待办。

## 证据边界

| 范围 | 可复核证据 |
| --- | --- |
| 原始 Windows 基线 | [3c99896](https://github.com/Darkspace-As/PlayLog/actions/runs/51589918173) 原生链接成功，迁移、备份和进程观察共 8 项失败 |
| 第一次修复 | [67a5365](https://github.com/Darkspace-As/PlayLog/actions/runs/51591392146) Rust 测试通过，实际 Windows ZIP/JSON 通过共用协议逻辑。Python 结束时 SQLite 句柄未关，整个运行失败，后由 2dabe5e 修正 |
| 便携构建检查点 | [403308c](https://github.com/Darkspace-As/PlayLog/actions/runs/51592108765) Windows MSVC 原生、Clippy、fmt、生产者联调和未签名便携包。下载后在 Windows 11 家庭版 x64 26100 运行。此检查点数据仅作基线 |
| Windows 11 实跑 | 上述包，隔离 LOCALAPPDATA，无参数启动 Win32 托盘。外部 .lnk 启动合成 Windows 程序，再直接启动同一 EXE，两个进程重叠只生成一场，观察 10052 ms。向测试托盘发 WM_CLOSE，退出后无活动记录，完整备份副本时长一致。未自动点击菜单或修改真实登录自启动 |
| 资源样本 | 上述 12.01 秒，16 逻辑处理器，GetProcessTimes 与 GetProcessMemoryInfo 每秒采样托盘和记录器，合计 CPU 0.0625 秒，相当于单核 0.521%，合计工作集均值 22.46 MiB、采样峰值 22.47 MiB。可能重复计入共享页，未覆盖大型复制或长时间运行 |
| 媒体、存档 | 合成图片及录像文件、存档目录、重复观察、对象损坏、只恢复到新目录。另用独立的官方 Ludusavi Windows x64 0.31.0 空清单和单游戏自定义规则，固定禁更新与云同步的 preview/API 及白名单成功。没有验证实际游戏清单、注册表还原、录像解码或其他版本 |
| 手机协议 | 真实 Windows 进程记录经 ZIP、原生 JSON 进入 iOS 同源 JS，核对 Local、游戏、毫秒、一场、两个媒体事件、一个存档版本。重复导入与序列化备份索引重放不增加场次，篡改游标拒绝。只验证 JS 逻辑，原生备份文件操作需 XCTest |
| Games 回归 | WSL Swift 6.1.2 的 game_pc_receipts、game_recovery、game_journal 共 21 组隔离断言及 Agent Swift 语法解析。使用合成替身，未运行 Xcode、Apple SDK、JavaScriptCore 或原生 iPhone 文件提供器 |
| 9a38cfe 本地源码 | Windows 11 x64 build 26100，Rust 1.100.1 GNU、GCC 16.2、默认 bundled SQLite。58 通过，0 失败，1 子进程夹具默认忽略；fmt 和 Clippy -D warnings 通过。包含 v1–v4 迁移、缺库保护、离线退避、JSON 增量、跨安装、强杀重启 |
| 最新提交 | [Windows 专用运行列表](https://github.com/Darkspace-As/PlayLog/actions/workflows/agent-windows.yml?query=branch%3Afeat%2Fagent-windows-ready)。逐次日志包含原生测试、协议回归、EXE 依赖和外部进程实测。不得沿用旧 SHA 的结果作为新包验收 |

## 复验

在仓库根目录。开发者使用 Rust stable MSVC、VS C++ 工具、Windows SDK、PowerShell 7、Node 和 Python 3.10+。脚本以本机 .NET Framework csc 构造隔离测试程序；用户运行便携包不需要这些开发依赖。

```powershell
Push-Location agent
cargo test --locked --all-targets --no-fail-fast
cargo fmt --check
cargo clippy --locked --all-targets -- -D warnings
# 新工作树中打包，目的目录 target/portable 须不存在
./scripts/package.ps1
./windows/build.ps1
python -X utf8 windows/tests/verify.py target/single/PlayLog.exe
# 仅本机交互式 Windows
python -X utf8 windows/tests/desktop.py target/single/PlayLog.exe 60
Pop-Location
$exe = "agent/target/portable/playlog-agent.exe"
python tests/integration/agent_a8_exchange.py $exe
node --test tests/javascript/agent-exchange.test.js
python agent/scripts/verify_windows.py $exe --tray --check-welcome --seconds 60
# 在交互式桌面上另行执行长稳，可加 --ludusavi 指向受信任的 0.31.0 程序
python agent/scripts/verify_windows.py $exe --tray --seconds 86400
python agent/scripts/verify_windows.py $exe --tray --seconds 259200
```

Windows Server 构建机上 WScript.Shell 创建 .lnk 失败，改用 `--external-parent` 独立启动进程和直接 EXE 重叠验证，启动器本身未登记。桌面默认继续使用实际 .lnk 和直接 EXE。只在 Windows 11 桌面验证托盘。可选的 --check-welcome 在临时档案唤起首次使用对话框，模拟主窗口提前收到关闭消息并选择「否」，核实记录器没有遗留。脚本对独立目录和合成进程操作。长稳预期机器正常保持唤醒，另测锁屏与休眠。使用秒表、系统进程累计 CPU、采样工作集；导入脚本调用原有 JS 只读协议源码。WSL 可在仓库根执行以下命令。

```sh
python3 -m tests.integration.game_pc_receipts
python3 -m tests.integration.game_recovery
python3 -m tests.integration.game_journal
swiftc -frontend -parse ios/Agent/*.swift ios-tests/AgentArchiveTests.swift
```

## 待设备确认

1. 普通权限在目标机器确认实际游戏 EXE，分别用平台、快捷方式、非 Steam 启动，测试暂停、休眠唤醒、拒绝访问、登录自启动及升级。比对状态和最终观察时长。Windows 10、ARM64、实机云盘/凭据、24/72 小时尚未验收。
2. 在 Apple 环境用包含 Games 接收端的工程运行 AgentArchiveTests。用自己的 iPhone 按使用指南预览、导入同一个新 ZIP 两次，检查来源、时长、截图、录像及存档索引。已有发布包可能早于 PC 档案入口。
3. 将 PC 档案和兼容回执分别备份，在空测试档案恢复，重导 ZIP，验证不重复；切勿清空原手机。未主动复制不得写入原场次。确认个人账号、手记、旧备份与用户编辑仍保持原状。

Android 接收、通用成就或进度读取、Mod、额外性能面板、安装器与正式签名均留后续。
