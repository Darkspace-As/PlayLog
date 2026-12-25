# PlayLog · Windows x64 单文件版

## 0.7.1 升级检查

把单个 PlayLog.exe 放在固定的本地目录。先在托盘完全退出，等备份结束，另存旧 EXE 和整个 %LOCALAPPDATA%\PlayLogAgent。单独保留外接盘、外部备份和交换目录。运行新版，无需重设来源或开启快捷设置。若移动了 EXE，请检查设置里的随 Windows 启动。检测到旧路径会提示，在希望保留的那份程序中关闭再开启即可。关闭窗口仍按原偏好处理，暂停计时后仍可完成已授权的存档收尾。

若存档页报告原备份不可用，显示的是最后已知记录。先接回磁盘、检查权限和完整的备份目录，再重新扫描。不要重建空目录或编辑 mapping.yaml。空间不足时在目标盘释放其他文件后重试。恢复默认使用新目录，验证内容后再决定是否写回。回退需要完全退出，先保存新版全量副本，换回升级前副本和旧 EXE。新版产生的记录仍在新版副本中。交换包无法替代本机整份备份。

## 0.7 首次使用

**沿用当前配置**　完全退出托盘程序，先复制整个 %LOCALAPPDATA%\PlayLogAgent。直接打开新版 PlayLog.exe。无需安装 Rust 或 Ludusavi。原有使用方式和高级设置保留。回退前先单独保留新版数据，再使用升级前的整套副本和旧 EXE。不要用旧版覆盖新版目录。

**可选助手**　设置 → 帮助与关于 → 快捷设置 · 自动收集。进入和取消都不改变设置。选推荐组合、扩大历史或逐项选择，核对原值、目标值和读取范围后应用。已暂停时建议组合保持计时暂停。联网、名称搜索、热键、自启动和同步按原设置运行。收集已有录像不会启动录屏。助手与读取范围共用同一配置，部分来源切换需要先暂停。应用结果见帮助顶部，扫描异常见采集，存档任务见存档。关闭助手不停止任务。暂停助手新增项或恢复启用前设置只撤回仍由助手管理的改变。保留已有历史和之后手动调整的开关。

**按应用查看**　截图 → 按应用。用名称、日期、收藏和类型筛选，选最近新增、截图最多或名称。打开作品再看大图，Esc 逐级返回。未关联场次的照片可以保留。没有确定归属的文件到素材收件箱处理。

**备份**　存档 → 一键整理并备份。自动化开启时首次安排现有存档，之后每六小时及观察到关联程序结束后复核。先看未处理原因，再到「处理待确认项」核对身份和来源组。旧来源重叠、停用、写入中或空间不足时先排查，确认后重试。版本与恢复默认复制到新目录，先验证副本。

**查看与传送成就**　游戏库 → 资料与进度 → 资料设置，开启本机读取。立即检查会重新读取本机缓存，也可单独更新商店。游戏档案 → 成就，按账号筛选、搜索、排序。局部缓存可在 Steam 打开成就页后重读，或按需授权已配对服务。来源不可用时保留上次有效数据。导出到手机 → 含成就 v2，先存全量 ZIP 或 JSON。在支持 v2 的 PlayLog 的 PC 档案中选文件，预览后确认，打开作品的「来自 PC · Steam 成就」。后续使用已接收的 v2 游标。旧版手机及自动目录同步继续用原有 v1，不含成就。

## 0.7 单文件桌面

1. 先完全退出旧托盘程序，完整复制 %LOCALAPPDATA%\PlayLogAgent 到独立位置。保留旧 EXE 和副本。启动 PlayLog.exe，设置查看 0.7.1 及实际提交。系统仍需 .NET Framework 4.8 和 winsqlite3.dll。首次使用内置引擎时会在运行缓存中释放并校验。
2. 「采集」在设置上方。首页「采集状态」进入同页。位置与提示、设置读取范围关闭后回原分区。任务详情显示已提交的最后时间及需排查的来源。「日志与诊断」可另存脱敏汇总，原始日志只适合本机查看。
3. 「发现游戏」核对安装目录与程序。游戏库点分类选择安装、历史、离线或仅存档，可与仅收藏和平台组合。日期支持日历、2016.1.3 和 2016-01-03，结束日期含当日本地时间。「截图」可切换录像和待整理，日期与收藏同时生效。预览按 Esc 逐层返回。素材详情可更改作品内的场次关联、备注、收藏或另存原件。
4. 「存档 → 扫描存档」在授权后启动 Ludusavi 整库预览。首次建议先查看「规则与设置 → 源与排除」。使用自身配置，默认关闭规则联网和云同步。导入配置请选自己的可信 config.yaml，原文件不被替换。自动目录、排除项、附加清单或目标历史不同都可能导致结果差异。对照时先核对这些条件。
5. 「待关联」双击核对规范标题、共享文件及注册表范围，再选择关联作品。Ctrl 或 Shift 多选后「立即备份」。原采集器已有来源会阻止同一路径重复备份，核对后可在「旧版来源」停用，已有版本仍用「旧版存档」恢复。选择游戏档案的存档标签可单独检查。开启「退出游戏后备份」需要已绑定且已启用的本体以及新结束的观察场次，常驻平台进程不算。
6. 「版本与恢复」选游戏、版本、预览差异。首选恢复到新目录。注册表副本为 registry.reg.txt。原位置恢复限本机受管、已关联、检查通过且已退出的本体。阅读逐项差异，确认后会先复制覆盖前的文件，before.json 记录注册表原值和原来不存在的成员。故障时停止游戏，保留副本，对照逐项还原。禁止直接导入来历不明的注册表。外部备份仅支持只读预览和新目录。
7. 高级云功能需单独安装 rclone 并自行配置远端。必须先预览同方向再授权。上传目标 PlayLog-Agent 可能轮换或覆盖远端内容，下载进入独立目录。不会上传活动数据库。未验证真实远端。一般用户无需配置云端。
8. 受管配置、备份和上一轮事务位于数据目录的 Ludusavi 子目录。备份占用会超过原始文件大小。迁移时完全退出，单独保留整个目录及独立旧版备份，不要仅复制 DB、交换包或差异文件。V1 手机包继续传原采集器索引，不包含新增引擎的文件、注册表或配置。出现错误先保留目录，检查日志、原盘、权限、空间和游戏是否已退出。

## 原采集器的整库存档检查

