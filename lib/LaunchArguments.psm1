function Get-PwScriptTokens {
    param([string[]]$Tokens, [Management.Automation.InvocationInfo]$Invocation)

    if ($Invocation -and -not $Invocation.Line -and $Invocation.InvocationName -ieq $Invocation.MyCommand.Path) {
        # pwsh -File splits dash-prefixed tokens at colons before putting them in $args.
        $nativeTokens = [Environment]::GetCommandLineArgs()
        $scriptName = [IO.Path]::GetFileName($Invocation.MyCommand.Path)
        for ($index = 1; $index -lt $nativeTokens.Length; $index++) {
            $candidate = $nativeTokens[$index]
            if ([IO.Path]::GetFileName($candidate) -ieq $scriptName -and
                [IO.Path]::GetFullPath($candidate) -ieq $Invocation.MyCommand.Path) {
                if ($index + 1 -lt $nativeTokens.Length) {
                    return $nativeTokens[($index + 1)..($nativeTokens.Length - 1)]
                }
                return
            }
        }
    }
    return $Tokens
}

function ConvertTo-PwCommandLiteral {
    param([AllowEmptyString()][string]$Value)

    # PowerShell 也把弯单引号识别为字符串定界符。
    return "'" + ($Value -replace "['‘’‚‛]", '$0$0') + "'"
}

Export-ModuleMember -Function Get-PwScriptTokens, ConvertTo-PwCommandLiteral
