# PlayLog 开发日志与执行计划

> 本文件是开发期间的滚动记录（北京时间 UTC+8）。每轮先记录计划与风险，再记录实际修改、测试、阻塞与下一步；不将模拟测试等同于真实设备验收。长期范围见 [ROADMAP.md](ROADMAP.md)，详细任务见 [PLAN.md](PLAN.md)，发布门槛见 [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md)。

## 当前计划（0.4 源码候选）

基线：main `ea6b48c`；上一轮存储保护在 PR #1 分支 `cf7b6aa`（尚未合并）。延续该审阅分支，不直接覆盖 main。未获明确许可前不 Build、签名、安装、发布或新增未经确认的大功能。

| 优先级 | 任务 | 验收条件 | 状态 |
|---|---|---|---|
| P0 | Web 同步请求超时和重试 | 网络挂起后退出忙碌状态；队列不丢；重试仍校验档案归属和回执 | 源码与回归通过 |
| P0 | 损坏浏览器档案的保护 | 无法解析时不覆盖原文、不自动同步；提供可导出原始备份和明确恢复入口 | 源码与回归通过 |
| P1 | PWA 离线应用壳可靠性 | 不缓存私有 API；缓存异常时不阻断正常网络响应；测试覆盖更新及离线回退 | 源码与回归通过 |
| P1 | 全量回归和交接 | 所有 Python/Node 回归、静态检查及 Linux 记录器冒烟；更新文档，核对实际提交 | 源码、全量回归与远程提交核对通过 |
| P2 | 浏览器实际渲染、多真实账号、多设备与 iOS 验收 | 必须有实际 Chromium/设备/账号及必要授权，不伪造通过 | 受外部条件限制 |

## 时间线

### 2026-12-21 23:22 CST — 启动本轮

- 确认 PR #1 仍为 open、可合并，main 未变化。使用已验证的 PR 分支继续开发。
- 本轮目标是既有核心稳定性，不扩大产品范围。上一轮基线回归：111 项 Python，14 个 Node 脚本，Linux 测试进程与纽约 DST 检查通过；真实浏览器仍缺可启动 Chromium。
- 先处理网络挂起造成的阻塞，再根据实际复现决定下一项修复。每个完成的阶段记录证据和未解决事项。

### 2026-12-21 23:23 CST — 网络超时保护完成

- Web 同步采用单轮 30 秒请求预算（含响应体）；普通 API 操作也有独立请求期限，电脑在线状态保留 8 秒预算。旧浏览器使用 AbortController 后备。
- 失败不自动重放普通 POST；场次队列仍按原归属、历史校验和服务端回执重试。同步超时会释放忙碌标志并单独显示。
- 新增 web-timeout.test.js：模拟身份挂起、响应体挂起、已提交但回执丢失、幂等重放、辅助缓存超时与手动连接超时。15 个 Node 脚本全部通过，最终全量回归待执行。
- 下一项：保护不可解析的本机/云端缓存和旧版迁移数据。

### 2026-12-21 23:26 CST — 损坏档案恢复保护完成

- 无法解析 JSON 或核心档案结构无效时进入恢复页，自动暂停写入和同步，不把原文覆盖为空档案。支持导出原文、重新读取及显式保留副本后重建。副本存储失败或已有不同副本时拒绝重建。
- 旧版迁移保留原文，不覆盖既有恢复档案；切换档案先验证目标，避免失败后错用目标标识。健康云端不因独立本机档案损坏崩溃，依然可单独恢复本机档案。
- 新增 web-recovery.test.js：覆盖损坏 JSON / 结构、备份失败和冲突、重建确认、重新启动、旧版迁移、云端及本机隔离。16 个 Node 脚本全部通过。
- 下一项：应用壳缓存异常降级和离线回退测试。


### 2026-12-21 23:29 CST — PWA 与全量回归

- PWA 仅缓存固定的同源 GET 静态应用壳（无查询参数、无 Authorization）。缓存刷新放入后台生命周期，缓存打开/写入失败不改变正常网络回执；离线回退只使用本版本缓存。HTTP 错误、重定向响应不会作为成功壳更新。
- 新增 web-sw.test.js，验证应用壳安装、旧缓存清理、授权/API 绕过、缓存空间或权限异常、写入挂起、离线回退及无缓存时的错误返回。应用壳版本 v18。
- 全量验证：111 项 Python unittest、17 个 Node 测试脚本（15 个 Web）、纽约 DST 统计和 Web JS 语法检查均通过。Linux 独立进程冒烟观察到 5 秒场次，退出后精确保留一条本机待同步记录。
- 重试 320/390/1120 px 的 Playwright 主题脚本；浏览器在启动阶段报 `/usr/lib/chromium/chromium: not found`，未获得任何真实渲染结果。PWA 缓存与损坏档案恢复新增测试为 VM 夹具，不代表 Safari 或 Chromium 实测。
- 本轮没有执行 iOS Build、签名、安装、真实游戏账户登录或 Release。所有修改继续留在 PR #1，待审阅。

## 后续安排（未开始，不作为已完成）

| 顺序 | 事项 | 前置条件 / 验收 |
|---|---|---|
| 1 / P0 | 多标签页并发、页面刷新与离线队列交叉写入审计 | 设计不会跨档案覆盖的方案，增加真实双页面并发故障回归；保留现有本机数据 |
| 2 / P0 | 真实浏览器与移动 PWA | 可运行 Chromium 或 Safari；验证六套主题、窄屏、触控、离线、缓存升级与损坏档案恢复入口 |
| 3 / P0 | 多设备、Steam 登录和备份恢复实测 | 隔离测试服务器、真实平台账户及用户许可；记录与官方数据逐项对照 |
| 4 / P1 | iOS 与桌面端实际运行验收 | 明确允许 Build 后用 Xcode/真机与 Windows/macOS 核验，不直接发 Release |
| 5 / P1 | 候选验收、文档与发布评审 | 关闭明确的阻塞项、用户审阅并授权后再决定版本发布 |

每次后续开发先读取本日志、最新分支 HEAD、PR 状态及验收清单；每个阶段结束写入实际证据，环境限制如实保留。

### 2026-12-21 23:30 CST — 远端交付核对

