# Agent ↔ PlayLog 数据交换 · A6 v1 / A7 ready / A8 对接约定

## 可选 v2 成就快照

- [清单](schemas/exchange-manifest-v2.json)和[记录](schemas/exchange-records-v2.json)沿用 v1 封装。schema_version 为 2 时 records 必须有 achievements 数组。v1 禁止该成员，旧接收端拒绝 v2。v2 范围为 SHA256(UTF8("v2:" + v1 范围小写十六进制))。同一设备各范围单独建立全量和游标，不能拿 v1 回执充当 v2 前序。
- 每张快照由游戏 UUID、Steam 商品号与本机生成的稳定档案 UUID 定位。来源为 cache 或 server，包含来源秒、读取秒、总数、已解锁数与完整度。entries 按成就稳定 ID 唯一，含名称、说明、隐藏标记、unknown / locked / unlocked、可空解锁时间、数值进度文本、来源秒。完整快照的明细、状态及数量必须自洽。禁止传入凭据、真实账号、本机路径和图标下载地址。文本含隐藏内容，包未加密。
- 生产端 package-export 或 package-json 显式提供 --achievements-json 才用 v2。Windows 通过短期文件传递脱敏快照，完成后清理。增量按原事件游标过滤事件，同时带当前所选范围的成就快照，即使没有新增场次。没有携带的类别与旧账号保留。
- 手机复用原子档案和回执，按设备区分来源。旧来源时间不能覆盖较新快照，时间相同再比较读取时间，同一时间内容冲突拒收。按成就 ID 保留已知状态与新条目。重放不会增加游戏时间。备份校验支持混合 v1/v2 设备。MobileTransfer、原始存档、账号及用户编辑不变。手机兼容场次仍需主动复制。
- 回归入口为 windows/tests/features.py 和 tests/javascript/agent-exchange.test.js。旧手机应用只能显示原有不支持格式错误，请改用 v1 或更新手机应用。

现有产品契约（根 journal_schema.py、docs/mobile/MOBILE_SYNC.md、docs/architecture/ARCHITECTURE.md）是兼容基线。A6/A7 的 Agent 端新格式和校验器已实现。它不改变现有共享格式；A8 已新增 iOS 消费端源码与实际 Agent→共享验证逻辑联调；尚未在真实手机上导入，Android 后续。

## 本地模型
- 设备：随机稳定 device_id；不透传电脑名、Windows 用户名。作品 canonical_game_id、平台商品身份 platform/appId、本地安装 instance_id 与账号/档案身份分别保存；未知值显式未知。
- 场次：session_id（稳定）、game_id、device_id、安装/来源、start/end（UTC 时间戳）、运行时长、活跃时长及未知值、修订。暂停、休眠与重启策略单独记录。平台累计时长单独作为来源快照，不构造历史会话。
- 成就：来源、achievement_id、game_id、实际解锁时间/未知；不伪造官方解锁。截图/录像/备份：独立 media_id、内容摘要、时间、可选 session_id、游戏归属及类型；仅用相对路径；没有可靠关联的放待分类。
- 进度与日记（草案）：真实游戏进度、成就比例、手动周目与里程碑分开；Agent 仅可生成客观场次/档案事件草稿，个人日记由用户编辑，不覆盖手记。详见 [数据来源与雏形](ARCHIVE_SOURCES.md)。
- 存档与配置：按游戏/安装/档案隔离，快照 ID、生成时间、内容摘要、规则版本、恢复所需的脱敏位置标识；原始绝对路径只留本机。只复制用户选定的内容。

## A3 本地实现状态（不等于交换格式）

SQLite schema v3 已实现作品/商品/安装/档案、观察、媒体/存档索引、SHA-256 对象、变更日志和回执表；文件在本机 games/作品UUID/objects/sha256 内去重。逻辑媒体/存档类型与归属在数据库中。备份用 SQLite Backup API 并核验索引对象，不导出真实用户路径。当前 archive-backup 为本机完整档案副本、非脱敏手机包；A6 已另行实现脱敏、范围受控的交换格式，A8 才是真实手机读入。旧记录/累计与实测会话分别保存，不隐式合并。

## A4/A5 本地实现状态（未改变手机协议）

