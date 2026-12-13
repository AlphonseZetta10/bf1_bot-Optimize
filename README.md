# BF1BOT 原生启动器

[![Downloads](https://img.shields.io/github/downloads/AlphonseZetta10/bf1_bot-Optimize/total?style=flat-square&color=brightgreen)](https://github.com/AlphonseZetta10/bf1_bot-Optimize/releases)
[![Release](https://img.shields.io/github/v/release/AlphonseZetta10/bf1_bot-Optimize?style=flat-square&color=blue)](https://github.com/AlphonseZetta10/bf1_bot-Optimize/releases/latest)
![platform: Windows x64](https://img.shields.io/badge/platform-Windows%20x64-lightgrey?style=flat-square)
[![license: MIT](https://img.shields.io/badge/license-MIT-green?style=flat-square)](LICENSE)
![developed with AI assistance](https://img.shields.io/badge/developed%20with-AI%20assistance-purple?style=flat-square)

本项目是用 Lazarus LCL 和 Free Pascal 编写的 Windows x64 启动器，专为《战地 1》设计，且仅面向单机 / 离线人机模式研究与游玩，**不适用于任何官方联机对局**。离线对局和人机 AI 由 Misaka_Mikoto_01 开发的闭源 MSK 模组（`BF1BOT_3779779 Pre-Alpha v0.3`）提供。启动器负责检查本机已部署的组件、管理六套开局预设、编辑玩法和呼号，并按已保存配置启动游戏。

**仓库与发行包均不提供《战地 1》游戏本体、MSK 模组的二进制文件或其他闭源模组文件。** 使用前须自行安装游戏和原版 MSK 模组。本项目源码采用 [MIT 许可证](LICENSE)，该许可证不授予分发游戏或 MSK 模组文件的权利。启动器版本见 [VERSION](VERSION)。

**AI 辅助编写声明**：本项目为 **AI 辅助编写**——由维护者负责需求规划、架构决策与实机测试，核心代码实现、逆向整理、构建与测试脚本及项目文档均在 AI 辅助下编写与迭代。

## 界面预览

在「开局预设」中选择「靶场训练」，查看场景说明，再点击「载入并预览」。

![启动器的开局预设页，左侧列出六套预设，右侧显示靶场训练的说明](assets/screenshots/presets.png)

预览窗口会列出各项参数的当前值。例如，`player_damage_taken_percent` 为 `25`，表示玩家承受的士兵伤害降至原来的 25%。双击参数即可调整，确认后点击「保存到游戏」。

![靶场训练的预设预览窗口，选中的玩家受伤比例为 25%，下方显示参数说明](assets/screenshots/preset-preview.png)

## 使用

### 可选的 AI 行为补丁

从 v1.0.0 起，发行包在 `proxy/dinput8.dll` 提供开源代理。请将启动器解压到单独目录，先确认原版 MSK 能独立运行。只使用启动器时无需替换游戏目录中的 DLL。

1. 退出游戏，打开启动器，在「概览」核对游戏目录和「AI 行为补丁」状态。点击「详情…」可查看文件身份、摘要、备份位置和历史日志。
2. 点击「安装补丁」或「更新补丁」，核对文件计划后确认。首次安装会保留 MSK 原件为 `bf1bot.dll`，由随包代理接替 `dinput8.dll`。更新只切换已识别的代理。已有代理却缺少原件时，「修复原件」可从已核对的备份或原始 MSK ZIP 找回原件。
3. 选择并保存玩法预设。启动离线游戏后，在「诊断」页核对本次补丁记录。文件安装成功只说明文件已就位。

代理管理仅支持本地 NTFS 目录。启动器核对 `bf1.exe` 和 `BF1OFFLINE.exe` 的 x64 映像格式。MSK 原件的内部名称和接口与已知样本相符、但摘要不同时，需要另行确认来源。新命名版本还需与所选原始 ZIP 根目录的 `dinput8.dll` 逐字节比对。对照一致也不能保证兼容性。遇到第三方 DLL 或文件冲突，请保留现场并核实来源。

**恢复与回退**　退出游戏后，点击「恢复原版 MSK」可解除代理，保留离线模组和玩法配置。手动放置的 `bf1bot.dll` 会保留。「代理备份…」用于回到与当前原件配对的旧代理。每次切换前，启动器把原有 DLL 压缩到游戏目录的 `.bf1bot_proxy_backups/<编号>/backup.zip`，校验压缩包和各个 DLL 的 SHA-256 后再切换。请将 ZIP 和同目录的操作记录一起保留。回退时启动器会直接读取 ZIP，也能读取旧版未压缩的备份。如果中途退出，请在「概览」点击「恢复操作」。切勿手动删除待恢复记录或备份。

### 启动与设置

打开 `build\BF1BotSrvLauncher.exe` 后，启动器优先使用已保存的有效目录，否则读取 EA app、Origin 和 Steam 的安装记录，并在候选目录中检查 `bf1.exe`。Steam 的其他游戏库也会参与检测。可点击「自动检测」重新查找，或用「选择目录」指定其他安装。两种按钮选定的路径都会保存到程序资料根目录的 `.lcl-game-directory`。目录检测只识别本机安装文件，账号授权由游戏平台处理。

点击「启动离线游戏」左侧的「账号设置」，可编辑 EA 邮箱、密码和玩家昵称。已保存的密码不会回显，留空即可保留。**游戏目录的 `config.txt` 以明文保存邮箱和密码，请勿分享该文件。** 保存账号不会创建备份。新建的玩法备份会排除这三项，旧备份可能仍含账号信息。

在「概览」检查原版游戏与离线组件。确认目录内的 `BF1OFFLINE.exe` 可以独立运行后，点击「启动离线游戏」。`--play` 使用相同的目录查找顺序，显式传入的 `--game-dir` 优先。

使用已保存目录或临时指定目录时，可直接运行：

```powershell
.\build\BF1BotSrvLauncher.exe --play
.\build\BF1BotSrvLauncher.exe --play --game-dir 'D:\Games\Battlefield 1'
```

GUI 和快捷启动共用原生启动逻辑。游戏进程创建后，启动器退出。CLI 退出码 0 表示已提交启动请求，1 表示运行错误（例如目录缺少离线程序或同目录游戏已运行），2 表示参数格式错误。

「玩法设置」可修改本机已有模组的装备禁用、AI、对局、载具、地图模式与性能设置。双击字段编辑，点击「保存到游戏」后重启对局。目录中缺少相关模组时，其专用字段不会产生玩法效果。名称页可从文本导入呼号，并写入游戏目录。

在「开局预设」选择场景，点击「载入并预览」检查或调整参数，再点「保存到游戏」。个人预设可以保存玩法、自定义呼号和行为配置。使用「导入旧版」或「导出旧版」与 v0.5.21 交换 JSON。在玩法编辑器的「行为模块」中可调整 13 个模块及其扩展，预览生成的规则差异后载入草稿。行为规则生效需要兼容的补丁代理。「恢复原版玩法」会恢复上游最早有效备份中的玩法字段；没有上游备份时，使用本启动器首次保存玩法前的设置。

部署改动前，启动器会在游戏目录的 `.bf1bot_gui_backups` 中建立带编号的备份。「配置备份…」可按编号恢复。玩法编辑器可取消同步 `config.txt`；恢复该文件时只合并已知玩法字段，保留现有账号及其他本地配置。

## Frosty Mod Manager 1.0.6.3

打开「开局预设」右侧的「资源方案」页。「选择方案」显示你的选择，「实际方案」显示启动时将加载的资源。下图中，自动匹配确认当前配置无需精英兵模组，因此使用原版资源。只用原版资源时无需安装 Frosty。

![资源方案页，自动匹配精英兵后使用原版资源，征服目标分显示默认值 1000](assets/screenshots/resources.png)

1. 在 [Frosty 1.0.6.3](https://github.com/CadeEvs/FrostyToolsuite/releases/tag/v1.0.6.3) 的 Mod Manager 中选择同一份 `bf1.exe`，导入模组、设置加载顺序，然后使用 Launch 生成方案。若 Frosty 启动了游戏，先退出游戏。
2. 回到启动器的「资源方案」页，点击「刷新方案」。这只会重新扫描和校验资源方案，保留其他页面的选择。默认的「自动匹配精英兵」读取已部署的 AI 与玩家精英兵开关，核对所需模组和版本。也可手动选择「原版资源」或已生成的方案。启动器会记住当前游戏目录上一次成功选择的方案。
3. 查看「校验状态」。若校验失败，启动器保留当前选择并暂停启动。根据提示修复后，再点「刷新方案」。如果游戏补丁版本不一致，请用当前安装重新生成方案。PostSpawn 与凡尔登出生点的指定方案还会核对所需模组组合。
4. 如需修改征服目标分，点击「设置目标分…」，输入 1 至 100000 的整数。默认值为 1000。启动器将数值保存到 `%LOCALAPPDATA%\BF1BotPatch\conquest-target.txt`。「已保存目标分」仅供导出使用，仍需在装有对应插件的 Frosty Editor 中导出胜分模组，再用 Mod Manager 应用。
5. 命令行启动默认沿用已记忆的选择。`--frosty-pack` 指定方案目录名，`--launch-profile` 接受 `auto`、`none`、`frontline`、`elite` 和 `elite-frontline`，仅对本次启动生效。

```powershell
.\build\BF1BotSrvLauncher.exe --play --game-dir 'D:\Games\Battlefield 1' --frosty-pack 'My BF1 Pack'
```

## 为什么选择 Lazarus

选择 Lazarus LCL 和 Free Pascal 的主要原因是希望启动器能兼容 **Windows 7 x64**。LCL 的 Win32 后端使用系统原生控件，Free Pascal 可直接编译出 64 位原生程序。用户无需额外安装桌面运行时即可打开启动器。当前版本在 Windows 7 上的完整功能仍待实机验证。

我们也考虑过 Rust 和 .NET 10。Rust 为 Windows 7 提供了专用的 Tier 3 编译目标，需要自行构建标准库，增加了构建和维护成本。微软未将 Windows 7 列入 .NET 10 的官方支持范围。[Rust 的 Windows 7 编译目标](https://doc.rust-lang.org/rustc/platform-support/win7-windows-gnu.html) · [.NET 10 支持的操作系统](https://github.com/dotnet/core/blob/main/release-notes/10.0/supported-os.md)

## 从源码构建

### 原生启动器

已验证 Lazarus 4.8、FPC 3.2.2、Windows x64。在 IDE 打开 [BF1Native.lpi](src/BF1Native.lpi)，或从仓库根目录执行：

```powershell
lazbuild --widgetset=win32 src/BF1Native.lpi
.\build\BF1BotSrvLauncher.exe
```

`win32` 是 Windows 原生控件后端的名称。使用 x86_64 工具链即可生成 64 位 EXE。程序从可执行文件目录或工作目录向上查找 `VERSION` 和 [assets](assets)，也接受 `--root <资料根目录>`。分发时使用 `tools/Build-Release.ps1` 生成的 ZIP，解压后保留 EXE、`VERSION` 和 `assets` 的相对位置。启动器无需 Python 或浏览器运行时。

### 编译代理 DLL（可选）

单独构建启动器无需安装 GCC。若还要编译 `dinput8.dll`，可在 PowerShell 中运行以下命令安装 WinLibs x64（POSIX 线程、UCRT 运行库）。

```powershell
winget install --id BrechtSanders.WinLibs.POSIX.UCRT -e --architecture x64
```

安装后重新打开 PowerShell，分别运行 `gcc --version`、`windres --version` 和 `objdump --version`，确认三个工具均可用。

从仓库根目录运行以下命令。构建脚本会检查 DLL 的运行库依赖和 6 个导出函数。

```powershell
New-Item -ItemType Directory -Path .\build -Force | Out-Null
.\proxy\build.ps1 -Gcc (Get-Command gcc.exe).Source -Out (Join-Path $PWD 'build\dinput8.dll')
```

[代理源码](proxy/) 来自上游 [v0.5.21](https://github.com/moom1zzziii-glitch/bf1_bot-Optimize/tree/v0.5.21/proxy)。本项目用 PowerShell 读取 [VERSION](VERSION) 和 Git 修订信息，编译 DLL 无需 Python。完整打包脚本会先编译代理，将其 SHA-256 编入启动器，再将同一份 DLL 放入 ZIP 的 `proxy/` 子目录。单独编译的启动器不提供随包代理安装和更新。测试这两个按钮时，请使用完整打包后解压的启动器并保留 `manifest.json`。

## 诊断

在「诊断」页选择一份 `runtime_<PID>.log`（默认最近一次），可读取整份对局记录，并在日志所在目录或其游戏目录核对同 PID 补丁会话。「导出」将本次选择的诊断结果保存为脱敏 ZIP。指标包括停滞时长、翻越响应、战区目标切换、部署距前线、载具补位和人机活动频率。

## 工程入口

- [主窗体](src/MainWindow.pas) 与 [LCL 窗体布局](src/MainWindow.lfm)
- [游戏启动、目录偏好和资料读取](src/LauncherCore.pas)
- [迁移技术方案与后续模块划分](docs/Lazarus迁移方案.md)
- [构建和贡献指南](CONTRIBUTING.md)

## 致谢

- **[Misaka_Mikoto_01](https://space.bilibili.com/519603070)** 开发了原版离线人机模组（`BF1BOT_3779779 Pre-Alpha v0.3`）。启动器所启动的离线对局及其人机 AI 均由该模组提供。
- 感谢 **moom1zzziii-glitch** 维护上游项目 [BF1BOT AI Patch](https://github.com/moom1zzziii-glitch/bf1_bot-Optimize)。该项目提供了离线人机 AI 行为补丁和中文参数控制台，Lazarus 启动器沿用了其中的预设说明和名称资料。
- 特别感谢 **[siilm](https://github.com/siilm)**。旧版补丁在设计人机首枪反应延迟、烟雾对人机视线的遮挡和参数控制台交互时，参考了其以 MIT 许可证发布的 [Battlefield-Director v0.1.0](https://github.com/siilm/battlefield-director/releases/tag/v0.1.0)，也参考了其中的装备资料。
- **[Faolanation](https://github.com/Faolanation)** 为旧版补丁的重生时间机制提供了实机测试和验证数据。
- **[bili-22/BF1.ServerAdminTools](https://github.com/bili-22/BF1.ServerAdminTools)** 的 `Features/Data/WeaponData.cs` 为原项目整理《战地 1》中文武器与装备目录提供了参考。
- **[Battlefield 1 Wiki](https://battlefield1-archive.fandom.com/wiki/Weapons)** 的武器资料帮助原项目核对了各兵种及 DLC 的武器条目。
- **[Frosty Toolsuite](https://github.com/CadeEvs/FrostyToolsuite)**（Frosty Editor 1.0.6.3 和 Frosty Mod Manager）为旧版补丁制作和加载征服胜分、精英兵及地图出生点等可选资源提供了工具。
- 感谢**社区贡献者与测试玩家**参与逆向分析和代码协作，记录出现问题的地图、整理复现步骤，并回传实机日志。
