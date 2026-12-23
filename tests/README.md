# PlayLog 源码回归

从仓库根目录运行，生产入口与 .github 工作流不改变：

```sh
python -m unittest discover -p "test*.py"
python verify_source.py
python verify_source.py --integration --recorder --performance
node tests/javascript/stats.test.js
python -m tests.integration.recorder_smoke
python -m tests.integration.r5_integration
```

- `python/`：Python 回归；包含共享合成测试服务器和夹具。用根目录 unittest discovery 保持模块身份一致。
- `javascript/`：原根目录 JS 回归与基准脚本，命令的工作目录为仓库根。
- `integration/`：隔离进程、HTTP 回执及历史浏览器 smoke；使用 Python 模块调用。
- 根目录 `account-browser.smoke.js`、`web-theme-browser.smoke.js` 是已有 CI 路径契约，暂不移动。
- 原生 iOS 与 Android 仍位于现有目录。不得把合成测试结果标为实体设备、真实账号、签名或发行验收。
