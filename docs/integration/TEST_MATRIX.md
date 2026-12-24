# 整合测试矩阵 · 2026-12-24 第四轮

[第三轮记录](https://github.com/Darkspace-As/PlayLog/blob/7c4c55ee02e6a0da6eeeff0bdd795a1c1faa1b66/docs/integration/TEST_MATRIX.md) 保留在对应版本。当前结论为可进入原生联调，发行条件未满足。

| 提交 | 验证范围 |
|---|---|
| [e1ed4ce](https://github.com/Darkspace-As/PlayLog/commit/e1ed4ceb620edcf7297a3a5384a6a745bd4a938a) | 第一次集成回归。Windows 双会话并发 11/12，保留这一失败结果 |
| [97ccfc8](https://github.com/Darkspace-As/PlayLog/commit/97ccfc835be02767e87ba5ce234627d83d8e97b7) | 重载后等待当次档案同步完成，修订的测试连续三批 36/36 |
| [8847f3b](https://github.com/Darkspace-As/PlayLog/commit/8847f3beeed64aa6931b2e23752b610b1f58df93) | 增加偏好写入拒绝测试和窗口重挂载保护后，对最终代码复跑整套本地检查。之后只改文档 |

Windows 主机使用 Chrome、Playwright 和 Python 3.13。临时 WSL2 Ubuntu 24.04 使用 Swift 6.1.2、Python 3.12 和 Node 18。Linux 全量运行从上表中的提交用 git archive 导出。使用合成样例、临时目录和回环服务。未使用私人凭据或真实档案。

## 实际通过

`bash tests/integration/check_portable.sh` 运行 Linux 源码、游戏专项、搜索、原生测试清点和双包联合检查。Windows、浏览器和 HTTPS 单独执行。相同测试跨系统或重复执行不合并成新增用例数。

| 命令或测试 | 结果与范围 |
|---|---|
| `python3 verify_source.py --integration --recorder --performance --swift-contract` | Linux 141 项 Python、31 个 Node 脚本、时区、JS 语法、真实合成进程、HTTP、断线恢复、性能采样和 Swift 合同 |
| `python -W always::ResourceWarning -m unittest discover -s tests/python` | Windows 141 项通过。复核日志无 ResourceWarning、WinError 或退出清理异常 |
| `python3 -m tests.integration.game_public_updates` | 7 组。部分成功的窗口通知、迟到请求、冷却、账号撤权、平台身份、重试和累计值保护 |
| 同命令分别指定 game_recovery、game_pc_receipts、game_accounts、game_journal | 12、5、4、4 组，与上一行合计 32 组。覆盖历史回放、受损回执、多范围游标、账号与商品边界、互传和日志。部分使用提取的 Swift 声明和替代端点。详见[游戏记录](../development/GAMES_TEST_REPORT.md) |
| `cat ios/StoreSearch.swift ios-search-contract.swift \| swift -` | 商品身份、别名、排序、重复归属和分页边界 |
| `bash tests/integration/check_modules.sh` | 512 组注册与恢复、37,044 组多窗口编辑、1,024 组自动检查状态。真实隔离偏好域重新打开、旧版本确认、拒绝写入和损坏修复。双包联编，检查摘要授权、游戏互传字段、文件替换、CRC、重复、错标、符号链接、选择提取和独立恢复。iOS 目标仅做语法解析 |
| 同脚本 BookLog 核心 XCTest 与命令行 | 137 项，0 失败。合成规模 10,000 本书、100,000 条日记录、50,000 条笔记。模块独立运行 7.777 秒，整合复测 8.645 秒，不能推断真机性能。[模块另跑 60 次取消和并发场景](../book/TEST_REPORT.md)。13 个 CLI 样例通过，含 5 个有效、8 个预期拒绝。无分类样本新增 5 行，重复 5 行，汇总 3,600 秒。演示样本保留 2 个原始事件，汇总 5,400 秒 |
| 同脚本 FilmLog 核心 XCTest | 79 项，0 失败。覆盖 Trakt 跨会话位置、活动和翻页变化、旧位置清除、原地恢复回滚、Jellyfin 身份和旧账号键歧义等。[影视记录](../film/TEST_REPORT.md) |
| `bash tests/integration/book_dav_linux.sh` | 独立 HTTPS 回环 1 项，6 次只读请求。验证目录、条件 GET、304、跳转拒绝、401 和长度上限。临时 Linux 私有挂载使用测试证书，未修改主机信任 |
| `python -c "import verify_source; verify_source.browser()"` | Windows Chrome 六平台离线页面、320 / 390 / 1120 px、六布局、八配色、深浅色、玻璃开关、持久化、Web Locks、离线和 Service Worker 更新。仅覆盖 Web |
| `python -W always::ResourceWarning -m tests.integration.smoke --parallel` | 最终版本额外 12/12 通过，并行上限 3。两个独立 375 px 会话新增记录、核对时间重叠、反向编辑笔记并重载，确认只保留一条 |

## 复测发现与修复

- 首轮双会话测试中一组记录回写已成功，浏览器关闭时仍有个人档案响应在发送，服务端报告 WinError 10053。此前测试可能读到上一次“已同步”或先出现的记录。现在核对写入响应，重载后等当次书架 GET 并检查同步状态结束，再编辑或关闭。未改变超时、重试、生产服务器或异常判定。
- [同标识联合测试](../../tests/integration/Modules/Sources/ModuleCheck/Incremental.swift) 以同一个 UUID 和同名作品并行运行书籍与影视导入。核对 304、连接变化、Trakt 重放、未知时长、外部账号隔离、备份中无测试凭据和端点、书籍恢复后第一次读取不复用旧回执。使用替代 DAV 传输及合成 Trakt 响应，实际执行两个模块的入库和导出代码。
- 联测通过后另以 `ModuleCheck ios/Modules/BookLog/DevHost/Fixtures/synthetic-ui.red` 并行上限 3 复跑 24 次。每次使用独立临时数据库，检查联合导入及两个恢复路径。进程之间没有共享写入数据库。

## 只完成测试清点和预检

- python3 -m tests.integration.ios_validation_plan --matrix 验证宿主 9 组测试分配，20 个 UI 方法无遗漏。python3 -m tests.integration.native_evidence --scheme 分别指定 PlayLog、BookLogDev、FilmLogDev，发现 113 个主应用单元测试、20 个主应用界面测试、14 个书籍开发宿主界面测试、6 个影视开发宿主界面测试。**共 153 项未执行**。
- bash tests/integration/check_native.sh 和 bash ios/Modules/BookLog/Tools/verify_native.sh 实际各退出 2。缺 macOS、Xcode 26、Apple SDK 和模拟器。未生成截图、xcresult 或安装包。新脚本在任一方案失败时仍尝试其他方案，检查方法是否恰好通过一次，校验主应用产物的 Bundle ID、设备族与多场景声明。
- Linux 组合包测试调用 sha256sum，编译实际 MobileTransfer 编解码、模型及预检方法，省略账号初始化、设备读取、SwiftUI 和加密框架。iOS 的 CryptoKit、NSFileCoordinator、文件保护与 SwiftUI 文件选择、快捷指令、本机解锁、主题、导航及辅助功能均待执行。合成日志只验证证据脚本，不计为 XCTest 成功。

## 阻塞与验收顺序

1. **原生编译**。实际运行 `bash tests/integration/check_native.sh` 在非 macOS 预检退出 2。缺 macOS、Xcode、iOS SDK、模拟器。历史 [51371472035](https://github.com/Darkspace-As/PlayLog/actions/runs/51371472035) 失败，涉及 navigation-appearance、navigation-resilience、visual-roots，navigation-library 取消。当前提交未触发 CI，不能沿用旧结果。
2. **本地原生回归**。在配有 Xcode 26、XcodeGen 和专用模拟器的 Mac 上，从同一提交运行 `bash tests/integration/check_native.sh "$SIMULATOR_UDID" "$RESULTS_DIR"`。检查 FilmLogDev、BookLogDev 与 PlayLog 三个方案的 xcresult 和附件。原生检查需要 iOS 26 的专用 iPhone 模拟器，旧系统与 iPad 另做兼容性检查。首次执行仍需验证脚本和实际日志格式。
3. **多应用视觉与行为**。检查 iPhone 小屏、iPad 分屏、iOS 17 与 26、深浅色、大字号、VoiceOver、减少动态效果、原生悬浮栏和边缘返回。检查 FAQ 分类深入和逐级返回、新窗口指定启动项优先级、组合备份逐项提取、从游戏三级页面返回、切往书籍再进入影视、返回原导航、重启记忆、禁用当前应用、重排、切换期间的异步回写、内存压力、草稿保存。检查失败页是否仍能切出。用两个 iPad 窗口同时修改排序、草稿和已记住的连接，核验旧档案的回写与摘要均被拦截。检查失活遮挡、自动检查暂停与撤销、全局恢复保留单项选择。测试锁屏请求、撤权、系统快捷指令注册与来源隐私暂停。
4. **数据与授权**。用脱敏历史样本演练原游戏升级、目录中断、回滚、PC ZIP/JSON 双端交换、Keychain 撤销、文件提供器和各模块备份。实际账号、真实网盘、Reeden 来源版本与隐私语义、影视账号映射与限流、通知和设备间冲突未验。仅在明确授权范围测试，不上传私人档案。
5. **候选前置**。明确跨设备同步、非空恢复的人工回退路径和其他未完功能的发行范围，审查第三方许可、署名和隐私清单。未获授权不得合并 main、触发远端 CI、正式签名或发行。
