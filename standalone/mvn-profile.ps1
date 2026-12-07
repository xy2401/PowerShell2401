#Requires -Version 7.0

<#
.SYNOPSIS
    选用一组 JDK 和 Maven 安装来执行 Maven 命令。

.DESCRIPTION
    默认组合 jdk7 使用 D:\app\jdk-7u80-windows-x64 和 D:\app\apache-maven-3.5.4。
    具名组合从 Windows 用户主目录的 .pw2401/mvn.<名称>/launch.json 读取 javaHome 和 mavenHome。
    用 -Profile 选择组合，-JavaHome 和 -MavenHome 可覆盖本次使用的安装目录。
    -Try 预览选定组合和完整命令。没有 Maven 参数时显示 Maven 版本。
    运行完成后恢复当前终端的 JAVA_HOME、M2_HOME、MAVEN_HOME 和 PATH。

    例如，.pw2401/mvn.jdk17/launch.json 可以写成以下内容。请将目录改为实际安装位置。

    ```json
    {
      "javaHome": "D:\\app\\jdk-17",
      "mavenHome": "D:\\app\\apache-maven-3.9.9"
    }
    ```

.EXAMPLE
    .\mvn-profile.ps1 clean install -DskipTests

    用默认的 jdk7 组合执行构建。

.EXAMPLE
    .\mvn-profile.ps1 -Profile jdk17 -Try package

    预览用户配置中的 jdk17 组合。

.EXAMPLE
    .\mvn-profile.ps1 -JavaHome 'D:\JDK 17' -MavenHome 'D:\Maven 3.9' -v

    用显式指定的 JDK 和 Maven 目录查看版本。

.EXAMPLE
    Set-Location 'D:\Projects\my-app'
    & 'D:\Projects\PowerShell2401\standalone\mvn-profile.ps1' -Profile jdk17 clean verify

    从项目所在目录使用指定版本组合构建。请将路径改为实际位置。

.NOTES
    Requires: Windows, PowerShell 7, JDK, Maven
#>
param()

Import-Module (Join-Path $PSScriptRoot '../lib/LaunchArguments.psm1') -ErrorAction Stop

