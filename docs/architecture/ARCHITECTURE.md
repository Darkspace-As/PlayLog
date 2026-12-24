# PlayLog 0.4 · 架构与数据契约

## 多应用宿主 · 2026-12-24

整合分支从 PlayLogHost 延迟挂载独立 Home、BookLogRoot 和 FilmLogRoot。宿主只持久化模块偏好和窗口选择。书籍与影视分别维护 SQLite 版本、来源、快照、账号和缓存。游戏存储与旧备份协议保持原路径，Agent 仍独立。下文为既有业务合同。详见 [数据边界](../integration/MODULE_CONTRACT.md)。

2026-12-22（北京时间）。这是当前源码契约，不是未来功能承诺。用户数据、凭据、真实 SQLite 库不进入 Git。

## 当前 iOS 审阅基线

- UIKit/SwiftUI 目标由 `ios/project.yml` 生成，最低系统 iOS 17。iOS 26 的 `TabView` 使用系统底栏，导航状态集中在各根页的栈；平台账号、图片和同步分别由 `AccountPanel`、`ArtworkCache`、`MobileTransfer/FolderSync` 实现。
- 共享协议继续使用原事件、作品与平台商品区分，P3 个人档案的可选 `pastCompletions` 与 GOG 公开来源已覆盖 iOS、Web、Python 和 Android 数据转换。审阅分支的 Web 壳为 v34；下文 v30 描述保留为历史策略，部署代次以 `web_shell.py` 和同提交的静态资源为准。
- 本地工具链和完整回归入口见 [开发日志](../development/DEVELOPMENT_LOG.md)，iOS 26.2 的 Xcode 26.3 设备候选与模拟器结果按提交记录。参见 [任务看板](../development/TASK_BOARD.md)。

| 领域 | 现有能力与源码入口 | 验证和边界 |
|---|---|---|
| 原生界面 | `PlayLog.swift`、`Appearance.swift`、`NavigationGlyph.swift` 提供根导航与样式；`TodayModules.swift`、`Insights.swift` 与 `HelpCenter.swift` 提供首页模块、报告及帮助 | iOS 26 编译已验证。导航、真实屏幕尺寸、动态字体、低透明度仍按当前提交核对。 |
| 账号与读取 | `Accounts.swift`、`AccountPanel.swift`、`AccountRead.js`、`PlatformProfiles.swift`。Steam 与 GOG 有公开玩家路径，Epic/GOG 有隔离网页读取，PSN/Xbox 识别公开档案，Switch 支持可见记录与手工录入 | 部分实现。离线 DOM/Swift 契约加真实平台逐项验收。有帐号条目仅表示本地身份已保存。 |
| 游戏资料 | `Discover.swift`、`StoreSearch.swift`、`SteamStore.swift`、`ArtworkCache.swift`。地区、分页、DLC、候选封面及分辨率缓存已有实现 | 公共 Steam 三地和离线夹具已覆盖；实际图片覆盖、App 内切区、千条/万条滚动与内存待验。外部备选提供方待选型。 |
| 数据与记录 | `Archive.swift`、`FolderSync.swift` 和 `MobileTransfer.swift` 支持本地与文件传输，服务端与 Web 有增量、冲突与恢复。通关历史字段跨端兼容，统计与平台累计分别计算 | 离线和 HTTP 回归有证据。双机、原签名升级和受限文件提供程序需实机。CloudKit 数据库同步尚未实施。 |
| 扩展 | `ToolManifest.swift`、`ToolShelf.swift`、`miniapps/` 可导入声明式工具、配置及逐工具授权；仓库附可运行示例 | 功能与权限有合成回归。扩展尺寸、第三方目录及 App Store 发行评估仍待推进。 |
| 已退役入口 | 旧 `ios-only-release.yml` 自动发布路径保留于 Git 历史及原审阅分支 | 后续由同一 SHA 的统一验证和人工发布决策承接。历史标签和资产用于追溯。 |

## Web 模块与加载顺序