1. 升级时先从托盘完全退出旧版，复制整个 %LOCALAPPDATA%\PlayLogAgent。切勿用新目录覆盖唯一备份。系统要求为 Windows x64、.NET Framework 4.8、WPF 和系统 winsqlite3.dll。实测 Windows 11 26100。使用单文件 PlayLog.exe，运行组件释放到 %LOCALAPPDATA%\PlayLogRuntime。
2. 在「游戏库 → 整库存档检查」选择「检查整库」。未授权扩展扫描时本次仅预览。要自动保护，可直接选「启用整库保护」。将在原授权上新增专属位置检查、残留建档及自动归档。Steam 用户目录仍需要在「设置 → 扫描与存档 → 设置读取范围」启用本机历史。旧授权保留，首次复制前预留空间。未启用定期扫描时可手动重查。
3. 在「整库存档检查」搜索作品名、商品编号或状态，双击进入档案的「存档」。展开已检查位置可看到规则及检查原因。位置与文件数是候选值，包括尚待确认的项目。版本数仅包括已完整提交的快照。若发现其他作品有同路径、或不同商品有同名同大小的混杂文件，先核对内容。可确认属于本作、选择其他作品或只选明确文件。已有来源请先核对归属并按需停用，不会重写过去的备份。计时规则在「来源与诊断 → 程序与归属」修正。
4. 本地规则 2026.12-r2 和固定 ed36f195 索引会检查适用的 Steam、GOG 编号、重定向文档、Saved Games、Roaming、Local、LocalLow、ProgramData、实际安装目录、Unity app.info 和 UE 项目路径。扩展检查覆盖已建档作品。没有作品时仍靠历史、截图或下列残留建档规则。Steam 760 是截图入口，其他商品的 remote 文件夹按本机账号分别检查。缺文件与未支持的变量、注册表或自定义格式分开处理。仅本机路径，网络位置、重解析、受保护内容和离线卷不会绕过权限。规则随版本更新回退。
5. 正常从游戏客户端、桌面快捷方式或本体启动。计时只看已确认的可读程序。应用包身份不能直接计时。首页、游戏库和详情按采样证据显示本次时长。本机、平台、个人补录互相独立。前台另计。关闭主窗口可留托盘。暂停会结束计时，自动同步也暂停，已授权存档仍定期检查。退出游戏后请等待写入稳定。完全退出可再检查、停止或取消。若仍有失败请查看归档来源。无已知程序的历史游戏只检查文件稳定性。
6. 专属文件组含部分无扩展名、.history、.menu_state、.sokoban_status、.es3、.save 及支持的关联资源。已知日志与 Steam 标记排除。新增整组来源遇到未知或空成员、锁定、内容变化、12 层深度以上、超过 10000 个目录项、2048 个文件或 2 GiB 时不发布部分新版本。旧版按后缀和手选文件的范围保持原有规则。不能解析剧情仍然可以备份。退出游戏并暂停，使用「版本与恢复」校验后恢复到独立空目录。
7. 「平台」在右侧显示当前用户的安装和包入口。Microsoft Store 与 Xbox 不代表云端授权。首页标志为装饰，未连接 PSN。「设置 → 外观与主题」可改模式、配色、密度、材质、动效和横幅。自选图片复制到本机 desktop-covers 目录，独立的横幅设置不会修改作品封面和导出页。使用说明、日志和诊断在「帮助与关于」，全局目录与迁移在「数据与备份」。

## 从旧版升级

1. Windows 11 x64 上先从旧版托盘「完全退出」，确认记录器退出，再把整个 %LOCALAPPDATA%\PlayLogAgent 复制到另一位置。不要只拷贝 agent.db。放好未签名的新 PlayLog.exe 后双击。沿用 SQLite v5，无需重新注册。保留原始备份，回退时完全退出新版后将当前数据目录改名，再还原备份和旧 EXE。新归档不在旧副本里。
2. 打开概览或发现右上角「设置读取范围 / 采集状态」，检查结果与位置，再选「设置读取范围 → 应用并扫描」。旧开关保留，收件箱、额外存档规则与 Store 枚举需主动勾选。网络、进度、自启动、计时各自控制。启用 Steam 历史可自动建立无安装作品，同时允许归档后会按编号复制旧截图，首次可能用较多空间。脱敏诊断只导出构建、开关和数量。
3. 发现页能按程序、编号或标题搜索。在「待确认」点选可靠项可以批量登记当前筛选中的可靠候选。程序不确定时逐项确认。照常启动游戏、退出并等候归档。计时暂停时仍能查阅档案、扫描平台和补全资料，截图和录像复制需记录器运行。存档独立收尾。完全退出用托盘或设置。进程观察不证明玩家一直在操作。
4. 游戏库顶部「全部作品」依次切换已安装、仅历史或离线。已安装筛选依据已登记 EXE 的可访问性。没有安装的痕迹不代表拥有或已玩。Steam 先查本机清单与缓存，缺名称暂显商品编号。允许联网后优先补全安装项和有素材的作品，每分钟最多尝试 8 款，可点单款详情刷新。手动标题优先。不同 Steam 商品、账号的成就缓存分别显示，明细每页 20 条。可在编辑作品选择历史快照来源、单独补录分钟。没有默认合计。
5. 「截图 → 素材收件箱」按修改日期显示 Game Bar、Steam 和自行选定目录本层的图片及成片，Steam 需授权历史。每页 12 项。每个目录每批处理 512 个，记录游标，支持下一轮继续，关闭自动扫描时手动继续。未匹配文件可先看缓存缩略图再确认归档。查看原位置、放大、前后切换和系统打开均在预览内。编码支持依赖 Windows 解码器。归档图库按 Steam 索引或文件修改日期筛选，缺失时用归档日期，已关联素材可收藏、写备注。视频预览会使用校验副本，超过 128 MiB 的已归档录像不预取列表帧。缓存预览可离线查看，不能替代原件。
6. 收件箱索引和按需生成的缩略图在 desktop-inbox，含本机文件名，只用于预览，不加入手机包或桌面迁移。可在「位置与提示」移除自选目录，已确认的归档来源需另外停用。完全退出后如需清除预览缓存，可将 desktop-inbox 单独移出数据目录，下一次扫描将重建在线文件的索引。
7. 「平台」显示当前用户的应用包。选择「全部应用入口」可手动确认没有游戏配置的游戏。使用包族名和入口 ID，仅绑定身份。包有可访问的本体时可在「来源与诊断 → 追加安装」选择。不要更改 WindowsApps 权限。若有标准本地 WGS，可在该游戏档案明确添加，先退出游戏。仅识别含 containers.index、32 位十六进制目录和容器描述、数据文件的受支持文件组。遇到未知成员、文件占用或缺失不发布该组新版本。没有 EXE 时只能检查文件稳定性，不能验证游戏是否已退出。无法解码、验证云端完整性或原位恢复。
8. 错误排查先打开采集状态、归档来源、作品数据来源。未启用时检查权限范围，文件离线时重新连接磁盘，源占用时退出游戏等候，规则不匹配时指定游戏专属目录或单个存档文件。遇到数据库或对象校验错误时停止写入、另存完整目录，使用已验证的备份恢复到空目录。不要覆盖现用存档或唯一备份。