function Invoke-MvnProfile {
    param(
        [string[]]$Tokens,
        [string]$UserProfilePath = [Environment]::GetFolderPath('UserProfile'),
        [ref]$ExitCode
    )

    $options = @{
        '-Profile' = 'jdk7'
        '-JavaHome' = $null
        '-MavenHome' = $null
        '-Try' = $false
    }
    $mavenArgs = [Collections.Generic.List[string]]::new()
    $passThrough = $false
    for ($index = 0; $index -lt $Tokens.Count; $index++) {
        $token = $Tokens[$index]
        if ($passThrough) {
            $mavenArgs.Add($token)
            continue
        }
        switch ($token) {
            '--' { $passThrough = $true }
            '-Help' {
                Write-Output '用法  mvn-profile.ps1 [-Profile NAME] [-JavaHome PATH] [-MavenHome PATH] [-Try] [Maven 参数]'
                Write-Output '  -Profile NAME    使用具名组合，默认 jdk7。'
                Write-Output '  -JavaHome PATH   指定本次 JDK 安装目录。'
                Write-Output '  -MavenHome PATH  指定本次 Maven 安装目录。'
                Write-Output '  -Try             预览版本组合和完整命令。'
                Write-Output '  -Help            显示此帮助。'
                Write-Output ''
                Write-Output '在 .pw2401/mvn.<名称>/launch.json 中用 javaHome 和 mavenHome 保存安装目录。'
                Write-Output '其余参数交给 Maven。引号中的 ''--'' 后可传递与启动选项同名的 Maven 参数。'
                Write-Output ''
                Write-Output '示例'
                Write-Output '  .\mvn-profile.ps1 clean install -DskipTests'
                Write-Output '  .\mvn-profile.ps1 -Profile jdk17 -Try package'
                return
            }
            '-Try' { $options[$token] = $true }
            { $_ -in '-Profile', '-JavaHome', '-MavenHome' } {
                $index++
                if ($index -ge $Tokens.Count -or [string]::IsNullOrWhiteSpace($Tokens[$index]) -or
                    $Tokens[$index] -in '-Profile', '-JavaHome', '-MavenHome', '-Try', '-Help', '--') {
                    throw "$token 需要一个值。"
                }
                $options[$token] = $Tokens[$index]
            }
            default { $mavenArgs.Add($token) }
        }
    }

    if (-not $IsWindows) { throw '此脚本需要 Windows 上的 mvn.cmd。' }
    $profileName = $options['-Profile']
    if ($profileName -cnotmatch '^[A-Za-z0-9_][A-Za-z0-9_-]*\z') {
        throw '-Profile 名称必须以字母、数字或下划线开头，且只能包含字母、数字、下划线或连字符。'
    }
    $profileName = $profileName.ToLowerInvariant()
    $javaHome = $null
    $mavenHome = $null
    if ($profileName -eq 'jdk7') {
        $javaHome = 'D:\app\jdk-7u80-windows-x64'
        $mavenHome = 'D:\app\apache-maven-3.5.4'
    }
    $configPath = Join-Path $UserProfilePath ".pw2401/mvn.$profileName/launch.json"
    if (Test-Path -LiteralPath $configPath -PathType Leaf) {
        try {
            $configuration = Get-Content -LiteralPath $configPath -Raw -ErrorAction Stop |
                ConvertFrom-Json -AsHashtable -NoEnumerate -ErrorAction Stop
            if ($configuration -isnot [Collections.IDictionary] -or $configuration['javaHome'] -isnot [string] -or
                $configuration['mavenHome'] -isnot [string] -or [string]::IsNullOrWhiteSpace($configuration['javaHome']) -or
                [string]::IsNullOrWhiteSpace($configuration['mavenHome'])) {
                throw '配置需要两个非空字符串 javaHome 和 mavenHome。'
            }
            $javaHome = $configuration['javaHome']
            $mavenHome = $configuration['mavenHome']
        }
        catch {
            throw "无法读取 Maven 组合 '$configPath'。$($_.Exception.Message)"
        }
    }
    if ($options['-JavaHome']) { $javaHome = $options['-JavaHome'] }
    if ($options['-MavenHome']) { $mavenHome = $options['-MavenHome'] }
    if (-not $javaHome -or -not $mavenHome) {
        throw "Maven 组合 '$profileName' 缺少安装目录。请配置 '$configPath'，或同时指定 -JavaHome 和 -MavenHome。"
    }

    $workingDirectory = (Get-Location -PSProvider FileSystem).ProviderPath
    $javaHome = [IO.Path]::GetFullPath($javaHome, $workingDirectory)
    $mavenHome = [IO.Path]::GetFullPath($mavenHome, $workingDirectory)
    $javaCommand = Join-Path $javaHome 'bin/java.exe'
    $mavenCommand = Join-Path $mavenHome 'bin/mvn.cmd'
    $pathPrefix = (Join-Path $javaHome 'bin'), (Join-Path $mavenHome 'bin') -join ';'
    if ($mavenArgs.Count -eq 0) { $mavenArgs.Add('-v') }

    if ($options['-Try']) {
        Write-Output "组合：$profileName"
        Write-Output ('$env:JAVA_HOME = ' + (ConvertTo-PwCommandLiteral $javaHome))
        Write-Output ('$env:M2_HOME = ' + (ConvertTo-PwCommandLiteral $mavenHome))
        Write-Output ('$env:MAVEN_HOME = ' + (ConvertTo-PwCommandLiteral $mavenHome))
        if ($env:PATH) {
            Write-Output ('$env:PATH = ' + (ConvertTo-PwCommandLiteral "$pathPrefix;") + ' + $env:PATH')
        }
        else {
            Write-Output ('$env:PATH = ' + (ConvertTo-PwCommandLiteral $pathPrefix))
        }
        Write-Output '启动命令：'
        $parts = @($mavenCommand) + $mavenArgs.ToArray() | ForEach-Object { ConvertTo-PwCommandLiteral $_ }
        Write-Output ('& ' + ($parts -join ' '))
        return
    }

    foreach ($command in $javaCommand, $mavenCommand) {
        if (-not (Test-Path -LiteralPath $command -PathType Leaf)) {
            throw "未找到可执行文件 '$command'。"
        }
    }
    $environment = [ordered]@{
        JAVA_HOME = $javaHome
        M2_HOME = $mavenHome
        MAVEN_HOME = $mavenHome
        PATH = if ($env:PATH) { "$pathPrefix;$env:PATH" } else { $pathPrefix }
    }
    $originalEnvironment = @{}
    foreach ($name in $environment.Keys) {
        $originalEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    }
    try {
        foreach ($name in $environment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $environment[$name], 'Process')
        }
        $PSNativeCommandUseErrorActionPreference = $false
        & $mavenCommand @mavenArgs
        if ($null -ne $ExitCode) { $ExitCode.Value = $LASTEXITCODE }
    }
    finally {
        foreach ($name in $originalEnvironment.Keys) {
            if ($null -eq $originalEnvironment[$name]) {
                [Environment]::SetEnvironmentVariable($name, [NullString]::Value, 'Process')
            }
            else {
                [Environment]::SetEnvironmentVariable($name, $originalEnvironment[$name], 'Process')
            }
        }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $mavenExitCode = 0
    try {
        $tokens = @(Get-PwScriptTokens -Tokens $args -Invocation $MyInvocation)
        Invoke-MvnProfile -Tokens $tokens -ExitCode ([ref]$mavenExitCode)
        exit $mavenExitCode
    }
    catch {
        Write-Error -Message $_.Exception.Message -ErrorAction Continue
        exit 1
    }
}
