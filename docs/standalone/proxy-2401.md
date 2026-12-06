# proxy-2401.ps1

切换当前 PowerShell 终端的代理环境变量。在需要代理的终端里直接调用脚本，该终端随后启动的程序会继承设置。

```powershell
# 在启用默认 HTTP 代理 http://127.0.0.1:7897 和关闭代理之间切换
.\standalone\proxy-2401.ps1

# 指定 SOCKS5h，让代理服务器解析域名
.\standalone\proxy-2401.ps1 -Type socks5h -Port 7897

# 查看当前设置
.\standalone\proxy-2401.ps1 -Status
```

显式指定 `-Type`、`-HostIp` 或 `-Port` 会立即应用本次设置。设置代理时可以附加 `-Test`，用 `curl` 检查出口 IP。
