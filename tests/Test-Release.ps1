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
    $dlls = @($zip.Entries | Where-Object { $_.FullName -match '\.dll$' })
    if ($dlls.Count -ne 1 -or $dlls[0].FullName -cne 'proxy/dinput8.dll') {
        throw 'Expected only the optional proxy DLL in its own directory'
    }
    foreach ($entry in $zip.Entries) {
        if ($entry.FullName -match '^tools/|\.ps1$') { throw "Unexpected tool: $($entry.FullName)" }
    }
    $manifest = Read-EntryText $zip.GetEntry('manifest.json') | ConvertFrom-Json
    if ($manifest.product -cne 'BF1BotSrvLauncher') { throw 'Unexpected product' }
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
    "PASS: release $version, archive checksum, file list, manifest hashes and no bundled scripts"
} finally { $zip.Dispose() }
