# pw2401 使用文档

用法和示例维护在 `functions/` 与 `standalone/` 中各脚本的 PowerShell 注释帮助里。浏览器通过根目录的 `index.html` 读取脚本，在内存中生成 Markdown，再渲染文档。

- [文档站入口](index.html)
- `pw2401 help`：终端快速帮助
- 用 `pw2401 docs` 生成根目录的 Docsify 侧栏 `_sidebar.md`。
- `pw2401 test`：执行纯 PowerShell 示例测试
- `pw2401 test -External`：同时执行外部依赖示例测试

系统和调试脚本统一使用 `sys-` 文件名前缀。入口保留原短命令作为别名，例如 `help -> sys-help`、`install -> sys-install` 和 `docs -> sys-docs`。

可执行示例通过注释中的 `# ExampleId:` 与同目录、同名的 `functions/*.psd1` 测试定义绑定。PSD1 只声明输入和预期结果，实际执行命令始终来自 `.EXAMPLE`。