### 延续的五款残留建档规则

这是 PlayLog 自编的本地规则，随单文件更新。没有打包第三方清单或自动下载可执行程序。授权残留扫描后检查用户文档 My Games 下 Skyrim Special Edition、Fallout4，漫游目录 EldenRing 的数字档案、StardewValley 的同名档位，以及本地应用目录 Baldur's Gate 3 的 Story 槽位。Steam 安装识别仍检查专属 Saves、Saved/SaveGames 等目录。命中存档可单独生成本地作品，不授予 Steam 账号身份。专属规则的本地映射和最近来源状态保留在 v5 meta，交换仍使用 v1。

专属目录匹配 .sav、.sl2、.ess、.fos、.lsv、.celeste 等文件和 save、slot、autosave、quicksave 加数字等无后缀槽名。星露谷使用档位同名主档与 SaveGameInfo 文件组。未识别文件请用「指定存档文件」逐一选择，同目录的明确选择会追加，并受敏感文件和路径校验限制。每份版本先检查稳定、复制和完整集复核，再提交。退出游戏后暂停记录，在「存档与恢复」预览差异并恢复到新目录。验证后由用户决定是否使用副本。存档已归档和内容可解析分开显示。

## 自动补全游戏资料

1. 登记游戏后打开「资料与进度 → 资料设置」。首次联网需要主动选择。可点「全部开启并更新」，也可以只选 Steam 商品编号查询、额外的名称搜索或本机进度读取。已有设置沿用，新权限默认关闭。无需注册账号或输入密钥。
2. Steam 游戏按 AppID 向 Steam 商店请求简中信息，下载匹配的 Steam 图片。商店名称没有汉字时会按同一编号查询 Wikidata 的简中或中文标签。只有唯一条目才用作补充。内容缺失时显示能核实的部分，发行日期按商店地区和语言原文展示。联网时外部服务会看到网络地址及查询内容。
3. 「也按游戏名搜索」会把其他已登记游戏的名称发给 Steam，可能包括自定标题。本地游戏未匹配时还会尝试程序的产品名。候选唯一同名时自动展示，仍可能遇到同名版本。点封面 →「成就与进度 → 重新匹配」，可点选候选、搜名字、指定 Steam AppID 或关闭此作品的匹配。匹配只用于展示，不能证明所有权或账号解锁。不会把 EXE 路径、存档、截图、备注或账号发送给商店。
4. 点封面可看开发商、发行商、简介、类型、发行日期。资料页每次处理最多八款，约每分钟检查待更新项，正常结果缓存七天。网络错误会保留上次结果，半小时后再试。关掉联网后仍可查看已有缓存。可在单款详情主动刷新。手选封面优先，编辑作品可以关闭优先显示自动中文名。本机名称单独保留。
5. **个人成就**来自各 Steam 账号的本地 librarycache。按已登记的 Steam AppID 读取 achievement_progress.json 和单游戏 JSON，展示可核实的解锁数、总数、部分名称、时间与目标计数。账号分开显示，不累计到游戏时长。未读取和确实解锁 0 项分开。若没有缓存，请先在 Steam 打开该游戏的成就页，再在 PlayLog 刷新。商店总数只作参考，缓存可能缺失、截断或滞后。首次看到的成就不算本次新增。
6. **存档进度**按约两分钟轮询并在刷新时复查。支持《星露谷物语》Steam 413150 的 %APPDATA%\StardewValley\Saves 下标准 XML 主档，可读年、季节和日期。支持《蔚蓝》Steam 504230 本体旁 Saves 目录下的数字档位 .celeste，可读草莓和死亡计数。其他版本可以通过游戏档案授权对应的专用存档目录，目录需遵循相同格式。只读，不改原档。加密、压缩、大于 32 MiB 或其他未适配存档不会给出猜测结果。成就比例不能推算剧情完成度。
7. 商店缓存和下载封面在本机 desktop-insights 目录，随桌面备份复制。关闭联网后可完全退出、备份并移走这个目录来清空商店缓存。个人选择和手动资料保留在桌面设置与个人档案中。成就和存档读数只在运行时展示，源文件由平台或原有备份功能保管。本次新增资料与进度不写入 iPhone 交换包，不改动 MobileTransfer。

## 第一次打开 PlayLog.exe

仅需这一个未签名 EXE。在 Windows 11 x64 上用普通用户运行，使用系统 .NET Framework 4.8、WPF 和 winsqlite3.dll。无需另装 Rust、Python、数据库或游戏平台插件。先核对可信来源与 SHA-256。设备策略拦截时请联系管理员，勿关闭系统保护。单文件指分发形式，首次运行将内置采集器、说明和许可写入 %LOCALAPPDATA%\PlayLogRuntime 的版本目录。打开时校验内置资源摘要。档案沿用 %LOCALAPPDATA%\PlayLogAgent，随身拷贝 EXE 不会带走这些数据。

