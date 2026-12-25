# PlayLog Agent · 游戏档案数据来源与实施约定

## 0.7 成就、相册与存档

Steam userdata 的 librarycache 提供账号汇总及部分成就。以实际商品编号和 strID 为准。缺少状态保留未知，缺少解锁时间不推算。用户主动授权可向自己已配对的 HTTPS PlayLog 服务读取目录。设备令牌仅用于该次请求，服务端自行管理 Steam 密钥。图标只在联网已启用时访问允许的 Steam 图片域名。desktop-achievements.json 含本机私有档案映射，迁移时妥善保护。不要公开原始日志、数据库或配置。

相册使用现有媒体及采集事件，按作品 ID 分类。两个独立事件可以复用同一个对象。Ludusavi 的商品规则、手动映射与来源组共同决定备份范围。详见[存档能力](docs/LUDUSAVI.md)。

## 0.6 受管存档

使用 [Ludusavi 0.31.0](https://github.com/mtkennerly/ludusavi/releases/tag/v0.31.0) win64 发布件，遵守 [MIT 许可](windows/Ludusavi-LICENSE.txt)。内嵌与下方索引同源的完整 manifest.yaml，附上游许可。构建期在 windows/build.ps1 核对 ZIP 及规则 SHA-256，运行时再次核对解包内容。规则、范围及备份版本均仅在本机保存，实际边界见 [能力表](docs/LUDUSAVI.md)。

## 桌面 0.5 的位置资料

离线索引只含 Windows 路径事实与 Steam、GOG 编号。固定 [Ludusavi Manifest ed36f195](https://github.com/mtkennerly/ludusavi-manifest/tree/ed36f19525e4ff03435b8daff7cf538cbe1f21b0)，上游从 PCGamingWiki 和 Steam 整理。见 [声明和许可](windows/Manifest-LICENSE.txt)。维护者从该提交取 data/manifest.yaml，核对 SHA-256 后用 Python 3 与 PyYAML 6 运行 python scripts/save_rules.py manifest.yaml。发行时直接内嵌已生成的 locations.gz，不请求外部清单、不加载清单代码。升级及回退随整版程序。已启用的来源须独立检查并按需停用。

仅使用另有 save 标签的 Windows 路径及适用的商店条件。目录位置证据和实际可复制成员分别检查。复杂通配符、未支持的变量、其他系统、仅配置项、注册表、云端、启动参数及模糊别名不展开执行。WGS、完整注册表保护和通用剧情解析不能由索引保证。

2026-12-23 用户补充：游戏档案、实时游玩记录、截图、存档、成就、进度、录像、素材、版本、可选性能与 MOD（推定，待用户纠正）、日记都应逐步纳入。PC 端只负责采集、索引、备份、导出，手机端显示。以下是目前的来源与实现决定，并非已全部开发。

## 数据来源及状态

| 项目 | 首选来源和策略 | 实际状态 / 关联阶段 |
|---|---|---|
| 游戏档案 | Steam AppID、本地 ACF、许可范围内的 Steam 官方商店/公开接口；SteamDB 仅人工查看或有明确许可后使用。区分作品和平台/安装/档案，不以名称猜测拥有权。 | A2 已实现多平台候选、精确身份关联、离线 AppDetails 标题/开发商/发行商/类型/发行日期及匹配 header URL 提示；在线官方资料 P1 |
| 实时游玩 | [PlayCounter](https://github.com/zntr1/PlayCounter) 独立识别进程的行为参考；[ActivityWatch watchers](https://github.com/ActivityWatch/docs/blob/master/src/watchers.rst) 参考前台/空闲判据，禁记录全局窗口标题或键位内容。 | A1 已有独立只读 Win32 + SQLite；Windows 实机待验。A2 已实现候选确认及 EXE 到对应安装/档案身份的绑定 |
| Steam 历史 | 本地 `userdata/<account>/config/localconfig.vdf` 的 Apps Playtime（分钟）、LastPlayed；`shortcuts.vdf` 的二进制快捷方式 ID、标题、LastPlayTime（若有）。 | A2-01 已实现 VDF/ACF 多库、账号范围、SQLite 独立历史导入；不存在的数据不推测，非 Steam 快捷方式不声称有累计游玩分钟 |
| 截图 | `userdata/<account>/760/remote/<media_game_id>/screenshots/`；Steam 媒体目录可能因版本与自定义设置不同。仅扫描原图层、不递归缩略图；完整 64 位快捷方式 ID 字符串，不能可靠匹配就待分类。 | A2-01 已实现按账号、游戏 ID 的图片数量与字节预览；A3 单文件显式复制、内容哈希去重及可选场次关联已实现；A4 已实现指定账号 760 原图自动轮询、Steam 索引 creation（否则标文件修改时间）、准确身份/可选场次、稳定检测及 JPEG 缩略图 |
| 存档 | [Ludusavi](https://github.com/mtkennerly/ludusavi) Rust 项目及 [CLI](https://github.com/mtkennerly/ludusavi/blob/master/docs/help/command-line.md)，规则库 [ludusavi-manifest](https://github.com/mtkennerly/ludusavi-manifest)。先按 CLI 版本验证 preview/API，用户确认选择后增量备份，不默认恢复或调用未知命令。 | A5 可调用用户安装的可信 Ludusavi 固定 preview/API 或导入其 JSON，禁自动清单更新及云同步；选定根/文件集进入 Agent 版本快照。未捆绑其二进制、代码或 PCGamingWiki 清单，注册表仅报告数量；已用 Windows x64 0.31.0 和隔离自定义规则验证单游戏预览与选择。其他版本和真实游戏清单待验 |
| 成就 | Steam 官方 [ISteamUserStats](https://partner.steamgames.com/doc/webapi/ISteamUserStats) 的个人成就/Schema（需合适 API 访问权限），以及经过验证的本地缓存或游戏内公开格式。 | P1；官方全成就清单与个人解锁分开。Steamworks 说明存在离线缓存，但这不保证外部程序可直接解码、可靠获取非 Steam 的解锁记录 |
| 游戏进度 | 真正进度有游戏专用解析器才自动取得，例如存档中可验证章节/任务/完成度；通用情况下用会话、成就、最近存档、手动状态、周目和目标呈现。 | 见下方数据雏形；手机端独立 UI，Agent 不伪造通关百分比 |
| 录像 | Steam [Game Recording](https://store.steampowered.com/gamerecording) 支持玩家设置录制目录；区分 Steam 原始时间轴/分段和已导出的 MP4。优先用户已导出视频和已确认目录，保留原始录制文件，不能把分段直接当成可播放 MP4。 | A4 已实现已导出视频/明确游戏专用目录自动复制和分类索引；原始 Steam 时间轴与混合 Game Bar 目录智能识别、视频缩略图后置；不自动录屏、采集语音或上传 |
| 游戏素材 | Steam 官方 [Library Assets](https://partner.steamgames.com/doc/store/assets/libraryassets) 和本地可匹配的 appcache、封面/Logo/背景图；保留来源和缓存有效期，不依赖付费第三方接口。 | P1/A2 后续，按合法可访问来源补全；缺失的图片不伪造 |
| 游戏版本 | 本地 ACF buildid、LastUpdated 为设备上观察的安装构建与更新时间；官方商店/发行说明仅描述公开版本。 | A2-01 已有 Build ID 和 LastUpdated；未来可存会话开始时的 build 及更新历史，不能假设本机总是最新 |
| 性能 | [PresentMon](https://github.com/GameTechDev/PresentMon) ETW、可选 CLI CSV；按游戏 PID/实例和观察窗口关联 FPS、帧时间等指标。 | A10/P2 先只做外部工具可选接入；默认关闭，验证开销、权限和反作弊兼容，不注入游戏 |
| MOD / 自定义内容 | Steam Workshop 有本地 appworkshop manifests / 订阅内容目录；其他 MOD 管理器和目录扫描仅对用户选择路径启用。 | A10/P2 记录名称、来源、版本、启用状态（可验证才填），不自动安装、不扫描全部磁盘、不归档付费/受限资源 |
| 日记 | 手机端手动书写，以稳定游戏、场次和日期关联。PC 可生成客观事件草稿（例如最近游玩、最近截图、最近备份），不代写用户感受。 | 下方数据雏形；正式交换 A6/A8，移动端自行开发 |

### 为什么不直接自动抓取 SteamDB

[SteamDB FAQ](https://steamdb.info/faq/) 说明不允许未经许可的自动抓取，建议从 Steam 直接获取信息。Agent 不做爬虫或绕过限制；用户可人工查阅 SteamDB 比对构建/发行历史。公开官方接口、商店资料也要核验可用权限、限流、使用条款和隐私，不默认为能取得每个玩家的个人记录或每个游戏的官方进度。

## 进度与日记的数据雏形（提案，未落地为手机协议）

进度不等于游玩时长，也不等于成就解锁比例。显示层分别呈现：游玩时长、成就已解锁/总数、进度里程碑、存档/截图时间轴、个人通关目标。只有明确来源提供真实进度比例时才显示「游戏进度 xx%」。缺少证据时用未知或用户手动填写。

以下字段只用于双方商议，全部值为合成示例；不代表已有功能或接口。

```json
{
  "progress": {
    "game_id": "synthetic-game-id",
    "status": "playing",
    "status_source": "manual",
    "completion_percent": null,
    "completion_percent_source": null,
    "achievement_progress": {"unlocked": 3, "total": 20, "source": "synthetic"},
    "playthrough": 1,
    "milestones": [
      {"title": "第一章", "source": "manual", "completed": true}
    ]
  },
  "diary_draft": {
    "game_id": "synthetic-game-id",
    "session_id": "synthetic-session-id",
    "observed_at": "2026-12-23T10:00:00Z",
    "facts": {"observed_run_ms": 3600000, "screenshots": 3},
    "personal_text": null,
    "source": "agent_event_draft",
    "editable_on_mobile": true
  }
}
```

A6 已实现 [v1 交换包](CONTRACT.md)，当前可导出游戏和身份索引、已关闭场次、媒体与缩略图索引、完整存档版本、Steam 历史/构建/快捷方式/脱敏离线商店资料；原件需明确选择。成就、任意游戏进度、性能、MOD、个人日记的数据雏形仍不是实际采集或导出字段。实际手机导入以 A8 的版本化合同和校验为准。数据来源、用户编辑、真实时间/文件修改时间、未知值分别保存。玩家写的日记不会被同步的自动事件覆盖；手机端决定展示和编辑结构。

## 实施顺序

1. A2-01 先只读取并保存 Steam 本地元数据与累计历史，初步识别截图位置（本轮）。
2. A2-02/03：自动发现其他启动器、候选合规 EXE、用户确认关联，保留账号与安装身份；A3 扩展 SQLite/资源目录。
3. A4/A5：先做真实截图增量归档、Ludusavi 预览与备份；再加入录像、配置。
4. A6/A7：按类别、游戏和时间导出带校验的 ZIP/JSON；原生托盘、自启动、独立完成标记的文件夹同步及可选 WebDAV 已实现源码；Windows 与真实服务待验。A8：独立手机导入及跨端验收。
5. A10/P1/P2：成就/进度/日记、官方游戏素材、版本历史、性能与 MOD。优先交付用户可验证的 Windows 能力，按需提前原型，不在尚无证据时声称完整功能。

所有代码和资料仅供本地使用；不需要将个人账号、Steam 用户文件夹、密钥、游玩数据、真实素材、截图、存档提交到 GitHub。
