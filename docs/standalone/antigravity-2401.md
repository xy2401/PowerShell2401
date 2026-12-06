# antigravity-2401.ps1

在 Windows 的 PowerShell 7 中使用代理预设启动 Antigravity。默认代理地址为 127.0.0.1:7897。应用使用 SOCKS5，子进程的代理环境变量使用 SOCKS5h。

```powershell
# 使用默认预设启动 Antigravity
.\standalone\antigravity-2401.ps1
```

`-ProxyHost` 和 `-ProxyPort` 同时覆盖应用参数和子进程的代理环境变量。用 `-ExecutablePath` 指定安装路径，用 `-Help` 查看全部选项。正常启动时，脚本会按可执行文件的完整路径匹配并强制重启正在运行的 Antigravity。用 `-Try` 预览启动命令和环境变量。
