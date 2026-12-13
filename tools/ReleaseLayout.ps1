# Distribution contract shared by the packager and the release tests.
function Get-LauncherFiles {
    'BF1BotSrvLauncher.exe', 'proxy/dinput8.dll', 'VERSION', 'LICENSE', 'README.md',
    'assets/behavior.json', 'assets/names.txt', 'assets/settings.json', 'assets/presets.json'
    'assets/screenshots/presets.png', 'assets/screenshots/preset-preview.png', 'assets/screenshots/resources.png'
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
