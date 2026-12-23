> 源码开发预览。封存时的 CLI、协议、使用示例和历史验收记录；当前状态见 [项目首页](../README.md)。以下命令除明确说明外从 agent/ 执行。

# PlayLog Agent · Windows 采集器

独立于手机界面的轻量 Windows 游戏活动采集工程，和 PlayLog 手机端共享同一 Git 仓库，但独立开发、测试、构建及发布。当前状态：**A1–A7 核心源码、CLI 与 Win32 托盘原型已实现，A8 已新增 iOS 导入源码（0.1.0-alpha.1 开发分支），Linux 回归与 Windows x64 类型交叉检查通过；仍待 Windows 实机与原生构建验收**。

## 产品边界

- Windows：开机自启动（用户可关闭）、系统托盘、游戏识别、会话记录、截图/录像归档、存档与配置备份、数据导出及可选文件同步。无需通过指定启动器启动游戏；不做游戏封面墙、商城或完整统计界面。
- 手机：iOS/Android 继续在现有工程内开发，负责游戏库、成就、相册、记录、统计、日记、通关管理与导入预览。采集器不负责手机 UI。
- 不论从 Steam、Epic、GOG、桌面快捷方式、模拟器或本地程序启动，只监测用户实际运行的游戏；不修改平台拥有状态、成就、DRM 或游戏程序。
- 本地优先，默认断网可用。用户选定目录和保留范围；不同游戏和设备的数据独立归档，可选全量/增量 ZIP 或 JSON 导出，支持指定坚果云/iCloud Drive/OneDrive 同步文件夹及可选 HTTPS WebDAV（服务实测待验）。

## 工程入口

- [协作规则](../AGENTS.md)
- [独立路线及验收](../PLAN.md)
- [A6 数据交换合同与 A8 集成约定](../CONTRACT.md)
- [开发日志与接手](../DEVELOPMENT_LOG.md)
- [游戏档案数据来源与进度/日记雏形](../ARCHIVE_SOURCES.md)

## A1 · 现有源码的使用方法（开发预览）

目前为 CLI 与托盘源码原型，不是正式发布的 Windows 安装包；用户使用正式版时不需要安装 Rust。开发者可以在 Windows PowerShell 中执行（已验证工具链为 Rust/Cargo 1.100.1，尚未承诺最低版本；默认内置 SQLite，Windows 原生构建需可用 C/C++ 构建工具）：

```powershell
cd agent
cargo test --locked --all-targets
cargo run --locked -- register --title "我的游戏" --exe "D:\Games\MyGame\Game.exe"
cargo run --locked -- list
cargo run --locked -- run
```

保持 run 运行，从 Steam、桌面或其他地方直接启动登记过的 EXE。在另一终端：

```powershell
cargo run --locked -- status
cargo run --locked -- scan
cargo run --locked -- stop
cargo run --locked -- export-preview
```

- A1 默认每 2.5 秒观察一次；可用 `run --poll-ms 500` 至 `10000` 调整。登记精确绝对路径，不监测未知程序；同一游戏可用 `register --game-id UUID --exe PATH` 添加另一个有效的可执行文件。用 `disable UUID` / `enable UUID` 禁用或启用该游戏。
- 游戏的多个已登记进程重叠时只计一次。PID 与创建时间共同识别进程，时钟跳变、采样中断、不可访问与异常退出以最后确认点收尾。采样得到的是**观察到的运行时长**，前台窗口证据另记，不等于玩家活跃时长。短于轮询周期的运行可能被漏掉。未运行 Agent 的历史时长不可凭空复原。
- 同一数据目录仅允许一个记录器运行；默认本地目录为 `%LOCALAPPDATA%\PlayLogAgent`。可在命令前加 `--data-dir PATH` 隔离测试数据。SQLite 是本地权威索引，文件锁与 WAL 不要共享到同步盘。
- `export-preview` 将已完成会话输出到 stdout，排除 EXE 路径、PID、账号凭据；它是 A1 调试预览，**不是手机导入格式**。用户填写的名称/来源仍应自行审阅。
- A2-01 已增加 Steam 本地多库、账号历史、非 Steam 快捷方式、构建版本和截图目录分组预览。A2-02/03 已加入其他平台候选与精确 EXE 绑定、完整身份与旧数据导入；A3 已加入档案存储、备份校验。A4 已实现授权目录自动媒体归档、A5 已实现存档扫描与版本备份；A6 已实现校验交换包，A7 已实现托盘、可选自启动及同步。默认离线、不自动设置自启动；A8 iOS 导入源码及合成协议联调已完成，原生与真实双端待验。

