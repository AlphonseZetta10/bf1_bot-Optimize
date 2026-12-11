param([string]$Archive,[int]$LauncherPid)
$ErrorActionPreference = 'Stop'
try {
    if ($LauncherPid) {
        $launcher = Get-Process -Id $LauncherPid -ErrorAction SilentlyContinue
        if ($launcher -and !$launcher.WaitForExit(10000)) { throw 'Close the launcher before updating.' }
    }
    $updater = Join-Path $PSScriptRoot 'Update-Launcher.ps1'
    if ($Archive) { & $updater -Archive $Archive }
    else {
        $status = & $updater -CheckOnly
        Write-Host $status
        if ("$status" -like 'Update available:*' -and (Read-Host 'Install update? [y/N]') -eq 'y') {
            & $updater
        }
    }
} catch { Write-Host $_.Exception.Message -ForegroundColor Red }
[void](Read-Host 'Press Enter to close')
