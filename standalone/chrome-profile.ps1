#Requires -Version 7.0

<#
.SYNOPSIS
    启动独立 Chrome 实例，保存启动参数、环境变量和程序路径。

.DESCRIPTION
    启动器选项
      -ClearArgs            清空已保存的 Chrome 参数，再应用本次参数。
      -SetEnv NAME=value    设置并保存子进程环境变量，可多次指定。
      -RemoveEnv NAME       删除指定的环境变量覆盖，恢复继承，可多次指定。
      -ClearEnv             清空环境变量覆盖。
      -ExecutablePath PATH  保存 Chrome 可执行文件的绝对路径。
      -ResetExecutable      清除自定义路径，恢复自动查找。
      -Try                  预览本次命令和环境变量覆盖，不保存、不建目录、不启动。
      -Help                 显示完整说明和示例。

    使用说明
      实例名允许字母、数字、下划线和连字符，开头不能是连字符。实例名和启动器选项不区分大小写。
      配置保存在用户主目录的 .pw2401/chrome.{Profile}/launch.json，浏览器数据在同级 user-data/。
      无参数时按名称预览所有已保存的实例。没有实例时显示提示，单个实例出错时继续预览其余实例。

      可传入 --名称=值、--名称、网址和文件路径。带空格的参数请整体引用，JSON 字符串按原文使用。
      同名开关和环境变量以本次值为准，保留其他参数，重复的网址和文件路径只保存一次。
      组合选项依次执行清空或重置、删除指定项、应用本次设置。正常启动会保存合并后的配置。

      -Try 可放在实例名后的任意位置。先读取保存的配置，再在内存中应用本次设置。新实例按空配置预览。
      正常启动和 -Try 都先列出自定义环境变量覆盖，再显示程序绝对路径和全部参数。继承值不展开。
      优先使用显式程序路径，否则依次查找 PATH、Windows App Paths 和常见安装位置。
      修改参数或环境变量后，请完全关闭该实例再启动，以便 Chrome 使用新设置。

.EXAMPLE
    .\chrome-profile.ps1 proxy --proxy-server=http://127.0.0.1:8080

    配置并启动名为 proxy 的 Chrome 实例，使用本机 8080 端口上的 HTTP 代理。

.EXAMPLE
    .\chrome-profile.ps1 proxy

    再次启动 proxy 实例，直接复用上次保存的代理配置。

.EXAMPLE
    .\chrome-profile.ps1 proxy -Try --proxy-server=http://127.0.0.1:7890

    先查看把代理端口改成 7890 后的完整启动命令。

.EXAMPLE
    .\chrome-profile.ps1 proxy -ClearArgs

    清空 proxy 实例保存的全部启动参数，其中包括代理。保留登录状态和书签。

.EXAMPLE
    .\chrome-profile.ps1 work

    打开独立的工作浏览器，把工作账号的登录状态和书签保存在 work 实例里。

.EXAMPLE
    .\chrome-profile.ps1 work -Try -ClearArgs --incognito

    预览清空 work 实例保存的 Chrome 参数并改用无痕模式的启动命令。

.EXAMPLE
    .\chrome-profile.ps1 test --incognito

    用 test 实例打开无痕窗口，检查网站在访客状态下的表现。

.EXAMPLE
    .\chrome-profile.ps1 debug --remote-debugging-port=9222

    通过本机 9222 端口调试独立的 debug 实例。若要查看调试设置，可在 Chrome 地址栏打开 chrome://inspect/#remote-debugging。

.EXAMPLE
    .\chrome-profile.ps1 custom -ExecutablePath 'D:\Apps\Chrome\chrome.exe'

    用 D 盘上的 Chrome 启动 custom 实例。请将路径换成自己的安装位置。

.EXAMPLE
    .\chrome-profile.ps1

    查看保存了哪些实例，以及每个实例会使用的完整启动命令。

.NOTES
    Requires: Windows, PowerShell 7, Chrome
    可将本脚本单独复制到其他目录使用。
    使用 .NET ArgumentList 保留参数边界；调试输出使用 PowerShell 引用规则，自定义环境变量设置列在启动命令之前。
#>
param()

