# BF1BOT Lite 开发指南

`lite` 分支面向已安装原版 MSK 的 Windows x64 用户。启动器负责检查文件、编辑 MSK v0.4 的昵称和玩法设置并启动离线游戏。游戏可执行文件、模组 DLL 和用户存档应保持原样。

## 构建和验证

使用 Lazarus 4.8、Free Pascal 3.2.2 x86_64 和 PowerShell。将 `lazbuild.exe`、`fpc.exe` 所在目录加入 PATH，在仓库根目录执行以下命令。

```powershell
lazbuild --build-all --widgetset=win32 src/BF1Native.lpi
.\tests\smoke.ps1
.\tests\Test-Features.ps1
$package = .\tools\Build-Release.ps1
.\tests\Test-Release.ps1 -Package $package
```

`win32` 为 LCL 的 Windows 原生控件后端。编译结果在 `build/lite/BF1BotSrvLauncher.exe`，ZIP 与 SHA-256 文件在 `build/lite/release/`。打包程序读取根目录的 `VERSION`。Lite 发行包只分发启动器、版本号、许可证、使用说明和文件摘要清单。

## 代码和测试

| 任务 | 源码 | 检查重点 |
|---|---|---|
| 目录检测与启动 | [GameInstallation](src/GameInstallation.pas)、[LauncherCore](src/LauncherCore.pas)、[GameGuard](src/GameGuard.pas) | [smoke.ps1](tests/smoke.ps1) 检查 Steam 库、含中文和空格的目录、工作目录、零附加参数、重复启动与退出码 |
| 原版组件识别 | [InstallationReport](src/InstallationReport.pas) | [TestInstallationReport](tests/TestInstallationReport.lpr) 使用模拟文件，验证无效文件、非 MSK 入口及符合特征的入口 |
| 昵称与旧版配置兼容性 | [SettingsDocuments](src/SettingsDocuments.pas)、[GameSettings](src/GameSettings.pas)、[设置定义](assets/settings.json) | [TestGameplaySettings](tests/TestGameplaySettings.lpr) 检查数值范围、编码、并发编辑、备份隐私、地图轮换及恢复边界 |
| 界面 | [MainWindow](src/MainWindow.pas)、[NicknameEditor](src/NicknameEditor.pas)、[GameplayEditor](src/GameplayEditor.pas) | [Test-NativeForms.ps1](tests/Test-NativeForms.ps1) 在临时目录检查交互和 DPI 缩放 |
| 发行包 | [Build-Release](tools/Build-Release.ps1)、[ReleaseLayout](tools/ReleaseLayout.ps1) | [Test-Release](tests/Test-Release.ps1) 核对允许的文件、版本、归档和逐文件摘要 |

自动化测试使用临时目录，无需安装游戏。修改启动流程时同时验证窗口和 `--play` 入口。昵称和玩法编辑器按 MSK v0.4 的 9 个字段测试，保留未知字段、编码和换行。旧版地图和设置定义仅用于兼容性测试，发行包无需附带旧版设置定义。

构建产物和本地分析资料保留在 `build/`。提交前检查差异，避免包含游戏文件、账号、配置备份、本机目录和存档。
