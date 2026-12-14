# BF1BOT Lite · 原版 MSK 启动器

适用于 Windows x64 的《战地 1》单机离线人机启动器。Lite 帮你找到游戏目录、检查原版 MSK 组件、管理账号和玩法设置，并直接启动 `BF1OFFLINE.exe`。

**请先安装游戏和原版 MSK 离线模组。** 发行包只包含启动器、设置说明和许可证。Lite 不安装、替换或修复任何游戏 DLL。若之前更改过游戏目录的 `dinput8.dll`，请先通过原安装工具恢复原版 MSK，再使用 Lite。

## 第一次使用

1. 将 Lite ZIP 完整解压到游戏目录以外的独立文件夹。保留 `VERSION`、`assets/settings.json` 和 `LICENSE`。
2. 运行 `BF1BotSrvLauncher.exe`。可以使用「自动检测」，也可以用「选择目录…」指定游戏文件夹。启动器将选择记录在程序目录的 `.lcl-game-directory` 中。
3. 在「概览」页确认离线启动程序和 MSK 模组符合要求。右键单击组件可在资源管理器中定位文件。
4. 按需修改「账号设置」和「玩法设置」。已有可用配置时可以直接点击「启动离线游戏」。

| 游戏目录中的文件 | Lite 如何使用 |
|---|---|
| `bf1.exe` | 用于定位和显示游戏本体 |
| `BF1OFFLINE.exe` | 检查 x64 可执行文件结构，以所在目录为工作目录启动 |
| `dinput8.dll` | 只读检查 x64 DLL 结构、六个导出接口和 MSK 内部名称 |
| `config.txt` | 读取和保存原版账号、玩家、人机及行动模式参数 |
| `MapList.txt` | 编辑已有地图轮换条目的模式 |

「符合 MSK 文件特征」代表文件结构符合预期，无法证明文件来源或保证某一版本兼容。当前识别的内部名称格式为 `dinput8_数字_v数字.dll`，例如 `dinput8_3779779_v381.dll`。若启动按钮不可用，请核对所选目录与原版模组文件，再点击「刷新」。

## 修改设置与恢复

- **账号设置**会将邮箱、密码和昵称保存到游戏目录的 `config.txt`。密码以明文保存。已有密码时留空会保留原值。账号保存不创建备份，请勿分享配置文件。
- **玩法设置**支持搜索参数，双击条目修改。点击「保存」后写入配置文件，取消会放弃本次编辑。未设置的项目沿用模组行为。地图模式修改会应用到已有的全部有效轮换条目，保留地图名、重复次数和注释。
- **配置备份**保存在游戏目录的 `.bf1bot_lite_backups`。玩法变更写入前，启动器会备份涉及的文件，并从配置备份中移除 EA 邮箱、密码及玩家昵称。恢复时只还原对应的玩法字段或地图列表，保留当前账号。Lite 单独管理自己的备份历史。

保存或恢复前请退出游戏。若文件已被其他程序改动，请重新打开设置确认最新内容。

## 命令行

在解压目录内使用 PowerShell。以下命令分别打开指定目录的主窗口、直接启动离线游戏，以及使用上次选择的目录启动。

```powershell
.\BF1BotSrvLauncher.exe --game-dir "D:\Games\Battlefield 1"
.\BF1BotSrvLauncher.exe --play --game-dir "D:\Games\Battlefield 1"
.\BF1BotSrvLauncher.exe --play
```

`--root` 可指定包含 `VERSION` 和 `assets/settings.json` 的启动器资料目录。`--play` 不向游戏附加参数，退出码 0 表示进程已启动，1 表示启动失败，2 表示命令行参数无效。

## 许可与致谢

启动器采用 [MIT 许可证](LICENSE)。感谢 [Misaka_Mikoto_01](https://space.bilibili.com/519603070) 制作原版 MSK 离线模组，感谢 [moom1zzziii-glitch](https://github.com/moom1zzziii-glitch/bf1_bot-Optimize) 的上游项目，以及参与测试的社区成员。

源码仓库的 `CONTRIBUTING.md` 说明了编译、测试和打包步骤。
