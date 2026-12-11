# Lazarus 原生化方案

## 当前实现

**游戏目录识别已完成。** 验收范围为手选、保存和恢复有效目录、EA／Origin 安装记录、Steam 默认及自定义游戏库和原版程序检查。

本分支以 Windows x64、Free Pascal 和 Lazarus LCL 维护独立的启动器。窗口和快捷启动共用同一份资料和启动函数。构建及分发方式见 [README](../README.md)。历史实现保留在 main；此文档区分当前实现和计划迁移的功能。

| 模块 | 当前入口 | 已实现行为 |
|---|---|---|
| 程序入口 | [BF1Native.lpr](../src/BF1Native.lpr) | 分派 GUI 和 --play、处理错误码、从 VERSION 设置标题、启用 LCL 缩放。 |
| 桌面窗口 | [MainWindow.pas](../src/MainWindow.pas)、[窗体布局](../src/MainWindow.lfm) | 原生目录选择器、组件状态、预设说明、名称搜索、启动操作。 |
| 运行与资料 | [LauncherCore.pas](../src/LauncherCore.pas) | 定位资料根目录、原子替换便携目录偏好、读取资料、检查同一路径的现有进程，直接创建游戏进程。 |
| 数据 | [assets](../assets) | 保留新界面使用的六个预设名称与说明、64 个备用名称。选择预设可查看说明。 |

启动时在短时互斥区内检查目标进程，给子进程设置游戏工作目录并请求 Windows 启动 BF1OFFLINE.exe。成功即释放句柄、退出助手。原生启动使用游戏目录内现有配置和默认资源；需要额外资源方案的游戏安装应在对应启动入口运行。0.6.1 的职责是启动已部署的游戏和浏览资料。配置部署、回滚、自定义 Frosty 方案、更新和实机许可处理均在当前功能范围之外。

**高级启动与 Frosty 暂缓。** 本轮继续使用基础启动，资源方案发现与选择、Frosty 参数及依赖高级启动参数的功能留待后续。

## 库的对应关系

下表记录原技术选项、对应的原生接口和迁移状态，供后续新增模块时参考。

| 原技术 | Lazarus / FPC / Windows 接口 | 交付边界 |
|---|---|---|
| HTML/CSS、DOM、浏览器窗口 | Forms、Controls、StdCtrls、ComCtrls、Dialogs | 已用标准标题栏、标签页、列表、编辑框、状态栏及目录选择器实现。 |
| HTTP 路由、fetch、UI 状态轮询 | 有类型的 Pascal 函数和窗体事件 | 当前三个页面在本进程内读数据。耗时部署等未来用例宜用 TThread 和 Queue 更新 UI。 |
| Python 子进程、PowerShell 启动助手 | Process.TProcess、Windows 互斥体、JwaTlHelp32、QueryFullProcessImageNameW | 已实现直接启动、工作目录、并发请求与重复进程检查；程序启动成功并不等于游戏已进地图。 |
| pathlib、目录探测、tempfile | SysUtils、Classes.TStringList/TFileStream、MoveFileExW | 已实现显式目录选择、便携偏好、临时写入及替换。[GameInstallation.pas](../src/GameInstallation.pas) 读取 EA／Origin 和 Steam 安装记录及 Steam 库清单，并检查候选目录中的 `bf1.exe`。 |
| JSON、记录、列表 | fpjson、jsonparser、record、动态数组 | 已用于预设目录。计划中的设置模型须分别表示未设置、false 和 0，保留未知字段。 |
| 名称文本与过滤 | TStringList、TListBox | 已支持随包名单浏览、搜索和计数。用户导入、校验、去重及写回属于后续编辑功能。 |
| configparser、私有 INI 解析 | IniFiles 或带字节保留的 GameDocument | 对自有 INI 可使用 TIniFile；对游戏配置需保留 BOM、UTF-16 的字节序、行尾、注释和未知字节。 |
| zipfile、hashlib | Zipper.TUnZipper、Windows CNG SHA-256、TFileStream | 拟用于归档检查、逐文件校验和回滚。先校验再写入目标。 |
| urllib、镜像、TLS | WinHTTP、URIParser、后台线程 | 拟用于更新服务；保留证书检查、超时、通道和可信摘要。 |
| struct、二进制格式 | TStream、固定宽度整数、显式字节序 | 拟用于合法资源格式的只读检查。 |
| logging、deque、contextvars、统计 | 有界队列、DateUtils、Math、自有操作上下文与日志轮转 | 拟用于脱敏诊断，按启动、部署和游戏错误区分来源。 |
| unittest、网页端测试 | 原生 CLI 夹具、FPCUnit、Windows 窗口检查 | 已有独立的 [启动冒烟测试](../tests/smoke.ps1)。后续增加配置往返、失败回滚和 HiDPI 验收。 |

## 目标模块与依赖

窗体及 CLI 调用应用用例，应用用例使用领域模型和文件、进程等适配器。游戏目录和应用资料目录分别传入。以下是扩展到完整编辑器时的拆分设计，当前实现以本页第一张表为准。

