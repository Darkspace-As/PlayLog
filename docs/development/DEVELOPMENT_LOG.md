# PlayLog 开发日志与执行计划

## 2026-12-24 · Games 第二十一批

旧流程在库已写入后再分配进度文件。若此时空间耗尽，重试可能补回用户后来删除的记录。`4d16a57` 先写小型进度文件，完成后在同一目录改名。结果不明时冻结自动接收，用户重新确认可保留该部分本机数据。

`eaee967` 把大账号账本的解码、版本检查和编码放入云端准备阶段，继续按原顺序写库，提交前核对源文件和授权。`a38358b` 新增按账号关闭公开更新和撤权失败保护。新测试覆盖 5,000 个产品、双端新增账号、重读偏好、晚到的旧确认和模拟空间耗尽。九项专项共 90 组通过，原生构建和设备测试仍待执行。

## 2026-12-24 · Games 第二十批

从 `af03642` 继续审查收件中断。`bcbc8d0` 将接收步骤所需的回执字节一次准备好，成功落库后先写相应标记。`d9113cb` 在后台内存中完成云端游戏记录的版本核对、排序和编码，发布前复核原档并再次确认权限。设备仍串行提交各库。

`9deb034` 让 GOG 的公开资料限流提示覆盖手动、自动和分页请求。复审发现异常的远期日期可能长期阻断全部账号。`cdffc1a` 增加一天上限，并把首次读取时修正的截止时间写回。`114b29f` 支持用户停止文件读取和切到后台时使旧预览失效。九个游戏专项 81 组及源码回归通过，原生项目仍需 Xcode 和设备验收。

## 2026-12-24 · Games 第十九批

起点 78bf703。cac3582 将配对和上传前校验移出主线程，新增来源变化反馈和手动解除配对通知。c93edb5 将首次发送、重发和投递确认拆成后台准备与授权后发布。d3208a1 让自动收件在后台进行三方比较和容量预检，保持原有的本机提交及恢复顺序。53bf979 增加单账号检查并停止其他窗口被撤权的请求。9858e99 复用 v1 校验，避免对已解码对象再完整解码一次，并确保否定结果不因并发编辑变成可重试。

本轮九个合成入口 73 组通过。大库核对时，主执行器可以执行其他任务。实际写入仍同步完成，真机耗时待测。[详细回归与限制](GAMES_TEST_REPORT.md)。

## 2026-12-24 · Games 第十八批

起点 121fb7d。e561800 收紧公开游戏自动更新对本次玩家身份与当前授权的要求，增加批量关闭操作。08eb5af 为新手动交换保留嵌套项摘要，遇到旧配对无法证明完整时停止自动发送。6fa6803 加入合并容量预检、精确交易收尾和等待原包时的快速核对。9668acd 在交换页增加投递状态和中断预览，保留原先选择的接收范围。

合成双端验证覆盖旧状态、12 MB 双端合并超限、撤权和进程重启。已执行的命令、提交和未通过原生环境验收的项目见[游戏测试报告](GAMES_TEST_REPORT.md)。本分支没有推送或触发 CI。

## 2026-12-24 · Games 第十七批

起点 bb0eef9。c7d1e93 复用现有往返序号、合并预览和接收进度，引入配对后的加密信箱业务接口。自审发现仅靠配对标识无法区分同设备新旧配置，已于 7d91476 引入每次配置的新随机值，旧待发包只能由原授权重试。已观察到对端或己方提交的版本后，回退和丢失将暂停。保留只读救援通道及手工核对。6daf03e 更新交换页和帮助。

双端测试在隔离目录模拟进程重启，验证交替更新、撤权、重新授权、故障恢复和删除保护。具体测试及未验收事项见[游戏测试报告](GAMES_TEST_REPORT.md)。未触发远端 CI 或发行。

## 2026-12-24 · Games 第十六批

追加 efadae5。把宿主加解密接口接入交换预览及恢复副本，复用原有轮次核对和分步接收。额外运行交换、控制器和恢复脚本共 28 组，包含一组新增保护接口测试。独立分支用测试替身，宿主算法联测由整合工作区记录。

起点 8c0b341。2a0f129 在旧版协议外增加手动往返交换，复用本机多步恢复，检查设备、编号、上一包摘要、轮次与确认时的本机内容。c2c8ce0 增加手动核对、仅新增、取消保存后重发、结束会话与故障说明。046c6ab 自审后补充保护，避免以缺失或更小的累计时长覆盖已有数据，保留已知通关日期及已移除账号的身份边界。

八个 Swift 合成入口共 51 组通过。Windows 与 WSL 各 136 项 Python、WSL 31 个 Node 脚本和综合回归通过。没有推送、远端 CI、签名或发行。原生验收单列于[游戏测试报告](GAMES_TEST_REPORT.md)。

## 2026-12-24 · Games 第十五批

起点 a049b43。6fed46e 为每个已配对设备保存有限的快照摘要和缺项标识，兼容旧基线。3c10cdb 加入目录任务取消和设备授权校验，过期预览无法继续写入。测试发现多步接收在后续资料失败时可能重新导入中途删除的账号或场次，62a848f 增加独立进度标记并覆盖这一中断场景。同步面板和帮助增加手动补回、恢复状态与故障处理。

本地 40 组 Swift 合成检查、136 项 Python、31 个 Node 脚本及综合回归通过。完整 SHA、复测范围和设备限制见[游戏测试报告](GAMES_TEST_REPORT.md)。未触发远端 CI，未构建或签名，未更改宿主后台任务。

## 2026-12-24 · Games 第十四批

本地及起始远端 Games 为 848f332。15279c6 将公开资料更新移至前台共享执行器，首页和账号页互斥，支持授权状态、回退保护和写入失败恢复。97f0722 增加逐账号下次检查提示、手动入口和 WebKit/Epic 自动检查暂停。复核发现隐藏窗口可以继续持有账号页，已改为离开前台立即注销，恢复时重新注册并核对修订。b272159 在 iOS 增量接收前核对 PC 回执和范围游标。b5b31b3 处理第二个账号中止后首个更新已落盘但 UI 未刷新。

本地 Swift 合成检查共 32 组，WSL 综合回归包含 136 项 Python 与 31 个 Node 脚本。当前未进行 Apple SDK 编译、真实登录与云盘测试。详见 [本轮测试](GAMES_TEST_REPORT.md)，未触发远端 CI。

## 2026-12-24 · Web 首屏并发修复

在 dc15ea7 后续整合检查中发现并发首屏资源请求被拒绝。6e8cf21 让生产及测试 HTTP 服务统一在监听前设置至少 64 的等待队列，并保留更大的系统默认值。Windows 全套 Python 136 项通过，详见 [回归记录](GAMES_TEST_REPORT.md)。浏览器并发验证由整合分支执行。

## 2026-12-24 · Games 第十三批

从 d64020c 接续。6aa73c5 对同步文件设分块上限，拒绝损坏写回执和过期确认。aad946b 为 iOS 接收页补上同包冲突、重复标记和游标断档提示。38e0e20 保护本机封面及自动读取偏好，资料缺失列表可进入单款详情，历史匹配区分版本与账号。ab228c8 将帮助分类、搜索单题与平台说明绑定原生路径，并允许辅助操作逐项调整底栏顺序。复查后 2ae3f60 再次核验目录中所有重复标记，拒绝重复选中及旧快照中的重复索引键。

Swift 合成测试 24 组、公开 Steam 分页及搜索、Windows 浏览器与 WSL 综合回归通过。未运行 Xcode、原生 UI 或真实账号。详见 [测试报告](GAMES_TEST_REPORT.md)，本批仅本地提交。

## 2026-12-24 · Games 第十二批

复核本地与远端 Games 0df32e3。70ff7f1 对个人档案、列表和配对接收增加写前核对，避免另一个窗口已完成的更改被旧数据覆盖。e750c4a 将服务器输入移回窗口状态，只在验证成功且记忆项未变化时更新原有凭据，串行处理相同档案的刷新，保护同步中的待发送内容。8eaaf3d 给成就目录加入搜索与解锁率筛选，个人挑战先进入草稿。6ffad1b 维护已存筛选、区分完整商品 ID，限制后台轮询并加入离线档案模型测试。bfcef51 向备份中心提供只读个人档案校验，既有读写入口复用同一组规则。

完成 Windows Chrome 与 WSL Swift 6.1.2 合成回归。测试入口和验收边界见 [测试报告](GAMES_TEST_REPORT.md)。所有代码均在 Games 工作树提交，宿主接入、推送、远端校验由总控协调。未修改工程入口、CI、独立 Agent、真实档案、协议或发行配置。

## 2026-12-24 · Games 第十一批

