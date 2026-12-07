function ConvertFrom-PwHelpExample {
    param(
        [Parameter(Mandatory = $true)][string]$Text,
        [Parameter(Mandatory = $true)][int]$Index
    )

    $lines = @($Text -replace "`r`n", "`n" -split "`n")
    while ($lines.Count -gt 0 -and [string]::IsNullOrWhiteSpace($lines[0])) { $lines = @($lines | Select-Object -Skip 1) }
    while ($lines.Count -gt 0 -and [string]::IsNullOrWhiteSpace($lines[-1])) { $lines = @($lines | Select-Object -First ($lines.Count - 1)) }

    $separator = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ([string]::IsNullOrWhiteSpace($lines[$i])) {
            $separator = $i
            break
        }
    }

    if ($separator -lt 0) {
        $codeLines = @($lines)
        $description = ""
    }
    else {
        $codeLines = @($lines | Select-Object -First $separator)
        $description = (@($lines | Select-Object -Skip ($separator + 1)) -join "`n").Trim()
    }

    $id = ""
    if ($codeLines.Count -gt 0 -and $codeLines[0] -match '^\s*#\s*ExampleId\s*:\s*(\S+)\s*$') {
        $id = $matches[1]
        $codeLines = @($codeLines | Select-Object -Skip 1)
    }
    $code = ($codeLines -join "`n").Trim()

    [PSCustomObject]@{
        Index       = $Index
        Id          = $id
        Code        = $code
        Description = $description
    }
}

function Get-PwParameterDescription {
    param($HelpContent, [string]$Name)

    if ($null -eq $HelpContent -or $null -eq $HelpContent.Parameters) { return "" }
    foreach ($entry in $HelpContent.Parameters.GetEnumerator()) {
        if ([string]::Equals([string]$entry.Key, $Name, [StringComparison]::OrdinalIgnoreCase)) {
            return ([string]$entry.Value).Trim()
        }
    }
    return ""
}

function Get-PwCommandCatalog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)][string]$ProjectRoot,
        [switch]$IncludeDebug,
        [ValidateNotNullOrEmpty()][string]$Name
    )

    $functionRoot = Join-Path $ProjectRoot "functions"
    $files = Get-ChildItem -LiteralPath $functionRoot -Filter "*.ps1" -File | Sort-Object BaseName
    if (-not $IncludeDebug) {
        $files = @($files | Where-Object {
            $_.BaseName -notlike "debug-*" -and $_.BaseName -notlike "sys-debug-*"
        })
    }
    if ($PSBoundParameters.ContainsKey('Name')) {
        $files = @($files | Where-Object BaseName -CEQ $Name)
    }

    foreach ($file in $files) {
        $tokens = $null
        $parseErrors = $null
        $ast = [System.Management.Automation.Language.Parser]::ParseFile(
            $file.FullName,
            [ref]$tokens,
            [ref]$parseErrors
        )
        if ($parseErrors.Count -gt 0) {
            throw "无法解析 $($file.FullName): $($parseErrors[0].Message)"
        }

        $help = $ast.GetHelpContent()
        $parameters = @()
        if ($null -ne $ast.ParamBlock) {
            foreach ($parameterAst in $ast.ParamBlock.Parameters) {
                $name = $parameterAst.Name.VariablePath.UserPath
                $typeConstraint = $parameterAst.Attributes |
                    Where-Object { $_ -is [System.Management.Automation.Language.TypeConstraintAst] } |
                    Select-Object -First 1
                $parameterAttribute = $parameterAst.Attributes |
                    Where-Object { $_ -is [System.Management.Automation.Language.AttributeAst] -and $_.TypeName.Name -eq "Parameter" } |
                    Select-Object -First 1
                $mandatory = $false
                if ($null -ne $parameterAttribute) {
                    $mandatoryArgument = $parameterAttribute.NamedArguments |
                        Where-Object ArgumentName -eq "Mandatory" |
                        Select-Object -First 1
                    $mandatory = $null -ne $mandatoryArgument -and $mandatoryArgument.Argument.Extent.Text -match '\$true'
                }

                $parameters += [PSCustomObject]@{
                    Name        = $name
                    Type        = if ($null -ne $typeConstraint) { $typeConstraint.TypeName.FullName } else { "object" }
                    Mandatory   = $mandatory
                    Default     = if ($null -ne $parameterAst.DefaultValue) { $parameterAst.DefaultValue.Extent.Text } else { "" }
                    Description = Get-PwParameterDescription -HelpContent $help -Name $name
                }
            }
        }

        $examples = @()
        $exampleIndex = 0
        if ($null -ne $help) {
            foreach ($rawExample in @($help.Examples)) {
                $exampleIndex++
                $examples += ConvertFrom-PwHelpExample -Text ([string]$rawExample) -Index $exampleIndex
            }
        }

        $notes = if ($null -ne $help) { ([string]$help.Notes).Trim() } else { "" }
        $requires = @()
        if ($notes -match '(?im)^\s*Requires\s*:\s*(.+?)\s*$') {
            $requires = @($matches[1] -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        }
        $visibleNotes = (($notes -split "`r?`n") | Where-Object { $_ -notmatch '^\s*Requires\s*:' }) -join "`n"

        [PSCustomObject]@{
            Name        = $file.BaseName
            Path        = $file.FullName
            Synopsis    = if ($null -ne $help) { ([string]$help.Synopsis).Trim() } else { "" }
            Description = if ($null -ne $help) { ([string]$help.Description).Trim() } else { "" }
            Notes       = $visibleNotes.Trim()
            Requires    = $requires
            Parameters  = $parameters
            Examples    = $examples
        }
    }
}

