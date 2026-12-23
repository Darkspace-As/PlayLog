# 游迹快速开始

[返回 README](../README.md) · [移动安装](mobile/MOBILE.md) · [同步与恢复](mobile/MOBILE_SYNC.md)

## 浏览器与服务器

保持同一可写工作目录，使用自己的至少 32 位随机 ASCII 密钥，勿把密钥保存到仓库。

**macOS / Linux (Bash)**

```sh
read -rs -p 'PlayLog key: ' PLAYLOG_KEY
export PLAYLOG_KEY
python3 server.py
```

**PowerShell 7.1+**

```powershell
$env:PLAYLOG_KEY = Read-Host "PlayLog key" -MaskInput
python server.py
```

使用 Web 单文件包时，将 server.py 替换为解压后的 .pyz 文件名。打开 [http://127.0.0.1:8787](http://127.0.0.1:8787)，在今天页创建测试场次。跨设备连接使用自己的 HTTPS 部署及可撤销的设备码。Docker 用户先在本地配置 PLAYLOG_KEY，然后运行 `docker compose up -d`；数据目录与直接运行有所不同。

## 自动记录

```sh
python -m pip install -r requirements.txt
python desktop.pyw
```

先核对游戏进程映射，再开始记录。平台累计时间与实际记录分开储存，重叠游玩区间统计时去重。

## 组件与小程序

首页组件可调整顺序、显示和隐藏。布局导出不包含私人记录与授权。小程序支持文件与公开 GitHub JSON 链接；私有仓库请自行下载 JSON，不粘贴令牌。预览后确认安装、启用、批准读取并固定首页，权限增加需重新确认。查看 [作者手册](../miniapps/README.md)。

## 开发及升级

```sh
python verify_source.py --integration --recorder --performance
python build_release.py
```

Android SDK 配置与本地签名请看 [移动安装](mobile/MOBILE.md)。iPhone 需要 macOS、Xcode 与 XcodeGen。不要清除已有应用或站点数据后再试恢复；先核对导出的档案和数据库副本。完整步骤见 [验收及升级](../RELEASE_CHECKLIST.md)。
