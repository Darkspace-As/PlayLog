# Games 第二十一批 · 写入结果核对和撤权失败恢复

2026-12-24，起点 `b0978821e3317ac76b645f4e8d398f129bdaebbe`。隔离工作树，WSL Swift 6.1.2 和 Python 3.12.3。档案、账号与网络输入均为合成样本或回环服务。

| 提交 | 范围 |
| --- | --- |
| `4d16a57fac0902d5249983a72176f4f20addd4d1` | G-076、G-077 接收进度预留与明确核对 |
| `eaee9674aa96073eb96f687040a43a96c99ef871` | G-078 云端账号账本的后台准备与有序发布 |
| `a38358b4bb929607be8fffb6d14680a6ac0d2de8` | G-079 按账号关闭与撤权失败保护 |

## 已执行

以下九个专项共 90 组通过。

| 命令 | 组数 |
| --- | ---: |
| `python3 -m tests.integration.game_cloud` | 19 |
| `python3 -m tests.integration.game_public_updates` | 18 |
| `python3 -m tests.integration.game_relay` | 8 |
| `python3 -m tests.integration.game_folder_runner` | 11 |
| `python3 -m tests.integration.game_recovery` | 12 |
| `python3 -m tests.integration.game_accounts` | 4 |
| `python3 -m tests.integration.game_peer_sync` | 7 |
| `python3 -m tests.integration.game_journal` | 6 |
| `python3 -m tests.integration.game_pc_receipts` | 5 |

- 临时目录中阻断进度文件创建，确认未调用业务写入。注入 `CocoaError.fileWriteOutOfSpace` 后旧步骤仍可读取，恢复空间后写入下一步。模拟游戏库完成后来源变化、个人资料写后核对失败、旧预览和新预览切换，未恢复已删除的记录。
- 账号账本使用临时目录和原有编码，测试 5,000 款游戏、拒绝授权、同长度损坏、文件消失和过时发布。合成双端往返新增账号，目标端未继承来源的自动许可。保留万条记录、双端各 12 MB 备注合并超限和旧配对检查。
- 账号关闭覆盖单账号目标变化、写入失败、独立偏好域重新打开、其他账号不受阻、其他窗口完成关闭及异常标记。只保存本机 UUID 或全局标志，成功后清理。
- `python3 verify_source.py --integration --recorder --performance --swift-contract` 通过。136 项 Python、31 个 Node 测试脚本、夏令时、JS 语法、临时进程、回环 HTTP、重试与恢复、性能样本和 Swift Foundation 契约。未启用真实浏览器。
- `find ios ios-tests ios-ui-tests -name "*.swift" | xargs swiftc -frontend -parse -target arm64-apple-ios17.0` 通过。提取两项新增 XCTest 及相关 Swift 业务，配合 Linux 服务替身执行 `swiftc -j 1 -typecheck` 通过。`git diff --check origin/Games..HEAD` 通过。

## 未验收

原生构建、XCTest、设备截图、文件保护、真实空间耗尽与断电、系统偏好写入时机、真实账号与云服务、后台到期、峰值内存和帧率均未验收。云端测试仍用摘要及游戏库替身，回执用临时文件。未进行远端 CI、签名或发行。

# Games 第二十批 · 有序收件、大库写入与公开服务等待

2026-12-24，起点 `af036426b98672b9b62b542789e126b8d4dfcc54`。在隔离工作树和 WSL Swift 6.1.2 下使用合成输入、临时目录和回环服务。

| 提交 | 范围 |
| --- | --- |
| `bcbc8d0651c4c03a7242d443939b532fc1852cdd` | G-071 收件与取消 |
| `d9113cb12764badcbb4c4acbaa41df32b4490567` | G-072 本机记录准备与发布 |
| `9deb034bcf44f5ae64b31e0013abe6260b784ea5` | G-073 GOG 公开服务重试 |
| `cdffc1a1a00a2b45672e809c63f279d78bf5bed4` | G-074 等待上限与旧值修正 |
| `114b29f3f5022d0fef6e456b0afbc6f22139db3c` | G-075 手动停止与预览失效 |

## 已执行

九个入口共 81 组通过。

| 命令 | 组数 |
| --- | ---: |
| `python3 -m tests.integration.game_cloud` | 17 |
| `python3 -m tests.integration.game_public_updates` | 14 |
| `python3 -m tests.integration.game_relay` | 8 |
| `python3 -m tests.integration.game_folder_runner` | 10 |
| `python3 -m tests.integration.game_recovery` | 12 |
| `python3 -m tests.integration.game_accounts` | 4 |
| `python3 -m tests.integration.game_peer_sync` | 5 |
| `python3 -m tests.integration.game_journal` | 6 |
| `python3 -m tests.integration.game_pc_receipts` | 5 |