function Assert-ChromeEnvironmentName {
    param([string]$Name)
    if ([string]::IsNullOrEmpty($Name) -or $Name.Contains('=') -or $Name.Contains([char]0)) {
        throw '环境变量名称不能为空，也不能包含 = 或 NUL。'
    }
}

function Get-ChromeArgumentKey {
    param([AllowEmptyString()][string]$Argument)
    if ($Argument.Contains([char]0)) { throw 'Chrome 参数不能包含 NUL。' }
    # Chromium 在识别开关前会去掉 argv 两端空白；分类须一致，保存仍保留原字符串。
    $classifiedArgument = $Argument.Trim()
    # Chromium 在 Windows 上也接受单连字符和斜杠形式，均不能绕过目录隔离。
    if ($classifiedArgument -match '^(?:--?|/)user-data-dir(?:=|$)') {
        throw '不能覆盖 --user-data-dir；请使用不同实例名选择浏览器数据目录。'
    }
    if ($classifiedArgument.StartsWith('--', [StringComparison]::Ordinal)) {
        $name = ($classifiedArgument.Substring(2) -split '=', 2)[0]
        if ([string]::IsNullOrEmpty($name) -or $name -match '\s') {
            throw 'Chrome 开关应使用 --名称=值 或 --名称，不能使用单独的 --。'
        }
        return $name
    }
    if ($classifiedArgument.StartsWith('-', [StringComparison]::Ordinal)) {
        throw "未知启动器选项或无效 Chrome 开关：$Argument；Chrome 开关请使用 --名称=值 或 --名称。"
    }
    return $null
}

function Read-ChromeLauncherOptions {
    param([string[]]$Tokens = @())
    $options = [pscustomobject]@{
        Help = $false
        Instance = $null
        ClearArgs = $false
        ClearEnv = $false
        ResetExecutable = $false
        Try = $false
        ExecutablePath = $null
        Arguments = [Collections.Generic.List[string]]::new()
        SetEnvironment = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
        RemoveEnvironment = [Collections.Generic.List[string]]::new()
    }
    if ($Tokens.Count -eq 0 -or $Tokens[0] -ieq '-Help') {
        $options.Help = $true
        return $options
    }
    $instance = $Tokens[0]
    if ($instance -notmatch '^[a-zA-Z0-9_][a-zA-Z0-9_-]*$' -or
        $instance -match '^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])$') {
        throw '实例名只能使用字母、数字、下划线和连字符，不能以连字符开头或使用 Windows 保留名称。'
    }
    $options.Instance = $instance.ToLowerInvariant()
    for ($index = 1; $index -lt $Tokens.Count; $index++) {
        $token = $Tokens[$index]
        switch ($token) {
            '-Help' { $options.Help = $true }
            '-ClearArgs' { $options.ClearArgs = $true }
            '-ClearEnv' { $options.ClearEnv = $true }
            '-ResetExecutable' { $options.ResetExecutable = $true }
            '-Try' { $options.Try = $true }
            { $_ -in @('-SetEnv', '-RemoveEnv', '-ExecutablePath') } {
                if ($index + 1 -ge $Tokens.Count) { throw "$token 缺少值。" }
                $index++
                $value = $Tokens[$index]
                if ($value -in @('-Help', '-ClearArgs', '-ClearEnv', '-ResetExecutable', '-Try', '-SetEnv', '-RemoveEnv', '-ExecutablePath')) {
                    throw "$token 缺少值，不能将启动器选项 $value 用作它的值。"
                }
                switch ($token) {
                    '-SetEnv' {
                        $separator = $value.IndexOf('=')
                        if ($separator -lt 1) { throw '-SetEnv 的格式应为 NAME=value。' }
                        $name = $value.Substring(0, $separator)
                        $environmentValue = $value.Substring($separator + 1)
                        Assert-ChromeEnvironmentName -Name $name
                        if ($environmentValue.Contains([char]0)) { throw '环境变量值不能包含 NUL。' }
                        $options.SetEnvironment[$name] = $environmentValue
                    }
                    '-RemoveEnv' {
                        Assert-ChromeEnvironmentName -Name $value
                        $options.RemoveEnvironment.Add($value)
                    }
                    '-ExecutablePath' {
                        if ([string]::IsNullOrWhiteSpace($value)) { throw '-ExecutablePath 不能为空。' }
                        $options.ExecutablePath = $value
                    }
                }
            }
            default {
                [void](Get-ChromeArgumentKey -Argument $token)
                $options.Arguments.Add($token)
            }
        }
    }
    return $options
}

