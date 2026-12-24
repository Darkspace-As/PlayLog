# 整合测试矩阵 · 2026-12-24

执行源码 [2cfd7712a105d15cc65ef961b9a478fc1a66e611](https://github.com/Darkspace-As/PlayLog/commit/2cfd7712a105d15cc65ef961b9a478fc1a66e611)。后续文档提交未改变测试或运行源码。Windows 本机 Chrome 与临时 WSL2 Ubuntu 24.04，Swift 6.1.2，Python 3.12，Node 18。使用合成数据和临时数据库。公开查询仅测试公开书目与商店，未读取真实账号。

## 已执行

| 命令或测试 | 实际结果 |
|---|---|
| `python3 verify_source.py --integration --recorder --performance --swift-contract` | 136 个 Python 用例、31 个 Node 脚本、DST、语法检查均通过。真实合成进程、本机 HTTP 排队、丢失回执、409、重连、快照恢复和 10,000 条合成性能基准通过。场次、日期、旧备份、小程序合同通过 |
| `python3 -m tests.integration.game_recovery` | 目录中断与外部变化、错误设备、PC 投影重放及十万条回执往返、诊断日志、分组回退和损坏保护通过 |
| `cat ios/StoreSearch.swift ios-search-contract.swift \| swift -` | 本机 Steam 搜索、分页、歧义、别名、图片及公开成就边界通过。开发分支另做公开商店探测，详见 [游戏报告](../development/GAMES_TEST_REPORT.md) |
| `bash tests/integration/check_modules.sh` | 宿主 512 组状态组合、窗口选择、损坏偏好回退及组合包边界通过。双包同进程链接、同名并发写入、异库拒绝、字节不变、账号隔离和各自恢复通过。iOS 目标仅做语法解析 |
| 同脚本的 FilmLog 核心 XCTest | 49 项，0 失败。含分页、错库保护和空档恢复。见 [影视报告](../film/TEST_REPORT.md) |
| 同脚本的 BookLog 核心 XCTest | 98 项，0 失败。含书目查询合成响应、EPUB、迁移、隐私阻断、位置、月报与规模测试。10,000 本书、100,000 条每日记录、50,000 条笔记，用时 6.840 秒，不能作为设备指标。见 [书籍报告](../book/TEST_REPORT.md) |
| `bash tests/integration/book_dav_linux.sh` | 单独 1 项真实 HTTPS 回环通过。6 次只读请求，包含目录、条件 GET、304、拒绝跳转、401 与长度限制。独立挂载命名空间仅为子进程提供临时合成证书，未修改主机信任或跳过证书验证。限支持 unshare/mount 的一次性 Linux 环境 |
| `python -c "import verify_source; verify_source.browser()"` | 在 Windows 指定本机 Chrome 和 Playwright。六平台合成 DOM、320/390/1120 px、六布局八配色、深浅色、玻璃开关、Web Locks、离线及 Service Worker 升级保留记录均通过。仅覆盖 Web |
| `python3 -m tests.integration.ios_validation_plan --matrix` | 验证 9 组原生测试分配和 17 个宿主 UI 方法覆盖，无漏项。未启动 XCTest |
| `git diff --check 17c6eaa..HEAD` | 差异空白检查通过。agent 和 .github 工作流相对原 main 无修改 |

Linux 组合包测试调用系统 sha256sum。iOS 走 CryptoKit，需实际验证。账本合同在 Linux 原样运行缺 CryptoKit，游戏分支已另做临时兼容测试，不能抵扣原生验收。SwiftPM 在 Linux 不编译受 os(iOS) 条件保护的视图。

## 阻塞与验收顺序

1. **原生编译**。实际运行 `bash tests/integration/check_native.sh` 在非 macOS 预检退出 2。缺 macOS、Xcode、iOS SDK、模拟器。历史 [51371472035](https://github.com/Darkspace-As/PlayLog/actions/runs/51371472035) 失败，涉及 navigation-appearance、navigation-resilience、visual-roots，navigation-library 取消。当前提交未触发 CI，不能沿用旧结果。
2. **本地原生回归**。在配有 Xcode 26、XcodeGen 和专用模拟器的 Mac 上，从同一提交运行 `bash tests/integration/check_native.sh "$SIMULATOR_UDID" "$RESULTS_DIR"`。检查 FilmLogDev 构建、BookLogDev 9 个 UI 用例、PlayLog 单元和界面用例的 xcresult。首次执行仍需验证脚本本身。
3. **多应用视觉与行为**。检查 iPhone 小屏、iPad 分屏、iOS 17 与 26、深浅色、大字号、VoiceOver、减少动态效果、原生悬浮栏和边缘返回。检查从游戏三级页面返回、切往书籍再进入影视、返回原导航、重启记忆、禁用当前应用、重排、切换期间的异步回写、内存压力、草稿保存。检查失败页是否仍能切出。
4. **数据与授权**。用脱敏历史样本演练原游戏升级、目录中断、回滚、PC ZIP/JSON 双端交换、Keychain 撤销、文件提供器和各模块备份。实际账号、真实网盘、Reeden 来源版本与隐私语义、影视账号映射与限流、通知和设备间冲突未验。仅在明确授权范围测试，不上传私人档案。
5. **候选前置**。明确跨设备同步、非空恢复和其他未完功能的发行范围，审查第三方许可、署名和隐私清单。未获授权不得合并 main、触发远端 CI、正式签名或发行。
