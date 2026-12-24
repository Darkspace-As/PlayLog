<h1 align="center">PlayLog</h1>

<p align="center"><strong>属于自己的数字生活档案</strong></p>

<p align="center">
  游戏 · 阅读 · 影视
  <br>
  独立的应用体验，完整的个人记录。
</p>

<p align="center">
  <a href="#应用矩阵">应用矩阵</a> ·
  <a href="#设计与架构">设计与架构</a> ·
  <a href="#下载与使用">下载与使用</a> ·
  <a href="#开发与文档">开发与文档</a> ·
  <a href="#参考与致谢">参考与致谢</a>
</p>

---

PlayLog 是一个以个人数据为中心的多应用项目，致力于整理游戏、阅读和观影过程中的收藏、进度、活动历史与回忆。不同领域拥有各自完整的应用体验，而不是同一个记录工具中的内容分类。

项目以 **iOS 原生体验、本地优先、授权自动记录、数据自主可控** 为设计方向。目标是在同一个安装包中自由切换多个独立应用，同时保留现有 PlayLog 的跨平台能力和独立 Windows Agent。

> **iOS 多应用源码整合版** · 三个根界面已接入同一工程。Apple SDK 编译、模拟器和真机验证仍待完成。本分支没有对应安装包，历史预发行版本只包含当时的游戏应用。参见 [测试矩阵](docs/integration/TEST_MATRIX.md) 和 [交接](docs/integration/HANDOFF.md)。

## 应用矩阵

| 应用 | 产品定位 | 开发状态 |
| --- | --- | --- |
| **PlayLog · 游迹** | 游戏库、游玩记录、账号、成就、收藏、游戏日记与统计 | 公开账号身份核对、PC 回执、配对云同步与分步恢复 |
| **BookLog** | 书籍与小说管理、阅读进度、阅读历史、笔记与阅读统计 | 独立加密备份、Reeden 授权读取、自建书库云同步与重读核对 |
| **FilmLog** | 电影、电视剧、动漫片库、观看进度、追剧与个人观影档案 | 双设备增量同步、冲突选版、独立加密备份、Jellyfin 配对与 Simkl 后台检查 |
| **MusicLog** | 音乐记录与个人音乐档案 | 预留，需求待定 |

PlayLog 为当前仓库名称及游戏应用名称。其他模块名称暂定，最终产品品牌、图标和命名将在整合阶段确定。

### PlayLog · 游戏

<p align="center">
  <img src="docs/images/ios-preview.jpg" width="700" alt="PlayLog 历史 iOS 游戏应用预览">
</p>
<p align="center"><sub>既有游戏应用预览，仅代表历史游戏界面，不是多应用整合后的效果。</sub></p>

游戏库可按标题、平台或商品 ID 查找。帮助页支持按问题与答案搜索。本机模式可逐个授权 Steam、GOG 公开资料前台刷新。GOG 自动刷新需要核对稳定玩家编号。遇到限流或服务暂不可用时，账号页会显示下次可检查时间，同一设备的 GOG 账号共享等待。未取得编号时请先手动检查。可单独检查一个已授权账号。一次关闭本机所有公开游戏更新时，其他窗口也会停止相应请求。账号变化、撤权或权限过期会阻止旧响应写入。新恢复的账号须在本机重新确认。平台累计时长不会生成游玩场次。可按全球解锁率筛选 Steam 成就并起草个人挑战，重命名智能列表或确认替换筛选条件。挑战草稿不会产生解锁记录。支持已有的文件互传、备份和同步机制，并通过独立 Agent 扩展电脑游戏活动记录。

跨设备目录仍传送兼容的 v1 快照。收件端核对配对和回执，相同快照跳过，旧版本或冲突项提示核对。双向交换在写入前检查合并后是否超过 24 MB。中断后在原交换页按已确认的接收范围继续，完整落库且回执匹配时可完成收尾。撤销配对会使旧确认失效。文件可能包含私人笔记，请仅选择可信目录。

