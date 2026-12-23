# BF1BOT Lite · MSK 离线启动器

Lite 1.5.2 适用于 Windows x64 上的《战地 1》5161504 和 MSK ALPHA v0.5、v0.5.1，兼容 v0.4 配置。启动器可检查游戏文件、编辑昵称及玩法设置、启动离线游戏、单独开服或连接已有服务器。发行包不包含游戏或模组。

## MSK 版本兼容性

MSK v0.5.1 随包的 `_说明.txt` 标题仍写着 v0.5，最新更新记录为 v0.5.1。Lite 1.5.1 已能识别该版本，1.5.2 沿用相同的启动和设置逻辑。已验证手动开服、本机直连和管理面板访问。

如果你的 v0.5 在 Lite 1.4.0 中显示「模组文件格式不符」，请更新到 Lite 1.5.0 或更高版本。MSK v0.4、v0.5 和 v0.5.1 均使用 `bf1_no_drm.exe` 启动。

**升级前请单独备份游戏存档。** MSK v0.5 随包的 `_说明.txt` 明确提示不兼容上一版存档。Lite 的配置备份不包含存档。请使用同一版本的完整模组文件，避免混用 v0.4 和 v0.5 的 DLL。

## 快速开始

1. 将 ZIP 完整解压到游戏目录之外，保留同目录下的 `VERSION` 和 `LICENSE`。
2. 运行 `BF1BotSrvLauncher.exe`，在「概览」确认游戏目录。若自动检测选错了副本，请点击「选择目录…」指定新版 MSK 所在的游戏目录。
3. 确认 `bf1_no_drm.exe` 显示「已找到（64 位）」，`dinput8.dll` 显示「符合 MSK 文件特征」。右键单击文件可查看所在位置。更换文件后点击「刷新」。
4. 点击「修改昵称…」更改显示名称，或打开「玩法设置…」调整对局参数。点击「保存」后再启动离线游戏。沿用当前设置时可以直接启动。

## 服务器

**只想自己玩**时，仍可点击「启动离线游戏」。勾选「使用独立服务器模式」后，MSK 会在进入本地对局时自动开服。无需先手动开服。