- 模拟落库完成时取消，重读进度后本机删除仍保留。66 万字节样本在第 50 万字节附近改变时阻止推进。双端各增加 12 MB 备注时，合并包超过上限，写库及回执均被阻止。
- `game_journal` 使用实际 `LocalJournal` 和临时路径，核对 10,001 条记录的排序、版本、目录内容、发布前拒绝授权、原档替换或消失。`game_cloud` 单独使用存储替身和确定性摘要测试双端业务。
- 合成 GOG 响应覆盖秒数溢出、远期日期、旧缓存异常、较长合法等待及独立偏好域重新打开。模拟慢文件读取，停止后启动新任务，迟到结果不更新预览。
- `python3 verify_source.py --integration --recorder --performance --swift-contract` 通过。136 项 Python、31 个 Node 脚本、夏令时、JS 语法、临时进程、回环 HTTP、离线重试、队列及快照恢复、性能采样和 Swift Foundation 契约。未启用浏览器。
- `find ios ios-tests ios-ui-tests -name "*.swift" | xargs swiftc -frontend -parse -target arm64-apple-ios17.0` 通过。提取新增三个 XCTest 方法和相关业务配合 Linux 替身执行 `swiftc -j 1 -typecheck` 通过。`git diff --check origin/Games..HEAD` 通过。

## 未验收

无 Xcode、iOS SDK、模拟器及真机，原生构建、XCTest、截图、多窗口与系统重启未执行。未使用真实账号、WebDAV、密钥链、设备后台调度或 Instruments。临时目录验证不覆盖真实文件保护、断电和磁盘耗尽。未触发远端 CI、签名、发行。

# Games 第十九批 · 后台核对与多窗口撤权

2026-12-24，起点 `78bf70304c0f6692a2c0792e3bc679fbbed47798`。Windows 隔离工作树，WSL Swift 6.1.2，仅用合成档案、临时目录与回环测试服务。

| 提交 | 范围 |
| --- | --- |
| `cac358263b07c185dab69ec84c603d76632b9e30` | G-066 来源核对、配对通知及上传前检查 |
| `c93edb54c3d81ccbb131685d5f31de0d2c41a1db` | G-067 发送、重试和投递确认 |
| `d3208a17895d1bab4bc098a0134e1f2c660b6197` | G-068 后台接收预检及本机有序提交 |
| `53bf9794e14e85e4402aac377cffa0cb087ce9e9` | G-069 按账号检查与多窗口撤权 |
| `9858e994ecfde1ee37bf6836d0f5586788fc0697` | G-070 v1 校验复用及 10,001 条记录回归 |

## 已执行

九个入口共 73 组通过。

| 命令 | 组数 |
| --- | ---: |
| `python3 -m tests.integration.game_cloud` | 17 |
| `python3 -m tests.integration.game_public_updates` | 11 |
| `python3 -m tests.integration.game_relay` | 8 |
| `python3 -m tests.integration.game_folder_runner` | 8 |
| `python3 -m tests.integration.game_recovery` | 12 |
| `python3 -m tests.integration.game_accounts` | 4 |
| `python3 -m tests.integration.game_peer_sync` | 4 |
| `python3 -m tests.integration.game_journal` | 4 |
| `python3 -m tests.integration.game_pc_receipts` | 5 |

- 暂停后台读取，让主执行器模拟编辑、取消或撤销。初次发送、重发、收件和上传前校验均未放行陈旧结果，已拒绝的旧发包不会改判为可重试。手动恢复和结束交换各发一次失效通知。
- 合成 10,001 条记录，原待发项仍然匹配时允许复核。靠近末尾的一条记录损坏时拒绝。两次执行期间主执行器的 5 毫秒循环分别执行 14 和 27 次，仅用于观察调度。另复验两端各含 12 MB 备注的合并超限。
- `python3 verify_source.py --integration --recorder --performance --swift-contract` 通过。136 项 Python、31 个 Node 脚本、DST、JS 语法、Linux 临时进程识别、回环 HTTP、队列、断网重试、性能采样及 Swift Foundation 契约。浏览器未启用。
- `find ios ios-tests ios-ui-tests -name "*.swift" | xargs swiftc -frontend -parse -target arm64-apple-ios17.0` 通过。提取新增 XCTest、云端业务及账号逻辑，使用 Linux 服务替身执行 `swiftc -j 1 -typecheck` 通过。`git diff --check origin/Games..HEAD` 通过。

## 未验收

测试使用内存游戏库、确定性摘要和测试账号响应，未连接真实账号、WebDAV、密钥链或系统调度。没有 Xcode、模拟器或真机。未执行 iOS 构建、原生 XCTest、UI 截图、双机联网、后台系统到期或 Instruments 性能采样。本轮结果不能作为设备帧率、峰值内存和最终发行验收。

# Games 第十八批 · 公开账号、配对保护与中断恢复

2026-12-24。游戏分支起点 `121fb7d6caca124052c2c5ec35306eff85c3cca6`。Windows 独立工作树，WSL Swift 6.1.2，合成档案与临时目录。未访问实际玩家或第三方云端。

