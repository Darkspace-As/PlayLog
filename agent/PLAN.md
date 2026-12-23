# PlayLog Agent · Windows 采集器实施总计划

> 2026-12-23 · A0 已整合至 main，A1 源码原型已实现，Linux 核心验收及 Windows x64 交叉类型检查通过；Windows 原生验收仍待完成，A2–A3 核心源码/CLI 已实现；Windows 实机与原生构建、A4–A9 待实施。方案以合并提交 9817cde53dba285578924251da99245292f4552d 为基线；路线和验收指标不等于已完成功能，实际进度见下方和 DEVELOPMENT_LOG.md。后续以实际远端 SHA 为准。

## 0. 产品定位与不可变边界

Agent 是独立 Windows 本地采集器，不是游戏启动器，也不是游戏档案展示客户端。主要工作是自动观察真实游戏进程、识别安装来源、记录会话、发现并分类图片/录像、增量备份存档、标准化导出和可选云盘同步。手机 PlayLog 负责库、相册、计时统计、游戏日记、多周目、个人编辑与导入预览。即使用户完全忘记 Agent 的存在，只要它在后台运行，就应尽可能记录；不要求从 Agent 或 Playnite 启动。不提供 DRM 绕过、修改 Steam 所有权、修改或伪造成就、注入进程、读取游戏内存与反作弊规避。

Windows 10/11 x64 原生桌面为第一目标（具体最低版本待实测确认）；ARM64、非 Windows、模拟器完整覆盖后置。正常用户权限，安装/启动/停止/清理可控。自动联网、截图采集、云盘同步、备份恢复都必须有可见的范围、设置和日志。仅监测登记或已确认的游戏；未知进程候选在本机待确认，不把普通软件使用记录上传。禁止录入真实私人账号/截图/存档/日志至公开仓库。

## 1. 当前基线与复用清单

- A0 在 PR #9 随 #7/#8 纳入 main；最初仅 6 份文档/忽略规则。A1 在 feat/agent-a1 / PR #10 实现独立 Rust CLI、核心、存储与进程 adapter；尚无正式 Windows EXE 或安装包。
- 既有根 tracker.py 的 discover、mapping、match_processes、recorder_lock、tick、recover_active、interrupted_sample 可作为行为参考：Steam/Epic/GOG/Heroic、精确 EXE 优先、多安装路径及账号区分、排除辅助进程、唯一会话、最后心跳、时钟/休眠异常、崩溃恢复。旧采集器每 5 秒采样及每 5 分钟发现；新采集器不重复使用它的后台进程和数据库，不覆盖原产品。
- tracker_store.py 已有 SQLite WAL、active/queue、只读 local_archive、传输回执与迁移保护；journal_schema.py 与手机已有旧 event/文件交换契约。旧文件读入必须显式授权，先预览，仅迁移可白名单的完成会话/库快照；保留旧文件，绝不把旧设备令牌或账号登录凭据导入。
- 复用 tests/python/test_auto_tracker.py、test_recorder_resilience.py、tests/integration/recorder_smoke.py、r5_integration.py 的测试思路；合成夹具/实际 Windows 验收分开。

## 2. 技术选型提案与项目结构

首选 Rust stable + Windows 原生 API + SQLite，避免 Electron、常驻 WebView、游戏图形注入和重量级后台服务。第一阶段先以 CLI/可测试核心验证，再补最少的原生托盘/设置；若 Rust 原生 API、工具链或发布复杂度验证不符合目标，提出有数据依据的 C# 对比供用户确认，不暗中换栈。可选 Windows Tool Help/进程路径/创建时间 API、前台窗口 PID、会话通知、受限目录变化通知、XInput 可用状态；优先只读进程快照轮询，事件加速作为可替换 adapter，不依赖需要管理员的采集方式。初始建议 2–5 秒轮询、自适应降频；不把采样误差伪装为精确真实游戏时间。
 
