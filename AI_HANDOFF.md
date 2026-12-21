# PlayLog · AI 接手说明

最后更新时间：2026-12-22（北京时间）  
适用：下一位开发者或 AI 接手 PlayLog，使用最新 PR 分支（如已合并，重新核对 main）。

## 当前基线与证据

- 仓库：Darkspace-As/PlayLog（私有）。
- 最新已回归的产品代码：本轮 R2 发现与足迹/统计提交（查看本文件所在分支最新 Git 日志）；进入本轮的已测试基线为 `fa1df43`。
- 本轮开发开始时 PR #1 的 HEAD：`fa1df43`；main：`ea6b48c`。工作分支：`fix/web-storage-durability`；[PR #1](https://github.com/Darkspace-As/PlayLog/pull/1) 尚未合并。
- 开始前重新确认实际 HEAD，因为本文件本身会随提交更新。分支内容优先于旧聊天、以前的 HEAD 或 main。
- 用户已确认按 [NEXT_WORK_PLAN.md](NEXT_WORK_PLAN.md) 的建议开展 R0–R2，并明确要求把计划与进度写入项目，供另一个 AI 接手。候选 C01–C06 的具体选型和 Build/Release 没有额外明确批准，暂不实施。
- 本轮回归：111 Python、22 Node、DST 和 Web 语法通过；历史 Linux 进程冒烟通过；Chromium 真实渲染缺二进制，iOS/真实账号/多设备未验收。

## 正在执行

| 阶段 | 状态 | 本轮任务 |
|---|---|---|
| R0 基线审查 | 源码基线通过 | 核对远程树、本地已取得的源码 SHA，回归通过；iOS 仅远端查看，未在此环境完整检出或构建 |
| R1 数据安全 | 源码与夹具完成；实测待办 | Web Locks 单写入页面、原始快照检查、storage 事件、pagehide/BFCache 保护，新增 web-multitab.test.js；扩展真实双标签页脚本（未运行到页面）；旧缓存混合版本与无锁竞争仍待验收 |
| R2 UI 规范 | 今天/游戏库/游戏详情/发现/足迹统计源码及夹具通过；我的/设置与视觉待办 | [UI_SPEC.md](UI_SPEC.md)；详情分开实际记录与平台账号数据、明确版本、补录账号不歧义、个人草稿保护与保存回执、成就请求顺序；新增发现搜索草稿、地区/加载/失败/空态、提醒范围；足迹平台/游戏/设备与日历筛选同一数据口径，保留完整可编辑场次；保留 6 布局 8 配色 |
| R3 模块化 | 待后续 | 先抽核心边界再逐页迁移，保持 API 与数据兼容 |
| R4 功能精修 | 待后续 | 现有功能优先，新功能单独选型 |
| R5/R6 实机/发布 | 外部条件待满足 | 真浏览器、账号、设备与用户授权 |

## 下一位 AI 的具体顺序

1. 在有真实 Chromium/Safari 的隔离环境中，先跑双页面测试：同源两个标签（含 PWA）、写入与离线队列、关闭首标签、重读接管、BFCache、切换档案、旧缓存与新页面混用。**无 Web Locks 时 raw 检查和 storage 事件不是原子事务**；两个页面精确同时检查再写仍可能竞争。不得宣称 P0 全部清零或在生产数据上试验。旧客户端不遵守锁，升级时关闭全部旧页面；进一步可靠方案可评估 IndexedDB 事务，但不直接迁移旧用户数据。
2. 真实 Chromium 可用后运行扩展的 web-theme-browser.smoke.js，验证三宽度、六布局、搜索、空态、锁接管、详情和未保存草稿离开弹窗。发现与足迹/统计新增源码和夹具亦已实现；待真实浏览器复核五栏。下一批按 UI_SPEC.md 优先完善我的与设置（账号、设备、同步、备份、高级诊断），随后 R3。勿重复已完成的源码改造；未做真实视觉。个人草稿是当前表单内存保护，强制刷新、崩溃或安全屏替换不保证恢复；不要宣传跨页持久化草稿。
3. 在上述路径有充分测试后，R3 先提取 Web API/存储/同步核心的一个独立边界；每次更新加载顺序、静态白名单及缓存清单。
4. 真实浏览器、iOS Build、真实平台账号及两端同步按 RELEASE_CHECKLIST.md 保留门槛；未明确授权不执行构建、签名、发行或合并。

## 本轮新增边界

- `web-discover-flow.test.js`：快速切换关键词、地区及 429 后重试，旧结果不作为当前结果；浏览区与收藏商品区分开；标已读第二次请求须仍是同一档案和页面代次。手工刷新或重新进入可更新浏览，日常同步重绘不重复拉取；搜索草稿仅内存。Steam 浏览端点没有返回采集时间，界面明确可能缓存而不虚构更新时刻。真实 Steam 响应尚待验收。
- `web-footprint.test.js`：按平台、游戏/设备搜索，筛选日历排行与场次；默认当前期间，切换全部记录时日历仍统计当前期间；单日时长截取当天区间且重叠去重，而列表保留完整原始场次可编辑。零时长可编辑但不计统计。切换档案清除足迹/滚动统计视图筛选，年度报告进入指定日清除旧筛选。筛选本身不写入档案。
- 应用壳 v22；未加静态模块或服务端字段。实际浏览器、iOS 同类 UI 未验收/未改造。

## 快速定位

- Web：`web/app.js`（档案、同步、导航、页面）、`web/theme.js`、`web/style.css`、`web/discover.js`、`web/sw.js`。
- 服务端：`server.py`、`archive_history.py`、`device_access.py`、`player_journal.py`、`store_catalog.py`。
- 桌面：`tracker.py`、`tracker_store.py`、`desktop.pyw`，平台识别与快照导入相关模块。
- iOS：`ios/PlayLog.swift`、`ios/Appearance.swift`、`ios/Archive.swift`、`ios/PendingWrites.swift`、各 Feature Swift 文件；尚未进行 Xcode 真机验证。

## 回归入口（仓库根目录）

```sh
python3 -m unittest discover -p 'test*.py'
for f in *.test.js; do node "$f" || exit; done
TZ=America/New_York node stats.test.js
for f in web/*.js; do node --check "$f" || exit; done
python3 recorder_smoke.py
```

可选真实浏览器：隔离静态服务 `python3 -m http.server 8788 --bind 127.0.0.1 --directory web`，另终端 `PLAYLOG_TEST_URL=http://127.0.0.1:8788 node web-theme-browser.smoke.js`。必须具备可运行 Playwright/Chromium；本轮启动报 /usr/lib/chromium/chromium: not found。支持 CHROMIUM_PATH 指定可执行文件。脚本现在含真实双标签页、空态添加、游戏库搜索/筛选、详情窄屏与个人草稿确认、足迹筛选和当日返回、未连接发现页回归；仅允许隔离回环地址，阻止外部请求，禁用 SW（离线/PWA/BFCache/混合版本实际测试尚待补充）。不要用 VM 脚本替代实测。

## 交接约定

先读本文件，再读 [NEXT_WORK_PLAN.md](NEXT_WORK_PLAN.md)、[DEVELOPMENT_LOG.md](DEVELOPMENT_LOG.md) 和 [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md)。每阶段结束更新这里的真实状态、提交链接、具体待办；不将未确认的新功能标为已批准。没有持续后台任务的情况下，本文件由实施者在每轮实际工作时更新。
