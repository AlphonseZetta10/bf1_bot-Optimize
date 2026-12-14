param([Parameter(Mandatory)][string]$Package)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../tools/ReleaseLayout.ps1')
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Read-EntryText($Entry) {
    $reader = [IO.StreamReader]::new($Entry.Open())
    try { $reader.ReadToEnd() } finally { $reader.Dispose() }
}

$package = (Resolve-Path -LiteralPath $Package).Path
$hash = (Get-FileHash -LiteralPath $package -Algorithm SHA256).Hash
$checksum = [IO.File]::ReadAllText("$package.sha256").Trim()
if ($checksum -ne "$hash  $([IO.Path]::GetFileName($package))") { throw 'Wrong archive checksum or filename' }

$files = @(Get-LauncherFiles)
$zip = [IO.Compression.ZipFile]::OpenRead($package)
try {
    if ($zip.Entries.Count -ne ($files.Count + 1)) { throw 'Unexpected archive entry count' }
    $allowed = @('BF1BotSrvLauncher.exe', 'VERSION', 'LICENSE', 'README.md', 'assets/settings.json', 'manifest.json')
    foreach ($entry in $zip.Entries) {
        if ($entry.FullName -cnotin $allowed) { throw "Unexpected Lite file: $($entry.FullName)" }
    }
    $schema = Read-EntryText $zip.GetEntry('assets/settings.json') | ConvertFrom-Json
    if (!$schema -or ($schema | Where-Object { $_.file -notin 'game','map' })) { throw 'Invalid MSK settings' }
    $manifest = Read-EntryText $zip.GetEntry('manifest.json') | ConvertFrom-Json
    if ($manifest.product -cne 'BF1BotSrvLauncher-Lite') { throw 'Unexpected product' }
    $version = Read-LauncherVersion (Read-EntryText $zip.GetEntry('VERSION'))
    if ($version -ne (Read-LauncherVersion $manifest.version)) { throw 'Version mismatch' }
    if (@($manifest.files.PSObject.Properties).Count -ne $files.Count) { throw 'Unexpected manifest size' }
    foreach ($name in $files) {
        $entry = $zip.GetEntry($name)
        if (!$entry) { throw "Missing file: $name" }
        $stream = $entry.Open()
        try { $digest = (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash }
        finally { $stream.Dispose() }
        if ($digest -ne $manifest.files.$name) { throw "Wrong file checksum: $name" }
    }
    "PASS: Lite release $version, archive checksum, file list, manifest hashes and no bundled scripts"
} finally { $zip.Dispose() }
