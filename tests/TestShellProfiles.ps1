#Requires -Version 7.0

param(
    [string]$WorkDir = (Split-Path $PSScriptRoot -Parent)
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$fixtureRoot = Join-Path ([IO.Path]::GetFullPath($WorkDir)) ('tests/output/pw2401-tests/shell-profiles/' + [guid]::NewGuid().ToString('N'))
$proxyScript = Join-Path $projectRoot 'standalone/proxy-2401.ps1'
$mavenScript = Join-Path $projectRoot 'standalone/mvn-profile.ps1'
$proxyVariables = @('HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY', 'NO_PROXY')
$mavenVariables = @('JAVA_HOME', 'M2_HOME', 'MAVEN_HOME', 'PATH', 'PW2401_TEST_MAVEN_LOG')
$previousEnvironment = @{}
foreach ($name in ($proxyVariables + $mavenVariables)) {
    $previousEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}

function Assert-ShellProfileTest {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

# Replace the connectivity command with a local test double.
$curlInvocations = [Collections.Generic.List[string]]::new()
function curl.exe {
    $curlInvocations.Add(($args -join ' '))
    $global:LASTEXITCODE = 0
    '192.0.2.25'
}

try {
    foreach ($name in $proxyVariables) {
        [Environment]::SetEnvironmentVariable($name, [NullString]::Value, 'Process')
    }

    & $proxyScript *> $null
    Assert-ShellProfileTest ($env:HTTP_PROXY -ceq 'http://127.0.0.1:7897') 'Default proxy should be enabled in the current process.'
    Assert-ShellProfileTest ($env:HTTPS_PROXY -ceq $env:HTTP_PROXY -and $env:ALL_PROXY -ceq $env:HTTP_PROXY) 'Default proxy should set all three proxy variables.'
    Assert-ShellProfileTest (($env:NO_PROXY -split ',') -contains 'localhost') 'Loopback should be excluded from the proxy.'

    $previousProxy = foreach ($name in $proxyVariables) { [Environment]::GetEnvironmentVariable($name, 'Process') }
    & $proxyScript -Status -HostIp '192.0.2.99' *> $null
    $currentProxy = foreach ($name in $proxyVariables) { [Environment]::GetEnvironmentVariable($name, 'Process') }
    Assert-ShellProfileTest (($currentProxy -join '|') -ceq ($previousProxy -join '|')) '-Status should leave the proxy variables alone.'

    & $proxyScript -HostIp '192.0.2.99' *> $null
    Assert-ShellProfileTest ($env:HTTP_PROXY -ceq 'http://192.0.2.99:7897') '-HostIp alone should override the default rather than toggle the proxy off.'

    & $proxyScript *> $null
    foreach ($name in $proxyVariables) {
        Assert-ShellProfileTest ($null -eq [Environment]::GetEnvironmentVariable($name, 'Process')) "Toggling off should clear $name."
    }
    $env:HTTPS_PROXY = 'http://192.0.2.99:7897'
    & $proxyScript *> $null
    Assert-ShellProfileTest ($null -eq $env:HTTPS_PROXY) 'An HTTPS-only proxy should be recognized as active.'
    Assert-ShellProfileTest ($curlInvocations.Count -eq 0) 'The proxy script should only run its network check on request.'

    & $proxyScript -Type socks5h -Port 0 -Test *> $null
    Assert-ShellProfileTest ($env:HTTP_PROXY -ceq 'socks5h://127.0.0.1:1080') 'Explicit port zero should use the protocol default.'
    Assert-ShellProfileTest ($curlInvocations.Count -eq 1) '-Test should invoke the connectivity check exactly once.'
    Write-Output 'Proxy switch checks passed.'

    $profileRoot = Join-Path $fixtureRoot 'user'
    $profileDirectory = Join-Path $profileRoot '.pw2401/mvn.fixture'
    $javaHome = Join-Path $fixtureRoot 'fixture java'
    $mavenHome = Join-Path $fixtureRoot 'fixture maven'
    $javaBin = Join-Path $javaHome 'bin'
    $mavenBin = Join-Path $mavenHome 'bin'
    foreach ($directory in @($profileDirectory, $javaBin, $mavenBin)) {
        [void][IO.Directory]::CreateDirectory($directory)
    }
    [IO.File]::WriteAllText((Join-Path $javaBin 'java.exe'), 'Inert JDK fixture')
    $mavenCommand = Join-Path $mavenBin 'mvn.cmd'
    $mavenCallLog = Join-Path $fixtureRoot 'maven-call.txt'
    $env:PW2401_TEST_MAVEN_LOG = $mavenCallLog
    $batch = @'
@echo off
"%SystemRoot%\System32\chcp.com" 65001 >nul
> "%PW2401_TEST_MAVEN_LOG%" echo JAVA_HOME=[%JAVA_HOME%]
>> "%PW2401_TEST_MAVEN_LOG%" echo M2_HOME=[%M2_HOME%]
>> "%PW2401_TEST_MAVEN_LOG%" echo MAVEN_HOME=[%MAVEN_HOME%]
>> "%PW2401_TEST_MAVEN_LOG%" echo PATH=[%PATH%]
>> "%PW2401_TEST_MAVEN_LOG%" echo ARGS=[%*]
exit /b 23
'@
    [IO.File]::WriteAllText($mavenCommand, $batch)
    $profileFile = Join-Path $profileDirectory 'launch.json'
    $profileJson = @{ javaHome = $javaHome; mavenHome = $mavenHome } | ConvertTo-Json
    [IO.File]::WriteAllText($profileFile, $profileJson)

    $parentJavaHome = 'C:\parent java'
    $parentM2Home = 'C:\parent m2'
    $parentMavenHome = 'C:\parent maven'
    $parentPath = 'C:\parent bin'
    $env:JAVA_HOME = $parentJavaHome
    $env:M2_HOME = $parentM2Home
    $env:MAVEN_HOME = $parentMavenHome
    $env:PATH = $parentPath

    . $mavenScript
    $previewTokens = @('-Profile', 'fixture', '-Try', 'clean', '-Dlabel=two words')
    $preview = Invoke-MvnProfile -Tokens $previewTokens -UserProfilePath $profileRoot | Out-String
    Assert-ShellProfileTest ($preview.Contains($mavenCommand) -and $preview.Contains("'-Dlabel=two words'")) 'Maven preview should display the resolved command and quoted goal arguments.'
    $alternateJavaHome = Join-Path $fixtureRoot 'alternate java'
    $overridePreview = Invoke-MvnProfile -Tokens @('-Profile', 'fixture', '-JavaHome', $alternateJavaHome, '-Try') -UserProfilePath $profileRoot | Out-String
    Assert-ShellProfileTest ($overridePreview.Contains($alternateJavaHome) -and $overridePreview.Contains($mavenCommand)) 'A per-call override should retain the other half of the named combination.'
    Assert-ShellProfileTest (-not [IO.File]::Exists($mavenCallLog)) 'Maven preview should not call mvn.cmd.'
    Assert-ShellProfileTest ([IO.File]::ReadAllText($profileFile) -ceq $profileJson) 'Maven preview should leave the fixture profile alone.'

    $runTokens = @('-Profile', 'temporary', '-JavaHome', $javaHome, '-MavenHome', $mavenHome, 'clean', '-Dlabel=two words')
    Invoke-MvnProfile -Tokens $runTokens -UserProfilePath $profileRoot *> $null
    Assert-ShellProfileTest ($LASTEXITCODE -eq 23) 'Maven should propagate the native exit code.'
    $mavenLog = [IO.File]::ReadAllLines($mavenCallLog)
    Assert-ShellProfileTest ($mavenLog -ccontains "JAVA_HOME=[$javaHome]") 'Maven should receive the selected JAVA_HOME.'
    Assert-ShellProfileTest ($mavenLog -ccontains "M2_HOME=[$mavenHome]" -and $mavenLog -ccontains "MAVEN_HOME=[$mavenHome]") 'Maven should receive the selected Maven directory in both variables.'
    Assert-ShellProfileTest ($mavenLog -ccontains "PATH=[$javaBin;$mavenBin;$parentPath]") 'Maven should receive both selected bin directories before the inherited PATH.'
    Assert-ShellProfileTest ($mavenLog -ccontains 'ARGS=[clean "-Dlabel=two words"]') 'Maven should receive the original goals and option argument boundaries.'
    Assert-ShellProfileTest ($env:JAVA_HOME -ceq $parentJavaHome -and $env:M2_HOME -ceq $parentM2Home -and $env:MAVEN_HOME -ceq $parentMavenHome -and $env:PATH -ceq $parentPath) 'Maven should restore each of the original environment variables after failure.'

    $pwshPath = Join-Path $PSHOME 'pwsh.exe'
    $isolatedProfile = 'test-' + [guid]::NewGuid().ToString('N')
    & $pwshPath -NoProfile -File $mavenScript -Profile $isolatedProfile -JavaHome $javaHome -MavenHome $mavenHome *> $null
    Assert-ShellProfileTest ($LASTEXITCODE -eq 23) 'The PowerShell CLI entry point should exit with the native Maven result.'
    Assert-ShellProfileTest ([IO.File]::ReadAllLines($mavenCallLog) -ccontains 'ARGS=[-v]') 'Maven should report the version when no goals or options are supplied.'
    & $pwshPath -NoProfile -File $mavenScript -Profile $isolatedProfile -JavaHome $javaHome -MavenHome $mavenHome 'verify' '-Dmaven.repo.local=D:\Maven Cache' *> $null
    Assert-ShellProfileTest ([IO.File]::ReadAllLines($mavenCallLog) -ccontains 'ARGS=[verify "-Dmaven.repo.local=D:\Maven Cache"]') 'The PowerShell CLI entry point should preserve a Maven option that contains a drive path.'
    Write-Output 'Maven profile checks passed.'
}
finally {
    foreach ($entry in $previousEnvironment.GetEnumerator()) {
        $value = if ($null -eq $entry.Value) { [NullString]::Value } else { $entry.Value }
        [Environment]::SetEnvironmentVariable($entry.Key, $value, 'Process')
    }
}

Write-Output "Shell profile tests passed. Fixtures: $fixtureRoot"
