# 整合测试矩阵 · 第十一轮

2026-12-24 · Windows Python 3.13、Chrome 与 Playwright，独立 WSL2 Ubuntu 24.04、Swift 6.1.2、Python 3.12 和 Node.js 18。使用合成数据和专用临时档案。结果只覆盖实际运行的环境。[第十轮记录](https://github.com/Darkspace-As/PlayLog/blob/f60327c5a6cd0cdf7d364728c4f0bfd4264af09f/docs/integration/TEST_MATRIX.md)

运行时代码和联合验证基线为 [bd964cf0a7f22077940d826bd2c7e88f158f51af](https://github.com/Darkspace-As/PlayLog/commit/bd964cf0a7f22077940d826bd2c7e88f158f51af)。从 git archive 解包到独立临时目录执行 Linux 回归和三套隔离 HTTPS 测试。Windows 侧运行相同源码，使用已安装的 Playwright 和 Chrome。其后只更新文档。Windows 浏览器初跑的 Node 和 Python 进程未加载既有 Playwright。指定 NODE_PATH、PYTHONPATH 和 CHROMIUM_PATH 后完整重跑通过。Linux 回归使用独立内存盘作为 TMPDIR，数据只用于本地测试。

## 可执行验证

先准备本地 [Swift Crypto 3.6.1](https://github.com/apple/swift-crypto/tree/a53a7e8f858902659d4784322bede34f4e49097e)、OpenSSL 3 开发文件、SQLite、zlib、Node.js、Python 和 psutil。PLAYLOG_SWIFT_CRYPTO 指向检出的库根目录。没有该变量时脚本会明确报告没有运行加密互通。PLAYLOG_CLOUD_TLS=1 使联合模块测试额外运行 17 次影视双库回环请求。没有挂载隔离权限时请勿设置该选项。三组 HTTPS 脚本仅在可使用私有挂载命名空间的临时 Linux 中执行，证书只在各自的回环进程中受信任。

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
| 游戏九个 Python 入口驱动 Swift | game_recovery 12、game_pc_receipts 5、game_accounts 4、game_peer_sync 7、game_relay 8、game_cloud 19、game_folder_runner 11、game_public_updates 18、game_journal 6，共 90 组。含写入前空间不足、写入结果不明、被替换的账本、单账号撤权和本机独立授权。另跑搜索合同。详见[游戏专项报告](../development/GAMES_TEST_REPORT.md) |
| bash tests/integration/check_modules.sh | 512 组注册、37,044 组多窗口、1,024 组自动检查与浏览器许可、128 组后台权限。后台故障覆盖四种间隔、过期、重启、锁定、暂停和不及时退出的旧任务。同一系统请求下验证五项独立许可、同档案互斥、冷启动顺序轮换、排队中撤权、最早时间、重启、旧批次、过期、拒绝和重试。调度器与权限另经 swiftc -swift-version 6 -warnings-as-errors 编译，测试程序连续 32 轮执行。覆盖前台更新后的服务器期限、其他通道独立唤醒、提前投递、冷启动、真实退出前等待和排队过期延期。Simkl 等待确认时只移除自己的预约，保留成功回执，冷启动后影视云同步独立运行，恢复后遵守模块等待期限 |
| BookLog 的 swift test | BOOKLOG_SCALE=1，224 项通过。覆盖长笔记、作品、版本和关联历史分批，回执确认、整轮选择与预估容量。1 万本、10 万日记录、5 万笔记的合成档案导入和复验通过，整合回归 ScaleTests 耗时 6.161 秒。13 组 CLI 样本。HTTPS 回环另行执行。详见[书籍专项](../book/TEST_REPORT.md) |
| FilmLog 的 swift test | 201 项通过。模块分支另以 -warnings-as-errors 完整验证。Simkl 69 项中新增 5 项，覆盖确认前账号变更、401 单次续期、迟到的验权、重启后的等待时间和核对状态。云端另验首包按字节分批、回执丢失与冲突选择过期。详见[影视专项](../film/TEST_REPORT.md) |
| [加密及恢复](../../tests/integration/backup_contract.swift) | Linux 用 Swift Crypto 与 OpenSSL 代替 Apple 平台库。Swift 解开 Node 样本，Node 解开实际三模块合成包并核对摘要。错误密码、截断、篡改、改写用途、同类差异、取消和受损成员均检查。合成 BOOKLOG1 与 FilmLog/1 经过宿主独立加密、解锁、内层验证和重复选择确认。三种成员分别使用新密码另存，验证旧密码失败、原始字节、用途、文件名、未选择的应用与不支持的模块被拒绝。三应用加密文件重新选取后核对成功，拒绝截断、增长、同长篡改、同路径替换和跨 1 MiB 边界的改动。实际文件选择器另验。Linux 验证依赖 Swift Crypto 3.6.1，编译器报告其内部导入在未开启库演进时的稳定性警告。iOS 宿主使用系统库 |
| [联合增量测试](../../tests/integration/Modules/Sources/ModuleCheck/Incremental.swift) | 实际 SQLite 写入、书籍加密回传与 Trakt 重放并发。恢复档案保留收藏，不继承配对、条件请求、授权或其他模块历史。游戏联测提取实际编解码器与适配器，文件系统和系统选择器另验 |
| [密文双端联测](../../tests/integration/Modules/Sources/ModuleCheck/Cloud.swift) | 两份独立 SQLite 书库与真实 BookLogCloud 和宿主加密。模拟传输返回 412、503 及服务端写入后丢失回执，共八次密文写入。加入 128 条各 128 KiB 的个人笔记。首包 127 条，412 后按新版本重新核对，对端反向编辑，第二包写入后模拟丢失回执。重读未重复上传，双方作品数量与全部笔记编号及正文一致。另用新配对验证首次创建竞争后远端文件消失，两次尝试均未重建。覆盖篡改、仅取回密文及撤权。非真实云服务 |
| [影视双端](../../tests/integration/Modules/Sources/ModuleCheck/FilmCloud.swift) | 两个临时片库使用真实 FilmLogCloud 与宿主加密传输。模拟条件写入失败、服务端故障、丢回执、篡改、远端丢失、撤权和解除绑定。验证另一档案不混入、反向编辑、仅取密文及空闲停写。遇到 412 且版本未变时不重发，第二次竞争后停止 |
| [影视大样本](../../tests/integration/FilmCloudScaleTests.swift) | 4,096 条手工观影事件、作品和首批发出后的状态变化。17 批合计 4,098 行，逐个比对事件编号、状态、无重复及静默停止。本轮独立回归的本机传输循环约 0.488 秒，不含加密、网络和调度，不作为 iPhone 性能承诺 |
| [控制器联测](../../tests/integration/cloud_manager_source.py) | Linux 提取宿主控制器，替换 UIKit、钥匙串、游戏本机档案与网络，自动创建竞争后重新读取不同的加密数据，条件写入经过重新计算的新回复。验证按应用暂停、旧开关失效、独立手动许可、重启保留服务器期限、等待期不请求或取回、诊断无地址与密码、连接、上传、限频、本机临时变化仅退避、拒绝冻结、过期窗口、游戏与影视授权并存、无效目录不改变原绑定、解除影视配对时立即冻结及撤销 |
| [云端 HTTPS](../../tests/integration/cloud_https.py) | 实际 URLSession 与回环 TLS 服务，基础 37 次请求，含 429/503、秒数和日期、错误等待头。解析器另验超长数字、日期一致性、旧式日期及上限。强 ETag、条件创建与替换、旧写入、跨模块文件、错误权限、重定向、超限流、取消。启用专用开关时叠加 17 次影视请求。核对 304 后本机变化发起上传，服务器返回 412 后无缓存重新下载，重新加密并按新 ETag 提交。共五次条件写入成功。另验禁缓存响应不复用、错误或弱 ETag 被拦截、跨授权不复用，同时检查游戏对象未改变 |
| 隐私资源 | check_modules.sh 调用 BookLog 的 verify_privacy_resources.py 核对两份 SwiftPM 产物。Python 用合成包层级验证宿主、本机偏好、文件元数据、写入前空间检查及缺失拒绝。真机包和 Xcode 隐私报告未核验 |
| 书籍 HTTPS | 8 次只读请求。原脚本 6 次，加后台首次 200 与前台条件请求 304。暂停、停用和撤权无额外流量。系统唤醒和钥匙串由测试替身提供 |
| [影视 HTTPS](../../tests/integration/film_pairing_https.py) | 14 次请求。实际 URLSession、合成服务。核对临时配对、两页内容、账号不符、退出、拒绝、重定向、超限和 Cookie 隔离 |
| python -m tests.integration.simkl_discovery | [公开配置](https://simkl.com/.well-known/oauth-authorization-server) 返回 200，核对签发方、授权端点、公开客户端、S256、回调 iss、设备码、刷新和 media:read。无用户授权请求。无实际凭据、登录或刷新 |
| python -c "import verify_source; verify_source.browser()" | 6 平台离线页面、320/390/1120 px、六布局、八配色、深浅色、玻璃开关、离线、Web Locks 与升级持久化。仅覆盖 Web |
| python -W always::ResourceWarning -m tests.integration.smoke --parallel | Chrome 两个独立会话交错编辑与重载，12/12 通过 |

## 额外回归与规模证据

在含完整历史的工作树中执行 [bash tests/integration/check_cloud_upgrade.sh](../../tests/integration/check_cloud_upgrade.sh)。第九轮写入的 180 组云授权状态，分别交给第十轮基线和本轮回归提交读取。跨进程核对蜂窝偏好、冻结、暂停、重试时间、截断与过期写入拒绝。两次均通过。

- 不设置 PLAYLOG_SWIFT_CRYPTO 和 PLAYLOG_CLOUD_TLS，单独提取 check_modules.sh 中从 joint 赋值至 swift run 的构建步骤，用两线程执行，默认联合构建和不依赖密码保护的测试通过。上面的正式联合回归同时启用两个选项。
- 从仓库根目录执行下列命令复现调度器压力测试。该测试在进程内模拟系统投递。不会唤醒真实 iOS 任务。

~~~bash
tmp=$(mktemp -d)
swiftc -swift-version 6 -warnings-as-errors ios/AppShell/{ModuleRegistry,AutomaticChecks,BookWake}.swift tests/integration/book_wake.swift -o "$tmp/wake"
for i in {1..32}; do "$tmp/wake" || exit 1; done
~~~

| 本地调试样本 | 结果 | 解释 |
|---|---|---|
| 游戏 5,000 个产品与 10,001 条本机记录 | 后台准备，发布前复核原字节与授权。变更、缺失与撤权均阻止旧结果写回 | 未实测真机写入峰值或断电 |
| 书籍 4,200 本与 4,200 个版本 | 三轮交换约 16.78、16.78 和 1.67 MB，含重读、时长、位置、收藏、笔记和延后编辑 | 首包中断后从档案恢复，重发不重复应用 |
| 书籍一端 3,000 本，另一端 157 个版本和 15,700 条长标识记录 | 单端可发，合并后回执超额，写入前拒绝。原 15,700 秒与恢复副本数量不变 | 16 MiB 文件与回执限额分别检查 |
| 影视 2,048 条观影，每条 700 字符日记 | 首包 26.97 → 25.59 毫秒，主体 805.12 → 757.09 毫秒 | 比较 f4f72f5 和 980f9a4，本地 SQLite，交替五组取中位数 |
| 同一影视样本 | 两次等待共 29.81 → 23.97 毫秒，三次空闲共 19.93 → 3.03 毫秒 | 不含网络和加密。待发离散较大，见模块报告 |
| 影视首包 7,995,419 字节 | 首批 244 行，丢回执和重启后继续 12 行，无重漏 | 保留未知日期与已知时长 |
| 影视 1,896 条合成日记 | 63,520,768 字节实际 SQLite 导出、空库恢复和超限合并回滚通过。64,593,920 字节时拒绝导出 | 未在真机或近限加密包上执行 |

## 原生与服务验收仍未执行

- check_native.sh、BookLog Tools/verify_native.sh 均退出 2，缺少 macOS、Xcode 26、iOS SDK 和模拟器。iOS 17 目标仅解析源码。清点 9 组主工程测试，PlayLog 单元 136、界面 24、BookLogDev 界面 20、FilmLogDev 界面 13，合计 **193 项未执行**。未生成原生截图、xcresult 或安装包。
- 在同一 SHA 使用 bash tests/integration/check_native.sh "$SIMULATOR_UDID" "$RESULTS_DIR"。实测 iPhone、iPad、iOS 17 与 26、原生返回、主题与动态字号、VoiceOver、系统浏览器回调与窗口切换、密码中断和大文件峰值。历史导航与视觉失败仍需同版本复验。
- 在脱敏副本和已获授权的设备上复核真实后端、双端恢复、Keychain、CryptoKit 与 CommonCrypto 对照样本、系统后台投递、锁屏、进程终止和网盘冲突。需核实实际 WebDAV 对 If-Match 和 If-None-Match 的处理、丢失回执、双端时序、断电、存储压力及密码误输。测试结果不证明真实服务权限、断电原子性或发行资格。

### 真机优先复现顺序

1. 在隔离账号和空目录上配对。让一端限流、一端离线，分别测试收到 429、503、412 和服务器已写入但连接中断。核对原文件、对端编辑、重复上传与重启后的等待时间。暂停一个应用，确认其他应用的后台机会不受影响。
2. 用两窗口在 Simkl 分页和刷新期间切换授权。在 Reeden 收到拒绝后校验错误 304 与正确的手动验权。检查锁屏时停止读取，再进入前台时无重复入库。
3. 测试原版升级、旧备份、档案替换和文件选择器中断。核对书籍保存标记、游戏落库后的进度、影视近似观影与重看选择。解锁组合包后单独加密另存三种成员，验证只有目标档案可恢复。确认锁屏与低空间时没有未授权覆盖。

4. 验证账号单独撤权、Simkl 身份变化与待核对任务停排，重启及清除待核对项后观察两种影视任务。书籍在筛选后检查隐藏的删除与未决项。影视确认前验证将移出的版本和季名影响。
5. 在设备文件提供器中导出并重新选择三类密文，分别验证自动改名、未下载、截断、后台取消、低空间和锁屏。再用独立恢复入口校验实际密码和内容。
