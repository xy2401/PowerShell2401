#Requires -Version 7.0

<#
.SYNOPSIS
    使用固定 SOCKS5 代理预设启动 Antigravity。

.DESCRIPTION
    默认从当前用户的本地应用程序目录启动 Antigravity。
    应用使用本机 127.0.0.1:7897 上的 SOCKS5 代理，子进程环境使用 socks5h 进行远程 DNS 解析。
    启动参数可以按本次调用覆盖预设。

.EXAMPLE
    .\antigravity-2401.ps1

    使用默认代理启动 Antigravity。

.EXAMPLE
    .\antigravity-2401.ps1 -ProxyPort 7890 -Try

    预览代理端口改成 7890 后的环境变量和完整启动命令。
#>
param()

try {
    Import-Module (Join-Path $PSScriptRoot '../lib/PresetLauncher.psm1') -ErrorAction Stop
    Invoke-PwPresetLauncher -ScriptPath $PSCommandPath -Invocation $MyInvocation -Tokens $args -ProxyType 'socks5' -ResolveExecutable {
        Join-Path $env:LOCALAPPDATA 'Programs/Antigravity/Antigravity.exe'
    }
}
catch {
    Write-Error -Message $_.Exception.Message -ErrorAction Continue
    exit 1
}