| 提交 | 范围 |
| --- | --- |
| `e561800e46886251a7d1f396fdb465649d4097f9` | G-062 公开身份、分页、保存前撤权与批量关闭 |
| `08eb5afeb8b17b32191198b7f8c9a1271ae8e11a` | G-063 手工交换嵌套成员摘要与旧配对完整性 |
| `6fa6803022bb0957f2ac6d7a5e214944ca4d04f8` | G-064 合并容量、已提交交易中断收尾、免扫等待 |
| `9668acdcb831e32c76e83fa671c5c65a95c2c1e0` | G-065 交换页原生恢复预览及投递确认 |

## 已执行

以下九个独立入口共 67 组通过。`game_cloud` 和 `game_folder_runner` 在 G-065 后再次运行。

| 命令 | 组数 | 核对范围 |
| --- | ---: | --- |
| `python3 -m tests.integration.game_public_updates` | 9 | 真实 GOG 解析与分页逻辑、合成响应、换号、缺少身份、预览后撤权、前台窗口 |
| `python3 -m tests.integration.game_cloud` | 13 | 两端冷启动、旧配对、嵌套项丢失、待发包过期、原包重复读取、手工恢复、冲突、已提交交易收尾 |
| `python3 -m tests.integration.game_folder_runner` | 8 | 目录回放、中断、撤权、仅新增范围恢复、复核范围不可扩大 |
| `python3 -m tests.integration.game_relay` | 8 | 手工往返、独立修订、加密接口、重放、超大首包 |
| `python3 -m tests.integration.game_recovery` | 12 | 接收进度、恢复和失败保护 |
| `python3 -m tests.integration.game_accounts` | 4 | 账号与游戏资料 |
| `python3 -m tests.integration.game_peer_sync` | 4 | 设备快照与目录 |
| `python3 -m tests.integration.game_journal` | 4 | 个人记录 |
| `python3 -m tests.integration.game_pc_receipts` | 5 | PC 兼容记录 |

- `game_cloud` 为两端各增加一条携带 12,000,000 字节合成备注的记录。各自有效，合并后超过上限，拒绝写入游戏库或创建待接收回执。连续三次读取原包不增加本机游戏库读取次数。
- `python3 verify_source.py --integration --recorder --performance --swift-contract` 通过。136 项 Python，31 个 Node 脚本，DST 和 JS 语法，Linux 测试进程识别、回环 HTTP、队列和断网恢复、性能采样、Swift Foundation 契约。此命令未启用浏览器。
- `find ios ios-tests ios-ui-tests -name "*.swift" | xargs swiftc -frontend -parse -target arm64-apple-ios17.0` 通过。提取新加的 `GOGPublicTests`、`TransferTests` 用例和依赖，用 Linux 测试替身执行 `swiftc -j 1 -typecheck` 通过。`git diff --check origin/Games..HEAD` 通过。

## 未验收

合成测试使用确定性摘要替身、内存游戏库、隔离文件以及测试授权。未覆盖真实 WebDAV、网络取消、Keychain、加解密实现和系统调度。账号分页没有访问真实用户。无 Xcode 或设备，未执行 iOS 构建、原生 XCTest、UI 截图、双机联网或系统强制终止。近上限真机内存、主线程耗时和前后台切换需实测。

# Games 第十七批 · 加密云信箱业务端

2026-12-24，起点 `bb0eef97c5db5cbf2be231586fdc8654cd5792fc`。Windows 独立工作树、WSL Swift 6.1.2，仅用合成档案、临时目录和仓库测试样例。

| 提交 | 范围 |
| --- | --- |
| `c7d1e93d8f60a0b26df0ff29ebdaf41e3c23a4de` | G-059 首次手动配对校验、自动交替、授权检查和持久化后发送 |
| `7d9147643c59efac4c4b79fe2dd3b2095d86aecc` | G-060 每次配置独立、上轮回退保护、仅限原绑定重发、嵌套删除与冲突保护 |
| `6daf03e5e9522f794c71ee973d1e6390f51171d9` | G-061 云同步授权提示、投递状态、帮助与撤回边界 |

## 已执行

