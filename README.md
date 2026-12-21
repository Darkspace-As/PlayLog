# PlayLog · 游迹

个人游戏时间档案，开发中。当前实现以此页为准，[原始计划](PLAN.md) 描述长期目标。未构建、未发行。

## 首次使用

iPhone 默认打开本机档案。点「今天 → ＋」直接记录，也可以在「我的 → 游戏账号」登录 Epic 或 GOG 后选取游戏（实验性，需要联网），再从游戏详情记录。账号别名、设备和封面在更多选项中。多账号时请区分别名。Steam 登录仍需已配置的同步服务。

电脑安装依赖后打开 desktop.pyw，核对首次扫描结果，点击开始记录。已识别游戏无需单独保存。无法识别的游戏点击新增选择程序。默认本机模式仅写入 local-tracker.db，可从「本机足迹」查看。已有环境变量配置会优先使用，上传前会询问。

iOS 和电脑的本机档案与服务器档案分开，连接不会迁移历史。网页端仍需使用服务提供的网页，开启同步前会提示上传本机记录。服务器、密钥和手动导入或导出集中在各端高级设置。以下部署说明仅适用于自行配置多端同步。

开发约定：首次打开无需填写开发者参数，日常流程使用默认值，手动配置在高级设置。测试运行 python -m unittest test test_login test_accounts test_local。

## 先在电脑试用

需要 Python 3.12。使用密码管理器生成至少 32 位随机 ASCII 密钥。以 PowerShell 为例，在仓库根目录运行以下命令，按提示输入自己保存的密钥。

```powershell
$env:PLAYLOG_KEY = Read-Host "PlayLog key" -MaskInput
python server.py
```

上例需 PowerShell 7.1+。打开 http://127.0.0.1:8787 ，在「我的」输入相同密钥，再添加记录。也可在仓库目录的 .env 中设置 PLAYLOG_KEY 后运行 docker compose up -d，使用现成 Python 镜像。两种运行方式使用独立数据库，请二选一。跨设备请在受信网络配置 HTTPS 反向代理指向该端口，使用同一域名。请勿把开发 HTTP 服务直接暴露在公网。

## 自动计时

另开 PowerShell 7 终端，进入同一目录。

```powershell
python -m pip install -r requirements.txt
python tracker.py --scan
$env:PLAYLOG_KEY = Read-Host "PlayLog key" -MaskInput
$env:PLAYLOG_URL = "http://127.0.0.1:8787"
$env:PLAYLOG_DEVICE = "我的电脑"
```

检查 candidates.json，复制需要的条目到 games.json 数组。扫描不会覆盖已有文件。Steam 读取本地多库清单，支持 STEAM_ROOT 自定义安装目录，需按 folder 填写 exe，空路径会跳过。扫描仅生成候选列表，不上传。Epic 读取本地清单，GOG 尝试读取 Windows 注册表。参照 games.example.json 添加 Amazon Games、或本地游戏，确认 exe 为实际游戏主程序的绝对路径。不要重复运行扫描覆盖自己的配置。运行 python tracker.py 并保持前台终端开启，每台电脑只运行一份。约每 5 秒采样一次，场次结束后才上传。小于一个采样周期的游戏可能漏记。中断超过 45 秒会拆分场次。离线队列保存在 tracker.db，重启后继续重试。不要把配置或数据库提交到 Git。

## 手机与数据

- Safari 或其他现代浏览器使用 HTTPS 打开服务。支持补录、编辑、删除、封面 URL、账号别名、笔记、手填成就、按日查找、月年热力图、游戏排行、平台统计、CSV 和 JSON 导出。离线编辑限页面已打开时，重新联网自动重试。按标题分组，同名不同作品可手动改名。统计取区间并集，足迹展示完整场次。
- iOS 17+ 原生读写端在 ios/，提供 XcodeGen 工程描述和 SwiftUI 源码。使用服务器根地址，可选钥匙串保存连接和文件保护缓存，离线仅可查看。尚未用 Xcode 验证。Android 暂用浏览器。
- 单人共享密钥模型，持有密钥即可读写全部档案。仅在自有设备使用。浏览器缓存密钥和记录，断开不会清除记录，换库前先导出并清除站点数据。远程封面请求会访问图片提供方。删除采用逻辑标记，历史版本保留在数据库。停服务后备份 playlog.db 或 Compose 的 archive 卷，恢复前保留旧副本。
- 暂无平台账号 OAuth、云历史与成就自动导入、托盘、自启动、设备撤销、挂机识别、年度报告、截图或原生离线写入。当前服务采用 Python + SQLite，桌面脚本依赖 psutil，尚未实现计划中的 Go、PostgreSQL、C#。下一步先用真实游戏验证清单和主进程映射，再接入平台授权。

## 验证

python test.py 覆盖中断分段、重复提交、删除冲突。node --check web/app.js 检查语法。安装 Playwright 和对应 Chromium 后运行 python smoke.py 做双会话网页测试。测试均使用临时数据库。未设置 CI、构建或发布任务。

### 第二轮进展

