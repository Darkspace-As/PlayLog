# 游迹 · 测试构建与安装

[当前候选下载与校验](docs/builds/3f7898f/README.md) · [历史预发布 v0.4.0-rc.2](https://github.com/Darkspace-As/PlayLog/releases/tag/v0.4.0-rc.2) · [同步与备份](MOBILE_SYNC.md) · [账号说明](IOS_ACCOUNTS.md)

升级前从旧版手动导出一份跨设备文件，到隔离环境核对账号数、场次和个人档案。保留原应用和备份。iPhone 包需要签名，Android 使用临时签名。

手机优先，旧版 Web、Python 和桌面附件不需要装到手机上。

## Android 9 及以上

> 当前候选新增原生游戏库搜索、六平台本机账号和目录写入中断恢复。历史预发布包不含本轮更新，按 BUILD_INFO.txt 中的源代码提交识别候选。

下载 **PlayLog-Android-preview.apk**，在系统文件管理器中打开并按系统提示安装。建议更新 Android System WebView。首次打开可直接在本机添加游玩记录，无需电脑或 Python。

顶部原生工具栏提供「快速记录」「最近游玩」「设备同步」。快速记录使用当前时间作为结束时间，可从已导入或本机新建账号选择别名。「设备同步 → 添加本机账号」仅建立用于记录的档案，不能读取平台数据。与其他记录重叠时会提示。选择同一个已授权文件夹后，Android 会在前台自动写出自己的数据，其他设备的数据需核对后接收。

主界面继续使用内置 WebView，支持本地档案、组件、JSON 小程序和文件导入导出。暂未提供服务器同步、平台登录或电脑进程计时。链接导入需要网络。请先用测试数据验证保存、重启和导出。使用临时测试签名，后续版本可能需要卸载重装，卸载会清空本机数据，务必提前导出并核对备份。

## iPhone · iOS 17 及以上

**PlayLog-iOS-unsigned.ipa** 是 SwiftUI 真机架构的未签名包，不能在 iPhone 上点击直接安装。没有 TestFlight 或 App Store 链接。开发者可在 Mac 上解压本版源码，安装 XcodeGen，进入 ios 目录执行以下命令。

~~~sh
xcodegen generate
open PlayLog.xcodeproj
~~~

在 Xcode 的 Signing & Capabilities 中选自己的开发团队和可用的 Bundle ID，连接 iPhone 后运行。正式分发仍需 Apple 签名及对应渠道的审核或设备授权。

## 验证范围

构建流程核验 APK 签名、启动入口与资源，核验 IPA 的 iPhoneOS 平台、arm64 和归档完整性。Actions 下载的是 ZIP 归档，解压后使用其中的安装包。两端均未通过真机验收，暂不建议存放唯一档案。

## 同一签名覆盖升级（开发者）

CI APK 使用临时签名，不会请求或存储个人密钥。已有安装若签名不同，不能直接覆盖。想连续测试升级，请保留你自己的 Android keystore、别名和原应用 ID，并在本机配置以下环境变量再执行 `bash android/build.sh`：

| 环境变量 | 说明 |
|---|---|
| PLAYLOG_ANDROID_KEYSTORE | 私有 keystore 的本机路径 |
| PLAYLOG_ANDROID_KEY_ALIAS | 原签名别名 |
| PLAYLOG_ANDROID_STORE_PASS | 存储库密码 |
| PLAYLOG_ANDROID_KEY_PASS | 私钥密码 |

四项同时配置，缺少任何一项会停止，而非回落为临时签名。密码与密钥不写入 Git。CI 仍验证临时测试包。若使用 Apple 开发团队，保持已有 Team、Bundle ID、签名身份及配置；不要先卸载旧应用。

## 核对下载文件

如统一汇总作业成功，从 Actions 下载 `PlayLog-validated-preview`；当前 3f7898f 候选请按 [构建记录](docs/builds/3f7898f/README.md) 下载独立产物并取完整校验文件，或使用交付给用户的已核验总包。解压后先读 BUILD_INFO.txt，确认源代码提交，再执行 `sha256sum --check SHA256SUMS`（macOS 可用 `shasum -a 256 -c SHA256SUMS`）。五个文件全部列入校验。Windows 可使用 `Get-FileHash -Algorithm SHA256` 逐个比较。此验证只证明包内容一致，正式签名和真机恢复仍须另验。
