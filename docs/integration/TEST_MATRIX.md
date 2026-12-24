# 整合测试矩阵 · 第九轮

2026-12-24 · Windows Python 3.13、Chrome 与 Playwright，独立 WSL2 Ubuntu 24.04、Swift 6.1.2、Python 3.12 和 Node.js 18。使用合成数据和专用临时档案。结果只覆盖实际运行的环境。[第八轮记录](https://github.com/Darkspace-As/PlayLog/blob/dc63c9587fea33c07c9c6ce84c60969deb7a965a/docs/integration/TEST_MATRIX.md)

运行时代码和联合验证基线为 [2fa4599ff7f09fb92119ff784355337307140e73](https://github.com/Darkspace-As/PlayLog/commit/2fa4599ff7f09fb92119ff784355337307140e73)。从 git archive 解包到独立临时目录执行 Linux 回归和三套隔离 HTTPS 测试。Windows 侧运行相同源码，使用已安装的 Playwright 和 Chrome。其后仅合入模块文档并更新总控文档。开发期一次联合构建中，临时传输替身缺少新增网络偏好的构造参数。更新替身后重编，控制器联测和隔离 HTTPS 回归通过。受试库为合成 SQLite，运行时间包含当时并行任务的影响。

## 可执行验证

先准备本地 [Swift Crypto 3.6.1](https://github.com/apple/swift-crypto/tree/a53a7e8f858902659d4784322bede34f4e49097e)、OpenSSL 3 开发文件、SQLite、zlib、Node.js、Python 和 psutil。PLAYLOG_SWIFT_CRYPTO 指向检出的库根目录。没有该变量时脚本会明确报告没有运行加密互通。PLAYLOG_CLOUD_TLS=1 使联合模块测试额外运行 15 次影视双库回环请求。没有挂载隔离权限时请勿设置该选项。三组 HTTPS 脚本仅在可使用私有挂载命名空间的临时 Linux 中执行，证书只在各自的回环进程中受信任。

~~~bash
export PLAYLOG_SWIFT_CRYPTO=/tmp/swift-crypto
export PLAYLOG_CLOUD_TLS=1
bash tests/integration/check_portable.sh
bash tests/integration/book_dav_linux.sh
bash tests/integration/film_pairing_linux.sh
bash tests/integration/cloud_https_linux.sh
~~~

| 验证 | 结果 |
|---|---|
| python3 verify_source.py --integration --recorder --performance --swift-contract | Linux 145 项 Python 和 31 个 Node 脚本通过。含进程录制、服务回环、网络恢复、时区、性能、兼容合同 |
| python -W always::ResourceWarning -m unittest discover -s tests/python | Windows 145 项通过。跨系统不重复累计 |
| 游戏九个 Python 入口驱动 Swift | game_recovery 12、game_pc_receipts 5、game_accounts 4、game_peer_sync 4、game_relay 8、game_cloud 17、game_folder_runner 8、game_public_updates 11、game_journal 4，共 73 组。10,001 条合成记录做上传前核对时，主执行器上的 5 ms 定时器触发 15 次。已覆盖末条损坏、过期发包与并发编辑、按账号检查、跨窗口撤权。没有在此计量真机帧率。另跑搜索合同。包含手动四轮、过期和串线、中断、仅新增、GOG 身份变化、合并超限、嵌套删除保护、完整落库后中断、独立授权、前驱复核、云文件回退、冷启动和密码接口。详见[游戏测试](../development/GAMES_TEST_REPORT.md) |
| bash tests/integration/check_modules.sh | 512 组注册、37,044 组多窗口、1,024 组自动检查与浏览器许可、128 组后台权限。后台故障覆盖四种间隔、过期、重启、锁定、暂停和不及时退出的旧任务。同一系统请求下验证五项独立许可、同档案互斥、冷启动顺序轮换、排队中撤权、最早时间、重启、旧批次、过期、拒绝和重试。调度器与权限另经 swiftc -swift-version 6 -warnings-as-errors 编译，测试程序连续 32 轮执行。覆盖真实退出前等待、排队中到期延期和不增加失败数 |
| BookLog 的 swift test | BOOKLOG_SCALE=1 运行 207 项，0 失败。含低空间、取消与旧配对、手工恢复和重读、自动蜂窝偏好及授权更新。1 万本、10 万日记录、5 万笔记合成档案导入、查询、校验与重复导入通过，本轮 ScaleTests 耗时 6.715 秒。13 组 CLI 样本。实际 HTTPS 回环分开运行。另见[书籍专项与性能记录](../book/TEST_REPORT.md) |
| FilmLog 的 swift test | 172 项通过，含 20 项设备间增量、6 项 Linux 备份保护测试和 5 项新增 Simkl 回归。覆盖侧库升级回滚、错误收件人、超量、迟到结果、冲突修订、重复投递、授权切换及 20,001 部合成作品。详见[影视严格编译记录](../film/TEST_REPORT.md) |
| [加密及恢复](../../tests/integration/backup_contract.swift) | Linux 用 Swift Crypto 与 OpenSSL 代替 Apple 平台库。Swift 解开 Node 样本，Node 解开实际三模块合成包并核对摘要。错误密码、截断、篡改、改写用途、同类差异、取消和受损成员均检查。合成 BOOKLOG1 与 FilmLog/1 经过宿主独立加密、解锁、内层验证和重复选择确认。影视独立包覆盖错密码、篡改、交换用途、错库与显式替换。Linux 验证依赖 Swift Crypto 3.6.1，编译器报告其内部导入在未开启库演进时的稳定性警告。iOS 宿主使用系统库 |
| [联合增量测试](../../tests/integration/Modules/Sources/ModuleCheck/Incremental.swift) | 实际 SQLite 写入、书籍加密回传与 Trakt 重放并发。恢复档案保留收藏，不继承配对、条件请求、授权或其他模块历史。游戏联测提取实际编解码器与适配器，文件系统和系统选择器另验 |
| [密文双端联测](../../tests/integration/Modules/Sources/ModuleCheck/Cloud.swift) | 两份独立 SQLite 书库与真实 BookLogCloud 和宿主加密。模拟传输返回 412、503 及服务端写入后丢失回执，四次上传成功，双向收敛。覆盖篡改、远端缺失、仅取回密文及撤权。非真实云服务 |
| [影视双端](../../tests/integration/Modules/Sources/ModuleCheck/FilmCloud.swift) | 两个临时片库使用真实 FilmLogCloud 与宿主加密传输。模拟条件写入失败、服务端故障、丢回执、篡改、远端丢失、撤权和解除绑定。验证另一档案不混入、反向编辑、仅取密文及空闲停写 |
| [影视大样本](../../tests/integration/FilmCloudScaleTests.swift) | 4,096 条手工观影事件、作品和首批发出后的状态变化。17 批合计 4,098 行，逐个比对事件编号、状态、无重复及静默停止。本轮独立回归的本机传输循环约 3.966 秒，不含加密、网络和调度，不作为 iPhone 性能承诺 |
| [控制器联测](../../tests/integration/cloud_manager_source.py) | Linux 提取宿主控制器，替换 UIKit、钥匙串、游戏本机档案与网络，验证连接、上传、限频、本机临时变化仅退避、拒绝冻结、过期窗口、游戏与影视授权并存、无效目录不改变原绑定、解除影视配对时立即冻结及撤销 |
| [云端 HTTPS](../../tests/integration/cloud_https.py) | 实际 URLSession 与回环 TLS 服务，基础 32 次请求。强 ETag、条件创建与替换、旧写入、跨模块文件、错误权限、重定向、超限流、取消。启用专用开关时叠加 15 次影视请求，包括五次有条件的密文写入，验证 304 后本机变化仍会上传、禁缓存响应不复用、错误或弱 ETag 被拦截、跨授权不复用，同时检查游戏对象未改变 |
| 隐私资源 | check_modules.sh 调用 BookLog 的 verify_privacy_resources.py 核对两份 SwiftPM 产物。Python 用合成包层级验证宿主、本机偏好、文件元数据、写入前空间检查及缺失拒绝。真机包和 Xcode 隐私报告未核验 |
| 书籍 HTTPS | 8 次只读请求。原脚本 6 次，加后台首次 200 与前台条件请求 304。暂停、停用和撤权无额外流量。系统唤醒和钥匙串由测试替身提供 |
| [影视 HTTPS](../../tests/integration/film_pairing_https.py) | 14 次请求。实际 URLSession、合成服务。核对临时配对、两页内容、账号不符、退出、拒绝、重定向、超限和 Cookie 隔离 |
| python -m tests.integration.simkl_discovery | [公开配置](https://simkl.com/.well-known/oauth-authorization-server) 返回 200，核对签发方、授权端点、公开客户端、S256、回调 iss、设备码、刷新和 media:read。无用户授权请求。无实际凭据、登录或刷新 |
| python -c "import verify_source; verify_source.browser()" | 6 平台离线页面、320/390/1120 px、六布局、八配色、深浅色、玻璃开关、离线、Web Locks 与升级持久化。仅覆盖 Web |
| python -W always::ResourceWarning -m tests.integration.smoke --parallel | Chrome 两个独立会话交错编辑与重载，12/12 通过 |

## 额外回归与规模证据

- 不设置 PLAYLOG_SWIFT_CRYPTO 和 PLAYLOG_CLOUD_TLS，单独提取 check_modules.sh 中从 joint 赋值至 swift run 的构建步骤，用两线程执行，默认联合构建和不依赖密码保护的测试通过。上面的正式联合回归同时启用两个选项。
- 从仓库根目录执行下列命令复现调度器压力测试。该测试在进程内模拟系统投递。不会唤醒真实 iOS 任务。

~~~bash
tmp=$(mktemp -d)
swiftc -swift-version 6 -warnings-as-errors ios/AppShell/{ModuleRegistry,AutomaticChecks,BookWake}.swift tests/integration/book_wake.swift -o "$tmp/wake"
for i in {1..32}; do "$tmp/wake" || exit 1; done
~~~

| 样本 | 优化前 | 优化后 | 限制 |
|---|---|---|---|
| BookLog 3,000 本和 3,000 条笔记 | 空回合 1.876 秒，重试与复核 1.153 秒 | 定向样本 0.270 秒与 0.075 秒，本次联合回归 0.218 秒与 0.053 秒 | 单次 Linux 测量。读回自己的封包未呈稳定改善 |
| FilmLog 2,048 条手工事件 | 三次空闲合计 264 毫秒，两次等待合计 90 毫秒 | 三次独立复测的中位数为 24 毫秒与 34 毫秒 | 基线为单次，本机 CPU 负载、缓存与设备差异会影响结果 |

以上来自分支专项测试。它们没有覆盖 iOS 内存峰值、磁盘满时的系统行为、蜂窝切换、跨网延迟或真实服务的吞吐。

## 原生与服务验收仍未执行

- check_native.sh、BookLog Tools/verify_native.sh 均退出 2，缺少 macOS、Xcode 26、iOS SDK 和模拟器。iOS 17 目标仅解析源码。清点 9 组主工程测试，PlayLog 单元 130、界面 24、BookLogDev 界面 18、FilmLogDev 界面 12，合计 **184 项未执行**。未生成原生截图、xcresult 或安装包。
- 在同一 SHA 使用 bash tests/integration/check_native.sh "$SIMULATOR_UDID" "$RESULTS_DIR"。实测 iPhone、iPad、iOS 17 与 26、原生返回、主题与动态字号、VoiceOver、系统浏览器回调与窗口切换、密码中断和大文件峰值。历史导航与视觉失败仍需同版本复验。
- 在脱敏副本和已获授权的设备上复核真实后端、双端恢复、Keychain、CryptoKit 与 CommonCrypto 对照样本、系统后台投递、锁屏、进程终止和网盘冲突。需核实实际 WebDAV 对 If-Match 和 If-None-Match 的处理、丢失回执、双端时序、断电、存储压力及密码误输。测试结果不证明真实服务权限、断电原子性或发行资格。
