# 整合测试矩阵 · 第十轮

2026-12-24 · Windows Python 3.13、Chrome 与 Playwright，独立 WSL2 Ubuntu 24.04、Swift 6.1.2、Python 3.12 和 Node.js 18。使用合成数据和专用临时档案。结果只覆盖实际运行的环境。[第九轮记录](https://github.com/Darkspace-As/PlayLog/blob/477dc579b1a7b9a6df9448f9ce94fac0e8a6191f/docs/integration/TEST_MATRIX.md)

运行时代码和联合验证基线为 [9e09d51c839af67fb9f03a487e08840e580fff64](https://github.com/Darkspace-As/PlayLog/commit/9e09d51c839af67fb9f03a487e08840e580fff64)。从 git archive 解包到独立临时目录执行 Linux 回归和三套隔离 HTTPS 测试。Windows 侧运行相同源码，使用已安装的 Playwright 和 Chrome。其后更新文档和独立升级回归。开发中的一次云端 HTTPS 联测已执行新增的五次请求，旧汇总断言仍要求 47 次而失败。核对实际请求序列后更新为 37 加 15，保留对写入次数和命中条件的独立检查。完整重跑通过。下列时间均为本机调试构建实测。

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
| 游戏九个 Python 入口驱动 Swift | game_recovery 12、game_pc_receipts 5、game_accounts 4、game_peer_sync 5、game_relay 8、game_cloud 17、game_folder_runner 10、game_public_updates 14、game_journal 6，共 81 组。含 10,001 条本机库的排序、修订、分块核对、后段变动拦截，写入后中断、取消、读取晚到、GOG 账户限流与旧日期修复。另跑搜索合同。详见[游戏专项报告](../development/GAMES_TEST_REPORT.md) |
| bash tests/integration/check_modules.sh | 512 组注册、37,044 组多窗口、1,024 组自动检查与浏览器许可、128 组后台权限。后台故障覆盖四种间隔、过期、重启、锁定、暂停和不及时退出的旧任务。同一系统请求下验证五项独立许可、同档案互斥、冷启动顺序轮换、排队中撤权、最早时间、重启、旧批次、过期、拒绝和重试。调度器与权限另经 swiftc -swift-version 6 -warnings-as-errors 编译，测试程序连续 32 轮执行。覆盖前台更新后的服务器期限、其他通道独立唤醒、提前投递、冷启动、真实退出前等待和排队过期延期 |
| BookLog 的 swift test | BOOKLOG_SCALE=1，217 项通过。含 401/403 暂停与手动核对、中断后选择原文件、50,000 行边界、长笔记分轮。1 万本、10 万日记录、5 万笔记合成档案导入、查询、校验与重复导入通过，ScaleTests 耗时 6.791 秒。13 组 CLI 样本。HTTPS 回环另行执行。详见[书籍专项](../book/TEST_REPORT.md) |
| FilmLog 的 swift test | 189 项通过。27 项云测试覆盖重启、断网、跨目标冲突、季标题、前页编辑及两端各 520 条观影的双向汇合。另有疑似重看确认、旧预览、重复键和容量回滚。Simkl 子集 64 项通过，含 5 个新增用例，验证间隔和退避、断开与重授、跨窗口、设备时钟变化。详见[影视严格编译记录](../film/TEST_REPORT.md) |
| [加密及恢复](../../tests/integration/backup_contract.swift) | Linux 用 Swift Crypto 与 OpenSSL 代替 Apple 平台库。Swift 解开 Node 样本，Node 解开实际三模块合成包并核对摘要。错误密码、截断、篡改、改写用途、同类差异、取消和受损成员均检查。合成 BOOKLOG1 与 FilmLog/1 经过宿主独立加密、解锁、内层验证和重复选择确认。三种成员分别使用新密码另存，验证旧密码失败、原始字节、用途、文件名、未选择的应用与不支持的模块被拒绝。手动密码和真实系统文件选择器另验。Linux 验证依赖 Swift Crypto 3.6.1，编译器报告其内部导入在未开启库演进时的稳定性警告。iOS 宿主使用系统库 |
| [联合增量测试](../../tests/integration/Modules/Sources/ModuleCheck/Incremental.swift) | 实际 SQLite 写入、书籍加密回传与 Trakt 重放并发。恢复档案保留收藏，不继承配对、条件请求、授权或其他模块历史。游戏联测提取实际编解码器与适配器，文件系统和系统选择器另验 |
| [密文双端联测](../../tests/integration/Modules/Sources/ModuleCheck/Cloud.swift) | 两份独立 SQLite 书库与真实 BookLogCloud 和宿主加密。模拟传输返回 412、503 及服务端写入后丢失回执，共八次密文写入。加入 128 条各 128 KiB 的个人笔记。首包 127 条，对端反向编辑，第二包写入后模拟丢失回执。重读未重复上传，双方作品数量与全部笔记编号及正文一致。覆盖篡改、远端缺失、仅取回密文及撤权。非真实云服务 |
| [影视双端](../../tests/integration/Modules/Sources/ModuleCheck/FilmCloud.swift) | 两个临时片库使用真实 FilmLogCloud 与宿主加密传输。模拟条件写入失败、服务端故障、丢回执、篡改、远端丢失、撤权和解除绑定。验证另一档案不混入、反向编辑、仅取密文及空闲停写 |
| [影视大样本](../../tests/integration/FilmCloudScaleTests.swift) | 4,096 条手工观影事件、作品和首批发出后的状态变化。17 批合计 4,098 行，逐个比对事件编号、状态、无重复及静默停止。本轮独立回归的本机传输循环约 1.658 秒，不含加密、网络和调度，不作为 iPhone 性能承诺 |
| [控制器联测](../../tests/integration/cloud_manager_source.py) | Linux 提取宿主控制器，替换 UIKit、钥匙串、游戏本机档案与网络，验证按应用暂停、旧开关失效、独立手动许可、重启保留服务器期限、等待期不请求或取回、诊断无地址与密码、连接、上传、限频、本机临时变化仅退避、拒绝冻结、过期窗口、游戏与影视授权并存、无效目录不改变原绑定、解除影视配对时立即冻结及撤销 |
| [云端 HTTPS](../../tests/integration/cloud_https.py) | 实际 URLSession 与回环 TLS 服务，基础 37 次请求，含 429/503、秒数和日期、错误等待头。解析器另验超长数字、日期一致性、旧式日期及上限。强 ETag、条件创建与替换、旧写入、跨模块文件、错误权限、重定向、超限流、取消。启用专用开关时叠加 15 次影视请求，包括五次有条件的密文写入，验证 304 后本机变化仍会上传、禁缓存响应不复用、错误或弱 ETag 被拦截、跨授权不复用，同时检查游戏对象未改变 |
| 隐私资源 | check_modules.sh 调用 BookLog 的 verify_privacy_resources.py 核对两份 SwiftPM 产物。Python 用合成包层级验证宿主、本机偏好、文件元数据、写入前空间检查及缺失拒绝。真机包和 Xcode 隐私报告未核验 |
| 书籍 HTTPS | 8 次只读请求。原脚本 6 次，加后台首次 200 与前台条件请求 304。暂停、停用和撤权无额外流量。系统唤醒和钥匙串由测试替身提供 |
| [影视 HTTPS](../../tests/integration/film_pairing_https.py) | 14 次请求。实际 URLSession、合成服务。核对临时配对、两页内容、账号不符、退出、拒绝、重定向、超限和 Cookie 隔离 |
| python -m tests.integration.simkl_discovery | [公开配置](https://simkl.com/.well-known/oauth-authorization-server) 返回 200，核对签发方、授权端点、公开客户端、S256、回调 iss、设备码、刷新和 media:read。无用户授权请求。无实际凭据、登录或刷新 |
| python -c "import verify_source; verify_source.browser()" | 6 平台离线页面、320/390/1120 px、六布局、八配色、深浅色、玻璃开关、离线、Web Locks 与升级持久化。仅覆盖 Web |
| python -W always::ResourceWarning -m tests.integration.smoke --parallel | Chrome 两个独立会话交错编辑与重载，12/12 通过 |

## 额外回归与规模证据

在保留 Git 历史的工作树上执行 [bash tests/integration/check_cloud_upgrade.sh](../../tests/integration/check_cloud_upgrade.sh)，[独立测试提交](https://github.com/Darkspace-As/PlayLog/commit/74419ce412b0b600dba8b099e367e7207c3089aa)。分别编译第九轮和第十轮的云授权回执源码，跨进程验证三款应用共 180 组旧状态。核对蜂窝偏好、冻结、暂停、等待、拒绝陈旧更新及截断数据。全部通过。

- 不设置 PLAYLOG_SWIFT_CRYPTO 和 PLAYLOG_CLOUD_TLS，单独提取 check_modules.sh 中从 joint 赋值至 swift run 的构建步骤，用两线程执行，默认联合构建和不依赖密码保护的测试通过。上面的正式联合回归同时启用两个选项。
- 从仓库根目录执行下列命令复现调度器压力测试。该测试在进程内模拟系统投递。不会唤醒真实 iOS 任务。

~~~bash
tmp=$(mktemp -d)
swiftc -swift-version 6 -warnings-as-errors ios/AppShell/{ModuleRegistry,AutomaticChecks,BookWake}.swift tests/integration/book_wake.swift -o "$tmp/wake"
for i in {1..32}; do "$tmp/wake" || exit 1; done
~~~

| 本地调试样本 | 结果 | 解释 |
|---|---|---|
| 游戏 10,001 条本机记录 | 大库落盘与原有保存结果的修订、顺序相同，旧文件后段同长修改被拒绝 | 最终写入仍需实测设备耗时、文件保护和峰值 |
| 自建书库 265 条各 128 KiB 笔记 | 三轮传输，等待期间编辑并移除一条，最终对端 264 条 | 模块专项，宿主另测 128 条真实加密收发。非笔记结构和游标仍有整体限额 |
| 影视单片 2,048 条观影、每条 700 字符日记 | 首包 57.32 → 26.15 毫秒，主体传输 1.331 → 0.754 秒 | 比较 dc74d5c 与 cf78b0a，两份本地 SQLite，交替三轮，取中位数 |
| 同一影视样本 | 两次待发共 26.62 → 30.52 毫秒，三次空闲共 20.43 → 24.15 毫秒 | 两项略慢。负载和文件缓存会影响测量，持续观察 |

没有在真实设备上测量蜂窝、后台投递、文件提供器、内存峰值或接近 64 MB 的完整影视恢复。容量回滚用降低内部阈值的数据集验证。

## 原生与服务验收仍未执行

- check_native.sh、BookLog Tools/verify_native.sh 均退出 2，缺少 macOS、Xcode 26、iOS SDK 和模拟器。iOS 17 目标仅解析源码。清点 9 组主工程测试，PlayLog 单元 133、界面 24、BookLogDev 界面 19、FilmLogDev 界面 13，合计 **189 项未执行**。未生成原生截图、xcresult 或安装包。
- 在同一 SHA 使用 bash tests/integration/check_native.sh "$SIMULATOR_UDID" "$RESULTS_DIR"。实测 iPhone、iPad、iOS 17 与 26、原生返回、主题与动态字号、VoiceOver、系统浏览器回调与窗口切换、密码中断和大文件峰值。历史导航与视觉失败仍需同版本复验。
- 在脱敏副本和已获授权的设备上复核真实后端、双端恢复、Keychain、CryptoKit 与 CommonCrypto 对照样本、系统后台投递、锁屏、进程终止和网盘冲突。需核实实际 WebDAV 对 If-Match 和 If-None-Match 的处理、丢失回执、双端时序、断电、存储压力及密码误输。测试结果不证明真实服务权限、断电原子性或发行资格。

### 真机优先复现顺序

1. 在隔离账号和空目录上配对。让一端限流、一端离线，分别测试收到 429、503、412 和服务器已写入但连接中断。核对原文件、对端编辑、重复上传与重启后的等待时间。暂停一个应用，确认其他应用的后台机会不受影响。
2. 用两窗口在 Simkl 分页和刷新期间切换授权。在 Reeden 收到拒绝后校验错误 304 与正确的手动验权。检查锁屏时停止读取，再进入前台时无重复入库。
3. 测试原版升级、旧备份、档案替换和文件选择器中断。核对书籍保存标记、游戏落库后的进度、影视近似观影与重看选择。解锁组合包后单独加密另存三种成员，验证只有目标档案可恢复。确认锁屏与低空间时没有未授权覆盖。