iOS 连接后在今天页右上角新增，点击已有记录编辑或删除。冲突时可另存副本，提交需在线。Web 足迹页可切换月年、点击日期，日统计只计当天区间，明细保留完整场次。node stats.test.js 验证跨月、闰年、排行与时段合并。Steam 扫描仅提供安装目录，不读取账号或历史。平台实机、浏览器交互与 iOS 工程仍待验证。

## 个人初版 · 第三轮

- 安装 requirements.txt 后，用带 Tk 的 Python 3.12 打开 desktop.pyw。填写服务地址、密钥与设备名，扫描或新增游戏，按实际安装路径选择游戏程序。扫描列表保存时会一起写入 games.json，先移除不想跟踪的条目。Amazon Games 手动添加。点击开始记录后最小化即可，不要同时开命令行版。停止会按最近心跳结算，未上传场次下次启动重试。窗口密钥不写入配置。
- iOS 首页显示今日时长与近七天趋势，足迹按自然月展示，点击日期查看完整场次。我的页面按设备和平台统计。选择记住连接后，成功连接会保存钥匙串凭据与受文件保护的档案，断开清除本机缓存。保存修改需要在线。
- 备份运行 python backup.py snapshot.backup，恢复运行 python backup.py restored.db --source snapshot.backup。恢复后用 DB 环境变量指向新库并重启服务。Compose 可运行 docker compose exec playlog python backup.py /data/snapshot.backup，再用 docker compose cp playlog:/data/snapshot.backup ./snapshot.backup 取出副本。备份含历史与笔记，独立保管。恢复旧库前先导出客户端待同步记录，清空旧站点数据并断开原生端，避免旧游标跳过记录。
- 验证范围：python test.py 检查扫描、重放、冲突、备份恢复，node stats.test.js 检查统计。桌面 GUI、实际游戏进程、SwiftUI、Docker、浏览器双端尚未完成实机验收。没有开启自动构建或发布。

当前平台字段表示记录来源，账号别名不是平台授权。平台云端历史、成就与未安装库仍需独立接入。未完成的计划继续保留于 PLAN.md。

## 第四轮 · 游戏库导入

先更新服务端与客户端，再使用电脑记录器的「导入库」或 python library_sync.py。输入个人服务器、同步密钥和稳定的账号别名。每个账号使用不同别名，修改别名会产生新的独立档案。

- Steam：填 SteamID64 和自己的 Steam Web API Key 后点击读取。客户端向 Steam 请求 GetOwnedGames，确认数量后才向 PlayLog 上传。密钥不写入游戏记录。游戏详情可见性会影响结果。通过 AppID 尝试加载 Steam 海报，图片缺失或联网失败显示占位。未用真实账号验收。
- Epic、GOG、Amazon Games 等：选择 games.json、candidates.json 或参考 library.example.csv 制作表格。必填 title、platform，可选 account、appId、minutes、cover。minutes 为平台累计分钟，留空表示未知。cover 仅接受 HTTPS。不要选择 PlayLog 场次导出文件。上传时不包含安装路径。属于手动导入，不含平台登录、定时云同步或成就获取。
- 每批最多 100 条，失败时此前成功批次保留，可重试。按平台、别名、游戏 ID（缺失时用标题）更新，不自动删除旧游戏。当前没有移除已导入条目的入口。平台累计不生成场次，不纳入个人时间线。iOS 和网页按相同标题归组，同名异作仍需手动区分。导入记录不应通过旧版客户端编辑。

## 第五轮 · 在 iPhone 登录游戏平台

[游戏账号页预览（设计图）](Accounts.svg)

先更新服务和 iOS 客户端。「我的」连接自己的 PlayLog 服务器后进入「游戏账号」。不需要电脑导入文件。Epic 和 GOG 为单次操作，Steam 定时刷新见下节。服务端仍是单人模式。

- Steam：管理员在服务端环境设置 PLAYLOG_ORIGIN（无路径的 HTTPS 外部根地址）和 STEAM_WEB_KEY（Web API 用户密钥），反向代理放行 /steam/return，关闭该路径的查询参数日志。在手机点击登录，Steam OpenID 回调经服务器验证后自动读取可见游戏库和累计时长，返回 App 刷新。登录链接十分钟有效，不分享。登录不能扩展隐私权限，平台可见性不足时不会清空旧记录。单进程部署，重启需重新登录。
- GOG：在临时网页登录，进入账户页后点读取，勾选游戏并确认。Epic：进入交易页后同样操作，订单商品可能包含 DLC、退款或重复项目，不等于完整库。两个接入均依赖非稳定网站接口，可能受站点变化、验证码或嵌入式登录限制影响。不同账号请用不同别名。关闭即丢弃临时网页会话，不上传密码、Cookie 和支付信息。未接入这些平台的历史时长或成就。
- Amazon Games 尚无登录同步。真实登录和 iOS 工程未实测。运行 python -m unittest test test_login、node account.test.js 和 node stats.test.js 测试模拟回调与解析。

## 第六轮 · Steam 多账号

