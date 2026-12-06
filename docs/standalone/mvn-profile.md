# mvn-profile.ps1

为本次 Maven 命令选定 JDK 和 Maven 安装目录。默认组合名为 `jdk7`。

## 配置组合

在 Windows 用户主目录下保存 `.pw2401/mvn.<名称>/launch.json`，可以创建具名组合。例如，`mvn.jdk17/launch.json` 可以写成以下内容，目录请换成实际安装位置。

```json
{
  "javaHome": "D:\\app\\jdk-17",
  "mavenHome": "D:\\app\\apache-maven-3.9.9"
}
```

## 运行 Maven

```powershell
# 在仓库根目录预览已经保存的 jdk17 组合
.\standalone\mvn-profile.ps1 -Profile jdk17 -Try verify

# 用 jdk17 组合构建项目，脚本路径按实际位置填写
Set-Location 'D:\Projects\my-app'
& 'D:\Projects\PowerShell2401\standalone\mvn-profile.ps1' -Profile jdk17 clean verify
```

可以用 `-JavaHome` 和 `-MavenHome` 覆盖本次运行。省略 Maven 参数时显示版本。Maven 退出后，脚本会恢复终端原有的 `JAVA_HOME`、`M2_HOME`、`MAVEN_HOME` 和 `PATH`。