Schema v4 补充 capture_sources（本地授权路径）、capture_entries（独立媒体事件 + asset ID、来源与时间证据）、capture_pending（未知 Steam ID 数量）、capture_thumbnails（受限 JPEG）、capture_versions（完整存档版本元数据）及 capture_version_files（每版本的相对文件名到内容索引）。本地全档案备份包含上述数据。绝对路径、相对原始文件名可能含隐私，不直接作为手机端公开字段；A6 已实现不透明文件 ID 与显式原件选择（不提供远端路径还原）。文件修改时间不当作真实拍摄时间或伪造场次。未完成的多文件归档只有单文件资产，不发布完整版本。恢复仅提供校验后的新目录副本，不覆盖原存档。

## A6 实际 v1 格式

```text
manifest.json
records.json
objects/<game_uuid>/<sha256>             # 可选原件，无源文件名
thumbnails/<game_uuid>/<asset_sha256>.jpg  # 原件摘要命名，清单 sha256 为 JPEG 自身摘要
```

[JSON Schema](schemas/) 描述三个严格结构：[manifest v1](schemas/exchange-manifest-v1.json)、[records v1](schemas/exchange-records-v1.json)、[ready v1](schemas/ready-v1.json)。具体语义还须通过 src/exchange.rs / src/sync.rs 的校验。[合成夹具](examples/) 及生成脚本可供手机端测试。

- manifest.format = playlog.agent.exchange，schema_version = 1。package_id、device_id 均规范小写 UUID。kind full 或 delta；full 的 from_cursor 为 null，delta 的 from_cursor 非负整数，小于或等于 through_cursor。snapshot_at_unix 是该一致数据库变更日志快照时间（秒），不是手机读取时间。from_cursor 不包含，through_cursor 包含；游标按设备及固定 scope 使用。全量不是删除指令。
- selection 的 game_ids 空数组表示所有作品，否则为去重后按 UUID 字符串排序的白名单。from_unix 包含、to_unix 不包含，null 为不限制。sessions、media、saves、history 独立布尔；thumbnails、media_files、save_files 依赖对应类别。日期筛选：场次用 start_ms / 1000；媒体事件用 observed_at、资产用 created_at；存档版本用 created_at；Steam 累计/快捷方式有 last_played 时用该值，否则用 observed_at；build 用 last_updated 或 observed_at；资料用 observed_at；旧历史用 start 或 imported_at。当场次被过滤掉，媒体关联 ID 可能指向此前/其他包，保留关联而非虚构场次。
- records.json 的数组：games、installations、profiles、products、sessions、assets、media_events、save_versions、steam_history、steam_builds、steam_shortcuts、steam_details、legacy。小型作品/身份依赖随包携带；delta 只含相应变化的记录与引用对象，不发删除指令。history 包含未关联的来源快照仅在全游戏范围；game_id 为 null 不猜归属。Steam 快捷方式的 64-bit 长 ID 按十进制字符串保存。steam_details 是用户提供的离线官方商店响应白名单字段（不声称联网验证）；Steam Build ID 代表已观察本机版本而非最新公开版本。没有成绩、通关/进度、MOD、性能或日记字段。
- sessions 只输出已关闭记录，start_ms/end_ms、observed_run_ms、foreground_observed_ms、foreground_known_ms 均为毫秒；有效关系为 foreground_observed ≤ foreground_known ≤ observed_run；墙钟改变时记录跨度与观测时长可能不相等，不能从 start/end 反推观测时长，不允许把未知间隔当成已玩。结束原因保留。累积分钟、旧来源、Steam 最近游玩是独立历史记录，不合成虚假的会话。
- assets 包含内容 SHA-256、字节数、类别、游戏、可选安装/档案/场次、扩展名及可选 object/thumbnail 路径（null 表示未携带原件）；media_events 独立事件含来源时间与观察时间（秒），不能因内容相同而丢失不同事件。save_versions 只发布完整版本，files 包含不透明每版本文件 ID 和 asset_id；相对原始文件名、绝对路径和凭据不导出。该便携数据不能恢复游戏的实际存档路径；A5 本机完整备份+校验恢复仍保留原映射。
- manifest.files 按 path 字典序列出所有非 manifest 文件的路径、实际长度与小写 SHA-256；不允许未列出或遗漏项。校验 ZIP 中央目录前检查 EOCD 和边界，限总压缩/扩展 2 GiB、单项 1 GiB、manifest/records 各 32 MiB、20,000 ZIP 项、100,000 总记录（含版本文件）及中央目录 16 MiB；不支持 ZIP64、多卷、额外尾部数据、链接、重复路径、路径穿越、未知成员。对所有 JSON 必须验证字段、值、引用、ID/时间和校验值，不能只看结构 Schema 后盲目解压或导入。对原件和缩略图也必须验证字节摘要。哈希并非签名，不证明发送者身份，ZIP 不加密。
- 固定 ID：按 src/exchange.rs 定义的字段顺序将规范化 Selection 序列化为无空格 UTF-8 JSON，scope_sha256 为其 SHA-256。manifest 按结构字段顺序紧凑 JSON（与 examples/fixture/manifest.json 相同，内部 selection 及文件条目亦使用定义顺序），把 package_id 置空字符串，计算 SHA-256，取前 16 字节，将第 6 字节高 4 位设为 8（从 0 计数），第 8 字节高 2 位设为二进制 10，格式化为 UUID。生成的 ID 与 ZIP 压缩算法无关；不同压缩器生成 ZIP 时，整包 SHA-256 可不同。不要按任意 JSON 键排序替代定义字段序；不要把可变空白字节加入 canonical 计算。初次生成后 verify 使用解析并重新序列化的结构验 ID。
- package-preview 输出 manifest/records JSON，package-export 写新 ZIP，package-verify 只做验证，不提取或导入；package-ack 对实际完整 ZIP 校验并记回执，同一 ID+整包 SHA 重复不新增，不接受同 ID 不同摘要。此回执不是手机读取证明。旧 `legacy-events-preview` 单独输出兼容旧 journal_schema 的场次数组：只转换连续且运行时长等于时间跨度的整数秒场次；不把不足整秒或有未知间隔的观测硬转换。夹具已用根 journal_schema 验证。

