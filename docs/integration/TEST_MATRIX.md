# 整合测试矩阵 · 第六轮

2026-12-24 · Windows Python 3.13、Chrome 与 Playwright，独立 WSL2 Ubuntu 24.04、Swift 6.1.2、Python 3.12 和 Node.js 18。使用合成数据和专用临时档案。结果只覆盖实际运行的环境。[第五轮记录](https://github.com/Darkspace-As/PlayLog/blob/767433b3b3084a256d05f78fd8f69a18548a34d5/docs/integration/TEST_MATRIX.md)

| Git 快照 | 实测范围 |
|---|---|
| f90f449f0018981fe0c8044cb5bcb7b3e9ac1111 | 首次 Linux 全量回归在 BookLog 编译时收到 Hangup，未计通过。重新解开同一份归档，完整重跑通过。另跑两组 HTTPS、Windows、Chrome、原生环境预检。此时影视 120 项、书籍 164 项 |
| b3ef8d4931e9d6c77408df8bf1410f0e4848e2c4 | 追加 Simkl 授权码、加密交换与宿主接线后，重新导出 git archive 并在隔离目录完整执行。下表是该快照结果。之后仅文档更新 |

## 可执行验证

先准备本地 [Swift Crypto 3.6.1](https://github.com/apple/swift-crypto/tree/a53a7e8f858902659d4784322bede34f4e49097e)、OpenSSL 3 开发文件、SQLite、zlib、Node.js、Python 和 psutil。PLAYLOG_SWIFT_CRYPTO 指向检出的库根目录。没有该变量时脚本会明确报告没有运行加密互通。两组 HTTPS 脚本仅在可使用私有挂载命名空间的临时 Linux 中执行，证书只在各自的回环进程中受信任。

~~~bash
export PLAYLOG_SWIFT_CRYPTO=/tmp/swift-crypto
bash tests/integration/check_portable.sh
bash tests/integration/book_dav_linux.sh
bash tests/integration/film_pairing_linux.sh
~~~

| 验证 | 结果 |
|---|---|
| python3 verify_source.py --integration --recorder --performance --swift-contract | Linux 144 项 Python 和 31 个 Node 脚本通过。含进程录制、服务回环、网络恢复、时区、性能、兼容合同 |
| python -W always::ResourceWarning -m unittest discover -s tests/python | Windows 144 项通过。跨系统不重复累计 |
| 游戏八个 Python 入口驱动 Swift | game_recovery 12、game_pc_receipts 5、game_accounts 4、game_peer_sync 4、game_relay 8、game_folder_runner 8、game_public_updates 7、game_journal 4，共 52 组。另跑搜索合同。包含手动四轮、过期和串线、中断、仅新增、历史保护和密码接口。详见[游戏测试](../development/GAMES_TEST_REPORT.md) |
| bash tests/integration/check_modules.sh | 512 组注册、37,044 组多窗口、1,024 组自动检查与浏览器许可、128 组后台权限。后台故障覆盖四种间隔、过期、重启、锁定、暂停和不及时退出的旧任务。调度器与权限另经 swiftc -swift-version 6 检查 |
| BookLog 的 swift test | 170 项通过，其中核心 164 项、非 SwiftUI 的文件保护适配器 6 项。1 万本、10 万日记录、5 万笔记的本次 Linux 耗时 6.942 秒。命令行样本 13/13。另有[独立进程与故障复测](../book/TEST_REPORT.md) |
| FilmLog 的 swift test | 125 项通过。模拟授权成功、拒绝和撤权、回调、权限扩大、分段失败与 20,001 部合成作品入库备份。零伪造观看事件。另见[严格编译记录](../film/TEST_REPORT.md) |
| [加密及恢复](../../tests/integration/backup_contract.swift) | Linux 用 Swift Crypto 与 OpenSSL 代替 Apple 平台库。Swift 解开 Node 样本，Node 解开实际三模块合成包并核对摘要。错误密码、截断、篡改、改写用途、同类差异、取消和受损成员均检查。测试库有实现专用导入的编译警告，未打包进 iOS |
| [联合增量测试](../../tests/integration/Modules/Sources/ModuleCheck/Incremental.swift) | 实际 SQLite 写入、书籍加密回传与 Trakt 重放并发。恢复档案保留收藏，不继承配对、条件请求、授权或其他模块历史。游戏联测提取实际编解码器与适配器，文件系统和系统选择器另验 |
| 书籍 HTTPS | 8 次只读请求。原脚本 6 次，加后台首次 200 与前台条件请求 304。暂停、停用和撤权无额外流量。系统唤醒和钥匙串由测试替身提供 |
| [影视 HTTPS](../../tests/integration/film_pairing_https.py) | 14 次请求。实际 URLSession、合成服务。核对临时配对、两页内容、账号不符、退出、拒绝、重定向、超限和 Cookie 隔离 |
| python -m tests.integration.simkl_discovery | [公开配置](https://simkl.com/.well-known/oauth-authorization-server) 返回 200，核对签发方、授权端点、公开客户端、S256、回调 iss、设备码、刷新和 media:read。无用户授权请求。早期无项目 User-Agent 的探测返回 403，正式项目检查通过 |
| python -c "import verify_source; verify_source.browser()" | 6 平台离线页面、320/390/1120 px、六布局、八配色、深浅色、玻璃开关、离线、Web Locks 与升级持久化。仅覆盖 Web |
| python -W always::ResourceWarning -m tests.integration.smoke --parallel | Chrome 两个独立会话交错编辑与重载，12/12 通过 |

## 原生与服务验收仍未执行

- check_native.sh、BookLog Tools/verify_native.sh 均退出 2，缺少 macOS、Xcode 26、iOS SDK 和模拟器。iOS 17 目标仅解析源码。清点 9 组主工程测试，PlayLog 单元 123、界面 21、BookLogDev 界面 16、FilmLogDev 界面 9，合计 **169 项未执行**。未生成原生截图、xcresult 或安装包。
- 在同一 SHA 使用 bash tests/integration/check_native.sh "$SIMULATOR_UDID" "$RESULTS_DIR"。实测 iPhone、iPad、iOS 17 与 26、原生返回、主题与动态字号、VoiceOver、系统浏览器回调与窗口切换、密码中断和大文件峰值。历史导航与视觉失败仍需同版本复验。
- 在脱敏副本和已获授权的设备上复核真实后端、双端恢复、Keychain、CryptoKit 与 CommonCrypto 对照样本、系统后台投递、锁屏、进程终止和网盘冲突。测试结果不证明真实服务权限、断电原子性或发行资格。