function Test-PwCommandHelp {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][object[]]$Catalog)

    $issues = @()
    foreach ($command in $Catalog) {
        if ([string]::IsNullOrWhiteSpace($command.Synopsis)) {
            $issues += "$($command.Name): 缺少 .SYNOPSIS"
        }
        if ([string]::IsNullOrWhiteSpace($command.Description)) {
            $issues += "$($command.Name): 缺少 .DESCRIPTION"
        }
        if ($command.Examples.Count -eq 0) {
            $issues += "$($command.Name): 缺少 .EXAMPLE"
        }
        $exampleIds = @{}
        foreach ($example in $command.Examples) {
            if ([string]::IsNullOrWhiteSpace($example.Id)) {
                $issues += "$($command.Name): 示例 $($example.Index) 缺少 # ExampleId: 标记"
                continue
            }
            if ($example.Id -notmatch '^[a-z0-9][a-z0-9-]*$') {
                $issues += "$($command.Name): ExampleId '$($example.Id)' 只能使用小写字母、数字和连字符"
            }
            if ($exampleIds.ContainsKey($example.Id)) {
                $issues += "$($command.Name): ExampleId '$($example.Id)' 重复"
            }
            else {
                $exampleIds[$example.Id] = $true
            }
            if ([string]::IsNullOrWhiteSpace($example.Code)) {
                $issues += "$($command.Name): ExampleId '$($example.Id)' 缺少可执行命令"
            }
        }
        foreach ($parameter in $command.Parameters) {
            if ([string]::IsNullOrWhiteSpace($parameter.Description)) {
                $issues += "$($command.Name): 参数 $($parameter.Name) 缺少 .PARAMETER 说明"
            }
        }
    }
    return $issues
}

function New-PwDocsSidebar {
    [CmdletBinding()]
    param([Parameter(Mandatory = $true)][string]$ProjectRoot)

    $ProjectRoot = (Resolve-Path -LiteralPath $ProjectRoot -ErrorAction Stop).ProviderPath
    $catalog = @(Get-PwCommandCatalog -ProjectRoot $ProjectRoot -ErrorAction Stop)
    $issues = @(Test-PwCommandHelp -Catalog $catalog -ErrorAction Stop)
    if ($issues.Count -gt 0) {
        throw ("命令帮助校验失败：`n - " + ($issues -join "`n - "))
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add('<!-- Generated by pw2401 docs. -->')
    $lines.Add('')
    $lines.Add('- [命令索引](/)')
    $lines.Add('- [独立脚本](/standalone)')

    $standalonePath = Join-Path $ProjectRoot 'standalone'
    if (Test-Path -LiteralPath $standalonePath -PathType Container) {
        [string[]]$standaloneNames = @(Get-ChildItem -LiteralPath $standalonePath -Filter '*.ps1' -File -ErrorAction Stop |
            Select-Object -ExpandProperty BaseName)
        [Array]::Sort($standaloneNames, [StringComparer]::OrdinalIgnoreCase)
        foreach ($name in $standaloneNames) {
            $lines.Add("  - [$name.ps1](/standalone/$name.md)")
        }
    }

    $categories = [ordered]@{
        '目录与文件' = '^(dir-|hard-link$)'
        'FFmpeg'     = '^ff-'
        '字幕'       = '^srt-'
        '图像'       = '^img-'
        '系统与测试' = '^(sys-|SystemInfo$|test$)'
        '其他命令'   = '.'
    }
    [string[]]$pending = $catalog.Name
    [Array]::Sort($pending, [StringComparer]::OrdinalIgnoreCase)
    foreach ($category in $categories.GetEnumerator()) {
        $names = @($pending | Where-Object { $_ -match $category.Value })
        if ($names.Count -eq 0) { continue }

        $lines.Add("- $($category.Key)")
        foreach ($name in $names) {
            $lines.Add("  - [$name](/commands/$name.md)")
        }
        $pending = @($pending | Where-Object { $_ -notmatch $category.Value })
    }

    $sidebarPath = Join-Path $ProjectRoot '_sidebar.md'
    $content = ($lines -join "`n") + "`n"
    if (-not [IO.File]::Exists($sidebarPath) -or [IO.File]::ReadAllText($sidebarPath) -cne $content) {
        $temporaryPath = Join-Path $ProjectRoot ('.pw2401-sidebar-' + [guid]::NewGuid().ToString('N') + '.tmp')
        try {
            [IO.File]::WriteAllText($temporaryPath, $content)
            [IO.File]::Move($temporaryPath, $sidebarPath, $true)
        }
        finally {
            [IO.File]::Delete($temporaryPath)
        }
    }
    return $sidebarPath
}

Export-ModuleMember -Function Get-PwCommandCatalog, Test-PwCommandHelp, New-PwDocsSidebar
