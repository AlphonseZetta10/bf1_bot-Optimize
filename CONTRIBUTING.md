# 参与 BF1BOT Lazarus 重制

开发分支为 `remake/lazarus`。请在 Windows x64 下使用 Lazarus 和 FPC，先构建现有版本，再提交针对具体行为的改动。根目录 `VERSION` 提供项目发行号，窗口标题从中读取。

## 代码位置

| 文件 | 职责 |
|---|---|
| `src/BF1Native.lpr` | 解析 GUI / CLI 参数，设置 DPI、退出码和窗体生命周期 |
| `src/MainWindow.pas`、`src/MainWindow.lfm` | 原生控件、键盘焦点、页面状态与错误提示 |
| `src/LauncherCore.pas` | 资料根目录解析、用户目录偏好、目录检查、资料读取、重复启动检查与进程创建 |
| `src/GameInstallation.pas` | 从 Windows 注册表和 Steam 库清单发现安装目录，核对原版游戏文件 |
| `assets/` | 预设名称与说明、逐行名称列表，以 UTF-8 保存 |
| `docs/` | 功能边界、库对照、迁移顺序和验收依据 |

窗体事件调用共享用例。GUI 和 `--play` 均通过 `StartGame` 启动指定目录中的程序。新配置字段应同时说明数据来源、写入位置及错误行为。保持原生控件可用键盘操作，并在 125%、150%、200% 缩放下检查中文标签和点击区域。

## Windows 发行包

运行 `./tools/Build-Release.ps1 -Lazbuild 'P:/lazarus/lazbuild.exe'`（使用本机工具链路径）。脚本重新编译启动器，按固定清单生成 `build/release/BF1BotSrvLauncher-v<版本>-win-x64.zip`、逐文件 SHA-256 清单与归档 `.sha256`。包内包含许可证、使用说明与原生启动器资料。

## 本地验证

将 `lazbuild` 和 `fpc` 加入 PATH 后，从仓库根目录运行：

```powershell
lazbuild --widgetset=win32 src/BF1Native.lpi
.\tests\smoke.ps1
```

冒烟测试只在临时目录里使用自行编译的测试程序，覆盖 Steam 默认库与自定义库的目录检测、离线目录的排除、创建子进程、游戏工作目录、重复启动以及 CLI 错误码。人工检查时打开三个页签，确认预设说明和名称搜索可用，然后从其他工作目录尝试 `--root` 和含空格的路径。报告测试结果时，分别注明编译、夹具、真实游戏和双屏 HiDPI 的验证情况。

提交源码、资料和文档。构建输出位于 `build/`，个人路径保存在已忽略的偏好文件中。请勿将账号配置、许可证缓存、存档、日志、游戏二进制或本机目录提交到 Git。
