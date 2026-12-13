# 参与 BF1BOT 原生启动器开发

请从 `main` 创建工作分支。启动器面向 Windows x64，仅用于《战地 1》单机离线人机模式。**构建和自动化测试无需安装游戏或 MSK 模组。** 如果要验证真实对局，请先按 [README](README.md) 准备本机环境。

## 构建与测试

已验证的工具链为 Lazarus 4.8 和 Free Pascal 3.2.2（x86_64）。将 `lazbuild` 和 `fpc` 加入 PATH，在仓库根目录打开 PowerShell，依次运行以下命令。

```powershell
lazbuild --widgetset=win32 src/BF1Native.lpi
.\tests\smoke.ps1
.\tests\Test-Features.ps1
```

`win32` 指 LCL 的 Windows 原生控件后端。使用 x86_64 编译器会生成 `build\BF1BotSrvLauncher.exe`。也可以在 Lazarus 中打开 [BF1Native.lpi](src/BF1Native.lpi) 构建。

| 需要验证的改动 | 运行方式与检查范围 |
|---|---|
| 启动与目录检测 | [smoke.ps1](tests/smoke.ps1) 使用已构建的启动器和临时模拟程序，检查 Steam 库、含空格和中文的路径、CLI 退出码、重复启动及 Frosty 启动参数。 |
| 玩法、预设与诊断 | [Test-Features.ps1](tests/Test-Features.ps1) 编译并运行呼号、安装报告、玩法设置、场景预设、诊断导出和 Frosty 方案测试，最后运行原生窗体测试。 |
| 窗体交互 | 可单独运行 [Test-NativeForms.ps1](tests/Test-NativeForms.ps1)。脚本在临时副本中检查账号保存与取消、靶场训练预览、写入测试目录、诊断历史和关于页。 |

修改界面时，手动检查键盘焦点、中文标签、名称搜索和预设预览。缩放检查可覆盖 125%、150%、200% 以及不同 DPI 的双屏切换。修改路径解析时，从其他工作目录启动，分别检查 `--root` 指向的程序资料目录和 `--game-dir` 指向的游戏目录。

## 按功能查找代码

以下源码均位于 [src/](src/)。GUI 和 `--play` 共用 `LauncherCore.StartGame`，修改启动行为时请同时验证两个入口。

| 功能 | 主要文件 |
|---|---|
| 命令行、主窗口与页签 | `BF1Native.lpr`、`MainWindow.pas`、`MainWindow.lfm` |
| 游戏目录检测与启动 | `GameInstallation.pas`、`LauncherCore.pas` |
| Frosty 方案选择与资源校验 | `FrostyPacks.pas`、`FrostyLayout.pas` |
| 账号编辑、配置读写与备份恢复 | `AccountEditor.pas`、`SettingsDocuments.pas`、`LocalFiles.pas` |
| 玩法编辑、字段校验、预设与呼号 | `GameplayEditor.pas`、`GameSettings.pas`、`ScenarioStore.pas`、`BotNames.pas` |
| 行为模块与规则生成 | `BehaviorEditor.pas`、`BehaviorRules.pas` |
| 组件检查、对局分析与诊断导出 | `InstallationReport.pas`、`RuntimeAnalysis.pas`、`MatchTelemetry.pas`、`MortarTelemetry.pas`、`DiagnosticExport.pas` |

新增玩法字段时，在 [settings.json](assets/settings.json) 中说明目标文件、配置节、键名、默认值和取值范围。为正常输入、无效输入及保存后重新读取补充测试。修改内置预设时，核对 [presets.json](assets/presets.json) 中的标识、[行为定义](assets/behavior.json) 和 [规则表](assets/profiles/) 是否一致。

## 离线实机验证

涉及实际加载、预设效果或对局诊断时，可按以下步骤做一次 5 分钟短测。

1. 记录启动器版本或提交号、原有玩法配置和资源方案。选择待测预设，先「载入并预览」，核对关键参数，再「保存到游戏」。记录本次保存生成的备份编号。
2. 记录地图、模式、Bot 数量、资源方案和玩家是否部署。从正式开局开始计时，排除加载与热身。比较预设时尽量保持这些条件一致。
3. 在「诊断」页选择本次的 `reports/runtime_<PID>.log`，核对同一进程的补丁记录。留意双方得分、Bot 活动和重复停滞。诊断页分析整份日志，报告 5 分钟数据时请注明统计区间。
4. 正常退出游戏，在「配置备份…」中按编号恢复测试前的配置，再核对玩法字段和资源方案。「恢复原版玩法」可能采用更早的备份，不能保证回到本次测试前的状态。

例如，在亚眠征服中使用「温和降强度」和原版资源，留在部署界面观察 35 个 Bot，可以检查双方是否推进和得分。要判断玩家实际感受到的难度，需要部署参战。要验证结算和存档，需要打完一局。

## 打包与校验

[VERSION](VERSION) 提供窗口、代理和发行包使用的三段式版本号。完整打包还需安装 [WinLibs UCRT64](README.md#编译代理-dll可选)。脚本先编译代理并核对版本，再将其 SHA-256 编入启动器，最后校验 ZIP 中的 `proxy/dinput8.dll`。保留旧版已发布代理的摘要，以便识别手动安装和回退。新增代理测试请使用隔离目录和模拟文件，不要将 MSK 原件提交到仓库。可用 `-Lazbuild` 和 `-Gcc` 指定工具路径，或用 `-OutputDirectory` 将试打包结果写到单独目录。

```powershell
.\tests\Test-ComponentVersion.ps1
$package = .\tools\Build-Release.ps1 -OutputDirectory .\build\package-check
.\tests\Test-Release.ps1 -Package $package
```

默认输出目录为 `build/release/`，产物包括 Windows x64 ZIP 和对应的 `.sha256` 文件。ZIP 内的 `manifest.json` 记录各文件的 SHA-256。发行测试检查归档摘要、产品名、版本、文件清单和逐文件摘要。

打包与测试共用 [ReleaseLayout.ps1](tools/ReleaseLayout.ps1) 中的 `Get-LauncherFiles`。新增随包资料时请同步更新清单。

## 提交改动

- 在提交或拉取请求中说明改动原因、复现步骤和验证结果。区分模拟测试与实机测试，注明是否加载真实 Frosty 方案、是否完成整局，以及实际检查的 Windows 版本与屏幕缩放。
- 提交源码、测试、可分发资料和文档。构建产物和本地测试报告留在 `build/`。请勿提交游戏文件、闭源模组、许可证缓存、存档、原始日志或本机偏好文件。
- **游戏目录的 `config.txt` 可能包含明文邮箱和密码。** 账号保存不会创建备份，旧版玩法备份也可能含有账号信息。分享截图或诊断包前，请检查昵称、账号和本机路径是否已移除。