1. 先退出旧版托盘。进入「发现游戏」等待扫描，点「位置与提示」查看找到的库和读取错误。默认在打开时及每 10 分钟检查平台安装位置。在「管理自动化」可关闭自动扫描。登记、账号目录、归档、截图热键和自启动均由用户控制。已有规则和同步设置沿用旧档案，新档案默认离线。
2. 点「启用自动记录」。检查自动登记、Steam 账号、媒体与存档、热键选项后按「应用并扫描」。确认规则的游戏直接加入库。普通程序、没有明确目标、多个 EXE、非商店快捷方式需要单独核对；可按「待确认 → 选择本体」。停用自动登记不会删除先前规则，游戏可在「游戏库 → 查看档案 → 来源与诊断」单独停用。暂停状态跨重启保留。
3. 没扫到时，点「添加目录」粘贴路径、本地 file:/// 链接，或选平台库、游戏总目录。Steam 可选客户端根目录、steamapps、SteamLibrary。Epic 优先选 ProgramData 下 Epic\EpicGamesLauncher\Data\Manifests，也能选游戏目录。Xbox 优先选 XboxGames，Amazon 可选本地 Amazon Games 或游戏库。不会绕过 WindowsApps 保护，也不跟随重定向或扫描整个磁盘。平台清单搜索深度最多 6 层，寻找本体最多 7 层，单次总预算 15 万项。若提示不完整，请补选更具体的目录。最后才需要「单独 EXE」。
4. 照常从客户端、快捷方式或游戏文件启动。约每 2.5 秒采样。游戏退出后等 3–5 秒看「游玩记录」。多开不重复计时，短会话可能漏记。观测时长、前台证据、平台历史分开。没有证据的历史和成就不会补写。「游戏库 → 查看档案」会显示可读到的名称、来源、编号、版本及 EXE 自报公司。Steam Build 是构建号，缓存中可用的中文名、开发商、发行商会一并显示。Steam 本地历史需授权，其他平台没有通用历史接口。
5. 开启自动归档后，已有专属截图、成品录像、常见存档目录会接入。Game Bar 混合目录的素材经收件箱确认后归档。例子是 Steam 2358720《黑神话：悟空》，优先检查 b1\Binaries\Win64\b1-Win64-Shipping.exe 和 b1\Saved\SaveGames。路径随版本而异。新目录及共享捕获文件可点「重新扫描」提前发现。采集器约每 15 秒复查已授权来源，文件稳定后复制，游戏退出后再备份存档。暂停计时仍可收尾已授权存档。停用授权来源请暂停后打开「截图 → 归档来源」。
6. Steam F12 原图需要同时允许 Steam 本地资料和自动归档。可选 Alt + F10 只在已登记游戏前台且已开始计时时截取可见客户区，PNG 存在「图片\PlayLog\Highlights\游戏编号」，新截图随对应活动场次单独归档。旧目录不会搬迁，归档失败时可从原位置补选。受保护或独占全屏可能黑屏，请移开遮挡窗口。Win + Alt + R 录制并结束 Game Bar 录像。PlayLog 归档现有成片，不录屏、不采集音频。无法唯一匹配时在「游戏库 → 查看档案」添加专属目录或选择单个文件。存档版本只能恢复到新目录，不能覆盖原件。
7. 「导出到手机」默认带场次、已读取的历史、截图和存档等索引。需要原件时另选「附带媒体与存档原件」，ZIP 上限 2 GiB，未加密。手机包不代替 PC 本地完整备份。版本备注、路径与本地自动化设置不会加入 MobileTransfer。
8. 运行中关闭窗口会收至托盘。双击托盘恢复，右键或「设置」点「完全退出」。移动 EXE 前关闭自启动，退出后先备份整个 PlayLogAgent。升级后重新打开并按需开启自启动。故障检查 logs\events.log 和「设置 → 检查本地档案」。缓存校验异常时退出后可重命名 PlayLogRuntime，让程序重新生成。卸载时先关闭自启动和已配置的同步，完全退出后只删除 EXE 及运行缓存，保留档案和原始媒体。

## 整理作品和回顾

- 「游戏库」输入名称、原名、别名或商品编号后回车。支持最近玩、名称、观察时长排序和收藏筛选。打开「查看档案 → 编辑作品」，可改名、选本机图片和添加资料。缺图会沿用像素画。个人封面优先，其次为已下载的商店封面和部分 Steam 本机缓存。
- 同一作品多份安装可以从发现页关联，或用「来源与诊断 → 追加安装」。目录移动后暂停，用「重新定位」选新本体。认错作品时用「纠正归属」。更改只影响今后的记录，旧场次、平台身份与原始安装保留。检查旧来源是否仍需保护，再恢复记录。
- 「游玩记录 → 本次回顾」看首末观察时间、运行和前台时间、结束原因及可核实的缓存版本。按开始日期、设备或作品来源筛选，逐页查看。可写备注或把测试场次排除出本机七日趋势。图表按开始日归集，不推断跨夜分段。全库累计和原始导出仍保留该场。
- 在「截图」按归档日期浏览。点截图看大图，录像会校验后生成本机播放副本，由系统播放器打开。没有可靠场次关联的已归档素材在「待整理」批量选中后指定场次。未归档的混合目录文件先从游戏档案里选已有文件。归档时间不等于拍摄时间。
- 「存档与恢复」可收藏版本、做备注。退出游戏，等文件稳定、备份完成再暂停。打开版本的「查看恢复预览」，核对文件、字节数和相对上一版的变化。「本版无」不复制。选择独立目录，确认复制后检查新文件夹。游戏当前存档不会自动替换。请保留原件，勿删除最后可用的版本。

## 发到 iPhone

可用手动 ZIP，也可打开「导出到手机 → 设置交换文件夹」。在同步客户端中准备两端都能访问的独立本地目录，路径不能指向档案、受保护目录或重定向位置。推荐索引与截图缩略图，原件只在明确选择后发送。文件未加密，请仅用私人位置。首次全量，记录器运行时按 60 秒间隔检查增量，失败会退避重试。在「状态与重试」可立即发布、查看上次检查和停用。不要复制正在运行的数据库。

手机需使用已包含接收功能的 PlayLog。在「我的 → 同步与备份 → PC 游戏档案」选择相同文件夹或 ZIP。再次打开页面会检查目录。按全量、后续增量的顺序预览并确认。缺少前序先补包，遇冲突保留两份并核查完成标记。只有手机端能确认已接收。自动发布不代表手机已经导入。

含本次接收端改动的 iOS 版本在本机游戏库还有电脑图标。作品概览对准确匹配的设备和商品单列 PC 场次，点开可查看素材和存档索引。仅同名不会合并，未匹配的游戏可从独立 PC 档案查看。复制兼容场次仍须在同步与备份里手动操作。手机换机分别保留本机记录、兼容回执和 PC 档案，恢复后检查每一项。单文件 EXE 不会更新手机 App。

## 备份、升级与迁移

1. 本版沿用原 v5 档案。旧版升级前关闭自启动并完全退出，复制整个 %LOCALAPPDATA%\PlayLogAgent 到安全位置，替换固定位置的 EXE 后启动。若启用自启动，检查指向新文件。
2. 新版可先暂停，待归档完成后用「设置 → 备份与迁移」。在交换和归档来源以外选择独立文件夹。副本含校验过的档案、媒体、存档、桌面设置、个人封面和笔记，不含游戏程序、外部来源目录、系统凭据与自启动项。名称会随作品导出，desktop-journal.json 里的个人整理只保存在本机及桌面备份中。CLI 的 archive-backup 单独使用时不含桌面附加资料。
3. 等待成功提示。标记未完成的目录不能用作迁移。两台电脑完全退出后，在目标机先保留原有完整目录，再将成功副本的内容放入空的 %LOCALAPPDATA%\PlayLogAgent。打开「设置 → 检查本地档案」。核对 EXE、捕获目录与自动化授权。副本里的交换目标停用，按需重新配置。同一档案设备身份只运行一份。
4. 备注异常时先完全退出并完整备份目录，保留损坏文件，在副本中检查 desktop-journal.json.previous。不要用空文件覆盖旧档案。播放副本位于 PlayLogRuntime\Playback，可在退出后清理。

