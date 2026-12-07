#Requires -Version 7.0

<#
.SYNOPSIS
    切换当前 PowerShell 进程的环境变量代理。

.DESCRIPTION
    直接在需要代理的 PowerShell 终端运行脚本。无参数时切换开关，开启时使用 http://127.0.0.1:7897。
    指定 -Type、-HostIp 或 -Port 时开启代理并应用给出的设置。
    此终端随后启动的程序会继承这些代理环境变量。

.PARAMETER Type
    代理协议。支持 http、socks5 和 socks5h，默认 http。socks5h 由代理解析域名。

.PARAMETER HostIp
    代理主机名或 IP 地址，默认 127.0.0.1。

.PARAMETER Port
    代理端口，默认 7897。显式指定 0 时使用 HTTP 7890 或 SOCKS5 1080。

.PARAMETER Status
    查看当前 PowerShell 进程的代理环境变量。

.PARAMETER Test
    开启代理后，用 curl 请求 https://api.ipify.org 检查出口 IP。

.EXAMPLE
    .\proxy-2401.ps1

    以默认设置开启代理。再次运行即可关闭。

.EXAMPLE
    .\proxy-2401.ps1 -Type socks5h -Port 1080

    使用本机 1080 端口上的 SOCKS5 代理，由代理解析域名。

.EXAMPLE
    .\proxy-2401.ps1 -Status

    查看当前终端的设置。

.EXAMPLE
    .\proxy-2401.ps1 -Type http -Test

    应用默认 HTTP 代理并检查出口 IP。

.NOTES
    Requires: PowerShell 7
#>

[CmdletBinding()]
param (
    [ValidateSet('http', 'socks5', 'socks5h')]
    [string]$Type = 'http',

    [string]$HostIp = '127.0.0.1',

    [ValidateRange(0, 65535)]
    [int]$Port = 7897,

    [switch]$Status,

    [switch]$Test
)

$proxyVariables = @('HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY')
$noProxyVariables = @('NO_PROXY')
if (-not $IsWindows) {
    $proxyVariables += @('http_proxy', 'https_proxy', 'all_proxy')
    $noProxyVariables += 'no_proxy'
}
$active = $null -ne ($proxyVariables | Where-Object {
    [Environment]::GetEnvironmentVariable($_, 'Process')
} | Select-Object -First 1)

if ($Status) {
    if (-not $active) {
        Write-Output '当前 PowerShell 进程未设置代理。'
        return
    }

    foreach ($name in $proxyVariables + $noProxyVariables) {
        $value = [Environment]::GetEnvironmentVariable($name, 'Process')
        if ($value) { Write-Output "$name = $value" }
    }
    return
}

$hasExplicitSettings = $PSBoundParameters.ContainsKey('Type') -or
    $PSBoundParameters.ContainsKey('HostIp') -or $PSBoundParameters.ContainsKey('Port')
if ($active -and -not $hasExplicitSettings) {
    foreach ($name in $proxyVariables + $noProxyVariables) {
        Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue
    }
    Write-Output '已清除当前 PowerShell 进程的代理变量。'
    return
}

$hostType = [Uri]::CheckHostName($HostIp)
if ($hostType -eq [UriHostNameType]::Unknown) {
    throw '请为 -HostIp 指定有效的主机名或 IP 地址。'
}
if ($hostType -eq [UriHostNameType]::IPv6 -and -not $HostIp.StartsWith('[')) {
    $HostIp = "[$HostIp]"
}
if ($Port -eq 0) {
    $Port = if ($Type -eq 'http') { 7890 } else { 1080 }
}

$proxyUrl = "$($Type.ToLowerInvariant())://${HostIp}:$Port"
$noProxy = 'localhost,127.0.0.1,::1'
foreach ($name in $proxyVariables) {
    [Environment]::SetEnvironmentVariable($name, $proxyUrl, 'Process')
}
foreach ($name in $noProxyVariables) {
    [Environment]::SetEnvironmentVariable($name, $noProxy, 'Process')
}
Write-Output "当前 PowerShell 进程已开启代理 $proxyUrl"
Write-Output "NO_PROXY = $noProxy"

if ($Test) {
    $curl = if ($IsWindows) { 'curl.exe' } else { 'curl' }
    try {
        $ip = & $curl --fail --silent --max-time 4 'https://api.ipify.org'
        if ($LASTEXITCODE -eq 0 -and $ip) {
            Write-Output "当前出口 IP $ip"
        }
        else {
            Write-Warning '连通性检测失败，请检查代理地址及端口。'
        }
    }
    catch {
        Write-Warning "无法执行 curl 连通性检测。$($_.Exception.Message)"
    }
}