更新服务端后从「我的 → 游戏账号」重新登录一次。上版仅导入过的 SteamID 不会自动建立绑定。Steam OpenID 验证通过、首次成功读取后，在个人服务数据库保存账号 ID 与刷新状态。无需保存 Steam 密码或浏览器会话。之后服务器用自己的 Web API Key 读取可见游戏。切换登录账号时若浏览器仍显示原账号，请在 Steam 官方页面切换。

- 服务运行时每分钟检查，默认每 6 小时尝试一次。iOS 和网页可立即同步、暂停、恢复、解绑。最近成功的游戏数量是本次可见数量，平台消失的游戏不会从历史中自动删除。解绑不删除历史，其他已连接设备也能管理这些绑定。
- iOS 游戏库可先选平台再选账号。按账号筛选时不含未标明账号的本机场次。个人服务器为单人模式，不能给不同使用者隔离权限。
- 网页登录后使用浏览器返回 PlayLog。iOS 返回后可下拉刷新。解绑会保留游戏及场次；恢复旧数据库时也会恢复其当时的绑定状态。
- python -m unittest test test_login test_accounts 覆盖 205 款游戏、重复同步、刷新失败、解绑竞争与多账号控制。node account.test.js 和 node stats.test.js 验证解析与统计。尚未完成真实登录、前端交互和原生编译验证。

## 第八轮 · 游玩统计

iOS 与网页在「今天 → 游玩统计」切换近 7、30、90 个自然日，筛选平台。柱子分别覆盖 1、5、15 天，点击查看对应区间，再次点击取消。游戏排行进入区间场次。仅使用 PlayLog 实际场次，跨界记录只计算所选区间，重叠时间合并，游戏分别统计时合计可能高于个人总时长。网页统计测试运行 node stats.test.js。

## 发现 · Steam 商店（iOS）

底栏「发现」支持中国商店简体中文推荐、榜单、搜索和详情。个人库有 Steam appId 的游戏也可直接跳转。手机直接读取公开数据，无需个人服务器或密钥。推荐展示 Steam 分类选品，不做个性化推断；榜单按上游分类返回顺序，非全市场排名。商品和搜索使用商店页面的非稳定 JSON 接口，展示信息及成交价格以 Steam 为准。暂不提供历史低价或第三方优惠券。

玩家评测使用 https://partner.steamgames.com/doc/webapi/IUserReviewsService ，仅统计 Steam 购买渠道，按语言切换统计口径。打开详情、切换筛选或下拉时请求，匿名响应可能缓存 10 分钟。无评分时不推算。商店和评测独立加载，可从详情直达 Steam。新模块未做 Xcode 构建或真实网络联调。

## 初版完善 · 导航与 Steam 数据

- iOS 底部五栏使用 PlayLog 自绘 24 单位线性图标（今日活动、发现、书脊、足迹路线、个人档案），由系统原生 TabView 负责选择状态和深浅色适配；二级游戏详情隐藏底栏。Web 已有四栏采用同一套图形，保留原生页面结构。没有 Emoji 图标或第三方图标包依赖。
- 发现可直接选择中国大陆、中国香港、中国台湾、日本、美国商店地区，价格采用上游币种；已导入的 Steam AppID 标注已入库。详情分「游戏 / 评测 / 我的数据」，展示系统配置、支持语言、特性、发行信息、DLC 商店入口、公开成就数、媒体评分（仅上游提供时）。在线人数在详情前台约每 90 秒读取并标注时间；整体和近 30 天好评率分别请求，若上游统计口径不一致或数据不可用则显示横线。评测可按全部、好评、差评、语言、排序筛选。未实现历史最低价、价格历史曲线或全站实时排行。
- 个人 Steam 成就通过已有 Steam 绑定自动在游戏详情读取，无需再输入 SteamID 或 API Key。服务端复用已配置的 Web API Key，校验绑定和游戏库归属，获取个人解锁状态、解锁日期，尽可能附加图标、描述及全球解锁率。客户端按全部、已解锁、未解锁筛选。Web 游戏详情展开 Steam 成就即可使用同一服务。服务端缓存 5 分钟，失败标记上次成功快照，解绑清理对应缓存；成就快照不会计入游玩场次。隐私限制、没有 API 数据不视为零成就。
- Epic/GOG 临时登录页面完成跳转后尝试自动读取，仍保留核对与一键入库步骤（尤其 Epic 订单可能包含非游戏、DLC 或退款）。不读取登录表单、不保存密码或 Cookie。自动读取仅支持明确允许的账号页，失败可重新读取。尚未验证真实登录中的跳转和接口变化。
- 新建 Steam 游玩记录保留 AppID，详情可关联个人记录和平台累计，之前没有 AppID 的旧记录不会猜测匹配。
- 验证：python3 -m unittest test test_login test_accounts test_local test_achievements；node stats.test.js；node account.test.js；node --check web/app.js；node --check web/icons.js。自动化为模拟数据及本地 HTTP 测试，不等同真实 Steam / Epic / GOG 验证。当前未进行任何 App Build / Release。部署时更新 compose.yaml 和新模块 steam_achievements.py。