## 进阶模式与原生托盘

下面的 playlog-agent.exe 是运行缓存对应版本目录内的命令行采集器。需要时在该目录打开 PowerShell，图形版日常使用不需要这些步骤。请勿同时启动两个托盘。以下首次使用流程仅针对旧式多文件包。

1. 将整个 ZIP 解压到固定的本地文件夹。核对 BUILD.txt 中的 EXE 摘要（PowerShell 可运行 `Get-FileHash .\playlog-agent.exe`）。未签名，只使用从可信来源取得的包。无需管理员、编译工具或单独数据库。
2. 双击 `playlog-agent.exe`，首屏可直接选游戏本体。以后从通知区域右键打开菜单，图标可能折叠在隐藏图标中。新档案默认离线，不启用自启动和云同步；每次打开托盘即启动记录器。暂停仅对本次运行有效。
3. 本地、非 Steam 和“假入库”游戏均可用「添加本地游戏 EXE」，显示来源 Local。平台标准目录可用「扫描平台并确认游戏」，检查来源、商品和完整路径。拒绝或取消不启用规则。账号目录和 Steam 快捷方式详情需另行明确授权。选实际游戏进程，避开平台客户端、常驻启动器和辅助工具。
4. 保持日常启动方式。左键查看当前游戏、已结束场次、观测秒数、异常和同步状态。默认约 2.5 秒采样一次。退出游戏后等 3–5 秒，确认场次已结束再导出。强杀后下次启动在最后一次已写入的观察点结束上次记录。短于采样间隔可能漏掉，只观察到一次的场次可为 0 毫秒。
5. 「管理游戏与追加 EXE」可停用规则或为同一次安装添加另一个本体。两个 EXE 有共同观察边界时连续计时。无重叠、PID 被复用或证据中断时拆开。同作品的多个安装同时出现时沿用仍连续的安装，无法判断则等待。仅观察同一 Windows 会话。锁屏下仍能确认的进程可继续计时，无法读取输入桌面时前台证据未知。休眠时间不计入运行。没有玩家活跃度、成就或通关推断。
6. 右键「导出 iPhone 档案 ZIP」，选数据目录外的新文件名。默认含全部已结束场次、媒体和存档索引、平台历史，不含原件。未加密，使用自己的文件传输渠道，切勿发送数据库或整个数据目录。

## iPhone 导入和换机

将原 ZIP 保存在 iPhone「文件」，使用带 PC 档案入口的 PlayLog（本分支继承 Games）。进入「我的 → 同步与备份 → PC 游戏档案 → 导入电脑 ZIP 或 JSON」。核对设备、场次和文件预览后点「确认导入」。查看游戏的来源及实际观测时长；跨包、跨格式重复导入按稳定来源去重。若出现缺包，按顺序补齐前包或导出相同范围的全量。摘要冲突时保留两端原文件，核实来源后重导，不改 ready 或数据库。

PC 索引独立于个人资料、账号、日记和 MobileTransfer。兼容整秒记录仅可主动复制到本机，需无重叠且时间无损，其他留在 PC 档案。复制后可在「兼容场次回执」导出 JSON。另从「档案备份与校验」导出到文件夹并校验。换机先恢复正常手机记录，再合并兼容回执，最后在空 PC 档案恢复备份；已有相同索引仅可补缺失对象。保留原 ZIP，勿删除现有索引去测试恢复。

## 退出、升级和故障

- 「暂停记录与自动同步」会结束当前观察，等待正在进行的工作。右键「退出 Agent」后等图标消失。重启记录器会新建场次。若提示已有实例，请先找托盘图标；同一目录只允许一个记录器。
- 数据在 `%LOCALAPPDATA%\PlayLogAgent`，含 `agent.db`、对象目录和 `logs\events.log`。日志仅记录 UTC 秒和事件类型。process_warning 表示没有可靠进程证据，capture_warning 表示来源或归档出错。遇到权限不足，核对本体、目录、可用空间，不要尝试绕过保护。离线失败保留上次游标，待目标可用后重试。
- 升级前先关闭登录自启动并完全退出，复制整个数据目录到新位置（含任何 WAL、SHM、backups、games），保留旧程序。也可用下面的 archive-backup 生成校验副本。只替换程序，必要时重新开启自启动。v1–v4 升级到 v5 前在 backups 留数据库快照。错误时停止使用原件，在副本上运行 archive-doctor；回滚用原版和升级前完整目录，勿混用单个数据库和新对象。备份中的同步目标禁用，不可同时跑相同设备身份的两个副本。
- 清理时先禁用登录自启动和同步，若配置了 WebDAV，先用 webdav-forget 清理凭据。完全退出后删除程序文件夹，个人数据与导出默认保留。确认另有可恢复备份后再决定是否删除数据目录。不要删除原始游戏文件。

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

## A1 · 可选命令行

便携版可在解压目录打开 PowerShell。下方示例均使用已编译的程序。运行 `run` 前请先退出托盘。开发者可从 agent/ 执行 `cargo test --locked --all-targets`。

```powershell
.\playlog-agent.exe register --title "我的游戏" --exe "D:\Games\MyGame\Game.exe"
.\playlog-agent.exe list
.\playlog-agent.exe run
```

保持 run 运行，从 Steam、桌面或其他地方直接启动登记过的 EXE。在另一终端：

```powershell
.\playlog-agent.exe status
.\playlog-agent.exe scan
.\playlog-agent.exe stop
.\playlog-agent.exe export-preview
```

- A1 默认每 2.5 秒观察一次；可用 `run --poll-ms 500` 至 `10000` 调整。登记精确绝对路径，不监测未知程序；同一游戏可用 `register --game-id UUID --exe PATH` 添加另一个有效的可执行文件。用 `disable UUID` / `enable UUID` 禁用或启用该游戏。
- 游戏的多个已登记进程重叠时只计一次。PID 与创建时间共同识别进程，时钟跳变、采样中断、不可访问与异常退出以最后确认点收尾。采样得到的是**观察到的运行时长**，前台窗口证据另记，不等于玩家活跃时长。短于轮询周期的运行可能被漏掉。未运行 Agent 的历史时长不可凭空复原。
- 同一数据目录仅允许一个记录器运行；默认本地目录为 `%LOCALAPPDATA%\PlayLogAgent`。可在命令前加 `--data-dir PATH` 隔离测试数据。SQLite 是本地权威索引，文件锁与 WAL 不要共享到同步盘。
- `export-preview` 将已完成会话输出到 stdout，排除 EXE 路径、PID、账号凭据；它是 A1 调试预览，**不是手机导入格式**。用户填写的名称/来源仍应自行审阅。
- A2-01 已增加 Steam 本地多库、账号历史、非 Steam 快捷方式、构建版本和截图目录分组预览。A2-02/03 已加入其他平台候选与精确 EXE 绑定、完整身份与旧数据导入；A3 已加入档案存储、备份校验。A4 已实现授权目录自动媒体归档、A5 已实现存档扫描与版本备份；A6 已实现校验交换包，A7 已实现托盘、可选自启动及同步。默认离线、不自动设置自启动；A8 iOS 导入源码及合成协议联调已完成，原生与真实双端待验。