建议依赖：windows/windows-sys（按需特性）、rusqlite（SQLite）、serde/serde_json、UUID、SHA-256、zip、tracing、受控文件监听、图片缩略图库；具体版本、许可证、MSRV、体积与 Windows 编译在 A1 锁定。配置/密码通过 Windows 安全存储；网络 adapter 后置并显式启用。所有新依赖最小化，锁文件入 Git，运行时资料不入 Git。已在 Linux 隔离环境验证 Rust 1.100.1、Cargo.lock 和默认 bundled SQLite；未验证 MSRV、Windows 原生链接、体积、许可证完整审计和性能指标。Windows x64 GNU target 的无默认特性类型检查已通过；本环境不具备 Windows 原生执行能力，Windows CI/实机另验。

拟定源码（均位于 agent/）：
```text
agent/
  Cargo.toml / Cargo.lock
  src/
    main.rs
    core/         # 身份、时钟、会话状态机、事件
    windows/      # 进程、窗口、输入状态、休眠、托盘 adapter
    discovery/    # Steam、非 Steam 快捷方式、Epic/GOG、本地、模拟器
    storage/      # SQLite 事务/迁移/索引/恢复
    media/        # 截图、录像、缩略图与关联
    saves/        # 存档清单、快照、配置、保留/恢复
    transfer/     # ZIP/JSON、校验、旧格式兼容、收据
    sync/         # 文件夹与可选 WebDAV、队列
    ui/           # 托盘与极简设置/待识别/错误
  tests/          # 跨平台核心测试、Windows adapter、合成模拟
  fixtures/       # 无私人数据的文件格式/安装/游戏会话/包
  schemas/        # 包版本、JSON Schema、兼容性说明
  packaging/      # 独立构建/安装/卸载说明
  README.md / AGENTS.md / PLAN.md / CONTRACT.md / DEVELOPMENT_LOG.md
```
先以一个 low-dependency Cargo package 分模块；如 Native/核心测试确有需要再拆 workspace，不为形式复杂化。独立 data root 默认建议 `%LOCALAPPDATA%\PlayLogAgent\`，用户可选档案和媒体目录；配置、SQLite、日志、临时包均在 Git 工作区外。真正游戏资产目录以稳定 ID 命名，不用路径或标题作 ID。
```text
PlayLogAgentData/
  agent.db
  devices/
  games/<game_uuid>/
    metadata.json
    screenshots/
    thumbnails/
    recordings/
    saves/<install_or_profile_id>/
      snapshots/<snapshot_id>/
    configs/
  blobs/      # 适用时使用内容寻址避免重复物理保存
  pending/
  exports/
  logs/
