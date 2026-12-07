#Requires -Version 7.0
# Preset launcher regressions use an inert executable path and a mocked process start.
param(
    [string]$WorkDir = (Split-Path $PSScriptRoot -Parent)
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$pwshPath = Join-Path $PSHOME 'pwsh.exe'
$runRoot = Join-Path ([IO.Path]::GetFullPath($WorkDir)) ('tests/output/pw2401-tests/preset-launcher/' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($runRoot)
$fixtureExecutable = Join-Path $runRoot 'launcher fixture.exe'
[IO.File]::WriteAllText($fixtureExecutable, 'Inert launcher test fixture')

function Assert-PresetTest {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) { throw $Message }
}

function Invoke-PresetTestWrapper {
    param([string]$Name, [string[]]$Arguments)
    $scriptPath = Join-Path $projectRoot "standalone/$Name.ps1"
    $output = & $pwshPath -NoProfile -File $scriptPath @Arguments 2>&1 | Out-String
    Assert-PresetTest ($LASTEXITCODE -eq 0) "$Name failed with the supplied options. $output"
    return $output
}

function Assert-PresetPreview {
    param([string]$Output, [hashtable]$Environment, [string[]]$Arguments)
    $command = $Output -split '\r?\n' | Where-Object { $_.TrimStart().StartsWith('& ') } | Select-Object -First 1
    Assert-PresetTest ($null -ne $command) "Launch command missing. $Output"
    $tokens = $null
    $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput($command, [ref]$tokens, [ref]$errors)
    Assert-PresetTest ($errors.Count -eq 0 -and $ast.EndBlock.Statements.Count -eq 1) "Launch command is not valid PowerShell. $command"
    $elements = $ast.EndBlock.Statements[0].PipelineElements[0].CommandElements
    $expected = @($fixtureExecutable) + $Arguments
    Assert-PresetTest ($elements.Count -eq $expected.Count) "Unexpected number of launch arguments. $command"
    for ($index = 0; $index -lt $expected.Count; $index++) {
        $element = $elements[$index]
        Assert-PresetTest ($element -is [Management.Automation.Language.StringConstantExpressionAst] -and $element.Value -ceq $expected[$index]) "Unexpected argument at index $index. $command"
    }

    $environmentStart = $Output.IndexOf('自定义环境变量覆盖')
    $commandStart = $Output.IndexOf('启动命令：')
    Assert-PresetTest ($environmentStart -ge 0 -and $commandStart -gt $environmentStart) 'Environment overrides should precede the full launch command.'
    $shownEnvironment = $Output.Substring($environmentStart, $commandStart - $environmentStart)
    foreach ($name in $Environment.Keys) {
        $line = '$env:' + $name + " = '" + $Environment[$name].Replace("'", "''") + "'"
        Assert-PresetTest ($shownEnvironment.Contains($line)) "Environment override '$name' was not displayed as expected. $Output"
    }
}

$environmentNames = @('HTTP_PROXY', 'HTTPS_PROXY', 'ALL_PROXY', 'PW2401_PRESET_TEST_INHERITED')
$parentEnvironment = @{}
foreach ($name in $environmentNames) {
    $parentEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}

Push-Location -LiteralPath $runRoot
try {
    [Environment]::SetEnvironmentVariable('PW2401_PRESET_TEST_INHERITED', 'only-inherited', 'Process')
    $preview = @('-Try', '-ExecutablePath', $fixtureExecutable)
    $socksEnvironment = @{
        HTTP_PROXY = 'socks5h://127.0.0.1:7897'
        HTTPS_PROXY = 'socks5h://127.0.0.1:7897'
        ALL_PROXY = 'socks5h://127.0.0.1:7897'
    }
    $socksArguments = @('--proxy-server=socks5://127.0.0.1:7897', '--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE 127.0.0.1')
    foreach ($name in @('antigravity-2401', 'antigravity-ide-2401')) {
        $output = Invoke-PresetTestWrapper $name $preview
        Assert-PresetPreview -Output $output -Environment $socksEnvironment -Arguments $socksArguments
        Assert-PresetTest (-not $output.Contains('PW2401_PRESET_TEST_INHERITED')) "$name showed an inherited environment variable."
    }

    $output = Invoke-PresetTestWrapper 'codex-2401' $preview
    Assert-PresetPreview -Output $output -Environment @{
        HTTP_PROXY = 'http://127.0.0.1:7897'
        HTTPS_PROXY = 'http://127.0.0.1:7897'
        ALL_PROXY = 'socks5://127.0.0.1:7897'
    } -Arguments @('--proxy-server=http://127.0.0.1:7897')

    foreach ($name in @('antigravity-2401', 'antigravity-ide-2401', 'codex-2401')) {
        $help = Invoke-PresetTestWrapper $name @('-Help')
        foreach ($option in @('-ProxyHost', '-ProxyPort', '-ExecutablePath', '-SetEnv', '-Try')) {
            Assert-PresetTest ($help.Contains($option)) "$name help did not include $option."
        }
    }

    $appFlag = '--proxy-server=http://override.example.test:9090'
    $argument = "argument with white space and 'quotes'"
    $logFlag = '--log-file=D:\logs\preset test.log'
    $overrideTokens = $preview + @(
        '-ProxyHost', 'proxy.example.test', '-ProxyPort', '9901', '-SetEnv', 'HTTPS_PROXY=override=value',
        $appFlag, $argument, $logFlag
    )
    $overrideEnvironment = @{
        HTTP_PROXY = 'socks5h://proxy.example.test:9901'
        HTTPS_PROXY = 'override=value'
        ALL_PROXY = 'socks5h://proxy.example.test:9901'
    }
    $overrideArguments = @('--host-resolver-rules=MAP * ~NOTFOUND , EXCLUDE proxy.example.test', $appFlag, $argument, $logFlag)
    $ideScriptPath = Join-Path $projectRoot 'standalone/antigravity-ide-2401.ps1'
    $output = & $ideScriptPath @overrideTokens | Out-String
    Assert-PresetPreview -Output $output -Environment $overrideEnvironment -Arguments $overrideArguments

    # pwsh -File normally splits dash-prefixed tokens at the first colon.
    $relativeScriptPath = [IO.Path]::GetRelativePath($runRoot, $ideScriptPath)
    $output = & $pwshPath -NoProfile -File $relativeScriptPath @overrideTokens 2>&1 | Out-String
    Assert-PresetTest ($LASTEXITCODE -eq 0) "Antigravity IDE failed with a relative -File path. $output"
    Assert-PresetPreview -Output $output -Environment $overrideEnvironment -Arguments $overrideArguments

    $module = Import-Module (Join-Path $projectRoot 'lib/PresetLauncher.psm1') -PassThru
    & $module {
        $script:testStartInfo = $null
        function script:Start-PwPresetProcess {
            param([Diagnostics.ProcessStartInfo]$StartInfo)
            $script:testStartInfo = $StartInfo
        }
    }
    $launchTokens = @('-ExecutablePath', $fixtureExecutable, '-ProxyPort', '8123', '-SetEnv', 'HTTP_PROXY=explicit', $argument)
    $scriptPath = Join-Path $projectRoot 'standalone/codex-2401.ps1'
    $output = Invoke-PwPresetLauncher -ScriptPath $scriptPath -Tokens ($launchTokens + '-Try') -ProxyType 'http' -ResolveExecutable { throw 'Explicit executable should bypass discovery.' } | Out-String
    Assert-PresetTest ($null -eq (& $module { $script:testStartInfo })) 'Preview attempted to launch or restart an application.'
    $output = Invoke-PwPresetLauncher -ScriptPath $scriptPath -Tokens $launchTokens -ProxyType 'http' -ResolveExecutable { throw 'Explicit executable should bypass discovery.' } | Out-String
    $childEnvironment = @{
        HTTP_PROXY = 'explicit'
        HTTPS_PROXY = 'http://127.0.0.1:8123'
        ALL_PROXY = 'socks5://127.0.0.1:8123'
    }
    $childArguments = @('--proxy-server=http://127.0.0.1:8123', $argument)
    Assert-PresetPreview -Output $output -Environment $childEnvironment -Arguments $childArguments
    $started = & $module { $script:testStartInfo }
    Assert-PresetTest ($started.FileName -ceq $fixtureExecutable -and $started.ArgumentList.Count -eq 2 -and $started.ArgumentList[0] -ceq $childArguments[0] -and $started.ArgumentList[1] -ceq $childArguments[1]) 'The started process did not use the displayed executable and arguments.'
    foreach ($name in $childEnvironment.Keys) {
        Assert-PresetTest ($started.Environment[$name] -ceq $childEnvironment[$name]) "Child process received the wrong value for '$name'."
        Assert-PresetTest ([Environment]::GetEnvironmentVariable($name, 'Process') -ceq $parentEnvironment[$name]) "Launching changed the parent process value of '$name'."
    }
    Assert-PresetTest ($started.Environment['PW2401_PRESET_TEST_INHERITED'] -ceq 'only-inherited') 'Child process did not inherit unrelated environment variables.'
    Assert-PresetTest (@(Get-ChildItem -LiteralPath $runRoot -Force).Count -eq 1) 'Launcher preview or mocked launch wrote files into the fixture directory.'

    $storeFixtures = Join-Path $runRoot 'store-packages'
    $runtimePkgRoot = Join-Path $storeFixtures 'runtime'
    $codexRenamedRoot = Join-Path $storeFixtures 'codex-chatgpt'
    $codexLegacyRoot = Join-Path $storeFixtures 'codex-legacy'
    foreach ($dir in @($runtimePkgRoot, (Join-Path $codexRenamedRoot 'app/resources'), (Join-Path $codexLegacyRoot 'app'))) {
        [void][IO.Directory]::CreateDirectory($dir)
    }
    [IO.File]::WriteAllText((Join-Path $runtimePkgRoot 'AppxManifest.xml'), '<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10"></Package>')
    $renamedExe = Join-Path $codexRenamedRoot 'app/ChatGPT.exe'
    $helperExe = Join-Path $codexRenamedRoot 'app/resources/codex-command-runner.exe'
    [IO.File]::WriteAllText($renamedExe, 'Inert ChatGPT.exe fixture')
    [IO.File]::WriteAllText($helperExe, 'Inert helper fixture')
    [IO.File]::WriteAllText((Join-Path $codexRenamedRoot 'AppxManifest.xml'), @'
<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10" xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10">
  <Applications>
    <Application Id="CodexCoreCommandRunner" Executable="app/resources/codex-command-runner.exe">
      <uap:VisualElements DisplayName="Runner" AppListEntry="none" />
    </Application>
    <Application Id="App" Executable="app/ChatGPT.exe">
      <uap:VisualElements DisplayName="ChatGPT" />
    </Application>
  </Applications>
</Package>
'@)
    $legacyExe = Join-Path $codexLegacyRoot 'app/Codex.exe'
    [IO.File]::WriteAllText($legacyExe, 'Inert Codex.exe fixture')
    [IO.File]::WriteAllText((Join-Path $codexLegacyRoot 'AppxManifest.xml'), @'
<Package xmlns="http://schemas.microsoft.com/appx/manifest/foundation/windows10" xmlns:uap="http://schemas.microsoft.com/appx/manifest/uap/windows10">
  <Applications>
    <Application Id="App" Executable="app/Codex.exe">
      <uap:VisualElements DisplayName="Codex" />
    </Application>
  </Applications>
</Package>
'@)

    $resolvedRenamed = Resolve-PwStoreAppExecutable -Packages @(
        [pscustomobject]@{ Name = 'OpenAI.CodexPrimaryRuntime.v1'; InstallLocation = $runtimePkgRoot }
        [pscustomobject]@{ Name = 'OpenAI.Codex'; InstallLocation = $codexRenamedRoot }
    )
    Assert-PresetTest ([IO.Path]::GetFullPath($resolvedRenamed) -ceq [IO.Path]::GetFullPath($renamedExe)) "Expected renamed Store Codex executable '$renamedExe', got '$resolvedRenamed'."

    $resolvedLegacy = Resolve-PwStoreAppExecutable -Packages @(
        [pscustomobject]@{ Name = 'OpenAI.Codex'; InstallLocation = $codexLegacyRoot }
    )
    Assert-PresetTest ([IO.Path]::GetFullPath($resolvedLegacy) -ceq [IO.Path]::GetFullPath($legacyExe)) "Expected legacy Store Codex executable '$legacyExe', got '$resolvedLegacy'."

    $resolvedMissing = Resolve-PwStoreAppExecutable -Packages @(
        [pscustomobject]@{ Name = 'OpenAI.CodexPrimaryRuntime.v1'; InstallLocation = $runtimePkgRoot }
    )
    Assert-PresetTest ($null -eq $resolvedMissing) "Expected no executable for runtime-only package, got '$resolvedMissing'."
}
finally {
    Pop-Location
    foreach ($name in $environmentNames) {
        [Environment]::SetEnvironmentVariable($name, $parentEnvironment[$name], 'Process')
    }
}

Write-Output "Preset launcher tests passed for all three entry points. Fixtures: $runRoot"
