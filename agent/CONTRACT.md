# Agent ↔ PlayLog 数据交换（提案，未定稿 / 不可视为现有接口）

现有产品契约（根 journal_schema.py、docs/mobile/MOBILE_SYNC.md、docs/architecture/ARCHITECTURE.md）是兼容基线。此文档仅供双方开发对话协调，不直接改变现有共享格式，不宣称现有手机端可读以下包。

## 本地模型
- 设备：随机稳定 device_id；不透传电脑名、Windows 用户名。作品 canonical_game_id、平台商品身份 platform/appId、本地安装 instance_id 与账号/档案身份分别保存；未知值显式未知。
- 场次：session_id（稳定）、game_id、device_id、安装/来源、start/end（UTC 时间戳）、运行时长、活跃时长及未知值、修订。暂停、休眠与重启策略单独记录。平台累计时长单独作为来源快照，不构造历史会话。
- 成就：来源、achievement_id、game_id、实际解锁时间/未知；不伪造官方解锁。截图/录像/备份：独立 media_id、内容摘要、时间、可选 session_id、游戏归属及类型；仅用相对路径；没有可靠关联的放待分类。
- 进度与日记（草案）：真实游戏进度、成就比例、手动周目与里程碑分开；Agent 仅可生成客观场次/档案事件草稿，个人日记由用户编辑，不覆盖手记。详见 [数据来源与雏形](ARCHIVE_SOURCES.md)。
- 存档与配置：按游戏/安装/档案隔离，快照 ID、生成时间、内容摘要、规则版本、恢复所需的脱敏位置标识；原始绝对路径只留本机。只复制用户选定的内容。

## A3 本地实现状态（不等于交换格式）

SQLite schema v3 已实现作品/商品/安装/档案、观察、媒体/存档索引、SHA-256 对象、变更日志和回执表；文件在本机 games/作品UUID/objects/sha256 内去重。逻辑媒体/存档类型与归属在数据库中。备份用 SQLite Backup API 并核验索引对象，不导出真实用户路径。当前 archive-backup 为本机完整档案副本、非脱敏手机包；A6 将另行生成经隐私验证的交换格式，A8 才是真实手机读入。旧记录/累计与实测会话分别保存，不隐式合并。

## A4/A5 本地实现状态（未改变手机协议）

Schema v4 补充 capture_sources（本地授权路径）、capture_entries（独立媒体事件 + asset ID、来源与时间证据）、capture_pending（未知 Steam ID 数量）、capture_thumbnails（受限 JPEG）、capture_versions（完整存档版本元数据）及 capture_version_files（每版本的相对文件名到内容索引）。本地全档案备份包含上述数据。绝对路径、相对原始文件名可能含隐私，不直接作为手机端公开字段；A6 需协商脱敏和仅用户明确选择可导出的文件映射。文件修改时间不当作真实拍摄时间或伪造场次。未完成的多文件归档只有单文件资产，不发布完整版本。恢复仅提供校验后的新目录副本，不覆盖原存档。

## 交换包草图
```
manifest.json       # schema_version, package_id, device_id, created_at, export_kind, files (sha256/size)
games.json          # 游戏与来源
sessions.json       # 实际观察到的会话
achievements.json   # 可验证来源
media.json          # 媒体索引
saves.json          # 可选存档索引
games/<game_id>/screenshots/
games/<game_id>/thumbnails/
games/<game_id>/saves/
games/<game_id>/configs/
```
数据类型与文件可选，包可按游戏、日期区间或记录增量导出。仅索引优先，媒体/存档原件按需。临时文件写完后核验并替换；云盘未完成下载不读取。严格版本、UUID/稳定 ID、长度、文件数、解压后总大小及校验限制，拒绝路径穿越、绝对路径、链接、未知必需字段和不支持版本。导入预览后事务提交；包/会话重复幂等，冲突不静默覆盖。累计来源与实际会话不盲目相加；同设备重复来源去重，跨设备重叠不确定时保留来源及人工确认。默认仅本地；同步必须明确启用，凭据保存在安全存储且不导出。

## 集成步骤
1. 阅读现有移动导入与 event schema，整理兼容映射和共享夹具。
2. Agent 端产出合成样例（无私人信息），与手机端开发者确认版本/冲突行为。
3. 新导入器必须同时兼容已有个人与跨设备备份；确认前不得修改根共享文件或直接向旧备份写入新字段。
4. 真实 Windows 文件包→iPhone/Android 导入，重导、损坏包、云盘延迟、旧版数据、重叠时长、升级恢复均需验收。