```
SQLite 是权威索引；可读 JSON/分类目录由事务完成后的索引生成，不能当作第二个可写权威数据库。绝不让网盘直接同步正在写入的 SQLite/WAL/SHM。快照文件可移动、校验、恢复。

## 3. 数据采集范围与优先级

| 项目 | P0 / P1 / P2 | 内容、限制 |
|---|---|---|
| 游戏身份 | P0 | 稳定作品 ID、平台商品 ID、安装实例、来源、可选档案/账号、名称；未确认平台身份只标 Local/observed，不视为拥有权 |
| 游玩会话 | P0 | UUID、设备、安装、开始/结束 UTC、时区展示信息、观测运行/活跃/非活跃/未知秒数、结束原因、revision、来源、信心；实际观察与历史累计分别 |
| 历史 Steam/其他源 | P0 | 只读本地可用 VDF/ACF、已有快捷方式/历史索引；累计值、最后游玩及观察时间，不伪造逐次历史/成就 |
| 截图 | P0 | 第一阶段发现 Steam/系統/Game Bar/自定义目录生成的图片；哈希、拍摄时间来源、可选场次、缩略图、原图；未知待归类 |
| 存档和配置 | P0 存档，P1 配置 | 按安装、用户档案、游戏独立的版本快照；只备份用户同意的路径；锁文件重试、限额、保留、恢复预览 |
| 文件交换 | P0 | 全量、增量、按游戏和数据类别选取 ZIP/JSON；默认记录与索引，原图/录像/存档内容按需 |
| 录像、成就、进度 | P1 | 已存在录像和用户主动保存片段；官方/本地可验证/手动成就来源分离；通关和进度不能普遍自动读取 |
| 封面、图标、版本 | P1 | 可从本地公共元数据或用户许可的公开资料补充，既有识别离线；图片获取不转移购买证明 |
| 模拟器、多个账号 | P1 | 首批支持可识别游戏的模拟器 adapter，无法确定游戏的记录待确认；账号必须可验证或选择 |
| 性能、Mod、日记、独立截图 | P2 | 按需启用；性能不能拖累游戏；手记主要由手机管理；默认不录屏、不自动截整个桌面、不采集键位内容 |

## 4. 分阶段路线 / 任务看板

### A2-01 实施检查点

- 读取标准/手选 Steam 根目录、legacy/现代 libraryfolders、ACF 安装名/目录状态/Build ID/更新时间、明确选择账号的 localconfig 累计分钟/最后游玩、binary shortcuts 及精确长 ID；坏文件隔离告警，真实账号不输出。
- `steam-scan` 不创建 Agent DB；`steam-import` 显式事务写入独立来源表，`steam-catalog` 检视。schema v1→v2 保留旧会话；重复导入不新增同一来源或修改实测会话，缺项不覆写已有历史；仅预览截图分组。
- A2-02/03 已实现；发现候选后显式确认身份和 EXE，Steam 商店资料支持离线 JSON 导入；不宣称 Steam 快捷方式历史累计可读。
- 新增 [ARCHIVE_SOURCES.md](ARCHIVE_SOURCES.md)：用户要求的官方档案/素材、Ludusavi、截图与录像、成就、进度、版本、性能、MOD 与日记；列明确来源与未实现边界。真实进度和成就统计不混为一谈，数据草案先讨论，不直接改手机协议。

### A2-02/03 与 A3 实施检查点

| 任务 | 源码/CLI 验收 | 剩余真实环境验收 |
|---|---|---|
| A2-02 | Steam ACF、shortcuts，Epic .item，GOG .info/Windows 注册表，Heroic 已知 manifest，手选本地目录；精确优先、深目录、歧义待确认 | 实际 Windows 安装和不同启动器版本；自动发现未知目录不承诺 |
| A2-03 | 稳定作品/商品/安装/档案 UUID；重装、改名、账号切换保存旧记录；Steam 历史关联、旧 tracker 显式预览/幂等导入、离线 AppDetails | 真实多账号/平台样本；在线官方资料 P1，自动账号识别后置 |
| A3-01 | SQLite schema v3、事务备份迁移 v1/v2、完整性及外键校验、场次观察、媒体/存档索引、变更日志、回执基础 | 原生 SQLite、断电/IO 错误、A6 实际交换包与 A8 导入 |
| A3-02 | UUID 隔离、SHA-256 去重、显式复制、配额、保留预览、轮替日志、校验备份到新目录 | Windows ACL/长路径/盘满/移动盘，保留策略自动删除未启用；A4/A5 自动归档与恢复 |

32 项回归通过，clippy、fmt、Windows x64 GNU 无默认特性 all-targets 类型检查通过。尚未原生链接或运行 Windows，不能将源码检查点等同产品验收。A4、A5、A6 依次补自动媒体、Ludusavi、正式交换包。

### A1 实施检查点

| 任务 | 当前状态 | 剩余验收 |
|---|---|---|
| A1-01 | Rust CLI、锁文件、旧 tracker 行为复盘完成；Linux 开发测试通过 | Windows 真机构建、资源数据、许可证与最低版本审查 |
| A1-02 | Windows Tool Help/进程创建时间/路径、前台 PID adapter 已编写并交叉检查；Linux 真进程测试通过 | Windows 普通用户、长路径、权限异常与真实游戏测试 |
| A1-03 | 多实例/手动附加 EXE、PID 复用、异常间隔、安全停止、单实例、恢复已实现并测试 | Windows 休眠、锁屏及退出行为；更详细 active/idle 判据后续验证 |
| A1-04 | SQLite schema v1、事务、CLI、已完成会话预览已实现并测试 | Windows 原生 SQLite 构建和真实运行；正式交换协议 A6/A8 |

A1 当前实际采用扁平的 `src/core.rs`、`process.rs`、`storage.rs` 和 `main.rs`，模块增长后再拆目录，避免早期过度工程化。开发测试证据见 README。

所有任务均由 Agent 工作对话负责 agent/；涉及根/移动端与 CI 权限的任务显式标注为协调，不直接改。A0 已完成；A1-01–04 源码原型交付，仍待 Windows 原生验收；A2-01–03、A3-01/02 核心源码原型已交付（Windows 实机待验），A4–A9 待开发、协商或授权。以下每项完成需具备源码、测试、证据、限制记录，不能因编译成功而标真实使用通过。

| ID | 任务 | 依赖 | 关键交付/验收 |
|---|---|---|---|
| A0 | 独立工程、合并 main | — | 已完成：6 初始化文件。尚无运行程序 |
| A1-01 | Rust/C# 技术可行性与基线复盘 | A0 | Rust stable/工具链、许可证、Windows x64 最小 CLI，基准比对旧 tracker，明确资源目标；独立根目录 |
| A1-02 | 进程扫描 adapter | A1-01 | 2–5s 初始快照，PID+创建时间识别复用，读不到路径标未知；已确认的 EXE/子进程，无管理员、无注入 |
| A1-03 | 会话状态机与单实例 | A1-02 | pending→running→paused/unknown→closed；去重、子进程交接、崩溃、休眠/唤醒、锁屏、时钟变化、并发游戏、退出后以最后确认时间收尾 |
| A1-04 | 最小持久化/CLI | A1-03 | SQLite 事务、短周期心跳、已完成会话永久保存、重启恢复、`status/scan/run/stop/export-preview`，断网也可用；合成与 Windows 行为分验 |
| A2-01 | Steam 多库与本地历史 | A1 | 只读 libraryfolders.vdf / appmanifest_*.acf / userdata 的 localconfig.vdf、shortcuts.vdf；多账号逐条来源；格式错误隔离；无法取得的信息保留未知 |
| A2-02 | 平台/本地游戏发现 | A2-01 | Epic manifests、GOG 可读安装数据、Heroic/现有启动器依据、用户目录/拖入 EXE；精确匹配优先，目录最深匹配，辅助 EXE 拒绝，歧义等待确认；不扫描所有磁盘默认目录 |
| A2-03 | 身份与历史导入 | A2-02 | 作品/商品/安装/档案分离；重装/改名保留身份；旧 tracker 只读预览，重复不新增；累计与会话不相加；可审计来源凭据 |
| A3-01 | 完整 SQLite Schema、迁移 | A1,A2 | devices/games/installations/identities/sessions/observations/media/save_snapshots/transfer_receipts/change_log；事务、WAL、安全恢复、数据库损坏报告，不静默重建 |
| A3-02 | 存储路径与保留 | A3-01 | 变更目录/磁盘满/ACL/中文和长路径/可移动盘；ID 分类、原始文件与索引一致、日志轮替、备份与迁移先校验 |
| A4-01 | 截图/录像发现与监控 | A2,A3 | Steam 760 与索引、Game Bar/用户指定目录；启动历史扫描+增量监听+漏事件补扫，文件稳定后复制，不删除原件 |
| A4-02 | 媒体关联与去重 | A4-01 | 哈希识别重复、拍摄时间来源、ID与会话匹配、未知待整理、缩略图和原件；同一文件在不同来源/场次保留关联、仅保存一份内容；录像后置 |
| A5-01 | 存档规则与扫描 | A2,A3 | Ludusavi 清单参考/可复用许可核验+用户配置；限定根路径和变量展开，文件/注册表分别考虑，系统/凭据文件默认拒绝；先预览 |
| A5-02 | 增量快照 | A5-01 | 游戏退出稳定后触发、手动与计划备份；哈希、完整/增量链、文件锁重试和原子完成；多版本与多账号，失败不清理旧快照 |
| A5-03 | 恢复与保留 | A5-02 | 恢复只经用户确认；检测游戏运行并阻止覆盖，先备份现存文件，校验，失败回滚或另存原件；保留策略和空间配额，禁止无提示删除唯一有效备份 |
| A6-01 | 标准协议与样例 | A3,A4,A5 | CONTRACT.md 审阅，agent/schemas/ 版本化、合成 ZIP/JSON，按类型/游戏/时间筛选、元数据与媒体分离 |
| A6-02 | 导出器、兼容校验 | A6-01 | 生成 manifest+JSON+可选文件；哈希/长度清单、稳定导出 ID、原子写入、重复与损坏包测试、旧 event 白名单映射，兼容现有移动只读数据边界 |
| A7-01 | 极简托盘/设置 | A1,A2 | 用户登录自启动可关闭，显示记录状态/当前游戏/最近导出/错误，暂停/退出、添加游戏、重新匹配、数据目录、备份/同步范围；无需完整主窗口或商店 |
| A7-02 | 本机文件夹交换 | A6,A7-01 | 完成后写不可变包，再发布索引；独立设备命名、增量游标与回执、恢复中断、暂缺文件/冲突不覆盖，先支持坚果云/iCloud Drive/OneDrive 的同步文件夹 |
| A7-03 | WebDAV（可选） | A7-02 | HTTPS、自选服务及安全存储、最小权限、超时/退避/ETag 或等效检查，上传完成与云端可读分开；暂停/撤权，不同步删除或凭据 |
| A8-01 | 手机导入协调 | A6 | 把协议、schema、合成夹具与旧格式映射交给手机开发对话；iOS/Android 导入器由对话负责，不直接改相应目录；当前设备同步格式有大小与内容边界 |
| A8-02 | 跨端端到端验证 | A8-01,A7 | Windows→iPhone Files 及 Android：手动包、云盘/延迟、重复、重叠、冲突、旧包、损坏、媒体索引、选择性下载；真实双机验收与模拟分开 |
| A9-01 | Windows 独立 CI/安装 | A1–A8 | 待授权。Windows x64 构建+检查、独立 agent-* workflow（按 agent/** 或明确 dispatch，移动 CI 不联动）、便携 EXE/压缩包优先，安装器可选 |
| A9-02 | Beta、发布和升级 | A9-01 | 待授权。Windows 10/11 真机、卸载/升级数据不丢、包哈希、版本来源、签名状态及安装说明，不覆盖原有 PlayLog Release |
| A10 | P1/P2 扩展 | MVP 通过 | 录像/可选独立截图、手柄/模拟器、配置/成就来源、可选公共素材、版本/Mod/性能、只读手机状态；逐项验证再启用 |

交付里程碑：M1=A1+A3 最小会话存储（无 UI 先跑起来）；M2=A2 与 A3 全量身份/离线历史；M3=A4+A5 游戏图片和存档档案；M4=A6+A7-01/02 手动和同步文件夹导出；M5=A8 真实手机导入；M6=A9 独立 Windows 候选；A7-03 和 A10 随核心稳定推进。A7-01 可在 A1/A2 完成后提前做轻量状态 UI；接口由核心单向依赖，托盘不会主导采集。

## 5. 关键算法与可靠性

### 5.1 会话与时钟
每次观察生成本机记录；使用 UTC 时间戳用于交换、单调时钟用于累积时长，记录采样间隔与结束原因；跨午夜/DST 不改变原始时间。运行时间、前台与输入证据、非活跃及未知时间分别计量，三者不应叠加为两倍。没有键鼠不等于挂机，控制器状态可选；全屏失焦/切换、过场动画、休眠与未知区间不能擅自扣除。初始以运行时间为可靠主值，活跃估计附可信度；不采集按键内容、聊天、全局窗口历史。进程退出簇短暂间隔可配置，必须保留观察边界，不能把启动器菜单、反作弊/崩溃助手或休眠计为真实游玩。崩溃后从最后持久化心跳恢复，未知间隔不填满。快速短会话保留或用户筛选；不静默丢弃。

### 5.2 游戏匹配
用户映射 > 完整路径/可读商品身份 > 已确认的安装目录边界 > 可验证进程/窗口规则 > 低置信待确认。支持同一作品多个版本、多个安装、账号与来源。无码本地游戏使用随机稳定 ID；不能只靠 EXE 文件名、路径标题或 Steam ID 来决定拥有状态。发现失败保留现有规则，来源删失/卸载不删历史。

### 5.3 文件、存档与恢复
所有复制前后检查文件稳定与摘要；监控溢出/权限拒绝触发安全补扫或报告（非丢失即成功）。限定用户授权根目录，防符号链接/reparse point 越界、重叠目录与巨型文件/配额；长路径、Unicode、锁文件、云存档冲突、应用运行中恢复、可移动盘不可用均设专门用例。快照完成标记与内容摘要须齐；依赖快照的增量文件不能被删除。默认备份数据而非游戏程序、平台凭据、任意用户目录或注册表全量。无通用存档格式时只归档不解析进度。原图保留，手机优先同步缩略图和索引。

### 5.4 数据交换 / 隐私与同步
按既有 CONTRACT.md 提案。ZIP 仅记录、文件白名单与内容摘要（SHA-256），manifest schema_version/package_id/device_id/export_kind/时间/文件索引，传输包不可变；完整或增量、按游戏/类别导出。手机默认仅导入 metadata + sessions + thumbnails；大原图、视频、存档原件可选独立包或按需下载。现有移动端 24 MB 文件交换上限与不含截图原件的边界不可视为新 Agent 已支持；旧 JSON adapter 仅在确认映射后提供，超限分片需版本化、验证齐备再事务接收。拒绝路径穿越、ZIP bomb/符号链接、超限条目、未知必需字段、不支持版本、校验失败、重复冲突 ID；单一事务预览确认/写入。去重依据事件 ID、设备、来源、时间重叠与已验证 provenance；历史累计只作为 snapshot，不能简单与本地时长相加；跨设备重叠可待核对。同步首版 PC→手机单向增量，不把运行 DB 或游戏目录同步，不自动覆盖/传播删除，不把未下载占位文件当成完整包；后续双向修订需单独合同。WebDAV/文件提供程序并不保证原子性；发包、索引、接收回执分离。日志脱敏、离线默认，TLS 正常校验，密码/令牌不进包，导出前范围与敏感资料预览，按需加密后续经双方选型。

## 6. 最小界面与用户流程

首次启动：授权游戏扫描目录 → 显示检测到的候选、确认未知 EXE → 选择记录目录、截图/存档类型 → 云盘默认关闭 → 开始后台记录。托盘提供状态（运行/暂停/错误）、当前游戏/本次时间、最近备份、最近导出、待识别、设置、日志、退出。错误就地显示原因与修复方式；不实现封面墙、复杂统计、平台登录或强制启动。电脑端用户可按游戏、类别、时间输出包：先显示文件数量、体积、包含存档/媒体等敏感内容及目标目录，再确认。无界面 CLI 适合调试和定时任务，设置避免命令行成为普通用户的必需操作。

## 7. 质量门槛与测试矩阵（目标，不是目前实测值）

- 无管理员、后台常驻、无联网加速依赖；建议空闲 RSS ≤ 64 MiB，空闲 CPU 平均 <1%（报告机器、采样方法、周期；游戏运行期间另测，不能保证每台机器）。2–5s 采样下正常识别/停止记录目标 ≤ 5s+调度误差，报告观察区间；每 ≤15s 持久化一次心跳；资源预算测试不过先优化或调整并记录。
- 24 小时初步、72 小时最终 soak；故障注入：强杀重启、休眠/唤醒、跨午夜/DST、系统时钟回退、PID 复用、权限失效、磁盘满、文件锁、多游戏、短会话、USB/盘符变动。已提交会话零丢失，重复重放不新增，未观察时间明确未知。
- 纯核心：fake clock/process、fixture VDF/ACF/JSON、身份/重叠、SQLite migration、重复/畸形包、巨型/穿越、原子恢复、并发、fuzz/边界；合成资料无私人路径/账号。
- Windows：真实测试程序 + 本人愿意选择 Steam/本地 EXE/非 Steam 快捷方式/可用平台，实际截图与样例存档；普通权限、不影响游戏运行，托盘、自启/退出、锁屏和卸载升级。不同游戏/运行方式实测，不隐瞒不可读取的资料。
- 安全与授权：日志/包泄密检查；不会修改原游戏文件或登录状态；仅恢复经独立确认与预备备份。云同步断网、超时、重试、多设备、未下载占位、拒绝上传；本机始终可记录。
- 跨端：旧 journal 与手机文件基线不变，导入兼容及数据完整性由手机对话配合验证。按游戏/数据类别/ZIP/云盘、重复导入、相同 Steam 累计重叠、跨设备账号来源、图像与存档关联。不能用自造 JSON 声称 iOS 真机通过。
- 每批记录命令、工具链版本、实际 commit、运行平台/错误/未验证范围，必要时更新 README/PLAN/DEVELOPMENT_LOG 与 CONTRACT；不能用旧根 recorder 的测试结果冒充新 Agent。

## 8. 开源与官方参考（先审源码与许可证，非整套复制）

- https://github.com/JosefNemec/Playnite — 平台/安装数据组织，现有用户可另行使用；Agent 不依赖 Playnite 启动。
- https://github.com/zntr1/PlayCounter — 独立检测、截图与场次关联、游戏匹配、备份概念；客户端公开部分 MIT，生产服务非完全开源；不依赖私有匹配 API。
- https://github.com/ActivityWatch/activitywatch — 活跃/非活跃时间和数据隐私思路；不采集其他应用/浏览网页的通用详细行为。
- https://github.com/mtkennerly/ludusavi 与 https://github.com/mtkennerly/ludusavi-manifest — 规则清单、备份和恢复，核验代码及数据来源的各自许可、固定规则版本；不假定所有游戏支持。
- https://learn.microsoft.com/windows/win32/api/tlhelp32/nf-tlhelp32-createtoolhelp32snapshot — Win32 进程快照。
- https://learn.microsoft.com/windows/win32/api/xinput/nf-xinput-xinputgetstate — 可选控制器活动证据，不能推断所有手柄。
- https://learn.microsoft.com/windows/win32/api/winbase/nf-winbase-readdirectorychangesw — 文件系统通知、溢出时需补扫。
- 坚果云官方 WebDAV 授权帮助：https://help.jianguoyun.com/?p=2064 （后续核验限制）。

## 9. Git、工作分工和发布

正式集成分支 main；本次从确认的 9817cde 开 feat/agent-a1，Agent 独立分支/工作树，只写 agent/。旧 feat/playlog-agent 已合并，不覆盖或重启。阶段内小步提交，保留合并前最新 main 的 Agent/手机变动；共享协议先在 CONTRACT.md 评审。新专属 .github workflow、跨端的 shared 变动、合并和 Build/Release 按根 AGENTS.md 再协调及授权。不自动触发移动 CI、不更改 iOS/Android/根版本、不删除分支。A1 先交可靠进程+会话+本地库，之后推进历史导入、媒体与存档；不等待手机端才开始积累数据。MVP 前不扩大为启动器或服务端。真实 Windows 与 iPhone 需要用户配合实际样例验收，且不得要求发送私人账号、密码或未经脱敏数据。