| 文件 | 当前职责 | 约束 |
|---|---|---|
| `theme.js / icons.js / style.css` | 设备本地外观、原创导航图标、响应式主题 | 6 布局、8 配色；不改档案 |
| `identity.js / stats.js` | 商品及作品身份、自然日区间、报告与足迹筛选 | 实际场次的时间区间并集，平台累计独立 |
| `discover.js` | Steam 商店、收藏、提醒、区域与请求代次 | 独立视图作用域；未知价格不等于免费 |
| `core.js` | 共享格式化、有效性检查、历史证明及 API deadline、档案读写、迁移、恢复、多页面写入保护 | `commitState(next)` 先持久化再更新内存；新请求/响应分别核对档案与连接代次 |
| `sync.js` | 事件分页、待传回执、独立缓存刷新 | 所有写入使用 core；确认响应中提交的字段、revision 与历史校验后才删队列 |
| `personal.js` | 个人档案、挑战、年度报告、里程碑、智能列表、个人备份 | 个人档案以商品/规范化名称为粒度，不按合并作品或账号；导入只新增 |
| `profile.js` | 我的、连接/同步、账号、设备、备份与维护页面；授权请求 | 设备码仅显示一次；同一档案及界面仍可见才展示响应 |
| `pages.js` | 今天、游戏库、游戏详情、版本管理和共享场次行 | 渲染基于当前状态，不自行写入档案 |
| `app.js` | 应用入口、当前档案状态、导航、表单、记录器状态、跨模块协调 | 仍有共享全局状态，未引入大型框架或 ESM；未来迁移逐步注入依赖 |

经典静态脚本顺序由 `web/index.html` 定义：theme → icons → identity → stats → discover → core → sync → personal → manifest-api → local-tools → miniapps → profile → recaps → pages → app。模块通过经典脚本共享名称，**不是**可以随意独立运行的 npm 模块。应用入口缺关键依赖时停止初始化；页面默认禁用新增操作，提示联网重新读取，避免破坏档案。旧缓存与新资源混合的完整浏览器实测仍需完成。当前壳 v30。HTML 标记与静态 URL 的精确 `?shell=v30` 代次、manifest 图标、应用入口守卫及 SW 清单统一。SW 先确认网络根页代次再预缓存完整资源，正常 waiting/activate；激活后缓存优先，不逐文件更新，缓存缺失可尝试网络但不得写回旧代次。API、授权头、其他查询及外域不进入缓存。无查询静态路径兼容旧客户端。所有静态资源改动必须在同一提交更新 web_shell.py、index.html、manifest、app.js、sw.js 的代次与测试；部署应停服务后整体替换，不混部署中间文件。v23 及更旧 worker 无法追溯改变其策略，必须关闭旧页联网升级，真实混合部署仍待验收。

## 服务端 / 桌面 / iOS

- `server.py`：HTTP 路由、授权、SQLite 事务与任务调度。独立服务：archive_history、device_access、presence、game_groups、player_journal、store_catalog、watchlist、market_monitor、steam_login、steam_achievements、game_metadata。
- `journal_schema.py`：事件业务字段白名单、验证与桌面回执匹配，服务端与记录器共用；`web_shell.py`：精确匹配的公开静态文件白名单。Compose 部署和桌面完整目录升级均需这两个新模块。
- `tracker.py`：游戏安装/进程识别、采样/场次；`tracker_store.py`：本地 SQLite 队列、档案绑定、校验与补传；`desktop.pyw`：桌面界面、配置和交互。停录后仍可补传，不转移档案归属。
- iOS 已有独立 Appearance、Archive、PendingWrites 与各 Feature Swift 源码；本轮已完整检出 Swift 源码及项目清单，新增 Foundation-only Session.swift（事件/回执契约）；无 Swift CLI/Xcode，改动尚未编译。三端按契约实现，不承诺已逐像素一致。

## HTTP 关键接口

| 接口 | 方法/用途 | 成功与失败约定 |
|---|---|---|
| `/archive/info` | GET 确认档案身份 | 32 位十六进制 ID；不能用服务器 URL/密钥猜测旧缓存归属 |
| `/events?after=...` | GET 增量事件 | 顺序、正 revision；分页最多 500；响应附游标及校验点 |
| `/events` | POST 手动/实际记录 | 提交业务字段与原 revision；200 回执含同一场次已确认 revision 和证明；409 冲突、400 格式错误保留待传 |
| `/archive/import` | POST 本机档案增量合并 | 可重试；不覆盖现有服务器版本，用户先确认 |
| `/library/snapshot` | POST Epic/GOG 网页读取、Heroic 桥接 | 非空、用户确认的元数据，缺失游戏不清除旧库；不等于持续账号授权 |
| `/game-groups` | GET/POST 同作多版本合并 | 独立乐观 revision，不合并/重写原始场次或账号数据 |
| `/personal/profiles`, `/personal/shelves` | GET/POST 个人档案与智能列表 | 独立 revision；冲突不覆盖；资料非平台累计 |
| `/personal/bundle`, `/personal/import` | GET/POST 便携个人档案 | format=playlog-personal, version=1；按身份/列表名称与 ID 增量导入，回执 added + retained 等于输入数 |
| `/steam/start`, `/steam/status?attempt=...`, `/steam/accounts` | POST 登录发起；GET 限时结果/账号列表 | 官方 Steam 页面，服务器核验回调、档案与授权；失败保留已导入记录 |
| `/steam/activity`, `/steam/{uid}/achievements/{appid}` | GET 平台累计/近两周/最后游玩及成就 | 数据来自对应账号与商品，缺失为未知，不虚构 |
| `/store/*`, `/watch/*` | GET 同源公开商店数据与追踪；POST 收藏/已读 | 地区价格、评测/在线人数独立；受缓存/限流/缺失影响；追踪历史仅 PlayLog 采样 |
| `/presence`, `/devices/*` | 记录器状态 / 设备授权 | 在线状态有有效期，不能作为历史场次；仅所有者签发/撤销设备码，码仅一次返回、服务器只存哈希 |

