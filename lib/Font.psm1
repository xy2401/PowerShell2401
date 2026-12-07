function Get-SystemRenderFontFile {
    if ($IsWindows) {
        $fontDirectory = [Environment]::GetFolderPath('Fonts')
        if ($fontDirectory) {
            foreach ($name in 'msyh.ttc', 'simsun.ttc', 'simhei.ttf', 'segoeui.ttf', 'arial.ttf') {
                $candidate = Join-Path $fontDirectory $name
                if ([IO.File]::Exists($candidate)) {
                    return $candidate
                }
            }
        }
        return
    }

    if ($IsMacOS) {
        $systemFonts = @(
            '/System/Library/Fonts/Supplemental/Songti.ttc'
            '/System/Library/Fonts/PingFang.ttc'
            '/System/Library/Fonts/STHeiti Light.ttc'
            '/System/Library/Fonts/Supplemental/Arial.ttf'
        )
        foreach ($candidate in $systemFonts) {
            if ([IO.File]::Exists($candidate)) {
                return $candidate
            }
        }
    }

    $fcMatch = Get-Command fc-match -CommandType Application -TotalCount 1 -ErrorAction SilentlyContinue
    if ($fcMatch) {
        $PSNativeCommandUseErrorActionPreference = $false
        $candidate = & $fcMatch -f '%{file}' 'sans-serif:lang=zh-cn' 2>$null
        if ($LASTEXITCODE -eq 0 -and [IO.File]::Exists($candidate)) {
            return $candidate
        }
    }
}

function Get-RenderFontFile {
    param (
        [Parameter(Mandatory = $true)]
        [string]$ProjectRoot,
        [string]$ConfiguredPath
    )

    if (-not [string]::IsNullOrWhiteSpace($ConfiguredPath)) {
        $candidate = $ConfiguredPath
        if (-not [IO.Path]::IsPathRooted($candidate)) {
            $candidate = Join-Path $ProjectRoot $candidate
        }

        $font = Get-Item -LiteralPath $candidate -ErrorAction SilentlyContinue
        if ($font -is [IO.FileInfo]) {
            return $font.FullName
        }
        Write-LogMessage "指定的字体文件未找到，将探测系统字体: $candidate" -Level Warning
    }

    Get-SystemRenderFontFile
}

Export-ModuleMember -Function Get-RenderFontFile
