# 整合测试矩阵 · 2026-12-24 第五轮

[第四轮记录](https://github.com/Darkspace-As/PlayLog/blob/f166092d13891dc854088f9f3d189042aeda9277/docs/integration/TEST_MATRIX.md) 保留在对应提交。第五轮已具备原生联调基础，尚未达到发行准入。

| 测试版本 | 覆盖范围 |
|---|---|
| [1370f3c](https://github.com/Darkspace-As/PlayLog/commit/1370f3cde09e02b1d7e4dd2375c0067efc036c99) | 三个模块最后一次业务提交合入后，运行 Linux 全量回归、HTTPS、Windows 单测、Chrome 布局与并发测试 |
| [df7452a](https://github.com/Darkspace-As/PlayLog/commit/df7452adaa468a277f8f45a01d6e74ec8fa2ac77) | 总控补充 Simkl 暂停文案、后台状态 VoiceOver 标签及模块文档后，重新导出 Git 快照，复跑 Linux 全量回归、HTTPS 和原生环境预检。此后只更新总控文档 |

Windows 主机使用 Chrome、Playwright 和 Python 3.13。临时 WSL2 Ubuntu 24.04 使用 Swift 6.1.2、Python 3.12 和 Node 18。数据库与账号使用合成数据。HTTPS 回环使用私有挂载下的测试证书，未更改宿主信任。另以无凭据 GET 读取 Simkl 公开发现配置，不涉及个人记录。

## 实际通过

`bash tests/integration/check_portable.sh` 运行 Linux 源码、游戏专项、搜索、原生测试清点和双包联合检查。Windows、浏览器和 HTTPS 单独执行。相同测试跨系统或重复执行不合并成新增用例数。

| 命令或测试 | 结果与范围 |
|---|---|
| `python3 verify_source.py --integration --recorder --performance --swift-contract` | Linux 143 项 Python、31 个 Node 脚本、时区、JS 语法、真实合成进程、HTTP、断线恢复、性能采样和 Swift 合同 |
| `python -W always::ResourceWarning -m unittest discover -s tests/python` | Windows 143 项通过。复核日志无 ResourceWarning、WinError 或退出清理异常 |
| `python3 -m tests.integration.game_public_updates` | 7 组。部分成功的窗口通知、迟到请求、冷却、账号撤权、平台身份、重试和累计值保护 |
| 同命令分别指定 game_recovery、game_pc_receipts、game_accounts、game_journal | 12、5、4、4 组，与上一行及下行合计 40 组。覆盖历史回放、受损回执、多范围游标、账号与商品边界、互传和日志。部分使用提取的 Swift 声明和替代端点。详见[游戏记录](../development/GAMES_TEST_REPORT.md) |
| `python3 -m tests.integration.game_peer_sync` 与 `python3 -m tests.integration.game_folder_runner` | 各 4 组。旧快照、缺项、回退、过期预览、取消、撤权、故障后继续、本机已删项不重复补回。执行实际合并与接收逻辑，平台存储和文件服务为替身 |
| `cat ios/StoreSearch.swift ios-search-contract.swift \| swift -` | 商品身份、别名、排序、重复归属和分页边界 |
| `bash tests/integration/check_modules.sh` | 512 组注册与恢复、37,044 组多窗口编辑、1,024 组前台策略、128 组后台授权组合。真实隔离偏好域重新打开、旧版本确认、拒绝写入和损坏修复。双包联编，检查摘要授权、游戏互传字段、文件替换、CRC、重复、错标、符号链接、选择提取和独立恢复。iOS 目标仅做语法解析 |
| 同脚本 BookLog 核心 XCTest 与命令行 | 150 项，0 失败。含 13 项后台专项。[书籍分支](../book/TEST_REPORT.md)另做 60 次并发取消等故障复验。最终复测 10,000 本书、100,000 条日记录、50,000 条笔记，7.171 秒。不能推断真机性能。命令行 13 个样例通过，5 个有效、8 个预期拒绝。Demo 5,400 秒、2 个原始事件 |
| 同脚本 FilmLog 核心及授权控制器 XCTest | 96 项，0 失败。包含 Simkl 授权、退避、超时、增量、回滚、换号、跨窗口、权限与保存故障。使用合成替身，不含 Apple Security 框架。[影视记录](../film/TEST_REPORT.md) |
| `bash tests/integration/book_dav_linux.sh` | 两项实际 HTTPS 回环共 8 次只读请求。原有 6 次检查认证、条件读取、拒绝跳转、401 和长度限制。新增宿主与模块联测，模拟系统投递和授权存储，实际请求后台 GET 200 和前台条件 GET 304。暂停、停用和撤权时没有多余流量。没有使用真实网盘 |
| `python -m tests.integration.simkl_discovery` | 单独访问 [Simkl 发现文档](https://simkl.com/.well-known/oauth-authorization-server) 返回 HTTP 200。授权设备、令牌与撤销地址、设备码和刷新授权类型及 media:read 匹配。另测错误端点、重复键及缺失范围。没有提交 Client ID、授权请求或令牌 |
| `python -c "import verify_source; verify_source.browser()"` | Windows Chrome 六平台离线页面、320 / 390 / 1120 px、六布局、八配色、深浅色、玻璃开关、持久化、Web Locks、离线和 Service Worker 更新。仅覆盖 Web |
| `python -W always::ResourceWarning -m tests.integration.smoke --parallel` | 最终版本额外 12/12 通过，并行上限 3。两个独立 375 px 会话新增记录、核对时间重叠、反向编辑笔记并重载，确认只保留一条 |

## 故障复验

- 用 `swiftc -swift-version 6 ios/AppShell/{ModuleRegistry,AutomaticChecks,BookWake}.swift tests/integration/book_wake.swift -o /tmp/book-wake6 && /tmp/book-wake6` 复验后台调度。Swift 6 严格模式发现异步操作的隔离声明和测试初始化问题，明确主线程及工厂方法后通过。默认 Swift 5 语言模式也通过。覆盖过期回调、重复投递、前台抢占、无权限、拒绝排队、锁定、重启后过早投递和失败退避。只模拟系统交付，未执行 BGTaskScheduler。
- [目录接收](../development/GAMES_TEST_REPORT.md) 旧回执与新进度分别校验。先恢复配对再换号或撤销不能重用旧的确认。个人资料写入失败后重试，不能恢复用户在已完成步骤之后删除的账号或记录。多个存储与标记文件不是单一事务。
- [联合测试](../../tests/integration/Modules/Sources/ModuleCheck/Incremental.swift) 核对书籍与影视同名同标识并发入库、连接更换、重复 Trakt 事件、未知时长、错库拒绝、恢复后回执隔离及导出内容。书籍与游戏均保留历史协议测试。
- Simkl 配置验证不能代替真实用户同意。设备授权专页与总览对 PKCE 的描述存在差异。当前实现按设备端点示例，不内嵌客户端私钥，需使用已注册客户端验证真实授权、轮询、刷新和远端撤销。

## 只完成测试清点和预检

- python3 -m tests.integration.ios_validation_plan --matrix 验证宿主 9 组测试分配，21 个 UI 方法无遗漏。python3 -m tests.integration.native_evidence --scheme 分别指定 PlayLog、BookLogDev、FilmLogDev，发现 118 个主应用单元测试、21 个主应用界面测试、15 个书籍开发宿主界面测试、8 个影视开发宿主界面测试。**共 162 项未执行**。
- bash tests/integration/check_native.sh 和 bash ios/Modules/BookLog/Tools/verify_native.sh 实际各退出 2。缺 macOS、Xcode 26、Apple SDK 和模拟器。未生成截图、xcresult 或安装包。脚本在任一方案失败时仍尝试其他方案，检查方法是否恰好通过一次，校验主应用产物的 Bundle ID、设备族、多场景和后台任务声明。
- Linux 组合包测试调用 sha256sum，编译实际 MobileTransfer 编解码、模型及预检方法，省略账号初始化、设备读取、SwiftUI 和加密框架。iOS 的 CryptoKit、NSFileCoordinator、文件保护与 SwiftUI 文件选择、快捷指令、本机解锁、主题、导航及辅助功能均待执行。合成日志只验证证据脚本，不计为 XCTest 成功。

## 阻塞与验收顺序

1. **原生编译**。实际运行 `bash tests/integration/check_native.sh` 在非 macOS 预检退出 2。缺 macOS、Xcode、iOS SDK、模拟器。历史 [51371472035](https://github.com/Darkspace-As/PlayLog/actions/runs/51371472035) 失败，涉及 navigation-appearance、navigation-resilience、visual-roots，navigation-library 取消。当前提交未触发 CI，不能沿用旧结果。
2. **本地原生回归**。在配有 Xcode 26、XcodeGen 和专用模拟器的 Mac 上，从同一提交运行 `bash tests/integration/check_native.sh "$SIMULATOR_UDID" "$RESULTS_DIR"`。检查 FilmLogDev、BookLogDev 与 PlayLog 三个方案的 xcresult 和附件。原生检查需要 iOS 26 的专用 iPhone 模拟器，旧系统与 iPad 另做兼容性检查。首次执行仍需验证脚本和实际日志格式。
3. **多应用视觉与行为**。检查 iPhone 小屏、iPad 分屏、iOS 17 与 26、深浅色、大字号、VoiceOver、减少动态效果、原生悬浮栏和边缘返回。检查 FAQ 分类深入和逐级返回、新窗口指定启动项优先级、组合备份逐项提取、从游戏三级页面返回、切往书籍再进入影视、返回原导航、重启记忆、禁用当前应用、重排、切换期间的异步回写、内存压力、草稿保存。检查失败页是否仍能切出。用两个 iPad 窗口同时修改排序、草稿和已记住的连接，核验旧档案的回写与摘要均被拦截。检查失活遮挡、自动检查暂停与撤销、全局恢复保留单项选择。测试挂起、冷启动、过期时限、任务权限变化、锁屏请求、撤权、系统快捷指令注册与来源隐私暂停。
4. **数据与授权**。用脱敏历史样本演练原游戏升级、目录中断、回滚、PC ZIP/JSON 双端交换、Keychain 撤销、文件提供器和各模块备份。实际账号、真实网盘、Reeden 来源版本与隐私语义、影视账号映射与限流、通知和设备间冲突未验。仅在明确授权范围测试，不上传私人档案。
5. **候选前置**。明确跨设备同步、非空恢复的人工回退路径和其他未完功能的发行范围，审查第三方许可、署名和隐私清单。未获授权不得合并 main、触发远端 CI、正式签名或发行。