### A2 · Steam 本地档案预览和导入

```powershell
# 仅发现本机安装清单，默认不读取任何账号目录
cargo run --locked -- steam-scan --root "D:\Steam"
# 用户明确选择读取全部本地 Steam 账号 + 截图目录（不打开图片，不复制）
cargo run --locked -- steam-scan --root "D:\Steam" --account all --media yes
# 确认预览后导入安装、历史、快捷方式到 Agent DB
cargo run --locked -- steam-import --root "D:\Steam" --account all
cargo run --locked -- steam-catalog
```

标准 Windows 安装路径唯一时可以省略 `--root`；自定义路径应明确指定。可用 `--account 数字目录ID` 只读选定本地账号；缺省不读取账号历史。输出不会显示完整路径、真实账号目录标识和快捷方式启动参数；持久化使用本地随机档案 UUID，对账号目录 ID 的映射只留 SQLite。首次打开已识别 A1 数据库先备份原库再事务升级到 schema v5，保留原设备、映射及会话。非 Steam 的 64 位 GameID 按字符串输出，未知值仍是 null。安装清单的 Build ID 不是公开营销版本号或所有权证明。截图分组只数已有图片和字节，未备份原图；没有可靠匹配的组标 unresolved。Steam 历史累计分钟不与 Agent 实测时长相加。目录或文件格式变化时会提示警告；曾导入的数据不会因本轮缺失而删除。这些数据仍在 `steam-catalog`，确认商品后可关联至作品 UUID；A6 的 history 类别导出脱敏快照，A8 iOS 接收端已接入独立 PC 档案。

### A2 · 跨平台识别、档案身份与旧记录

```powershell
# 只读预览，不创建 DB；手动给出自定义根目录
cargo run --locked -- discover --source auto
cargo run --locked -- discover --source local --root "D:\Games\MyGame" --title "我的游戏"
# 保存候选并检查随机 UUID，确认才开启精确 EXE 监听
cargo run --locked -- discover-save --source steam --root "D:\Steam"
cargo run --locked -- candidates
cargo run --locked -- confirm --candidate CANDIDATE_UUID
cargo run --locked -- identities
cargo run --locked -- profile-add --platform steam --label "我的档案"
cargo run --locked -- legacy-scan --file "D:\Old\tracker.db"
# 确认旧数据后才导入；重复不会增加历史记录
cargo run --locked -- legacy-import --file "D:\Old\tracker.db"
cargo run --locked -- legacy-catalog
cargo run --locked -- steam-details-import --file "D:\Metadata\appdetails.json"
cargo run --locked -- steam-details
```

来源支持 steam、epic、gog、heroic、local；auto 只使用已知标准根。平台商品、作品、安装、档案分离。精确 manifest EXE 优先，推断匹配优先最深目录，同级冲突等待确认；不会自动登记安装器/未知进程。可用 confirm --game-id UUID 关联已知作品，rename 保留作品 UUID。换账号时先 stop，再用 confirm --game-id UUID --profile-id UUID --switch-profile yes 明确切换，保留历史场次及原安装。账号不会自动推断。旧 tracker 仅白名单只读完成记录/库快照；平台累计及旧历史绝不充当实测场次。Steam 商店资料只允许显式导入离线 AppDetails JSON（非自动网络爬取，非拥有权或来源真实性证明）。

### A3 · 本地档案与备份

```powershell
# 示例 UUID 需替换为 identities 中实际值
cargo run --locked -- archive-add --game-id GAME_UUID --kind screenshot --file "D:\Screenshots\example.png"
cargo run --locked -- archive-add --game-id GAME_UUID --kind save --file "D:\Saves\slot1.sav"
cargo run --locked -- archive-list
cargo run --locked -- archive-policy --max-bytes 10737418240 --keep-days 90
cargo run --locked -- archive-doctor
cargo run --locked -- stop
cargo run --locked -- archive-backup --destination "E:\PlayLogAgent-Copy"
cargo run --locked -- --data-dir "E:\PlayLogAgent-Copy" archive-doctor
```

