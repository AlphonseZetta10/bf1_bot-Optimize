# BF1BOT AI 补丁一键卸载还原脚本
param(
    [string]$GameDir = "",
    [switch]$NonInteractive
)

$ErrorActionPreference = "Stop"
# Use this PowerShell's built-in cmdlets even when a PowerShell 7 parent supplied its module paths.
Import-Module ([IO.Path]::Combine($PSHOME, 'Modules', 'Microsoft.PowerShell.Utility')) -Scope Local
if ([Console]::IsOutputRedirected) {
    try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
}

$PackageRoot = Split-Path -Parent $PSScriptRoot
$python = Join-Path $PackageRoot "gui\runtime\python.exe"
$operationLog = try { & (Join-Path $PSScriptRoot "operation_log.ps1") $PackageRoot "uninstall" } catch {}
if ($operationLog -isnot [scriptblock]) { $operationLog = {} }
& $operationLog "started"
trap { & $operationLog "unhandled_error" 1; break }

function Write-Info([string]$Msg) { Write-Host $Msg -ForegroundColor Cyan }
function Write-Ok([string]$Msg)   { Write-Host $Msg -ForegroundColor Green }
function Write-Warn([string]$Msg) { Write-Host $Msg -ForegroundColor Yellow }
function Write-Err([string]$Msg)  { Write-Host $Msg -ForegroundColor Red }

# Keep each entry point usable before the bundled runtime has been verified.
function Get-PatchFileSha256([string]$Path) {
    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $stream = [IO.File]::OpenRead($Path)
        try { return [BitConverter]::ToString($sha.ComputeHash($stream)).Replace("-", "") }
        finally { $stream.Dispose() }
    } finally { $sha.Dispose() }
}

function Test-OfflineHost([string]$Dir) {
    return [IO.File]::Exists((Join-Path $Dir 'BF1OFFLINE.exe')) -or [IO.File]::Exists((Join-Path $Dir 'bf1_no_drm.exe'))
}

function Get-OfflineCompatibility([string]$Dir) {
    $identity = & $python -I -B -X utf8 (Join-Path $PackageRoot "gui\compatibility.py") $Dir
    if ($LASTEXITCODE -ne 0) { throw "上游和宿主身份检查失败。" }
    return ($identity | ConvertFrom-Json)
}

