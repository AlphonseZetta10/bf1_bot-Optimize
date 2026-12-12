# Distribution contract shared by the packager and the portable updater.
function Get-LauncherFiles {
    'BF1BotSrvLauncher.exe', 'VERSION', 'LICENSE', 'README.md',
    'assets/behavior.json', 'assets/names.txt', 'assets/settings.json', 'assets/presets.json',
    'tools/ReleaseLayout.ps1', 'tools/Update-Launcher.ps1', 'tools/InteractiveUpdate.ps1'
    foreach ($id in 'v34_default','vanilla_conservative','no_mortar_infantry',
                     'intense_battlefield','training_range','stock_gameplay') {
        "assets/profiles/$id.txt"
    }
}
function Read-LauncherVersion([string]$Value) {
    $value = $Value.Trim()
    if ($value -notmatch '^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$') {
        throw "Invalid release version: $value"
    }
    [version]$value
}
function Get-StreamHash([IO.Stream]$Stream) {
    $algorithm = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($algorithm.ComputeHash($Stream)).Replace('-','').ToLowerInvariant() }
    finally { $algorithm.Dispose() }
}
