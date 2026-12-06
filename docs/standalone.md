# 独立脚本

`standalone/` 下的脚本有各自的入口。以 `./standalone/` 或 `.\standalone\` 开头的命令从仓库根目录执行。切换到其他工作目录后，用脚本的绝对路径调用。通过 `pw2401` 调用的工具可在[命令索引](/)中查阅。

## Chrome 实例启动器

`chrome-profile.ps1` 在 Windows 上的 PowerShell 7 中按实例名启动 Chrome。每个实例都有自己的启动配置和浏览器数据，可以分别保存账号状态、书签和代理设置。以下命令为 `work` 实例预览、保存和复用代理配置。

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

在本机调试时，可以为独立的 `debug` 实例指定端口，再从 Chrome 地址栏手动打开 `chrome://inspect/#remote-debugging` 查看调试设置。

```powershell
.\standalone\chrome-profile.ps1 debug --remote-debugging-port=9222
```

## 单预设应用启动器

这三个入口适用于 Windows PowerShell 7，默认代理地址为 `127.0.0.1:7897`。应用参数和环境变量会随启动请求传给相应的子进程。

| 脚本 | 应用代理 | 子进程代理环境变量 |
| --- | --- | --- |
| `antigravity-2401.ps1` | SOCKS5 | SOCKS5h |
| `antigravity-ide-2401.ps1` | SOCKS5 | SOCKS5h |
| `codex-2401.ps1` | HTTP | `HTTP_PROXY` 和 `HTTPS_PROXY` 用 HTTP，`ALL_PROXY` 用 SOCKS5 |

```powershell
# 使用默认预设启动 Antigravity
.\standalone\antigravity-2401.ps1

# 预览 IDE 使用 7890 端口时的命令
.\standalone\antigravity-ide-2401.ps1 -ProxyPort 7890 -Try

# 预览为 Codex 子进程设置本机地址的代理例外
.\standalone\codex-2401.ps1 -SetEnv 'NO_PROXY=localhost,127.0.0.1' -Try
```

`-ProxyHost` 和 `-ProxyPort` 同时修改应用参数和代理环境变量。用 `-ExecutablePath` 指定自己的安装路径，用 `-Help` 查看其他选项。正常启动时，如果有正在运行的进程，脚本会按可执行文件的完整路径匹配并强制重启匹配到的进程。`-Try` 只预览。

## 当前终端的代理切换

`proxy-2401.ps1` 修改当前 PowerShell 进程的代理环境变量。在需要代理的终端里直接调用脚本，该终端随后启动的程序会继承设置。

```powershell
# 在启用默认 HTTP 代理 http://127.0.0.1:7897 和关闭代理之间切换
.\standalone\proxy-2401.ps1

# 指定 SOCKS5h，让代理服务器解析域名
.\standalone\proxy-2401.ps1 -Type socks5h -Port 7897

# 查看当前设置
.\standalone\proxy-2401.ps1 -Status
```

显式指定 `-Type`、`-HostIp` 或 `-Port` 会立即应用本次设置。设置代理时可以附加 `-Test`，用 `curl` 检查出口 IP。

## Maven 和 JDK 版本组合

`mvn-profile.ps1` 为本次 Maven 命令选定 JDK 和 Maven 安装目录。默认组合名为 `jdk7`。要创建自己的具名组合，可以在 Windows 用户主目录下保存 `.pw2401/mvn.<名称>/launch.json`。例如，`mvn.jdk17/launch.json` 的内容可以写成下面这样，目录请换成实际安装位置。

```json
{
  "javaHome": "D:\\app\\jdk-17",
  "mavenHome": "D:\\app\\apache-maven-3.9.9"
}
```

```powershell
# 预览已经保存的 jdk17 组合
.\standalone\mvn-profile.ps1 -Profile jdk17 -Try verify

# 用 jdk17 组合构建项目，脚本路径按实际位置填写
Set-Location 'D:\Projects\my-app'
& 'D:\Projects\PowerShell2401\standalone\mvn-profile.ps1' -Profile jdk17 clean verify
```

可以用 `-JavaHome` 和 `-MavenHome` 覆盖本次运行。省略 Maven 参数时显示版本。Maven 退出后，脚本会恢复终端原有的 `JAVA_HOME`、`M2_HOME`、`MAVEN_HOME` 和 `PATH`。

## 图片瀑布流拼接

`ff_masonry.ps1` 读取当前目录里的图片，需要 `ffmpeg` 和 `ffprobe` 在 `PATH` 中。先进入图片所在目录，再用脚本的绝对路径运行。

```powershell
Set-Location 'D:\Photos'
& 'D:\Projects\PowerShell2401\standalone\ff_masonry.ps1' -ColumnCount 3 -CanvasWidth 1920 -Gap 10
```

通过 `pw2401` 调用图片拼接时，可查阅 [`ff-masonry` 命令文档](commands/ff-masonry.md)。