- `python3 -m tests.integration.game_cloud` 9 组通过。为两台设备分别创建目录、账本、状态与轮次，分别切换标识及内存记录，重建控制器模拟冷启动。运行同一份业务适配器，覆盖只读配对资格、首包确认、换配置后拒绝发布旧包、原始待发包重试、上传前内容变化、合并成功但未准备回复时中断、旧回执和回退、空确认、账号归属变动、移除平台游戏或个人挑战、本机删除、双方冲突、撤权、写入故障、手动恢复及结束交换。
- `python3 -m tests.integration.game_relay` 8 组，`python3 -m tests.integration.game_folder_runner` 8 组，`python3 -m tests.integration.game_recovery` 12 组通过。以上四项在最终业务逻辑下复验。
- `python3 -m tests.integration.game_accounts` 4 组，`python3 -m tests.integration.game_peer_sync` 4 组，`python3 -m tests.integration.game_journal` 4 组，`python3 -m tests.integration.game_pc_receipts` 5 组，`python3 -m tests.integration.game_public_updates` 7 组通过。本轮九个入口共 61 组。
- `python3 verify_source.py --integration --recorder --performance --swift-contract` 通过。136 项 Python、31 个 Node 脚本、DST 与 JS 语法、真实临时进程识别、回环 HTTP、断网恢复、录制器队列、性能采样及 Swift Foundation 契约。未启用浏览器。并行环境的性能数据不代表真机帧率或性能验收。
- `find ios ios-tests ios-ui-tests -name "*.swift" | xargs swiftc -frontend -parse -target arm64-apple-ios17.0` 通过。提取本轮 XCTest 声明并用 Linux 依赖替身执行 `swiftc -j 1 -typecheck` 通过。`git diff --check origin/Games..HEAD` 通过。

## 未执行与边界

当前测试在业务适配器边界传递明文包，摘要使用确定性测试标记，模型、文件提供者及通知使用替身。未与真实 WebDAV、Keychain 或玩家账号通信。宿主传输、加密和调度需单独记录。无 Xcode、iOS 模拟器及真机，未执行原生 XCTest、后台唤醒、设备锁定、双机联网、授权界面及大档案实测。

# Games 第十六批 · 手动双向增量与分歧恢复

## 追加 G-058 · 文件保护接入

起点 `549b880453707f868172b6b72bcd0e4cc2441820`，实现 `efadae55bb01a818c90d48c1306345c32b9f36e1`。WSL Swift 6.1.2 复跑 `python3 -m tests.integration.game_relay` 8 组、`python3 -m tests.integration.game_folder_runner` 8 组、`python3 -m tests.integration.game_recovery` 12 组，全部通过。增量为一组检查，其余为复验。覆盖 NFC、重复密码、字符及字节限制、全空白、NUL、宿主拒绝、取消、返回明文、错误密码及解锁后无效内容。

重新执行下方全部 iOS 语法解析。另对提取的后台工作方法加 Linux 状态替身执行 `swiftc -typecheck` 通过。模拟接口只使用固定测试标记，不验证算法。真机 SecureField、系统文件导出与取消、窗口隐藏、后台密码清理和真实宿主实现仍需单独验收。

## G-055 至 G-057 · 交换与冲突

2026-12-24，Games 起点 `8c0b3416eaf9ed60815910f74c5e0f196dffea80`。Windows 独立工作树和 WSL Swift 6.1.2，全部使用合成数据、临时目录及仓库测试样例。

| 提交 | 验证范围 |
| --- | --- |
| `2a0f129d60c904d6a60ae52d5191a0702c25fc2c` | G-055 轮流发送、完整性核对、回执、恢复与撤销 |
| `c2c8ce038f627d66294f2d39c87e32978dadfe44` | G-056 原生预览、仅新增、手动重发、结束与帮助 |
| `046c6abb1ffd45889eba2a38ccd40e8aed649169` | G-057 商品、账号与历史保护 |

## 已执行

- `python3 -m tests.integration.game_relay` 7 组通过。超限首包不创建会话，两个独立设备和目录完成四轮传输，覆盖空确认、相同内容的不同修订、回包不含未变化的样例、双端分歧、删除、时间回退、通关日期、账号重用、串线、错序、坏校验、撤销和损坏或缺失的状态。
- `python3 -m tests.integration.game_folder_runner` 8 组通过。运行真实同步控制器，注入游戏库与个人资料写入失败。验证接收中断后拒绝旧预览和旧协议绕行，暂存策略损坏不放行，完成回执清理中断后不覆盖后续本地编辑，重启后“仅新增”不可扩大。目录取消、授权和旧回执场景继续通过。
- `python3 -m tests.integration.game_accounts` 4 组、`python3 -m tests.integration.game_peer_sync` 4 组、`python3 -m tests.integration.game_recovery` 12 组、`python3 -m tests.integration.game_journal` 4 组、`python3 -m tests.integration.game_pc_receipts` 5 组、`python3 -m tests.integration.game_public_updates` 7 组通过。以上八入口共 51 组。
- Windows `python -W error::ResourceWarning -m unittest discover -s tests/python -t .` 136 项通过，`node --test tests/javascript/agent-exchange.test.js` 11 项通过。
- WSL `python3 verify_source.py --integration --recorder --performance --swift-contract` 通过。136 项 Python、31 个 Node 脚本、时区、JS 语法、临时进程与录制器、回环 HTTP、断网与冲突、恢复、性能采样及 Swift Foundation 契约。未启用浏览器。综合检查启动于 G-056 后，G-057 后直接复跑全部八个 Swift 合成入口。
- `find ios ios-tests ios-ui-tests -name "*.swift" | xargs swiftc -frontend -parse -target arm64-apple-ios17.0` 共 56 个文件通过。另用 `swiftc -typecheck` 检查提取的新 XCTest 声明及 Linux 依赖替身。`git diff --check origin/Games..HEAD` 通过。

