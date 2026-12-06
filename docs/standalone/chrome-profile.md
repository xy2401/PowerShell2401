# chrome-profile.ps1

在 Windows 的 PowerShell 7 中按实例名启动 Chrome。每个实例都有自己的启动配置和浏览器数据，可以分别保存账号状态、书签和代理设置。

## 代理实例

在仓库根目录运行以下命令，为 `work` 实例预览、保存和复用代理配置。

```powershell
.\standalone\chrome-profile.ps1 work -Try --proxy-server=http://127.0.0.1:7897
.\standalone\chrome-profile.ps1 work --proxy-server=http://127.0.0.1:7897
.\standalone\chrome-profile.ps1 work
```

`work` 的启动设置保存在 `~/.pw2401/chrome.work/launch.json`，浏览器数据在同目录的 `user-data/` 里。启动时会打印环境变量覆盖和完整命令。`-Try` 只计算并打印这次的设置，无参数时列出已有实例及其预览，`-Help` 显示完整用法。已运行的实例需要完全退出后重新启动，才能使用修改后的参数或环境变量。

```powershell
# 预览清空已保存的 Chrome 参数后，以无痕模式启动的命令
.\standalone\chrome-profile.ps1 work -Try -ClearArgs --incognito

# 查看参数和更多示例
.\standalone\chrome-profile.ps1 -Help
```

## 本机调试

为独立的 `debug` 实例指定端口，再从 Chrome 地址栏手动打开 `chrome://inspect/#remote-debugging` 查看调试设置。

```powershell
.\standalone\chrome-profile.ps1 debug --remote-debugging-port=9222
```
