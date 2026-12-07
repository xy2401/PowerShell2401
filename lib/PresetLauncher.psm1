Import-Module (Join-Path $PSScriptRoot 'LaunchArguments.psm1') -ErrorAction Stop

function Read-PwPresetLaunchOptions {
    param([string[]]$Tokens)

    $options = [pscustomobject]@{
        ProxyHost = '127.0.0.1'
        ProxyPort = 7897
        ExecutablePath = $null
        SetEnvironment = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
        Arguments = [Collections.Generic.List[string]]::new()
        Try = $false
        Help = $false
    }
    $passThrough = $false
    for ($index = 0; $index -lt $Tokens.Count; $index++) {
        $token = $Tokens[$index]
        if ($token.Contains([char]0)) { throw '参数不能包含 NUL。' }
        if ($passThrough) {
            $options.Arguments.Add($token)
            continue
        }
        switch ($token) {
            '--' { $passThrough = $true }
            '-Try' { $options.Try = $true }
            '-Help' { $options.Help = $true }
            { $_ -in '-ProxyHost', '-ProxyPort', '-ExecutablePath', '-SetEnv' } {
                $index++
                if ($index -ge $Tokens.Count -or [string]::IsNullOrWhiteSpace($Tokens[$index])) {
                    throw "$token 需要一个值。"
                }
                $value = $Tokens[$index]
                if ($value.Contains([char]0)) { throw '参数不能包含 NUL。' }
                switch ($token) {
                    '-ProxyHost' {
                        if ([Uri]::CheckHostName($value) -eq [UriHostNameType]::Unknown) {
                            throw '-ProxyHost 需要域名或 IP 地址。'
                        }
                        $options.ProxyHost = $value
                    }
                    '-ProxyPort' {
                        $port = 0
                        if (-not [int]::TryParse($value, [ref]$port) -or $port -lt 1 -or $port -gt 65535) {
                            throw '-ProxyPort 需要 1–65535 之间的整数。'
                        }
                        $options.ProxyPort = $port
                    }
                    '-ExecutablePath' { $options.ExecutablePath = $value }
                    '-SetEnv' {
                        $separator = $value.IndexOf('=')
                        if ($separator -lt 1) { throw '-SetEnv 的格式应为 NAME=value。' }
                        $options.SetEnvironment[$value.Substring(0, $separator)] = $value.Substring($separator + 1)
                    }
                }
            }
            default { $options.Arguments.Add($token) }
        }
    }
    return $options
}

function Show-PwPresetLauncherHelp {
    param([string]$ScriptPath)

    $helpInfo = Get-Help -Name $ScriptPath -Full
    Write-Output $helpInfo.Synopsis
    Write-Output ''
    Write-Output '用法'
    Write-Output "  $([IO.Path]::GetFileName($ScriptPath)) [启动器选项] [应用参数]"
    Write-Output ''
    Write-Output '启动器选项'
    Write-Output '  -ProxyHost HOST       本次启动的代理主机，默认 127.0.0.1。'
    Write-Output '  -ProxyPort PORT       本次启动的代理端口，默认 7897。'
    Write-Output '  -ExecutablePath PATH 使用指定程序。'
    Write-Output '  -SetEnv NAME=value    覆盖子进程环境变量，可多次指定。'
    Write-Output '  -Try                  预览环境变量和完整命令，不重启或启动应用。'
    Write-Output '  -Help                 显示此帮助。'
    Write-Output ''
    Write-Output ($helpInfo.Description.Text -split '\r?\n')
    Write-Output '应用参数按原顺序传入。同名的 --开关会覆盖启动预设中的对应开关。'
    Write-Output '如需把与启动器同名的选项传给应用，可在它前面加带引号的 ''--''。'
    Write-Output ''
    Write-Output '示例'
    foreach ($example in $helpInfo.Examples.Example) {
        Write-Output "  $($example.Code)"
        foreach ($remark in $example.Remarks) {
            if ($remark.Text) { Write-Output "    $($remark.Text)" }
        }
        Write-Output ''
    }
}

function Start-PwPresetProcess {
    param([Diagnostics.ProcessStartInfo]$StartInfo)

    $name = [WildcardPattern]::Escape([IO.Path]::GetFileNameWithoutExtension($StartInfo.FileName))
    $running = @(Get-Process -Name $name -ErrorAction SilentlyContinue |
        Where-Object { $_.Path -ieq $StartInfo.FileName })
    if ($running.Id -contains $PID) { throw '无法用正在运行此脚本的程序作为启动目标。' }
    foreach ($process in $running) {
        Write-Warning "正在重启 $([IO.Path]::GetFileName($StartInfo.FileName))（PID $($process.Id)）。"
        Stop-Process -InputObject $process -Force -ErrorAction Stop
        if (-not $process.WaitForExit(5000)) { throw "等待进程 $($process.Id) 退出超时。" }
    }
    $startedProcess = [Diagnostics.Process]::Start($StartInfo)
    if ($null -eq $startedProcess) { throw '系统未返回启动的应用进程。' }
    $startedProcess.Dispose()
}