从 f4eaa07 开始，复核 [历史 iOS run 51371472035](https://github.com/Darkspace-As/PlayLog/actions/runs/51371472035) 的失败日志。7c94d8f 将设置下级页纳入值路由并加入脱敏诊断。d8fd8c2 补目录写入前回执、旧档恢复与冲突保护。ffdf4f0 按场景阶段管理轮询，隔离账号预览与入库失败，增加离线 Steam 搜索，调整辅助字号和宽屏卡片。4229cdb 保护已损坏及发生并发修改的版本分组。未触碰根工程、其他应用、原始数据、CI 或独立 Agent。

本轮在 WSL Swift 6.1.2 上运行游戏范围合约、合成进程、HTTP 冲突恢复、公开 Steam 查询和 iOS 语法检查。详见 [测试报告](GAMES_TEST_REPORT.md)。原生返回手势、AX 初始化、真实账号、真实网盘、Apple 平台库及真机仍需验收。

## 2026-12-24 · Games 第十批
从 29a2b38 接续。新增 ProjectionReceiptBackup/Store，保留 playlog-agent-projection-v1.json 裸数组和原确定性 ID；独立 JSON 备份校验格式、版本、字段、重复 ID、8 MB/100000 上限，追加合并并检查预览基线及现有手机记录 ID。LocalJournal 删除已存在 PC 投影记录前保留回执；回执仅用于 PC 投影去重，不是删除事件，不阻止显式手机记录恢复。新增原生下级回执维护页与备份范围提示，不改 MobileTransfer v1、服务器、Android、Agent 交换协议或现有主题和小程序。Linux Swift 复用实际存储/备份源码、最小 Session/Apple URL 适配与合成 ID 执行 23/23 独立断言，包括真实文件系统、失效符号链接、损坏文件不覆盖与 10 万 ID。四个新增 XCTest 尚未执行。无 Xcode，直接 clone 仍 DNS 失败，完整仓库/原生/设备/真实云盘及平台账号未验证；未触发 CI、构建、签名、发行或整合。


## 2026-12-24 · Games 第九批
从 c8ee75b 接续。新增 PC 备份聚合索引语义校验：回执及游标一致性、设备/记录身份、完整字段与关系、原件/缩略图摘要及对象集合；复用既有 Agent 记录验证器，不改变生产端交换格式。用仓库真实生产端 full/delta ZIP 与 metadata JSON 夹具在独立 JS 环境执行 20/20 断言（非完整 Node 套件）。恢复仅允许本机不存在 PC 索引，确认前重验源文件和当前本机状态，验证后先发布对象，再无覆盖发布原始索引；保留接收回执与游标，已有对象不覆盖。新增恢复预览计数、确认及父页刷新；新增两个 JS 回归与两个 XCTest，原生未运行。严格聚合关系不一致的旧备份须重新导入原 Agent 包；不迁移独立旧兼容场次投影回执，也不创建手机游玩场次。无 Xcode，直接 GitHub clone DNS 失败；未执行全仓、原生、真机、真实账号/云盘/Windows 联验、CI 或发行。主题、小程序、Windows Agent、总控、主线与其他模块保留。


## 2026-12-24 · Games 第八批
从 c935750 接续。新增 iOS PC 档案对象审计、独立文件夹备份及校验、相同本机索引的缺失对象修复。索引原字节与引用对象逐一校验 SHA-256 和大小，最后写清单；最多 8 GiB、20000 对象。仅补回缺失对象，不覆盖现有或损坏文件，不替换外部索引；修复中断可能保留部分已验证新增对象。区分 ZIP/JSON 回执，复核完成标记及分享复制摘要。Linux Swift 6.2.1 同逻辑合成模型及文件存在性测试 35/35 通过，四个新增 XCTest 未运行。新设备索引恢复、兼容投影回执及其他手机数据不在本轮备份内。无 Xcode，clone DNS 失败；全仓、原生、真机、真实云盘、Windows 联验未执行，不触发 CI 或发行。主题、小程序、交换协议、Windows Agent、主线及总控不改。


## 2026-12-24 · Games 第七批
从 de50831 接续。周目保留原 AppStorage 键和 Codable 字段；增加进行中目标/提示编辑、完成确认、独立历史与详情、当前游戏版本独立 JSON 备份与恢复预览。仅追加缺失 UUID，拒绝同 ID 不同内容、多个未完成周目、错误游戏版本及过期预览，不自动计入游玩时长或成就。月度回顾增加月内场次裁剪、活跃日期与详情、游戏排行，沿用 daily 区间并集、主题色和原生分级导航。明确手机跨设备文件不含周目、PC vault、媒体和存档，PC vault 完整备份仍待实施。Linux Swift 6.2.1 同一 Foundation 计算逻辑及合成 Session/PersonalIdentity 夹具 33/33 断言通过，覆盖旧 JSON、冲突、重复、边界、闰年和夏令时；三个新增 XCTest 未运行。无 Xcode，直接 GitHub clone DNS 失败；未执行全仓回归、原生编译、真实账号、实机、CI、签名或发行。保留主题、小程序、公共宿主、Agent、主线及其他模块。


## 2026-12-24 · Games 第六批
从 a61d4af 接续。商店缓存、详情、评测、在线及个人活动按请求范围隔离；收藏增删绑定当前游戏、地区、档案，未知写入结果须重新读取；排除删除/无效场次并校验商品身份。Linux Swift 同逻辑合成断言17/17通过，新增两个 XCTest 未运行。无 Xcode，clone DNS 失败；原生、全仓、真实账号、真机待验收。不改主题、小程序、数据库、Agent、总控或主线，不触发 CI 或发行。


## 2026-12-24 · Games 第五批
从 1d9d8ac 接续。用户确认参考视觉，并明确保留旧功能、主题、小程序与多级导航。本轮在账号主页增加独立完整游戏库，复用搜索/排序/筛选工具栏和查询，保留批量入库、管理、补图；统一资料覆盖、扩展商品、成就与记录入口的样式，进度条使用主题强调色；游戏详情区分未取得本机记录与零记录。Linux Swift 使用源逻辑与合成 Candidate 夹具执行 12/12 查询断言通过。新增一个 XCTest、扩展已有 Switch 合成账号原生导航测试（完整库/返回/截图），尚未执行。主题定义、小程序资源/运行逻辑、数据库、宿主、Agent、总控与主线不改。容器无法直接 clone GitHub（DNS）且无 Xcode；未运行全仓、原生、实机、真实账号、CI 或发行。


## 2026-12-24 · Games 第四批
Games c4fa8d9 接续。账号库加入时长筛选（全部/已玩/零/未知）、清除筛选、命中计数及宽屏适配；账号概要统一成对成就统计。Steam逐项成就搜索、最近解锁/稀有度/名称排序及50项展示；成就请求凭据与档案隔离。Linux Swift 以相同查询逻辑及合成模型独立断言18/18通过；新增3个XCTest未运行。无Xcode，未执行全仓、原生UI、真机、真实账号、远端CI或发行。用户本地工作区不可见。主线、总控、Agent及其他模块不改。


## 2026-12-24 · Games 分支与第三批
核对 main d0a4bc0、work/ios-recovery 97c9937（领先 main 两提交、落后零）、无开放 PR、最新预发行 rc.2、最近原生验证 51371472035 失败；总控 integration/multi-app 3529fbe 含规划文档。用户指定 Games，从 97c9937 创建，旧分支不改。游戏库竖版三列/宽屏四列、横版两列/宽屏三列、辅助字号单列，减小封面卡片内边距，修正搜索首尾空白。Linux Swift 独立密度函数 16/16 组合通过；新增 XCTest 未运行。未执行 Xcode、全仓回归、真机、真实账号、CI 或发行。用户本地工作区不可见；总控、其他应用、Agent 和主线保持不变。


## 2026-12-24 · N1/N2 第二批
从 work/ios-recovery e6ff987 接续，main 不变。统一账号成就筛选、统计与 Steam 已同步按游戏展示；封面时长条单一语义，补最近成功读取与自填地区。发现价格紧凑布局，详情范围内报价保护、截图去重/安全来源限制。新增账号筛选和两项商店 XCTest，保留原生手势断言并增加诊断截图。无 Xcode，直接 GitHub clone DNS 失败；未运行全仓回归、原生 XCTest、真实账号、构建、CI 或发行。原生阻塞仍保留，不宣称已修复返回手势。


## 2026-12-24 · 恢复开发 N0/N2
用户授权继续，以九张参考图为主、开源为辅，保留原创视觉。远端 main d0a4bc0，独立 work/ios-recovery。首批修改 PlayerShelf 与 AccountPanel：有限预览和展开完整库、成就角标、时长分布及未知值、已知成就统计与覆盖、每款游戏成就进度。新增两个 AccountDisplayTests。未改数据格式、授权、Agent 或 CI。使用脱敏 Candidate stub 的独立 Swift 计算测试通过；容器 DNS 无法直接 clone GitHub，无 Xcode，未重跑全仓回归、实际 XCTest、UI、真机或真实账号。上一轮 N1 原生失败仍待修复。未触发远端构建、候选、签名或发行。


## 2026-12-24 · 封存整理

用户授权将最新 PlayLog 与 Agent 源码统一至 main 并暂停开发。核对此前产品分支均已包含；保留独立历史诊断分支。整理 iOS 功能组、Python 服务内部包、打包及 Compose 映射，保留现有运行、资源与协议入口；重写双项目 README，将历史授权、详细 CLI、计划和日志保留在独立文档。135 Python、31 Node、HTTP/进程/恢复、临时 portable 入口及实际 Agent→JS 协议通过。原生 Xcode/Windows 与真实账户仍未验收，不生成正式构建或 Release。详见 [封存交接](FROZEN_STATUS.md)。

## A8 · Agent ↔ iOS 对接（2026-12-24，独立分支）

- 用户明确授权在当前 Agent 分支直接修改必要 iOS 和 Agent 接口；基于 feat/agent-a1 的 3edd9fdf4260b5984b75da9b75ad12fac6679465 与最新 main 08556b06f3dd8584aa728e31a51498fae3b47b63 的合并基线，保留 V4 最新代码。main、版本、CI、Android/Web/服务端不修改；PR #10 保持草稿，A9 未授权未触发。
- 新 iOS 原生 PC 游戏档案入口、ZIP/索引 JSON、Files ready、验证/预览/事务式私有 vault、独立游戏/场次/资源/存档及历史页，可选旧本机无损整秒场次投影，旧账号/个人数据及备份不变。新增 ios/AgentExchangeCore.js 供 JavaScriptCore/Node 共用，Agent 纯 JSON 安全导出助手与实际生成合成资源。
- 本轮 Node 九项新测试通过，31 个 JS 回归脚本与 135 Python 测试通过；复用上一阶段编译的 Linux Agent 生成真实合成 ZIP/ready/JSON、截图缩略图、存档，经 JS 核心验证。4 个 XCTest 源码新增；当前 Linux 环境无 Swift/Xcode，未执行原生编译、XCTest、实机、真实云盘或 Windows。实际 A8 收尾需要 Xcode/真机和 Android；A9 构建发布另等授权。详见 agent/CONTRACT.md 与 agent/DEVELOPMENT_LOG.md。原有 V4 真实账号、导航、视觉及候选失败事项继续独立处理。


## V4-13 候选复验 · 导航响应（2026-12-23）

- 上一轮 [51361105096](https://github.com/Darkspace-As/PlayLog/actions/runs/51361105096) 同 SHA 编译、共享源、单元及游戏库导航通过；根导航组失败。实际日志中「我的」导航栏、游戏库布局「平台树」菜单 AX 查询超时，收缩开关及原生返回手势通过。尚不能确定所有超时是模拟器或产品问题。
- 将布局菜单改为原生直接 Button，保留自动、列表、封面墙、平台树及选择持久化；无障碍选中值使用实际布局。UI 测试仍执行三级返回、筛选、真实菜单动作并核对实际布局选中值，不跳过断言。
- 两个超时场景独立 runner，收缩和手势单独一组，完整原生矩阵由 7 增至 9 组，原有 16 个 UI 用例和完整单元仍全部必需；不改候选门槛。保留 Intel/Xcode 26.3 runner，实际根导航及视觉需再次验证。
- 仅 iOS 候选，未生成 IPA、未正式 Release；其他端与 agent/ 不构建。待复验结果和真实账号、真机验收。

## V4-10–13 · 主线候选整改（2026-12-23）

- 基线 `bf4f385`，仅 PlayLog iOS；独立 agent/ 和历史 Release 不变。用户授权本轮验证并在全量同 SHA 原生通关后打包未签名 IPA，暂不正式发行。
- V4-10：保留 V4-09 七组独立 runner、完整单元/导航/视觉验证和候选门槛。本地验证计划列出 7 组；macOS/Xcode 26.3 尚需实际运行。
- V4-11：Steam 同源游戏页增加仅 JSON 解析的显式 `rgGames` / `g_rgGames` 旧版载荷回退（参考 Playnite 插件社区读取策略，不执行页面代码），保留现代 DOM 回退；补充简繁时长、懒加载图片、零进展、停止读取、旧库补绑确认和公开读取身份校验。无真实国区账号验证，隐私/地区/网页更新仍可能限制。
- V4-12：唯一同名 Steam 元数据使用真实搜索或详情图 URL、已匹配 ID 的多尺寸回退、等价标点匹配；保留原 Epic 商品 ID、手选封面、时长及真实成就。中文资料失败 15 分钟后可重试，未匹配仍 24 小时；减少逐条触发库对照的频率。Steam 公共成就目录不当作 Epic 个人成就。
- V4-13：账号详情/管理/卡片/列表的共享间距、圆角、触控高度、横滑边距与进度提示，列表未知成就明确占位；不改原生五栏/二三级隐藏合同，未执行实际截图审核。
- 本地 `python verify_source.py --integration --recorder --performance` 成功（135 Python、30 Node 脚本、实际 Linux 记录器、HTTP/恢复集成及性能）；新增结构化 Steam 合成回归、重复拒绝、可取消及滚动恢复；新增 Swift 精确匹配和计时重试契约待原生 runner。没有本地 Swift/Xcode；不可宣称已验证真实账号、完整 UI 或 IPA。
- 需候选后本人核对 Steam 可见列表数量、Epic 封面与中文名、各级底栏和屏幕截图；不要提供凭据或上传私人数据。


## V4-09 · main 主线续接：原生收缩开关与分段验证（2026-12-23）

- 用户确认今后本对话专注 PlayLog 游迹本体、从最新 `main` 续接；独立 agent/ 不动。基线 `9817cde`，保留所有已有数据、六布局八配色及原生五栏导航。
- [第四轮失败日志](https://github.com/Darkspace-As/PlayLog/actions/runs/51332880150/job/158584323904) 显示收缩开关点击后未改变值；连续导航测试还遇到事件循环未空闲、AX 查询超时、应用启动/终止超时，不能据此断言根因是产品还是模拟器。
- 外观收缩设置使用单个原生 SwiftUI Toggle 列表行，系统标签、点击与无障碍语义统一；UI 测试点击开关实际尾部控件、验证切换与恢复、三级隐藏、返回及冷启动后持久保存。二三级隐藏检测改为一次查询集合，不删除断言。
- Actions 以 main 的 `PlayLog iOS unified validation` 手动入口为主：共享回归后按 7 个独立 macOS/Xcode 26.3 runner 作业运行全量单元、3 组导航、3 组视觉测试；每组独立日志/xcresult，最多 3 组并行，任何失效都阻断候选。Python 验证计划覆盖每个 UI 测试恰好一次；证据必须包含对应通过记录。历史开源分支触发仅验证；默认不生成 IPA，显式选择 `build_candidate` 且所有组成功才打包。main 的 IPA 同样校验实际 arm64 和未签名/ad-hoc 状态。
- 合并候选的必要源码按远端 blob 重建后，执行 `python verify_source.py --integration --recorder --performance` 退出码 0；135 项 Python、30 个 Node 脚本、DST、JS 语法、实际 Linux 记录器、HTTP 同步/恢复及性能基准通过；YAML/Bash 语法与 16 个 UI 测试无遗漏/重复验证通过。使用第四轮实际测试结果复测门槛，未通过的根页/记录与视觉组均正确拒绝。
- 尚未实际运行本轮 macOS/XCTest/视觉或真机，未生成 IPA、未正式发行。当前优先完成同 SHA 测试、再逐项实测 Steam 国区读取、Epic 自动匹配、真实成就与 GOG，未知值不伪造。不需要新增截图；待有新候选时按实机清单提供脱敏结果。

## 2026-12-23 · 三分支源代码整合 / 第四轮 iOS 实际结果

- 用户明确批准只将新 Agent（PR #7，bdd383f）、目录整理（PR #8，a36db44）、iOS V4（efee4cc）源码汇入默认 main。保持两个独立项目、全部历史分支和旧产物；不正式 Release、不新建安装包。诊断分支不作为产品源码合并。
- [第四轮 iOS #51332880150](https://github.com/Darkspace-As/PlayLog/actions/runs/51332880150)：共享源回归、Xcode 26.3 编译及 **63 项 XCTest 单元测试全通过**。账号/收藏、外观三级和库筛选、足迹日历/日期选择、发现搜索、库工具栏、原生返回手势通过；足迹此前闪退场景本次通过。收缩开关未改变、根页查询超时、若干应用启动/终止超时，导航作业仍失败；视觉证据作业被取消，未生成 V4 IPA，不能当完整测试或真机通过。
- 合并基线 f428792，目录移动后 V4 新增文档/测试同步至 docs/ 与 tests/，iOS/Android/Web 源码及根运行/打包路径保留；新 Agent 仅 A0 文档骨架，仍无实现或独立可执行文件。下一轮以实际 main HEAD 继续；[Agent 合同](../../agent/CONTRACT.md) 为待协商提案。
- 合并候选所需源码按远端 blob 重建后执行 `python verify_source.py --integration --recorder --performance`，退出码 0；132 项 Python、30 个 Node 脚本、DST、JS 语法、实际 Linux 记录器、HTTP 同步/恢复集成与性能基准通过。此为共享源码回归，不是合并提交的 Xcode、完整浏览器或真机验收。
- 真实账号、完整视觉、真机、签名升级与发行仍待验收。历史章节所写的旧工作分支、路径和当时的授权仅供追溯。

## V4-08 · 第三轮实际失败与第四轮修复（2026-12-23）

- [第三轮 #51319867735](https://github.com/Darkspace-As/PlayLog/actions/runs/51319867735) 源码 61fe627：共享回归、Xcode 26.3 原生编译与 62 项 iOS 单元测试成功；导航测试失败，25 分钟步骤超时，未启动 device，未生成 V4 IPA。
- 实际 xcresult 录像确认点击足迹后应用意外退出到系统主屏幕；两次复现。报告没有崩溃堆栈，尚不能确定根因。将 List 内嵌日期选择器与 LazyVGrid 重构为稳定的周行日历、原生独立日期选择弹层、明确的前后月份，并测试闰年、周对齐与边界；保留当天统计及下钻。
- 账号、外观和搜索控件在录像中可见，但原有 AX 复合谓词短超时或错误命中元素；改为实际控件点击、等待目标页面、检查根栏选中并验证多级隐藏。记录时间/手动展开改成明确可点击控件；收缩开关使用单独可访问的原生 Switch，并等待变化和恢复。既有断言不删除；新增月份与日期弹层交互回归。
- 八配色截图测试真实超过三分钟。导航与三项视觉证据分步、单项合理时限、独立报告；所有测试仍是同 SHA 必过门槛，新增合成应用崩溃报告附件。固定 Xcode 26.3，保持共享布局、五栏/二三级隐藏、原记录和其他平台不变。
- 本轮 Linux 可做 YAML/Bash、源码和测试覆盖审阅；新版本的原生编译、61fe627 已复现崩溃是否消失、全部 XCTest、实际视觉和真实平台/真机仍需远端与本人确认。候选未签名，未正式 Release，不合并 main。

## 2026-12-23 · V4-07 全仓 iOS 复查与隔离验证
- 以 V4-06 373bd0b 续接，核对 main f428792、可见性公开、审阅分支无同 SHA 验证运行。核对 iOS 源码、测试、工作流、文档对象；保留本地旧修改。
- 游戏库：兼容旧布局偏好，菜单与设置统一自动/列表/网格/平台树；跨平台同名账号按平台与别名精确选择，账号选项在后台查询中生成，真实场次计数排除零时长笔记。匹配资料刷新请求票据与档案隔离，失败保存最近同档案索引。Steam 活动校验账号/商品/重复及累计分钟范围。
- 成就：异常或重复快照拒绝，保持真实未知；0 解锁时间不显示 1970。收藏：同档案请求票据，切换档案不展示旧收藏和提醒；共用受限公开封面缓存，已读按钮明确全部地区。主题例图圆角统一。
- 增补 XCTest 数据边界与 UI 测试附件（五根页与账号二级、六预设和八配色），保留原真机门槛。实际 Linux Node account.test.js / account-recovery.test.js 均通过；YAML 解析与差异检查通过，未执行本地 Swift/Xcode。
- V4 分支推送触发独立 unified validation：shared-source + iPhone iOS 26 契约、编译、单元与导航；旧 release/device-preview 排除该分支，不生成 IPA、不正式发版。待远端实际运行结果，V4-08 不提前启动。

- 实际验证：[V4-07 Actions #51313141023](https://github.com/Darkspace-As/PlayLog/actions/runs/51313141023) 针对源码 `fda819b9d4c68b371db9cb3d4468dc06dfc3ebc2`。shared-source 全部通过，132 项 Python、30 个 Node 脚本、DST、真实 Linux 记录器及 HTTP/恢复集成通过；1 万条合成记录年报中位数 63.68 ms（Web/Node 基准，不代表 iPhone 性能）。iPhone Xcode 26.3、Swift Foundation 契约和 iOS 26 模拟器选择已通过，原生编译及 XCTest/截图待最终结果。未生成 IPA；下一轮从此运行核实实际结果再决定 V4-08。

- 19:10 CST：上次 [原生验证](https://github.com/Darkspace-As/PlayLog/actions/runs/51313141023) 的编译失败（PlayerJournal.swift:636，catch 隐式 error 遮蔽 UI 状态变量）。仅将成就中心状态改名为 refreshError，保持失败时保留旧数据的行为，重新启动相同原生门槛。上次共享回归通过，XCTest 未运行；未发布。

- 19:13 CST：修复提交 6587b1a（[第二轮原生与共享验证 #51317703806](https://github.com/Darkspace-As/PlayLog/actions/runs/51317703806)），共享回归再次通过，原生编译中。新增独立 V4 gated iOS IPA candidate 工作流，固定检验 run ID、workflow ID、源码 SHA、成功的 shared-source / iPhone 单元和导航步骤及三个结果附件；失败、取消、缺附件、超时或 SHA 不符均阻断打包。门控脚本用六类本地合成响应测试通过，YAML/bash 语法通过。门控通过后仅用 Xcode 26.3/arm64 编译该精确源码，核验版本、Build、Bundle ID、签名状态、IPA 结构、SHA256，上传候选 ZIP；保留 0.4 Build 9 不变，不正式发布、不构建其他端、不改 main。此工作流提交只变更 CI 和记录，实际源仍是 6587b1a。真实设备与逐图视觉验收仍待进行。

- [V4-08 自动门控候选 #51318347282](https://github.com/Darkspace-As/PlayLog/actions/runs/51318347282) 已实际启动（门控 job 正在运行，设备编译尚未开始）；CI 配置提交 f72d88c，验证目标仍为 6587b1a。后续先读原生结果，再检查候选任务与产物附件；如任何原生测试失败，门控将拒绝并跳过设备作业。

- 19:21 CST：第二轮 [#51317703806](https://github.com/Darkspace-As/PlayLog/actions/runs/51317703806) 的 shared-source 和 Swift 契约成功，但 Library.swift 519、562 两处类型缺少 layout 环境属性，原生编译失败。上次成就 error 遮蔽没有再出现。补齐 SteamPlatformActivityCard / AccountProgressList 的同一 @Environment 布局（不硬编码圆角）；复查其他 layout/palette 访问和 catch 状态。上一轮 [独立门控 #51318347282](https://github.com/Darkspace-As/PlayLog/actions/runs/51318347282) 按设计拒绝打包。现在统一验证工作流直接通过 needs=[shared-source,iphone] 和 success() 后调用原有独立 device job，V4 仅有 simulator_validated=true 才可运行；验证/打包同 SHA，原生结果附件存在检查，macOS 26/Xcode 26.3 与 IPA 签名状态核验。保留旧门控记录，无额外触发、无正式发行。不改 Build 9 或 main。

- [第三轮统一验证与条件候选 #51319867735](https://github.com/Darkspace-As/PlayLog/actions/runs/51319867735)，固定源码 61fe627。shared-source 已通过；iPhone 原生仍运行，device 必须等待共享和原生均 success 才开始。完整 IPA 尚未生成，不称验收通过。

## 2026-12-23 · V4-05 / V4-06 档案、设置与来源
- 继承 V4-04 7865339；足迹按记录区间与已知入库日期分组、每区最多三条、今日/当天独立详情。手动成就标签与真实已同步近期解锁分离，未推算实际启动/解锁时间。
- 成就中心分成 Steam 快照、账号已知进度、个人里程碑，按真实账号版本统计；完整 Steam 列表需已有对应身份与服务器。跨平台成就总数不合并推断。
- 库内直接筛选、布局菜单及平台树，列表/封面统一边距圆角；设备平台统计以实际记录时长和入库账号版本计数，不把导入当作设备。
- 删除我的七天独立行，保留小程序；设备移到设置前；收藏/提醒地区置顶；导入来源增加独立详情、自填地区和真实 lastImport；普通说明移至帮助。原备份/恢复/凭据与冲突机制不修改。
- 新增单元及原生导航用例，Linux 仅静态核对与基线对象比对；Swift/XCTest、真实平台和真机仍待 V4-07。未构建、未发布、未改 main。

## 2026-12-23 · V4-04 核心页面与公共成就
- 首页：共享标题/圆角，真实游玩倒序前三条，更多进入下级清单；不改变原始场次。账号游戏详情同样将完整游玩清单独立。
- 发现：双列默认、原布局预设和动态字号降级保留；真实价格/折扣单独区块，商店标签仅解析明确返回的已知 ID；未知显示未获取，不编造价格或历史低价。固定已选择地区打开详情，关注在线请求 25 秒超时状态。
- 搜索：清除/空白词不请求商店榜单，不展示旧结果；筛选位于搜索框下，直接菜单；22 秒期限、停止、重试、分页票据校验。
- 详情：Steam 商店、游戏库、账号游戏详情复用共享面板、等宽指标、圆角和下级导航；公共目录入口按 App ID 读取 Steam 社区可见名称、说明、图标和全球解锁率，非个人成就。界面无权时保留未知与官方页面跳转。参考 [Steamworks Web API](https://partner.steamgames.com/doc/webapi/ISteamUserStats) 私有成就鉴权范围与 [ScummVM 社区解析参考](https://lists.scummvm.org/pipermail/scummvm-git-logs/2024-April/105251.html)；未验证实际网页读取。
- Epic 匹配名在游戏库中按严格账号/商品键显示、可用原名或中文查找，不改会话、平台、原始产品身份或用户自定义分组名。
- Python 源码不变量与合成正则交叉检查、git diff --check 通过；新增 ios-search-contract Swift 和 TodayTests/NavigationUITests 待 macOS；Linux 无 Swift/Xcode，未运行实际画面，不发布。

## 2026-12-23 · V4-03 平台读取与 Epic 匹配
- Steam：不依赖固定 CSS 类名的可信图片 App ID + 单游戏容器回退；无进展即截止，零项返回未识别，历史记录不清空；登录页自动尝试次数受限。含 600 条合成虚拟滚动、跨来源、混合容器、零进展测试。
- Epic：账号总览移除自动资料任务；详情页内按原身份匹配、暂停/继续及重试，原生封面和 Steam 资料不再互相阻塞；新增可选 Steam 公共名称，账号内双语搜索及原始商品身份保持；缺封面优先原生或同 App ID 竖图地址。未把公共成就当个人完成。
- GOG：明确限于购买库页面，拒绝首页/设置读取，保留账号独立持久 WebKit 存储。
- 实际执行 node account.test.js、node account-recovery.test.js 通过；新增 Swift 契约及 ProfileTests 待 macOS；没有真实账户、Xcode、IPA 或实际图片命中率证据。后续 V4-04。

## 2026-12-23 · V4-02 原生栈与 Liquid Glass 底栏
- 接续 40cc25e；main 仍 f428792，未覆盖本地旧工作。以用户截图的账号详情/游戏详情/收藏及此前导航失败为回归对象。
- 五根页面分别采用 PlayLogRootStack 的 NavigationPath；所有根级入口（含 Today 报告/组件/同步/设备、Discover 游戏/搜索/收藏、Library 游戏/筛选/版本/收藏夹、Mine 管理/收藏/账号卡片/设置等）转值式首次路由；子页面沿用原生 push、返回和 modal，路径清空才恢复可见。根路径使用临时 view factory、不保存路线或账户资料；避免将直接深层 NavigationLink 混作根级路线。Apple 公共 toolbarVisibility（旧 SDK 兼容 toolbar）及原生 tabBarMinimizeBehavior，未使用私有 API 或手绘底栏。
- 外观与主题新增 iOS 26 iPhone “滚动时收缩悬浮栏”本机偏好，默认 false，五栏顺序、主题、存储均保留。Apple 官方说明：https://developer.apple.com/documentation/swiftui/tabbarminimizebehavior 与 https://developer.apple.com/documentation/swiftui/view/toolbarvisibility(_:for:)。
- 新增路由身份/根层可见策略 XCTest，补充账号/收藏、深层返回手势、收缩开关、账号管理的 XCUITest。修订 V4 分支手动统一验证只运行 iphone 模拟器，不进入 shared-source/设备打包；未触发任何 Actions 或 Release，其他端不修改。
- 仅 Linux 静态路由覆盖、YAML 和差异检查，未能运行 Swift/Xcode，原生 Liquid Glass 可见性、手势、开关持久、所有深层路径仍待模拟器和真机验收。

## 2026-12-23 · V4-01 第一批共享 UI 源码

- GitHub main f428792（已合并 PR #6）；仓库 public，默认 main，创建 V4 独立审阅分支。发现本地 master 为旧快照且有未提交工作，未改动；直接从固定远端提交取本阶段源码。
- 新增 PlayLogUI 空间令牌与连续圆角规范；六布局八配色保持；共享卡片、List 模块边距、等宽等高指标布局；今日周卡由直角改为圆角，移除“轻点记录”并改成真实操作；账号摘要图及轨道采用共享空间与原生对齐；保留所有现有数据/授权路径。
- 新增 TodayTests 几何约束断言；本轮仅静态源码/差异检查。Linux 无 Xcode/Swift，XCTest、原生导航及视觉未执行；当前还不能保证真机效果，不构建、不发行，后续先做 V4-02。

## 2026-12-23 · LAYOUT-01 仓库分类整理（独立审阅）

- 用户授权在不影响进行中的 iOS 构建前提下重整目录和 README。基线 main f428792；开工时 iOS 工作分支 fix/ios-v4-ui-foundation 的 efee4cc（完整 SHA 见目录指南）仍运行。独立 chore/repository-layout，不改或取消现有 CI，不合并、不 Build/Release。Agent PR #7 保持独立。
- 实际移动 85 个根文件，整理后根目录 50 项（旧 134）。文档归档、tests/python、tests/javascript、tests/integration，更新链接、导入与统一测试入口。既有 iOS/Android/Web/Swift 合同/根 Python 运行模块/打包配置及 workflows 保持。
- 验证前后分别 132 Python+30 Node；整理后 Linux recorder、实际 HTTP 恢复演练、合成性能、DST/JS 语法均通过。本环境未做 Xcode/真实 Chromium 或 Windows/iPhone 真机、签名、打包与发行。
- 路径映射、合并门槛与后续迁移见 [目录整理指南](REPOSITORY_LAYOUT.md)。合并前与移动端工作对话协调，不覆盖其新计划和测试。

## 2026-12-23 · S0 全面开发基线

- GitHub 与本地核对完成。`main f5d275a`，候选 `5856875` 超前 23 个提交，完整包含 `ec9ed7f` 的 14 个。8 个分支、3 个已合并 PR、3 个标签、150 个可达提交，#2 和 #5 开放。看板登记 S0–S8、工作组、依赖和验收标准。
- [设备构建](https://github.com/Darkspace-As/PlayLog/actions/runs/51171377030) 已成功。实际下载校验了 `5856875` 的 Build 9、arm64、iOS SDK 26.2、最低 iOS 17、bundle ID 和 SHA-256 `b1146c189fd43b64ac60034c341d368530545dc69e25e67dcf35086653072ab1`。iOS Release 仍为 Build 7。
- [模拟器验证](https://github.com/Darkspace-As/PlayLog/actions/runs/51171376917) 的 Swift 契约、测试编译和 54 项单元测试通过。导航日志记录五个二级页面仍报告可点底栏、根标签在立即断言时不可点击、Switch 手动录入行不可点击及一次启动超时。旧 `record.choice` 失败在本次运行被前序页面断言阻断，等待下一次实际回归。在隔离工作树推进导航、CI 调度和 Windows SQLite 文件占用。

- Windows 现有工具为 Git 2.56.1、Python 3.12/3.13、Node 24 和 Chrome。测试使用 Python 3.12 隔离环境，按 `requirements.txt` 安装 psutil，Chrome smoke 使用 Playwright 1.56.1。复现入口为 `python -m unittest discover -p "test*.py"`、`python verify_source.py --integration --performance --browser`；`--recorder` 的隔离实进程测试在 Linux 运行。浏览器环境设置 `NODE_PATH` 和 `CHROMIUM_PATH`，其余工具保持仓库现有版本。Windows 没有 Xcode。
- 本轮基线通过 30 个 Node 脚本、DST、Web 语法和性能、Android 互传；Chrome 实际通过离线六平台 DOM、三宽六布局、八配色深浅色、双标签锁及 Service Worker 升级。
- Windows 实网用现有 `store_catalog.browse` 请求 Steam CN、JP、US 精选，各返回热销 10、特惠 10、新品 30、即将推出 10 条，回包耗时约 0.78–2.02 秒。该次采样验证公共商店后端路径；iOS 显示、切区、指标内容与真实授权仍按独立场景验证。
- 下一批源码审查定位账号三段写入确认的恢复缺口、外部图片加载路径与统一加载器的策略差异，以及 Files 外发文件写入和回执持久化之间的窗口。已纳入 S1–S3 可复现任务。项目当前没有 CloudKit 容器或 entitlement，现有 iCloud Drive 通过用户选择的 Files 目录访问。
- `33bc967` 为短期 SQLite 连接补充事务结束后的显式关闭，覆盖服务端、记录器、设备授权、游戏分组、市场提醒及相关测试。Windows 132 项 Python 全通过，无临时文件清理异常；30 个 Node 脚本、HTTP/备份恢复、离线队列与性能测试通过。
- `6966683` 去除旧审阅分支的自动发布入口，合并统一模拟器与设备构建的校验逻辑。候选分支与 main 支持显式触发，保留版本、SDK、来源和签名状态。候选验证包含 Linux 共享回归与真实记录器冒烟，不打包其他平台。全工作流通过 actionlint 1.7.12。
- 本轮依赖初查：psutil 7.2.2（BSD-3-Clause）为 Python 运行依赖，Playwright 1.56.1（Apache-2.0）用于浏览器测试，XcodeGen 2.46.0（MIT）用于生成工程。OSV 按已安装版本查询 psutil、playwright 与 playwright-core，当前未返回匹配告警。XcodeGen 保留上游固定二进制与 SHA-256 检查。[psutil](https://pypi.org/project/psutil/7.2.2/) · [Playwright](https://github.com/microsoft/playwright) · [XcodeGen](https://github.com/yonaskolb/XcodeGen/releases/tag/2.46.0) · [OSV](https://osv.dev/)
- 草稿 [PR #6](https://github.com/Darkspace-As/PlayLog/pull/6) 从统一体验分支进入审查。候选 `f859c17` 的 [同 SHA 验证](https://github.com/Darkspace-As/PlayLog/actions/runs/51247406122) 保留 Linux 共享回归与隔离实进程结果，Swift 契约、iOS 26 测试目标和 [54 项单元测试](https://github.com/Darkspace-As/PlayLog/actions/runs/51247406122/artifacts/17628410419) 均通过。
- S1 的 `4b47cc3`、S2 的 `3926bc0` 与 S3 的 `433d5e8` 各自在本地工作分支，已执行静态检查并添加 XCTest，未纳入 S0 候选。三项分别处理自动入库回执写失败后的旧字段重放、外部 HTTPS 封面的有界下载与降采样、目录外发在跨存储写入中断时的摘要恢复。
- 阶段收尾只同步文档，原生验证继续对应 `f859c17`。本次快照中导航测试仍在执行，新设备 IPA 尚待该门槛。正式分支仍为 `f5d275a`，PR #6 保持草稿，公开预发行仍为 Build 7；后续合并取决于导航结果、真机、账号和签名验收。

## 2026-12-23 · Windows 接续 iOS 验证

- 核对远端 `main f5d275a`、已合并的 PR #4 与开放的 #2、#5。从包含最新统一界面的 `fix/ios-unified-experience ad4587a` 继续。前序 [Build 9](https://github.com/Darkspace-As/PlayLog/actions/runs/51138492403) 的设备包、Swift 契约与 54 项单元测试通过，导航 8 项中 2 项失败，预发布跳过。
- 最新两次 [模拟器](https://github.com/Darkspace-As/PlayLog/actions/runs/51151069979) 与 [设备](https://github.com/Darkspace-As/PlayLog/actions/runs/51153510502) 作业均未获 macOS ARM runner，检查注释注明容量限制。将独立设备编译转到 macOS 15 Intel 并继续交叉编译 arm64，模拟器验证转到 macOS 26 Intel。保留 Xcode 26.3 和 iOS 26 SDK，并在模拟器编译前使用既有 Android 脚本再生成互传夹具。
- 本地使用 Python 3.12 隔离环境、psutil 和 Node 24。工作流结构及 Android 互传夹具生成通过。原生 Windows 的基线 Python 测试运行 132 项，27 项出现 SQLite 临时文件清理的 WinError 32；主分支也可复现。原生 iOS 编译与 XCTest 由 Actions 执行。

## 2026-12-23 · 独立 iOS 设备候选
- 经明确授权，设备 IPA 与模拟器验收独立执行：固定 Xcode 26.3/iOS 26 SDK，Swift Foundation 契约通过后直接编译 arm64 unsigned IPA，保留 bundle ID、Build 9、资源及 ZIP/SHA-256 检查。产物明确标记未执行单元和导航 UI 测试，不签名、不发行、不合并。
- 触发提交 57df166；[设备候选运行 51153510502](https://github.com/Darkspace-As/PlayLog/actions/runs/51153510502)，原模拟器验证 #51151069979 保留。启动时尚未分配 runner，未生成 IPA。

## 2026-12-23 · iOS 整改候选构建
- 已授权仅构建 iOS 候选安装包，禁止 Release、合并与其他平台。源码基线 bbd90ba，触发提交 fec6687，运行 [51149717522](https://github.com/Darkspace-As/PlayLog/actions/runs/51149717522)。
- 首次运行已确认 Xcode 26.3 / iOS 26.2 SDK、固定 XcodeGen 与 Swift Foundation 契约通过；iPhone 17 Pro 模拟器在 Waiting on BackBoard 卡住，5 分钟启动超时。编译、单元/导航测试与 IPA 全部跳过。
- 修复提交 352365b：改用 macOS 26，明确选择 iOS 26.2 可用 iPhone，先编译测试目标，交由 xcodebuild 管理测试时启动；保留全部测试门槛，无 Release。第二次运行 [51151069979](https://github.com/Darkspace-As/PlayLog/actions/runs/51151069979)。真实账号及真机待验收。

## 2026-12-23 · iOS 重整 R2–R5 首批源码
- 接续 R1 1347a3f，增加 Steam 公开页/登录状态分类和有限 SPA 重试，Epic 合规原生图优先回退，发现页隔离缓存/超时/同区榜单回退，补充深层页面导航修饰器。
- iOS 独立手动验证固定 Xcode 26.3、iOS 26，所有测试通过才生成候选 IPA；只读权限，无自动发布。静态检查通过，Swift 及真机未运行。详见 IOS_REDESIGN_PLAN.md。

## 2026-12-23 · iOS 重整 R0/R1
- Build 9 运行 51138492403：Xcode 16.4，设备 IPA 与单元测试通过；导航测试中的记录选择、手动 Switch 录入失败，Release 跳过。
- 创建审阅分支 fix/ios-unified-experience，以 ec9ed7f 为基线，不合并、不发布。原生玻璃导航合同、统一页面修饰器、账号详情/管理分层与帮助页、独立来源更新保护、记录选择新鲜度和导航测试已进入源码。详情见 IOS_REDESIGN_PLAN.md。
- 当前仅源码及静态检查，真实 Apple Liquid Glass 与实际账号仍待验证。


## 2026-12-23 · iOS Build 9 发布准备

用户批准苹果端优先；上次 P4 iOS 任务取消、无编译步骤。独立 iOS 发布流程先设备编译、校验 bundle/版本/arm64/ZIP/SHA256，上传 IPA，随后原生测试，成功才发布预发行。版本号由 8 升为 9，bundle ID 与资料格式保持。其他端不构建，真实设备和账号仍待验收。
- 本地首轮发现旧跨平台汇总器强制 iOS 与 Android 构建号相同；改为分别记录构建号，仍保留归档/数量/哈希/来源核验，不提升 Android 版本。
- 实际 Mac [51129414924](https://github.com/Darkspace-As/PlayLog/actions/runs/51129414924) 已执行 iPhoneOS Release 编译，失败于 PendingJournal.update 的非 throwing 闭包和 PlayerJournal catch 中 error 遮蔽；改为 throwing 闭包（抛出不保存半成品）及 self.error，新增原生回归。
- [51129996947 首次尝试](https://github.com/Darkspace-As/PlayLog/actions/runs/51129996947/attempts/1) 页面明确标注 hosted runner 多次未分配、macOS arm64 容量受限及 GitHub internal server error，未运行编译；先重试，再改用官方 macos-15-intel 队列，设备 SDK 显式 ARCHS=arm64，仍验证 iphoneos/arm64/哈希，模拟器使用宿主架构，不跳过测试。
- Intel [51137332867](https://github.com/Darkspace-As/PlayLog/actions/runs/51137332867) 成功分配、检出及检查 Xcode，但 Homebrew XcodeGen 安装持续数分钟无步骤完成；改为缺失时直接下载官方固定 2.46.0 预编译包，核对独立公开 SHA-256 后才运行，限定安装耗时。

## 2026-12-23 · P4.5 全部配色和模糊实际渲染回归

- 扩展 Chromium 界面验收：320/390/1120px 下分别操作 8 种配色 × 浅色/深色，每个实际按钮选中、CSS 变量唯一且无横向溢出；同时验证可见底部导航启用 blur 与关闭后的 computed backdrop-filter。保留全部既有六布局、隔离、离线及升级验证。[扩展 Chromium 51124929249](https://github.com/Darkspace-As/PlayLog/actions/runs/51124929249)（00f7f6a）真实执行全部通过；Mac 受限模拟器 51123152845 截至 01:37 CST 仍排队，无原生执行结果。

## 2026-12-23 · P4 Web 与共享数据回归通过

- 5a2fb92 的 [隔离 Chromium 51123497384](https://github.com/Darkspace-As/PlayLog/actions/runs/51123497384) 实际全部通过：六平台离线 DOM／分页／图片／登录状态，320、390、1120 像素六布局，偏好与记录隔离，真实两页 Web Locks，Service Worker 控制、离线及合成下一代升级保留记录；不能推断私人平台登录通过。
- 同一提交本地完整 verify_source.py --integration --recorder --performance 返回 0：132 Python、30 Node、万条模型统计、时间/进程/实际 HTTP 双客户端冲突、回执、恢复和设备令牌撤销。新增 GOG 真实回环 HTTP 第二页中断用例通过。
- 整理 IOS_ACCEPTANCE.md 的 P4 六平台、双设备及小屏/平板/辅助功能验收清单。iPhone 模拟器任务仍排队，尚无原生测试结果、分发包或发布。

## 2026-12-23 · P4 第一轮浏览器回归与分页容错

- 首轮 [Chromium 51123152630](https://github.com/Darkspace-As/PlayLog/actions/runs/51123152630) 实际执行，断言失败：P2 改为保留 GOG 扩展名为空的原始封面 URL，旧真实 DOM 夹具仍期待直接附加 .jpg。核对 AccountRead.js、ArtworkCache.swift 及既有 VM/原生回归；修正真实 DOM 预期，仍严格检查原始 URL，备用 .jpg 由现有加载器处理。
- 新增实际回环 HTTP GOG 刷新回归：第二页模拟断网，已导入的游戏、时长、来源回执均不变，新游戏不提前写入；完整重试后保存新数据，区分零分钟和未知。
- 070dc57 的独立 [iPhone 模拟器](https://github.com/Darkspace-As/PlayLog/actions/runs/51123152845) 已触发。首次本地全量回归 131 Python、30 Node、HTTP 联合/记录器/性能全部通过。

## 2026-12-23 · P4 受限验收启动

- 用户明确要求根据 P3 完成报告继续 P4。远端 5ad6ff8 与 fix/p0-p1-quality 一致，相比 main f5d275a 超前 4 个提交、落后 0。逐个核对 72 个差异文件的 blob 哈希并同步源码。
- 独立 p4-simulator.yml 分阶段执行 Swift 契约、设备启动、测试编译、XCTest 单元和导航测试；分别上传编译日志、单元与 UI 测试报告，设置步骤和测试超时，避免等待上一轮单个长任务。Chromium 允许 P4 分支运行离线 DOM 与实际渲染。两者仅测试，不构建分发包。
- 本轮不合并、不打包、不发布，真实账号、设备、签名与完整周目目标仍待验。

## 2026-12-23 · P3 核心源码收尾

- 从 `8e03c01` 接续。Steam 公开玩家与 GOG 一样直接更新，网页 Steam 登录的入口保留，GOG 不混合无身份对应的私有购买库；覆盖页新增最近成功读取数量及时间，失败重试单账号隔离。
- 个人档案新增可选历史字段 pastCompletions，最多 100 项历史日期：再次开玩保留已完成日期，修改当前日期不是新一轮，年度和里程碑按次数展示，不产生游玩事件。服务器通过原有 revision CAS 合并旧客户端省略的历史；旧 v1 JSON 可读，新版导出跨端保真。iOS 个人缓存损坏先停止写，校验保存回执；Android 无配对文件仍以新增为主，个人档案差异保留本机并计数。
- iOS 同步记录增加二级字段比较，只读取已验证的 confirmedRows；Web 409 响应不会当成历史，重载重新读取保护历史用于比较，保留原队列与服务器版本。另存独立场次有统计影响警示；不自动覆盖冲突、不传播删除。配对文件仍仅给出冲突清单。
- 验证命令：`python verify_source.py --integration --recorder --performance`、`node android/transfer.test.js`、`git diff --check`。覆盖 131 Python 项、30 Node 脚本，跨轮日期、旧客户端、revision 冲突、无效日期、超限、Web 冲突重载、Android 保真/不覆盖。两项新增 XCTest 待 Xcode。实机、真实平台和真实浏览器尚未执行；当前 Chromium 启动器报实际二进制缺失，Swift/Xcode 不存在。Web v34 统一代次。未 Build、Release 或 main 合并、未改变正式版本和六布局八配色。
- 下一步 P4 依授权安排模拟器测试、真实账号和设备验收。不使用用户密码、验证码或未授权接口。Issue #2 保持开放。

## 2026-12-23 · P2/P3 六平台导入优先

- 基线 `addf9e5`，用户要求 GOG 参考公开库站、先完善六个平台。GOG 匿名直读、分母/分页/重复/玩家身份检查、已提供分钟与未知区分；保留已存在的网页登录购买库，已有 GOG 购买账号可显式关联同一公开玩家。服务器新增独立来源回执和事务写入，身份不一致/档案历史变化拒绝写入，旧标题与封面保持；iOS 云端和 Web 提供独立添加及刷新。Android 文件可选玩家标识兼容与冲突保护。Web 壳统一升级至 v33。
- Steam 无已知总量时尝试收集滚动项；PSN 仅跟随同域同玩家显式连续页；PSN/Xbox 填 ID 一步打开并自动入库实际可见项，Switch 缺可靠玩家 ID 仍需确认。账号资料、能力范围和缺数据分层，六布局八配色不变。
- 参考 [GOG 库速览](https://gog.bot.cd/) 与 [IRI GOG 解析](https://github.com/graynk/iri/blob/main/lib/iri/integrations/gog/client.ex)；独立实现，无第三方登录代理、无代码许可证引入。不伪造 Epic/主机时长、成就与拥有权，不自动访问私人库；手机商店后置。
- 回归：129 Python（新增 7 个 GOG 测试，包括 HTTP 档案校验、原子回执、600 项、不同玩家/重复页/失败）、30 Node 脚本及 DST/JS 语法、独立 HTTP 联合恢复、真实 Linux recorder、性能、Android transfer 均通过。Web 测试包含新 GOG 页与账号源、过期响应、缓存代次。新增 4 项 iOS XCTest 未执行。当前无 Swift/Xcode，实际 Chromium 二进制缺失，公开 GOG JSON 实网在检索环境不可达，未使用任何真实私人账号。未 Build、Release、合并；Issue #2 不关闭。
- 下一步：明确授权受限模拟器测试；六平台本人账号真实数量/时长/图片与账号隔离，服务器部署/双机原签名升级。GOG 估值/价格、其他平台完整私有数据与原生 Android 网络读取待单独推进；1.0 发布前仍需实测。

## 2026-12-22 · P2 源码精修与模拟器测试路径

- 基线远端 fix/p0-p1-quality 18c285e，main f5d275a。重排外观三级页面，主题配色和显示/材质独立，原 AppStorage 偏好和六布局八配色保持；顶部、底部固定操作区遵守模糊开关与降低透明度，无新版本数据迁移。
- 库筛选进入原生二级，区分空库与筛选空结果，品牌标识复用于库/足迹；账号卡适配大字体。商店列表展示实际返回的 Steam 好评和年份，限制 review-summary 元素，去重折扣标识；DLC 离开页面停止继续发起旧请求。
- 日历统计以合并时段扫过日期边界（跨 DST）；首页/七天/年度快照在 worker 构建，拒绝旧输入；排行和库排序复用每个游戏的已知时长。图像按 384/768/1200 像素需求下采样，缓存按 URL+分辨率标识，保留公开缓存规则与错误回退。
- 本地 `python3 verify_source.py --integration --recorder --performance` 退出 0，122 Python/30 Node/记录器/HTTP 等通过；Android transfer 和静态清单重验通过，YAML 解析/Git diff 检查通过。新增 Swift DST/统计/缓存键及第三层 UI 导航测试未执行。无 Xcode/Swift 且 Chromium 二进制缺失，未做实机或公网上游账号验收。
- 为避免旧 iOS 长时间组合测试以及手动 dispatch 连带 portable 打包，release.yml 针对 fix/p0-p1-quality 使用独立受限时长 build-for-testing、unit、navigation 步骤和两个 XCResult；该分支排除 portable、预览包和设备 IPA。未触发工作流；需用户单独授权测试编译。不更新版本号、不合并、不发版。

## 2026-12-22 · P0/P1 源码整改

- 基线 main f5d275a，审阅分支 fix/p0-p1-quality。修复直角卡片、原生七天入口、空库也可选游戏、公共 Steam 搜索、自动分页、返回路径、废弃任务取消、图片回退、Switch 登录与导入来源无效按钮；原品牌资源、主题及用户存档保持。
- iOS 和网关接受真实 DLC 单品详情（搜索仍只列游戏/应用），保留本体 AppID、跨平台多人标签，并按确切 AppID 验证 Deck 兼容报告。Epic 重复订单保留已知字段，来源覆盖页不把未知变成零，不把 Steam 元数据当成 Epic 权益。公开搜索独立临时会话，不发送本机账号搜索词。
- 本地全量 `python3 verify_source.py --integration --recorder --performance` 返回 0：122 Python、30 Node、DST、JS 语法、真实 Linux 记录器、HTTP 复演和性能基准。Android transfer 脚本返回 0；新增网关 2 项测试及 Epic 订单夹具通过。Chromium 复测因二进制缺失在启动阶段失败。新增 Swift 与 UI 测试尚未运行；无新 Build/Release、无真实平台账号或物理设备验收。
- 不宣称彻底解决真机卡死或所有平台完整授权；#2 继续打开，详见 NEXT_WORK_PLAN 与 IOS_ACCEPTANCE。

## 2026-12-22 · 用户指示暂停构建，归并源码

- 最新指示：将当前产品修改通过 PR #4 归并默认分支 main，重写 README，暂不 Build 或发布。采用合并提交的 `[skip ci]`，避免合并自动启动新构建；不改变全局 Actions 或分支保护设置。
- 复查 CI：51069052192 的 Swift 契约、传输夹具和 Release 模拟器编译通过，iPhone 单元/导航测试取消；独立设备构建 51076191133 取消，暂无 Build 8 IPA。此前 Chromium、Android、本地回归已通过。
- README 改为简洁图文入口：实际早期模拟器预览、核心功能、Build 8 变更、历史安装表、平台接入边界及维护链接；旧包明确标为 Build 7。同步接手、计划与设备验收说明。合并不等于发布验收。

## 2026-12-22 · 独立 iPhoneOS 预览 Build

- 61e30d6 的 [iOS CI 51069052192](https://github.com/Darkspace-As/PlayLog/actions/runs/51069052192) 三个 Swift 契约、Android 传输夹具、Release 模拟器编译均通过；iPhone 单元和导航测试长时间未退出，后续真机包尚未开始。
- 按用户要求立即生成独立 Build 8，新增只读 `ios-device-review.yml` 审阅工作流，执行相同 iPhoneOS Release 编译、版本、资源、arm64、ZIP 和 SHA-256 核验，不依赖模拟器完成。生成的包明确为独立设备编译预览，并不等于完整模拟器、实机测试通过。
- 原测试任务保持运行，合并 main 的完整验证门槛不变。不自动发布 Release。

## 2026-12-22 · GitHub runner 已恢复，进入实际编译修复

- 用户主动将仓库公开。GitHub Actions 标准托管 runner 再次成功获分配；51064928900 第 2 次尝试的 Swift Session、Search、Ledger 契约及 Android 文件夹具生成全部成功。
- 首个实际 Xcode 编译失败：Accounts.swift:224:25，SwiftUI LoginSheet.body 类型推断超时。拆分网页阶段、读取汇总、确认动作、进度弹层及异步观察逻辑，保留既有登录与入库行为，重新触发审阅构建。
- 7397a14 的 [Chromium](https://github.com/Darkspace-As/PlayLog/actions/runs/51054349985) 与 [Android APK 和模拟器](https://github.com/Darkspace-As/PlayLog/actions/runs/51054349893) 已全部通过；61e30d6 的本地 120 Python、30 Node 与集成/记录器/性能再次通过，后续仅 iOS 与文档修改。最终需要核对最新候选和 main，未验证的 IPA 不对外宣称完成。

## 2026-12-22 · Build 8 · 独立 runner 排障与静态修复

- 不依赖网页登录，直接通过连接器复核 PR #4 的 7397a14。51054350119 第 2 次尝试的 157668254213 仍失败：runner_id=0、steps=[]、无产物。提交 Checks 列表显示两个错误注释，但当前连接器拒绝读取 annotations 正文；不能猜测其具体文字。
- 单独建立 ci/runner-diagnostic，提交 0a130bd，最小工作流 [51064536749](https://github.com/Darkspace-As/PlayLog/actions/runs/51064536749) 不 checkout、不安装、不编译，仅两台标准 GitHub-hosted runner 各执行 echo。macOS 15（157669120359）、Ubuntu 24.04（157669119876）均失败，runner_id=0、steps=[]。由此排除 PlayLog 源码、Xcode、第三方 Action 作为当前启动失败的直接原因。账户计费、额度或其他分配策略尚无注释原文证据；不调整支付、额度、仓库可见性或安全策略。诊断分支不合并。
- 独立代码复查定位一处静态编译缺陷：Accounts.refreshEpicCatalogue 之前误将账号绑定改为 contains，在进度字符串中仍引用 profile.alias。修复为 guard let profile=browsers.first(where:)；保留账号身份及版本校验，真实 Swift 编译仍待 runner 恢复。
- 重新执行 python3 verify_source.py --integration --recorder --performance，返回 0；Python 120 项、Node 30 个脚本、进程记录器、HTTP 同步恢复及性能基准再次通过。Swift 与真实浏览器仍未运行。
- 当前目标仍为最新 HEAD 完整验证后合并 main 并交付真实 IPA。先解决运行服务器分配，随后处理任何实际编译/测试日志；不循环重试已证实不能启动的任务，不将旧包冒充新包。

## 2026-12-22 · Build 8 整改与构建排障（进行中）

- 继续 [PR #4](https://github.com/Darkspace-As/PlayLog/pull/4)，前序源码提交 914c72e 后追加 CI 修订 af478cf：固定 macOS 15、记录 Xcode/Swift、保留 xcresult、审阅分支模拟器通过后构建 unsigned iphoneos arm64 IPA，验证 Build、资源、ZIP、SHA-256 和来源。
- GitHub Jobs API：旧 iOS 51049692847 各重试无 runner、无 steps；新 iOS 51053062010 和 Android 51053062131 同样在分配前失败。没有实际编译日志；已请求仓库所有者查看 Actions 页面的原始诊断。无法确认是账单、额度或其他策略。保持 PR 为 draft，不跳过门槛。
- 本地候选检查发现 iOS Build 8 与 Android Build 7 不一致；统一 Android versionCode 为 8，Python 120 项重新通过。
- Epic：唯一精确匹配保留标点、版本词；分页最多 3 页，未穷尽不假定唯一。每商品持久化检查点，24 小时冷却，优先未尝试项目，账号管理页前台每 60 秒续跑小批次，账号详情可暂停/继续，3 次连续失败停止。保留返回的 Steam 图片，不覆盖原封面、成就、时长或原始商品 ID；仅明确 Epic 商品链接/slug 才展示商店入口。
- DLC：删除概览重复的直接外跳卡，统一应用内三级导航；单个详情不可用时保留真实 ID 并继续其他项目。平台与账号版本页可打开明确的 Epic 链接。Android 文件传输新增目录 ID、商品类型和链接校验。
- 本地完整命令 python3 verify_source.py --integration --recorder --performance 返回 0：Python 120，Node 30 个脚本、JS 语法、真实进程记录器冒烟、环回 HTTP 集成及性能基准均通过；Android transfer 独立新增测试也通过。
- Swift 新增续跑、隔离、保真及严格匹配契约；JS 新增 URL 白名单、禁止猜测、跨端元数据；600 项合成 Steam 虚拟列表通过。Swift、模拟器、真实浏览器、iOS IPA 尚未执行当前提交的验证（Linux 本地无 Xcode/Swift、远端 runner 未获分配）。旧构建不能当作 Build 8。

## 2026-12-22 · 真机反馈第二轮（开发中）

- 基于 main 建立 `fix/ios-build7-quality`。修复今日列表样式、账号卡裁切风险、独立时间编辑及年度分享弹层。
- 登录读取后自动保存本次观察项；部分读取不删除已有项。Steam 现代卡片、列表滚动和中英文时长/成就识别增加回归用例。
- Epic 自动按唯一精确名称寻找公共 Steam 封面与资料，保留 Epic 商品 ID、账号、未知字段。无匹配不猜测，购买记录可能含非游戏商品。补图仅在打开账号页期间进行。
- 新增独立商店搜索、年份/类型/好评筛选、内部 DLC 和相似类型列表、本地新入库时间足迹。复验待记录，真实设备与平台仍未验收。


> 本文件是开发期间的滚动记录（北京时间 UTC+8）。每轮先记录计划与风险，再记录实际修改、测试、阻塞与下一步；不将模拟测试等同于真实设备验收。长期范围见 [ROADMAP.md](ROADMAP.md)，详细任务见 [PLAN.md](PLAN.md)，发布门槛见 [RELEASE_CHECKLIST.md](../../RELEASE_CHECKLIST.md)。

## 当前进度 · 2026-12-22 三项 P0

[审阅分支](https://github.com/Darkspace-As/PlayLog/tree/fix/ios-build7-feedback) 已完成三项 P0 源码及 P1 同步恢复、Android 选库。[iPhone 42 项单元、5 项界面](https://github.com/Darkspace-As/PlayLog/actions/runs/51029116227)、[隔离 Chromium](https://github.com/Darkspace-As/PlayLog/actions/runs/51028829464) 和 [Android 构建与模拟器](https://github.com/Darkspace-As/PlayLog/actions/runs/51028392796) 均已通过。后续按[执行计划](NEXT_WORK_PLAN.md)和[实机表](../mobile/IOS_ACCEPTANCE.md)验证真实账号和设备。最新一批细节位于本文末尾。

## 历史计划（0.4 源码候选）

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

- 用户批准按 NEXT_WORK_PLAN.md 的 R0–R2 开展，并明确把计划与进度写入仓库供另一位 AI 接手。新增 [AGENTS.md](../../AGENTS.md)、[AI_HANDOFF.md](AI_HANDOFF.md)，记录当前 PR 分支、模块定位、回归命令、禁止事项、待办与接手方法。
- 工作开始时 PR #1 HEAD 为 6554262，main 为 ea6b48c；本地取得的 Web/Python 源码与远端 blob SHA 比对，基线 111 Python / 17 Node 全绿，核对当前静态壳、单一同步与持久化入口。iOS 未在本环境完整检出及编译。
- 风险：同一浏览器多标签页共享 localStorage，但旧 app.js 各自持有档案快照；后提交的页面可能覆盖前一页数据。另需验证实际渲染、账号和跨设备。

### 2026-12-21 23:52 CST — R1 多页面保护与 R2 UI 规范

- Web 在载入档案和旧版迁移前申请同源排他 Web Lock；无法取得锁的页面显示暂停状态，不正常加载档案或同步。关闭/离开页面释放锁；BFCache 恢复需重新读取。
- 写入和受保护请求前检查原始快照，监听档案/连接相关 storage 事件；冲突暂停，拒绝陈旧快照覆盖，保留编辑窗口。浏览器不支持 Web Locks 时使用保守后备检查，但检查与写入不是原子操作，无法承诺完全避免同时写入；旧版客户端不遵循锁。已发出的网络请求仍可能在服务器完成，原有回执/历史保护继续适用。需要真实浏览器多页、旧缓存与更新并存、移动 PWA 实测。
- 新增 web-multitab.test.js：两独立 VM 上下文/共享存储及模拟锁，覆盖未获锁不迁移、排他、释放后接管、旧页面晚写拒绝、BFCache、无锁时检测陈旧快照和 storage 事件、锁请求拒绝。应用壳缓存版本 v19。
- R2 新增 [UI_SPEC.md](../architecture/UI_SPEC.md)，包括五页结构与一二级导航、今天/游戏库线框、设计 token、保留 6 布局 8 配色、状态与可访问性验收；首批 Web 同步 live region、导航和搜索可访问名称及键盘焦点样式。未重做五页、未执行真实视觉验收。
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

**2026-12-22 · 手机优先**　[移动预发布 v0.4.0-mobile.1](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-mobile.1) 已基于 853b804 发布。[工作流](https://github.com/Darkspace-As/PlayLog/actions/runs/50945890224) 验证 Android 本地 WebView APK 的临时 v3 签名、入口与资源，以及 iPhoneOS 未签名 IPA 的 arm64 与归档。下一步按优先级验证 Android 真机离线新增、重启与导出恢复，确定长期签名，再用 Apple 开发团队签名验证 iPhone 真机及 TestFlight。未经验证不得宣称真机通过。详见 [安装说明](../mobile/MOBILE.md)。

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
- 待实测范围包括六平台真实登录与完整数据、主机官方授权、iCloud 双机、第三方网盘、设备签名升级、低端机性能和公网服务。按 [实机表](../mobile/IOS_ACCEPTANCE.md) 保留脱敏结果。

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

### 2026-12-22 · 平台入口与「我的」图片

- 登录目标和账号合为同一个跳转参数，按平台与别名找回已有账号，回写还需匹配 UUID。账号预览底层仍按平台检查地址。Epic 核对页显示本轮真实条目与含图数量，订单列表不保证覆盖全部游戏。没有用户样本可确认具体缺项。
- 「我的」按当前已验证档案读取账号，读取失败单独重试；避免把 Steam 资料路径当昵称。顶部优先展示有图游戏。重试沿用成功缓存和进行中的请求，允许再次请求上次失败的地址。四份平台图标及来源见 [PLATFORM_MARKS.md](../../ios/PLATFORM_MARKS.md)，PSN、Xbox 沿用原图标。
- Node 两组平台样本与工程清单检查通过。新增 iOS 资源加载、同名账号跳转、封面优先级与失败重试测试。真实网页登录和图片仍待实机核对。

### 2026-12-22 · 自动分页与资源修正

- [第一批模拟器检查](https://github.com/Darkspace-As/PlayLog/actions/runs/50991767335) 20 项通过。万条样本生成版本索引并执行三次筛选约 0.54 秒，公开商品图片首选地址 18/18 解码成功。统计来自测试环境。
- [第二批资源检查](https://github.com/Darkspace-As/PlayLog/actions/runs/50992209331) 在资源编译时报缺少 AppIcon。将仓库已有 web/app-icon.svg 转为 1024 像素无透明通道的应用图标，随平台图标一起复测。
- 发现搜索与榜单距末尾四行、评测距末尾三行触发加载，末行另有兜底。按请求标识和游标去重。无新增或游标循环时停止，连续两页无筛选命中时暂停。失败保留结果并重试当前页，不改变账号读取与需用户确认的批量补图。

### 2026-12-22 · 三项 P0 联合推进，导航与小程序

- 已核对远端审阅分支 9cda711 和本地 12 个待提交文件。[上次模拟器检查](https://github.com/Darkspace-As/PlayLog/actions/runs/50992498580) 26 项通过，6 款公开游戏的 18 张 Steam 样例图可解码，非真实账号验收。
- 五个入口使用原生标签图标。今日摘要改用直角，外观和同步设置按类别进入子页，底栏随详情收起。四个内置小程序支持预览，保留链接和文件导入。安装后需单独启用、授权。
- 本批接入模拟器界面测试，覆盖游戏库工具栏、我的七天、外观、同步及返回。提交时尚待 CI。后续同时完善入库、补图、账号状态和首页组件。

### 2026-12-22 · 多平台账号、封面和入库核对

- 六个平台复用同一核对规则。按档案、平台、账号、商品 ID 区分，已入库与待新增、待更新分开显示。核对后再次比较本机记录，可只替换已选的封面。重复标识或覆盖其他记录时停止。
- 仅用本次确实读到的字段更新已有游戏。保留历史与手选封面。恢复旧版或跨设备预览时不把旧时长当新读取。明确要求重新登录、玩家不匹配、空结果和暂时不可用分别展示。读取成功只代表读到数据，不推断网页登录一直有效。
- 补充 Steam 无商店链接但带明确商品标识的卡片，Epic、GOG、主机图片增加候选地址。两组 Node 解析样本通过。新增 6 平台 7 账号、离线重启、部分读取、单独补图与冲突回归，待 iOS CI。未使用真实登录信息。

### 2026-12-22 · 首页组件、游戏库与图片缓存

- [导航验证](https://github.com/Darkspace-As/PlayLog/actions/runs/50994053018) 28 项单元测试、2 项模拟器界面测试通过。实际点击版本管理、收藏夹、我的七天、界面风格和服务器档案，检查二三级页面隐藏底栏与返回。
- 「今天」新增六个可排序与隐藏的组件，按本机及已核验档案分别保存。同步提醒保留。横滑「接着玩」按游戏和账号选择已确认的封面，不重写历史场次。保留六套布局和八套配色。
- 游戏库列表的分组、排序、统计移到后台，输入变化丢弃旧结果。详情使用横幅图，游戏库下拉时重试缺图。断网后允许重用系统缓存中可离线显示的公开图片，拒绝带查询参数或限制重用的响应。
- 新增万条游戏库、封面优先级、断网缓存、组件配置及重新启动后选库、内置小程序授权与撤销测试，补充深色组件预览。待 CI 验证。

### 2026-12-22 · 账号验证和首页编译修正

- [账号回归](https://github.com/Darkspace-As/PlayLog/actions/runs/50994728740) 的 31 项单元测试和 2 项界面测试通过。独立的本地回归也通过 116 项 Python、30 个 Node 脚本、时区、真实 Linux 进程、回环 HTTP、性能、Android 迁移与冲突测试。
- [首页首轮编译](https://github.com/Darkspace-As/PlayLog/actions/runs/50995332310) 在横滑卡片触发 Swift 类型推断超时。将单张卡片和横向列表拆成独立视图，明确卡片宽度与辅助功能文案的类型后重测。

### 2026-12-22 · 正式游戏库里的主机进度

- 已导入列表覆盖六个平台。PSN、Xbox、Switch 的本机卡片保留原账号入口。Epic 与 GOG 的入库确认增加网页昵称与换号提醒。Nintendo 入口明确标出登录和购买记录。
- 游戏详情「成就」从本机账号预览读取匹配的进度，要求平台、账号、商品 ID 全部一致。已知零与缺失值分别显示，玩家手动记录保留。已有 Steam 商店截图与评测入口不变。
- 补充 PSN 与 Xbox 同名不同平台进度测试，以及纯本地 Switch 手动补录、核对入库、终止、重开和重新进入账号的模拟器操作。没有调用真实 Nintendo 账号。首页编译修复已经通过 Release 模拟器编译，完整流程继续验收。

### 2026-12-22 · 六平台真实浏览器样本

- 给已有浏览器检查增加六平台离线 HTML 和模拟响应，验证真实 DOM 下的 Steam 双布局、Epic 分页与登录提示、GOG 延迟图片、PSN 奖杯、Xbox 零成就和 Switch 日文时长。测试禁止外网访问，不加载玩家页面。
- 本地 Chromium 启动脚本缺少可执行文件，浏览器步骤未能启动。将检查接入仓库已有的隔离 Chromium 工作流，并覆盖审阅分支的读取脚本变更。此项独立于模拟器与原生设备验收。

### 2026-12-22 · 三项 P0 联合回归与资料更新

- [首页复测](https://github.com/Darkspace-As/PlayLog/actions/runs/50995617074) Release 模拟器编译通过。35 项单元测试、4 项界面测试均成功，包含保存场次后结束应用并重新选库、首页组件入口、小程序安装启用授权固定和撤销、版本与收藏夹多次返回。万条模拟记录的版本索引加三次查询约 0.33 秒，游戏库分组、排序和统计约 0.83 秒。两者都是模型计时，不能推算真机点击延迟。
- 人工检查 [5 张组件预览](https://github.com/Darkspace-As/PlayLog/actions/runs/50995617074/artifacts/17521405353)，核对下载档案摘要。入口四个品牌标识与 PSN、Xbox 图标可见。浅色封面墙、列表显示 4 款已入库与 2 款待新增，深色组件样本显示 3 款已入库与 3 款待新增。公开 Steam 资源首选 18/18 解码成功。数据由测试生成。
- [隔离浏览器验证](https://github.com/Darkspace-As/PlayLog/actions/runs/50996323097) 通过六平台 DOM 测试、320/390/1120 像素布局、Web 多页写入互斥、离线加载、升级及数据保留。六平台样本由本地 HTML 与固定响应组成，无真实平台登录。
- 修订 README、账号用法、两份交接文档与验收表。原构建 7 下载包不含此分支更新。不改版本，不关闭 #2，不合并或分发。

### 2026-12-22 15:11 CST · 三项 P0 自动化验收

- [iPhone 最终回归](https://github.com/Darkspace-As/PlayLog/actions/runs/50996027109) 验证本轮 iOS 源码 e1b3a70，36 项单元测试与 5 项界面测试均通过。新增的 Switch 流程在模拟器上创建账号，使用合成名称手动补录、确认入库、终止应用、重新启动并回到原账号，检查入库状态。PSN 与 Xbox 进度匹配测试保留已知零值且不跨账号、平台或商品。
- 本次万条版本索引与三次查询约 0.30 秒，万条游戏库分组排序统计约 0.75 秒。公开 Steam 首选图片仍为 18/18。上述计时仅对应本轮模拟样本。
- 后续 59003a3 增加独立 Chromium 检查，3a219fd 更新开发说明，未变更已测的 iOS 源码。[实机表](../mobile/IOS_ACCEPTANCE.md) 未勾选。现有预发布包、主分支与反馈状态保持原样。

### 2026-12-22 · 按计划继续 P0 与 P1

- 远端审阅分支 ee9eeb3 与本地树一致，#2 仍待真实设备核对。既有 41 项 iOS 测试及 Chromium 结果保留。
- 补强入库确认后的字段消费记录。已确认的旧预览不能覆盖后续编辑，单独补图保留未确认的时长。手选封面仍可留在预览中。GOG 的明确登录失效响应不会回退为可用游戏卡片。等待 CI。

### 2026-12-22 · P1 iPhone 文件合并中断恢复

- 接收前将确切来源文件原子写入受保护的本地恢复记录。账号、场次或个人档案任一步失败时保留此记录，暂停自动发送，显示重新核对、另存原接收文件和明确结束恢复的操作。重放按当前本机内容重新计算合并，已写成功的内容不重复写，独立编辑保留。
- 若文件夹授权改变，恢复仅走单次导入，不继承旧目录配对。个人资料写入反馈单独检查。同一平台、账号、商品存在不同旧记录 ID 时报告冲突，不再新增重复商品。旧文件和现有数据不删除。
- 新增模拟中断、重复接收、独立编辑与不同账号测试。真实 iCloud/第三方提供程序、进程强制终止仍需设备验收。

### 2026-12-22 · P1 Android 原生游戏库选择

- 快速记录可搜索本机已确认的游戏与历史场次，按最近活动排序，每次桥接最多返回 40 项。选定时保留平台、别名、商品 ID、封面；手动修改身份字段时不带入旧商品。保存前再次按所选记录核对，避免过期列表写入。新增重复商品 ID 防护。
- Node 验证选库、跨账号拒绝、手动兜底及导出字段。CI 用同一脚本生成真实跨端测试样本，再由 Swift 解码合并。本地有缩减的等价固定样本。
- Android 审阅分支接入已有的临时 APK 和模拟器流程，新增实际选库并保存第二局测试。只在私有审阅工作流中验证，不触发 Release。实际手机签名和安装升级另行验收。

### 2026-12-22 · P1 Android 目录替换恢复

- 替换前在本机记录旧摘要、新摘要和临时文件标识，重开时核对实际目录中的文件。仅可接受完整新版本或恢复经过核验的旧版本，错摘要、未知版本或延迟缺项均停止写入。中断留下的临时文件保留为恢复材料。
- 首次 Android 审阅工作流启动失败（[记录](https://github.com/Darkspace-As/PlayLog/actions/runs/51027822480)）；原调用将含发布写权限的工作流用于只读审阅，改为提取并复用独立的 APK 构建和模拟器作业。Release 仍需原全部门槛。
- 添加 14 项纯 Java 恢复状态测试，接入 APK 构建。当前本机无 JDK/Android SDK，需由 Actions 执行。Node 传输回归与 shell 语法检查通过。

### 2026-12-22 · P0 网页玩家变化保护

- Epic、GOG、Switch 的既有档案发现不同非空网页昵称时，在写入预览前要求明确确认，取消保持旧账号和数据并抑制自动重读。页面已换时需要重新读取。昵称仅作风险提示，不是稳定玩家 ID。
- 增加昵称变化与无昵称测试，以及 GOG 已过期但仍展示旧页面游戏卡片的 VM 和 Chromium DOM 回归。Node 账号脚本通过；iOS 和 Chromium 工作流再次执行。

- [首次昵称保护 CI](https://github.com/Darkspace-As/PlayLog/actions/runs/51028829372) 在 SwiftUI 编译中因较长的提示表达式类型推导超时而停止。拆出独立字符串属性并将确认弹窗移至外层视图，重新验证。

### 2026-12-22 18:11 CST · 三项 P0 及本轮 P1 结束回归

| 检查 | 结果 |
|---|---|
| [最终 iOS 模拟器](https://github.com/Darkspace-As/PlayLog/actions/runs/51029116227) · 4367ec4 | 42 项单元、5 项界面测试全部通过；Release 模拟器编译与 Swift 契约通过。万条样本版本索引和查询约 0.36 秒、分组排序统计约 0.85 秒；公开 Steam 首选图片 18/18 解码。包括各账号确认后字段保护、网页昵称变化信号、接收中断恢复和 Android 数据包解码。 |
| [隔离 Chromium](https://github.com/Darkspace-As/PlayLog/actions/runs/51028829464) · 1f6713d | 六平台合成 DOM 登录状态及图片；320/390/1120 px 六套布局、档案隔离、实际 Web Locks、离线 Service Worker 和升级保留数据全部通过。 |
| [Android 审阅](https://github.com/Darkspace-As/PlayLog/actions/runs/51028392796) · 38ba373 | Java 14 项目录恢复转换通过，临时 v3 签名 APK 构建与启动入口核验通过；Android 35 模拟器成功保存、退出重启、从库选择、重叠确认并保存第二局、打开设备同步。此测试未对实际 SAF 网盘注入进程终止。 |
| 本地全套回归 | 116 项 Python、30 个 Node 脚本及 JavaScript 语法、DST、实测 Linux 记录器、HTTP/回执/恢复集成和 VM 性能通过；新增 GOG 401 测试另行验证通过。 |

- 最新代码在审阅分支，分阶段提交 9b32769、d1a6725、c337a82、38ba373、1f6713d、4367ec4。首次 Android 工作流和昵称确认编译的失败已分别修复并重新通过。
- 本轮不发布新的版本或修改 main（7aa8e99）、release/0.4.0-rc.2（c9d94b5），#2 仍待真实反馈。真实六平台账号、非 Steam 封面覆盖率、实际双机文件提供程序和签名升级仍未验收。昵称可变且可能缺失，不能用来证明玩家身份。
- [接续计划](NEXT_WORK_PLAN.md)、[实机测试](../mobile/IOS_ACCEPTANCE.md)、[维护说明](AI_HANDOFF.md)、[最终交接](FINAL_HANDOFF.md) 与 README 已同步更新，下一步先使用独立测试档案逐个核对账号、双机恢复及签名升级。

### 2026-12-22 · 用户授权合并与构建候选

- 核对远端，审阅分支 811d632 比 main 7aa8e99 超前 20 个提交、落后 0。用户要求继续剩余任务、合并主分支、重写 README 并构建供个人真机验收。真实登录、正式签名、物理设备测试仍需本人完成；本轮先交付可下载的已验证候选，不自动 Release。
- Android 新增六平台本机账号（随机独立便携标识，不冒充平台账号或登录）。原生菜单与本机档案界面都可添加，同平台重名拒绝，跨平台同名隔离。重复接收同一身份的账号时只增加未见商品、保留已有选择和时长；预览分页每页 20 款，现有数据不覆盖。
- iOS 关注在线排行、Steam 成就请求绑定服务器、档案与具体游戏/玩家；迟到结果不能显示于新作用域。成就图标复用图片缓存与占位渲染；未绑定玩家 ID 显示原因而不是空成就。新增作用域测试以及从 Android 创建账号后由 iOS 解码的测试。
- 本地 Android Node 脚本及 Python 模拟器脚本语法已验。等待审阅分支 CI，全部通过后合并 main；构建产物与实机清单单列。

### 2026-12-22 · 首页改版与统一候选验证

- README 重新组织为简介、实际模拟器预览、六平台能力、紧凑安装表及维护文档；详细启动命令移至 docs/QUICK_START.md。新增预览图源自此前 50995617074 的五张合成玩家组件预览，明确非真实玩家档案。
- main 的构建整合 Android 模拟器与 APK、iPhoneOS arm64 IPA、iOS 模拟器测试、Python/Web/桌面整合包及 Chromium；所有作业成功后汇总五个包、BUILD_INFO.txt 与 SHA256SUMS。独立测试覆盖缺包、额外输入、Hash 变化和坏包。签名 APK 可在本机选择持久 keystore，CI 仍用临时密钥，未获得真实签名或设备。
- 更新官方主机接入说明、安装及测试边界；不承诺无授权的完整平台游戏数据。候选与历史 Release 区分，当前不自动发布。

- [PR #3](https://github.com/Darkspace-As/PlayLog/pull/3) 已建立，等待审阅测试。源码独立全量回归 120 项 Python、30 个 Node 脚本、DST、Linux 记录器、HTTP/恢复集成与性能通过；本地三个 Web/桌面包均已成功构建，打包服务启动及资源读取检查通过。未执行真实账号和物理手机测试。

- [首次新增 Android 界面测试](https://github.com/Darkspace-As/PlayLog/actions/runs/51032563638) 构建通过，模拟器在最早的记录输入步骤失败：ADB 实际写成 OOrb，而非 OrbitTest。修订输入辅助程序，逐字输入并核验 EditText 精确值，出错仅重试输入、不放宽保存后的预期；仍需重新执行完整测试。

### 2026-12-22 18:41 CST · PR #3 合并 main 与候选交付

- 审阅 iOS [43 单元 / 5 界面](https://github.com/Darkspace-As/PlayLog/actions/runs/51032563627)、[Android 原生账号、选库、重启](https://github.com/Darkspace-As/PlayLog/actions/runs/51033150586)、[Android 精确输入复测](https://github.com/Darkspace-As/PlayLog/actions/runs/51033888159) 和 [Chromium](https://github.com/Darkspace-As/PlayLog/actions/runs/51033150489) 均通过。[PR #3](https://github.com/Darkspace-As/PlayLog/pull/3) 已由用户授权合并 main，提交 3f7898f；核对远端 Git 树与审阅分支一致。
- [main CI 51034652936](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936) 六个核心作业全部通过：iPhoneOS arm64 IPA、Android 签名 APK、Android 35 模拟器含新增本机账号、iOS 43+5 测试和 18/18 公共 Steam 首选图片、Chromium 六平台离线 DOM 与三宽六布局、Python 120 项和 Node 30 脚本及三种 Web/桌面包。
- 最终 candidate 作业两次在 runner ID 为 0、没有任何步骤时失败；具体原因未确认。重试该失败作业仍未启动。不能将整条 GitHub workflow 标记成功，但六个核心作业实际成功。将本次实际的 Android、iPhone、portable 三组 ZIP 下载，确认归档及内部五包完整性，执行 verify_candidate.py 和 sha256sum -c，五项全部 OK。独立总包也通过 ZIP 完整性检查，提供给用户。核对 [构建信息、分包链接与 SHA256SUMS](../builds/3f7898f/README.md)。
- 版本号保持原 0.4 / 7（用户未单独确认提升构建号），以 3f7898f 源代码提交标识候选；历史 Release 和 #2 不变。真实账号、双机网盘、长期签名及覆盖升级仍待本人按实机表验证。README 已切换为可点击的实际构建分包。

### 真机反馈 · 第二批层级与入库边界

- 待玩推荐／那年今天／月度回顾、年度排行和日历改为下钻；账号添加与管理独立页；小程序右上角导入先选择来源。
- 游戏库封面双列，宽屏四列；游戏平台版本按实际账户与已匹配公共资料展示，不把 Steam 资产计入 Epic 所有权或时长。
- 订单中有明确商品类型的 DLC 与其他商品不自动作为本体入库；无法分类的商品继续标识来源。加入合成订单与跨平台身份测试。
- 第一批 [b8dc19c](https://github.com/Darkspace-As/PlayLog/commit/b8dc19cebd50204503065acb9c352833f87e1342) 本地 `verify_source.py --integration --recorder --performance` 通过（120 Python，Node 合成 Steam 600 项）。[iOS CI](https://github.com/Darkspace-As/PlayLog/actions/runs/51048952878) 与 [Chromium CI](https://github.com/Darkspace-As/PlayLog/actions/runs/51048952879) 标记失败、无步骤或日志。Linux 的 Chromium 启动器引用不存在的二进制，因此本地真实浏览器运行也未完成；不算验收通过。