[游戏开发分支](https://github.com/Darkspace-As/PlayLog/tree/Games) · [既有游戏文档](docs/README.md) · [平台能力边界](docs/architecture/PLATFORM_LIMITS.md)

### BookLog · 阅读

将作品、版本和阅读轮次分开管理。可手工录入、选择 EPUB 提取书目，或主动向 Open Library 发送书名或 ISBN 查询，核对版本后添加。页码、章节与阅读时长分别记录。月报区分来源汇总与手工阅读。

可从在读轮次继续，按书名、版本和日期筛选手工阅读历史，从月报查看记录。日历分别展示来源统计、手工阅读和读完次数。可纠正最近一次结束的轮次，按月回顾重读。不同 ISBN 的版本需核对后处理。导入 Reeden 备份前可预览新增、重复和冲突。通过 HTTPS WebDAV 只读连接指定备份后，可选进入时刷新，或另行开启前台每 15 分钟检查。支持取消、条件读取和手动重新下载核对。无法解析的隐私状态会暂停访问。已保存的 Reeden 连接若被服务器拒绝，自动读取会暂停。手动验证成功后可恢复原有许可。实际云端更新、删除与重读语义仍需验证。

若需要后台刷新，在“我的 → 连接与导入 → WebDAV 备份同步”保存连接后，单独开启“允许系统后台检查”。默认关闭，按档案和连接授权。可在切换器的“自动检查”中设置最短间隔。系统决定执行时间，锁屏时不读取。自动检查可单独关闭蜂窝网络，手动读取会重新核对已保存的连接。大备份可前台手动同步。旧版连接缺少当前档案的前台授权时，请先核对档案并重新开启自动刷新，原凭据和手动同步仍可用。

在“我的 → 阅读偏好”可选择授权今日阅读摘要。整合宿主新增本机快捷指令，仅读取近期汇总，来源和手工时长分开显示。默认关闭，停用 BookLog 后不返回摘要。锁屏和 Siri 行为待真机验收。

[书籍模块](ios/Modules/BookLog/README.md) · [来源研究](docs/book/RESEARCH.md) · [书籍交接](docs/book/HANDOFF.md)

### FilmLog · 影视

片库、追踪、片单和档案分别承载电影、剧集及动漫。支持离线添加、逐集记录、重看、评价、日记、缓存播出日期和月年回顾。TMDB 需要用户配置令牌。可编辑本地播出日期，按日筛选追更中的未看单集。Trakt 可选择在本机保留续读位置，下次需重新授权并核对历史变化。Jellyfin 按个人令牌核对用户，Emby 由用户填写 ID。两者均提供分页预览。播放位置不推算为观看历史。Bangumi 和 Plex 仍限预览。年报可逐月查看，未提供日期的观看记录不会分摊到某月。

在“档案 → 设置 → 其他影视平台 → Simkl”输入已注册 AUTH V2 应用的公开 Client ID。选择“使用 Simkl 登录”时，需将移动客户端的回调精确登记为 `app.darkspace.filmlog://auth/simkl`。也可单独选择设备码。连接超时会延长轮询间隔，撤权或过期的结果无法用于入库。两种方式都只申请读取片库。首次确认片库后，前台自动检查与系统后台检查分别授权。前台最短间隔可选 15 分钟、1 小时、6 小时或 24 小时。限流或网络故障时前后台共同延长重试间隔。读取片库和确认导入前会核对远端账号，身份不符则暂停。分页时持续检查本机授权。在另一个窗口关闭前台检查，迟到的结果会被丢弃。后台只保存待复核的变化或摘要。在你核对或清除暂存前，系统不会再为此账号申请采集任务，影视云同步仍可独立运行。返回前台时重新确认，片库已变化则重建预览。只有确认入库才推进同步位置。远端移除仅提示，本机不会根据片库状态生成观看历史。可请求撤销授权或仅移除本机连接。大库可按类型和状态分段读取，任何一段有误都保留原确认位置。详见[接入条件](docs/film/HANDOFF.md)。

在“档案 → 设置 → 设备配对与同步”可核对另一台设备和未解决的分歧。两端都编辑了同一项时，当前片库先保留本机版本。选择版本后，先检查将移出的旧版本及其他集共用的季名，再确认。可在“传输与恢复”查看待发包和可用旧版本。本机最多保留最近 10 项，每项一版，合计最多 8 MB。解除配对会清空这些版本。

在 Jellyfin 连接页输入可信的 HTTPS 地址，用已登录设备批准临时配对。FilmLog 会在保存前核对账号。服务器授予的是个人会话，可能包含写权限。应用仅用它读取和注销。异常退出后请检查服务器设备列表。

[影视模块](ios/Modules/FilmLog/) · [来源研究](docs/film/RESEARCH.md) · [影视交接](docs/film/HANDOFF.md)

### PlayLog Agent · Windows

[PlayLog Agent](agent/README.md) 是独立的 Windows 游戏活动采集器，不要求作为游戏启动器使用。项目包含游戏进程观察、时长记录、本地档案发现、截图与录像归类、版本化存档和可验证的 ZIP / JSON 数据交换等源码能力。

Agent 与手机应用独立运行、构建和发行。既有交换协议继续兼容，Windows 原生与手机真实交换仍需按对应阶段验收。

[Agent 项目](agent/README.md) · [使用文档](agent/docs/USAGE.md) · [数据交换合同](agent/CONTRACT.md)

## 设计与架构

### 一体安装，独立体验

从游戏的“今天”、书籍的“阅读”、影视的“片库”或各自设置进入切换器。可调整顺序、启用或停用应用。新窗口默认回到上次使用的应用，也可固定启动应用。已有窗口优先恢复自己的选择。各模块保留独立导航、主题、数据库、账号与同步队列。停用不会删除档案。

在“切换应用 → 自动检查”可暂停全部应用或单个应用，查看 BookLog 与 FilmLog 后台请求状态。更改立即作用于所有窗口，解除总暂停会保留单独暂停的选择。暂停也会停止相应的云端增量交换、书籍后台刷新及影视自动读取。仍可手动交换文件。需要断开账号时请在相应应用中操作。

~~~text
PlayLog.app  /  app.darkspace.playlog
├── AppShell        注册、切换、生命周期与备份文件管理
├── Home            游戏原生五栏、六布局、八配色
├── BookLogUI       阅读、书架、档案、我的
└── FilmLogUI       片库、追踪、片单、档案
~~~

MusicLog 仅预留标识。Windows Agent 独立运行。游戏沿用原路径、历史格式与 Agent ZIP/JSON 合同。书籍和影视用本地 Swift Package 链接，开发宿主和测试样例不进入应用 target。详见 [模块合同](docs/integration/MODULE_CONTRACT.md)。

### 产品设计原则

- **原生体验**：iOS 优先，利用 SwiftUI 与系统 Liquid Glass（iOS 26+），在旧系统上按能力降级。
- **清晰层级**：通过独立导航和多级页面组织复杂功能；界面内部保持一致，各应用不必采用同一视觉主题。
- **记录可信**：区分真实事件、来源快照、累计统计、估算与手动输入；缺失信息保留未知。
- **本地优先**：外部服务按用户授权接入；同步失败、数据冲突和导入恢复均应可见、可控。
- **兼容与可持续**：保护既有档案、备份和历史发行；独立开发、小步审查、分阶段验证。

详见 [多应用总规划](docs/integration/MASTER_PLAN.md) · [现有系统架构](docs/architecture/ARCHITECTURE.md) · [游戏 UI 规范](docs/architecture/UI_SPEC.md)。

## 下载与使用

目前可下载的是既有 PlayLog 游戏项目的历史预发行版本，不包含完整 BookLog、FilmLog 或统一应用切换器。未签名 iOS IPA 需自行完成适用的签名；源码检查点不等于正式发行。

| 平台或组件 | 当前入口 |
| --- | --- |
| iOS / Android | [历史版本下载](https://github.com/Darkspace-As/PlayLog/releases) · [移动端安装指南](docs/mobile/MOBILE.md) |
| Web / 自托管 / 旧桌面端 | [快速开始](docs/QUICK_START.md) |
| Windows Agent | [源码使用指南](agent/docs/USAGE.md) |
| 数据互传、同步与恢复 | [移动端同步文档](docs/mobile/MOBILE_SYNC.md) |

## 数据与隐私

用户决定记录哪些活动、连接哪些账号，以及何时导出和同步。各应用独立维护数据与凭据，不因切换应用而改变记录归属；关闭应用模块不等同于删除其数据。第三方服务遵守实际权限、授权范围与使用条款。

### 在两台设备之间同步

两台设备都应使用支持相应格式的版本。游戏和自建书库先在一端导出，在另一端核对、接收并回传。之后可以手动传送增量文件，或单独授权自动交换。影视通过配对码建立关系，直接使用加密同步目录。

| 入口 | 可交换的内容 | 需要注意 |
|---|---|---|
| PlayLog 本机模式 → 跨设备同步 → 双向增量交换 | 账号资料、游戏、场次、个人档案和列表 | 首包不指定接收设备。核对首次回复的设备和交换编号。分歧时可只接收新增内容。原 v1 快照与授权目录仍提供单独入口 |
| BookLog 我的 → 连接与导入 → 设备间同步 | 自建作品、版本、阅读轮次、手工记录、位置、收藏和笔记 | 删除和冲突逐项确认。笔记可同时保留两版。写入前另存恢复副本。Reeden 仍只读 |
| FilmLog 档案 → 设置 → 设备配对与同步 | 默认本地档案的作品、观看状态、季集、手工观影日记、评分、影评和片单 | 两端互填配对码。平台原始观看事件、账号、令牌、待确认预览与来源同步位置留在本机。缺少一条记录不会自动删除另一端的版本 |
| FilmLog 档案 → 设置 → 其他影视平台 | 按来源读取片库或播放状态 | 预览后确认。对外不回写影视状态 |

在整合宿主中，游戏和书籍交换默认使用密码加密。请将密码与文件分开传递。独立开发版本未接入宿主保护时仍导出明文。手动交换无需共享云盘账号，不会自行上传文件。

### 配对后的自动云同步

1. 游戏和书籍先手动完成一次往返，独立核对设备与交换编号。影视在两端分别生成配对码，私下交换并核对确认。为每个应用在自己控制的 HTTPS WebDAV 服务器上准备专用空目录。每对设备使用不同目录，服务器须支持 Basic 认证、强 ETag 和条件 PUT。建议开启历史版本。
2. 从“切换应用 → 加密云同步”进入对应应用。在两端填写同一目录和同一加密密码。服务器凭据应限定目录权限，使用独立的应用专用密码。
3. 授权后，打开对应应用或系统安排后台刷新时，客户端可以自动接收、合并无冲突的增量并加密回传。每个应用可分别设置最短间隔和蜂窝网络权限。在对应应用的“云同步”页关闭“自动收发”，可保留配对与手动恢复入口。关闭蜂窝网络也会限制该应用取回密文。影视会在收到数据后回传一次变更或空回执，空闲时停止互传回执。系统可能推迟或跳过后台机会，锁定设备时不访问凭据。
4. 如果出现分歧，先分别备份。游戏和书籍可以暂停另一端，取回加密文件后在应用内手动核对。两端并行重读时，只有已共享的同一版本、相符的轮次和不重叠的时长日期才可能允许手动对齐。手动推进轮次后重新授权。
5. 影视的分歧保留在“需核对的版本”。收到回执只表示对方已保存数据或待核对项。若通道暂停，处理后回到“加密云同步”重试。解除配对会清除本机交换进度及未采用的版本，仍须在切换器中清理授权。云端密文只用于同步和保留版本，不能作为完整片库恢复。

游戏接收中断后，如果无法确认哪一步已经写入，请先保留接收文件和本机备份。选择保留本机将跳过结果不明的步骤。关闭某个游戏账号的公开检查不会关闭其他账号的许可。若授权修改未保存，请重新核对。

空闲时，客户端可向服务器确认文件是否变化，减少重复下载。即使服务器文件没有变化，也会核对本机是否有内容需要发送。“取回云端加密文件”始终重新下载。

书籍可分轮发送作品、版本、收藏和笔记。阅读轮次与相关时长、位置一起核对。冲突页可筛选待处理项，确认时会统计整轮影响。每个交换包仍限 16 MiB，个人书库交换上限仍为 50,000 行。如果手工导出时中断，重新打开设备间同步页，选择已保存的原文件核对，确认后才推进轮次。

“同步诊断”显示本机最近的检查、成功时间和错误类别。服务器要求稍后重试时，等待期也适用于手动请求和密文取回。自动写入遇到服务器版本变化时，客户端最多重新读取核对一次，仍有分歧则停止本次尝试。请在对端核实是否收到变更。

云端只存放当前加密交换文件，文件名、长度和访问时间仍可见。自动同步所需的密码保存在本机钥匙串，不能取代独立备份。撤销授权不会删除服务器文件，已发出的请求仍可能送达。书籍与游戏各自的本地恢复副本需要单独保管。详见[同步合同](docs/integration/MODULE_CONTRACT.md)。

### 组合备份与恢复

切换器的“备份与恢复”接收各应用已导出的文件。游戏选择本机跨设备同步导出的原始 JSON，书籍选择便携备份，影视选择带校验的新版备份。整合宿主中的书籍独立备份默认加密（.bookloglock）。影视可在“档案 → 设置 → 备份与恢复”选择“加密导出备份”（.filmloglock）。请逐个添加独立加密文件并输入对应密码，核对后可与其他模块合包。原有明文 BOOKLOG1 文件仍可读取。每种最多一份，合计最多 64 MB。可以分次添加或左滑移除。原始数据库、旧格式、大文件、PC 档案和周目继续走各应用原有入口。

优先选择“加密保存组合备份”。新包使用 `.playloglock`，密码至少 12 个字符，请独立保管。遗忘后无法找回。加密只保护新生成的文件，原件保持不变。点选任一已验证成员，可直接另设密码加密导出，无需先存一份明文。书籍和影视可回到各自应用解锁。游戏单项导出为只含游戏的 .playloglock，在备份中心打开。导出明文需再次确认。

恢复时选择“检查并拆分组合备份”。密码错误或认证失败时不会提取内容。旧版 `.playlogset` 仍可读取，校验和不能证明文件来源。清单和边界完整时可选择校验通过的成员。遇到同类备份，可以只替换临时选择。最后在各应用中预览确认。

导出加密文件后，可在备份中心选择“核对已保存的加密副本”，再选刚保存的文件。核对只比较这一次导出的密文，不改动档案。离开本次会话后需通过原恢复入口验证密码与内容。若文件不一致，请保留原件并等文件服务完成同步后再试。

书籍会在导出、预览、手动合并与启用恢复档案前检查剩余空间。档案清单可查看本机占用，不自动删除旧副本。书籍恢复到独立档案，旧客户端无法读取 v9，升级前需保留原快照。影视独立加密包也可直接在 FilmLog 解锁并预览。旧明文需明确确认。升级后首次成功写入会升级本机影视配对状态库，旧客户端无法读取新版配对状态。影视主库与原有备份格式不变。影视可恢复到空档案，或对非空档案预览后只追加可确认的新记录。若空档案已配对，先备份并核对未解决的分歧，再解除配对后恢复。同来源同事件的冲突可切换计入统计的版本，两份记录都保留。其他跳过项仍在原文件。合并成功后没有自动撤销，请先导出本机备份。

禁止将私人档案、账号凭据、Cookie、真实媒体、存档及私人记录提交到仓库。不同应用在同一安装包内采用逻辑数据隔离，不宣称具有独立系统沙盒级的安全边界。

## 开发与文档

### 仓库结构

以下为整合分支的主要目录。

```text
PlayLog/
├── ios/              iOS 宿主和原有游戏应用
│   ├── AppShell/      根工厂、切换器与组合备份
│   └── Modules/       BookLog 和 FilmLog 本地包与开发宿主
├── ios-tests/        iOS 单元测试
├── ios-ui-tests/     iOS 界面测试
├── android/          既有 Android 应用
├── web/              Web / PWA
├── playlog_core/     Python 服务内部模块
├── agent/            独立 Rust / SQLite Windows Agent
├── miniapps/         游戏声明式扩展与示例
├── tests/            共享回归、基准与集成测试
└── docs/             用户指南、架构与开发档案
```

### 开发路线

稳定主线 main 保留历史检查点。开发分支为 [Games](https://github.com/Darkspace-As/PlayLog/tree/Games)、[feat/book-prototype](https://github.com/Darkspace-As/PlayLog/tree/feat/book-prototype) 和 [feat/film-prototype](https://github.com/Darkspace-As/PlayLog/tree/feat/film-prototype)。总控在 integration/multi-app 逐批审查与合并。参见 [文件归属](docs/integration/OWNERSHIP.md)、[看板](docs/integration/TASK_BOARD.md) 和 [合并记录](docs/integration/MERGE_LOG.md)。

### 本地验证

Linux 本地回归需要 Python 3、psutil、Node.js、Swift、sha256sum、SQLite、OpenSSL 3 和 zlib 开发文件。加密互通测试另需 OpenSSL 开发文件和本地 Swift Crypto 3.6.1 源码。在整合分支根目录执行。脚本分别检查进程与 HTTP、游戏互传、两套 Swift 包、联合备份和原生测试清单。

~~~bash
export PLAYLOG_SWIFT_CRYPTO=/absolute/path/to/swift-crypto
bash tests/integration/check_portable.sh
~~~

加密联合测试分别建立两份书库与两份片库，模拟条件写入冲突和回执丢失。仅在可隔离挂载的临时 Linux 环境中设置 PLAYLOG_CLOUD_TLS=1，可在相同回归中增加影视双端 HTTPS 加密收发。另用 Python Playwright 和 Chromium 运行双会话回写测试。可用 CHROMIUM_PATH 指向本机浏览器。测试使用临时数据库与本地回环端口。Node Playwright 的布局和离线测试、隔离的 HTTPS 回环需另跑，见[测试矩阵](docs/integration/TEST_MATRIX.md)。

~~~bash
python -m tests.integration.smoke
python -m tests.integration.smoke --parallel
~~~

可选运行 `python -m tests.integration.simkl_discovery` 核对 Simkl 的公开授权端点、签发方、PKCE 支持和只读范围。该命令需要联网，不提交 Client ID 或请求令牌。

原生验证需要 macOS、Xcode 26、XcodeGen 与专用模拟器。先用 xcrun simctl list devices available 确认模拟器标识，再传入其 UUID 与新结果目录。脚本在临时副本生成工程。三个方案分别运行，核对测试方法、结果包和主应用产物中的 Bundle ID、设备支持、多窗口声明及唯一的后台刷新标识。完整导航验收使用 iOS 26 iPhone 模拟器，iPad 与旧系统另做专项验证。

~~~bash
bash tests/integration/check_native.sh "$SIMULATOR_UDID" "$RESULTS_DIR"
~~~

Linux 进程、HTTPS 回环、浏览器回归和设备清单见 [测试矩阵](docs/integration/TEST_MATRIX.md)。

### 文档索引

| 分类 | 入口 |
| --- | --- |
| 多应用规划 | [总体规划](docs/integration/MASTER_PLAN.md) · [并行开发规范](docs/integration/AI_PROMPTS.md) |
| 用户指南 | [快速开始](docs/QUICK_START.md) · [文档中心](docs/README.md) |
| 技术架构 | [架构文档](docs/architecture/ARCHITECTURE.md) · [目录指南](docs/development/REPOSITORY_LAYOUT.md) |
| 开发协作 | [AGENTS.md](AGENTS.md) · [历史封存与交接](docs/development/FROZEN_STATUS.md) |
| 游戏与 Agent | [游戏路线图](docs/development/ROADMAP.md) · [Agent 路线图](agent/PLAN.md) · [交换协议](agent/CONTRACT.md) |
| 问题与建议 | [GitHub Issues](https://github.com/Darkspace-As/PlayLog/issues) |

## 参考与致谢

感谢以下项目、技术文档及开源社区。参考来源分为已有研究依据与后续候选方向，不代表全部已被集成。

### 游戏与活动记录

| 项目或资料 | 参考方向 |
| --- | --- |
| [Playnite](https://github.com/JosefNemec/Playnite) · [Heroic Games Launcher](https://github.com/Heroic-Games-Launcher/HeroicGamesLauncher) | 多平台游戏库、来源适配与元数据管理 |
| [Steamworks Web API](https://partner.steamgames.com/doc/webapi_overview) | Steam 数据接口与权限边界 |
| [Ludusavi](https://github.com/mtkennerly/ludusavi) | 游戏存档发现与备份 |
| [ActivityWatch](https://github.com/ActivityWatch/activitywatch) | 本地活动观测与事件建模 |
| [RomM](https://github.com/rommapp/romm) | 游戏档案与元数据组织 |

### 阅读与影视

| 项目或资料 | 参考方向 |
| --- | --- |
| [Open Library](https://openlibrary.org/dev/docs/api/search) · [Reeden](https://docs.reeden.app/backup) · [BookWyrm](https://github.com/bookwyrm-social/bookwyrm) | 书目检索、授权备份和阅读管理研究 |
| [Yamtrack](https://github.com/FuzzyGrim/Yamtrack) · [Ryot](https://github.com/ignisda/ryot) | 媒体进度、重复体验与个人记录 |
| [Jellyfin SDK](https://typescript-sdk.jellyfin.org/interfaces/generated-client.UserItemDataDto.html) · [Trakt API](https://trakt.docs.apiary.io/reference/sync) | 观看状态、历史事件与授权同步研究 |
| [Simkl 授权码](https://api.simkl.org/api-reference/oauth2-authorization-code) · [设备授权](https://api.simkl.org/api-reference/oauth2-device) · [Jellyfin Quick Connect](https://jellyfin.org/docs/general/clients/quick-connect/) | 浏览器授权、设备配对及连接管理 |
| [CryptoKit](https://developer.apple.com/documentation/cryptokit/aes/gcm) · [CommonCrypto](https://github.com/apple-oss-distributions/CommonCrypto/blob/main/include/CommonKeyDerivation.h) | Apple 平台的文件保护与密码派生 |
| [Swift Crypto 3.6.1](https://github.com/apple/swift-crypto/tree/3.6.1) · [许可](https://github.com/apple/swift-crypto/blob/3.6.1/LICENSE.txt) · [OpenSSL 3](https://www.openssl.org/) | Linux 测试与格式互通，未打包进 iOS 应用 |
| [Apple Background Tasks](https://developer.apple.com/documentation/backgroundtasks/choosing-background-strategies-for-your-app) | 系统后台刷新、取消与运行时限 |
| Plex、Emby、TMDB、Bangumi | 媒体资料与授权接口，实际权限和配额待验 |

### 原生设计与技术

- [Apple Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/) — 原生界面、导航与可访问性设计参考。
- [SwiftUI](https://developer.apple.com/documentation/swiftui) — iOS 原生界面及交互实现。

详细研究与许可边界见 [开源研究](docs/research/OPEN_SOURCE_RESEARCH.md)、[开源审阅](docs/research/OPEN_SOURCE_REVIEW.md)、[Agent 数据来源](agent/ARCHIVE_SOURCES.md) 及 [多应用规划](docs/integration/MASTER_PLAN.md)。

参考不等于复用上游源码、专有界面、图片素材或凭据。任何第三方代码、资源、数据与服务的实际使用，均须单独核查其许可证、署名义务、授权范围和分发条件。

### 第三方许可与致谢

感谢 [SQLite](https://www.sqlite.org/copyright.html) 和 [zlib](https://zlib.net/zlib_license.html) 项目。两个 Swift 包使用系统 SQLite，书籍模块还使用系统 zlib。开发工具 [XcodeGen](https://github.com/yonaskolb/XcodeGen/blob/master/LICENSE) 采用 MIT 许可。旧端依赖 [psutil](https://github.com/giampaolo/psutil/blob/master/LICENSE)，分发时须保留适用声明。Windows Agent 的依赖另见 [Cargo 清单](agent/Cargo.toml)。

This product uses the TMDB API but is not endorsed or certified by TMDB. 公开分发前需复核 [TMDB 署名、标志与商业使用条款](https://developer.themoviedb.org/docs/faq)、[Open Library 使用规则](https://openlibrary.org/developers/api) 及其他来源授权。以上是已知依赖和参考资料索引，发行前仍须核对最终二进制和素材清单。