### A2 · Steam 本地档案预览和导入

```powershell
# 仅发现本机安装清单，默认不读取任何账号目录
.\playlog-agent.exe steam-scan --root "D:\Steam"
# 用户明确选择读取全部本地 Steam 账号 + 截图目录（不打开图片，不复制）
.\playlog-agent.exe steam-scan --root "D:\Steam" --account all --media yes
# 确认预览后导入安装、历史、快捷方式到 Agent DB
.\playlog-agent.exe steam-import --root "D:\Steam" --account all
.\playlog-agent.exe steam-catalog
```

标准 Windows 安装路径唯一时可以省略 `--root`；自定义路径应明确指定。可用 `--account 数字目录ID` 只读选定本地账号；缺省不读取账号历史。输出不会显示完整路径、真实账号目录标识和快捷方式启动参数；持久化使用本地随机档案 UUID，对账号目录 ID 的映射只留 SQLite。首次打开已识别 A1 数据库先备份原库再事务升级到 schema v5，保留原设备、映射及会话。非 Steam 的 64 位 GameID 按字符串输出，未知值仍是 null。安装清单的 Build ID 不是公开营销版本号或所有权证明。截图分组只数已有图片和字节，未备份原图；没有可靠匹配的组标 unresolved。Steam 历史累计分钟不与 Agent 实测时长相加。目录或文件格式变化时会提示警告；曾导入的数据不会因本轮缺失而删除。这些数据仍在 `steam-catalog`，确认商品后可关联至作品 UUID；A6 的 history 类别导出脱敏快照，A8 iOS 接收端已接入独立 PC 档案。

### A2 · 跨平台识别、档案身份与旧记录

```powershell
# 只读预览，不创建 DB；手动给出自定义根目录
.\playlog-agent.exe discover --source auto
.\playlog-agent.exe discover --source local --root "D:\Games\MyGame" --title "我的游戏"
# 保存候选并检查随机 UUID，确认才开启精确 EXE 监听
.\playlog-agent.exe discover-save --source steam --root "D:\Steam"
.\playlog-agent.exe candidates
.\playlog-agent.exe confirm --candidate CANDIDATE_UUID
.\playlog-agent.exe identities
.\playlog-agent.exe profile-add --platform steam --label "我的档案"
.\playlog-agent.exe legacy-scan --file "D:\Old\tracker.db"
# 确认旧数据后才导入；重复不会增加历史记录
.\playlog-agent.exe legacy-import --file "D:\Old\tracker.db"
.\playlog-agent.exe legacy-catalog
.\playlog-agent.exe steam-details-import --file "D:\Metadata\appdetails.json"
.\playlog-agent.exe steam-details
```

来源支持 steam、epic、gog、heroic、local；auto 只使用已知标准根。平台商品、作品、安装、档案分离。精确 manifest EXE 优先，推断匹配优先最深目录，同级冲突等待确认；不会自动登记安装器/未知进程。可用 confirm --game-id UUID 关联已知作品，rename 保留作品 UUID。换账号时先 stop，再用 confirm --game-id UUID --profile-id UUID --switch-profile yes 明确切换，保留历史场次及原安装。账号不会自动推断。旧 tracker 仅白名单只读完成记录/库快照；平台累计及旧历史绝不充当实测场次。Steam 商店资料只允许显式导入离线 AppDetails JSON（非自动网络爬取，非拥有权或来源真实性证明）。

### A3 · 本地档案与备份

```powershell
# 示例 UUID 需替换为 identities 中实际值
.\playlog-agent.exe archive-add --game-id GAME_UUID --kind screenshot --file "D:\Screenshots\example.png"
.\playlog-agent.exe archive-add --game-id GAME_UUID --kind save --file "D:\Saves\slot1.sav"
.\playlog-agent.exe archive-list
.\playlog-agent.exe archive-policy --max-bytes 10737418240 --keep-days 90
.\playlog-agent.exe archive-doctor
.\playlog-agent.exe stop
.\playlog-agent.exe archive-backup --destination "E:\PlayLogAgent-Copy"
.\playlog-agent.exe --data-dir "E:\PlayLogAgent-Copy" archive-doctor
```

原件保持不动；SQLite 索引关联作品、安装、档案和可选场次；按游戏 UUID / SHA-256 存储内容、支持独立分类和同游戏内容去重。archive-add 是显式单文件归档（按扩展名限制，不是图像解码或多文件存档恢复）；自动采集、缩略图、Ludusavi 预览和多文件版本见 A4/A5 下方。配额限制新增文件，保留天数仅预览过期对象数、**不自动删除**。校验发现损坏/孤立对象只报告，不自动重建或删除。备份必须用全新目录，仅复制一致数据库和已索引文件、校验通过后交付；源目录保留，确认后手动更换 --data-dir，不要同时运行同设备身份的两份数据。数据库 schema 1/2/3/4 自动备份并事务迁移 v5；日志有限轮替。完整本机档案副本仍非脱敏交换包；复制数据库中的同步目标会被禁用，避免重复设备自动发送。真实 Windows 长路径、ACL、物理磁盘满、可移动盘和断电验证仍待验收。

### A4 · 自动截图与录像

先由 identities 确认游戏 ID；只需配置一次授权源，Agent 后台 run 即自动采集。以下占位 UUID、账号目录 ID、路径请更换成自己的本地值；配置时先停止记录器。

```powershell
# Steam 原图：一次选定一个本地账号；先确认 Steam 游戏/快捷方式候选
.\playlog-agent.exe capture-steam-add --root "D:\Steam" --account 123456789
# 独立游戏截图目录（包括从 Game Bar 导出的该游戏截图）
.\playlog-agent.exe capture-add --kind screenshot --game-id GAME_UUID --root "D:\GameCaptures\MyGame"
# Steam 已导出 MP4 或其它录像工具的该游戏专用目录
.\playlog-agent.exe capture-add --kind recording --game-id GAME_UUID --root "D:\Clips\MyGame"
.\playlog-agent.exe capture-list
.\playlog-agent.exe capture-preview --source SOURCE_UUID
.\playlog-agent.exe capture-scan --source SOURCE_UUID
.\playlog-agent.exe run
```

