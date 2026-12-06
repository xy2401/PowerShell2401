# ff_masonry.ps1

将当前目录的图片拼成瀑布流，需要 `ffmpeg` 和 `ffprobe` 在 `PATH` 中。先进入图片所在目录，再用脚本的绝对路径运行。

```powershell
Set-Location 'D:\Photos'
& 'D:\Projects\PowerShell2401\standalone\ff_masonry.ps1' -ColumnCount 3 -CanvasWidth 1920 -Gap 10
```

通过 `pw2401` 调用图片拼接时，可查阅 [`ff-masonry` 命令文档](/commands/ff-masonry.md)。