## A7 完成标记及同步

文件夹同步目标由用户选已有目录，首次全量再增量；每个固定范围 target 独立游标与退避状态（schema v5）。先发布并核验 `<root>/<device_id>/<package_id>.zip`，再发布同目录 `<package_id>.ready.json`。WebDAV 使用同一远端目录下的 `<device_id>-<package_id>.zip` 与 `<device_id>-<package_id>.ready.json`。ready 格式 playlog.agent.ready.v1，包含 device_id、package_id、filename、sha256（整 ZIP）、bytes、scope_sha256、from_cursor、through_cursor；限 64 KiB。filename 只能为对应设备和包的规范名称，不允许路径。手机须同时验证 ZIP 和 ready 的全部字段/摘要，不能认为已存在标记就代表 ZIP 已下载完成；未下载或不吻合时等待/报告，不推进游标。

目标默认禁用；scope 固定，首次全量后无变化不生成包。重复同名内容必须完全一致，不一致不覆盖；孤立 ZIP 可恢复发布标记。只在目标端 ZIP 和 marker 完整验证后才推进 PC 游标。同步文件夹方式验证的是本地发布，不代表真实云盘完成上传；WebDAV 通过 HTTPS GET/条件 PUT/回读检查服务端内容，不证明手机客户端收到。同步不删除远端，也不传输正在写的 SQLite/WAL/SHM、任何凭据及本机配置。用户选择范围、保存私密原件之前需知悉 ZIP 未加密。

## A8 手机导入集成要求、已实现 iOS 子集（真机待验）