| 最终 Pascal 单元 | 公开函数或方法 | 输入、结果与职责 |
|---|---|---|
| `LauncherApp`、`MainWindow`、各功能 Frame | `RunGui`、`RunPlay`、`RefreshState`、`RenderPreview` | 接收用户意图，维护页面草稿、忙碌状态、可操作按钮与提示。 |
| `LauncherTypes`、`ConfigSchema` | `DefaultConfig`、`NormalizeConfig`、`ValidateConfig` | 定义 `TGameConfig`、`TConfigSource`、`TLaunchProfile`、字段级错误；所有 UI、预设和部署共享一个 schema。 |
| `ProjectPaths`、`UserState` | `ResolveRoot`、`DetectGameDirs`、`LoadState`、`SaveState` | 识别源码 `patches/` 与发行 `files/`；目录选择和方案随项目持久化，加载损坏状态时给出可恢复提示。 |
| `Catalogs`、`PresetStore` | `LoadEquipment`、`ReadNamePool`、`ListPresets`、`LoadPreset`、`SaveUserPreset` | 随包资源只读，个人预设写入 `gui/presets/user`；名称校验继续使用既有长度、字符和数量约束。 |
| `GameConfigIO`、`GameDocument` | `LoadConfig(Source)`、`ReadAllowedFields`、`PatchAllowedFields` | 把文件映射为领域模型，保留原始字节供回写。姓名、邮箱、密码和私有段落不进入通用日志或预览。 |
| `PreviewService`、`DeployService` | `BuildPreview(Draft)`、`PlanDeployment(Preview, Options)`、`ApplyDeployment(Plan)` | 返回文件变更与诊断；执行前复核路径、输入版本、草稿与预览对应性。基线数据和规则产物在一致性验证前继续交给既有引擎。 |
| `BackupStore`、`FileTransaction` | `EnsureVanillaSnapshot`、`ListBackups`、`RestoreBackup`、`Commit` | 管理原版快照、每次部署的清单和恢复。每个目标文件定义创建、替换或还原语义，保留失败明细。 |
| `ProfileService`、`LaunchService` | `InspectProfile`、`BuildLaunchRequest`、`TryLaunch` | 从配置和 ModData 生成可验证的启动计划，工作目录取游戏目录。验证现有进程和目录互斥；返回结构化阶段、退出码和错误来源。 |
| `Diagnostics`、`UpdateService` | `AnalyzeRuntimeLog`、`ExportReport`、`CheckRelease`、`StageUpdate` | 日志读写、脱敏导出、版本和归档操作；校验和安装分两步执行。 |
| `WinProcess`、`WinHttpClient`、`ArchiveIO`、`FileDigest` | `Spawn`、`DownloadTo`、`InspectArchive`、`Sha256File` | 封装外部依赖，统一资源释放。测试可传入临时目录或模拟进程，不依赖真实 EA 账号。 |

## 完整版界面如何承接现有操作

原生首屏保留目录、组件状态与启动按钮。第二阶段起用“设置”“部署与备份”“日志”承担原网页的复杂操作，窗口标题栏、对话框和键盘行为沿用系统习惯。

| 用户动作 | 控件与交互 | 状态反馈 |
|---|---|---|
| 调整装备或玩法 | 左侧分类树，上方搜索，右侧编辑区。布尔覆盖用三态复选框，初始人数允许 0–255 或“沿用游戏设置”。 | 更改后标记未保存，切分类保留草稿；校验失败聚焦到首个错误字段。 |
| 切换预设 | 列表展示内置/自定义与说明；显式“载入到草稿”。 | 预览区列出与当前草稿的差异，部署另由独立按钮触发。 |
| 审核并部署 | 源选择框区分仓库、游戏、发行默认和回退基线；按文件显示预览，明确可选的 config.txt 同步。 | 哈希或目标路径改变时旧预览失效；完成后列出备份编号与写入结果。 |
| 选择启动资源 | 下拉框按目录展示自动、原资源和有效 Frosty 方案，显示缺少的资源。 | 同一目录的重复请求只保留一个，给出可操作的启动失败原因。 |
| 回滚与诊断 | 用列表选择备份，先看恢复范围；日志按操作、阶段、级别筛选。 | 恢复完成后重新扫描。诊断导出调用统一脱敏器，导出目的地由用户选择。 |

## 实施顺序与验收

1. **原生启动与资料浏览**已交付。验证参数、中文和带空格路径、工作目录、重复启动、缺失程序及退出码。
2. **编辑与预览**先建立配置模型和版本化样例，再增加装备、玩法和用户预设编辑。每个样例比较读取、规范化和预览结果。
3. **部署与回滚**实现预览、备份、逐文件提交与恢复。夹具应包含首次创建、只读目标、并发写、部署中断及凭据字段保留。
4. **可选资源与诊断**按需要增加目录发现和资源方案验证、日志脱敏与导出。最后再考虑更新与发行自动化。

构建后应在原生 Windows 窗口中验证键盘导航、125%/150%/200% 缩放和跨屏移动。夹具测试覆盖进程启动链，完整对局效果另需实际游戏验证。
