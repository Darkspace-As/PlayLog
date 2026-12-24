# 整合测试矩阵 · 2026-12-24 第三轮

整合分支以合成数据回归。列出的提交可用于复现对应结果。[第二轮结果](https://github.com/Darkspace-As/PlayLog/blob/4816252b71c1e3caa8c1c85592aeba963c5c705b/docs/integration/TEST_MATRIX.md) 保留在历史中。

| 提交 | 本轮验证范围 |
|---|---|
| [56fd182](https://github.com/Darkspace-As/PlayLog/commit/56fd182b436eed430d2fd18806cbaa82e0f7c03f) | 首次联合回归、HTTPS、Windows 单测和 Chrome 布局 |
| [6794b2f](https://github.com/Darkspace-As/PlayLog/commit/6794b2fdfbb7dd29f7c2f09772f452cae8e1a60d) | 新版双会话回写先单独连续通过三次，随后并发复测出现连接失败 |
| [c421af1](https://github.com/Darkspace-As/PlayLog/commit/c421af11c33fc9a11f570e511e3e31a41f0cb2c4) | 修复无分类备份误报后，在 Git 快照复跑 Linux 联合回归、独立 HTTPS 及原生环境预检。此后 iOS 代码和合同未变 |
| [d65b237](https://github.com/Darkspace-As/PlayLog/commit/d65b237aed6f38f9539d41e47f208a90ad3c1a40) | 修复 Web 并发问题后复跑 Linux 源码检查、Windows 单测、Chrome 和并发双会话。此后仅改文档 |

使用合成记录、独立临时目录与回环网络。Windows 使用 Chrome 和 Python 3.13，临时 WSL2 Ubuntu 24.04 使用 Swift 6.1.2、Python 3.12 和 Node 18。仅游戏组的 Steam 公开商店检查访问了真实平台，未使用私人记录或第三方账号凭据。

## 实际通过

`bash tests/integration/check_portable.sh` 统一运行 Linux 源码检查、游戏专项、搜索、原生测试清点和模块联合回归。以下明细包含单独执行的 Windows、浏览器和 HTTPS 项目，同一测试跨系统执行不合并计数。

| 命令或测试 | 可复查结果 |
|---|---|
| `python3 verify_source.py --integration --recorder --performance --swift-contract` | Linux 140 项 Python、31 个 Node 脚本、DST、JS 语法、真实合成进程、HTTP 队列、回执丢失和 409、恢复与断线重连、性能基准和 Swift 基础合同通过 |
| `python -W always::ResourceWarning -m unittest discover -s tests/python` | Windows 140 项全过。复核完整退出日志，未出现 ResourceWarning、WinError 32 或清理异常。早期临时库占用的原因和修复见 [游戏报告](../development/GAMES_TEST_REPORT.md) |
| `python3 -m tests.integration.game_recovery` | 12 组。含目录中断与分块、回执、待提交记录、诊断、分组、成就、帮助检索、导航和辅助排序 |
| `python3 -m tests.integration.game_pc_receipts` | 4 组。PC 标记复核、缺失前序、冲突和跨格式重放 |
| `python3 -m tests.integration.game_accounts` | 4 组。授权、商品身份、封面、冲突及过期确认 |
| `python3 -m tests.integration.game_journal` | 4 组。互传预检、旧窗口、损坏的响应、错误回执与权限边界。使用模型源码和替代网络响应，未实测 Keychain |
| `cat ios/StoreSearch.swift ios-search-contract.swift \| swift -` | 搜索、产品身份、别名、分页、歧义、图片及成就边界通过 |
| `bash tests/integration/check_modules.sh` | 512 组常规状态，37,044 组窗口更新组合。授权、过期、时区、撤权和停用时的阅读摘要。新窗口偏好和辅助排序。双包同进程链接，真实 SQLite 快照及游戏互传编解码。验证重复字段、文件替换/增减、CRC、摘要、异库、错标、截断、选择提取、符号链接、恢复和账号隔离。iOS 目标仅做语法解析 |
| 同脚本 BookLog 核心 XCTest | 127 项，0 失败。含档案竞争、分享隐私、ISBN、日历、重读、旧授权和 DAV 节流。10,000 本书、100,000 条每日记录、50,000 条笔记初次联测为 18.601 秒，与浏览器并发复测时为 39.266 秒。模块修复后独立测试为 8.837 秒，运行负载不同，均不代表设备性能。另有 [20 次并发恢复](../book/TEST_REPORT.md) 均符合预期 |
| 同脚本 FilmLog 核心 XCTest | 68 项，0 失败。含 Trakt 分页与确认、跨连接失效、日历、冲突版本回切、写入回滚和月年统计。模块分支还在上海和洛杉矶时区各跑 68 项通过 |
| `bash tests/integration/book_dav_linux.sh` | 另 1 项真实 HTTPS 回环通过。6 个只读请求覆盖目录、条件 GET、304、拒绝跳转、401 和长度限制。仅一次性 Linux 的子进程使用私有挂载和合成测试证书，未改变主机信任 |
| `python -c "import verify_source; verify_source.browser()"` | Windows Playwright 与 Chrome。六平台合成页面，320、390、1120 px，六布局、八配色、深浅色、玻璃开关、持久化、Web Locks、离线与 Service Worker 升级保留记录。范围限 Web |
| `python -W always::ResourceWarning -m tests.integration.smoke` | Windows 上 Python Playwright 与 Chrome，两个隔离的 375 px 会话通过回环服务器新增记录、校验重叠时间、反向编辑笔记，重载后仍为同一条。单独运行连续 3 次通过。修复并发问题后 `python -m tests.integration.smoke --parallel` 同时运行最多 3 组，12/12 通过 |
| 游戏公开商店检查 | [游戏组运行记录](../development/GAMES_TEST_REPORT.md) 中两次公开分页各返回 25 项，搜索返回 25 项。未验证登录和归属 |

## 复测发现与修复

- 历史双会话测试使用旧菜单和固定延时。现在从“我的”进入“连接与同步”，验证深层页面隐藏主导航，先回到上层再切换。等到真实 POST 和界面同步成功后再从另一会话检查结果。
- Windows Python 3.13 监听队列默认值为 5。旧队列下并发冷启动 9 次中 2 次首屏 JS 连接被拒绝。自托管服务器和独立静态测试服务器在监听前将队列下限调整到 64，保留更大的系统默认值。没有改鉴权、业务协议或测试超时。
- `booklog-reeden-check DevHost/Fixtures/synthetic-ui.red` 首次导入和再次去重均正确，随后因要求分类非空而退出 1。已按输入逐个比对可选分类和关联书数，按来源年份核对月度统计与海报。`bash tests/integration/check_modules.sh` 增加两套 CLI 复测。演示数据保留两条原始事件，汇总 5,400 秒。无分类的 .red 样本首次新增 5 行，重复 5 行，汇总 3,600 秒。`python3 -B Tools/verify_reeden_check.py <检查器路径>` 覆盖 5 个有效样例及 8 个应拒绝的输入，含 507 本书的分页、跨年度统计和隐私拒绝。

## 只完成测试清点和预检

- python3 -m tests.integration.ios_validation_plan --matrix 验证宿主 9 组测试分配，19 个 UI 方法无遗漏。python3 -m tests.integration.native_evidence --scheme 分别指定 PlayLog、BookLogDev、FilmLogDev，发现 107 个主应用单元测试、19 个主应用界面测试、13 个书籍开发宿主界面测试、5 个影视开发宿主界面测试。**共 144 项未执行**。
- bash tests/integration/check_native.sh 和 bash ios/Modules/BookLog/Tools/verify_native.sh 实际各退出 2。缺 macOS、Xcode 26、Apple SDK 和模拟器。未生成截图、xcresult 或安装包。新脚本在任一方案失败时仍尝试其他方案，检查方法是否恰好通过一次，校验主应用产物的 Bundle ID、设备族与多场景声明。
- Linux 组合包测试调用 sha256sum，编译实际 MobileTransfer 编解码、模型及预检方法，省略账号初始化、设备读取、SwiftUI 和加密框架。iOS 的 CryptoKit、NSFileCoordinator、文件保护与 SwiftUI 文件选择、快捷指令、本机解锁、主题、导航及辅助功能均待执行。合成日志只验证证据脚本，不计为 XCTest 成功。

## 阻塞与验收顺序

1. **原生编译**。实际运行 `bash tests/integration/check_native.sh` 在非 macOS 预检退出 2。缺 macOS、Xcode、iOS SDK、模拟器。历史 [51371472035](https://github.com/Darkspace-As/PlayLog/actions/runs/51371472035) 失败，涉及 navigation-appearance、navigation-resilience、visual-roots，navigation-library 取消。当前提交未触发 CI，不能沿用旧结果。
2. **本地原生回归**。在配有 Xcode 26、XcodeGen 和专用模拟器的 Mac 上，从同一提交运行 `bash tests/integration/check_native.sh "$SIMULATOR_UDID" "$RESULTS_DIR"`。检查 FilmLogDev、BookLogDev 与 PlayLog 三个方案的 xcresult 和附件。原生检查需要 iOS 26 的专用 iPhone 模拟器，旧系统与 iPad 另做兼容性检查。首次执行仍需验证脚本和实际日志格式。
3. **多应用视觉与行为**。检查 iPhone 小屏、iPad 分屏、iOS 17 与 26、深浅色、大字号、VoiceOver、减少动态效果、原生悬浮栏和边缘返回。检查 FAQ 分类深入和逐级返回、新窗口指定启动项优先级、组合备份逐项提取、从游戏三级页面返回、切往书籍再进入影视、返回原导航、重启记忆、禁用当前应用、重排、切换期间的异步回写、内存压力、草稿保存。检查失败页是否仍能切出。用两个 iPad 窗口同时修改排序、草稿和已记住的连接，核验旧档案的回写与摘要均被拦截。测试锁屏请求、撤权、系统快捷指令注册与来源隐私暂停。
4. **数据与授权**。用脱敏历史样本演练原游戏升级、目录中断、回滚、PC ZIP/JSON 双端交换、Keychain 撤销、文件提供器和各模块备份。实际账号、真实网盘、Reeden 来源版本与隐私语义、影视账号映射与限流、通知和设备间冲突未验。仅在明确授权范围测试，不上传私人档案。
5. **候选前置**。明确跨设备同步、非空恢复的人工回退路径和其他未完功能的发行范围，审查第三方许可、署名和隐私清单。未获授权不得合并 main、触发远端 CI、正式签名或发行。
