# BF1BOT Lite 开发指南

`lite` 分支面向已安装原版 MSK 的 Windows x64 用户。启动器负责检查文件、编辑昵称和玩法设置并启动离线游戏。游戏可执行文件、模组 DLL 和用户存档应保持原样。各版本的支持范围见 [README](README.md#msk-版本兼容性)。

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

自动化测试使用临时目录，无需安装游戏。修改启动流程时同时验证窗口、`--play`、`--server` 和 `--join`。模拟进程测试检查开服和连接参数、地址校验、同目录共存与重复启动。窗体测试覆盖 v0.4 配置、v0.5 独立服务器开关、缺失字段及「服务器」页的布局。旧版地图和设置定义仅用于兼容性测试，发行包无需附带旧版设置定义。

服务器和客户端共用一个可执行文件。Lite 按游戏目录筛选进程，通过 Windows WMI 读取命令行，只将独立参数 `-server` 识别为开服。无法确认进程角色时禁止重复启动。保存设置仍要求同目录的客户端和服务器全部退出。

## MSK ALPHA v0.5 兼容性记录

2026-12-20 使用 Lite 1.5.0 验证《战地 1》5161504 和 MSK ALPHA v0.5。样本的 `dinput8.dll` 大小为 18,752,512 字节，文件大小仅用于描述样本。

- **组件检查**　Lite 1.4.0 将 6 个导出函数的入口地址都当作文件内可读数据，因而拒绝了 v0.5 样本。[InstallationReport.pas](src/InstallationReport.pas) 现在分别检查文件数据和函数入口。导出目录、表和名称仍须在文件内可读。无原始数据的节仅在具备执行属性、节范围位于映像内且入口落在节内时才可作为入口。检测器不加载 DLL。
- **设置回归**　用脱敏的 v0.5 配置副本验证昵称和 7 项玩法设置，确认注释、换行及未知字段保留，备份移除昵称。独立服务器与刷新率使用不同字段。缺少两个进度字段时隐藏旧控件，保存时不创建 `[Progression]`。
- **实机启动**　原生窗体读取实际安装后启用启动按钮。`--play` 启动客户端后进入亚眠本地征服对局。在 `UseDedicatedServer=1`、`Count=41`、`Enable60Hz=0` 下，MSK 自动创建 `-server` 进程，管理面板返回 HTTP 200，记分板显示玩家和 41 个 Bot。重复启动返回 `1`。退出后两个游戏进程均已结束，`config.txt` 摘要不变。
- **验证边界**　本次实机测试未覆盖其他地图、关闭独立服务器的模式或旧存档迁移。MSK v0.5 提示旧存档不兼容，后续测试应隔离旧存档。

Lite 1.5.1 在同一安装目录补测手动开服与本机直连。`--server` 创建亚眠征服服务器，监听 UDP 25200，管理面板返回 HTTP 200。配置为 `Count=41`，手动服日志记录 `bots=32/32`。`--join 127.0.0.1:25200` 后日志中 `humans` 从 0 变为 1，退出客户端后恢复为 0，服务器继续运行。向服务器控制台发送 Ctrl+C 后确认正常停服，`config.txt` 摘要未变。跨机器连接仅验证了模拟程序收到的参数。

## MSK ALPHA v0.5.1 兼容性记录

2026-12-23 至 24 日使用 Lite 1.5.1 发行版验证《战地 1》5161504 的本机安装。随包说明标题仍为 v0.5，最新更新记录为 v0.5.1。Lite 1.5.2 仅更新版本号和文档。

- 启动器识别了 64 位 `bf1_no_drm.exe` 和新版 `dinput8.dll`（样本为 18,960,384 字节）。在脱敏配置副本上修改并还原昵称及 7 项玩法设置，结果与原副本逐字节一致。
- `--server` 启动亚眠征服，监听 UDP 25200，管理面板返回 HTTP 200。重复开服返回 `1`。本次配置为 `Count=95`，手动服日志显示 `bots=32/32`。
- `--join 127.0.0.1:25200` 后服务器记录 1 名真人在线。退出客户端后人数恢复为 0，手动服继续运行。正常停服后确认原配置摘要未变。未实测跨机连接或逐项验证模组的游戏内修复。

构建产物和本地分析资料保留在 `build/`。提交前检查差异，避免包含游戏文件、账号、配置备份、本机目录和存档。