原件保持不动；SQLite 索引关联作品、安装、档案和可选场次；按游戏 UUID / SHA-256 存储内容、支持独立分类和同游戏内容去重。archive-add 是显式单文件归档（按扩展名限制，不是图像解码或多文件存档恢复）；自动采集、缩略图、Ludusavi 预览和多文件版本见 A4/A5 下方。配额限制新增文件，保留天数仅预览过期对象数、**不自动删除**。校验发现损坏/孤立对象只报告，不自动重建或删除。备份必须用全新目录，仅复制一致数据库和已索引文件、校验通过后交付；源目录保留，确认后手动更换 --data-dir，不要同时运行同设备身份的两份数据。数据库 schema 1/2/3/4 自动备份并事务迁移 v5；日志有限轮替。完整本机档案副本仍非脱敏交换包；复制数据库中的同步目标会被禁用，避免重复设备自动发送。真实 Windows 长路径、ACL、物理磁盘满、可移动盘和断电验证仍待验收。

### A4 · 自动截图与录像

先由 identities 确认游戏 ID；只需配置一次授权源，Agent 后台 run 即自动采集。以下占位 UUID、账号目录 ID、路径请更换成自己的本地值；配置时先停止记录器。

```powershell
# Steam 原图：一次选定一个本地账号；先确认 Steam 游戏/快捷方式候选
cargo run --locked -- capture-steam-add --root "D:\Steam" --account 123456789
# 独立游戏截图目录（包括从 Game Bar 导出的该游戏截图）
cargo run --locked -- capture-add --kind screenshot --game-id GAME_UUID --root "D:\GameCaptures\MyGame"
# Steam 已导出 MP4 或其它录像工具的该游戏专用目录
cargo run --locked -- capture-add --kind recording --game-id GAME_UUID --root "D:\Clips\MyGame"
cargo run --locked -- capture-list
cargo run --locked -- capture-preview --source SOURCE_UUID
cargo run --locked -- capture-scan --source SOURCE_UUID
cargo run --locked -- run
```

- 默认每 15 秒由独立后台线程启动/增量补扫，文件大小和修改时间两次观测稳定才复制；手动 capture-scan 间隔约 2 秒。此方案用受限轮询代替原生目录通知，以免漏掉应用关闭时产生的文件；可用 run --capture-poll-ms 2000..60000 调整。非实时零延迟，没有持续屏幕录制、游戏注入或全盘扫描；停止时会等待当前校验复制完成，不会截断归档文件。
- Steam 按 760/remote/数值ID/screenshots 扫原图，不读缩略图或其他账号。screenshots.vdf 的 filename、gameid、creation 精确匹配才用其时间；否则标 file_modified，绝不把文件修改时间当确定拍摄时间或据此猜场次。已确认 Steam 商品/长快捷方式 ID 关联游戏，未知组在 capture-list 的 pending；确认身份后下一次扫描再归档。索引时间且已确认档案/唯一场次重叠才关联到场次，其他情况留空。
- 游戏截图和录像使用 A3 SHA-256 对象去重；同内容不同文件仍有独立媒体事件。图片解码使用 image 0.25，生成最大 480px JPEG，尺寸/内存限制；无法解码、过大或不支持时保留原件。缩略图在 SQLite，thumbnail-export --asset ASSET_UUID --destination NEW_JPEG 可单独导出；新文件不覆盖已有图片。录像只复制已导出的 MP4/MKV/WebM/MOV，**不解析 Steam 专用时间轴分段、不自动录屏、不生成视频缩略图**。
- Game Bar/Captures 或其他混合游戏目录不要整个绑定到单款游戏，使用独立子目录或 --file RELATIVE_FILE 明确选文件。自动识别共享目录内的游戏仍待验证。关联以用户确认范围为准，不以文件名猜测游戏；不同作品的重叠媒体源拒绝配置，除非明确文件集合互不相交。capture-disable/enable --source UUID 控制采集（需先 stop）。

### A5 · Ludusavi 与多文件存档版本

Agent 不捆绑 Ludusavi 二进制或 manifest。用户可从官方项目安装可信版本，先在其配置中选择游戏和存档根。Agent 调用固定的单游戏 preview/API 参数，禁自动 manifest 更新和云同步；不执行备份/恢复命令。

