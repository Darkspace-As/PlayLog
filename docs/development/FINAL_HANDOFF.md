# PlayLog · 最终收尾与验收交接（2026-12-22，北京时间）

> **2026-12-24 · 项目暂停开发。** 以下为历史进度与未来路线，不构成继续开发或发行授权；以 [封存与交接](FROZEN_STATUS.md) 为准。

> **最新状态（Build 8）：** 用户要求归并本轮产品修改并重写 README，暂停 Build，不发布。iOS Release 模拟器编译已通过，完整测试与独立设备构建取消；Build 8 IPA、真实账户及真机未验证。接续以 [计划](NEXT_WORK_PLAN.md) 与实际 main 为准。

> 历史交付（Build 7）：用户已授权合并与 Build。PR #3 合入 main 的 3f7898f；[候选构建](https://github.com/Darkspace-As/PlayLog/actions/runs/51034652936) 对应该源码树，六个核心作业通过。统一汇总作业两次未分配 runner；本地取回实际 CI 产物并完成五包 SHA-256 复核。详见 [候选下载和校验](../builds/3f7898f/README.md)。iOS/Android、Web、桌面与验收说明集中在 README，旧发布标签保留。实际登录、双机和原签名升级仍须用户自测，不把模拟器结果当成真机。


## 2026-12-22 · 当前接手点

本轮完成 P0 源码及 P1 中的 iPhone 接收恢复、Android 选库与目录写入恢复。以 [最新验收结果](NEXT_WORK_PLAN.md) 为准。新的跨端夹具由 Android Node 脚本生成，再由 Swift 解码合并。账号确认后的字段不反复回写，网页昵称变化需要用户明确确认。Android 目录写入发生不明状态时停止，保留 .pending / .previous 文件，不自动删除中断副本。

先看 [三个 P0 的执行结果](NEXT_WORK_PLAN.md)、[开发日志的最新条目](DEVELOPMENT_LOG.md) 和 [iPhone 实机表](../mobile/IOS_ACCEPTANCE.md)。整改分支已合并 main；历史 Release 的 Build 7 仍保持原版本。请核对实际远端 HEAD、候选来源及 Actions。