受保护请求使用 Authorization Bearer、X-PlayLog-Archive、X-PlayLog-Cursor、X-PlayLog-Checkpoint。401/403 不得清除数据；412 档案/历史不匹配应暂停相关写入，保留待传，确认连接或按恢复流程导出。超时包含响应体解析；Web 一轮同步共用 30 秒 deadline。网络已发出的请求无法保证撤销，丢失回执时可以刷新确认；不得报告没有确认的成功。

## 共享事件与身份

- 事件 ID 1–80 个字母数字及连字符；`title, platform, device` 必填非空字符串，其余字段是 account/note/status/cover/achievement/appId/deleted 等业务字段；start/end/rev 为整数，单位 Unix 秒、非负、start ≤ end、输入结束不超过服务端允许的未来 300 秒。
- 场次是 [start,end)；零时长可编辑但不计实际时长。统计用本地自然日界线，跨午夜和 DST 按重叠截取、多设备或平台重叠算一次。各游戏/平台单独排名可能彼此重叠，不把各项求和当全局时长。
- library 行是已保存的平台商品及账号信息，start/end=0；可有 minutes。未知时长缺失/空而非零；已知平台累计与实际记录不相加。同作不同账号的数据仍独立，商品身份以平台+appId 优先；缺 ID 时按规范化平台及标题归组，歧义不擅自归并。
- 服务器/桌面业务白名单不含进程路径、token 或 Cookie。旧档案可能包含遗留字段，应保留原始恢复副本而非自动清除。Web 本机存储不是完整远端备份；个人 JSON 不含游玩场次，记录 JSON/CSV 不含完整历史、授权或价格采样。

## 自动化与人工验收

`python verify_source.py` 运行隔离 Python 测试、Node VM 夹具、纽约 DST、静态语法；`--recorder` 追加 Linux 隔离实进程冒烟；`--integration` 追加真实回环 HTTP/SQLite 恢复演练（不是浏览器或实机）；`--performance` 运行固定一万条合成数据 CPU 基准；`--swift-contract` 可在有 Swift CLI 环境执行 Session 契约（非应用 Build）；`--browser` 在随机回环端口提供精确静态夹具，运行 Playwright（需要 Chromium 与 Playwright 已安装，支持 CHROMIUM_PATH）。任何失败返回非零，未选真实冒烟明确 SKIP，不触及生产数据或真实账号。

还需执行真实浏览器（含 SW 更新、PWA 离线、无锁竞争与双页）、Safari、真实账号、Windows/macOS 游戏、iOS 真机及双设备 HTTPS 同步、升级回滚和权限部署验收。无 Web Locks 的保守比较不是原子锁；强制刷新不保证个人草稿或一次性设备连接码恢复。见 [RELEASE_CHECKLIST.md](../../RELEASE_CHECKLIST.md)。当前不自动合并/构建/发布。


最终性能边界：`mergedPlayIntervals` 过滤实际场次后一次排序并合并重叠/相邻区间，`intervalSeconds` 二分首个覆盖区间，再按自然日边界裁剪。统计不修改输入记录；报告排名按每作品独立并集。具体基准和外部验收见 [FINAL_HANDOFF.md](../development/FINAL_HANDOFF.md)。


### Web 首页偏好

