<#
.SYNOPSIS
    生成 Docsify 文档站的侧边栏。

.DESCRIPTION
    校验命令的 PowerShell 注释帮助，扫描命令和独立脚本，并在仓库根目录更新 _sidebar.md。
    新增、删除或重命名脚本后运行此命令，即可同步文档导航。

.EXAMPLE
    # ExampleId: generate-sidebar
    pw2401 docs

    更新文档站的侧边栏。
#>

param()

$sidebarPath = New-PwDocsSidebar -ProjectRoot $global:GlobalConfig.runtime.ProjectRoot
Write-LogMessage "Docsify 侧边栏：$sidebarPath" -Level Success