- 账号预览和本机游戏库分开保存。查看 `BrowserProfile.importPlan`、`AccountPanel`、`AccountReading` 和 `SavedProgress`。恢复的旧快照不能据此回写时长，封面可以单独确认。变更平台、账号或商品 ID 时禁止按同名游戏串联。
- 组件入口在「今天」左上角。布局按本机或已验证档案保存。游戏库查询与版本索引不依赖当前导航状态。保留原六种布局、八套配色、权限开关和历史数据。
- 常规回归运行 `python3 verify_source.py --integration --recorder --performance` 及 `node android/transfer.test.js`。安装好 Chromium 和 Playwright 后用 `python3 verify_source.py --browser` 复查 Web 与六平台离线页面样本。iPhone 模拟器的单元、界面测试和图片预览见 GitHub Actions。
- [#2](https://github.com/Darkspace-As/PlayLog/issues/2) 保留待验。先检查真实登录、授权变化、Epic 数量、缺图与重启，记录脱敏结果后再评估后续发布。下方构建授权及测试数字只属于历史版本。

## 2026-12-22 · 0.4 构建 7

从 7aa8e99 继续，用户已授权 Build 与 Release。使用独立发布分支 release/0.4.0-rc.2。核对 [最新开发记录](DEVELOPMENT_LOG.md)、[预发布说明](../../RELEASE_NOTES.md) 和 [实机验收](../mobile/IOS_ACCEPTANCE.md)。构建 5 链接与早期计划仅供追溯。

本轮收紧账号部分读取、时长识别、合并确认和文件版本检查。按顺序继续真实多账号登录、双机与网盘延迟、撤销授权、原签名升级。模拟器验证与真实设备分开记录。未完成这些验收前维持 0.4 候选，不进入 1.0。

> **2026-12-22 · 移动构建 5**　[iPhone ZIP](https://github.com/Darkspace-As/PlayLog/actions/runs/50958506022/artifacts/17504373402) · [Android ZIP](https://github.com/Darkspace-As/PlayLog/actions/runs/50958506022/artifacts/17504964502) · [安装](../mobile/MOBILE.md) · [同步与备份](../mobile/MOBILE_SYNC.md) · [账号说明](../mobile/IOS_ACCOUNTS.md)。iOS 未签名，Android 临时签名。升级前请先导出并核对备份。

### 构建 5 交接

- iOS 账号页允许手动刷新、停止和自动检查选定的 Steam 玩家。通过 `AccountPanel.swift` 的公开资料入口或原登录入口添加。PSN、Xbox 只提取玩家标识，Switch 需要主动读取。所有真实账号验收仍待完成。
- Android 的 `MobileControls.java` 负责原生记录与同步入口，`FolderStore.java` 负责目录操作。数据由 `android/transfer.js` 通过原档案写入器保存。前台可自动写出，接收需预览确认。Android 平台登录与全原生界面仍未实现。
- Web 壳为 v32。保留原存储字段，通过 Storage 方法读写连接信息。避免再把浏览器内置方法当作连接状态。
- 最新验证集中在 [同步与测试记录](../mobile/MOBILE_SYNC.md)，下一项见 [执行顺序](NEXT_WORK_PLAN.md)。下方历史记录仅作追溯。



> **历史版本 · 手机优先**　[移动预发布 v0.4.0-mobile.1](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-mobile.1) 已基于 853b804 发布。[工作流](https://github.com/Darkspace-As/PlayLog/actions/runs/50945890224) 验证 Android 本地 WebView APK 的临时 v3 签名、入口与资源，以及 iPhoneOS 未签名 IPA 的 arm64 与归档。下一步按优先级验证 Android 真机离线新增、重启与导出恢复，确定长期签名，再用 Apple 开发团队签名验证 iPhone 真机及 TestFlight。未经验证不得宣称真机通过。详见 [安装说明](../mobile/MOBILE.md)。

> **2026-12-22 · 发布结果**　[PR #1](https://github.com/Darkspace-As/PlayLog/pull/1) 已合入 main。[v0.4.0-rc.1](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-rc.1) 基于 5e1a8b2，三个 Python/Web 包与本地 SHA-256 一致。iOS 请取 main 的 d729b16 或后续版本，标签源码未含编译修复。[模拟器 Release 编译](https://github.com/Darkspace-As/PlayLog/actions/runs/50944312162) 和 Swift 契约通过。尚无签名 IPA，下一步为真机、真实浏览器及桌面 GUI 验收。下文旧状态仅作历史记录。

> **2026-12-22 · v0.4.0-rc.1**　用户已授权合并 PR #1、构建和预发布。Web 单文件、桌面 Python 包与自托管整合包使用 python build_release.py 构建。以 [版本说明](../../RELEASE_NOTES.md) 和 [GitHub Releases](https://github.com/Darkspace-As/PlayLog/releases) 为准。下文的早期冻结状态保留作历史记录，iOS 无签名发行包。

> 本文供用户结束当前开发会话后，开发者或 AI 直接接手。当前是 **0.4 源码候选**，不是发布包。以 Git 当前 HEAD、测试原始输出与本文的「待办」为准。不要重复开发已完成的五栏，不要为了清零清单而虚构外部验收。

## 1. 状态与范围

- 仓库 Darkspace-As/PlayLog；审阅分支 `fix/web-storage-durability`；[PR #1](https://github.com/Darkspace-As/PlayLog/pull/1)。本轮基线 `1a9eabc40751a214f3ec4155a0bfa069c1d2f3aa`，main `ea6b48ce56d3fb50740137b6e2be2350b49ce96b`；本文件所在提交为本轮实际工作。
- 既定 Web 五栏、核心/同步/个人/设置/页面抽取、服务端字段和静态注册表、桌面回执、临时数据库恢复演练已实施。现在统一 iOS Session 数据契约与同步/导入回执，校验 iOS 工程清单；iOS 在当前环境未编译。
- Web PWA 壳 v30，年度/近七天/滚动统计改为一次排序合并区间再按本地自然日查询；原统计结果与合成基准一致。
- 不变：API 路由、SQLite 数据格式、档案 ID 和旧队列归属、0.4 产品版本、UI 主题范围。新功能候选 C01–C06 未逐项确认。
- 未触及用户真实账号、生产库和个人记录；不签名、安装、Build、Release，不自动合并 main。

## 2. 一次运行当前源码级验证

要求：完整检出审阅分支，Python 3、Node（支持内建 fetch，建议 Node 22+），桌面依赖 `pip install -r requirements.txt`。不要把生产凭据复制到测试环境。测试服务只绑定回环地址，临时数据库和文件会清理。

```sh
python verify_source.py --recorder --integration --performance
```

- 114 个 Python 测试（含 iOS 工程清单与 Compose 绑定源检查）、29 个 Node 脚本、纽约 DST、JS 语法；真实 Linux 测试进程、临时 HTTP / 两个独立 Web VM / 桌面队列、在线 CLI 备份与隔离恢复。
- 性能输出为 CPU 基准，节点设备/负载变化会影响耗时，无强制耗时阈值。
- 可选：`python verify_source.py --swift-contract` 在有 Swift CLI 的机器上执行纯 Foundation Session 字段/回执断言（不是构建 App）；这个环境没有 swift/Xcode，未执行。
- 可选：安装 Playwright 与 Chromium 后，`python verify_source.py --browser`（支持 CHROMIUM_PATH；自动尝试 Playwright 安装的 Chromium）。在随机回环端口运行，三种宽度、六套布局、搜索/详情/草稿/设置、真实双页 Web Locks、SW 安装/断网记录重开和合成次代升级脚本；本环境 Chromium 启动器缺真正二进制。合成次代不是 v23 旧 worker 的实际迁移。

## 3. 性能记录（2026-12-22）

同一环境 Node v24.24.0、TZ=UTC、固定 10,000 条合成场次、一次预热+五次测量取中位数。比较起始 HEAD 的原 stats.js 与本轮算法，其他夹具不变。

| 计算 | 原中位耗时 ms | 新中位耗时 ms | 两版一致结果 |
|---|---:|---:|---:|
| 2024 全年报告 | 5026.18 | 74.97 | 29,789,606 秒 |
| 近 90 日 | 382.58 | 41.90 | 7,331,986 秒 |
| 近 7 日 | 88.16 | 6.94 | 572,314 秒 |
| 组合搜索 | 6.39 | 7.38 | 42 场 |

完整回归并发负载下的第二次新版本测量为全年 87.33ms、90 日 65.50ms、7 日 9.93ms、组合搜索 8.21ms，计算结果完全相同。这不是页面首屏/移动端实际延迟或 FPS；搜索未优化，不声称加速。算法保持 [start,end)、重叠去重、DST、本地日期边界及原始场次。新增独立参考算法对 1400 条混合记录逐日验证。

## 4. 外部验收剩余门槛（真实环境才能完成）

| 顺序 | 操作与所需条件 | 通过标准 |
|---|---|---|
| 1 | 可运行 Chromium；执行 --browser | 无页面错误，无横向溢出，主题、搜索、详情、草稿、Web Locks、多代 SW 与离线重开正确 |
| 2 | Safari/iPhone，保持已有测试档案 | 同样核心流程；实际 PWA 安装、v23/v24/v25/v26/v27/v28/v29→v30 升级、BFCache、无锁后备、输入/焦点、动态字体与断网；旧客户端不要清除站点数据 |
| 3 | Swift CLI、Mac + Xcode/XcodeGen；明确允许后构建 iOS | Swift contract 通过；Xcode 项目构建成功；真机登录/返回/队列/409/412/设备授权/个人导入一致，无数据覆盖 |
| 4 | Windows/macOS 真实桌面及 Linux 游戏 | 游戏识别/启动停止、睡眠、异常退出、重复进程、停录补传；原档案队列及本机路径隐私 |
| 5 | 用户授权的 Steam/Epic/GOG 与 Heroic 测试账户 | 官方流程、取消/过期/限流/空库、来源/时长对照；不得要求密码；Xbox/PSN 仍非已授权能力 |
| 6 | 独立 HTTPS 测试服务器及至少两个真实设备 | 互相读写、断网补传、冲突、撤销、历史/ID 变化；恢复后旧队列隔离；手工核对真实来源和统计 |
| 7 | 真实部署的安全测试副本，不是生产原件 | 停服务前快照、inspect、独立 restore、旧设备撤销并逐项核对记录/价格历史、回退方案；验证 TLS/权限/依赖和性能 |
| 8 | 用户明确允许发布与版本变更 | 完成上述门槛或明确接受限制；审阅 PR 与迁移方案后再决定合并、Build/签名、发布 |

没有可用外部环境的 AI 应先报告阻塞，不重复向用户承诺“全平台已完成”。如用户现在结束会话，可在 PR 处停留，下一位 AI 从表中未通过项开始即可。

## 5. 部署、升级与回退要点

- 先阅读 [RELEASE_CHECKLIST.md](../../RELEASE_CHECKLIST.md)；保留原代码、配置和数据库，使用 `python backup.py before-upgrade.db --source <测试数据库路径>` （只能生成新文件）。`python backup.py --inspect --source before-upgrade.db` 核对计数与完整性；备份/配置单独安全保管。
- 整体更新同一 Git 提交，包括 Compose、web_shell.py、journal_schema.py、web 全目录。服务停止时切换部署；禁止服务运行时替换数据库/WAL。PWA v30 的标记、查询 URL、manifest、入口守卫和 SW 缓存必须同时一致；关闭所有旧网页后联网打开，不能靠清理站点数据来升级。
- 数据恢复候选命令：`python backup.py recovered.db --source before-upgrade.db --restore`，检查新文件，新档案身份与旧授权撤销；停止测试服务后切换路径。保持故障库和旧客户端队列，不静默迁移。
- 旧版 Web 锁并非全局保障；没有 Web Locks 的后备快照比较不是原子事务。个人草稿、一次性设备码不保证刷新后保留。已启动的网络提交可能已经到达服务器。
- 新版 iOS 收据检查只接受匹配业务字段和前进 revision；服务端缓存损坏时重读已验证历史，本机记录与 outbox 重复 ID 时停止写入保留原文。Swift 源码变更未经过实际编译，后续重点检查这些路径。

## 6. 交接索引

[AGENTS.md](../../AGENTS.md) · [AI_HANDOFF.md](AI_HANDOFF.md) · [DEVELOPMENT_LOG.md](DEVELOPMENT_LOG.md) · [NEXT_WORK_PLAN.md](NEXT_WORK_PLAN.md) · [ARCHITECTURE.md](../architecture/ARCHITECTURE.md) · [UI_SPEC.md](../architecture/UI_SPEC.md) · [RELEASE_CHECKLIST.md](../../RELEASE_CHECKLIST.md)
