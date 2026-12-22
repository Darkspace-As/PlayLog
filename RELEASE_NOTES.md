# PlayLog 游迹 · v0.4.0-rc.1

供个人测试的预发布。Web / PWA、桌面记录器和自托管服务需要 Python 3.12。iOS 仅提供源码，此次没有签名 IPA 或 App Store 版本。

| 下载文件 | 用途 |
|---|---|
| PlayLog-0.4.0-rc.1-web.pyz | 单文件 Web 服务，使用 Python 启动 |
| PlayLog-0.4.0-rc.1-desktop.zip | 电脑自动记录，解压后运行，需 Tk 和 psutil |
| PlayLog-0.4.0-rc.1-portable.zip | Web、桌面、Docker Compose、备份工具与四个小程序示例 |
| SHA256SUMS | 验证以上三个包的 SHA-256 |

## 首次运行

在独立且可写的目录中启动，默认数据库保存在当前目录。PowerShell 7.1+ 下输入自己保存的随机 ASCII 密钥，建议至少 32 位。

~~~powershell
$env:PLAYLOG_KEY = Read-Host "PlayLog key" -MaskInput
python PlayLog-0.4.0-rc.1-web.pyz
~~~

macOS 或 Linux 可在 Bash 中运行以下命令。

~~~bash
read -rs -p 'PlayLog key: ' PLAYLOG_KEY
export PLAYLOG_KEY
python3 PlayLog-0.4.0-rc.1-web.pyz
~~~

访问 http://127.0.0.1:8787 。使用整合包时先解压，把上述启动命令改成 python server.py。桌面包解压后运行 python -m pip install -r requirements.txt，再运行 python desktop.pyw。多设备访问请通过 HTTPS 反向代理。

## 本版体验

- 可编辑首页，支持十个内置组件和本地小程序。可从公开 GitHub 文件链接或本地 JSON 安装，新增权限须重新确认。
- 待玩清单、快捷补录、周目目标、往年同日和月度回顾。年度卡默认隐藏游戏名，可在本机预览。
- 离线队列、同步冲突对照、档案隔离、独立设备授权和备份恢复。

## 升级和限制

请先保存原程序、配置、待传记录和数据库副本。完整包在旧版服务器目录执行 python backup.py before-upgrade.db，备份文件名须未被占用。先在隔离目录验证恢复，再停服务并整体更新。不要覆盖原数据库或清除浏览器站点数据。关闭旧标签页，联网重新打开以更新 v30 缓存。

桌面包是 Python 程序，未打包为 EXE。Linux 进程检测和回环 HTTP 已测试，Windows 与 macOS 图形界面、真实浏览器安装、第三方登录、实际公开链接与 iPhone 尚待验证。请勿直接替换唯一生产副本。