function Add-CandidateDir([System.Collections.Generic.List[string]]$List, [string]$Candidate) {
    if ([string]::IsNullOrWhiteSpace($Candidate)) { return }
    $clean = $Candidate.Trim().Trim('"').TrimEnd('\', '/')
    if (-not $clean) { return }
    foreach ($existing in $List) {
        if ($existing.Equals($clean, [System.StringComparison]::OrdinalIgnoreCase)) { return }
    }
    $List.Add($clean)
}

function Find-BF1GameDir {
    param([string]$RootHint)
    $candidates = New-Object 'System.Collections.Generic.List[string]'

    Add-CandidateDir $candidates $RootHint
    Add-CandidateDir $candidates (Split-Path -Parent $RootHint)

    foreach ($regPath in @(
        "HKLM:\SOFTWARE\EA Games\Battlefield 1",
        "HKLM:\SOFTWARE\WOW6432Node\EA Games\Battlefield 1"
    )) {
        try {
            $props = Get-ItemProperty -LiteralPath $regPath -ErrorAction Stop
            if ($props."Install Dir") { Add-CandidateDir $candidates $props."Install Dir" }
        } catch {}
    }

    $steamRoots = New-Object 'System.Collections.Generic.List[string]'
    foreach ($regInfo in @(
        @{ Path = "HKCU:\Software\Valve\Steam"; Key = "SteamPath" },
        @{ Path = "HKLM:\SOFTWARE\WOW6432Node\Valve\Steam"; Key = "InstallPath" },
        @{ Path = "HKLM:\SOFTWARE\Valve\Steam"; Key = "InstallPath" }
    )) {
        try {
            $props = Get-ItemProperty -LiteralPath $regInfo.Path -ErrorAction Stop
            $val = $props.($regInfo.Key)
            if ($val) {
                $norm = ($val -replace '/', '\').TrimEnd('\')
                Add-CandidateDir $steamRoots $norm
            }
        } catch {}
    }
    foreach ($sr in $steamRoots) {
        Add-CandidateDir $candidates (Join-Path $sr "steamapps\common\Battlefield 1")
        $vdf = Join-Path $sr "steamapps\libraryfolders.vdf"
        if (Test-Path -LiteralPath $vdf -PathType Leaf) {
            try {
                $content = Get-Content -LiteralPath $vdf -Raw -Encoding UTF8
                $regexMatches = [regex]::Matches($content, '"path"\s+"([^"]+)"')
                foreach ($m in $regexMatches) {
                    $lib = ($m.Groups[1].Value -replace '\\\\', '\').TrimEnd('\')
                    Add-CandidateDir $candidates (Join-Path $lib "steamapps\common\Battlefield 1")
                }
            } catch {}
        }
    }

    foreach ($drv in @("C", "D", "E", "F", "G", "H")) {
        $root = "${drv}:\"
        if (Test-Path -LiteralPath $root) {
            Add-CandidateDir $candidates "${drv}:\SteamLibrary\steamapps\common\Battlefield 1"
            Add-CandidateDir $candidates "${drv}:\Program Files (x86)\Steam\steamapps\common\Battlefield 1"
            Add-CandidateDir $candidates "${drv}:\Program Files\EA Games\Battlefield 1"
            Add-CandidateDir $candidates "${drv}:\Program Files (x86)\Origin Games\Battlefield 1"
            Add-CandidateDir $candidates "${drv}:\Origin Games\Battlefield 1"
            Add-CandidateDir $candidates "${drv}:\EA Games\Battlefield 1"
            Add-CandidateDir $candidates "${drv}:\Games\Battlefield 1"
        }
    }

    foreach ($dir in $candidates) {
        if (Test-OfflineHost $dir) {
            return $dir
        }
    }
    return $null
}

function Select-GameDirManually {
    $owner = $null
    try {
        Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = "请选择战地1游戏目录中的 BF1OFFLINE.exe 或 bf1_no_drm.exe"
        $dlg.Filter = "离线宿主|BF1OFFLINE.exe;bf1_no_drm.exe"
        $dlg.CheckFileExists = $true
        $dlg.Multiselect = $false
        $owner = New-Object System.Windows.Forms.Form
        $owner.TopMost = $true
        if ($dlg.ShowDialog($owner) -eq [System.Windows.Forms.DialogResult]::OK) {
            return (Split-Path -Parent $dlg.FileName)
        }
    } catch {
    } finally {
        if ($owner) { $owner.Dispose() }
    }

    $typed = Read-Host "请直接粘贴游戏根目录路径（直接回车取消退出）"
    if ([string]::IsNullOrWhiteSpace($typed)) { return $null }
    return $typed.Trim().Trim('"').TrimEnd('\')
}

function Test-DirWritable([string]$Dir) {
    $probe = Join-Path $Dir (".bf1bot_write_test_" + [guid]::NewGuid().ToString("N") + ".tmp")
    try {
        [System.IO.File]::WriteAllBytes($probe, [byte[]]@(0))
        Remove-Item -LiteralPath $probe -Force -ErrorAction SilentlyContinue
        return $true
    } catch {
        return $false
    }
}

Write-Host "======================================================" -ForegroundColor Cyan
$versionFile = Join-Path $PackageRoot "VERSION"
$label = if (Test-Path -LiteralPath $versionFile -PathType Leaf) { " v" + [IO.File]::ReadAllText($versionFile).Trim() } else { "" }
Write-Host "  BF1BOT AI 补丁$label 一键卸载还原程序" -ForegroundColor Cyan
Write-Host "======================================================" -ForegroundColor Cyan
Write-Host ""

$targetDir = $null
if (-not [string]::IsNullOrWhiteSpace($GameDir)) {
    $targetDir = $GameDir.Trim().Trim('"').TrimEnd('\')
    & $operationLog "target_explicit" -Target $targetDir
} else {
    $detected = Find-BF1GameDir -RootHint $PackageRoot
    if ($NonInteractive) {
        $targetDir = $detected
        & $operationLog "target_automatic" -Target $targetDir
    } elseif ($detected) {
        Write-Info "检测到战地1离线目录：$detected"
        $ans = Read-Host "按回车确认还原此目录，或输入 N 手动选择目录"
        if ([string]::IsNullOrWhiteSpace($ans) -or $ans.Trim().Equals("Y", [System.StringComparison]::OrdinalIgnoreCase)) {
            $targetDir = $detected
            & $operationLog "target_automatic" -Target $targetDir
        } else {
            $targetDir = Select-GameDirManually
            & $operationLog "target_manual" -Target $targetDir
        }
    } else {
        Write-Warn "未自动检测到战地1游戏目录，请在弹出窗口中选择 BF1OFFLINE.exe 或 bf1_no_drm.exe..."
        $targetDir = Select-GameDirManually
        & $operationLog "target_manual" -Target $targetDir
    }
}

if ([string]::IsNullOrWhiteSpace($targetDir) -or -not (Test-Path -LiteralPath $targetDir -PathType Container)) {
    & $operationLog "target_missing" 1
    Write-Err "[取消] 未指定有效的战地1游戏目录。"
    exit 1
}

if (-not (Test-OfflineHost $targetDir)) {
    & $operationLog "executable_missing" 1
    Write-Err "[错误] 所选目录中未找到 BF1OFFLINE.exe 或 bf1_no_drm.exe：$targetDir"
    exit 1
}

if (Get-Process -Name "BF1OFFLINE","bf1_no_drm" -ErrorAction SilentlyContinue) {
    & $operationLog "game_running" 1
    Write-Err "[错误] 检测到 BF1OFFLINE.exe 或 bf1_no_drm.exe 正在运行，请先完全退出游戏后再执行还原。"
    exit 1
}

if (-not (Test-DirWritable $targetDir)) {
    & $operationLog "target_not_writable" 1
    Write-Err "[错误] 当前没有权限写入游戏目录：$targetDir"
    Write-Err "请右键点击「一键卸载还原.bat」-> 选择「以管理员身份运行」后重试。"
    exit 1
}

$targetDir = (Get-Item -LiteralPath $targetDir).FullName
$lockPath = Join-Path $targetDir ".bf1bot_install.lock"
try {
    $lock = [IO.FileStream]::new($lockPath, [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite,
        [IO.FileShare]::None, 1, [IO.FileOptions]::DeleteOnClose)
} catch {
    Write-Err "[错误] 无法锁定游戏目录，请先关闭其他安装或还原程序。"
    & $operationLog "target_lock_failed" 1
    exit 1
}
try {
    $dstBot = Join-Path $targetDir "bf1bot.dll"
    $dstProxy = Join-Path $targetDir "dinput8.dll"
    $marker = Join-Path $targetDir "bf1bot_patch_version.txt"
    $compat = Get-OfflineCompatibility $targetDir
    if ($compat.capabilities.test5_ai.available) {
        $backup = Join-Path $targetDir ("bf1bot_test5_backup_" + [Guid]::NewGuid().ToString('N'))
        [IO.Directory]::CreateDirectory($backup) | Out-Null
        if ((Get-PatchFileSha256 $dstBot) -ne $compat.bf1bot.sha256 -or
            (Get-PatchFileSha256 $dstProxy) -ne $compat.dinput8.sha256) {
            throw "测试5 入口或上游已改变。"
        }
        [IO.File]::Replace($dstBot, $dstProxy, (Join-Path $backup 'dinput8.dll'))
        if ((Get-PatchFileSha256 $dstProxy) -ne $compat.bf1bot.sha256) { throw "还原校验失败。" }
        Write-Ok "已恢复 v0.4-test5 原生入口，优化入口保存在 $backup。"
        & $operationLog "completed" 0
        exit 0
    }
    if ($compat.dinput8.kind -in @('v0.4-test4','v0.4-test5','v0.4-alpha','v0.5-alpha')) {
        Write-Ok "当前已是 $($compat.dinput8.kind) 原生入口（$($compat.state)），保留两侧原件和本地配置。"
        & $operationLog "completed" 0
        exit 0
    }
    if ($compat.hosts.'v0.3'.kind -ne 'v0.3' -or
        $compat.dinput8.kind -notin @('proxy','missing','v0.3') -or
        $compat.bf1bot.kind -notin @('v0.3','missing')) {
        throw "宿主或上游身份冲突，已停止还原。"
    }
    if ($compat.dinput8.kind -eq 'proxy' -and [IO.File]::Exists($marker)) {
        foreach ($line in Get-Content -LiteralPath $marker -Encoding UTF8) {
            if ($line -match '^\s*version\s*=\s*(\S+)') { Write-Info "[卸载] 当前安装版本：$($Matches[1])" }
        }
    }
    & $operationLog "checking_upstream"
    if ($compat.dinput8.kind -ne 'v0.3') {
        if ($compat.bf1bot.kind -ne 'v0.3') { throw "没有可安全还原的 v0.3 bf1bot.dll。" }
        & $operationLog "restoring_upstream"
        $backup = Join-Path $targetDir ("bf1bot_patch_backup_" + (Get-Date -Format "yyyyMMdd-HHmmss") + "_" + [Guid]::NewGuid().ToString("N"))
        [IO.Directory]::CreateDirectory($backup) | Out-Null
        $snapshot = @{ upstream = 'v0.3'; identities = @($compat.dinput8, $compat.bf1bot); host = $compat.hosts.'v0.3' }
        [IO.File]::WriteAllText((Join-Path $backup 'manifest.json'), (ConvertTo-Json $snapshot -Depth 4))
        [IO.File]::Copy($dstBot, (Join-Path $backup 'bf1bot.dll'))
        if ((Get-PatchFileSha256 $dstBot) -ne $compat.legacy_hash) { throw "上游已改变。" }
        if ($compat.dinput8.kind -eq 'proxy') {
            if ((Get-PatchFileSha256 $dstProxy) -ne $compat.dinput8.sha256) { throw "入口已改变。" }
            [IO.File]::Replace($dstBot, $dstProxy, (Join-Path $backup 'dinput8.dll'))
        } else {
            [IO.File]::Move($dstBot, $dstProxy)
        }
    }
    & $operationLog "verifying_restoration"
    if ((Get-PatchFileSha256 $dstProxy) -ne $compat.legacy_hash) { throw "还原后 dinput8.dll 校验失败。" }
    & $operationLog "removing_patch_files"
    $modsRoot = Join-Path $targetDir "ModData"
    foreach ($link in (Get-ChildItem -LiteralPath $targetDir -Directory -Force -Filter ".bf1bot-profile-*")) {
        if ($link.Name -cmatch '^\.bf1bot-profile-[0-9a-f]{32}$' -and $link.LinkType -eq 'Junction' -and
            [IO.Path]::GetDirectoryName([string]($link.Target | Select-Object -First 1)) -eq $modsRoot) {
            [IO.Directory]::Delete($link.FullName, $false)
        }
    }
    $managed = Join-Path $modsRoot "BF1Bot-Elite-Both-OneClick"
    $owned = Join-Path $managed ".bf1bot-oneclick"
    $mods = Join-Path $managed "Patch\mods.json"
    if ([IO.File]::Exists($owned) -and [IO.File]::Exists($mods) -and
        (@(Get-Content -LiteralPath $mods -Raw -Encoding UTF8 | ConvertFrom-Json).name -join '|') -ceq 'BF1 Bot Elite Deployment|BF1 Player Elite Menu' -and
        -not (([IO.File]::GetAttributes($modsRoot) -bor [IO.File]::GetAttributes($managed)) -band [IO.FileAttributes]::ReparsePoint) -and
        [IO.File]::ReadAllText($owned) -ceq "BF1Bot-Elite-Both-OneClick") {
        $archive = Join-Path $targetDir ("bf1bot_elite_backup_" + [Guid]::NewGuid().ToString("N"))
        [IO.Directory]::Move($managed, $archive)
        Write-Info "已停用一键精英兵，保留备份：$archive"
    }
    foreach ($name in @("bf1bot_patches.txt", "bf1bot_spot.ini", "bf1bot_tweaks.ini", "bf1bot_patch.log", "bf1bot_patch_version.txt")) {
        [IO.File]::Delete((Join-Path $targetDir $name))
    }
    Write-Ok "[还原成功] 游戏目录已恢复原版 BF1BOT v0.3 模组：$targetDir"
} catch {
    Write-Err "[错误] $($_.Exception.Message)"
    & $operationLog "uninstall_failed" 1
    exit 1
} finally {
    $lock.Dispose()
}
& $operationLog "completed" 0
exit 0
