#Requires -Version 7.0

<#
.SYNOPSIS
    使用固定 HTTP 代理预设启动 Codex 桌面应用。

.DESCRIPTION
    默认查找当前用户安装的 Microsoft Store 版 Codex。
    应用及 HTTP_PROXY、HTTPS_PROXY 使用本机 127.0.0.1:7897 上的 HTTP 代理。
    子进程的 ALL_PROXY 使用同一地址的 SOCKS5 代理。

    -ProxyHost 和 -ProxyPort 同时覆盖应用参数和子进程代理，-ExecutablePath 指定程序路径。
    -SetEnv NAME=value 覆盖子进程环境变量，可重复指定。-Help 显示完整的启动器选项。
    正常启动时会按可执行文件的完整路径匹配并强制重启已运行的 Codex。-Try 预览环境变量和完整启动命令。

.EXAMPLE
    .\codex-2401.ps1

    使用默认代理启动 Codex。

.EXAMPLE
    .\codex-2401.ps1 -ProxyPort 7890 -Try

    预览 Codex 使用本机 7890 端口时的环境变量和完整启动命令。

.EXAMPLE
    .\codex-2401.ps1 -ExecutablePath 'D:\Apps\Codex\Codex.exe'

    使用指定的 Codex 安装路径启动。

.EXAMPLE
    .\codex-2401.ps1 -SetEnv 'NO_PROXY=localhost,127.0.0.1' -Try

    预览 Codex 子进程将本机地址设为代理例外时的环境变量和启动命令。

.NOTES
    Requires: Windows, PowerShell 7, Codex
#>
param()

try {
    Import-Module (Join-Path $PSScriptRoot '../lib/PresetLauncher.psm1') -Force -ErrorAction Stop
    Invoke-PwPresetLauncher -ScriptPath $PSCommandPath -Invocation $MyInvocation -Tokens $args -ProxyType 'http' -ResolveExecutable {
        try {
            $packages = @(Get-AppxPackage -Name 'OpenAI.Codex*' -ErrorAction Stop)
        }
        catch {
            throw "无法查询商店版 Codex。可用 -ExecutablePath 指定程序路径。$($_.Exception.Message)"
        }

        $executablePath = Resolve-PwStoreAppExecutable -Packages $packages -PreferredPackageName 'OpenAI.Codex' -PreferredExecutableNames @('Codex.exe')
        if ($executablePath) { return $executablePath }

        throw '找不到商店版 Codex 的主程序。可用 -ExecutablePath 指定程序路径。'
    }
}
catch {
    Write-Error -Message $_.Exception.Message -ErrorAction Continue
    exit 1
}
