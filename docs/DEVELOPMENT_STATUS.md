# 开发状态与成果记录

**2026-12-26（UTC+8） · 暂时冻结 · iOS 0.4（Build 9）未签名候选**

[项目首页](../README.md) · [恢复路线图](ROADMAP.md) · [文档索引](README.md) · [归属约定](integration/OWNERSHIP.md)

本页记录停止开发时可以核实的状态。上一份[封存交接](development/FROZEN_STATUS.md)和各轮看板保留当时的事实。旧文中的“继续开发”“待 Xcode 编译”“未生成候选”只代表当时，既不能覆盖下述新证据，也不授权恢复工作。冻结动作只整理文档及保存 Git 历史，没有重跑大规模构建。

## 1. 交接点与版本身份

**已保存的冻结点**　[主线合并 `b27fd4dda552caafa71e2176e9c4379b4ce5258e`](https://github.com/Darkspace-As/Olog/commit/b27fd4dda552caafa71e2176e9c4379b4ce5258e) 以旧主线和[整合文档 `80e16f45a464ff58f7e016b6221a9b215e115fed`](https://github.com/Darkspace-As/Olog/commit/80e16f45a464ff58f7e016b6221a9b215e115fed) 为双亲。GitHub 返回的正式仓库地址为 [Darkspace-As/Olog](https://github.com/Darkspace-As/Olog)，与原 Darkspace-As/PlayLog 的仓库 ID 同为 `1504682548`。合并后仅校正文档地址和冻结记录，两个分支共享同一交接提交。可用 `git log -1 --format="%H" --fixed-strings --grep="Record PlayLog freeze provenance" origin/main` 定位该提交。应用名称和包标识未改。

| 分支 | 冻结整理前核对的远端 SHA | 用途 |
| --- | --- | --- |
| `main` | `d0a4bc0def087dffe858d5c376ac1def0126105a` | 冻结合并前的默认分支，包含早先游戏和 Agent A1–A8 整合 |
| `integration/multi-app` | [`10f6d8266dc03a55c851e128ad501b310aff68b2`](https://github.com/Darkspace-As/Olog/commit/10f6d8266dc03a55c851e128ad501b310aff68b2) | 唯一对应下方三工程验证和 IPA 的代码提交 |
| `Games` | `e27832729ff98816432d0af0c0fa6c350e73c39f` | 游戏业务，大小写敏感 |
| `feat/book-prototype` | `aee8228724a6f63c72c28ccd57a457c90f4f4fa0` | 已继承书籍原始上传 `d2a036c5008076beb4feddcfbc84dc01b4323c16` |
| `feat/film-prototype` | `9ee847756d49d36b8f42e3184bc056c95ee8e812` | 独立影视包及开发宿主 |
| `feat/agent-windows-ready` | `261a3a4e703f1734eb71b50fb0913dfbd7a7301e` | 独立 Windows 0.7.1 工作，草稿 [PR #17](https://github.com/Darkspace-As/Olog/pull/17) 指向 Games，未合入候选 |
| `ci/runner-diagnostic` | `0a130bd813fcf93591bcb76b1b91eb40db4c229c` | 诊断分支，单独保留 |

- 冻结前盘点 25 个远端分支、3 个标签和 3 个历史预发行版。游戏、书籍、影视三个分支头均为验证 SHA 的祖先。`main` 对该 SHA 的独有提交数为 0，另一侧为 438。独立 Windows 工作和诊断分支不纳入本次冻结合并。保留全部历史引用。
- 冻结交付以 `integration/multi-app` 的文档提交和 `main` 的双亲合并提交记录，不改写候选身份。以下命令可从历史找回准确的冻结 SHA。第一父为上述旧主线，第二父为冻结文档头。核对与验证提交之间的差异应仅有 Markdown。
- 整理前检查 `host`、`games`、`books`、`film` 和 `auth8` 至 `auth11` 共 8 个工作树，未发现待保存的修改或未跟踪源码。忽略项仅见 Python 缓存与 FilmLog 的 `.build`。本地 `feat/book` 和 `feat/shell-oauth-r8` 至 `r11` 的提交均已进入整合历史。未清理工作树、分支或进行数据迁移。
- 交付机工作区的 `outputs/PlayLog-10f6d8266d/` 在 Git 外，包含 `ios/PlayLog-iOS-unsigned.ipa`、`ios/BUILD_INFO.txt`、`ios/SHA256SUMS`、`index.html`、`evidence.json`、`screenshots/` 和 `PlayLog-native-evidence.zip`。克隆仓库不会附带这些文件。未将本地凭据、原始数据库或测试二进制上传到源码仓库。

~~~bash
git log origin/main --first-parent --merges --fixed-strings --grep="Freeze PlayLog Build 9" -1 --format="%H %P"
git show -s --format="%H %s" 10f6d8266dc03a55c851e128ad501b310aff68b2
~~~

## 2. 需求演进与技术决策

1. **个人游戏档案**。以真实游玩场次和个人回忆为中心，保留跨平台账号、库、收藏、成就、价格、日记、多周目、足迹、统计与自定义组件。平台累计量与个人场次分开。旧 Web、Android、电脑记录器和自托管继续兼容。[长期规划](development/FUTURE_PLAN.md) · [组件计划](development/COMPONENT_PLAN.md)
2. **iOS 优先和独立采集器**。Build 7 的反馈促成账号、图片、补录、发现与原生导航整改。Windows Agent 独立采集、可审查地交换，用户不必通过它启动游戏。手机负责档案和展示。[界面规范](architecture/UI_SPEC.md) · [Agent 计划](../agent/PLAN.md)
3. **一个安装包，三个独立应用**。复用原游戏入口和旧存储，接入已有 BookLog、FilmLog 独立包。宿主不定义跨域统一业务模型、底部导航或数据库。模块能各自演进和恢复，避免升级游戏库时牵连其他档案。[多应用规划](integration/MASTER_PLAN.md) · [接入合同](integration/MODULE_CONTRACT.md)
4. **授权、同步与数据安全**。历次整合从根界面和隔离起步，推进第三方只读接入、双机增量、系统调度、加密备份、冲突选择、撤销与大库分批。第三方采集、自己的设备交换、离线备份分别授权，三者不能相互替代。[整合记录](integration/MERGE_LOG.md) · [看板](integration/TASK_BOARD.md)
5. **原生候选交付**。停止横向增加功能，以同一源码提交完成 Xcode 编译、模拟器流程和未签名设备包。当前中断点是签名前，未经明确恢复指令不再自动推进。

## 3. 功能盘点

✅ 已完成并验证，范围以该行证据为限。🟡 部分完成。🔵 已实现但未验证，通常缺真实环境。⚪ 尚未开发或仅预留。🔴 存在问题或阻塞。合成样本、原型与生产数据分开，未给整应用虚设完成百分比。

### 宿主与数据保护

| 状态 | 功能和证据 | 边界 |
| --- | --- | --- |
| ✅ | [唯一入口](../ios/App/PlayLog.swift)、[宿主适配](../ios/AppShell/PlayLogHost.swift)、[注册](../ios/AppShell/ModuleRegistry.swift)、[切换器](../ios/AppShell/MultiAppShell.swift) 已接入三个根。模拟器完成启动、切换、三次新增、进程重启和重新读取 | 恢复上次选择或固定启动，停用不删除数据。iPad 独立场景待真机核实 |
| ✅ | [组合备份测试](../ios-tests/CandidateRestoreTests.swift) 创建合成游戏账本、书库和片库，实际密封落盘，拒绝错误口令，分别恢复到新目录，检查数据隔离 | 验证真实编解码与存储代码，未用系统文件选择器手工走完流程 |
| 🟡 | 启停、排序、放弃草稿、独立主题环境、场景隐私、暂停自动检查、状态与诊断、组合预检和单项拆分 | 多窗口同时编辑、低内存、系统文件延迟、磁盘不足和旧安装迁移仍待验 |
| 🟡 | [自动收发](../ios/AppShell/CloudCycle.swift)、[云目录](../ios/AppShell/CloudMailbox.swift)、[后台协调](../ios/AppShell/BookWake.swift)。每模块独立授权、最短间隔、限流、回执及重新核对。条件写竞争后最多重读一次 | 有合成及本地回环证据，真实双机无人值守、锁屏、耗电及系统取消未闭环。系统不保证按固定周期唤醒 |
| ⚪ | MusicLog 仅有枚举占位。独立 CloudKit 模式仍是评估项 | 无音乐业务入口、数据库或已批准的新云模式 |

### PlayLog 游戏

| 状态 | 现有成果 | 边界 |
| --- | --- | --- |
| ✅ | [游玩和足迹](../ios/Journal)、[游戏库](../ios/Library)、[界面回归](../ios-ui-tests/NavigationUITests.swift) 覆盖记录保存、按游戏选择回读、五栏、版本和收藏入口、帮助和诊断、逐级返回、边缘侧滑、搜索范围和筛选 | 六布局、八配色均有原生截图。截图不代表所有尺寸或主题组合完成人工验收 |
| 🟡 | [账号](../ios/Accounts)、[账号账本](../ios/AccountLedger.swift)、[浏览器提取](../ios/AccountRead.js)。Steam、Epic、GOG、Nintendo、Xbox、PSN 分开路由，按可见字段预览、匹配、入库。Steam/GOG 支持单独授权检查与撤销保护 | GOG 自动检查要求稳定编号。Epic 订单、公开资料、玩家代号或页面读取不保证完整拥有权、时长及成就。真实服务逐项待验 |
| 🟡 | 游戏详情、分组、别名、封面缓存、商店与本机搜索、发现、收藏、价格观察、成就筛选和挑战草稿。个人日记、进度、历史、回顾、报表、组件和[声明式小程序](../miniapps/README.md) | 真实国区过滤、图片命中、弱网、分页和扩展可用性待验。价格观察不含全站历史，挑战草稿不能产生解锁 |
| 🟡 | [同步和收件](../ios/Sync)、[PC 档案](../ios/Agent) 支持兼容快照、配对增量、预留写入进度、回执、重复识别与不明结果核对 | 多个存储间无单一事务。中断时保留源包和备份，不能盲目重放。真实 Windows → iPhone 往返未确认 |
| 🔴 | [Issue #2](https://github.com/Darkspace-As/Olog/issues/2)、[Issue #5](https://github.com/Darkspace-As/Olog/issues/5) 仍开放 | 真机图片缺失、平台跳转、游戏库工具按钮卡顿、今天卡片、补录、“我的七天”和多层导航需要逐项复验。不能据历史反馈认定每项仍能复现 |

[游戏看板 G-001 至 G-079 和 S0–S8](development/TASK_BOARD.md) · [测试记录](development/GAMES_TEST_REPORT.md) · [来源边界](architecture/PLATFORM_LIMITS.md) · [研究记录](research/GAMES_RESEARCH.md)

### BookLog 书籍

| 状态 | 现有成果 | 边界 |
| --- | --- | --- |
| ✅ | 整合流程创建书籍并重启回读。[独立 UI 测试](../ios/Modules/BookLog/DevHost/UITests) 覆盖四根、书籍编辑、智能书架、筛选、手动日历、轮次纠正、月度回顾、年度海报与外观、确认取消、摘要撤权和中断核对 | 图谱使用种子数据。未连接真实读者账号 |
| 🟡 | [书库核心](../ios/Modules/BookLog/Sources/BookLogCore) 与[界面](../ios/Modules/BookLog/Sources/BookLogUI) 区分作品、版本、ISBN、轮次、手工时间、章节页码和位置。支持重读、个人封面、收藏、笔记、摘录、书评、角色关系、主题和诊断 | EPUB 解析书目，Open Library 主动检索。版本冲突和书目准确性需真实样本，未提供内置全文阅读器 |
| 🟡 | Reeden 备份预览、只读 WebDAV、条件读取、拒绝访问后暂停、冲突与重复检查。自建书库按父子关系分批、历史分组、并行重读核对、笔记另存和删除确认 | 未证实所有来源版本、隐私、删除和跨时区语义。不得把每日汇总拆成虚构场次，不向来源回写 |
| 🔵 | [本机阅读摘要](../ios/AppShell/BookLogSummary.swift)、系统后台机会与 Keychain 授权路径 | 锁屏、Siri、实际唤醒和真实文件提供器尚未验收 |
| ⚪ | [WidgetPrototype](../ios/Modules/BookLog/DevHost/WidgetPrototype) 仅开发样例，正式小组件未接入。通用跨阅读器自动采集未交付 | 仅读取用户明确授权的文件或接口，完整阅读器和 AI 助手不在批准范围 |

[原始交接](book/CODEX_HANDOFF.md) · [计划](book/PLAN.md) · [看板](book/TASK_BOARD.md) · [V12.11 交接](book/HANDOFF.md) · [原准入报告](book/FINAL_READINESS.md) · [测试记录](book/TEST_REPORT.md)

### FilmLog 影视

| 状态 | 现有成果 | 边界 |
| --- | --- | --- |
| ✅ | [宿主流程](../ios-ui-tests/NavigationUITests.swift) 离线添加影片和一次观影，重启核对片库及次数。[独立测试](../ios/Modules/FilmLog/DevHost/UITests) 覆盖空片库、深色辅助字号、日历、设置、备份同意、配对和部分授权禁用状态 | 使用合成信息，未用生产账号或真实观看历史 |
| 🟡 | [业务包](../ios/Modules/FilmLog/Sources/FilmLogCore) 与[独立界面](../ios/Modules/FilmLog/Sources/FilmLogUI) 包含电影、电视剧、动漫、季集进度、追踪、重看、片单、智能筛选、评分、影评、日记、月年报、海报与主题。CSV/JSON 导入与疑似重复审核 | 跨来源作品和季集身份、漏报与重看区分需实样。播放位置不等于已观看，未知日期不分摊到月份 |
| 🟡 | TMDB 搜索、资料、演职信息、发现和榜单，播出日期、日历和推荐入口 | 地区、时区、系列关系、声优覆盖及个性化推荐质量待补验或补齐 |
| 🔵 | 本地提醒授权与安排，Jellyfin Quick Connect、Simkl 浏览器和设备码授权、续期与后台复核 | 原生测试只覆盖部分入口条件，真实回调、服务器能力、账号切换、撤权与通知送达待验 |
| 🟡 | Trakt 分页及续读，Jellyfin、Emby 用户和状态预览，Bangumi、Plex 预览，Simkl 只读检查和待确认导入。影视配对、分包回执、版本选择及恢复窗口 | 六来源没有全部完成可无人值守的增量采集，预览不能算落库。未对外写回。非空合并不支持整库一键撤销 |

[影视 23 项范围](film/PLAN.md) · [看板](film/TASK_BOARD.md) · [F7/F8-36 交接](film/HANDOFF.md) · [测试记录](film/TEST_REPORT.md) · [UI 规范](film/UI_SPEC.md)

### 旧端与配套工程

| 状态 | 现有成果 | 待确认 |
| --- | --- | --- |
| 🟡 | [Python 服务](../server.py)、[共享核心](../playlog_core)、[Web/PWA](../web)、`desktop.pyw`、`tracker.py`、`tracker_store.py`、`backup.py` 和 [Compose](../compose.yaml)。含本地场次、记录器队列、远程访问、备份恢复、声明式扩展和浏览器离线逻辑 | 历史回环 HTTP、浏览器与并行会话结果见[测试矩阵](integration/TEST_MATRIX.md)。不推定已通过当前版本全端发布验收 |
| 🟡 | [Android](../android) 的游戏端、账号、目录收发和中断恢复，`build.sh`、JS 和 Java 测试保留 | 旧版签名升级、长期签名和真实设备未随 iOS 候选复测。没有 Android 三应用交付 |
| 🟡 | [Agent](../agent) 含进程观察、安装来源、会话、截图录像、版本化存档、托盘、同步与 ZIP/JSON 交换，iOS 有解析和导入预览 | 本树保留既有 A1–A8。PR #17 另有 Windows 备份、退出回执和手机交换样本工作，须独立审阅。A9/A10 及独立正式发行未经本轮授权 |

## 4. 架构、存储和 UI 约束

- **宿主**。`ios/project.yml` 用 XcodeGen 直接链接两套本地 Swift Package 的 Core 与 UI。仅一个正式 App 入口，DevHost、BookLogDemo、ReedenCheck、样本和小组件原型不是生产根。各应用共享系统沙盒，以显式路径、档案身份、迁移检查、独立偏好、Keychain 服务及同步队列隔离。不可依照屏幕当前展示的应用决定后台写入位置。
- **游戏**。保留 `playlog-local.json`、`playlog-outbox.json`、账号账本、PC vault、缓存和 `app.darkspace.playlog.sync`。旧 v1 与新增配对增量并存，游戏交换合并需预检 24 MB 边界。PC 回执不是游玩记录。
- **书籍**。`Application Support/BookLog/Database/reeden-staging.sqlite`、SQLite V9、`BookLogSQLite`、系统 zlib、`booklog.*`、`app.darkspace.booklog.webdav.v1`。保留恢复档案指针、`BOOKLOG1` 和 `BOOKLOGSYNC1`。书库投影最多 50,000 行，单包及回执分别限 16 MiB。历史组超限必须显式停止。
- **影视**。`Application Support/FilmLog/film.sqlite`、`CSQLite`、[结构校验](../ios/Modules/FilmLog/Sources/FilmLogCore/FilmSchema.swift)、配对侧库、`FilmLog.*`、独立海报缓存与 TMDB、Simkl 凭据。单批至多 256 行、8 MB，历史恢复窗口最多 10 项共 8 MB。清除配对会移除待核对版本和进度，先备份。
- **传输**。宿主使用专用 HTTPS WebDAV 目录、强 ETag、条件 PUT、加密包和按模块保存的凭据。书籍来源只读连接与设备交换目录分开。游戏和书籍先手动往返核对，影视互填配对码。系统刷新复用一个已注册标识，各任务分别核对许可。锁屏、限流、过期或撤权时不应强行继续。
- **备份**。`BackupCenter`、`BackupSet`、`BackupLock` 和 `StableBackupFile` 负责预检、加密和稳定读取。组合文件 `.playloglock` 总量上限 64 MB，保留旧 `.playlogset` 读取。书籍和影视分别支持 `.bookloglock`、`.filmloglock`。每模块最多一份，解包后按各自流程恢复。原件、密码、PC 档案和单项恢复副本应分开保管。
- **其他端**。Python 服务默认 SQLite `playlog.db`，可由 `DB` 改路径。自托管密钥走环境变量，桌面记录器与本机队列独立。Android 目录授权和 Windows 存档不应成为宿主数据库。第三方依赖与数据条款见[项目首页](../README.md)、[来源调研](book/RESEARCH.md)和[影视调研](film/RESEARCH.md)。
- **体验**。iOS 17 起，SwiftUI 优先。iOS 26 使用系统 Liquid Glass 和原生手势。每应用独立根导航、字体、圆角、间距与主题。主页面保持简洁，二三级隐藏游戏底栏，帮助、FAQ 与诊断可定位。六布局、八配色、书籍阅读偏好和影视海报设计保留。以小屏、iPad、多窗口、深浅色、动态字体、VoiceOver、空态、加载、失败和撤销为验收维度。

## 5. 可追溯验证及修复

**[GitHub Actions 51807586036](https://github.com/Darkspace-As/Olog/actions/runs/51807586036)** 在上述 `10f6d8266d` 由手动触发，Xcode 26.3、XcodeGen 2.46.0，iOS 26 系列 iPhone 模拟器。最终 17 个作业成功，共 6 次执行，沿用同 SHA 已通过组并重跑未通过组。最终逐方法核验 195 项，无跳过或失败。首轮有失败。这里仅统计这次原生测试清单，其他 SwiftPM、旧客户端及真机测试另计。

| 范围 | 已核实证据 |
| --- | --- |
| 三工程编译 | [PlayLog](https://github.com/Darkspace-As/Olog/actions/runs/51807586036/job/160164899029) · [BookLogDev](https://github.com/Darkspace-As/Olog/actions/runs/51807586036/job/160164898895) · [FilmLogDev](https://github.com/Darkspace-As/Olog/actions/runs/51807586036/job/160164898831) |
| [PlayLogTests](https://github.com/Darkspace-As/Olog/actions/runs/51807586036/job/160170559476) | 137 项，含账户、档案、缓存、索引、生命周期、包与恢复等 |
| PlayLogUITests | 25 项，含[跨应用重启](https://github.com/Darkspace-As/Olog/actions/runs/51807586036/job/160170559525)、[根导航](https://github.com/Darkspace-As/Olog/actions/runs/51807586036/job/160247724815)、[侧滑](https://github.com/Darkspace-As/Olog/actions/runs/51807586036/job/160230260980)、[游戏库](https://github.com/Darkspace-As/Olog/actions/runs/51807586036/job/160291104379)、外观、记录和视觉附件 |
| 独立 UI | [BookLogDev 20 项](https://github.com/Darkspace-As/Olog/actions/runs/51807586036/job/160247724734) · [FilmLogDev 13 项](https://github.com/Darkspace-As/Olog/actions/runs/51807586036/job/160198310478) |
| 候选 | [设备构建](https://github.com/Darkspace-As/Olog/actions/runs/51807586036/job/160297088102) 生成 [未签名 IPA](https://github.com/Darkspace-As/Olog/actions/runs/51807586036/artifacts/17874215454)，iphoneos26.2、arm64、最低 iOS 17.0、`app.darkspace.playlog`。附件预计于 2027-01-24 21:31:45 UTC 到期，非 Release |
| 本地证据 | 60 张成功作业的原始 PNG。IPA 为 10,002,475 字节，SHA-256 为 `d8362cbfa0c1cfbf8c3ba48f4f238bfbeaa8a89b4b4878499afe329c3d64bbb4`。这是 IPA 本体的摘要，非外层 ZIP |

**已处理。** 修正整合分支手动触发白名单和候选依赖。修复 BookLog 多变量属性包装器、SwiftUI 表达式、表单错误与 SQLite/zlib SDK 链接，拆分游戏视图类型推断和无效 Section。宿主将非活动控制器保留在窗口外，避免重叠底栏。iPhone 冷启动优先持久选择。校准原生按钮、开关和合成地址输入，保留原断言和历史测试。重验[编译失败](https://github.com/Darkspace-As/Olog/actions/runs/51614256376)、[导航失败](https://github.com/Darkspace-As/Olog/actions/runs/51361105096)和[外观、侧滑及视觉失败](https://github.com/Darkspace-As/Olog/actions/runs/51371472035)。

**🔴 仍有风险。** 曾出现侧滑后未找到设置、授权开关值不符、界面快照和无障碍服务超时、运行器取消。重跑成功不能排除间歇性应用问题。真机低空间、跨版本回滚、系统文件选择器、iPad、长期后台、真实账号和云端没有通过本轮验收。未签名，不能直接安装。项目尚无统一许可证，分发前须核实权利与第三方条款。

**技术债务。** 游戏 `SteamStore.swift` 的局部并发函数需复核 Swift 6 严格并发诊断。大 SwiftUI 页面和多份历史工作流增加构建与排错成本。迁移、备份上限和跨库非原子恢复需独立回归。根目录脚本仍有相对路径依赖。旧文保留不同日期的基线，查证具体能力以源码、同 SHA 证据和模块最新有效记录为准。

## 6. 停止位置

没有排队的下一轮任务。冻结时查询未见进行中或排队中的 Actions，也未找到关联的自动推进任务。仓库工作流仍保留。只有所有者明确恢复后，才从[路线图 R0](ROADMAP.md)核对提交和证据，再做隔离设备的签名条件检查。不得从旧日志中的“下一轮”直接开工。