**单独开服**时，打开「服务器」页，点击「启动无头服务器」。Lite 会留在当前页面。等 MSK 服务器窗口显示端口后，可点击「打开管理面板」访问[本机面板](http://127.0.0.1:10721/)。手动开启的服务器会在关闭 Lite 或退出客户端后继续运行。停服时可在服务器控制台按 Ctrl+C。点击「刷新」可重新检测当前目录的进程。

**加入已有服务器**时，在「服务器」页填写地址并点击「连接服务器」，也可在地址框按回车。同机加入手动开的服务器可直接使用 `127.0.0.1:25200`。连接其他机器请填服务器的 IPv4 地址，例如 `192.168.1.20:25200`。省略端口时使用 `25200`，自定义端口范围为 1–65535。

同一游戏目录可同时运行一个服务器和一个客户端。开服和连接都不会改写 `UseDedicatedServer`。在本机 MSK v0.5 亚眠征服测试中，配置为 `Count=41` 时，自动开服加入了 41 个 Bot，手动开服加入了 32 个。手动服的实际人数请以服务器状态为准。

## 编辑 MSK 设置

**修改前请退出游戏客户端和独立服务器。** 启动器只写入 `config.txt` 中改动过的字段。取消编辑会放弃本次修改。如果文件已被其他程序改动，请重新打开设置窗口。无需填写 EA 邮箱或密码。

| 设置 | 配置字段 | 用法 |
|---|---|---|
| 玩家昵称 | `Player.Name` | 在「修改昵称…」中输入非空昵称 |
| 人机数量 | `Bots.Count` | 在「玩法设置…」中输入 0–255，例如 35 |
| 默认匹配模式 | `Match.Mode` | 选择常用代码或手动输入模组支持的代码，例如征服为 `Conquest0` |
| 使用独立服务器模式 | `Match.UseDedicatedServer` | v0.5 新增。勾选写入 `1`，取消勾选写入 `0` |
| 人机刺刀冲锋 | `Bots.BayonetCharge` | 切换是否允许人机使用刺刀冲锋 |
| 解锁全部装备 | `Player.UnlockAll` | 关闭后使用等级解锁 |
| 服务器刷新率 | `Network.Enable60Hz` | 开启为 60 Hz，关闭为 30 Hz |
| 手动地面路线 | `Bots.ManualGroundRoute` | 模组作者建议保留原值 |

**旧版配置**含有 `Progression.XPPerRank` 或 `Progression.MaxRank` 时，Lite 会显示「每级经验」和「等级上限」，两项均接受非负整数。使用 v0.5 随附配置时这两项自动隐藏，不会写入旧字段。

若进图后没有人机，可按模组说明在游戏聊天栏输入 `!setbot 35`，将 `35` 换成所需数量。

灰色复选框表示字段缺失或值无法识别。保持原样即可保留原配置。玩法设置有变化时，启动器会先在游戏目录的 `.bf1bot_lite_backups` 下备份原配置，并从备份中移除昵称和旧版 EA 登录字段。单独更改昵称不会创建备份。

本版无需 `MapList.txt`。启动器只读检查游戏程序和 DLL 的文件结构，无法验证来源或确保游戏可以正常运行。

## 命令行

在启动器解压目录中打开 PowerShell。将示例路径替换为自己的游戏目录。

```powershell
# 打开主窗口，临时指定游戏目录
.\BF1BotSrvLauncher.exe --game-dir "D:\Games\Battlefield 1"

# 跳过主窗口，直接启动指定目录中的离线游戏
.\BF1BotSrvLauncher.exe --play --game-dir "D:\Games\Battlefield 1"

# 使用上次保存的游戏目录，目录失效时尝试自动检测
.\BF1BotSrvLauncher.exe --play

# 单独启动无头服务器
.\BF1BotSrvLauncher.exe --server

# 连接已启动的服务器
.\BF1BotSrvLauncher.exe --join 127.0.0.1:25200
```

点击「选择目录…」或「自动检测」成功后，启动器会将游戏路径保存到 `.lcl-game-directory`，默认位于启动器所在目录。`--game-dir` 只对本次运行生效。`--root` 用于指定包含 `VERSION` 和 `LICENSE` 的启动器资料目录。

每次只能指定一种启动方式。组件检查通过后，Lite 在游戏目录中启动 `bf1_no_drm.exe`。`--play` 不附加参数，`--server` 传入 `-server`，`--join` 传入 `-Client.ServerIp 地址:端口`。退出码 `0` 表示已创建进程，服务器就绪和连接结果需在 MSK 中确认。`1` 表示组件检查失败、进程冲突或启动失败，`2` 表示参数无效。

## 从源码构建

使用 `lite` 分支源码，安装 Lazarus 4.8 和 Free Pascal 3.2.2（x86_64）。将 `lazbuild.exe` 和 `fpc.exe` 所在目录加入 PATH，然后在仓库根目录运行以下 PowerShell 命令。

```powershell
lazbuild --build-all --widgetset=win32 src/BF1Native.lpi
.\build\lite\BF1BotSrvLauncher.exe
```

需要生成可分发的 ZIP 时，运行打包和校验脚本。

```powershell
$package = .\tools\Build-Release.ps1
.\tests\Test-Release.ps1 -Package $package
```

ZIP 和对应的 `.sha256` 文件位于 `build/lite/release/`。源码仓库的 `CONTRIBUTING.md` 记录了模拟启动、昵称保存和原生窗体测试的运行方法。

## 许可与致谢

启动器采用 [MIT 许可证](LICENSE)。感谢 [Misaka_Mikoto_01](https://space.bilibili.com/519603070) 制作原版 MSK 离线模组，感谢 [moom1zzziii-glitch](https://github.com/moom1zzziii-glitch/bf1_bot-Optimize) 的上游项目，以及参与测试的社区成员。
