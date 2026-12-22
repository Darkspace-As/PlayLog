# PlayLog 游迹 · v0.4.0-rc.2

## 当前主分支开发候选（非新的 GitHub Release）

本轮合并移动端整改，构建来源请以候选包中的 BUILD_INFO.txt 和对应 Actions 运行记录为准。以下“个人测试预发布”保留为已发布 Build 7 的历史说明。

- iOS 六平台账号核对、账号独立数据、封面、组件及快速记录得到改进；出现网页昵称变化时先要求确认。
- iPhone 与 Android 接收和文件写入中断恢复保留来源，Android 增加本机多账号、新商品预览补充和从库选游戏。
- 下载 `PlayLog-validated-preview` 可取得五个平台包、统一 SHA256SUMS 和构建信息。需要真机签名、真实授权和备份测试。不可将候选等同于正式发行。

个人测试预发布 · 构建 7。**请先导出并核对备份，保留原应用。** iOS 需要签名，Android 使用临时测试签名。旧版无法覆盖升级时不要直接卸载。Web、桌面记录器和自托管服务需要 Python 3.12。

- iPhone 账号页分开显示本次读取和历史保留项目。继续加载网页时保留勾选，自动刷新跳过没有读到的项目与字段。改进 Steam 重复链接和游玩时长识别，遇到 GOG、Epic 异常分页会暂停。
- iPhone 读取已配对设备时检查记录版本。目录里的本机文件与之前写入的版本不一致时，先保留两边数据。旧版升级后首次遇到提示，请手动另存本机备份，保留旧目录，改选专用空文件夹。
- Android 的接收确认只适用于已预览的合并内容。若本机已经编辑，请重新预览。Android 仍以离线记录和文件交换为主，未接入原生平台登录。
- 登录过期、真实账号库完整度、两台手机与第三方网盘、固定签名升级仍需实测。安装与验收见 [手机指南](https://github.com/Darkspace-As/PlayLog/blob/v0.4.0-rc.2/MOBILE.md)。

| 下载文件 | 用途 |
|---|---|
| PlayLog-iOS-unsigned.ipa | iOS 17+，未签名 |
| PlayLog-Android-preview.apk | Android 9+，临时签名 |
| PlayLog-0.4.0-rc.2-web.pyz | 单文件 Web 服务，使用 Python 启动 |
| PlayLog-0.4.0-rc.2-desktop.zip | 电脑自动记录，解压后运行，需 Tk 和 psutil |
| PlayLog-0.4.0-rc.2-portable.zip | Web、桌面、Docker Compose、备份工具与四个小程序示例 |
| SHA256SUMS | 验证以上五个包的 SHA-256 |

## 首次运行

在独立且可写的目录中启动，默认数据库保存在当前目录。PowerShell 7.1+ 下输入自己保存的随机 ASCII 密钥，建议至少 32 位。

~~~powershell
$env:PLAYLOG_KEY = Read-Host "PlayLog key" -MaskInput
python PlayLog-0.4.0-rc.2-web.pyz
~~~

macOS 或 Linux 可在 Bash 中运行以下命令。

~~~bash
read -rs -p 'PlayLog key: ' PLAYLOG_KEY
export PLAYLOG_KEY
python3 PlayLog-0.4.0-rc.2-web.pyz
~~~

访问 http://127.0.0.1:8787 。使用整合包时先解压，把上述启动命令改成 python server.py。桌面包解压后运行 python -m pip install -r requirements.txt，再运行 python desktop.pyw。多设备访问请通过 HTTPS 反向代理。

## 本版体验

- 可编辑首页，支持十个内置组件和本地小程序。可从公开 GitHub 文件链接或本地 JSON 安装，新增权限须重新确认。
- 待玩清单、快捷补录、周目目标、往年同日和月度回顾。年度卡默认隐藏游戏名，可在本机预览。
- 离线队列、同步冲突对照、档案隔离、独立设备授权和备份恢复。

## 升级和限制

请先保存原程序、配置、待传记录和数据库副本。完整包在旧版服务器目录执行 python backup.py before-upgrade.db，备份文件名须未被占用。先在隔离目录验证恢复，再停服务并整体更新。不要覆盖原数据库或清除浏览器站点数据。关闭旧标签页，联网重新打开以更新 v32 缓存。

桌面包是 Python 程序，未打包为 EXE。Linux 进程检测和回环 HTTP 已测试，Windows 与 macOS 图形界面、真实浏览器安装、第三方登录、实际公开链接与 iPhone 尚待验证。请勿直接替换唯一生产副本。