## 原生与真实服务尚未验收

Linux 使用稳定合成标记代替 CryptoKit 摘要，以测试比较和回放逻辑。文件提供者、通知、账号平台与业务存储边界使用替身。没有 Xcode 或 iOS 设备，未进行 Apple SDK 类型检查、原生 XCTest、SwiftUI 截图、系统导出器、多窗口、锁屏、后台、真实账号与云盘测试。大档案在真机的内存峰值和主线程延迟待测。

# Games 第十五批 · 目录接收与撤权

2026-12-24，起点 `a049b4396e8153bf874f1f83dac56c1de46bd068`。Windows 独立工作树及 WSL Swift 6.1.2，使用合成档案和临时目录。

| 提交 | 验证范围 |
| --- | --- |
| `6fed46ead3f6a8d03782fa7aaae50d7590a9c96c` | G-052 旧基线、双阶段回执、重复包和缺项保护 |
| `3c10cdb37139aea467dd8fe26f333c7db7bceec9` | G-053 取消、配对撤销、确认时重新核对 |
| `62a848ff5166117a8147700900278dc7608d13f3` | G-054 分步进度、恢复旧对话框失效、中途删除保护及帮助 |

## 已执行

- `python3 -m tests.integration.game_peer_sync` 4 组通过。验证旧配对基线与新回执切换期间两个中断点，摘要窗口上限，缺项保护、主动补回、损坏或错设备的回执，旧版未完成接收和阶段变更。
- `python3 -m tests.integration.game_folder_runner` 4 组通过。实际运行同步控制器与接收、合并逻辑。替换文件提供者、平台存储与通知，临时账号账本、隔离偏好域和回执目录。验证失败后暂停发送、重启重试、不重复写入、旧包、撤权后拒绝两种旧预览、重新确认单次恢复、用户停止、取消父任务、关闭目录，以及删除已完成步骤的数据后只重试剩余步骤。
- `python3 -m tests.integration.game_accounts` 4 组、`python3 -m tests.integration.game_recovery` 12 组、`python3 -m tests.integration.game_journal` 4 组、`python3 -m tests.integration.game_pc_receipts` 5 组、`python3 -m tests.integration.game_public_updates` 7 组通过。七个入口合计 40 组。
- `python3 verify_source.py --integration --recorder --performance --swift-contract` 通过。136 项 Python、31 个 Node 脚本、时区、JS 语法、临时进程识别、回环 HTTP、离线重试、备份恢复、性能采样和 Swift Foundation 契约。未启用浏览器。
- `find ios ios-tests ios-ui-tests -name "*.swift" | xargs swiftc -frontend -parse -target arm64-apple-ios17.0` 与 `git diff --check origin/Games..HEAD` 通过。

综合回归在 G-053 后运行。G-054 后复测两个新入口、game_accounts、game_recovery 和全部 iOS Swift 语法。摘要比较使用合成标记替代 CryptoKit。没有 Xcode 与设备，未运行 SDK 类型检查、XCTest、SwiftUI 实际界面、云盘、锁屏和多设备同步。未使用真实凭据。此报告不代表发行验收。

# Games 第十四批 · 前台授权、回放与跨窗口检查

2026-12-24，起点 `848f332c1624b6a951a32a8da7f89c564c91fafe`。使用 Windows 独立工作树和 WSL Swift 6.1.2，账号、目录、档案均为合成数据或仓库测试样例。

| 提交 | 范围 |
| --- | --- |
| `15279c68e6b50b596207c032f3699eb26203ba2c` | G-048 已授权账号的前台更新、旧值保护与失败恢复 |
| `97f072250c5bb39041f8c8d8e044e56f71c5e8e9` | G-049 多窗口、登录页和 Epic 匹配的自动检查暂停、状态入口 |
| `b2721598cc6427fa9c2021564d720ae80d9a3998` | G-050 PC 索引回执及游标预检 |
| `b5b31b3f69aed6597cc689d9ef6afc42ac97ccfd` | G-051 中断后的本机变更通知 |

## 已执行

- `python3 -m tests.integration.game_public_updates`，7 组通过。直接运行游戏更新执行器和模型，替换为内存账本、游戏库和请求闭包。覆盖未授权账号、公开读权限变化、失败等待、写入失败重试、累计时长和场次隔离、GOG ID、两窗口、隐藏编辑者、取消第二账号后首个提交只通知一次。
- `python3 -m tests.integration.game_accounts` 4 组、`python3 -m tests.integration.game_recovery` 12 组、`python3 -m tests.integration.game_journal` 4 组、`python3 -m tests.integration.game_pc_receipts` 5 组通过。PC 新增范围游标超前、缺失、回退、设备或摘要异常。以上五个游戏入口共 32 组。
- `python3 verify_source.py --integration --recorder --performance --swift-contract` 通过，136 项 Python、31 个 Node 脚本、时区、JS 语法、临时记录器进程、回环 HTTP、断网和恢复、性能采样、Swift Foundation 合同。未开启浏览器参数。`node --test tests/javascript/agent-exchange.test.js` 另跑 11 项通过。
- `cat ios/StoreSearch.swift ios-search-contract.swift | swift -` 通过。账号账本合同以临时 sha256sum 适配运行，迁移、重载、三账号、损坏和 Epic 原图等检查通过，未覆盖 Apple CryptoKit。
- `find ios ios-tests ios-ui-tests -name "*.swift" | xargs swiftc -frontend -parse -target arm64-apple-ios17.0` 通过 56 文件。`git diff --check origin/Games..HEAD` 通过。