function Merge-ChromeArguments {
    param([string[]]$ExistingArguments = @(), [string[]]$AdditionalArguments = @())
    $merged = [Collections.Generic.List[string]]::new()
    $switchPositions = [Collections.Generic.Dictionary[string, int]]::new([StringComparer]::OrdinalIgnoreCase)
    $targets = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    foreach ($argument in @($ExistingArguments) + @($AdditionalArguments)) {
        $key = Get-ChromeArgumentKey -Argument $argument
        if ($null -ne $key) {
            if ($switchPositions.ContainsKey($key)) { $merged[$switchPositions[$key]] = $argument }
            else {
                $switchPositions[$key] = $merged.Count
                $merged.Add($argument)
            }
        }
        elseif ($targets.Add($argument)) { $merged.Add($argument) }
    }
    return $merged.ToArray()
}

function Read-ChromeLaunchConfig {
    param([string]$Path)
    $config = [ordered]@{
        executablePath = $null
        arguments = [string[]]@()
        environment = [Collections.Generic.Dictionary[string, string]]::new([StringComparer]::OrdinalIgnoreCase)
    }
    if (-not (Test-Path -LiteralPath $Path)) { return $config }
    try {
        $parsed = ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($Path)) -AsHashtable -NoEnumerate -ErrorAction Stop
        if ($parsed -isnot [Collections.IDictionary]) { throw '顶层必须是 JSON 对象。' }
        foreach ($entry in $parsed.GetEnumerator()) {
            if ($entry.Key -cnotin @('executablePath', 'arguments', 'environment')) { throw "未知配置项：$($entry.Key)" }
        }
        if ($parsed.Contains('executablePath') -and $null -ne $parsed.executablePath) {
            if ($parsed.executablePath -isnot [string] -or [string]::IsNullOrWhiteSpace($parsed.executablePath) -or
                -not [IO.Path]::IsPathFullyQualified($parsed.executablePath)) {
                throw 'executablePath 必须是绝对路径字符串或 null。'
            }
            $config.executablePath = $parsed.executablePath
        }
        if ($parsed.Contains('arguments')) {
            if ($parsed.arguments -isnot [array]) { throw 'arguments 必须是字符串数组。' }
            foreach ($argument in $parsed.arguments) {
                if ($argument -isnot [string]) { throw 'arguments 的每一项必须是非 null 字符串。' }
                [void](Get-ChromeArgumentKey -Argument $argument)
            }
            $config.arguments = [string[]]$parsed.arguments
        }
        if ($parsed.Contains('environment')) {
            if ($parsed.environment -isnot [Collections.IDictionary]) { throw 'environment 必须是 JSON 对象。' }
            foreach ($entry in $parsed.environment.GetEnumerator()) {
                Assert-ChromeEnvironmentName -Name $entry.Key
                $value = $entry.Value
                if ($value -isnot [string] -or $value.Contains([char]0)) { throw 'environment 的值必须是无 NUL 的字符串。' }
                $config.environment[$entry.Key] = $value
            }
        }
    }
    catch { throw "无法读取 Chrome 配置 '$Path'：$($_.Exception.Message)" }
    return $config
}