web/pages.js 的 homeCatalog 限定内置 ID，todayPage 只渲染可见项，按需复用同一份 todaySummary。web/app.js 处理按钮、拖动、切档与 storage 事件。playlogLayout:today:local 或 playlogLayout:today:<archiveId> 保存 schema 1，格式见 COMPONENT_PLAN.md。无旧配置时直接显示默认顺序，首次保存才写入。当前页沿用档案写入者限制，写前比较原始字节，无 Web Locks 时仍存在比较与写入之间的竞争窗口。恢复旧壳可忽略新键，勿清除站点数据。

### M4 内置小程序

web/miniapps.js 在 profile、pages、app 前加载。builtin.myWeek 是宿主内置工具。playlogTool:builtin.myWeek:<archiveId 或 local> 仅保存 schema 1、enabled 与 grant，grant 为 null 或 week.minutes+week.activeDays@1。遇到陌生权限、损坏配置、未确认连接或历史不一致时暂停。保存失败时当前页停止提供数据并提示重试，重新加载可能恢复原权限。

宿主在详情或可见首页卡片渲染前检查启用与授权。miniMetrics 从 todaySummary 取合并后的总秒数与活跃天数，只将两个数字传给 renderMini。没有额外 API 或统计值落盘。首页共用本次绘制的快照，跨日、切档、撤权、其他页面调整授权和同步暂停时刷新。布局与权限分键保存，重置首页不会撤销授权。经典脚本共享环境，仅供可信内置代码，本地作者文件只按 API 1 JSON 处理。

### M5 本地工具

工作台 miniapps/core.js 与 Web 静态资源 web/manifest-api.js 逐字节一致，由 web-local-tools.test.js 约束。部署只需原有 web 目录，工作台不挂到生产服务。web/local-tools.js 限定真实指标，声明按名称排序后组成授权范围。新增指标即清空原授权，缩减范围只保留原已授权子集。渲染前按授权挑选数字，标题与标签转义。预览不读真实统计，异步文件完成时核对读取代次、档案和原始设置。

playlogInstalled:<archiveId 或 local> 保存 schema 1 及 entries，每项为 app、enabled、grant。首次安装与更新各执行一次设置写入，注册表损坏或不兼容时暂停全部本地工具并保留原值。首页用 local.<清单 ID> 与内置 ID 分开。卸载先清理对应位置再删除注册项，第二次写入失败时只在布局未被别人改动的情况下尝试恢复原字节。两个 localStorage 键之间没有原子事务，进程中断可能留下未固定的工具。回退旧壳时保留设置键和未知布局项，勿清空站点数据。

### M6 双入口与 iOS

Web 仅在用户点击时将公开文件页规范化为 raw.githubusercontent.com 的 HTTPS 地址。浏览器直接下载，不代理到 PlayLog 服务，不发送凭据或引用页，禁用重定向和缓存。服务端 CSP 的 connect-src 允许本站和该 Raw 域。12 秒超时，逐块检查 8192 字节上限。切页、切档或再次选择时取消旧请求并检查代次。来源仅用于预览，后续更新要再次导入。

iOS 的 ToolManifest 与 ToolRegistry 校验 API 1 及授权，ToolShelf 通过文件选择器或独立临时 URLSession 读取。按本机或已确认 archiveId 存入独立 AppStorage，安装、授权、固定不跨端同步。档案异常隐藏入口和卡片。PlayDays 从 Insights 抽出自然日合并逻辑，统计和小程序复用。miniapps/contract.json 同时供 Web 与 Foundation 测试使用。iOS 目前为待验收源码。

### M7 记录、回顾与分享

web/recaps.js 借用现有 gameIdentity 与个人档案判断待玩。按作品分组后，任一版本的进度为未玩或收藏夹含完整标签「待玩」即计一款。普通收藏且未通关或放弃仅作备选。library.backlog 单独授权，返回非负整数或缺失。没有新增服务器表或后台请求。

Web 快捷模板只保存当前浏览器与档案下的记录 ID。playlogRuns 按档案、平台和商品或手动名称保存每轮的起止时间、目标与提示。iOS 周目和小程序同样只存本机。以上设置不随业务同步、个人备份或布局包迁移。同步 409 只在当前页面保留经校验的服务器快照，原队列仍由 commitState 管理。回顾按本地自然日裁剪，交叉时段只计一次。发行倒计时只解析明确的年月日。

布局导出只允许十个内置 ID、顺序、显隐和尺寸，导入在草稿预览后保存，保留小程序位置项并排在导入项之后。草稿每次普通 draw 都重建视图，只有同档案、同一 state 引用、日期和连接代次时才复用编辑快照。授权和实时状态每次单独判断。年报卡在本机生成，不请求封面或上传素材。