function Invoke-PwPresetLauncher {
    param(
        [Parameter(Mandatory)][string]$ScriptPath,
        [Parameter(Mandatory)][ValidateSet('socks5', 'http')][string]$ProxyType,
        [Parameter(Mandatory)][scriptblock]$ResolveExecutable,
        [string[]]$Tokens = @(),
        [Management.Automation.InvocationInfo]$Invocation
    )

    $options = Read-PwPresetLaunchOptions -Tokens @(Get-PwScriptTokens -Tokens $Tokens -Invocation $Invocation)
    if ($options.Help) {
        Show-PwPresetLauncherHelp -ScriptPath $ScriptPath
        return
    }
    if (-not $IsWindows) { throw '此启动器仅支持 Windows。' }
    $executablePath = $options.ExecutablePath
    if (-not $executablePath) { $executablePath = & $ResolveExecutable }
    $executable = Get-Item -LiteralPath $executablePath -ErrorAction Stop
    if ($executable -isnot [IO.FileInfo]) { throw "程序路径需要指向文件：$executablePath" }

    $proxyHostname = $options.ProxyHost
    if ([Uri]::CheckHostName($proxyHostname) -eq [UriHostNameType]::IPv6) {
        $proxyHostname = '[' + $proxyHostname.Trim([char[]]'[]') + ']'
    }
    $endpoint = "${proxyHostname}:$($options.ProxyPort)"
    $proxyUrl = "${ProxyType}://$endpoint"
    $presetArguments = @("--proxy-server=$proxyUrl")
    $customEnvironment = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
    if ($ProxyType -eq 'socks5') {
        $customEnvironment['ALL_PROXY'] = "socks5h://$endpoint"
        $customEnvironment['HTTP_PROXY'] = $customEnvironment['ALL_PROXY']
        $customEnvironment['HTTPS_PROXY'] = $customEnvironment['ALL_PROXY']
        $presetArguments += "--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE $proxyHostname"
    }
    else {
        $customEnvironment['ALL_PROXY'] = "socks5://$endpoint"
        $customEnvironment['HTTP_PROXY'] = $proxyUrl
        $customEnvironment['HTTPS_PROXY'] = $proxyUrl
    }
    foreach ($entry in $options.SetEnvironment.GetEnumerator()) { $customEnvironment[$entry.Key] = $entry.Value }

    $explicitSwitches = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($argument in $options.Arguments) {
        if ($argument.StartsWith('--', [StringComparison]::Ordinal)) {
            [void]$explicitSwitches.Add(($argument -split '=', 2)[0])
        }
    }
    $startInfo = [Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $executable.FullName
    $startInfo.UseShellExecute = $false
    $startInfo.WorkingDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath('.')
    foreach ($argument in $presetArguments) {
        if (-not $explicitSwitches.Contains(($argument -split '=', 2)[0])) {
            $startInfo.ArgumentList.Add($argument)
        }
    }
    foreach ($argument in $options.Arguments) { $startInfo.ArgumentList.Add($argument) }
    foreach ($entry in $customEnvironment.GetEnumerator()) { $startInfo.Environment[$entry.Key] = $entry.Value }

    if ($options.Try) { Write-Output '调试预览：已应用本次设置。' }
    Write-Output '自定义环境变量覆盖（仅应用子进程）：'
    foreach ($entry in ($customEnvironment.GetEnumerator() | Sort-Object Key)) {
        $value = ConvertTo-PwCommandLiteral -Value $entry.Value
        if ($entry.Key -cmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
            Write-Output ('$env:' + $entry.Key + ' = ' + $value)
        }
        else {
            $name = ConvertTo-PwCommandLiteral -Value $entry.Key
            Write-Output "[Environment]::SetEnvironmentVariable($name, $value, 'Process')"
        }
    }
    $commandParts = foreach ($argument in (@($startInfo.FileName) + @($startInfo.ArgumentList))) {
        ConvertTo-PwCommandLiteral -Value $argument
    }
    Write-Output '启动命令：'
    Write-Output ('& ' + ($commandParts -join ' '))
    if ($options.Try) { return }

    Start-PwPresetProcess -StartInfo $startInfo
    Write-Output "已发送启动请求：$($executable.Name)"
}

function Resolve-PwStoreAppExecutable {
    param(
        [AllowEmptyCollection()][object[]]$Packages = @(),
        [string]$PreferredPackageName = 'OpenAI.Codex',
        [string[]]$PreferredExecutableNames = @('Codex.exe')
    )

    $orderedPackages = @(
        $Packages | Where-Object { $null -ne $_ -and $_.Name -ieq $PreferredPackageName }
        $Packages | Where-Object { $null -ne $_ -and $_.Name -ine $PreferredPackageName }
    )
    foreach ($package in $orderedPackages) {
        if ([string]::IsNullOrWhiteSpace($package.InstallLocation)) { continue }
        $manifestPath = Join-Path $package.InstallLocation 'AppxManifest.xml'
        if (-not [IO.File]::Exists($manifestPath)) { continue }
        [xml]$manifest = Get-Content -LiteralPath $manifestPath -Raw -ErrorAction Stop
        $fallbackCandidate = $null
        foreach ($application in @($manifest.Package.Applications.Application)) {
            if ($null -eq $application) { continue }
            $relativePath = [string]$application.Executable
            if ([string]::IsNullOrWhiteSpace($relativePath)) { continue }
            $candidatePath = Join-Path $package.InstallLocation $relativePath
            if (-not [IO.File]::Exists($candidatePath)) { continue }
            if ($PreferredExecutableNames -contains [IO.Path]::GetFileName($relativePath)) {
                return $candidatePath
            }
            $appListEntry = [string]$application.VisualElements.AppListEntry
            if ($null -eq $fallbackCandidate -and ([string]$application.Id -ieq 'App' -or $appListEntry -ine 'none')) {
                $fallbackCandidate = $candidatePath
            }
        }
        if ($null -ne $fallbackCandidate) { return $fallbackCandidate }
    }
    return $null
}

Export-ModuleMember -Function Invoke-PwPresetLauncher, Resolve-PwStoreAppExecutable