function Get-ChromeExecutableCandidates {
    Get-Command chrome.exe -CommandType Application -ErrorAction SilentlyContinue | ForEach-Object { $_.Source }
    foreach ($registryPath in @(
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe',
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\App Paths\chrome.exe'
    )) {
        try {
            $registryKey = Get-Item -LiteralPath $registryPath -ErrorAction Stop
            try { $candidate = $registryKey.GetValue('') }
            finally { $registryKey.Dispose() }
            if ($candidate -is [string] -and -not [string]::IsNullOrWhiteSpace($candidate)) {
                $candidate.Trim('"')
            }
        }
        catch { continue }
    }
    foreach ($basePath in @([Environment]::GetFolderPath('LocalApplicationData'), $env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if (-not [string]::IsNullOrWhiteSpace($basePath)) { Join-Path $basePath 'Google/Chrome/Application/chrome.exe' }
    }
}

function Resolve-ChromeExecutable {
    param([string]$ExecutablePath)
    if (-not [string]::IsNullOrEmpty($ExecutablePath)) {
        $resolvedPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ExecutablePath)
        if ([IO.Path]::GetExtension($resolvedPath) -ine '.exe' -or -not (Test-Path -LiteralPath $resolvedPath -PathType Leaf)) {
            throw "Chrome 可执行文件不存在或不是 .exe：$resolvedPath"
        }
        return $resolvedPath
    }
    $checkedPaths = [Collections.Generic.List[string]]::new()
    foreach ($candidate in Get-ChromeExecutableCandidates) {
        if ([string]::IsNullOrWhiteSpace($candidate)) { continue }
        $checkedPaths.Add($candidate)
        if ([IO.Path]::IsPathFullyQualified($candidate) -and [IO.Path]::GetExtension($candidate) -ieq '.exe' -and
            (Test-Path -LiteralPath $candidate -PathType Leaf)) { return [IO.Path]::GetFullPath($candidate) }
    }
    throw "未找到 Chrome。请使用 -ExecutablePath 指定程序。已检查：$($checkedPaths -join '; ')"
}

function ConvertTo-ChromeCommandLiteral {
    param([AllowEmptyString()][string]$Value)
    $escaped = $Value.Replace("'", "''")
    # PowerShell 也把这些排版单引号识别为引号，必须同样转义。
    foreach ($codePoint in @(0x2018, 0x2019, 0x201A, 0x201B)) {
        $quote = ([char]$codePoint).ToString()
        $escaped = $escaped.Replace($quote, $quote + $quote)
    }
    return "'" + $escaped + "'"
}