- 默认每 15 秒由独立后台线程启动/增量补扫，文件大小和修改时间两次观测稳定才复制；手动 capture-scan 间隔约 2 秒。此方案用受限轮询代替原生目录通知，以免漏掉应用关闭时产生的文件；可用 run --capture-poll-ms 2000..60000 调整。非实时零延迟，没有持续屏幕录制、游戏注入或全盘扫描；停止时会等待当前校验复制完成，不会截断归档文件。
- Steam 按 760/remote/数值ID/screenshots 扫原图，不读缩略图或其他账号。screenshots.vdf 的 filename、gameid、creation 精确匹配才用其时间；否则标 file_modified，绝不把文件修改时间当确定拍摄时间或据此猜场次。已确认 Steam 商品/长快捷方式 ID 关联游戏，未知组在 capture-list 的 pending；确认身份后下一次扫描再归档。索引时间且已确认档案/唯一场次重叠才关联到场次，其他情况留空。
- 游戏截图和录像使用 A3 SHA-256 对象去重；同内容不同文件仍有独立媒体事件。图片解码使用 image 0.25，生成最大 480px JPEG，尺寸/内存限制；无法解码、过大或不支持时保留原件。缩略图在 SQLite，thumbnail-export --asset ASSET_UUID --destination NEW_JPEG 可单独导出；新文件不覆盖已有图片。录像只复制已导出的 MP4/MKV/WebM/MOV，**不解析 Steam 专用时间轴分段、不自动录屏、不生成视频缩略图**。
- Game Bar/Captures 或其他混合游戏目录不要整个绑定到单款游戏，使用独立子目录或 --file RELATIVE_FILE 明确选文件。自动识别共享目录内的游戏仍待验证。关联以用户确认范围为准，不以文件名猜测游戏；不同作品的重叠媒体源拒绝配置，除非明确文件集合互不相交。capture-disable/enable --source UUID 控制采集（需先 stop）。

### A5 · Ludusavi 与多文件存档版本

Agent 不捆绑 Ludusavi 二进制或 manifest。用户可从官方项目安装可信版本，先在其配置中选择游戏和存档根。Agent 调用固定的单游戏 preview/API 参数，禁自动 manifest 更新和云同步；不执行备份/恢复命令。

```powershell
.\playlog-agent.exe ludusavi-preview --exe "D:\Tools\ludusavi.exe" --root "D:\MyGameSaves" --title "Game Title"
.\playlog-agent.exe ludusavi-add --exe "D:\Tools\ludusavi.exe" --root "D:\MyGameSaves" --title "Game Title" --game-id GAME_UUID --installation-id INSTALL_UUID
# 或导入已有 ludusavi backup --preview --api 的 UTF-8 JSON
.\playlog-agent.exe ludusavi-preview --file "D:\Preview\ludusavi.json" --root "D:\MyGameSaves" --title "Game Title"
.\playlog-agent.exe ludusavi-add --file "D:\Preview\ludusavi.json" --root "D:\MyGameSaves" --title "Game Title" --game-id GAME_UUID
# 独立本地游戏也可直接指定游戏专用目录（常见文件扩展名）
.\playlog-agent.exe capture-add --kind save --root "D:\MyGameSaves" --game-id GAME_UUID --installation-id INSTALL_UUID
.\playlog-agent.exe capture-list
.\playlog-agent.exe capture-scan
.\playlog-agent.exe restore-preview --version VERSION_UUID
.\playlog-agent.exe restore-copy --version VERSION_UUID --destination "E:\RestoredGame"
.\playlog-agent.exe capture-retention --keep-days 90
```

- 选择游戏专用目录和文件白名单，拒绝系统、凭据、临时和重定向路径。单源最多 2048 存档文件及 2 GiB，媒体扫描上限 10000 条。旧版 CLI 的 ludusavi-add 入口仍用用户自备的 Windows 0.31.0 进行隔离检查。只读取单游戏 preview/API，排除 ignored、failed、Removed 和越界文件，注册表只计数。规则变更后重新预览并 ludusavi-add，不承诺其他版本或全清单兼容。
- 进程检测和已进行的场次表明游戏未运行后，至少两次稳定观测再备份；游戏运行、配置的安装不再匹配、权限失败或文件变动时推迟/报错、保留旧版本。每次成功的版本保存完整相对文件集合，内容对象按 SHA-256 增量复用，未变化不新增版本。已尝试单文件可保存在 A3 索引，但只有 capture_versions 完整事务提交才是可恢复版本；失败不会冒充成功快照。
- 完整性检查对源与复制后摘要、版本数量/字节/身份关联进行核验，恢复先预览再复制至全新文件夹。**不会覆盖现有游戏存档，不执行原位恢复、注册表恢复或自动删除**。恢复后可由用户核对并另行手动应用。配额适用于底层原件对象（缩略图/数据库额外占用）；版本保留预览自动保护每个来源最新版本，实际删除尚不启用。同一物理存档根不能配置给不同账号，需选独立档案目录，避免把原账号文件误归新账号。
- SQLite v4 新增来源、媒体事件、待分类、缩略图与完整存档版本表；schema v1/v2/v3 先保全备份再升级，archive-backup 同时携带 v4 数据及对象；绝对/相对源路径仅保留本地副本，标准查询输出脱敏。

### A6 · 手机可导入的交换 ZIP / JSON（PC 端格式已实现）

```powershell
# 默认只导出已结束场次及相关游戏/身份索引（没有原始文件）
.\playlog-agent.exe package-preview
.\playlog-agent.exe package-export --destination "D:\Exports\PlayLog.zip"
# 按游戏、时间和类别选择；--from/--to 为 UTC Unix 秒，起点包含、终点不包含
.\playlog-agent.exe package-export --destination "D:\Exports\Selected.zip" --games GAME_UUID --include sessions,media,saves,history --files thumbnails
# 只有明确愿意带上原图、录像及存档内容时才选择 all
.\playlog-agent.exe package-export --destination "D:\Exports\Full.zip" --include sessions,media,saves,history --files all
# 用同一设备、同一范围上次 through_cursor 继续（42 仅示例）
.\playlog-agent.exe package-export --destination "D:\Exports\Delta.zip" --since 42 --include sessions,media,saves,history --files all
.\playlog-agent.exe package-verify --file "D:\Exports\Full.zip"
.\playlog-agent.exe package-ack --file "D:\Exports\Full.zip"
.\playlog-agent.exe package-receipts
.\playlog-agent.exe legacy-events-preview
```