综合回归在 97f0722 后运行。后续修改后复跑相应用例、PC 交换 11 项、游戏自动更新和恢复、全部 Swift 条件解析。脚本验证提取的 Swift 声明及合成服务，不含实际 WebKit、SwiftUI 通知和视图生命周期。

## 待执行

无 Xcode 或 iOS 设备，未执行 Apple SDK 类型检查、XCTest、原生导航、iPad 实际双窗口和宿主自动检查开关切换。未使用真实凭据或用户数据库，未验证公开服务授权、私密账号、真实云盘和设备断电。当前无法据此宣称最终发行验收通过。

# Games 第十三批 · 回归与交接

## 追加回归 · Web 首屏连接队列

`6e8cf2126322b6299b1ea751eb53a2274f5cbc75`。整合并发检查曾发现浏览器首屏脚本连接被拒绝。Windows Python 3.13.3 实测标准库 ThreadingHTTPServer 等待队列为 5，首页有 15 个脚本，完整 web_shell.ASSETS 表共 20 项。新增 test_web_shell_listen_backlog 在原实现失败。PlayLog 的 HTTP 派生类在监听前将等待队列设为标准库默认值和 64 中较大者，测试与生产都调用 server.ThreadingHTTPServer，标准库全局设置不变。该值控制等待接受的连接，无法保证浏览器一定成功加载。

- `python -W error::ResourceWarning -m unittest tests.python.test tests.python.test_personal_bundle`，Windows 12 项通过。
- `python -W error::ResourceWarning -m unittest discover -s tests/python -t .`，Windows 136 项通过，未见 ResourceWarning、WinError 或退出异常。
- 本次新增测试直接核对运行中的服务器类和队列与全表规模的关系。12 次并发浏览器复验由整合分支单独记录。下列 135 项为本次改动前的 WSL 结果。

2026-12-24，Windows Games 工作树及隔离 WSL Swift 6.1.2。起点 `origin/Games` 为 `d64020c3de879c614eb6143e22843b4b870a277e`。使用合成数据、仓库示例和临时目录。唯一实时平台检查为未登录的公开 Steam 商店。

| 源码提交 | 本轮范围 |
| --- | --- |
| `6aa73c5cf65aa5bc5ce014dc27700e17530b2cdd` | G-043 目录与接收回执 |
| `aad946b904cf78b07c319c5f5c26a6a0355e1de7` | G-044 PC 标记和回放 |
| `38e0e20495dd20096d17b6597df10d42b1008c86` | G-045 平台身份与资料 |
| `ab228c88c8f4f0753e006b9a4660e2259ff2b4be` | G-046 帮助导航和辅助操作 |
| `2ae3f6015b0d67bdf913568efc5983c8d87ca652` | G-047 重复键与备用 ZIP |

## 实际执行

- `python3 -m tests.integration.game_recovery` 通过 12 组，含五类帮助搜索、底栏排序边界、层级策略、目录分块和损坏回执。
- `python3 -m tests.integration.game_accounts` 通过 4 组，含身份和自动更新权限、异常账本和选择、同名游戏与过期接收确认。使用显式合成身份，禁止访问真实档案和凭据。
- `python3 -m tests.integration.game_pc_receipts` 通过 4 组，读取仓库两份 A8 标记，覆盖替代 ZIP 位置、重复及冲突、游标断档、索引与 ZIP 回放。未调用实际文件提供器。
- `python3 -m tests.integration.game_journal` 通过 4 组，含只读预检、两窗口写入与服务器冲突。上述脚本提取 Swift 声明，替代界面或外部依赖。
- `python3 verify_source.py --integration --recorder --performance --swift-contract` 通过，135 项 Python、31 个 Node 脚本、时区与语法、Linux 临时进程、回环 HTTP 队列和恢复、性能采样及 Foundation 合同。无发行性能阈值。
- Windows Chrome 和 Playwright 执行 `python -c 'import verify_source;verify_source.browser()'`，通过六平台合成 DOM、320/390/1120 px 六布局八配色明暗与玻璃开关、Web Locks、离线重载与升级保留。
- `cat ios/StoreSearch.swift ios-search-contract.swift | swift -` 离线搜索合同通过。`cat ios/StoreSearch.swift ios-search-live.swift | swift -` 返回 STEAM_PAGES_OK 25 25 与 STEAM_QUERY_OK 25。另用临时 sha256sum 适配运行 ios-ledger-contract.swift，迁移、多账号、旧版本写入与原图保护通过，未验证 CryptoKit。
- `find ios ios-tests ios-ui-tests -name "*.swift" | xargs swiftc -frontend -parse -target arm64-apple-ios17.0` 通过 56 文件。`git diff --check origin/Games..HEAD` 通过。