function Get-ChromeLaunchPlan {
    param(
        [string[]]$Tokens = @(),
        [string]$UserProfilePath = [Environment]::GetFolderPath('UserProfile')
    )
    if (-not $IsWindows) { throw '此 Chrome 启动器仅支持 Windows。' }
    $options = Read-ChromeLauncherOptions -Tokens $Tokens
    if ($options.Help) { throw '请使用 Invoke-ChromeLauncher 显示帮助。' }
    if ([string]::IsNullOrWhiteSpace($UserProfilePath)) { throw '无法确定 Windows 用户主目录。' }
    $instancePath = Join-Path ([IO.Path]::GetFullPath($UserProfilePath)) ".pw2401/chrome.$($options.Instance)"
    $configPath = Join-Path $instancePath 'launch.json'
    $userDataPath = Join-Path $instancePath 'user-data'
    $config = Read-ChromeLaunchConfig -Path $configPath
    if ($options.ClearArgs) { $config.arguments = [string[]]@() }
    if ($options.ClearEnv) { $config.environment.Clear() }
    if ($options.ResetExecutable) { $config.executablePath = $null }
    foreach ($name in $options.RemoveEnvironment) { [void]$config.environment.Remove($name) }
    foreach ($entry in $options.SetEnvironment.GetEnumerator()) { $config.environment[$entry.Key] = $entry.Value }
    $config.arguments = [string[]]@(Merge-ChromeArguments -ExistingArguments $config.arguments -AdditionalArguments $options.Arguments.ToArray())
    if ($null -ne $options.ExecutablePath) {
        $config.executablePath = Resolve-ChromeExecutable -ExecutablePath $options.ExecutablePath
    }
    $executable = Resolve-ChromeExecutable -ExecutablePath $config.executablePath
    $startInfo = [Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $executable
    $startInfo.UseShellExecute = $false
    $startInfo.WorkingDirectory = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath('.')
    $startInfo.ArgumentList.Add("--user-data-dir=$userDataPath")
    foreach ($argument in $config.arguments) { $startInfo.ArgumentList.Add($argument) }
    foreach ($entry in $config.environment.GetEnumerator()) { $startInfo.Environment[$entry.Key] = $entry.Value }
    $commandParts = @((ConvertTo-ChromeCommandLiteral -Value $executable))
    $commandParts += @(foreach ($argument in $startInfo.ArgumentList) { ConvertTo-ChromeCommandLiteral -Value $argument })
    return [pscustomobject]@{
        Instance = $options.Instance
        InstancePath = $instancePath
        ConfigPath = $configPath
        UserDataPath = $userDataPath
        Config = $config
        StartInfo = $startInfo
        Try = $options.Try
        CommandLine = '& ' + ($commandParts -join ' ')
    }
}

function Save-ChromeLaunchConfig {
    param([string]$Path, [Collections.IDictionary]$Config)
    $directory = [IO.Path]::GetDirectoryName($Path)
    [void][IO.Directory]::CreateDirectory($directory)
    $temporaryPath = Join-Path $directory ('.launch-' + [guid]::NewGuid().ToString('N') + '.tmp')
    try {
        $json = ConvertTo-Json -InputObject $Config -Depth 5
        [IO.File]::WriteAllText($temporaryPath, $json.Replace("`r`n", "`n") + "`n", [Text.UTF8Encoding]::new($false))
        [IO.File]::Move($temporaryPath, $Path, $true)
    }
    catch { throw "无法保存 Chrome 配置 '$Path'：$($_.Exception.Message)" }
    finally {
        if ([IO.File]::Exists($temporaryPath)) { [IO.File]::Delete($temporaryPath) }
    }
}

function Start-ChromeProcess {
    param([Diagnostics.ProcessStartInfo]$StartInfo)
    $process = [Diagnostics.Process]::Start($StartInfo)
    if ($null -eq $process) { throw '系统未返回 Chrome 进程。' }
    $process.Dispose()
}

function ConvertTo-ChromeEnvironmentCommand {
    param([string]$Name, [AllowEmptyString()][string]$Value)
    $valueLiteral = ConvertTo-ChromeCommandLiteral -Value $Value
    if ($Name -cmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
        return '$env:' + $Name + ' = ' + $valueLiteral
    }
    # 非标识符名称也允许用于进程环境，使用方法调用避免插入变量名导致语法歧义。
    $nameLiteral = ConvertTo-ChromeCommandLiteral -Value $Name
    return "[Environment]::SetEnvironmentVariable($nameLiteral, $valueLiteral, 'Process')"
}

function Show-ChromeLaunchPlan {
    param($Plan)
    if ($Plan.Try) {
        Write-Output '调试预览：已应用本次参数，不保存配置、不启动浏览器。'
        Write-Output "实例：$($Plan.Instance)"
        Write-Output "配置文件：$($Plan.ConfigPath)"
        Write-Output "用户数据目录：$($Plan.UserDataPath)"
        Write-Output "程序：$($Plan.StartInfo.FileName)"
    }
    Write-Output '自定义环境变量覆盖（Chrome 子进程）：'
    $overrides = @($Plan.Config.environment.GetEnumerator() | Sort-Object Key)
    if ($overrides.Count -eq 0) { Write-Output '（无自定义覆盖，继承当前进程环境。）' }
    foreach ($entry in $overrides) {
        Write-Output (ConvertTo-ChromeEnvironmentCommand -Name $entry.Key -Value $entry.Value)
    }
    Write-Output '启动命令：'
    Write-Output $Plan.CommandLine
}

function Show-ChromeUsage {
    Write-Output '用法：chrome-profile.ps1 <实例名> [启动器选项] [Chrome 参数或网址]'
    Write-Output '  chrome-profile.ps1 work                 启动或创建实例'
    Write-Output '  chrome-profile.ps1 work -Try [其他参数]  预览环境变量和完整命令'
    Write-Output '  chrome-profile.ps1 -Help                完整说明和示例'
    Write-Output ''
}

function Show-ChromeHelp {
    $helpInfo = Get-Help -Name $PSCommandPath -Full
    Write-Output $helpInfo.Synopsis
    Write-Output ''
    Write-Output '用法'
    Write-Output '  chrome-profile.ps1 <实例名> [启动器选项] [Chrome 参数或网址]'
    Write-Output '  chrome-profile.ps1'
    Write-Output '  chrome-profile.ps1 -Help'
    Write-Output ''
    Write-Output ($helpInfo.Description.Text -split '\r?\n')
    Write-Output ''
    Write-Output '示例'
    foreach ($example in $helpInfo.Examples.Example) {
        Write-Output "  $($example.Code)"
        foreach ($remark in $example.Remarks) {
            if ($remark.Text) { Write-Output "    $($remark.Text)" }
        }
        Write-Output ''
    }
    Write-Output '备注'
    foreach ($line in ($helpInfo.AlertSet.Alert.Text -split '\r?\n')) {
        Write-Output "  $line"
    }
}

function Show-ChromeProfiles {
    param([string]$UserProfilePath = [Environment]::GetFolderPath('UserProfile'))
    if (-not $IsWindows) { throw '此 Chrome 启动器仅支持 Windows。' }
    if ([string]::IsNullOrWhiteSpace($UserProfilePath)) { throw '无法确定 Windows 用户主目录。' }
    $profilesPath = Join-Path ([IO.Path]::GetFullPath($UserProfilePath)) '.pw2401'
    $profilePrefix = 'chrome.'
    Write-Output "Profile 目录：$(Join-Path $profilesPath 'chrome.{Profile}')"
    $profiles = @()
    if (Test-Path -LiteralPath $profilesPath -ErrorAction Stop) {
        $profiles = @(Get-ChildItem -LiteralPath $profilesPath -Directory -Force -ErrorAction Stop |
            Where-Object { $_.Name.StartsWith($profilePrefix, [StringComparison]::OrdinalIgnoreCase) } |
            Sort-Object Name)
    }
    if ($profiles.Count -eq 0) {
        Write-Output '暂无已保存的 profile。'
        return
    }
    Write-Output "已保存的 profile（$($profiles.Count)）："
    foreach ($profile in $profiles) {
        $instance = $profile.Name.Substring($profilePrefix.Length)
        Write-Output ''
        Write-Output "Profile：$instance"
        try {
            $plan = Get-ChromeLaunchPlan -Tokens @($instance, '-Try') -UserProfilePath $UserProfilePath
            Show-ChromeLaunchPlan -Plan $plan
        }
        catch {
            Write-Output "预览失败：$($_.Exception.Message)"
        }
    }
}

function Invoke-ChromeLauncher {
    param(
        [string[]]$Tokens = @(),
        [string]$UserProfilePath = [Environment]::GetFolderPath('UserProfile')
    )
    $options = Read-ChromeLauncherOptions -Tokens $Tokens
    if ($options.Help) {
        if ($Tokens.Count -eq 0) {
            Show-ChromeUsage
            Show-ChromeProfiles -UserProfilePath $UserProfilePath
        }
        else {
            Show-ChromeHelp
        }
        return
    }
    $plan = Get-ChromeLaunchPlan -Tokens $Tokens -UserProfilePath $UserProfilePath
    if ($plan.Try) {
        Show-ChromeLaunchPlan -Plan $plan
        return
    }
    Save-ChromeLaunchConfig -Path $plan.ConfigPath -Config $plan.Config
    try {
        [void][IO.Directory]::CreateDirectory($plan.UserDataPath)
        Start-ChromeProcess -StartInfo $plan.StartInfo
    }
    catch { throw "启动 Chrome 失败，配置已保存至 '$($plan.ConfigPath)'：$($_.Exception.Message)" }
    Write-Output "已发送 Chrome 启动请求：$($plan.Instance)"
    Write-Output "配置：$($plan.ConfigPath)"
    Show-ChromeLaunchPlan -Plan $plan
    Write-Output '若该实例已运行，新参数和环境变量需要完全关闭该实例后再启动才能可靠生效。'
}

# 点源只加载函数，便于在隔离目录中替换进程启动函数执行回归测试。
if ($MyInvocation.InvocationName -ne '.') {
    try { Invoke-ChromeLauncher -Tokens $args }
    catch {
        Write-Error -Message $_.Exception.Message -ErrorAction Continue
        exit 1
    }
}
