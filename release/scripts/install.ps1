# BF1BOT AI 补丁一键安装脚本
param(
    [string]$GameDir = "",
    [switch]$NonInteractive,
    [switch]$Elite,
    [switch]$DetectOnly,
    [switch]$Test5AI,
    [string]$Test5Original,
    [string]$AlphaOriginal,
    [ValidateRange(0,100000)][int]$ConquestTargetScore
)

$ErrorActionPreference = "Stop"
# Use this PowerShell's built-in cmdlets even when a PowerShell 7 parent supplied its module paths.
Import-Module ([IO.Path]::Combine($PSHOME, 'Modules', 'Microsoft.PowerShell.Utility')) -Scope Local
if ([Console]::IsOutputRedirected) {
    try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}
}

$PackageRoot = Split-Path -Parent $PSScriptRoot
$operationLog = try { & (Join-Path $PSScriptRoot "operation_log.ps1") $PackageRoot "install" } catch {}
if ($operationLog -isnot [scriptblock]) { $operationLog = {} }
& $operationLog "started"
trap { & $operationLog "unhandled_error" 1; break }
$FilesDir    = Join-Path $PackageRoot "files"
$SrcProxy    = Join-Path $FilesDir "dinput8.dll"
$SrcPatches  = Join-Path $FilesDir "bf1bot_patches.txt"
$SrcSpotIni  = Join-Path $FilesDir "bf1bot_spot.ini"
$SrcTweaks   = Join-Path $FilesDir "bf1bot_tweaks.ini"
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
    $original = @()
    if ($AlphaOriginal) { $original += $AlphaOriginal }
    $identity = & $python -I -B -X utf8 (Join-Path $PackageRoot "gui\compatibility.py") $Dir @original
    if ($LASTEXITCODE -ne 0) { throw "上游和宿主身份检查失败。" }
    return ($identity | ConvertFrom-Json)
}

function Get-BackupItem([string]$Path, [switch]$Directory) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($item -and $item.PSIsContainer -eq $Directory.IsPresent -and
        -not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -and -not $item.LinkType) {
        return $item
    }
}

