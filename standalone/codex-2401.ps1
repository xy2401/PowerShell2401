#Requires -Version 7.0

<#
.SYNOPSIS
    使用固定 HTTP 代理预设启动 Codex 桌面应用。

.DESCRIPTION
    默认查找当前用户安装的 Microsoft Store 版 Codex。
    应用及 HTTP_PROXY、HTTPS_PROXY 使用本机 127.0.0.1:7897 上的 HTTP 代理。
    子进程的 ALL_PROXY 使用同一地址的 SOCKS5 代理。启动参数可以按本次调用覆盖预设。

.EXAMPLE
    .\codex-2401.ps1

    使用默认代理启动 Codex。

.EXAMPLE
    .\codex-2401.ps1 -ProxyPort 7890 -Try

    预览 Codex 使用本机 7890 端口时的环境变量和完整启动命令。

.EXAMPLE
    .\codex-2401.ps1 -ExecutablePath 'D:\Apps\Codex\Codex.exe'

    使用指定的 Codex 安装路径启动。
#>
param()

try {
    Import-Module (Join-Path $PSScriptRoot '../lib/PresetLauncher.psm1') -ErrorAction Stop
    Invoke-PwPresetLauncher -ScriptPath $PSCommandPath -Invocation $MyInvocation -Tokens $args -ProxyType 'http' -ResolveExecutable {
        try {
            $packages = Get-AppxPackage -Name '*OpenAI*' -ErrorAction Stop
        }
        catch {
            throw "无法查询商店版 Codex。可用 -ExecutablePath 指定程序路径。$($_.Exception.Message)"
        }

        foreach ($package in $packages) {
            if ([string]::IsNullOrWhiteSpace($package.InstallLocation)) { continue }
            $manifestPath = Join-Path $package.InstallLocation 'AppxManifest.xml'
            if (-not [IO.File]::Exists($manifestPath)) { continue }
            [xml]$manifest = Get-Content -LiteralPath $manifestPath -Raw -ErrorAction Stop
            foreach ($application in $manifest.Package.Applications.Application) {
                $relativePath = [string]$application.Executable
                if ([IO.Path]::GetFileName($relativePath) -ne 'Codex.exe') { continue }
                $candidatePath = Join-Path $package.InstallLocation $relativePath
                if ([IO.File]::Exists($candidatePath)) { return $candidatePath }
            }
        }

        throw '找不到商店版 Codex 的 Codex.exe。可用 -ExecutablePath 指定程序路径。'
    }
}
catch {
    Write-Error -Message $_.Exception.Message -ErrorAction Continue
    exit 1
}