综合回归随 G-045 至 G-046 执行，G-047 最后复跑账号、PC 和全部 Swift 解析。没有 Xcode、模拟器、设备和授权账号。未执行原生编译、XCTest、侧滑、截图、VoiceOver、Keychain、真实云盘或多设备验收。历史失败 51371472035 保持待验，见 [下一步](NEXT_WORK_PLAN.md)。

# Games 第十二批 · 回归与交接

2026-12-24，Windows Games 工作树及隔离 WSL。开发起点和复核到的 `origin/Games` 为 `0df32e3008de18b0f1bc402517303c5872ac593f`。仅使用临时目录、隔离偏好域及合成数据。

| 源码提交 | 本轮范围 |
| --- | --- |
| `70ff7f13a38b24b0237c84896a093d676be64c93` | G-038，个人缓存同步与旧草稿保护 |
| `e750c4a46498e408071d91ecabaa08173cfa06f5` | G-039，窗口连接、同步互斥、队列和目录 |
| `8eaaf3d497b87b3d16487b143e69b019c9a8d030` | G-040，Steam 成就与个人挑战草稿 |
| `6ffad1bd118165a86ef56703adca0f0fd9e54070` | G-041，列表维护、游戏库、模型合同 |
| `bfcef51548efd96d7a6089b63057e686eb7e2e4d` | G-042，备份中心只读个人档案预检 |

## 已执行

完整回归对应 6ffad1b。新增预检接口后在 bfcef51 复跑游戏两组 Swift 脚本及 iOS 解析。

- WSL Swift 6.1.2 运行 `python3 -m tests.integration.game_recovery`，9 组通过。覆盖旧回执恢复和十万项投影、日志与版本组回退、同档案锁、连接变更、队列插入/覆盖/删除/副本、成就边界与草稿、智能列表操作和个人缓存兼容。
- `python3 -m tests.integration.game_journal`，4 组通过。先在不创建模型时检查版本、重复档案、同名列表、评分和日期，然后直接使用生产模型，替代 SwiftUI 状态包装、网络及依赖 Keychain 的验证入口，脚本只接受 example.invalid 合成请求。验证并发编辑、导出、旧导入、复用版本号、第二请求失败/损坏/回退时原始字节不变、错误 200 和有效 409、本机及远端隔离。
- `python3 -m unittest tests.python.test_personal_bundle`，7 项 HTTP 等测试通过。Windows 初测曾在退出时报告临时 SQLite 文件占用，已在下方复验关闭。
- `python3 verify_source.py --integration --recorder --performance --swift-contract` 通过，135 项 Python、31 个 Node 脚本、时区与 JS 语法、真实 Linux 临时进程、回环 HTTP 队列与备份恢复、性能和 Foundation 合同。性能未设发行阈值。
- `cat ios/StoreSearch.swift ios-search-contract.swift | swift -` 通过。沿用上一批隔离的 sha256sum 适配运行账号账本合同，三账号、迁移及原图等通过，未验证原生 CryptoKit。
- Windows Playwright + Chrome 运行 `python -c 'import verify_source; verify_source.browser()'` 通过，覆盖六平台合成 DOM、320/390/1120 px 六布局八配色与深浅色、Web Locks、离线重载及 Service Worker 升级保留记录。
- `find ios ios-tests ios-ui-tests -name '*.swift' | xargs swiftc -frontend -parse -target arm64-apple-ios17.0` 通过，共 56 个文件。另执行 `git diff --check`。

## Windows 测试退出清理复验

测试修复 `50affb4896f637ca91390c85126ec16998fa20eb`。初测 Windows 单跑虽然报告 7 项成功，进程退出时仍报 WinError 32。开启 ResourceWarning 确认六个 setUp 数据库连接没有关闭。sqlite3 上下文只管理事务，测试现显式关闭临时连接，共享 HTTP 服务在退出时停止监听、等待线程与处理器结束，再清理本次临时目录。整套复跑还查出同库其他测试连接和三次 watchlist.connect 调用未释放，已按相同规则修复。未改服务端业务或删除既有文件。

Windows 3.13.3 与 WSL 3.12.3 均连续五次单跑通过。补齐其余共享测试连接关闭后，两边再次执行下列命令，分别 7 项和 135 项通过。检查完整进程输出，未出现 ResourceWarning、WinError、Traceback 或退出清理异常。Windows 另在新建独立临时目录复验，子进程完成后目录为空。

