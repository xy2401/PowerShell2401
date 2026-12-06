# codex-2401.ps1

在 Windows 的 PowerShell 7 中使用代理预设启动 Codex。默认代理地址为 127.0.0.1:7897。应用代理及子进程的 `HTTP_PROXY`、`HTTPS_PROXY` 使用 HTTP，`ALL_PROXY` 使用 SOCKS5。

```powershell
# 预览为 Codex 子进程设置本机地址的代理例外
.\standalone\codex-2401.ps1 -SetEnv 'NO_PROXY=localhost,127.0.0.1' -Try
```

`-ProxyHost` 和 `-ProxyPort` 同时覆盖应用参数和子进程的代理环境变量。用 `-ExecutablePath` 指定安装路径，用 `-Help` 查看全部选项。正常启动时，脚本会按可执行文件的完整路径匹配并强制重启正在运行的 Codex。`-Try` 只预览启动命令和环境变量。