```powershell
cargo run --locked -- ludusavi-preview --exe "D:\Tools\ludusavi.exe" --root "D:\MyGameSaves" --title "Game Title"
cargo run --locked -- ludusavi-add --exe "D:\Tools\ludusavi.exe" --root "D:\MyGameSaves" --title "Game Title" --game-id GAME_UUID --installation-id INSTALL_UUID
# 或导入已有 ludusavi backup --preview --api 的 UTF-8 JSON
cargo run --locked -- ludusavi-preview --file "D:\Preview\ludusavi.json" --root "D:\MyGameSaves" --title "Game Title"
cargo run --locked -- ludusavi-add --file "D:\Preview\ludusavi.json" --root "D:\MyGameSaves" --title "Game Title" --game-id GAME_UUID
# 独立本地游戏也可直接指定游戏专用目录（常见文件扩展名）
cargo run --locked -- capture-add --kind save --root "D:\MyGameSaves" --game-id GAME_UUID --installation-id INSTALL_UUID
cargo run --locked -- capture-list
cargo run --locked -- capture-scan
cargo run --locked -- restore-preview --version VERSION_UUID
cargo run --locked -- restore-copy --version VERSION_UUID --destination "E:\RestoredGame"
cargo run --locked -- capture-retention --keep-days 90
```

- 用户选择的根目录必须明确而非整个磁盘、个人主目录或系统根；只采集文件白名单或 Ludusavi 明确列出的现存文件，跳过凭据、临时文件、重定向路径等。单源限 2048 存档文件/2 GiB；媒体扫描限 10000 条。Ludusavi ignored、failed、Removed、越界文件均排除，注册表条目只报告数量，不读取内容。多根目录可各设来源。新增规则或精确文件集合变更时重新预览并 ludusavi-add；同一根、同一身份的显式存档文件集合更新而保留旧版本。Ludusavi 文件名与内容解析未在真实 Windows 安装验收，实际 CLI 版本需支持上述参数。
- 进程检测和已进行的场次表明游戏未运行后，至少两次稳定观测再备份；游戏运行、配置的安装不再匹配、权限失败或文件变动时推迟/报错、保留旧版本。每次成功的版本保存完整相对文件集合，内容对象按 SHA-256 增量复用，未变化不新增版本。已尝试单文件可保存在 A3 索引，但只有 capture_versions 完整事务提交才是可恢复版本；失败不会冒充成功快照。
- 完整性检查对源与复制后摘要、版本数量/字节/身份关联进行核验，恢复先预览再复制至全新文件夹。**不会覆盖现有游戏存档，不执行原位恢复、注册表恢复或自动删除**。恢复后可由用户核对并另行手动应用。配额适用于底层原件对象（缩略图/数据库额外占用）；版本保留预览自动保护每个来源最新版本，实际删除尚不启用。同一物理存档根不能配置给不同账号，需选独立档案目录，避免把原账号文件误归新账号。
- SQLite v4 新增来源、媒体事件、待分类、缩略图与完整存档版本表；schema v1/v2/v3 先保全备份再升级，archive-backup 同时携带 v4 数据及对象；绝对/相对源路径仅保留本地副本，标准查询输出脱敏。

### A6 · 手机可导入的交换 ZIP / JSON（PC 端格式已实现）

```powershell
# 默认只导出已结束场次及相关游戏/身份索引（没有原始文件）
cargo run --locked -- package-preview
cargo run --locked -- package-export --destination "D:\Exports\PlayLog.zip"
# 按游戏、时间和类别选择；--from/--to 为 UTC Unix 秒，起点包含、终点不包含
cargo run --locked -- package-export --destination "D:\Exports\Selected.zip" --games GAME_UUID --include sessions,media,saves,history --files thumbnails
# 只有明确愿意带上原图、录像及存档内容时才选择 all
cargo run --locked -- package-export --destination "D:\Exports\Full.zip" --include sessions,media,saves,history --files all
# 用同一设备、同一范围上次 through_cursor 继续（42 仅示例）
cargo run --locked -- package-export --destination "D:\Exports\Delta.zip" --since 42 --include sessions,media,saves,history --files all
cargo run --locked -- package-verify --file "D:\Exports\Full.zip"
cargo run --locked -- package-ack --file "D:\Exports\Full.zip"
cargo run --locked -- package-receipts
cargo run --locked -- legacy-events-preview
```

