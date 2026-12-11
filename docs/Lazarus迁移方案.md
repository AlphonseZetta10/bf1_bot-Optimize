# Lazarus 原生化方案

## 当前实现与验收范围

本分支面向 Windows x64，版本来自 [VERSION](../VERSION)。游戏目录识别已完成，包括手选与偏好恢复、EA／Origin 安装记录、Steam 默认和自定义库、原版文件检查。已支持 Frosty Mod Manager 1.0.6.3 生成的 BF1 方案。界面和快捷启动共用方案校验，选择方案时通过 `-dataPath` 指向对应目录。默认使用原版资源。

| 模块 | 已交付行为 | 代码与数据 |
|---|---|---|
| 安装与启动 | 检测并保存本地安装目录，GUI／CLI 使用同一启动入口，校验同路径进程和工作目录 | [GameInstallation](../src/GameInstallation.pas)、[LauncherCore](../src/LauncherCore.pas) |
| 概览与组件状态 | 显示组件缺失、空文件、EXE／DLL 架构及类型。最近一段代理会话单独报告 PID、版本、应用、跳过、失败与还原；这些记录描述历史运行 | [InstallationReport](../src/InstallationReport.pas) |
| 玩法编辑 | 按字段或说明搜索，编辑对局、标记、AI、载具和性能参数。中文目录包含 150 个武器与 38 个道具／手雷 ID，也可输入自定义 ID | [GameplayEditor](../src/GameplayEditor.pas)、[字段定义](../assets/settings.json) |
| 开局预设 | 六套完整场景载入独立草稿，预览后保存。个人场景可从已部署配置或草稿创建、载入及删除。恢复原版场景优先读取旧版最早的有效备份 | [ScenarioStore](../src/ScenarioStore.pas)、[场景](../assets/presets.json)、[固定规则表](../assets/profiles) |
| 名称库 | 浏览、搜索、导入 UTF-8／GBK、校验、去重并写回当前游戏目录的呼号名单 | [BotNames](../src/BotNames.pas) |
| 诊断 | 从补丁会话、对局遥测和操作记录提取摘要，导出脱敏 ZIP。报告按事件计数，保留的会话与文件范围显示在界面中 | [DiagnosticExport](../src/DiagnosticExport.pas) |
| 更新与发行 | 本地包核验、在线检查与安装、文件占用回滚和中断恢复。发行脚本生成限定内容的 ZIP、逐文件清单和旁置 SHA-256 | [发布工具](../tools)、[升级验收](../tests/Test-Release.ps1) |

配置的直接消费者仍是已安装的原版离线模组和相容的补丁。启动器负责管理文本文件与固定场景资料。可执行代理、MSK 模组本体、动态规则编译和原版模组安装由外部工具负责。Frosty 资源的生成与更新由 Mod Manager 负责。新版启动器使用 Windows PowerShell 进行更新，日常使用无需 Python 或浏览器。

## 库的对应关系

| 原技术或职责 | 当前实现 | 数据与失败处理 |
|---|---|---|
| 浏览器 DOM、HTTP 路由与前端状态 | Lazarus LCL Forms、StdCtrls、ComCtrls、CheckLst、Dialogs | 窗体直接操作内存草稿，取消预览不会应用配置。 |
| Python 配置模型、JSON 预设 | FPC fpjson、jsonparser、GameSettings | 类型、范围、原版默认值、目录 ID 和字段描述取自 settings.json。 |
| 配置文件解析和定向回写 | [SettingsDocuments](../src/SettingsDocuments.pas)、[LocalFiles](../src/LocalFiles.pas) | 保留行尾、注释和独立的账号段落；UTF-16 保留字节序。提交前检查外部修改，写入失败时回退同批已替换的文件。 |
| 目录探测与进程控制 | Windows 注册表、RegExpr、TProcess、互斥体与进程快照 | 命令行显式路径优先，保存位置失效时进行探测。 |
| 名单解析与文本搜索 | TStringList、LazUTF8、Windows 编码转换 | 单个呼号上限为 23 个 UTF-8 字节，去重后最多 255 个。 |
| 日志匹配与 ZIP 导出 | RegExpr、TFileStream、TZipper | 限量读取日志；报告仅保留允许的字段和聚合结果。 |
| HTTP、压缩归档与摘要 | Windows PowerShell、.NET ZipArchive、SHA-256 | 在线更新使用本项目的 Release 元数据，核对归档、产品、版本、条目与内部清单后写入。 |
| 单元与集成测试 | FPC 夹具、LCL 窗体测试与 PowerShell 发行测试 | 验收命令见 [贡献指南](../CONTRIBUTING.md)。完整对局与双屏 HiDPI 需要另外进行实机验证。 |

## 初版规划留档

以下保留初版设想，用于与后续扩展比较。当前实现、命名和交付状态以上述表格为准。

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