- 本轮分阶段提交：[计划启动](https://github.com/Darkspace-As/PlayLog/commit/2ad0ae1430b3ad777a3822f1b3160ed548bc3b52)、[网络期限](https://github.com/Darkspace-As/PlayLog/commit/82ca7afcdff234fb605b4f12a86cd4cd4cb14eb0)、[档案恢复](https://github.com/Darkspace-As/PlayLog/commit/2cb24433f83bd55f75ac58b49e985ba113495e20)、[PWA 与全量回归](https://github.com/Darkspace-As/PlayLog/commit/f7a92a72f8f9a64f0c477c43c54a3707fa77a36c)。
- 远端 Git 树中本轮最终提交的文件 blob SHA 与本地测试版本一致。main 仍为 `ea6b48c`；[PR #1](https://github.com/Darkspace-As/PlayLog/pull/1) 保持开放，未合并、未发行。
- 本轮源码任务已完成；下一轮从上方后续计划开始，真实浏览器、设备与账号验收仍待具备条件。

### 2026-12-21 23:38 CST — 新的全方位工作计划（规划阶段）

- 已提交 [NEXT_WORK_PLAN.md](NEXT_WORK_PLAN.md)（[计划提交](https://github.com/Darkspace-As/PlayLog/commit/f3990660a3d6b8a3f240b6ba65a4fbb0e43b732e））；重新规划功能、五栏信息架构、UI/UX 设计系统、Web/iOS/服务端/桌面模块化、数据规范、测试与发布验收。
- 下一步建议 R0–R2：基线审计、数据与同步保护、核心页面信息架构及 UI 规范；随后小步模块化与既有功能细化。新增功能候选 C01–C06 独立选型，未获确认不实施。
- 本轮仅调整计划与日志，未修改产品代码、未重新运行测试、未 Build 或 Release；main 仍保持原样。


### 2026-12-21 23:48 CST — R0 批准与交接机制

- 用户批准按 NEXT_WORK_PLAN.md 的 R0–R2 开展，并明确把计划与进度写入仓库供另一位 AI 接手。新增 [AGENTS.md](AGENTS.md)、[AI_HANDOFF.md](AI_HANDOFF.md)，记录当前 PR 分支、模块定位、回归命令、禁止事项、待办与接手方法。
- 工作开始时 PR #1 HEAD 为 6554262，main 为 ea6b48c；本地取得的 Web/Python 源码与远端 blob SHA 比对，基线 111 Python / 17 Node 全绿，核对当前静态壳、单一同步与持久化入口。iOS 未在本环境完整检出及编译。
- 风险：同一浏览器多标签页共享 localStorage，但旧 app.js 各自持有档案快照；后提交的页面可能覆盖前一页数据。另需验证实际渲染、账号和跨设备。

### 2026-12-21 23:52 CST — R1 多页面保护与 R2 UI 规范

- Web 在载入档案和旧版迁移前申请同源排他 Web Lock；无法取得锁的页面显示暂停状态，不正常加载档案或同步。关闭/离开页面释放锁；BFCache 恢复需重新读取。
- 写入和受保护请求前检查原始快照，监听档案/连接相关 storage 事件；冲突暂停，拒绝陈旧快照覆盖，保留编辑窗口。浏览器不支持 Web Locks 时使用保守后备检查，但检查与写入不是原子操作，无法承诺完全避免同时写入；旧版客户端不遵循锁。已发出的网络请求仍可能在服务器完成，原有回执/历史保护继续适用。需要真实浏览器多页、旧缓存与更新并存、移动 PWA 实测。
- 新增 web-multitab.test.js：两独立 VM 上下文/共享存储及模拟锁，覆盖未获锁不迁移、排他、释放后接管、旧页面晚写拒绝、BFCache、无锁时检测陈旧快照和 storage 事件、锁请求拒绝。应用壳缓存版本 v19。
- R2 新增 [UI_SPEC.md](UI_SPEC.md)，包括五页结构与一二级导航、今天/游戏库线框、设计 token、保留 6 布局 8 配色、状态与可访问性验收；首批 Web 同步 live region、导航和搜索可访问名称及键盘焦点样式。未重做五页、未执行真实视觉验收。
- 本轮全量源码回归：111 Python、18 Node 脚本（16 Web）、纽约 DST、Web JS 语法通过；Node 多页面与 PWA 为 VM 测试。历史 Linux 进程冒烟已通过，本轮未重做。Chromium、iOS、账号、多设备未完成实测。
- 下轮：见 AI_HANDOFF.md 中的具体顺序，先补 R1 真浏览器验证准备，再按 UI_SPEC 逐步实现今天/游戏库，之后小步抽核心边界。PR #1 继续审阅，未改变 main、未构建、未发行。


### 2026-12-22 00:36 CST — R2 继续，基线确认

- 用户要求继续。核对 PR #1 起始 HEAD 为 ae5f150；83 个本地已取得的 Web、Python、测试和文档文件 blob SHA 与远端一致。读取 AGENTS.md、AI_HANDOFF.md 与 UI_SPEC.md，按计划先做今天和游戏库的主界面。
- 系统 Chromium 启动器存在，但 /usr/lib/chromium/chromium 及 Playwright 缓存浏览器不存在。继续源码和夹具工作，不以模拟结果当实际渲染。

### 2026-12-22 00:38 CST — 今天 / 游戏库一级页面

- web/stats.js 抽出 todaySummary：按本地自然日和区间并集统计今日、近七天及活跃日；stats.test.js 增加跨午夜、DST 和仅入库排除断言。
- web/app.js 的 todayPage 整理标题及日期、独立今日/近七天指标、电脑记录器、最近游玩与全部足迹，保留统计/年度报告入口；区分无游玩记录、只有导入库、已有记录但近七天无游玩。空状态的新增按钮复用原编辑器，打开不写档案。记录器显示等待、无设备、失败等真实状态。
- 游戏库搜索提前，平台/排序/进度/收藏夹布局收拢；实时可见数量、空库与无匹配提示、清除搜索/全部筛选。清除筛选不改排序或封面墙偏好、不会改档案；保持组、平台时长及记录时长原语义。CSS 显式处理 hidden，避免列表显示规则覆盖隐藏，补响应式按钮与主题 token。没有新静态资源，server.py 白名单和 index.html 加载顺序保持；sw.js 壳版本 v20，已有测试同步更新。
- 新增 web-home-library.test.js 夹具覆盖上述分支、输入和搜索按钮、筛选复位、跳转、统计标签、HTML 转义和档案不变。全量本地：111 Python、19 Node（17 Web）、纽约 DST、Web JS 语法均通过。
- 扩展 web-theme-browser.smoke.js：三宽度/六布局、真实可见搜索结果与清除筛选、空态录入及真实两页 Web Locks 接管；限制仅回环地址、隔离 context 并阻止外网请求、禁用 Service Worker。重试时浏览器启动阶段退出 127（/usr/lib/chromium/chromium: not found），未得到渲染、多页真实或焦点证据；离线 PWA、BFCache、混合版本仍待实测。
- 更新 UI_SPEC、AI_HANDOFF、NEXT_WORK_PLAN、README、PLAN、ROADMAP、RELEASE_CHECKLIST。下一步真实浏览器条件、游戏详情、发现/足迹/我的分批精修，R3 小步模块化。没有改版本、主分支、数据库、真实账号；未执行 iOS Build/Release。


### 2026-12-22 00:54 CST — R2 游戏详情与个人档案启动

- 用户要求继续开发。核对 PR #1 起始 HEAD 为 8c09b60；86 个本地已取得的 Web、Python、测试和文档文件与远端 blob SHA 一致。按 AGENTS 与 AI_HANDOFF 执行第三批源码改造。

### 2026-12-22 00:58 CST — 详情页、草稿及保存回执

- web/app.js 提取 gameDetailPage、platformSnapshot、personalVersions、detailRecordSeed 等函数。标题/封面、实际游玩区间并集与平台最长累计独立展示、空记录与未知明确、各账号/商品快照分离；保留个人档案、资料、成就、各 Steam 商品入口、版本管理及场次。默认优先导入商品 ID；补录根据当前个人版本预填，同一商品有多个不同已知账号时账号留空、不擅自选择。Steam 显示尾号；仍可编辑记录字段。
- 个人档案增加 dirty 输入/挑战跟踪、取消/确认离开和版本切换、重新读取、记录编辑之前确认；保存期间禁用表单，拒绝离开；常规 sync 不重绘脏表单（即使折叠）。保存回执需要正确身份、新 revision、完整有效字段，200 与提交内容相符；409 更新已确认缓存但保留旧编辑草稿。首次通关未填日期用当天，未修改通关日期保留原时间戳；新保存挑战时间写回表单，重复保存不改时间。未加入挑战不会被静默丢弃。beforeunload 为尽力提示，未实现持久化草稿；崩溃、强制刷新、档案安全屏替换仍可能失去当前表单。
- Steam 成就请求增加请求代次、当前账号/商品以及档案/凭据检查，旧响应不能覆盖当前结果；历史保护失败显示明确暂停。CSS 使用现有 token 及移动栅格；无新静态资源，server.py 白名单和 index.html 加载顺序不变，sw.js 应用壳版本 v21。
- 新增 web-game-detail.test.js：合并作品多商品/多账号、时长不叠加、未知/零区分、选择版本、补录、草稿与时间戳、错误/冲突/成功回执、持久化及乱序请求。全量本地回归：111 Python、20 Node（18 Web）、纽约 DST、Web JS 语法通过。扩展 web-theme-browser.smoke.js 的游戏详情与未保存草稿弹窗检查；再次启动 Chromium 失败（/usr/lib/chromium/chromium: not found），未真实渲染或验证 Steam/iOS。
- 已更新 UI_SPEC、AI_HANDOFF、NEXT_WORK_PLAN、README、PLAN、ROADMAP、RELEASE_CHECKLIST。下一步发现页 -> 足迹/统计 -> 我的/设置，在有真实浏览器条件时优先实测前三批页面和多标签锁。不修改产品版本、main、真实账号、数据库，不构建或发行。


### 2026-12-22 CST — R2 发现 / 足迹与统计启动

- 用户批准把下一批两个模块一起开发。PR #1 起始 HEAD 为 fa1df43；87 个本地已取得的 Web、Python、测试及文档 blob SHA 与远端一致。
- 本轮先改发现：区分搜索草稿与已提交查询、地区切换、旧响应、结果空态/错误/加载、追踪地区返回与提醒已读范围；再改足迹：组合搜索和平台过滤、自然日期间与全部记录、跨日场次及统计口径。保持原 API、档案格式和既有主题；追加回归后才提交。


### 2026-12-22 01:12 CST — 发现及足迹两个模块源码完成

- web/discover.js：搜索草稿和提交查询分开、输入保留及清除、计数、分类缺失与真实空结果分开、加载/失败重试、手动刷新；请求代次及同源档案校验，切换关键词与地区时清理旧结果。浏览/收藏详情区域分开，返回恢复浏览区；已读操作捕获提醒 ID 和代次，避免在后续新档案执行第二次写请求。报价来自 Steam 且可能缓存，不填未经提供的时间或价格。
- web/stats.js + app.js：足迹默认当前月/年，可切全部记录，游戏/设备/平台组合筛选贯穿日历、游戏排行、列表和指定日；星期标记/今日/回到今天；日期与滚动区间明确。重叠只计一次，单日时长裁剪但列表保留完整场次；零时长记录保留可编辑，不计实际时长。年度报告指定日入口清除旧筛选，切档案复位足迹及报告状态。无档案格式、API、版本号或新资源变化，静态应用壳升级 v22。
- 新增 web-discover-flow.test.js、web-footprint.test.js，扩展 stats.test.js 与 web-theme-browser.smoke.js。全量 111 Python、22 Node（20 Web）、纽约 DST 和 Web JS 语法通过；Chromium 启动器退出 127（/usr/lib/chromium/chromium: not found），真实页面、Steam、iOS 仍未验收。浏览器脚本新增三宽度六布局的足迹筛选、日期返回及未连接发现页。
- 已同步 UI_SPEC v1.3、AI_HANDOFF、NEXT_WORK_PLAN、README、PLAN、ROADMAP、RELEASE_CHECKLIST。下一批我的/设置，之后 R3 小步拆分核心与页面边界；保留多标签锁、无锁非原子、私人草稿非持久化、实机验证门槛。准备提交现有 PR #1，不合并 main、不构建/发布。


### 2026-12-22 CST — 剩余既有范围启动（R2/R3/R4）

- 用户要求继续开发剩余内容；先完成我的/设置与权限边界、再渐进拆分 Web 核心与页面、补既有功能可靠性和验收契约。起始 PR #1 HEAD b89499e，main ea6b48c；89 个本地相关文件与远端一致。
- 新增候选 C01–C06 具体选型、真实账号与设备、构建/发布/合并仍保留单独确认；本轮不重写三端或不经实测迁移数据。


### 2026-12-22 01:25 CST — 剩余既有功能精修、模块化与回归

- R2 我的/设置：档案与设备、游戏与偏好、数据与维护三组；独立连接页、本机/服务器/等待/暂停、待传和冲突计数局部刷新，密钥不回显，切回本机确认保留缓存。账号状态/空态/重试，设备角色、签发/撤销与一次性码，回执后检查档案、凭据代次和页面；连接码不持久化、切页确认。个人 JSON、记录 JSON/CSV、服务器完整备份明确区别；已有恢复副本、冲突项与安全合并仍在高级设置。
- R3 Web：从原 1220 余行 app.js 抽出 core（API/期限/历史/存储/多页锁）、sync（事件同步）、personal（个人档案及年度报告等）、profile（设置/账号/授权）、pages（今天/库/详情），app.js 约 410 行/32KB；仍用共享全局的经典 JS，不引入框架。服务端拆 journal_schema.py 与 web_shell.py；桌面复用事件回执校验；Compose 挂载新模块。静态路径、HTML 顺序、SW v23 清单有相互一致性测试，加载缺模块停止启动而不迁移档案；旧新缓存混用仍未实测。
- R4：同步在删除队列前校验回执 ID、业务字段及新增 revision；桌面 DELETE 限制原始 body，已替换的条目保留。Web 拒绝畸形历史/可选快照和非整数/负时间，个人导入数量回执须与输入一致；备份导出先校验。具体错误/冲突不覆盖原缓存；不改 API、数据库格式、产品版本。账号及设备、里程碑、记录器状态防迟到响应；服务器已经发出的请求不能保证取消，失败须刷新确认。
- 新增 ARCHITECTURE.md（加载、模块、HTTP/事件契约、时间和身份口径）、verify_source.py（隔离 Python/Node/DST/语法，选配真实 Linux 和 Chromium）；扩充设置/收据/桌面收据、壳与浏览器脚本。实际 112 Python、24 Node（22 Web）、纽约 DST、语法均通过；Linux 独立实进程观测 5 秒并落盘一条完整场次、未包含进程路径。Chromium 启动失败 127（缺 /usr/lib/chromium/chromium），不能声称视觉/PWA/真实 Web Locks 或 Steam 真账户通过。
- 已更新 AI_HANDOFF、NEXT_WORK_PLAN、UI_SPEC v1.4、README/PLAN/ROADMAP/RELEASE_CHECKLIST。R2 五栏源码完成；R3 第一轮结构拆分、R4 本轮核心收尾完成；iOS 深层改造和后端/桌面深层拆分按测试和环境逐步执行。R5 未完成：真实 Chromium/Safari、实机主题、真实账号、Win/macOS、iOS、跨设备、真实恢复/升级；R6 待授权。无锁后备仍非原子，刷新不保证个人草稿和一次性连接码恢复。不实施未经逐项选择的新候选，不 Build 或 Release，不合并 main。

### 2026-12-22 CST — R5 本地真实 HTTP / 恢复验收启动

- 用户确认继续。PR #1 起始 HEAD b47153d，main ea6b48c；复核 101 个已有 Web/Python/Node/文档及 Compose 文件的 blob，全部与分支一致。真实 Chromium 可执行文件与 Xcode 仍不可用；本轮优先隔离端到端演练和 PWA 壳代际风险，不接触个人数据与线上服务。

### 2026-12-22 CST — R5 壳代际保护与隔离恢复演练

- web/index.html、manifest、web_shell.py、app.js、sw.js：静态壳 v24 以精确 ?shell=v24 资源 URL 和 HTML data-shell 标记统一代次；保留无查询路径兼容，拒绝旧代次别名/任意查询。SW 安装先校验网络 HTML 代次，再完整预缓存资源并写根页；正常 waiting/activate，不强制接管旧页面；缓存优先读取已安装代次，网络降级不写入旧 cache；仅处理同源 GET 白名单且无 Authorization。新入口在不匹配 HTML/脚本版本或缺模块时禁止初始化，原档案数据不变。部署仍需停服务后整体更新同一提交，关闭全部旧页面、联网重新打开；v23 及更旧客户端不受新策略控制，未实际验证旧版升级、淘汰或 Safari。
- test_web_shell.py / web-sw.test.js：精确 HTTP 路径、脚本顺序、版本化 manifest、完整安装/失败不写根页、旧代次及认证绕过、缓存优先/淘汰/离线失败、旧 HTML + 新入口不触及存储。新增真实浏览器脚本分支：允许 SW 的独立 context 安装/接管、补录、断网重载并比对 localStorage；原三宽/六布局及多页锁仍保留。
- r5_integration.py + web-r5-integration.js：使用临时 SQLite、回环 HTTP 的真实 API、随机一次性夹具凭据及独立 Node VM Web 客户端（非真实浏览器）与真实 recorder store。桌面首条回执后删除队列；Web A 断网落盘、服务已确认后丢失回执、再次提交不重复；设备 B 读取、同 revision 竞争编辑 409 后仍留本地队列。实际服务 3 个事件 / 2 个场次。在线调用 backup.py 生成新快照、inspect 数量报告不含笔记；停服务生成 restore 候选，同一回环地址启动新档案。验证源/快照文件字节未变、已有文件拒绝覆盖、恢复副本数量一致且身份更换、两旧设备令牌 401；旧 Web 队列自动暂停且原缓存字节不变，明确重新连接后仍隔离；旧桌面队列原样保留，不误传。夹具无个人数据；未演练生产部署或 HTTPS/真设备、真实价格采样。
- verify_source.py 新增 --integration，--browser 使用精确静态注册表。全量证据与剩余验收请见 AI_HANDOFF、RELEASE_CHECKLIST。Chromium 启动器本轮再次退出 127（/usr/lib/chromium/chromium: not found），PWA 安装/真实离线、页面渲染、多标签真实锁、升级、账号、Windows/macOS、iOS 真机、跨设备 TLS 仍是 R5 未解决门槛；不宣称发布就绪，不改产品版本/UI 方案/main、不 Build/Release、不新增 C01–C06。
- 本轮最终回归：`python verify_source.py --recorder --integration`：112 Python、24 Node（22 Web）、纽约 DST、Web/冒烟 JS 语法、Linux 独立真实进程（5 秒，无路径泄露）、真实 HTTP 恢复演练全部通过；--browser 未通过启动门槛。计划、架构、README、交接、路线图和发布清单已更新；Git 仅提交当前审阅分支，main 保持 ea6b48c。

### 2026-12-22 CST — 用户要求最后一次集中收尾

- 核对 PR #1 HEAD 1a9eabc、main ea6b48c、未合并；完整补齐 21 个此前缺失的 iOS 源码/项目文件，130/131 个本地可读 blob 与远端一致（仅未取无关 Accounts.svg）。Swift/Xcode/Chromium 实际可执行程序仍不可用。本轮直接完成可安全实施的源码、性能、验收脚本及最终交接，不冒充实际设备验收。
- iOS：抽离 Foundation-only Session.swift，project.yml 同步纳入；历史行拒绝畸形 ID、负时间、非法区间或 revision；200 回执要求同一 ID、全部事件业务字段、递增 revision 与历史证明，保存确认快照后才清 outbox，错误不清待传；防重复 revision；Archive 缓存验证、独立本机及 outbox 重复 ID 拒绝写入；个人/本机导入数量回执按输入核验。新增 ios-session-contract.swift 和 --swift-contract（Swift CLI 缺失未运行，不是 Xcode 编译），新增 iOS 源码清单及 Compose 路径静态测试。
- Web stats.js：一次合并有序实际游玩区间，再二分查询自然日/月/年/滚动期间。原来全年每格重排全部记录。新 1400 条合成场次逐日与参考扫描比较，重叠/无效/删项/DST/选择柱/平台筛选及输入不变；固定 10,000 条 CPU 基准（Node v24.24.0 / UTC / 五次中位数）：全年 5026.18→74.97ms（29,789,606 秒一致）、90 日 382.58→41.90ms、七日 88.16→6.94ms；搜索 6.39→7.38ms（42 场不变、未优化），不是浏览器或手机端耗时。
- PWA v25 原子代次同时更新资源、入口、manifest、服务器注册表和 SW；安装请求拒绝重定向，新增 v24 绕过与清理验证。--browser 静态夹具增加受控合成次代升级：waiting 时旧代继续保留，关闭控制页后新代激活，原本机记录匹配；脚本语法通过，真实浏览器仍未启动验证。并尝试 Playwright 已安装二进制或 CHROMIUM_PATH。
- 最终收尾档案 FINAL_HANDOFF.md：明确源码状态、统一回归入口、实际性能证据、真实实机验收操作顺序与发布/回滚门槛。已写入 AI_HANDOFF、README、RELEASE_CHECKLIST、架构、计划和路线图。用户可结束当前会话；不要循环重复源码开发，下一位从有真实环境的验收开始。
- 最终命令 `python verify_source.py --recorder --integration --performance` 成功：114 Python、24 Node、DST、Web/冒烟语法、Linux 实进程、真实 HTTP 恢复、10,000 条基准结果一致（重复运行年度 87.33ms、90 日 65.50ms、7 日 9.93ms、搜索 8.21ms）。独立 SW 最后调整测试通过。--browser 实际尝试启动退出 127，缺 /usr/lib/chromium/chromium；--swift-contract 跳过，CLI 不可用。仅提交现有 PR 审阅分支；不合并、不 Build/Release、无生产数据操作。

### 2026-12-22 北京时间 · 开源调研与长期规划启动

- 用户要求全面规划结构、UI、功能。PR #1 仍开放，起点 21c9f00，main ea6b48c。抽核 23 个相关源码及文档与远端一致。保留 0.4 验收状态，本轮只做调研与决策草案。
- 对照历史 B 系列及 C01–C06，查上游说明、公开接口、源码与测试，分别记录可复用思路、数据风险、跨端交付和退出条件。
- 完成 OPEN_SOURCE_RESEARCH.md，对照 11 个上游的项目说明、领域模型、能力接口、测试或官方文档及许可标识，另列一项许可未明确案例。FUTURE_PLAN.md 覆盖产品任务、五栏与桌面、交互草图、身份边界、数据演进、架构、隐私、质量门槛、六周时间盒与 A1–D1 任务。推荐先验证 0.4，再评估 C01 和同步差异、批量整理及 C02。未自动批准新功能或发版。
- 更新项目入口及历史基线说明。本轮仅文档，检查内部链接、编号、上游来源和 Git 变更范围。无运行时代码或依赖变化，未重跑应用测试，文中历史结果来自 0.4 收尾记录。真实设备、账户与发布门槛不变。

### 2026-12-22 北京时间 · 组件与小程序规划启动

- 核对 PR #1 起始 c68bfe9、main ea6b48c 和九份相关文档。原调研与未来规划已在分支上。本轮重排 README，保留完整历史，细化 C03 与小程序开发流程。先做独立的虚构数据示例，正式客户端继续使用原壳和档案。
- 新 README 以标志、已有账号设计图、五栏说明、快速启动、组件示例及 Mermaid 数据流组织。原 342 行完整内容保留在 README_HISTORY.md。新增 COMPONENT_PLAN.md 拆分 M0–M7，明确显隐、添加移除、停用卸载、权限、存储、跨端、实测与回退。
- 新增 miniapps/README.md、两份清单、工作台及 CLI。API 1 仅接收声明式 JSON 和三种虚构汇总指标。编辑器支持布局调整、预览、读写清单，不连接正式客户端；布局仅本页有效。仅在独立目录运行，未修改 Web 壳、应用版本、授权及档案。
- python verify_source.py 通过 114 Python、25 Node、纽约 DST 和语法。新增 miniapps.test.js 覆盖字段拒绝、CLI 重复、零值与未知、排序及最小 DOM 事件。独立回环 HTTP 测试页面与四个资源均为 200，手册样例清单、文档链接和 Markdown 解析通过。环境无可执行 Chromium，未验证真实浏览器外观、下载重开、GitHub 最终渲染、iOS 或多端。下一批 M1 先提取周趋势和默认布局对照。

## 2026-12-22 · Web 首页 M1–M3

- 开始前核对 PR #1 开放，分支 fix/web-storage-durability 基线 9271228，main ea6b48c。合并推进内置组件、首页编辑与本机偏好，保持小程序实验区独立。
- 实现 web/pages.js 五项内置组件和惰性渲染，web/app.js 接入草稿控制、拖放和跨页面提示。单独保存当前档案布局，遇到冲突停止覆盖，配额失败保留草稿，未知版本只读，损坏可导出后重置。壳 v25 → v26，产品版本不变。
- node web-widgets.test.js 及 python verify_source.py --integration 通过。114 项 Python 测试、26 个 Node 脚本、纽约 DST、JS 语法与回环 HTTP 同步、恢复和记录器集成通过。更新 README、接手说明及 M4 分解。
- --browser 启动失败，/usr/bin/chromium 找不到 /usr/lib/chromium/chromium，退出 127。三宽六布局脚本已扩展，视觉、触摸、真实 PWA 升级与多端仍待验收。未发行，未合并 main。

## 2026-12-22 · M4 内置小程序

- 核对 PR #1 开放，分支 fix/web-storage-durability 基线 a257848，main ea6b48c。开始接入「我的七天」管理、授权、详情与首页固定，外部清单仍留在工作台。
- M4.1–M4.3 完成 Web 代码。新增 web/miniapps.js，启用与只读授权分开，固定位置复用首页布局，授权按档案本机保存。合并重叠区间，渲染器仅接收总分钟和活跃日。历史暂停立即刷新旧视图，保存失败当前页暂停读取。壳 v26 → v27。
- 新增 web-miniapps.test.js 并扩展浏览器流程。python verify_source.py --integration 通过 114 Python、27 Node、纽约 DST、语法及回环 HTTP。--browser 启动时找不到 /usr/lib/chromium/chromium，退出 127。未完成真实浏览器、触屏和 iOS 验收。
- README、作者手册、架构、计划、验收与交接已更新。下一步 M5 本地 JSON 预览、安装、升级授权和卸载。产品版本不变，未合并 main 或发行。

## 2026-12-22 · M5 本地清单安装

- 已核对 PR #1 开放，fix/web-storage-durability 基线 ac9be61，main ea6b48c。开始复用 API 1 校验，接入本地预览、安装、权限变更、首页固定与卸载。
- 实现 Web 壳 v28，工作台 API 1 校验器随壳分发并由测试检查一致性。选择本地 UTF-8 JSON 后先显示模拟预览，首次安装默认关闭，启用与授权分开。可下载 footprint.json 同内容示例。真实数据仅支持七天分钟和活跃日，待玩计数只在工作台演示。
- 同 ID 更新检查版本与指标差异，扩权清除原授权。固定、隐藏、撤销授权与卸载按浏览器和档案隔离。卸载第二次写入失败时尝试恢复未被他人修改的布局，两键不能保证崩溃原子性。
- node miniapps/check.js miniapps/examples/*.json 三份通过。python verify_source.py --integration 通过 114 Python、28 Node、纽约 DST、语法和回环 HTTP。新增 web-local-tools.test.js 覆盖真实脚本顺序下的 VM 冷重开、错误清单、更新、卸载回滚和迟到文件。--browser 找不到 /usr/lib/chromium/chromium，退出 127，真实文件选择与 PWA 离线重开待实测。
- 更新 README、开发手册、架构、验收、计划与 AI 接手说明。下一步 M6 跨端契约与实机验证。未改变产品版本、合并 main 或发布。

## 2026-12-22 · GitHub 链接与 M6 跨端接入

- 已核对 PR #1 开放，fix/web-storage-durability 基线 f40ef4a，main ea6b48c。保留文件选择，增加公开 GitHub 清单链接导入，并推进 Swift 清单、七天统计、原生页面和验证。
- Web 壳 v29 与 server.py CSP 同步更新。支持公开 GitHub 文件页和 Raw 直链，保留文件导入。无凭据，拒绝重定向，12 秒超时，流式上限 8192 字节，旧请求取消及代次保护。两种来源共用预览与更新授权。
- M6 新增共享清单、链接与跨日样例，Swift Foundation 契约入口，SwiftUI 管理页与首页固定、文件和链接导入。复用原有自然日合并算法，iOS 工程清单已更新，产品版本未改。
- python verify_source.py --integration --performance 通过 114 Python、28 Node、纽约 DST、语法、回环 HTTP 与万场模拟。七天汇总中位数 8.86 ms，仅 CPU 样例。链接响应由模拟提供，未实测公网下载。--swift-contract 缺 swift CLI，--browser 缺 Chromium 实体，iOS 尚未编译及真机验收。README、手册、任务及接手文档已同步。

## 2026-12-22 · M6 验收准备和 M7 功能收尾

- 核对 PR #1 开放，分支 fix/web-storage-durability 基线 2ca7cd8，main ea6b48c。按组件计划推进待玩、回忆、价格、年度卡与补录等扩展。优先复用既有游戏身份和统计口径。
- Web 壳 v30 新增 recaps.js。五个可选卡片、固定补录模板、多账号与重叠保护、周目和目标、待玩与收藏推荐、那年今天、月度回顾、地区价格与发售、匿名年度卡 PNG/SVG 与内置布局包。409 校验服务器响应后本页对照，保留原队列。只新增 library.backlog 一项授权。新增 dashboard.json。
- iOS 新增 Recaps.swift，接入待玩、回顾、周目、倒计时、年度卡与待玩清单授权。工程文件清单验证通过，未实际编译或装机。
- 万场十卡编辑脚本重绘 P95 最初 297.4 ms，改为同档案、同日、同状态下复用草稿统计，复测 8.8 ms，最终完整回归 14.3 ms。非实机延迟。
- python verify_source.py --integration --performance --recorder 通过 114 Python、29 Node、DST、语法、Linux 实际进程和 HTTP（含双方 409 内容）。四个示例清单及 JavaScriptCoreGTK 模拟视图通过。--browser 缺 Chromium 实体，Swift CLI、Xcode、实际联网与玩家任务仍待验收。详见 M7_ACCEPTANCE.md。0.4 未升版，未合并 main 或发布。

## 2026-12-22 · 合并与首个预发布

- 用户明确授权重写 README、合并主分支、Build 和 Release。已核对 PR #1 头 aaf4221、main ea6b48c，PR 可合并。当前无历史 GitHub Release。将可验证的 Python/Web 交付范围定为 v0.4.0-rc.1，iOS 仍需编译、签名和实机验收。
- 重写 README，新增 RELEASE_NOTES.md 和 build_release.py。按白名单打包，数据库、账号配置、密钥、缓存及游戏路径不进入安装包。Web pyz 真实启动，全部静态资源逐一核对。桌面 ZIP 校验模块加载，未宣称 Windows/macOS GUI 或 iPhone 通过。
- 回归通过 114 Python、29 Node、Linux 进程、隔离 HTTP 备份恢复与冲突处理、性能及 JavaScriptCoreGTK 模拟视图。GitHub Release 状态以仓库 Releases 为准。

### 2026-12-22 · 合并后构建
PR #1 合入 main（5e1a8b2）。[首次流水线](https://github.com/Darkspace-As/PlayLog/actions/runs/50943239294) 已发布三个 Python/Web 包和 SHA256SUMS。iOS 在 Library.swift:361 跨行拼接处报错，修正运算符空格并独立重跑模拟器编译，保留现有发布附件。

第二次 Xcode 构建发现错误状态被 catch 隐式变量遮蔽、PlayReport 缺少主题色及视图类型推断超时。显式写回模型，拆分授权设备、发现榜单、回顾候选和补录标题，并修正 Section 标题写法。重新运行模拟器 Release 编译。

第三次编译仅剩 Discover 推荐网格推断超时。拆出榜单结果、推荐与网格，保持前四项、动态字号单列和原有排序。114 Python、29 Node 及集成、进程与性能检查通过。

**2026-12-22 · 发布结果**　[PR #1](https://github.com/Darkspace-As/PlayLog/pull/1) 已合入 main。[v0.4.0-rc.1](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-rc.1) 基于 5e1a8b2，三个 Python/Web 包与本地 SHA-256 一致。iOS 请取 main 的 d729b16 或后续版本，标签源码未含编译修复。[模拟器 Release 编译](https://github.com/Darkspace-As/PlayLog/actions/runs/50944312162) 和 Swift 契约通过。尚无签名 IPA，下一步为真机、真实浏览器及桌面 GUI 验收。下文旧状态仅作历史记录。

最后一次 python verify_source.py --integration --recorder --performance 返回 0。未更改既有标签和附件。

### 2026-12-22 · 手机优先
用户指定 iOS、Android 为主要交付。保留 rc.1，新增移动预发布。计划构建 iPhoneOS 未签名 IPA、Android 离线 WebView 测试 APK，分别校验平台与签名，记录安装和升级限制。

已加入独立移动工作流、Android 本地壳、系统文档选择与导出、iPhoneOS 构建和安装手册。两端均成功后才创建移动预发布。

首轮 Android 构建找不到 PATH 中的 sdkmanager，改用 SDK 绝对路径。打包时隔离 Storage.key 同名方法并拦截离线版服务器连接入口。

iPhoneOS 编译与平台检测通过，修正 lipo 参数顺序。Android SDK 路径已确认，改用 JDK 8 API 编译 lambda，同时使用 Android 平台类路径。

**2026-12-22 · 手机优先**　[移动预发布 v0.4.0-mobile.1](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-mobile.1) 已基于 853b804 发布。[工作流](https://github.com/Darkspace-As/PlayLog/actions/runs/50945890224) 验证 Android 本地 WebView APK 的临时 v3 签名、入口与资源，以及 iPhoneOS 未签名 IPA 的 arm64 与归档。下一步按优先级验证 Android 真机离线新增、重启与导出恢复，确定长期签名，再用 Apple 开发团队签名验证 iPhone 真机及 TestFlight。未经验证不得宣称真机通过。详见 [安装说明](MOBILE.md)。

### 2026-12-22 · iOS 实机反馈优先
先修错误平台路由、账号隔离与保存、Steam 本机导入，再处理主机平台入口、同步备份、底栏顺序、发现分页与相关性。Android/Web/电脑本轮不做功能改动。未经真实登录验证不得宣称平台打通。

第一批将登录路由与独立 WebKit 持久化空间绑定，修正非 Epic 回退 GOG 的错误、本机隐藏 Steam 和地区路径识别。Steam 本机只解析游戏页可见商店链接，Switch 仅官方页，PSN/Xbox 仅本机 ID。新增账号解析夹具。等待 Xcode 与实际平台验证。

第二批将游戏库和足迹交换，支持五栏拖动与持久化。当前档案、待同步队列与两种备份归入同步与备份，新增本机游戏库和场次文件合并。iCloud Drive 与文件提供商是手动文件操作，未启用后台同步。

第三批发现页从精选列表改为按榜单请求 Steam 公开搜索分页，失败时回退旧数据；支持手动刷新、换词取消、结果去重、别名与本地相关性补充。接入 Swift 分页和匹配夹具，iOS 构建号 2。

第四批增加网页登录窗口跳转和网络错误反馈，GOG 首次列表请求失败时允许核对可见游戏卡片，Steam 自动预览，PSN、Xbox 分开保存 ID 并由用户主动打开外部资料页。首次三批编译、模拟器与 Swift 搜索夹具通过。追加可选公开商店分页联调。

## 2026-12-22 构建验证

- 源码 6f98c90。[iPhoneOS 编译、arm64、IPA 检查](https://github.com/Darkspace-As/PlayLog/actions/runs/50949133107) 与 [模拟器编译、Swift 夹具和公开商店测试](https://github.com/Darkspace-As/PlayLog/actions/runs/50949133082) 均通过。
- 热销第一页 25 条，第二页 25 条且包含新增 AppID。别名老头环返回 25 条，包含 1245620。公开商店检查不涉及个人账号。
- 114 个 Python 测试、29 个 Node 脚本、JS 语法、DST、进程、集成与性能检查通过。JavaScriptCoreGTK 六种模拟流程通过，不覆盖真实 WebKit 登录。
- [构建 2 归档](https://github.com/Darkspace-As/PlayLog/actions/runs/50949133107/artifacts/17501353644) 是有保留期限的 GitHub Actions ZIP。下载归档 SHA-256 为 ec989f8c1f77bcda9b36eda192d9cbde5754ff88edd1c78f1cf0448922cd1feb。未覆盖旧 Release，无 Apple 分发签名。真实设备、真实账户及 iCloud 文件恢复未验收。

### 2026-12-22 · iOS 三项 P0 并行范围
本轮以本机为唯一新增存储位置。P0-1 处理三平台登录读取与错误状态。P0-2 按平台和账号保留昵称、头像、预览、更新时间和断网状态，迁移构建 2 的 UUID，防止串号。P0-3 接入主机账号可见数据与本地导入。验证范围包括重启恢复、多账号重复游戏、失效与残缺数据。延后云同步、服务器、Android。

实现受文件保护的本机账号账本、原有 UUID 迁移、展示昵称与照片、本机游戏预览、跨次选中项与读取失败状态。Steam 可按账号开启公开页前台检查，仅自动更新已入库游戏。主机账号按独立档案保存，提供网页可见卡片试读、Vision 本机截图核对、手动补充与入库。待实际 Xcode、隔离存储测试及真实平台验收。

首轮真实 macOS Swift 运行在首次读取时抛 NSCocoaErrorDomain 260。仅将 Cocoa 的文件不存在错误按首次使用处理，其他读取失败仍拒绝覆盖，并把夹具生命周期收进函数。补充四个平台的网页样本测试。

iPhone 编译反馈账号进度文本类型推断超时，已抽出行视图与格式化函数。新增真实 iOS 模拟器 XCTest 检查账号文件重载和 WKWebsiteDataStore 标识。

## 2026-12-22 · iOS 构建 3 验证与交接

- [iPhoneOS 构建](https://github.com/Darkspace-As/PlayLog/actions/runs/50951331715) 基于 a6e1c08，通过 arm64、归档检测。[下载 ZIP](https://github.com/Darkspace-As/PlayLog/actions/runs/50951331715/artifacts/17502830864) 解压后是未签名 IPA。归档 SHA-256 为 8c8d430a5e29365528bed3869bd9a6765406d9fa26007a617411331fc7eedf4b。Actions 附件有保留期限，旧 Release 保持原样。
- [Swift 与模拟器检查](https://github.com/Darkspace-As/PlayLog/actions/runs/50951331754) 通过。Swift 测试从构建 2 格式迁移，重新读取文件，检查三份同名游戏的独立时长、身份变更、陈旧写入、数据损坏、账号范围隔离与奖杯计数。模拟器运行 PlayLogTests，覆盖浏览器数据存储标识、登录路由与 iOS 文件重载。使用隔离测试数据，没有操作真实用户账号。
- 114 个 Python 测试、29 个 Node 脚本及集成、进程、性能、JavaScriptCoreGTK 模拟流程通过。网页夹具验证 Steam 时长、PSN 奖杯、Xbox 成就、Switch 时间、Epic/GOG 解析。网页夹具不能确认真实平台 DOM 或访问权限。
- 待验收包括六平台真机登录及真实数据覆盖率、App 终止重开后的平台登录有效期、自动检查与大量游戏的性能、不同语言截图识别。依赖平台授权的完整奖杯和成就同步未完成。下一轮先核对实机再决定是否增加 iCloud、网盘、服务器及 Android。

### 2026-12-22 · 本机之后的同步与 Android
确认 main 为 505ea21。安排第 4 版跨设备快照，优先 iCloud 云盘和系统网盘目录，使用分设备文件、预览、冲突保留和显式配对。接入可选自建服务存取与 Android 文件交换。账号登录数据和服务器密钥不进快照。旧版独立文件备份及当前服务器事件流保留。

构建 4 本机迁移文件、系统文件夹授权、前台定时交换、手动接收与设备配对已接入。新增个人档案校验、冲突保护与 iOS 测试。服务器快照入口需配合同版后端。

可选的服务器快照接口已增加档案所有者、档案 ID、历史证明、设备版本校验。HTTP 实测首次写入、下载、旧版本拒绝、档案不匹配及普通设备隔离均通过。Android 在 APK 中新增跨设备文件导入与导出，Node 测试生成互通样本，交给 Swift 解码。

### 2026-12-22 · 构建 4 验证

- 基于 [8c95be3](https://github.com/Darkspace-As/PlayLog/commit/8c95be3d9d09ffcc437208155cc6f3ddf7540667) 的 [双端构建](https://github.com/Darkspace-As/PlayLog/actions/runs/50953791602) 通过。下载使用有保留期限的 Actions 归档。未覆盖原 Release，未部署外部服务器。
- [iOS 测试](https://github.com/Darkspace-As/PlayLog/actions/runs/50953791547)通过，5 个 XCTest 零失败，包括 Android 导出文件解码、网页存储隔离、新设备不复制网页登录标识、已配对更新和双端冲突保护。
- 本地 116 个 Python 测试、29 个 Node 脚本、Android 专项 Node 测试、集成、进程、性能和六种模拟视图流程通过。自托管包重建、解压与 SHA-256 复核通过。
- iPhone 归档 SHA-256 为 c00b5bf82a33a0460ab4627a8d32e2cb009feb5607393a534b0946d9e77468cc，Android 归档为 d29d4c876e26952e932b9f113864b0ab97702c60ebd6b2664a1f3c2063ef4244。
- 下一步按指南实测两端文件交换、iCloud 与目标网盘目录授权、冲突后恢复、真实 HTTPS 服务及 Android 签名升级。平台登录、官方主机接口仍按账号手册列出的限制验收。

### 2026-12-22 · 构建 5 计划
以 743556d 为起点。按优先级修复 iOS 多账号刷新、页面状态和冲突提示，运行六类账号的 WebKit 页面样本和两端目录交换测试。Android 增加原生操作入口与系统授权文件夹前台同步，验证同源数据交换。没有真实平台登录与主机合作授权、Apple ID 双机环境，不以样本通过代替真机结论。

- iOS 增加账号概览、按账号进度、手动更新与停止。账号页在前台每分钟检查一次，只查询明确选择的 Steam 公开资料。成功间隔 30 分钟，失败间隔 5 分钟，手动最短间隔 10 秒。遇到切换、后台或版本变化时丢弃过期结果。
- 目录同步保留最近冲突并可手动清空，一台设备失败不影响其他设备。加入刷新调度、WebKit 六站点样本与同目录两设备损坏保护 XCTest，等待 CI。

### 2026-12-22 · 构建 5 Android
- 原生快速记录、最近五局、已有别名选择和设备同步工具栏。通过本地页面的唯一档案写入路径保存，检查重叠、活动草稿、档案锁及远程档案状态。
- 用户授权私有文件夹后每分钟前台发布本机快照。校验旧版摘要、临时文件和写后回读，发现外部改动停止替换。其他设备由用户选择、预览、确认后增量合并。保留手动导入导出。
- Android JS 专项测试已过，加入实际安装 APK、快速记录、强停重开与导入导出入口的 CI 模拟器测试。尚待 CI 验证。

### 2026-12-22 · iOS 公开资料入口
- d278bdd 的 iPhoneOS arm64 构建及模拟器 8 项测试均通过，含六站点 WebKit 合成样本。116 项 Python 测试、29 个 Node 脚本、Android 专项、集成、进程、性能及六个合成视图通过。
- 本机可用 17 位 SteamID64、Steam 社区资料链接直接请求公开游戏。PSN、Xbox 兼容 ID 与指定域名的玩家资料链接，仅取玩家标识重建目标地址，校验身份后预览。新增 URL 来源及格式回归测试。Switch 保留用户主动读取。此功能不提供官方平台认证。

### 2026-12-22 · 实际浏览器验证
- 工作区的 Chromium 启动脚本缺少浏览器二进制，直接运行失败。增加独立的 GitHub Chrome 测试任务，使用回环静态页面、合成记录和临时依赖目录，检查布局、离线升级与多窗口写入保护。

### 2026-12-22 · Web 本机模式修复
- Chrome 首轮在小程序链接框超时。定位到浏览器 Storage.key 方法被当作已配置的服务器连接，本机档案因此禁用工具。用 getItem / setItem / removeItem 访问原存储项，保留旧档案和测试用普通映射。Android 仍禁用远端连接。
- Web 壳统一到 v31，更新离线安装、失配和归档测试。增加真实 Storage 形态的连接读写与移除检查。29 个 Node 脚本与 116 个 Python 测试已通过，等待 Chrome 和新版 Android 验证。
- iOS 4d110af 增至 9 项 XCTest，全部通过，包含 Steam、PSN 与 Xbox 公开链接的提取与来源校验。

### 2026-12-22 · 首页小程序回归
- v31 Chrome 验证已通过链接导入、授权和固定。随后发现「我的七天」在首页显示统计却缺少进入详情按钮，原测试直接调用动作漏检。v32 修正首页渲染参数，增加对实际按钮的断言并更新整套离线资源代次。

### 2026-12-22 · Android 测试环境
- 首轮模拟器在启动时找不到 mobile.ini，未执行 APK 测试。统一 avdmanager 和 emulator 的设备目录，检查生成的配置和进程，启动失败提前报告日志。已生成的 IPA 与 APK 编译结果不受此错误影响。

### 2026-12-22 · 浏览器离线控制
- Chrome 在 320、390、1120 像素下的六种布局、持久化、双标签页锁与交接均通过。离线测试在重新加载后未取得控制权。测试改为等待 Service Worker 真正进入 activated 状态，以主机解析规则隔离外网，移除离线上下文的请求拦截，保留离线重载与跨代升级断言。

### 2026-12-22 · Android 冷启动
- 修正虚拟设备位置后模拟器和 APK 启动成功，但 WebView 冷启动阶段系统尚未提供界面树。等待界面就绪，定时读取独立临时目录中的新界面树，忽略未生成或不完整的临时文件，继续严格核对录入、强停和恢复结果。

### 2026-12-22 · 首次离线导航
- 第二次 Chrome 检查中页面重载仍未受控，服务器日志显示重载和缓存安装并发。改为直接等待 Service Worker 的 ready 和 activated，再离开首个不受控页面并重新导航到作用域，断言控制器的完整脚本地址。保留后续断网重载测试。

### 2026-12-22 · Android 重开验证
- 首次进入快速记录并填写成功，强停后的第二次启动遇到系统桌面仍在前台。增加强停前已保存验证、旧进程退出检查、系统 Launcher 启动、窗口焦点与崩溃记录检查。强停后必须再次查到测试游戏名和 30 分钟时长。
- Chrome 50957684328 已通过全部三种宽度、六套布局、双页面写入保护、断网重开、缓存升级与原记录保留测试。

## 移动构建 5 · 验证记录

- [iPhone 与 Android 构建](https://github.com/Darkspace-As/PlayLog/actions/runs/50958506022) 生成 iPhoneOS arm64 未签名 IPA 和临时签名 APK。Actions 归档有保留期限。历史 Release 保持不变。
- [iOS 模拟器](https://github.com/Darkspace-As/PlayLog/actions/runs/50956097172) 9 项 XCTest 全部通过，覆盖独立网页存储、六平台合成样本、三类公开资料入口、刷新间隔、同目录两个设备标识、损坏文件保护、Android 样本解码和合并冲突。
- [Android 35 模拟器](https://github.com/Darkspace-As/PlayLog/actions/runs/50958506022) 已安装本次 APK。原生快速记录后检查游戏名，强制停止进程后重新启动，核对游戏名、30 分钟时长和手动导入导出入口。系统文件提供程序和网盘仍需单独实测。
- [Chrome](https://github.com/Darkspace-As/PlayLog/actions/runs/50957684328) 通过 320、390、1120 像素下的六套布局、双页面写入保护、离线重载、缓存升级和档案保留。
- 本地通过 116 项 Python 测试、29 个 Node 脚本、Android 专项、六个 JavaScriptCore 合成流程、进程记录、HTTP 集成和性能回归。另用临时证书和临时数据库在回环 HTTPS 下运行两个移动快照测试。桌面、便携和 Web 三个自托管包重建并核对摘要，未部署外部服务。
- iPhone ZIP 的 SHA-256 为 `0f8260e2cf217ae5ae179b874352f0c0d667c8e155488d963446a321b87135f8`。Android ZIP 为 `50b13622acfa9bcd886248e75b32db7576a7be35beca81a96660544c7335dd20`。摘要对应归档，解压后的文件摘要不同。
- 待实测范围包括六平台真实登录与完整数据、主机官方授权、iCloud 双机、第三方网盘、设备签名升级、低端机性能和公网服务。按 [实机表](IOS_ACCEPTANCE.md) 保留脱敏结果。

### 2026-12-22 · 构建 6 计划与图片排查

- 从 7407746 开始。按两批共 16 张参考图拆分「我的 → 平台与账号 → 玩家游戏库 → 单款统计」，账号卡片横滑切换，导入、调整资料与移除放在独立操作中。发现、商店详情和小程序同步调整。
- 已定位旧版图片缺口。账号页没有渲染候选封面，Epic 只取名称和 ID，GOG 部分图片无扩展名，搜索结果忽略图片，单个 Steam 固定链接失效后无其他尺寸。先修数据和缓存，再接到页面。
- 不提交个人截图、账号或订单。未返回的成就、价格、好友和时长不以模拟数字填充。

### 2026-12-22 · 构建 6 账号与图片
- 我的、账号页增加玩家横滑卡片。全屏账号资料下分游戏墙、可排序列表、单款统计和管理。保留账号独立存储、选中项、截图补录、公开资料和导入确认。
- Epic 和 GOG 读取可用商品图，主机读取条目图。新增按展示比例选择图片、备用地址、请求合并和本机缩略图缓存。无图时支持按游戏主动搜索并选择封面。更新缺图条目保留旧图。
- 增加 Node 数据测试、Swift 搜索与账号测试、仅使用合成账号的模拟器组件预览，记录公开首选图片解码数。验证中。

### 2026-12-22 · 构建 6 发现、详情和工具

- 发现首屏改为横滑精选海报、四个榜单入口和双列游戏图。榜单与搜索保留来源缩略图及折扣，支持隐藏已拥有、仅折扣与重置。商店增加可点击的截图缩略图和 DLC 横向图片列表。
- 小程序从导入表单改为收藏、最近打开、已安装和内置示例。支持搜索、单独管理与授权。收藏和固定首页独立，按档案隔离。示例安装前仍需预览与确认。

### 2026-12-22 · 首次绑定与读取进度

- 首次打开使用手柄插画和分平台网格，保留 Steam ID 入口。网页读取阶段显示实际页码、去重条目数和保存状态，未获取的数据不模拟进度。
- 第一轮真机目标编译成功，模拟器 11 项测试通过，公开 Steam 横图和竖图解码 12/12。随后导出预览时遇到模拟器已关闭，改从测试目录复制产物，新增首次使用页面预览与内置小程序清单验证。

### 2026-12-22 · 旧库补图与发现页预览

- 缺图账号增加分批搜索，一页最多 12 个标题，用户先看名称再主动查询。唯一同名结果可勾选复核，保存只更新空封面，不改平台 ID、时长、入库状态或已有图片。
- Steam 图片默认地址改为首轮模拟器已解码的地址，保留旧地址作备用。发现页和测试使用相同的推荐大图及卡片组件，图片探测加入 6 张背景图。
- 已通过 Node 平台样本、主回归、集成、记录器、性能、Android 数据传输与 JavaScriptCoreGTK 测试。已在 IPA 内核对三份内置示例资源。新增模拟器测试待执行。

### 2026-12-22 · 构建 7 账号和跨设备保护

- 核对 main 7aa8e99，PR #1 已合入，无其他待审 PR。上一版 [iOS 测试](https://github.com/Darkspace-As/PlayLog/actions/runs/50963254322) 13 项通过，18 张公开图片首选地址解码通过。[移动构建](https://github.com/Darkspace-As/PlayLog/actions/runs/50963254344) 与 Android 35 模拟器通过。以下改动独立验收。
- 复现同一 Steam 游戏前置商店链接吞掉 90 分钟时长，修复卡片优先级和地区数字。增加 Epic、GOG 分页中断样本。iOS 核对页区分本轮和留存，重新浏览保留勾选，自动更新仅使用本轮字段，新建账号避开旧场次的账号名。
- 复现相同统计数可以确认另一份 Android 数据，改为单次确认原预览。iPhone 检查合并前的本机及来源内容、目录授权和配对基线，防止旧修订回退、同标识不同别名以及外部改写本机文件。未改变跨设备文件版本。
- 本地 116 项 Python、30 个 Node 脚本、Android 传输、夏令时、真实 Linux 进程、HTTP 双客户端与恢复、万场性能、JavaScriptCoreGTK 六个合成流程通过。本机 Chromium 可执行文件缺失，浏览器和移动测试交给独立发布任务。
- 用户已授权构建与发布。v0.4.0-rc.2 以同一提交准备 iPhone、Android、桌面、Web 和整合包。发布依赖模拟器、浏览器与打包回归。未使用私人账号、签名或生产数据库，真机和云盘验证保留。

### 2026-12-22 · iOS 构建 7 反馈整改计划

- 新任务按 [#2](https://github.com/Darkspace-As/PlayLog/issues/2) 优先。核对三个分支和已合并 PR #1。main 为 7aa8e99，构建 7 的 c9d94b5 领先一个提交，本轮基于后者单独审阅，执行顺序见 [NEXT_WORK_PLAN.md](NEXT_WORK_PLAN.md)。
- 代码检查发现版本管理在过滤、比较标题及绘制行时反复创建全库 GameIdentity。记录页只有手填输入，名称或平台变化会清除商品 ID。账号界面分别维护网页开关和选中资料，需要核对平台、别名与显示状态。
- 保留旧数据、权限及六套布局。尚未取得真实 Epic 缺项样本和原设备复测结果，暂不关闭问题或触发发行。

### 2026-12-22 · 记录选库和版本管理

- 选择游戏时按平台、商品 ID 或原名、账号分开，最近游玩优先。只带入游戏身份和封面，保留当前场次的时间、设备、笔记和修订。手填修改独立处理。
- 游戏库两个工具栏按钮改用明确的导航目标。版本管理在后台为每份快照生成一份索引，查询和排序复用标题、平台和成员。合并仍检查修订并保留未显示的历史成员。
- 基线通过 116 项 Python、30 个 Node 脚本、DST、真实 Linux 进程、回环集成及性能检查。新增同名多账号、版本合并和万条版本测试。让修复分支复用模拟器检查，打包与发布条件不变。等待独立验证。