- 版本化 manifest + records；游戏 UUID、安装/账号档案 UUID、实际观测毫秒场次、媒体事件、完整存档版本、Steam 累计/最后游玩/快捷方式/构建及离线商店资料分开；原文件对象按游戏 ID + SHA-256 路径隔离。同一范围同一快照具有稳定 package_id；仅导出已关闭的场次。日期筛选依数据类型使用观测时间、开始时间或可验证时间。
- `--include` 可选 sessions,media,saves,history；`--files none|thumbnails|media|saves|all`，默认 none，所选原件类别必须与 include 对应。不会自动加入本机 SQLite、EXE 绝对路径、真实账号目录、凭据或原存档路径。存档文件 ID 为该版本内不透明编号，因此手机包**不是可直接还原至游戏路径的本地备份**。即便脱敏元数据、图像和存档内容仍可能含私人信息；导出前应核查范围。
- ZIP 不覆盖已有文件；先写临时再完整校验和发布。限制 2 GiB 压缩/解压总量、单项 1 GiB、两个 JSON 各 32 MiB、20,000 条目和 100,000 记录；拒绝重复、穿越、链接、未知版本及 SHA-256 不符。摘要提供完整性校验，不是加密或身份签名。ACK 仅记录本机校验回执，不意味着手机已接收、已导入或允许删除源档案。
- [交换协议](../CONTRACT.md)、[JSON Schema](../schemas/)、[无真实数据的合成夹具和生成脚本](../examples/) 已交付。旧 journal 兼容预览只转换时长与连续整数秒确实吻合的已结束场次；其他准确场次仍保留在新协议。A8 已加 iOS 原生导入源码、实际合成跨端协议测试；真机未验，不把此 ZIP 当旧版手机备份。

### A7 · Windows 托盘、自启动和文件夹同步

```powershell
cargo run --locked -- tray
cargo run --locked -- autostart-status
cargo run --locked -- autostart-enable
cargo run --locked -- autostart-disable
```

托盘使用原生 Win32 图标和中文菜单，显示当前游戏、场次及同步状态，允许启动/暂停记录器、添加 EXE（确认后登记）、重新发现候选、打开数据目录、立即同步、切换登录自启动和退出。不需从 Agent 启动游戏。登录自启动只写当前用户 HKCU Run、默认关闭；暂停/退出也会停止后台自动同步，安全等待在途工作。详细采集与同步范围、候选身份仍用 CLI，未加入大型设置窗口。原生 Windows 托盘、登录重启及注册表实机待验证。

**同步文件夹方式（优先推荐）**：先由坚果云、OneDrive、iCloud Drive 等桌面客户端同步一个独立文件夹。确保该文件夹存在，且不和 Agent 数据根、授权采集源重叠。

```powershell
cargo run --locked -- sync-config --kind folder --destination "D:\Cloud\PlayLog" --interval-sec 300 --include sessions,media --files thumbnails
cargo run --locked -- sync-list
# 使用返回的实际 TARGET_UUID。配置创建时默认禁用；启用后由 run/tray 后台检测
cargo run --locked -- sync-enable --target TARGET_UUID
cargo run --locked -- sync-now --target TARGET_UUID
cargo run --locked -- sync-disable --target TARGET_UUID
# 单独校验同步客户端已下载到本地的完成标记（须有同目录 ZIP）
cargo run --locked -- sync-verify-ready --file "D:\Cloud\PlayLog\DEVICE_UUID\PACKAGE_UUID.ready.json"
```

首次全量、之后增量（每个目标独立固定范围和游标，改变范围请重新配置目标）。ZIP 经校验后放入设备 UUID 子目录，再发布 .ready.json；只有两者匹配才推进游标。另一端不能仅凭 ZIP 文件出现就读取，必须一起下载并验证；已存在同名冲突不覆盖，不删除云端文件，不直接同步正在写的 SQLite。后台约每 5 秒检查是否到期，间隔 60–86400 秒，失败退避，数据未变时不生成新包。完成标记只证明本机发布成功，**不证明云盘客户端已上传或手机已同步**。云盘客户端、手机在线下载实测待 A8。

**可选 WebDAV**：需要用户已有支持 HTTPS、条件 PUT 的服务及预先创建好的目录。

```powershell
cargo run --locked -- sync-config --kind webdav --destination "https://dav.example.com/dav/PlayLog/" --include sessions,media --files thumbnails
cargo run --locked -- webdav-credential --target TARGET_UUID --username ACCOUNT
# 根据安全终端提示输入密码，不放在命令行，不导出至 ZIP
cargo run --locked -- sync-enable --target TARGET_UUID
cargo run --locked -- sync-now --target TARGET_UUID
cargo run --locked -- webdav-forget --target TARGET_UUID
```

