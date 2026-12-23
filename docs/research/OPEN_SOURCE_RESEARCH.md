# 游迹开源调研 · 从聚合到个人游戏日记

## S2 / S5 · 资料来源与扩展发行

| 来源 | 下一步选型 |
|---|---|
| Steam | 保持已验证 Steam 商品 ID 与公共商店资料的关联。只有接口文档允许的用途才接入额外 Web API，需要密钥的调用留在受控服务端；线上区域冒烟只查公开商店，账号库权限独立。[Steamworks Web API](https://partner.steamgames.com/doc/webapi_overview) |
| IGDB | 适合用已验证的作品外部 ID 查询候选元数据。官方文档要求 Twitch 应用凭据，限制每秒 4 个请求及 8 个并行请求，并区分非商业使用与合作许可。优先先做无凭据的候选解析与匹配夹具，再评估可配置服务端接入，核查素材缓存、展示与再分发条件。[IGDB 文档](https://api-docs.igdb.com/) |
| SteamGridDB | 可按已知平台 ID 查询处于相同身份的封面候选。真实接入前逐项确认 API 权限、限额和素材许可，用户生成图片尤其需要单独核验。证据不足时保留默认占位及手工选择。[SteamGridDB 官方客户端](https://github.com/SteamGridDB/node-steamgriddb) · [官方变更记录](https://changelog.steamgriddb.com/) |
| Ludusavi / RomM | 保留此前关于恢复预览与多来源元数据的取舍。下一批先用 PlayLog 自身备份描述恢复目标与影响，给缺资料游戏按来源重试。不复制上游代码或图像。[Ludusavi 备份结构](https://github.com/mtkennerly/ludusavi/blob/master/docs/help/backup-structure.md) · [RomM](https://github.com/rommapp/romm) |
| Apple 扩展 | 当前维持有限声明式 JSON 和逐工具授权。提交 App Store 前按 2.5.2 与 4.7 复核下载软件、隐私同意、原生 API、索引、内容治理与年龄限制；若引入其他执行能力，先做独立设计审查。[Apple App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) |

按 `Cleanight` 精确名称查找后，尚无可确认的对应项目地址。保留为待确认的调研项，当前资料策略先用已确证的上游来源。

## 2026-12-23 · P3 收尾的已采纳项

- Yamtrack：独立设计 history 字段保留多轮完成日期，进度不生成时长；用户可在个人档案二级历史和年度/里程碑查看。完整周目目标与提示仍按原本本机功能处理。
- Syncthing：只借鉴比较和保留副本交互；iOS/Web 比较经已有档案校验的服务器版本，不自动覆盖冲突。Android 文件保留已存在的个人档案，同时报告差异。
- Playnite/Heroic/RomM：平台能力说明、独立重试、最近读取覆盖范围与缺项列表。已绑定 Steam/GOG 公开玩家直接更新；其余渠道按实际可见字段与访问权限处理。
- 未复用外部软件源码、素材、登录数据或私有授权，不宣称完整功能对等。

## 2026-12-23 · 用户确认 P3 导入优先后的取舍

| 参考 | 本轮采纳 | 不直接移植 |
|---|---|---|
| [GOG 库速览](https://gog.bot.cd/) | GOG 公开用户名、原站游戏统计接口、分钟与封面 | 不经过参考站代理；估值、价格和中文名待后续精确数据源 |
| [IRI GOG client](https://github.com/graynk/iri/blob/main/lib/iri/integrations/gog/client.ex) 与 [测试](https://github.com/graynk/iri/blob/main/test/iri/integrations/gog/client_test.exs) | 公开 JSON 分页和 stats 的字段依据、检查重复和玩家归属 | AGPL-3.0：独立 Swift/Python 实现，无源码/素材复制 |
| Playnite、Heroic、RomM（下表） | 来源能力说明、逐来源失败保留、缺资料三级清单 | 暂不移植插件体系、会话或自动猜测身份 |
| Yamtrack、Syncthing（下表） | 保留下一阶段候选 | 多轮进度、增强冲突比较待当前导入真实验证之后 |

2026-12-22 北京时间。对应 [未来规划](../development/FUTURE_PLAN.md)。此前 [0.2 选型](OPEN_SOURCE_REVIEW.md) 保留历史。此次重点检查已有功能之后仍缺的体验，包括独立来源、玩家进度历史、冲突解释、批量操作和回顾。选择直接同类、桌面数据源和跨领域成熟设计进行对照。

## 证据和决策

下表按决策价值排序。链接指向实际查阅的上游材料。许可栏取 GitHub 仓库元数据的 SPDX 标识，仅用于初筛。涉及代码引入时逐文件核实许可证、依赖和素材，单独核实平台访问、缓存与再分发条件。本次只提出设计建议，未引入代码、素材、SDK 或账号流程。没有安装试用或横向性能测试，界面建议仍需用户测试。

| 上游与证据 | 许可标识 | 观察 | 游迹采用的方向与边界 |
|---|---|---|---|
| [IRI 说明](https://github.com/graynk/iri/blob/9c0f3e2eed2b6c6e4ae3825c8094aa3b7e05ec24/README.md) · [Game 模型](https://github.com/graynk/iri/blob/9c0f3e2eed2b6c6e4ae3825c8094aa3b7e05ec24/lib/iri/library/game.ex) | AGPL-3.0 | 游戏关联多来源、媒体和用户状态。支持批量整理和集合导出。手填时长可叠加商店时长 | 同作多个版本集中展示，批量修改前列明影响对象。平台累计与手动/设备场次可能重叠，继续分列，禁止相加 |
| [Yamtrack 模型](https://github.com/FuzzyGrim/Yamtrack/blob/133c7c2956aad02b5d91de88c4420dcdcc1c1613/src/app/models.py) · [发行记录](https://github.com/FuzzyGrim/Yamtrack/releases) | AGPL-3.0 | 条目与进度模型分离，可记录变更、重复体验和按日查看历史 | 通关后再次开玩保留上轮事实。状态变更和正式场次分开，不把进度点击变成游玩时间 |
| [Playnite Library Plugins](https://api.playnite.link/docs/tutorials/extensions/libraryPlugins.html) | MIT | 插件身份与插件内游戏 ID 分开，安装和启动能力分开声明 | 定义来源能力矩阵。平台商品键与某账号持有关系分开，读得到元数据不代表能读成就或时长 |
| [Heroic 的管理接口](https://github.com/Heroic-Games-Launcher/HeroicGamesLauncher/blob/4bdc9e8b70965ec25d7d82751ae40c76d5d155ed/src/common/types/game_manager.ts) · [说明](https://github.com/Heroic-Games-Launcher/HeroicGamesLauncher/blob/4bdc9e8b70965ec25d7d82751ae40c76d5d155ed/README.md) | GPL-3.0 | Epic、GOG、Amazon 使用不同后端，定义 LibraryManager | 记录器按来源隔离失败和重试。保留 Heroic 本地桥接说明，不复制登录会话，不承诺直接授权 |
| [RomM 扫描策略](https://docs.romm.app/5.5.0/administration/scanning-and-watcher/) | AGPL-3.0 | 可只处理缺外部 ID 的条目，限定平台或资料源 | 游戏库提供“待核对”过滤，仅重试缺资料项目，锁定手工修正，歧义时不自动合并 |
| [ActivityWatch 数据模型](https://docs.activitywatch.net/en/latest/buckets-and-events.html) | MPL-2.0 | 按观测器和主机组织事件，以心跳表达持续状态 | 桌面区分在线心跳和已结束场次。休眠间隔标记待核对，不采集窗口标题、浏览历史或键鼠内容 |
| [Syncthing 同步说明](https://docs.syncthing.net/users/syncing.html) · [版本保留](https://docs.syncthing.net/users/versioning.html) | MPL-2.0 | 并发修改可留下冲突副本，历史版本保留有明确作用范围 | 让用户看到双份差异。只借鉴交互，继续使用受校验的 HTTP 事件和 SQLite 快照，禁止直接文件同步运行中的数据库 |
| [Memos 说明](https://github.com/usememos/memos/blob/e37423ccddad2b2ea4432fce65b7fa79f2b394d3/README.md) · [视图偏好测试](https://github.com/usememos/memos/blob/e37423ccddad2b2ea4432fce65b7fa79f2b394d3/web/tests/timeline-view-scope.test.tsx) | MIT | 私人时间线支持标签，测试覆盖切换页面后恢复原视图偏好 | 足迹日记按日期查找，返回保留日期、搜索词和滚动位置。偏好按档案隔离，笔记默认私有 |
| [Immich 过滤](https://docs.immich.app/features/searching/) · [跨端能力表](https://github.com/immich-app/immich/blob/7dc73d98ccb85652365785ac754814263819514b/README.md) | AGPL-3.0 | 可组合搜索、往年回忆及按端列出的能力 | 从“去年今天”直达原场次，跨端功能逐项说明。先做结构化筛选，不引入图像识别或向量数据库 |
| [Ludusavi](https://github.com/mtkennerly/ludusavi/blob/6241ba92d30a8b53bb1acc2f8df205f573be1360/README.md) | MIT | PC 存档备份恢复、操作预览和验证文档 | 维护页先展示快照日期、数据数量、影响和恢复目的地。游迹档案与游戏存档分开，存档工具桥接推迟 |
| [Ryot](https://github.com/ignisda/ryot/blob/c6b4b1f46d1cbb1ce5969c2cf8a85b9e870b38f5/README.md) | GPL-3.0 | 多来源导入、自动跟踪、进度图表，部分功能单列 Pro | 导入结果页区分新增、未改、跳过和失败，指向具体游戏。保留游戏领域范围，不依赖其付费功能 |

另检查 [backlog.rip](https://github.com/gsabater/backlog.rip) 的进度管理思路，GitHub 仓库元数据未返回明确许可，未计入上述 11 项或可复用依赖。

## 从研究推导的产品实验

1. **库太大，找不到下一款**。对照 IRI 和 RomM。测试 500 款已入库、20 款同名的档案，依次完成定位、选版本、加入本周、撤销。记录找错账号次数和耗时。任何误合并都阻断上线。
2. **停玩一个月，忘了上次进度**。对照 Yamtrack 和 Memos。给参与者一个含三次游玩、两轮进度的虚构档案，从今天进入上一条笔记，找到当时版本并补录。对比当前版的步骤数、草稿丢失和返回位置。
3. **离线编辑，回来看到冲突**。对照 Syncthing。让两设备分别修改同一记录，要求参与者说清保留的是哪份，选择另存后复核原记录、队列和去重时长。无法区分删除与修改时先改文案。
4. **导入缺资料或失败**。对照 Playnite、Heroic 和 RomM。模拟一来源正常、一来源超时、一来源完整空库。确认界面能解释来源状态、旧库不变、重试范围准确。

每项先用五名愿意参与的玩家做形成性测试，记录匿名的任务成功与观察结果，不上传私人游戏列表。样本用于发现流程问题，不能据此估算所有玩家的偏好。
