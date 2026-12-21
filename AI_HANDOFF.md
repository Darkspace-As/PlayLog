# PlayLog · AI 接手说明

最后更新时间：2026-12-21（北京时间）  
适用：下一位开发者或 AI 接手 PlayLog，使用最新 PR 分支（如已合并，重新核对 main）。

## 当前基线与证据

- 仓库：Darkspace-As/PlayLog（私有）。
- 最新已回归的产品代码：本轮 R1/R2 提交（查阅本文件所在分支最新 Git 日志）。前一产品基线为 `f7a92a7`。
- 开发开始时 PR #1 的 HEAD：`6554262`；main：`ea6b48c`。工作分支：`fix/web-storage-durability`；[PR #1](https://github.com/Darkspace-As/PlayLog/pull/1) 尚未合并。
- 开始前重新确认实际 HEAD，因为本文件本身会随提交更新。分支内容优先于旧聊天、以前的 HEAD 或 main。
- 用户已确认按 [NEXT_WORK_PLAN.md](NEXT_WORK_PLAN.md) 的建议开展 R0–R2，并明确要求把计划与进度写入项目，供另一个 AI 接手。候选 C01–C06 的具体选型和 Build/Release 没有额外明确批准，暂不实施。
- 本轮回归：111 Python、18 Node、DST 和 Web 语法通过；历史 Linux 进程冒烟通过；Chromium 真实渲染缺二进制，iOS/真实账号/多设备未验收。

## 正在执行

| 阶段 | 状态 | 本轮任务 |
|---|---|---|
| R0 基线审查 | 源码基线通过 | 核对远程树、本地已取得的源码 SHA，回归通过；iOS 仅远端查看，未在此环境完整检出或构建 |
| R1 数据安全 | 源码与夹具完成；实测待办 | Web Locks 单写入页面、原始快照检查、storage 事件、pagehide/BFCache 保护，新增 web-multitab.test.js；真实多标签页、旧缓存混合版本与无锁竞争仍待验收 |
| R2 UI 规范 | 规范与小步可访问性调整完成；页面改造待办 | [UI_SPEC.md](UI_SPEC.md) 含五页结构、今天/游戏库线框、主题/状态和验收矩阵；已加同步 live region、导航/搜索名称、键盘焦点 |
| R3 模块化 | 待后续 | 先抽核心边界再逐页迁移，保持 API 与数据兼容 |
| R4 功能精修 | 待后续 | 现有功能优先，新功能单独选型 |
| R5/R6 实机/发布 | 外部条件待满足 | 真浏览器、账号、设备与用户授权 |

## 下一位 AI 的具体顺序

1. 在有真实 Chromium/Safari 的隔离环境中，先跑双页面测试：同源两个标签（含 PWA）、写入与离线队列、关闭首标签、重读接管、BFCache、切换档案、旧缓存与新页面混用。**无 Web Locks 时 raw 检查和 storage 事件不是原子事务**；两个页面精确同时检查再写仍可能竞争。不得宣称 P0 全部清零或在生产数据上试验。旧客户端不遵守锁，升级时关闭全部旧页面；进一步可靠方案可评估 IndexedDB 事务，但不直接迁移旧用户数据。
2. 依据 UI_SPEC.md 逐步改造今天首页（现有 draw 的 tab===0），再游戏库（tab===1），先确定性测试和视觉验收，注意主题、筛选、用户数据和现有 API。不要一轮重写整站。
3. 在上述路径有充分测试后，R3 先提取 Web API/存储/同步核心的一个独立边界；每次更新加载顺序、静态白名单及缓存清单。
4. 真实浏览器、iOS Build、真实平台账号及两端同步按 RELEASE_CHECKLIST.md 保留门槛；未明确授权不执行构建、签名、发行或合并。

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

可选真实浏览器：隔离静态服务 `python3 -m http.server 8788 --bind 127.0.0.1 --directory web`，另终端 `PLAYLOG_TEST_URL=http://127.0.0.1:8788 node web-theme-browser.smoke.js`。必须具备可运行 Playwright/Chromium；不要用 VM 脚本替代实测。

## 交接约定

先读本文件，再读 [NEXT_WORK_PLAN.md](NEXT_WORK_PLAN.md)、[DEVELOPMENT_LOG.md](DEVELOPMENT_LOG.md) 和 [RELEASE_CHECKLIST.md](RELEASE_CHECKLIST.md)。每阶段结束更新这里的真实状态、提交链接、具体待办；不将未确认的新功能标为已批准。没有持续后台任务的情况下，本文件由实施者在每轮实际工作时更新。