Windows Credential Manager 存储按目标隔离的凭据；HTTPS 验证系统证书、TLS 1.2+、不重定向，先 GET 检查、条件 PUT 新建（不覆盖），再 GET 校验 ZIP 和完成标记。WebDAV 使用平铺的 DEVICE_UUID-PACKAGE_UUID.zip 与对应 .ready.json；不自动创建/删除远端目录，不记录密码或将密码写入 DB/交换包。忘记凭据会禁用目标。实测为模拟服务语义和 Windows 类型检查，尚未连接真实 WebDAV 服务器或运行原生凭据界面；非 Windows 不提供真实凭据存储。大文件远端回读消耗流量，超时会保留游标以重试。

### A8 · iOS 对接与纯 JSON

用户授权在独立分支直接对接 iOS；保留 Android/Web/原有备份与服务端。手机路径：**我的 → 同步与备份 → PC 游戏档案**。选择 ZIP 或纯 JSON 文件、或选择已同步文件夹并检查 ready；逐包预览确认。iOS 以设备/作品分类展示毫秒观测、原图/缩略图、录像、完整存档版本、平台历史；可校验分享已接收的原件。无需用 PlayLog 启动游戏。支持仅将可无损映射且无重叠的完整整秒场次主动复制到原本机记录，其他保存在独立 PC 档案，不伪造场次或创建平台账号。

纯 JSON（不包含原件）可直接使用 `package-preview --files none` 生成；为了避免 PowerShell 重定向编码/覆盖问题，提供可选 Python 开发助手（需已有 Agent EXE 和明确现有 data dir；运行时核心仍是独立 Rust）。

```powershell
python examples/export_mobile_json.py "D:\PlayLog\playlog-agent.exe" "D:\Exports\PlayLog.json" --data-dir "D:\PlayLogAgentData" --include sessions,media,saves,history
```

iOS 真实导入/Apple Compression/JavaScriptCore/文件提供器验证仍需 Xcode 与实机；已实际运行上轮 A7 Linux 生产者生成全量/增量 ZIP/ready、图片缩略图、存档、纯 JSON，并执行 iOS 采用的同一协议 JS 核心。Android、直接链接/WebDAV 手机登录、背景自动接收未实现。PC vault 暂不包含在旧 MobileTransfer 备份，请保留 PC 原始交换文件。

### 测试状态

| 检查 | 结果 |
|---|---|
| Linux x64 `cargo test --locked --all-targets` | 57 通过，0 失败，1 个仅供子进程调用的夹具默认忽略（A6/A7 新增 15 个交换包、同步、托盘辅助逻辑及协议夹具测试） |
| Linux x64 `cargo clippy --locked --all-targets -- -D warnings` | 通过 |
| `cargo fmt --check` | 通过 |
| `cargo check --locked --target x86_64-pc-windows-gnu --no-default-features --all-targets` | 通过（不链接 SQLite，不生成 Windows EXE） |
| Windows 原生带内置 SQLite 的编译、实机、资源占用 | 待验收 |
| A8 Node 协议回归 | 9 项通过；含实际 Rust 样例及纯 JSON |
| A8 实际 Agent Linux 生产者 → iOS 同源 JS 验证逻辑 | 全量/增量/ready、缩略图、存档、JSON、去重与缺口验证通过 |
| 现有根产品回归 | 135 Python 测试、31 Node 脚本通过 |
| iOS XCTest / 原生编译 / 真机 | 新增 4 测试源码，未运行（本环境无 Swift/Xcode） |

`tests/process_smoke.rs` 使用中文文件名的合成进程、独立工作目录和真实子进程，覆盖启动、两个实例、单实例记录器、结束与预览；可在 Windows 上原生重跑。没有真实账号、游戏或私人数据参与测试。

## 现有代码与后续策略

主仓库已有 `tracker.py`、`tracker_store.py`、`desktop.pyw`、`journal_schema.py`、`steam.py`、`tests/integration/recorder_smoke.py` 及相关测试。它们是现有产品兼容基线，不是新 Agent 的独立实现；先复用经过验证的思路及契约；新 Agent 已采用 Rust + Win32 + SQLite 的独立原型，仍需原生 Windows 测试确认最终交付。不要搬迁、覆盖或删除这些文件。本工程开发只动 `agent/`；共享接口和手机导入器需要单独协调。

运行时数据应放在用户选定的目录或 Windows 本机应用数据目录，不放 Git 工作区。不提交真实游戏列表、截图、存档、设备名字、账号凭据或真实数据库。