function Find-OriginalBf1BotBackup([string]$Dir) {
    if (-not (Get-BackupItem $Dir -Directory)) { return }
    $vanilla = Join-Path $Dir "bf1bot_vanilla_backup"
    $snapshots = @($vanilla)
    $snapshots += @(Get-ChildItem -LiteralPath $Dir -Directory -Filter "bf1bot_patch_backup_*" -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -cmatch '^bf1bot_patch_backup_[0-9]{8}-[0-9]{6}_[0-9A-Fa-f]{32}\z' } |
        Sort-Object Name -Descending | ForEach-Object { $_.FullName })
    $guiRoot = Get-BackupItem (Join-Path $Dir ".bf1bot_gui_backups") -Directory
    if ($guiRoot) {
        $snapshots += @(Get-ChildItem -LiteralPath $guiRoot.FullName -Directory -Force -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -cmatch '^[0-9]{8}_[0-9]{6}(?:_[0-9]{3,})?\z' } |
            Sort-Object Name -Descending | ForEach-Object { $_.FullName })
    }
    foreach ($snapshot in $snapshots) {
        if (-not (Get-BackupItem $snapshot -Directory)) { continue }
        $names = @("dinput8.dll")
        if ($snapshot -eq $vanilla) { $names += "bf1bot.dll" }
        elseif ([IO.Path]::GetDirectoryName($snapshot) -eq $Dir) { $names += "dinput8.dll.orig_dup" }
        foreach ($name in $names) {
            $item = Get-BackupItem (Join-Path $snapshot $name)
            if (-not $item -or $item.Length -ne 7498780) { continue }
            try {
                # Keep the verified bytes so a later change to the backup cannot change what is installed.
                $bytes = [IO.File]::ReadAllBytes($item.FullName)
                $sha = [Security.Cryptography.SHA256]::Create()
                try { $digest = [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace("-", "") }
                finally { $sha.Dispose() }
                if ($digest -eq $BackupOriginalSha256) {
                    return [PSCustomObject]@{ Path = $item.FullName; Bytes = $bytes }
                }
            } catch { continue }
        }
    }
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

    # 1. 解压包自身与上级目录（适配直接解压在游戏目录内的场景）
    Add-CandidateDir $candidates $RootHint
    Add-CandidateDir $candidates (Split-Path -Parent $RootHint)

    # 2. EA / Origin 注册表（EA App 与 Origin 两套键名都试）
    foreach ($regPath in @(
        "HKLM:\SOFTWARE\EA Games\Battlefield 1",
        "HKLM:\SOFTWARE\WOW6432Node\EA Games\Battlefield 1",
        "HKCU:\SOFTWARE\EA Games\Battlefield 1",
        "HKLM:\SOFTWARE\Origin Games\Battlefield 1",
        "HKLM:\SOFTWARE\WOW6432Node\Origin Games\Battlefield 1",
        "HKCU:\SOFTWARE\Origin Games\Battlefield 1"
    )) {
        try {
            $props = Get-ItemProperty -LiteralPath $regPath -ErrorAction Stop
            foreach ($key in @("Install Dir", "InstallDir", "InstallLocation")) {
                if ($props.$key) { Add-CandidateDir $candidates $props.$key }
            }
        } catch {}
    }

    # 2b. 卸载记录里的安装位置：大部分非标准安装（含绿色版解压后注册过卸载项的）都能在这里找到
    foreach ($un in @(
        "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*",
        "HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*"
    )) {
        try {
            foreach ($entry in Get-ItemProperty -Path $un -ErrorAction SilentlyContinue) {
                if ($entry.DisplayName -match "Battlefield\s*1" -and $entry.InstallLocation) {
                    Add-CandidateDir $candidates $entry.InstallLocation
                }
            }
        } catch {}
    }

    # 3. Steam 注册表与 libraryfolders.vdf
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

    # 4. 每个固定/移动磁盘的常见位置（不再只限 C-H）
    $drives = @()
    try {
        foreach ($d in [System.IO.DriveInfo]::GetDrives()) {
            if ($d.IsReady -and ($d.DriveType -eq [System.IO.DriveType]::Fixed -or $d.DriveType -eq [System.IO.DriveType]::Removable)) {
                $drives += $d.Name.TrimEnd("\")
            }
        }
    } catch {}
    $subDirs = @(
        "SteamLibrary\steamapps\common\Battlefield 1",
        "Steam\steamapps\common\Battlefield 1",
        "Program Files (x86)\Steam\steamapps\common\Battlefield 1",
        "Program Files\Steam\steamapps\common\Battlefield 1",
        "Program Files\EA Games\Battlefield 1",
        "Program Files (x86)\EA Games\Battlefield 1",
        "Program Files (x86)\Origin Games\Battlefield 1",
        "Program Files\Origin Games\Battlefield 1",
        "Origin Games\Battlefield 1",
        "EA Games\Battlefield 1",
        "Games\Battlefield 1",
        "Games\BF1",
        "Battlefield 1",
        "BF1"
    )
    foreach ($drv in $drives) {
        foreach ($sub in $subDirs) { Add-CandidateDir $candidates (Join-Path $drv $sub) }
    }

    # A leftover BF1OFFLINE.exe can appear earlier than the actual test 5 install.
    $fallback = $null
    $repair = $null
    $ready = $null
    $alphaRepair = $null
    foreach ($dir in $candidates) {
        if (-not (Test-OfflineHost $dir)) { continue }
        if ($DetectOnly) { return $dir }
        if (-not $fallback) { $fallback = $dir }
        if (-not [IO.File]::Exists((Join-Path $dir 'bf1_no_drm.exe'))) { continue }
        $info = Get-OfflineCompatibility $dir
        if ($info.alpha_assets) {
            if ($info.dinput8.kind -eq $info.alpha_version) { return $dir }
            if (-not $alphaRepair) { $alphaRepair = $dir }
        } elseif ($info.test5_assets) {
            if ($info.dinput8.kind -eq 'v0.4-test5' -or $info.capabilities.test5_ai.available) {
                if ($dir -eq $RootHint -or $dir -eq (Split-Path -Parent $RootHint)) { return $dir }
                if (-not $ready) { $ready = $dir }
            }
            if (-not $repair -or $info.bf1bot.kind -eq 'v0.4-test5') { $repair = $dir }
        }
    }

    if ($alphaRepair) { return $alphaRepair }
    if ($ready) { return $ready }
    if ($repair) { return $repair }

    # A shallow search must not turn an extracted MSK download into a game installation.
    foreach ($drv in $drives) {
        $hits = Get-ChildItem -LiteralPath ($drv + '\') -Include "BF1OFFLINE.exe","bf1_no_drm.exe" -File -Recurse -Depth 3 -ErrorAction SilentlyContinue
        foreach ($hit in $hits) {
            $dir = $hit.DirectoryName
            if ($candidates.Contains($dir) -or -not [IO.File]::Exists((Join-Path $dir 'bf1.exe'))) { continue }
            if (-not $fallback) { $fallback = $dir }
            if ($DetectOnly -or $hit.Name -ne 'bf1_no_drm.exe') { continue }
            $info = Get-OfflineCompatibility $dir
            if ($info.alpha_assets) { return $dir }
            if ($info.test5_assets) {
                if ($info.dinput8.kind -eq 'v0.4-test5' -or $info.capabilities.test5_ai.available) { return $dir }
                if (-not $repair) { $repair = $dir }
            }
        }
    }
    if ($repair) { return $repair }
    return $fallback
}

if ($DetectOnly) {
    $detected = Find-BF1GameDir -RootHint $PackageRoot
    if ($detected) { & $operationLog "detect_found" 0 -Target $detected }
    else { & $operationLog "detect_missing" 0 }
    $detected
    return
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

function Find-OriginalEntry([string]$Dir, [string]$Expected, [string]$Build, [string]$Original) {
    # Search only for a byte-identical original. Never run a candidate or infer its version from its name.
    $sources = [Collections.Generic.List[string]]::new()
    if ($Original) {
        $sources.Add($Original)
    } else {
        foreach ($file in (Get-ChildItem -LiteralPath $Dir -File -Filter 'dinput8*' -Force)) {
            if ($file.Name -ne 'dinput8.dll') { $sources.Add($file.FullName) }
        }
        $roots = @($Dir, $PackageRoot, (Split-Path -Parent $PackageRoot), (Join-Path $env:USERPROFILE 'Downloads'))
        foreach ($root in ($roots | Select-Object -Unique)) {
            if (-not (Get-BackupItem $root -Directory)) { continue }
            $sources.Add((Join-Path $root 'dinput8.dll'))
            foreach ($folder in (Get-ChildItem -LiteralPath $root -Directory -Filter 'BF1BOT*')) {
                if ($folder.Name -notmatch '^BF1BOT_(5161504|test5_backup_|vanilla_backup)' -or
                    -not (Get-BackupItem $folder.FullName -Directory)) { continue }
                $sources.Add((Join-Path $folder.FullName 'dinput8.dll'))
                $sources.Add((Join-Path $folder.FullName 'bf1bot.dll'))
            }
        }
    }
    foreach ($path in $sources) {
        $candidate = Get-BackupItem $path
        if ($candidate -and $candidate.Length -le 32MB -and (Get-PatchFileSha256 $candidate.FullName) -eq $Expected) {
            return $candidate.FullName
        }
    }
    if ($NonInteractive -or $Original) {
        throw "缺少可验证的 $Build 原版 dinput8.dll。请从 MSK $Build 原包完整解压，再双击一键安装。所需 SHA-256 为 $Expected"
    }
    Write-Info "已验证 $Build 宿主和导航资源。请在弹窗中选中解压后的 MSK $Build 原包里的 dinput8.dll。"
    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.OpenFileDialog
    try {
        $dialog.Title = "请选择 MSK $Build 原包中的 dinput8.dll，不要选优化补丁 files 文件夹"
        $dialog.Filter = "MSK $Build 原版|dinput8.dll;bf1bot.dll|DLL 文件|*.dll"
        if ($dialog.ShowDialog() -ne 'OK') { throw '已取消选择原件，保留现有文件。' }
        $item = Get-BackupItem $dialog.FileName
        if (-not $item -or (Get-PatchFileSha256 $item.FullName) -ne $Expected) {
            throw "所选文件与 $Build 原版不符，保留现有文件。所需 SHA-256 为 $Expected"
        }
        return $item.FullName
    } finally { $dialog.Dispose() }
}

function Install-Alpha([string]$Dir, $Info) {
    $entry = Join-Path $Dir 'dinput8.dll'
    $bot = Join-Path $Dir 'bf1bot.dll'
    $restoreEntry = $Info.dinput8.kind -ne $Info.alpha_version
    $archiveBot = $Info.bf1bot.kind -in @('v0.3','v0.4-test4','v0.4-test5','v0.4-alpha','v0.5-alpha')
    if (-not $restoreEntry -and -not $archiveBot) {
        if ($Info.mode -ne 'native') { throw $Info.reason }
        return
    }
    if ($archiveBot -and -not (Get-BackupItem $bot)) { throw "请检查 bf1bot.dll，备份只支持普通文件。" }
    if ($restoreEntry) {
        if ($Info.dinput8.kind -ne 'missing' -and -not (Get-BackupItem $entry)) {
            throw "请检查 dinput8.dll，备份只支持普通文件。"
        }
        if ($Info.dinput8.kind -notin @('missing','v0.3','v0.4-test4','v0.4-test5') -and
            -not $Info.previous_proxy -and $Info.dinput8.sha256 -ne $proxyHash) {
            Write-Warn "游戏目录的 dinput8.dll 未识别，SHA-256 为 $($Info.dinput8.sha256)。"
            if ($NonInteractive -or (Read-Host "确认备份并停用此文件，恢复 Alpha 原件？输入 Y 继续，回车取消") -ne 'Y') {
                throw "保留未识别的 dinput8.dll，未改变现有安装。"
            }
        }
        $source = if ($Info.bf1bot.kind -eq $Info.alpha_version) { $bot } else {
            Find-OriginalEntry $Dir $Info.alpha_hash 'Alpha' $AlphaOriginal
        }
    }
    $id = [Guid]::NewGuid().ToString('N')
    $backup = Join-Path $Dir "bf1bot_before_alpha_$id"
    $savedEntry = Join-Path $backup 'dinput8.dll'
    $savedBot = Join-Path $backup 'bf1bot.dll'
    $stage = Join-Path $Dir "bf1bot_alpha_$id.tmp"
    $entrySaved = $botSaved = $installed = $false
    try {
        if ($restoreEntry) {
            [IO.File]::Copy($source, $stage)
            if ((Get-PatchFileSha256 $stage) -ne $Info.alpha_hash) { throw 'Alpha 原件校验失败。' }
        }
        $current = Get-OfflineCompatibility $Dir
        if (-not $current.alpha_assets -or $current.dinput8.sha256 -ne $Info.dinput8.sha256 -or
            $current.bf1bot.sha256 -ne $Info.bf1bot.sha256 -or $current.dinput8.kind -ne $Info.dinput8.kind) {
            throw '安装期间文件发生变化，请重新运行。'
        }
        if ($archiveBot -or $Info.dinput8.kind -ne 'missing') {
            [IO.Directory]::CreateDirectory($backup) | Out-Null
            Write-Info "旧版文件备份到 $backup"
        }
        if ($archiveBot) { [IO.File]::Move($bot, $savedBot); $botSaved = $true }
        if ($restoreEntry) {
            if ($Info.dinput8.kind -ne 'missing') { [IO.File]::Move($entry, $savedEntry); $entrySaved = $true }
            [IO.File]::Move($stage, $entry)
            $installed = $true
        }
        $verified = Get-OfflineCompatibility $Dir
        if ($verified.upstream -ne $Info.alpha_version -or $verified.mode -ne 'native') { throw "Alpha 校验失败。$($verified.reason)" }
    } catch {
        if ($installed) { [IO.File]::Move($entry, $stage) }
        if ($entrySaved) { [IO.File]::Move($savedEntry, $entry) }
        if ($botSaved) { [IO.File]::Move($savedBot, $bot) }
        throw
    } finally {
        if ([IO.File]::Exists($stage)) { [IO.File]::Delete($stage) }
    }
}

function Install-Test5([string]$Dir, $Info) {
    if ($Info.capabilities.test5_ai.available) { return }
    $entry = Join-Path $Dir 'dinput8.dll'
    $bot = Join-Path $Dir 'bf1bot.dll'
    $originalEntry = $Info.dinput8.kind -eq 'v0.4-test5'
    $keepBot = $Info.bf1bot.kind -eq 'v0.4-test5'
    $unrecognized = @()
    foreach ($file in @($Info.dinput8, $Info.bf1bot)) {
        if ($file.kind -eq 'missing') { continue }
        if (-not (Get-BackupItem (Join-Path $Dir $file.filename))) { throw "请检查 $($file.filename)，只支持普通文件。" }
        if ($file.kind -in @('v0.3','v0.4-test4','v0.4-test5')) { continue }
        if ($file.filename -eq 'dinput8.dll' -and ($Info.previous_proxy -or $file.sha256 -eq $proxyHash)) { continue }
        $unrecognized += $file.filename
        Write-Warn "无法确认 $($file.filename) 的来源。游戏目录内的文件 SHA-256 为 $($file.sha256)"
    }
    if ($unrecognized.Count) {
        if ($NonInteractive) { throw "无法确认 $($unrecognized -join '、')。已保留原件。请双击一键安装，确认备份后修复。" }
        Write-Warn "这些 DLL 可能属于其他模组。备份后它们将停用，安装器只使用通过校验的测试5 原件。"
        if ((Read-Host "确认备份并修复 $Dir 吗？输入 Y 继续，回车取消") -ne 'Y') { throw '已取消，保留现有文件。' }
    }
    $source = $null
    if (-not $keepBot -and -not $originalEntry) {
        $source = Find-OriginalEntry $Dir $Info.test5_hash '测试5' $Test5Original
        Write-Info "找到并核对了测试5 原件 $source"
    }

    $id = [Guid]::NewGuid().ToString('N')
    $backup = Join-Path $Dir "bf1bot_test5_backup_$id"
    $savedEntry = Join-Path $backup 'dinput8.dll'
    $savedBot = Join-Path $backup 'bf1bot.dll'
    $stageProxy = Join-Path $Dir "bf1bot_install_$id.tmp"
    $stageBot = Join-Path $Dir "bf1bot_original_$id.tmp"
    $archiveEntry = -not ($originalEntry -and -not $keepBot) -and $Info.dinput8.kind -ne 'missing'
    $archiveBot = -not $keepBot -and $Info.bf1bot.kind -ne 'missing'
    $entrySaved = $botSaved = $botInstalled = $proxyInstalled = $false
    try {
        [IO.File]::Copy($SrcProxy, $stageProxy, $false)
        if ((Get-PatchFileSha256 $stageProxy) -ne $proxyHash) { throw '优化入口复制后校验失败。' }
        if ($source) {
            [IO.File]::Copy($source, $stageBot, $false)
            if ((Get-PatchFileSha256 $stageBot) -ne $Info.test5_hash) { throw '测试5 原件复制后校验失败。' }
        }
        $current = Get-OfflineCompatibility $Dir
        if (-not $current.test5_assets -or $current.dinput8.sha256 -ne $Info.dinput8.sha256 -or
            $current.bf1bot.sha256 -ne $Info.bf1bot.sha256 -or $current.dinput8.kind -ne $Info.dinput8.kind -or
            $current.bf1bot.kind -ne $Info.bf1bot.kind) { throw '安装期间文件发生变化，请重新运行。' }
        if ($archiveEntry -or $archiveBot) {
            [IO.Directory]::CreateDirectory($backup) | Out-Null
            Write-Info "安装前的文件备份到 $backup"
        }
        if ($archiveBot) { [IO.File]::Move($bot, $savedBot); $botSaved = $true }
        if ($archiveEntry) { [IO.File]::Move($entry, $savedEntry); $entrySaved = $true }
        if (-not $keepBot) {
            if ($originalEntry) { [IO.File]::Move($entry, $bot) }
            else { [IO.File]::Move($stageBot, $bot) }
            $botInstalled = $true
        }
        [IO.File]::Move($stageProxy, $entry)
        $proxyInstalled = $true
        $verified = Get-OfflineCompatibility $Dir
        if (-not $verified.capabilities.test5_loadout.available -or $verified.dinput8.sha256 -ne $proxyHash -or
            $verified.bf1bot.sha256 -ne $Info.test5_hash) { throw '测试5 配装入口校验失败。' }
    } catch {
        if ($proxyInstalled) { [IO.File]::Move($entry, $stageProxy) }
        if ($botInstalled) {
            if ($originalEntry) { [IO.File]::Move($bot, $entry) }
            else { [IO.File]::Move($bot, $stageBot) }
        }
        if ($entrySaved) { [IO.File]::Move($savedEntry, $entry) }
        if ($botSaved) { [IO.File]::Move($savedBot, $bot) }
        throw
    } finally {
        foreach ($file in @($stageProxy, $stageBot)) {
            if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) }
        }
    }
}

function Save-GameSelection {
    $stateFile = Join-Path $env:LOCALAPPDATA 'BF1BOT-AI-Patch\gui\.gui_state.json'
    $tempState = "$stateFile.$([Guid]::NewGuid().ToString('N')).tmp"
    try {
        [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($stateFile))
        $profileKey = if ($selection.alpha_assets -or $selection.test5_assets -or $selection.upstream -eq 'v0.4-test4') { 'none' } else { 'auto' }
        $settings = [PSCustomObject]@{game_dir=$targetDir; config_source='game'; launch_profile=$profileKey}
        [IO.File]::WriteAllText($tempState, (ConvertTo-Json $settings -Depth 32 -Compress))
        if ([IO.File]::Exists($stateFile)) {
            [IO.File]::Replace($tempState, $stateFile, [NullString]::Value)
        } else {
            [IO.File]::Move($tempState, $stateFile)
        }
    } catch {
        & $operationLog "gui_state_save_failed"
        throw "无法为当前 Windows 用户保存游戏目录。$($_.Exception.GetBaseException().Message)"
    } finally {
        if ([IO.File]::Exists($tempState)) { [IO.File]::Delete($tempState) }
    }
}

function Get-VerifiedPackageInfo([switch]$WithOptions) {
    $problems = [Collections.Generic.List[string]]::new()
    $manifestFile = Join-Path $PackageRoot "manifest.json"
    try {
        $manifest = Get-Content -LiteralPath $manifestFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($manifest.project -cne "BF1BOT AI Patch" -or $manifest.files -isnot [PSCustomObject]) {
            throw "项目或文件清单不正确"
        }
    } catch {
        & $operationLog "package_integrity_failed" 1
        Write-Err "[错误] 无法读取有效的 manifest.json，未写入游戏目录。"
        Write-Err "请将完整 ZIP 解压到新的本地文件夹，再运行一键安装。"
        Write-Err $_.Exception.GetBaseException().Message
        exit 1
    }

    # Personal changes live outside this directory. No state file can waive a hash check.
    $required = @("VERSION", "files/dinput8.dll", "scripts/install.ps1", "scripts/update_release.py",
        "gui/release_version.py", "gui/compatibility.py", "gui/upstreams.h", "gui/runtime/python.exe", "files/extensions/corridor_roof_guard.json",
        "files/extensions/vehicle_goal_hysteresis.json", "files/bf1bot_patches.txt", "files/bf1bot_spot.ini", "files/bf1bot_tweaks.ini")
    $eliteFiles = @("Frosty/EliteProfile.zip", "scripts/elite_profile.py", "Frosty/Mods/BF1-Bot-Elite-Deploy.fbmod", "Frosty/Mods/BF1-Player-Elite-Menu.fbmod")
    $hasElite = $manifest.files -and $null -ne $manifest.files.PSObject.Properties[$eliteFiles[0]]
    if ($WithOptions -and $Elite) {
        if (-not $hasElite) { throw "这个包不含一键精英兵资源，请使用带精英兵选项的完整包。" }
        $required += $eliteFiles + @("gui/engine.py", "gui/elite_resources.py", "gui/release_version.py", "gui/logging_sys.py", "gui/frosty_layout.py", "tools/verify_runtime_log.py")
    }
    if ($WithOptions -and ($setScore -or $selection.alpha_assets)) {
        $required += @("gui/server.py", "gui/engine.py", "gui/logging_sys.py", "gui/elite_resources.py",
            "gui/frosty_layout.py", "tools/verify_runtime_log.py", "gui/test5_tuning.inc", "gui/baseline_v35.json",
            "gui/static/index.html", "gui/static/app.js", "gui/static/styles.css", "gui/data/class_equipment.json",
            "gui/launch_gui.bat", "gui/launch_gui.ps1", "gui/data/multiplayer_names.txt",
            "gui/presets/v34_default.json", "gui/presets/no_mortar_infantry.json", "gui/presets/vanilla_conservative.json",
            "gui/presets/intense_battlefield.json", "gui/presets/training_range.json", "gui/presets/stock_gameplay.json")
    }
    # Verify the libraries imported by the embedded Python as well as python.exe.
    $required += @($manifest.files.PSObject.Properties.Name | Where-Object {
        $_ -cne "gui/runtime/python.exe" -and $_ -cmatch '^gui/runtime/[A-Za-z0-9_-][A-Za-z0-9._-]*$'
    })
    foreach ($name in $required) {
        $path = Join-Path $PackageRoot $name
        $entry = $manifest.files.PSObject.Properties[$name]
        if (-not $entry -or $entry.Value -isnot [string] -or $entry.Value -notmatch '^[0-9a-fA-F]{64}$') {
            $problems.Add("manifest.json 中缺少 $name 的有效 SHA-256")
            continue
        }
        try {
            $actual = Get-PatchFileSha256 $path
        } catch {
            $cause = $_.Exception.GetBaseException()
            if ($cause -is [IO.FileNotFoundException] -or $cause -is [IO.DirectoryNotFoundException]) {
                $problems.Add("$name 缺失")
                continue
            }
            $code = '0x{0:X8}' -f $cause.HResult
            if ($cause -is [UnauthorizedAccessException]) {
                $event = 'package_access_denied'
                $hint = '没有读取权限。请将 ZIP 解压到自己有读写权限的新文件夹。'
            } elseif ($code -in '0x80070020','0x80070021') {
                $event = 'package_file_locked'
                $hint = '文件被占用。请退出旧控制台和占用此文件的程序，稍后重试。'
            } elseif ($cause -is [IO.PathTooLongException]) {
                $event = 'package_path_too_long'
                $hint = '路径过长。请在本地磁盘用较短的文件夹名重新解压。'
            } else {
                $event = 'package_hash_error'
                $hint = '无法完成 SHA-256 校验。请保留这条错误及代码，用于排查。'
            }
            & $operationLog $event 1
            Write-Err "[错误] $name（$code）"
            Write-Err $hint
            Write-Err $cause.Message
            Write-Err "已停止安装，未写入游戏目录。"
            exit 1
        }
        if ($actual -ne $entry.Value) {
            $problems.Add("$name 校验失败（SHA-256 与 manifest 不符）")
            if ($name -eq 'files/dinput8.dll') {
                $problems.Add("请将优化补丁解压到新文件夹，不要混用旧包或 MSK 原版 DLL。实际 SHA-256 为 $actual，应为 $($entry.Value)")
            }
        }
    }
    if ($problems.Count -gt 0) {
        & $operationLog "package_integrity_failed" 1
        Write-Err "[错误] 安装包校验未通过，未写入游戏目录。"
        foreach ($problem in ($problems | Select-Object -First 6)) { Write-Err "  - $problem" }
        if ($problems.Count -gt 6) { Write-Err "还有 $($problems.Count - 6) 项未显示。" }
        Write-Err "请用同版本 SHA256SUMS.txt 核对 ZIP，再完整解压到新文件夹。请勿覆盖旧安装包。"
        Write-Err "如果文件在解压后消失，请检查安全软件的隔离历史。"
        Write-Err "当前包目录：$PackageRoot"
        exit 1
    }
    return [PSCustomObject]@{
        ProxyHash = $manifest.files.PSObject.Properties["files/dinput8.dll"].Value
        BaselineCount = $manifest.patch_count
        DefaultCount = $manifest.default_patch_count
        HasElite = $hasElite
    }
}

$python = Join-Path $PackageRoot "gui\runtime\python.exe"
$versionCheck = Join-Path $PSScriptRoot "update_release.py"
$packageInfo = Get-VerifiedPackageInfo
$proxyHash = $packageInfo.ProxyHash
& $operationLog "package_verified"

$version = [IO.File]::ReadAllText((Join-Path $PackageRoot "VERSION")).Trim()
$patchCount = $packageInfo.BaselineCount
Write-Host "======================================================" -ForegroundColor Cyan
Write-Host "  BF1BOT AI 补丁 v$version 一键安装程序" -ForegroundColor Cyan
Write-Host "  MSK v0.4 / v0.5 Alpha 单人优化与好友联机 | 测试5 人机优化 | 旧版升级自动备份" -ForegroundColor Cyan
Write-Host "======================================================" -ForegroundColor Cyan
Write-Host ""

$targetDir = $null
$setScore = $PSBoundParameters.ContainsKey('ConquestTargetScore')
$detected = $null
if (-not [string]::IsNullOrWhiteSpace($GameDir)) {
    $targetDir = $GameDir.Trim().Trim('"').TrimEnd('\')
    & $operationLog "target_explicit" -Target $targetDir
} else {
    $detected = Find-BF1GameDir -RootHint $PackageRoot
    $detectedCompat = if ($detected) { Get-OfflineCompatibility $detected }
    if ($NonInteractive -or $detectedCompat.test5_assets -or $detectedCompat.alpha_assets) {
        $targetDir = $detected
        & $operationLog "target_automatic" -Target $targetDir
    } elseif ($detected) {
        Write-Info "检测到战地1离线目录：$detected"
        $ans = Read-Host "按回车确认安装到此目录，或输入 N 手动选择目录"
        if ([string]::IsNullOrWhiteSpace($ans) -or $ans.Trim().Equals("Y", [System.StringComparison]::OrdinalIgnoreCase)) {
            $targetDir = $detected
            & $operationLog "target_automatic" -Target $targetDir
        } else {
            $targetDir = Select-GameDirManually
            & $operationLog "target_manual" -Target $targetDir
        }
    } else {
        Write-Warn "未自动检测到战地1游戏目录（已扫描注册表、Steam 库和所有磁盘的常见位置）。"
        Write-Warn "请在接下来的弹窗里选择游戏根目录下的 BF1OFFLINE.exe 或 bf1_no_drm.exe；取消则退出。"
        $targetDir = Select-GameDirManually
        & $operationLog "target_manual" -Target $targetDir
    }
}

if ([string]::IsNullOrWhiteSpace($targetDir) -or -not (Test-Path -LiteralPath $targetDir -PathType Container)) {
    & $operationLog "target_missing" 1
    Write-Err "[取消] 未指定有效的战地1游戏目录。"
    Write-Err ""
    Write-Err "常见原因与处理办法："
    Write-Err "  1. 还没安装原版离线模组：游戏根目录里必须有 bf1_no_drm.exe 或 BF1OFFLINE.exe（不是 bf1.exe）。"
    Write-Err "  2. 游戏装在非常规位置：自动检测只扫常见路径与磁盘根目录三层以内，"
    Write-Err "     这种情况请重新运行本程序，在弹窗里手动选中游戏根目录下的 BF1OFFLINE.exe 或 bf1_no_drm.exe。"
    Write-Err "  3. 想跳过检测：把本补丁包整个解压到游戏根目录里再运行「一键安装.bat」。"
    Write-Err "  4. 也可以直接在命令行指定目录："
    Write-Err '     一键安装.bat -GameDir "D:\Games\Battlefield 1"'
    exit 1
}

if (-not (Test-OfflineHost $targetDir)) {
    & $operationLog "executable_missing" 1
    Write-Err "[错误] 所选目录中未找到 BF1OFFLINE.exe 或 bf1_no_drm.exe：$targetDir"
    Write-Err "请确认你选择的是已安装 BF1BOT v0.3 或 v0.4 测试4 / 测试5 / Alpha、v0.5 Alpha 的战地1根目录。"
    exit 1
}

# Only offer options supported by the selected installation, including manual selection.
$selection = if ($targetDir -eq $detected) { $detectedCompat } else { Get-OfflineCompatibility $targetDir }
if ($selection.alpha_assets -or $selection.test5_assets -or $selection.upstream -in @('v0.4-test4','v0.4-test5','v0.4-alpha','v0.5-alpha')) {
    if ($setScore) { Write-Warn "征服基础分 $ConquestTargetScore 未应用。当前版本保留 MSK 的计分设置。" }
    if ($Elite) { Write-Info "已跳过 v0.3 玩家精英包。Alpha 单人和测试5 使用地图内置人机精英兵。" }
    $setScore = $false
    $Elite = $false
} elseif ($selection.capabilities.oneclick.available -and $packageInfo.HasElite -and -not $NonInteractive -and -not $Elite) {
    Add-Type -AssemblyName System.Windows.Forms
    $form = New-Object Windows.Forms.Form
    $form.Text = "v0.3 安装选项"
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.AutoScaleMode = 'Dpi'
    $form.ClientSize = New-Object Drawing.Size(536, 237)
    $label = New-Object Windows.Forms.Label
    $label.Text = "已有 MSK 离线模组的游戏目录"
    $label.SetBounds(18, 16, 495, 22)
    $folder = New-Object Windows.Forms.TextBox
    $folder.SetBounds(18, 42, 499, 25)
    $folder.Text = $targetDir
    $folder.ReadOnly = $true
    $check = New-Object Windows.Forms.CheckBox
    $check.Text = "启用精英兵（玩家和人机）"
    $check.SetBounds(18, 81, 494, 25)
    $hint = New-Object Windows.Forms.Label
    $hint.Text = "只装过原版 MSK？先不勾选。此包不含精英兵运行组件。"
    $hint.SetBounds(37, 109, 470, 23)
    $scoreCheck = New-Object Windows.Forms.CheckBox
    $scoreCheck.Text = "设置征服基础分（0 使用地图原值）"
    $scoreCheck.SetBounds(18, 143, 320, 25)
    $scoreCheck.Checked = $setScore
    $score = New-Object Windows.Forms.NumericUpDown
    $score.SetBounds(342, 143, 115, 26)
    $score.Maximum = 100000
    $score.Value = if ($setScore) { $ConquestTargetScore } else { 1000 }
    $score.Enabled = $setScore
    $scoreCheck.Add_CheckedChanged({ $score.Enabled = $scoreCheck.Checked })
    $ok = New-Object Windows.Forms.Button
    $ok.Text = "安装"
    $ok.SetBounds(431, 188, 86, 32)
    $ok.DialogResult = 'OK'
    $form.AcceptButton = $ok
    $form.Controls.AddRange(@($label, $folder, $check, $hint, $scoreCheck, $score, $ok))
    try {
        if ($form.ShowDialog() -ne 'OK') { exit 0 }
        $Elite = $check.Checked
        $setScore = $scoreCheck.Checked
        $ConquestTargetScore = [int]$score.Value
    } finally { $form.Dispose() }
} elseif ($selection.capabilities.conquest.available -and -not $setScore -and -not $NonInteractive -and -not $GameDir) {
    $answer = Read-Host "征服基础分（回车保留，0 使用地图原值，或填 1–100000）"
    if ($answer) {
        if ($answer -notmatch '^\d{1,6}$' -or [int]$answer -gt 100000) { Write-Err "征服基础分须为 0–100000 的整数。"; exit 1 }
        $ConquestTargetScore = [int]$answer
        $setScore = $true
    }
}
$running = Get-Process -Name "BF1OFFLINE","bf1_no_drm" -ErrorAction SilentlyContinue
if ($running) {
    & $operationLog "game_running" 1
    Write-Err "[错误] 检测到 BF1OFFLINE.exe 或 bf1_no_drm.exe 正在运行！"
    Write-Err "请先完全退出游戏及其控制台窗口后，再重新运行安装程序。"
    exit 1
}

# An interactive selection can leave the package open for a while. Recheck before writing.
$packageInfo = Get-VerifiedPackageInfo -WithOptions
if ($proxyHash -ne $packageInfo.ProxyHash) {
    & $operationLog "package_changed" 1
    Write-Err "[错误] 选择目录期间包内代理发生变化，请重新核验官方 ZIP 并完整解压。"
    exit 1
}
if ($Elite) {
    & $python -I -B -X utf8 (Join-Path $PSScriptRoot "elite_profile.py") --check-runtime $targetDir
    if ($LASTEXITCODE -ne 0) {
        Write-Err "本次安装未改动游戏；如只安装普通 AI，请取消勾选精英兵后再安装。"
        exit 1
    }
}
if (-not (Test-DirWritable $targetDir)) {
    & $operationLog "target_not_writable" 1
    Write-Err "[错误] 当前没有权限写入游戏目录：$targetDir"
    Write-Err "请右键点击「一键安装.bat」-> 选择「以管理员身份运行」后重试。"
    exit 1
}

$targetDir = (Get-Item -LiteralPath $targetDir).FullName
$versionMarker = Join-Path $targetDir "bf1bot_patch_version.txt"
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
    $compat = Get-OfflineCompatibility $targetDir
    if ($compat.alpha_assets -ne $selection.alpha_assets -or $compat.test5_assets -ne $selection.test5_assets -or $compat.upstream -ne $selection.upstream) {
        throw "选择目录后 MSK 版本已改变，请重新运行安装程序。"
    }
    if ($compat.hosts.'v0.4'.kind -eq 'v0.4-alpha' -or $compat.upstream -in @('v0.4-alpha','v0.5-alpha')) {
        if (-not $compat.alpha_assets) { throw $compat.alpha_problem }
        if ($Test5AI) { throw "Alpha 不能加载测试5 专属优化。请使用一键安装的默认选项。" }
        Install-Alpha $targetDir $compat
        & $python -I -B -X utf8 (Join-Path $PackageRoot "gui\server.py") --prepare-alpha-solo --game-dir $targetDir
        if ($LASTEXITCODE -ne 0) { throw "单人优化未能部署，请根据上方提示修复并重新运行一键安装。" }
        Save-GameSelection
        Write-Ok "[安装成功] MSK Alpha 单人优化已部署。上游 $($compat.alpha_version)"
        if ($compat.game_build -match '^[0-9]+$' -and $compat.game_build -ne '5161504') {
            Write-Host "游戏版本标记为 $($compat.game_build)，MSK Alpha 适配 5161504。若出现发行平台提示，请按「新手请先看」排查。" -ForegroundColor Yellow
        }
        Write-Info "在控制台选「单人离线」即可游玩。人机调校、医疗补给和精英兵在「战斗与人机」。v0.5 另可选「独立开服」使用服务端优化。"
        & $operationLog "completed" 0
        exit 0
    }
    if ($compat.test5_assets) {
        Install-Test5 $targetDir $compat
        Save-GameSelection
        Write-Ok "[安装成功] v0.4-test5 已安装。人机精英兵和装备禁用在「战斗与人机」，无需额外资源包。"
        & $operationLog "completed" 0
        exit 0
    }
    if ($compat.upstream -eq 'v0.4-test5' -or $Test5AI) { throw $compat.test5_problem }
    if ($compat.upstream -eq 'v0.4-test4') {
        if ($compat.mode -ne 'native') { throw $compat.reason }
        if ($compat.state -eq 'mixed_upstream') { Write-Warn "mixed_upstream：检测到两版上游，保留两份 DLL。" }
        Save-GameSelection
        Write-Warn "[仅原生配置] $($compat.upstream) 可正常启动。人机优化需要 MSK v0.4 测试5。"
        & $operationLog "completed" 0
        exit 0
    }
    if ($compat.mode -eq 'blocked' -and $compat.hosts.'v0.4'.kind -ne 'missing') {
        throw "当前目录没有完整的 MSK 测试5。$($compat.test5_problem) 请确认选择了正确的游戏根目录。"
    }
    if ($compat.state -eq 'navigation_mismatch') { throw $compat.reason }
    if ($compat.state -eq 'unknown_upstream' -and $compat.dinput8.kind -eq 'unknown') {
        throw "游戏目录内的 dinput8.dll 无法识别，SHA-256 为 $($compat.dinput8.sha256)。请核对目录并先完整安装 MSK Alpha 或测试5。"
    }
    if ($compat.hosts.'v0.3'.kind -ne 'v0.3' -or
        $compat.dinput8.kind -notin @('proxy', 'v0.3', 'missing') -or
        $compat.bf1bot.kind -notin @('v0.3', 'missing')) {
        throw "上游或宿主 SHA-256 不匹配，禁止混装和覆盖。$($compat.reason)"
    }
    $BackupOriginalSha256 = $compat.legacy_hash
    & $python -I -B -X utf8 $versionCheck install-check --game-dir $targetDir
    if ($LASTEXITCODE -ne 0) { & $operationLog "version_guard_failed" 1; exit 1 }

    $dstBot = Join-Path $targetDir "bf1bot.dll"
    $dstProxy = Join-Path $targetDir "dinput8.dll"
    $dstPatches = Join-Path $targetDir "bf1bot_patches.txt"
    $dstSpotIni = Join-Path $targetDir "bf1bot_spot.ini"
    $dstTweaks = Join-Path $targetDir "bf1bot_tweaks.ini"
    $botValid = $compat.bf1bot.kind -eq 'v0.3'
    $dinValid = $compat.dinput8.kind -eq 'v0.3'
    $originalBackup = $null
    if (-not $botValid -and -not $dinValid) {
        if ($compat.hosts.'v0.4'.kind -eq 'v0.4') {
            throw "两种离线宿主共存且缺少上游 DLL，无法自动选择 v0.3 备份。请先恢复配套上游。"
        }
        & $operationLog "searching_upstream_backups"
        $originalBackup = Find-OriginalBf1BotBackup $targetDir
        if (-not $originalBackup) {
            & $operationLog "upstream_missing" 1
            Write-Err "[错误] 未在目录中检测到原版模组，本目录的备份中也没有通过校验的原版 DLL：$targetDir"
            Write-Err "请在本包的「参数控制台 → 部署与备份 → 原版离线模组导入」为该游戏目录导入原版模组 ZIP，再运行「一键安装.bat」。"
            exit 1
        }
    }

    $extRows = [Collections.Generic.List[string]]::new()
    $extDir = Join-Path $FilesDir "extensions"
    if (Test-Path -LiteralPath $extDir -PathType Container) {
        foreach ($file in Get-ChildItem -LiteralPath $extDir -File -Filter "*.json" | Sort-Object Name) {
            $spec = Get-Content -LiteralPath $file.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($spec.default -eq $false) { continue }
            foreach ($patch in $spec.patches) {
                $why = $patch.why -replace '\s+', ' '
                $extRows.Add(("{0} | {1} | {2} | {3}" -f $patch.rva, $patch.expect, $patch.bytes, $why))
            }
        }
    }

    # Snapshot the files this operation may change before the first write to the game.
    & $operationLog "backing_up_files"
    $targets = @($dstProxy, $dstPatches, $dstSpotIni, $dstTweaks, $versionMarker)
    if (-not $botValid) { $targets += $dstBot }
    $backup = Join-Path $targetDir ("bf1bot_patch_backup_" + (Get-Date -Format "yyyyMMdd-HHmmss") + "_" + [Guid]::NewGuid().ToString("N"))
    $saved = @{}
    foreach ($path in $targets) {
        $targetItem = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        if ($targetItem -and ($targetItem.LinkType -or ($targetItem.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
            throw "游戏目录中的安装目标是链接，请检查后重试：$path"
        }
        if ($targetItem -and $targetItem.PSIsContainer) { throw "需要文件，但发现了同名目录：$path" }
    }
    [IO.Directory]::CreateDirectory($backup) | Out-Null
    foreach ($path in $targets) {
        if (-not [IO.File]::Exists($path)) { continue }
        $name = [IO.Path]::GetFileName($path)
        $saved[$path] = Join-Path $backup $name
        [IO.File]::Copy($path, $saved[$path])
    }
    $snapshot = @{ upstream = 'v0.3'; identities = @($compat.dinput8, $compat.bf1bot); host = $compat.hosts.'v0.3' }
    [IO.File]::WriteAllText((Join-Path $backup 'manifest.json'), (ConvertTo-Json $snapshot -Depth 4))
    $current = Get-OfflineCompatibility $targetDir
    if ($current.state -eq 'navigation_mismatch') { throw $current.reason }
    if ($current.dinput8.sha256 -ne $compat.dinput8.sha256 -or $current.bf1bot.sha256 -ne $compat.bf1bot.sha256 -or
        $current.hosts.'v0.3'.kind -ne 'v0.3') { throw "备份期间上游或宿主已改变，安装已中止。" }
    try {
        if ($originalBackup) {
            & $operationLog "restoring_upstream_backup"
            Write-Info "[自修复] 正在从已核验的本地备份恢复 bf1bot.dll：$($originalBackup.Path)"
            [IO.File]::WriteAllBytes($dstBot, $originalBackup.Bytes)
        } elseif (-not $botValid) {
            & $operationLog "preserving_upstream"
            Write-Info "[首次安装] 正在保存原版 bf1bot.dll。"
            [IO.File]::Copy($dstProxy, $dstBot, $true)
        }
        & $operationLog "writing_proxy"
        [IO.File]::Copy($SrcProxy, $dstProxy, $true)
        if (-not [IO.File]::Exists($dstProxy) -or (Get-PatchFileSha256 $dstProxy) -ne $proxyHash) {
            throw "dinput8.dll 写入游戏目录后 SHA-256 与 manifest 不符，请检查安全软件的隔离历史。"
        }

        & $operationLog "applying_configuration"
        if ($saved.ContainsKey($dstPatches)) {
            $expectedPatchHash = (Get-PatchFileSha256 $saved[$dstPatches])
            Write-Info "保留现有补丁表及规则选择。"
        } else {
            $defaultBytes = [IO.File]::ReadAllBytes($SrcPatches)
            if ($extRows.Count -gt 0) {
                $nl = [Environment]::NewLine
                $extra = $nl + "# ---- 默认启用的可选规则 ----" + $nl + ($extRows -join $nl) + $nl
                $defaultBytes += [Text.Encoding]::UTF8.GetBytes($extra)
            }
            $sha = [Security.Cryptography.SHA256]::Create()
            try { $expectedPatchHash = [BitConverter]::ToString($sha.ComputeHash([byte[]]$defaultBytes)).Replace("-", "") }
            finally { $sha.Dispose() }
            [IO.File]::WriteAllBytes($dstPatches, [byte[]]$defaultBytes)
        }
        if (-not $saved.ContainsKey($dstSpotIni)) { [IO.File]::Copy($SrcSpotIni, $dstSpotIni) }
        if (-not $saved.ContainsKey($dstTweaks)) {
            [IO.File]::Copy($SrcTweaks, $dstTweaks)
        } else {
            # Only the untouched published v3.6.9 default is known to contain this accidental ban.
            $oldHash = (Get-PatchFileSha256 $dstTweaks)
            if ($oldHash -eq "3825eef4047f660b3034f358d148f2c69e66f4fa83b1598f042219ed78d25795") {
                $oldText = [IO.File]::ReadAllText($dstTweaks).Replace("banned_gadgets=FlareGun,Mortar", "banned_gadgets=")
                [IO.File]::WriteAllText($dstTweaks, $oldText, [Text.UTF8Encoding]::new($false))
                Write-Info "已修正 v3.6.9 原始默认配置中的误禁道具。"
            }
            if ($saved.ContainsKey($versionMarker) -and
                -not (Select-String -LiteralPath $saved[$versionMarker] -Pattern '^\s*version_scheme\s*=' -Quiet) -and
                -not (Select-String -LiteralPath $dstTweaks -Pattern '^\s*\[aircraft\]\s*$' -Quiet)) {
                $setting = Select-String -LiteralPath $SrcTweaks -Pattern '^\s*fixed_aa_pause_ticks\s*=\s*\d+\s*$' | Select-Object -First 1
                if ($setting) {
                    $nl = [Environment]::NewLine
                    [IO.File]::AppendAllText($dstTweaks, $nl + "[aircraft]" + $nl + $setting.Line.Trim() + $nl, [Text.UTF8Encoding]::new($false))
                    Write-Info "已为旧版配置补充发行包的防空炮默认设置。"
                }
            }
        }
        if ($setScore) {
            & $python -I -B -X utf8 (Join-Path $PackageRoot "gui\server.py") --set-conquest-target $ConquestTargetScore --game-dir $targetDir
            if ($LASTEXITCODE -ne 0) { throw "未能写入征服基础分。" }
            Write-Info "征服基础分：$ConquestTargetScore（0 使用地图原值）。"
        }
        foreach ($path in @($dstProxy, $dstPatches, $dstSpotIni, $dstTweaks)) {
            Unblock-File -LiteralPath $path -ErrorAction SilentlyContinue
        }
        $rowCount = @(Get-Content -LiteralPath $dstPatches -Encoding UTF8 | Where-Object { $_ -match '^\s*0x[0-9a-f]+\s*\|' }).Count
        & $operationLog "verifying_deployment"
        $patchOk = (Get-PatchFileSha256 $dstPatches) -eq $expectedPatchHash
        $verified = Get-OfflineCompatibility $targetDir
        $botOk = $verified.mode -eq 'legacy_v03' -and $verified.dinput8.kind -eq 'proxy'
        if (-not $patchOk -or -not $botOk) {
            throw "安装后文件核验失败。"
        }
        if (-not [IO.File]::Exists($dstProxy) -or (Get-PatchFileSha256 $dstProxy) -ne $proxyHash) {
            throw "dinput8.dll 安装完成前复核失败，请检查安全软件的隔离历史。"
        }
        $marker = @("version=$version", "version_scheme=semver", "patches=$rowCount", "installed=$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
        [IO.File]::WriteAllLines($versionMarker, [string[]]$marker, [Text.UTF8Encoding]::new($false))
        & $operationLog "version_marker_written"
        if ($Elite) {
            Write-Info "正在用本机游戏数据准备玩家和人机精英兵…"
            & $python -I -B -X utf8 (Join-Path $PSScriptRoot "elite_profile.py") $targetDir $backup
            if ($LASTEXITCODE -ne 0) { throw "精英兵未安装，已取消本次安装。" }
        }
    } catch {
        $failure = $_
        & $operationLog "rolling_back"
        foreach ($path in $targets) {
            try {
                if ($saved.ContainsKey($path)) {
                    if (-not [IO.File]::Exists($path) -or (Get-PatchFileSha256 $path) -ne (Get-PatchFileSha256 $saved[$path])) {
                        [IO.File]::Copy($saved[$path], $path, $true)
                    }
                } elseif ([IO.File]::Exists($path)) {
                    [IO.File]::Delete($path)
                }
            } catch {
                & $operationLog "rollback_file_failed"
                Write-Err "[还原失败] $path，请使用备份恢复：$backup"
            }
        }
        throw "安装中止：$failure，备份位于 $backup"
    }
    Write-Info "安装前文件清单及备份：$backup"
} catch {
    Write-Err "[错误] $($_.Exception.Message)"
    & $operationLog "install_failed" 1
    exit 1
} finally {
    $lock.Dispose()
}

Write-Ok "[安装成功] BF1BOT AI 补丁 v$version 已部署到 $targetDir"
Write-Host "本包基线 $patchCount 条，默认 $($packageInfo.DefaultCount) 条，实际安装 $rowCount 条。"

Save-GameSelection
if ($Elite) { Write-Ok "已安装玩家和人机精英兵资源并开启两个选项。进入地图后，可在部署界面的职业栏选择精英兵。" }
Write-Host "打开「参数控制台.bat」，在「快速开局」里点「一键部署并启动」。"
Write-Host "进局后可在聊天栏输入 !setbot 数量。"
Write-Host "检查 AI 补丁是否加载：启动后查看游戏目录 bf1bot_patch.log，本次应有："
Write-Host "          patch summary: ok=$rowCount fail=0 skipped=0"
Write-Host "地图是否载入，请以实际进入部署界面为准。"
& $operationLog "completed" 0
exit 0
