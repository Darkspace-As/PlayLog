# 整合测试矩阵 · 2026-12-24 第二轮

本轮测试基线为 [游戏侧测试夹具修复后的整合提交](https://github.com/Darkspace-As/PlayLog/commit/b82eec9b001b17019c70f073ca9b69df54b1153c)。Swift 联编、独立 HTTPS 与浏览器运行在 f3db670c86b573b6a1e5d94e805e2ec81372e5b4。其后仅改游戏 Python 测试夹具与测试文档。两版 iOS 源码、Swift 测试、整合脚本和 Web 内容相同。全量 Python 和游戏合同使用 b82eec9b001b17019c70f073ca9b69df54b1153c。旧结果保留在 [上一轮矩阵](https://github.com/Darkspace-As/PlayLog/blob/fd19b229ba555eaf42434bd0696c1fc4db0fcb64/docs/integration/TEST_MATRIX.md)。

使用合成记录、独立临时目录与回环网络。Windows 上运行 Chrome 与 Python 3.13，临时 WSL2 Ubuntu 24.04 上运行 Swift 6.1.2、Python 3.12 与 Node 18。没有使用真实私人档案或第三方凭据。

## 实际通过

| 命令或测试 | 可复查结果 |
|---|---|
| `python3 verify_source.py --integration --recorder --performance --swift-contract` | Linux 139 项 Python、31 个 Node 脚本、DST、JS 语法、真实合成进程、HTTP 队列、回执丢失和 409、恢复与断线重连、性能基准和 Swift 基础合同通过 |
| `python -W always::ResourceWarning -m unittest discover -s tests/python` | Windows 139 项全过。复核完整退出日志，未出现 ResourceWarning、WinError 32 或清理异常。早期临时库占用的原因和修复见 [游戏报告](../development/GAMES_TEST_REPORT.md) |
| `python3 -m tests.integration.game_recovery` | 9 组。目录中断、十万条回执、重放、连接隔离、待提交记录、诊断、分组、成就和智能列表 |
| `python3 -m tests.integration.game_journal` | 4 组。互传预检、旧窗口、损坏的响应、错误回执与权限边界。使用模型源码和替代网络响应，未实测 Keychain |
| `cat ios/StoreSearch.swift ios-search-contract.swift \| swift -` | 搜索、产品身份、别名、分页、歧义、图片及成就边界通过 |
| `bash tests/integration/check_modules.sh` | 512 组常规状态，37,044 组窗口更新组合。授权、过期、时区、撤权和停用时的阅读摘要。双包同进程链接和真实 SQLite 快照，验证 CRC、摘要、异库、错误标签、截断、分批添加失败、符号链接、恢复和账号隔离。iOS 目标仅做语法解析 |
| 同脚本 BookLog 核心 XCTest | 114 项，0 失败。含档案切换、旧授权、隐私暂停、DAV 节流、冲突与手工历史。规模测试 10,000 本书、100,000 条每日记录、50,000 条笔记合计 7.648 秒，限该环境 |
| 同脚本 FilmLog 核心 XCTest | 57 项，0 失败。含空档恢复、非空只增合并、跨连接失效、冲突保留、写入回滚与年度和月度分段 |
| `bash tests/integration/book_dav_linux.sh` | 另 1 项真实 HTTPS 回环通过。6 个只读请求覆盖目录、条件 GET、304、拒绝跳转、401 和长度限制。仅一次性 Linux 的子进程使用私有挂载和合成测试证书，未改变主机信任 |
| `python -c "import verify_source; verify_source.browser()"` | Windows Playwright 与 Chrome。六平台合成页面，320、390、1120 px，六布局、八配色、深浅色、玻璃开关、持久化、Web Locks、离线与 Service Worker 升级保留记录。范围限 Web |

## 只完成测试清点和预检

- python3 -m tests.integration.ios_validation_plan --matrix 验证宿主 9 组测试分配，18 个 UI 方法无遗漏。python3 -m tests.integration.native_evidence --scheme 分别指定 PlayLog、BookLogDev、FilmLogDev，发现 100 个主应用单元测试、18 个主应用界面测试、10 个书籍开发宿主界面测试、3 个影视开发宿主界面测试。**共 131 项未执行**。
- bash tests/integration/check_native.sh 和 bash ios/Modules/BookLog/Tools/verify_native.sh 实际各退出 2。缺 macOS、Xcode 26、Apple SDK 和模拟器。未生成截图、xcresult 或安装包。新脚本在任一方案失败时仍尝试其他方案，检查方法是否恰好通过一次，校验主应用产物的 Bundle ID、设备族与多场景声明。
- Linux 组合包测试调用 sha256sum 和合成游戏输入。游戏模型预检另测。iOS 的 CryptoKit、真实互传编解码与 SwiftUI 文件选择、快捷指令、本机解锁、主题、导航及辅助功能均待执行。合成日志只验证证据脚本，不计为 XCTest 成功。

## 阻塞与验收顺序

1. **原生编译**。实际运行 `bash tests/integration/check_native.sh` 在非 macOS 预检退出 2。缺 macOS、Xcode、iOS SDK、模拟器。历史 [51371472035](https://github.com/Darkspace-As/PlayLog/actions/runs/51371472035) 失败，涉及 navigation-appearance、navigation-resilience、visual-roots，navigation-library 取消。当前提交未触发 CI，不能沿用旧结果。
2. **本地原生回归**。在配有 Xcode 26、XcodeGen 和专用模拟器的 Mac 上，从同一提交运行 `bash tests/integration/check_native.sh "$SIMULATOR_UDID" "$RESULTS_DIR"`。检查 FilmLogDev、BookLogDev 与 PlayLog 三个方案的 xcresult 和附件。原生检查需要 iOS 26 的专用 iPhone 模拟器，旧系统与 iPad 另做兼容性检查。首次执行仍需验证脚本和实际日志格式。
3. **多应用视觉与行为**。检查 iPhone 小屏、iPad 分屏、iOS 17 与 26、深浅色、大字号、VoiceOver、减少动态效果、原生悬浮栏和边缘返回。检查从游戏三级页面返回、切往书籍再进入影视、返回原导航、重启记忆、禁用当前应用、重排、切换期间的异步回写、内存压力、草稿保存。检查失败页是否仍能切出。用两个 iPad 窗口同时修改排序、草稿和已记住的连接，核验旧档案的回写与摘要均被拦截。测试锁屏请求、撤权、系统快捷指令注册与来源隐私暂停。
4. **数据与授权**。用脱敏历史样本演练原游戏升级、目录中断、回滚、PC ZIP/JSON 双端交换、Keychain 撤销、文件提供器和各模块备份。实际账号、真实网盘、Reeden 来源版本与隐私语义、影视账号映射与限流、通知和设备间冲突未验。仅在明确授权范围测试，不上传私人档案。
5. **候选前置**。明确跨设备同步、非空恢复的人工回退路径和其他未完功能的发行范围，审查第三方许可、署名和隐私清单。未获授权不得合并 main、触发远端 CI、正式签名或发行。