- 版本化 manifest + records；游戏 UUID、安装/账号档案 UUID、实际观测毫秒场次、媒体事件、完整存档版本、Steam 累计/最后游玩/快捷方式/构建及离线商店资料分开；原文件对象按游戏 ID + SHA-256 路径隔离。同一范围同一快照具有稳定 package_id；仅导出已关闭的场次。日期筛选依数据类型使用观测时间、开始时间或可验证时间。
- `--include` 可选 sessions,media,saves,history；`--files none|thumbnails|media|saves|all`，默认 none，所选原件类别必须与 include 对应。不会自动加入本机 SQLite、EXE 绝对路径、真实账号目录、凭据或原存档路径。存档文件 ID 为该版本内不透明编号，因此手机包**不是可直接还原至游戏路径的本地备份**。即便脱敏元数据、图像和存档内容仍可能含私人信息；导出前应核查范围。
- ZIP 不覆盖已有文件；先写临时再完整校验和发布。限制 2 GiB 压缩/解压总量、单项 1 GiB、两个 JSON 各 32 MiB、20,000 条目和 100,000 记录；拒绝重复、穿越、链接、未知版本及 SHA-256 不符。摘要提供完整性校验，不是加密或身份签名。ACK 仅记录本机校验回执，不意味着手机已接收、已导入或允许删除源档案。
- [交换协议](../CONTRACT.md)、[JSON Schema](../schemas/)、[无真实数据的合成夹具和生成脚本](../examples/) 已交付。旧 journal 兼容预览只转换时长与连续整数秒确实吻合的已结束场次；其他准确场次仍保留在新协议。A8 已加 iOS 原生导入源码、实际合成跨端协议测试；真机未验，不把此 ZIP 当旧版手机备份。

### A7 · Windows 托盘、自启动和文件夹同步

```powershell
.\playlog-agent.exe tray
.\playlog-agent.exe autostart-status
.\playlog-agent.exe autostart-enable
.\playlog-agent.exe autostart-disable
```

托盘使用原生 Win32 中文菜单。登录自启动写当前用户 HKCU Run，默认关闭，程序移动前应先关闭。媒体、存档授权和同步范围仍用可选的命令行。

**同步文件夹方式（优先推荐）**：先由坚果云、OneDrive、iCloud Drive 等桌面客户端同步一个独立文件夹。确保该文件夹存在，且不和 Agent 数据根、授权采集源重叠。

```powershell
.\playlog-agent.exe sync-config --kind folder --destination "D:\Cloud\PlayLog" --interval-sec 300 --include sessions,media --files thumbnails
.\playlog-agent.exe sync-list
# 使用返回的实际 TARGET_UUID。配置创建时默认禁用；启用后由 run/tray 后台检测
.\playlog-agent.exe sync-enable --target TARGET_UUID
.\playlog-agent.exe sync-now --target TARGET_UUID
.\playlog-agent.exe sync-disable --target TARGET_UUID
# 单独校验同步客户端已下载到本地的完成标记（须有同目录 ZIP）
.\playlog-agent.exe sync-verify-ready --file "D:\Cloud\PlayLog\DEVICE_UUID\PACKAGE_UUID.ready.json"
```

首次全量、之后增量（每个目标独立固定范围和游标，改变范围请重新配置目标）。ZIP 经校验后放入设备 UUID 子目录，再发布 .ready.json；只有两者匹配才推进游标。另一端不能仅凭 ZIP 文件出现就读取，必须一起下载并验证；已存在同名冲突不覆盖，不删除云端文件，不直接同步正在写的 SQLite。后台约每 5 秒检查是否到期，间隔 60–86400 秒，失败退避，数据未变时不生成新包。完成标记只证明本机发布成功，**不证明云盘客户端已上传或手机已同步**。云盘客户端、手机在线下载实测待 A8。

**可选 WebDAV**：需要用户已有支持 HTTPS、条件 PUT 的服务及预先创建好的目录。

```powershell
.\playlog-agent.exe sync-config --kind webdav --destination "https://dav.example.com/dav/PlayLog/" --include sessions,media --files thumbnails
.\playlog-agent.exe webdav-credential --target TARGET_UUID --username ACCOUNT
# 根据安全终端提示输入密码，不放在命令行，不导出至 ZIP
.\playlog-agent.exe sync-enable --target TARGET_UUID
.\playlog-agent.exe sync-now --target TARGET_UUID
.\playlog-agent.exe webdav-forget --target TARGET_UUID
```

Windows Credential Manager 存储按目标隔离的凭据；HTTPS 验证系统证书、TLS 1.2+、不重定向，先 GET 检查、条件 PUT 新建（不覆盖），再 GET 校验 ZIP 和完成标记。WebDAV 使用平铺的 DEVICE_UUID-PACKAGE_UUID.zip 与对应 .ready.json；不自动创建/删除远端目录，不记录密码或将密码写入 DB/交换包。忘记凭据会禁用目标。实测为模拟服务语义和 Windows 类型检查，尚未连接真实 WebDAV 服务器或运行原生凭据界面；非 Windows 不提供真实凭据存储。大文件远端回读消耗流量，超时会保留游标以重试。

### A8 · iOS 对接与纯 JSON

用户授权在独立分支直接对接 iOS；保留 Android/Web/原有备份与服务端。手机路径：**我的 → 同步与备份 → PC 游戏档案**。选择 ZIP 或纯 JSON 文件、或选择已同步文件夹并检查 ready；逐包预览确认。iOS 以设备/作品分类展示毫秒观测、原图/缩略图、录像、完整存档版本、平台历史；可校验分享已接收的原件。无需用 PlayLog 启动游戏。支持仅将可无损映射且无重叠的完整整秒场次主动复制到原本机记录，其他保存在独立 PC 档案，不伪造场次或创建平台账号。

仅索引 JSON 可用原生命令写 UTF-8 新文件。`--since` 只用于同一设备、同一选择范围的后续增量，参数为上次输出的 through_cursor。

```powershell
.\playlog-agent.exe package-json --destination "D:\Exports\PlayLog.json" --include sessions,media,saves,history
```

## 验证边界

协议 JS 与 Windows 生产者可在开发环境重复验证。Apple Compression、JavaScriptCore、文件提供器、真实 iPhone 与平台游戏需另验。Android 接收、手机直接登录 WebDAV、后台自动接收、通用进度和成就解析未交付。详见仓库 agent/docs/WINDOWS_RC.md。
