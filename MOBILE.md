# 游迹 · 手机测试版 0.4.0-mobile.1

> **2026-12-22 · 移动构建 4**　[iPhone ZIP](https://github.com/Darkspace-As/PlayLog/actions/runs/50953791602/artifacts/17503391457) · [Android ZIP](https://github.com/Darkspace-As/PlayLog/actions/runs/50953791602/artifacts/17503397909) · [同步与升级指南](MOBILE_SYNC.md) · [账号说明](IOS_ACCOUNTS.md)。iPhone 为未签名 IPA，Android 为临时签名测试 APK。先备份，勿直接卸载。iOS 支持前台文件夹交换，Android 支持手动文件交换。自动同步默认关闭。

手机优先，旧版 Web、Python 和桌面附件不需要装到手机上。

## Android 9 及以上

下载 **PlayLog-Android-preview.apk**，在系统文件管理器中打开并按系统提示安装。建议更新 Android System WebView。首次打开可直接在本机添加游玩记录，无需电脑或 Python。

这是内置 Web 界面的 Android 应用，支持本地档案、组件、JSON 小程序和文件导入导出。暂未提供服务器同步、平台登录或电脑进程计时。链接导入需要网络。请先用测试数据验证保存、重启和导出。使用临时测试签名，后续版本可能需要卸载重装，卸载会清空本机数据，务必提前导出并核对备份。

## iPhone · iOS 17 及以上

**PlayLog-iOS-unsigned.ipa** 是 SwiftUI 真机架构的未签名包，不能在 iPhone 上点击直接安装。没有 TestFlight 或 App Store 链接。开发者可在 Mac 上解压本版源码，安装 XcodeGen，进入 ios 目录执行以下命令。

~~~sh
xcodegen generate
open PlayLog.xcodeproj
~~~

在 Xcode 的 Signing & Capabilities 中选自己的开发团队和可用的 Bundle ID，连接 iPhone 后运行。正式分发仍需 Apple 签名及对应渠道的审核或设备授权。

## 验证范围

构建流程核验 APK 签名、启动入口与资源，核验 IPA 的 iPhoneOS 平台、arm64 和归档完整性。SHA256SUMS 用于下载核对。两端均未通过真机验收，暂不建议存放唯一档案。