1. 在手机端新建兼容 v1 的独立导入类型，与根旧 journal 及用户现有移动备份格式并行，不破坏旧导入。解压前先验证大小、路径、完整校验和身份；预览库/场次/媒体/存档数量和不确定匹配，仅确认后事务写入。
2. 维护 device_id + scope_sha256 的独立游标与缺口检查，接受首个完整包；增量若有缺口应等待前包或要求全量重导。重复、旧序及范围交叠包按稳定源 ID upsert，包 ID 与 ZIP 摘要区分记录。跨设备相同 UUID、不同内容或修订冲突保留来源供确认，不能静默覆盖用户编辑。已导入全量不意味着删除以前的记录；跨范围重复记录不得重复计时。手机自己的数据与 Agent 观测、平台累计分别管理。
3. 文件内容按作品、分类、asset ID 索引；先验证后存入 App 私有路径。null 原件是索引占位，不是丢失本地存档指令。媒体、存档版本、文件对象分别去重，关联场次可稍后补齐。不要将导出的对象路径当成 PC 游戏目录。
4. 运行合成夹具、重复导入、旧包、损坏包、不完整云盘文件、delta 乱序、重叠时长及移动现有备份升级测试。真实 Windows→iOS Files/Android 文件选择器及云端传输另验；未完成之前不得宣称手机可导入新协议。共享文件和手机端代码由相应开发对话协调。

### iOS 消费端 v1 实际约束

- 路径「我的 → 同步与备份 → PC 游戏档案」；ZIP/仅元数据 JSON 文件选择、独立 Files 文件夹授权和刷新（根级 flat ready 或一级设备 UUID 子目录）。逐包预览确认；不自动后台拉取，不内置 WebDAV 账户登录，不直接读取共享链接页面。
- Agent 原始 ZIP 子集：仅无归档注释、单卷、无 ZIP64 的规范 Agent 生成包；JSON 为 stored/raw DEFLATE，二进制原件为 stored；本地头、中央目录、数据描述符、CRC、清单 SHA 与整包 ready 摘要均校验。上限与 Agent 相同：2 GiB、1 GiB 单对象、32 MiB 单 JSON、20,000 条目及 100,000 记录；本机 ledger 上限 64 MiB/100,000 记录与 10,000 receipts，安全整数上限 2^53−1（64 位快捷方式 ID 仍为十进制字符串）。使用有限块暂存/校验，导入需足够临时空间。
- 纯 JSON 为 Agent `package-preview --files none` 的 manifest/records envelope；字段可能按 serde_json::Value 排序，消费端还原结构字段序及紧凑 UTF-8，校验 canonical ID、records SHA 和长度。只接受无二进制成员的包，含原件路径的 preview 须改 ZIP。原始 ZIP 与纯 JSON 共享 package ID/来源记录键，分别记录整 ZIP SHA、规范 JSON SHA；相同内容跨传输去重，同 ID 不同 ZIP 字节仍拒绝。没有增加新的 wire schema。
- 设备+范围游标、全量基线、增量缺口与重复包检查；不同范围按设备及稳定来源 ID 去重。较旧的可变来源资料不覆盖新版，场次/媒体事件/存档版本冲突拒绝本次提交；索引-only 不抹去已存内容。私有 vault 内容按 SHA 去重，先复制并核验，再原子提交 index；存储中断可能留下未引用已校验对象，不写入部分回执或游标。预览后档案改变要求重预览。
- PC 档案保存所有毫秒级记录，展示每设备/游戏的场次运行之和（可能并发）、前台和独立平台累计历史、媒体事件、原件/缩略图、存档版本及未知关联。手动复制整秒连续、无旧场次重叠的记录进入既有本机库；稳定确定性 ID 与独立投影回执，绝不创建登录账号/所有权/虚构时间。其余场次只在 PC 档案；不在旧版 MobileTransfer、服务器快照内自动传递所有 PC vault 原件。请保留 PC ZIP/JSON 原始包。
- 共享 JS verifier/planner 在 ios/AgentExchangeCore.js。Windows 真实生产者与 Node 同源验证、Swift Foundation 隔离测试和原生 Apple 验收分开记录，详见 [Windows 交接](docs/WINDOWS_RC.md)。
- Games 延续 v1。手机端 PC 文件夹备份含聚合索引、接收回执和所引用对象，需在空索引上恢复，已有同一索引仅可修补对象。复制旧式兼容场次的回执单独导出与追加恢复，不能用回执生成游玩时长。两者均不改变原 MobileTransfer。
- PC 命令 `package-json --destination NEW_JSON` 直接生成相同的无原件 envelope，使用 UTF-8、32 MiB 上限及新文件发布。固定范围的增量可附 `--since`。托盘使用全量 ZIP，包含所有类别的索引。
