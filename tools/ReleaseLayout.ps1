# Distribution contract shared by the packager and the release tests.
function Get-LauncherFiles {
    'BF1BotSrvLauncher.exe', 'VERSION', 'LICENSE', 'README.md', 'assets/settings.json'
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
