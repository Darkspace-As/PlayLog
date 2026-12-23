# PlayLog · 平台接入难点与攻坚记录（0.1）

## P0/P1 · 数据可信度复验

Steam Deck 通过公开商店兼容报告读取，严格核验商品 ID 和分类；接口非稳定官方开发者契约，缺失/失败不代表不支持。DLC 使用公开 appdetails 独立解析，不混入本体搜索。Epic 本机订单只保留实际可见字段，重复订单以最新明确值为准，旧值仅补缺；Steam 匹配不得声称 Epic 权益或时长。GOG 原封面地址优先，已知域名可回退扩展。Nintendo 可打开实际登录页面而非承诺完整活动权限。Amazon Games 保持已导入来源可查看，仍无原生通用账号授权。SteamDB/SLiMD 全量实时抓取尚未落实，现有官方公开数据与本地价格观察不可称全站历史。

## 2026-12-22 · 主机平台官方接入评估

- Xbox：[Microsoft GDK Xbox 服务概览](https://learn.microsoft.com/en-us/xbox/gdk/docs/services/fundamentals/live-xbl-overview?view=gdk-2604) 和 [网站接入说明](https://learn.microsoft.com/en-us/gaming/gdk/docs/services/fundamentals/s2s-auth-calls/service-authentication/live-website-authentication?view=gdk-2604) 描述开发者服务及注册认证。PlayLog 尚无自己的获批应用身份，因此现阶段使用玩家 ID 的可见网页和本机导入，不把普通 Microsoft 登录等同于完整游戏库授权。
- PlayStation：[Sony 官方合作伙伴申请流程](https://sonyinteractive.com/en/news/blog/showing-your-game-to-playstation/) 面向开发者及项目合作。尚未确认适用于 PlayLog 的通用玩家数据授权；继续采用用户主动打开的公开奖杯资料和补录。
- Switch：[Nintendo 开发者注册](https://developer.nintendo.com/web/development/register) 说明开发及发布资源须申请权限。这不证明第三方个人档案工具拥有全部游玩历史接口。暂以实际可见购买页与手动补录为准。
- 上述三类官方能力均未取得本项目授权。不使用其他应用的凭据、设备标识冒充或规避权限。真正登录、数据完整性和个人隐私范围由实机验收逐项核对。

本文件是核心功能验收记录，不是 0.2 新功能调研。以下官方文档于本轮核对；平台接口可变化，未以个人真实账号实测的接入一律不能宣称正式可用。

## 1. 最关键的难点：登录身份不等于完整游戏库授权

| 平台 | 可引用的官方资料 | 当前实际方案 | 阻塞点与下一步 |
| --- | --- | --- | --- |
| Steam | [IPlayerService](https://partner.steamgames.com/doc/webapi/IPlayerService)、[Web API Overview](https://partner.steamgames.com/doc/webapi_overview) | OpenID 认证 + 服务端 Web API Key；GetOwnedGames 按可见性获取库。优先解析实际返回的活动字段 | 账号隐私、隐藏游戏、API Key 权限与实际响应差异；须用户自有账号和部署服务联调，不承诺所有字段都返回 |
| Epic | [账号权限](https://dev.epicgames.com/docs/epic-online-services/accounts-and-social/eos-epic-account-services/getting-started)、[Ecom 产品权限](https://dev.epicgames.com/docs/epic-games-store/services/ecom/ecom-overview) | iOS 临时官方网页可见订单读取（实验）、桌面 Heroic 用户授权缓存 | EOS 账号基本资料/社交权限与产品购买授权不同；官方文档未提供通用全账号游戏库、历史时长、全部成就权限。未来仅使用 PlayLog 自有注册应用及被明确授予的权限；先验收现有网页与缓存，不能凭借其他客户端凭据冒充官方 |
| GOG | [GALAXY SDK](https://docs.gog.com/galaxyapi/)、[授权概览](https://docs.gog.com/sdk-galaxy-feats-and-states/) | iOS 临时官方网页库读取（实验）、桌面 Heroic 用户授权缓存 | SDK 凭据与开发的商品关联；未确认公开通用账户库及全游戏时长授权。真实账号、分页、验证码及站点变化需联调 |
| Amazon Games | [Login with Amazon Customer Profile](https://developer.amazon.com/docs/login-with-amazon/customer-profile.html) | 桌面 Heroic 已登录游戏库缓存（未实测） | Amazon 通用登录资料 scope 不等于 Amazon Games 游戏库权限；未找到满足 PlayLog 所需的官方通用游戏库/时长接口。原生直接账号接入仍阻塞，不使用其他客户端秘密或要求复制令牌 |
| Xbox / PSN | 未来独立确认允许的开发者接入范围 | 仅明确标注尚未提供直接登录 | 官方许可及真实账号授权路径待攻坚 |

## 2. 数据正确性

- **平台活动 ≠ PlayLog 记录。** 平台累计可能与电脑本地追踪重叠，绝不能相加；近两周与最后游玩只作为平台快照显示，不构造每日记录或游戏场次。
- Steam 的 GetOwnedGames 文档确认游戏库可见性限制；本轮按响应中可能存在的两项活动字段（playtime_2weeks、rtime_last_played）进行可选解析，实际字段需真账号验证。明确返回的 0 与未提供不同。列表总数不匹配、空响应、异常或权限问题，不替换上一份成功快照。
- 多账号按 SteamID/AppID 严格隔离；同作品合并展示时，平台近两周最多展示最大已知值，而非相加。活动快照单独存储，定时获取不人为制造历史游玩事件。
- 数据源失败、取消绑定、旧版缓存及同地址服务器被替换是独立风险。Web、iOS、桌面已分别绑定持久档案 ID；同地址换档案拒绝旧队列与个人请求，旧版无身份的队列需手动确认归属。旧备份回滚可能保留相同 ID、或复用数字版本号；历史事件独立校验点已实现并通过模拟 HTTP，安全恢复候选会生成新身份。真实设备恢复仍需验证。

## 3. Steam 商店与实时性

[Steamworks IUserReviewsService](https://partner.steamgames.com/doc/webapi/IUserReviewsService) 说明旧评测接口已弃用，公开新接口仍有限流和最多 10 分钟匿名缓存；不承诺严格秒级。评测总数需要符合完整首屏口径，0 条不等于缺失，缺少投票标记不能视为差评。在线人数是采集时点值，不等于完整 SteamDB 历史；PlayLog 自己的采样从开始收集后生效，缺失时段保持缺失。

## 4. 本轮实际交付与验收边界

- 已实现 Steam 活动快照的授权读取路径、独立数据库表、失效与解绑处理、跨账号隔离、iPhone/Web 个人详情与排序；自动化使用模拟上游和本地 HTTP。
- 已核对官方授权范围，但未得到 Epic/GOG/Amazon 的第三方全账户能力，也没有进行真实账号登录。
- 尚未编译 iOS/在 iPhone 13 Pro 运行、部署公网服务、验证网络和不同地区。0.1 不因自动化通过而标记完成，不触发 Build/Release。
- 下一步：真实 Steam 授权验证；Epic/GOG 可见网页读取与 Heroic 登录后缓存逐款对照；验收三端身份隔离与旧备份回滚，再决策平台缺口是否接受暂时桥接。只有通过核心验收或用户明确认可边界，才进入 0.2。


## 5. 同步身份隔离（本轮）
源码与本地 HTTP 测试已覆盖电脑记录器的目标档案固定、412 拒绝、在线状态保护、离线恢复、同地址新档案与旧队列分隔；Steam 登录回调也重新检查授权所对应的档案身份。手机的 Keychain、缓存、队列、版本分组及个人服务器请求已接入身份保护，未经过 iOS 编译和真机升级检验。真实平台权限没有因这一改动增加，不将其宣称为直接登录能力已完成。


## 6. 历史回滚与恢复验证边界（本轮）
- 已实现事件历史校验、旧版缓存重读核对及安全恢复候选，测试包含旧快照回退、同序号分叉、回执和旧授权撤销。支持隔离恢复文件，不在运行中的服务上覆盖数据库。
- 旧客户端不带校验头仍保持兼容，须升级全部客户端才能使用完整保护。手工恢复仅改变非事件数据且事件历史完全相同时，历史校验不能识别；使用 `--restore` 重新生成身份能隔离整个档案。无法重建备份之后已彻底丢失的记录。
- iOS 和电脑 UI 未经实机运行。账号入口源码核查不等于真实平台权限验证；本轮未加入未经确认的 Epic/GOG/Amazon 全账户接口，直接登录、历史活动权限仍是 0.1 阻塞项。


## 5. 账号身份与数据访问解耦

- Steam OpenID 只验证账号身份，库访问还受 Web API 权限和用户隐私约束。首次库读取失败时建立账号连接但不假报 0 款；后续同步失败保留最近成功记录。公开昵称/头像来自 [ISteamUser.GetPlayerSummaries](https://partner.steamgames.com/doc/webapi/ISteamUser#GetPlayerSummaries)，匹配 SteamID、限制头像主机，显示失败不影响库同步。没有启用新的第三方私有权限。
- Epic/GOG 网页读取需要页面端真实、稳定的商品 ID 和完整分页；商品身份缺失或分页异常拒绝整批提交。订单与玩家真正拥有的游戏并不总是等价，仍保留用户确认。由于没有稳定的官方账户身份/刷新授权，暂不自动跨会话重用网页登录 Cookie，以避免切错账号时污染档案。更新已有档案与添加新账号必须分开。Amazon 尚无确认的官方全库接口。
- 真机、真实账户、跨端部署验证仍未通过。0.1 仍处于开发和待真实验收阶段，不启动 Build/Release。


## 6. 自动记录与真实数据补齐

- Heroic/Nile 的本机安装清单只作为识别游戏平台游戏进程的辅助；以同一档案的游戏库映射商品 ID。模拟 Epic/GOG/Amazon 结构通过，真实客户版本、Wine/Proton 进程对应、native/兼容层及同商品多安装目录尚未实测。安装路径不上传；未确认路径则不猜测。没有因此增加任何平台原生账户授权或历史时长能力。
- Steam 官方 [GetRecentlyPlayedGames](https://partner.steamgames.com/doc/webapi/IPlayerService#GetRecentlyPlayedGames) 可以查询近期运行游戏；PlayLog 只在成功读取拥有库之后补入明确响应的相同 AppID 近两周分钟数，遇到无权限/分页或异常仍保持未知；未拿到的历史不倒推、不做零值替代。
- 按用户要求 0.1 源码收尾后开始 0.2 调研/选型；真实账号、设备、服务与发布验收仍是阻塞项，详见 ROADMAP 和 OPEN_SOURCE_REVIEW。

## 0.2 外部资料和发行监测

IGDB 可选服务端 Twitch 应用凭据，只进行明确平台商品 ID 与唯一外部映射的查询；不是用户平台登录，不提供玩家时长、拥有权或成就。上线前验证 [IGDB API](https://api-docs.igdb.com/) 的来源名、商品 ID 覆盖、配额和许可（非商业使用/商业合作要求），不要分发应用密钥或未经允许的素材。无结果不自动匹配同名游戏；缓存为有限的内存资料及普通 HTTP 缓存，永久离线图像尚未实现。Steam 发行提醒仅针对成功采集的地区状态变化，未观测或未知数据不触发；不是系统级实时推送。个人档案冲突应重读再编辑，不强制覆盖。

## 0.3 兼容性与边界

- Epic/GOG 的官方网页仍为试验性适配，不复用其他客户端凭证，也不能证明所登录账号与手工档案别名一致；Epic 购买记录并非完整可信的个人游玩数据库。真实测试通过前保留一次确认。
- 公共图片缓存仅遵循上游 HTTP 策略的 CDN 缓存，可被操作系统回收。网页端不复制、长期保存或重新分发未明确许可的素材。
- 个人备份为独立 v1 格式，保留已有档案，限制 8 MB；不是全量账号恢复或平台数据导出。完整 SQLite 备份/恢复另行验收。
- Steam 前台定期读取评测与人数，不是持续实时推流；刷新失败不清空上次成功值。IGDB 错误冷却不绕过配额；Amazon、Xbox、PSN 和其他非公开平台的私人数据仍受授权限制。


## 0.4 候选安全收尾

事务内复核已覆盖常规持久写入，并对 Steam 登录回执加原档案检查；旧客户端不提供校验头时仍有兼容边界。真实恢复应离线切换独立候选，不能在运行中覆盖 SQLite 文件。备份数量报告不证明外部账户授权、历史完整性或实际设备能正常运行。历史未知字段不会被自动擦除。

真实 Steam OpenID、Epic/GOG 网页读取、Amazon 桥接、IGDB、Steam 商店上游限流和真机运行都仍须按照 RELEASE_CHECKLIST.md 验收。本轮未增加平台私有接口、不绕过账号权限，未编译、未发布。


### 0.4 · 商店共享与限流边界

连接个人服务器时 iOS 和 Web 共用 Steam 公共数据网关；未连接时 iOS 使用公开接口直连。匿名评测响应可能存在上游缓存；显示本次实际获取时间不是实时数据保证，近30天汇总缺乏可信匹配时留空。官方参考：[IUserReviewsService](https://partner.steamgames.com/doc/webAPI/IUserReviewsService)、[ISteamUserStats](https://partner.steamgames.com/doc/webapi/ISteamUserStats)。

Epic/GOG 读取流程限定请求时间、响应接受大小及分页范围，封面只保存清理后的 GOG 静态图片地址，仍需玩家核对条目与账号。此轮未取得新的平台授权；未完成真实账户、公共 API 联网和原生编译验收。

## 0.4 自动记录补强边界

- 真实 Linux 测试程序已通过启停、离线场次落盘与路径最小化检查；多安装目录和冲突/授权失效续传由自动化夹具验证。Steam Flatpak 路径仅添加扫描候选；未验证 Flatpak 沙箱或 Wine/Proton 实际程序映射。Windows/macOS、桌面窗口和 iOS 原生仍待实机。
- 采样每约 5 秒，不等同平台精确时长：单次采样、进程不可见、启动器辅助程序、睡眠、时钟变化均可能导致保守少计；不插值补全无观测时段。自动发现旧版未知来源的路径按用户配置保留；新版自动路径可过期。
- 主界面停止后可补传当前已绑定服务器的已结束队列；网络故障、历史差异、授权失效或记录冲突均不删除未确认数据。不同档案不被静默迁移。进程记录不会获取平台此前未同步的历史、成就或所有权。