- `python -W always::ResourceWarning -m unittest tests.python.test_personal_bundle`
- `python -W always::ResourceWarning -m unittest discover -p "test*.py"`

WSL 使用 python3。此前报告的测试临时库占用已解决，Apple 设备和真实账号验证范围不变。

## 尚未验收

本轮未运行 Apple SDK 编译、XCTest、模拟器截图、真机、真实 Steam/Epic/GOG、真实服务器凭据、文件提供器或 Windows Agent 到手机联调。请在同一整合 SHA 复核 [计划](NEXT_WORK_PLAN.md) 的多窗口冲突、前后台切换、侧滑和双机云盘场景。当前结果支持进入整合复验，不能关闭发行阻塞。

# Games 第十一批 · 回归与交接

2026-12-24。Windows 独立工作树，活动分支 `Games`。下列 SHA 均为游戏分支，宿主跟踪见整合分支。合成档案和临时目录测试不读取真实账号或用户数据库。

| 源码提交 | 验证范围 |
| --- | --- |
| `f4eaa07709348194240cc3f8bad3b4e5353582b3` | 起点，PC 投影回执及之前十批。Windows 基线回归通过 |
| `7c94d8fc1a92d4e44ee91188be5efeb32e5b1497` | G-033，设置、帮助、应用内诊断与导航测试 |
| `d8fd8c2eca28caf3576b85957c646d4706f5d9ce` | G-034，本机恢复、目录回执、版本与商品身份 |
| `ffdf4f0444e2fab30ea7dffb5c51386c0a19cb1a` | G-035/036，场景轮询、账号读取、Steam 搜索与发现 |
| `4229cdb3fcfb8d6bd84885ab27f07303932ce959` | G-037，版本分组保护及最终游戏源码回归 |

## 已执行

- Windows 基线及 G-033 使用 `PYTHONUTF8=1`，运行 `python verify_source.py --integration --performance` 通过。
- Windows 上用 Playwright 与本机 Chrome 在隔离上下文运行 `python -c 'import verify_source; verify_source.browser()'`。六平台合成 DOM、320/390/1120 px 六布局八配色、深浅色、玻璃开关、两页锁协调、离线刷新与 Service Worker 升级保留记录均通过。该结果属于 Web。
- WSL Ubuntu 24.04、Swift 6.1.2 下运行 `python3 verify_source.py --integration --recorder --performance --swift-contract` 通过。末次源码为 4229cdb，覆盖 135 个 Python 测试、31 个 Node 脚本（含 Agent JS 11/11）、DST、JS 语法、隔离进程、回环 HTTP 多端冲突及备份恢复、10000 条统计基准、Swift 场次/日历/旧档恢复和小程序合同。性能测试记录结果，未设发行阈值。
- `python3 -m tests.integration.game_recovery` 通过。直接抽取生产声明，在临时目录与独立偏好域测试目录写入前后两阶段、过期和损坏回执、错误设备、PC 投影删除重放、100000 条回执往返、日志容量及清空、分组回退与损坏保护。Linux 对不可用的 Apple Application Support 入口设为误调用即失败。未运行文件提供器协调。
- `cat ios/StoreSearch.swift ios-search-contract.swift | swift -` 通过。检查空输入、精确标题、歧义和版本、商店标签及评测、Epic 图片来源、公开成就、离线别名与排序、游标上限。
- `cat ios/StoreSearch.swift ios-search-live.swift | swift -` 在 G-036 源码上实测公开 Steam 商店，热销两页各 25 项且第二页含新增商品，中文别名查询返回 25 项并命中预期 ID。无登录，未验证私有库、授权保持、价格准确性或其他地区。
- `find ios ios-tests ios-ui-tests -name '*.swift' | xargs swiftc -frontend -parse -target arm64-apple-ios17.0` 通过，56 个游戏 Swift 文件。仅语法，不能代替 SDK 类型检查或原生 UI 测试。
- `git diff --check` 通过。

## 验证边界

直接执行 `cat ios/Session.swift ios/AccountLedger.swift ios-ledger-contract.swift | swift -` 缺少 Apple CryptoKit。补充兼容测试在临时输入将 SHA256.hash 映射至系统 sha256sum，拒绝访问默认 Application Support 路径，其余账本业务和合同沿用仓库源码，三账号隔离、迁移、旧回执、损坏保护、Epic 标题与封面断言通过。该适配未进入 App 或仓库，原生 CryptoKit 合约仍待重跑。

[历史失败分析](../research/GAMES_RESEARCH.md) 和 [真机清单](../mobile/IOS_ACCEPTANCE.md) 继续适用。未执行 Xcode、九组 XCTest、模拟器截图、设备安装与升级、真实 Steam/Epic/GOG、账号撤权、网盘和 Windows Agent → iOS 真机交换。集成后应先复核退出游戏时轮询暂停、返回时编辑和导航保留，再验侧滑、动态字号、深浅色、六布局八配色与单独备份恢复。不得据此签名、发行或关闭 N1/N3/N5。
