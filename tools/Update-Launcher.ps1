[CmdletBinding(DefaultParameterSetName='Online')]
param(
    [Parameter(Mandatory,ParameterSetName='Local')][string]$Archive,
    [Parameter(ParameterSetName='Local')][string]$Sha256,
    [string]$InstallDirectory = (Join-Path $PSScriptRoot '..'),
    [switch]$CheckOnly
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'ReleaseLayout.ps1')
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root = (Resolve-Path -LiteralPath $InstallDirectory).Path
if (![IO.File]::Exists((Join-Path $root 'BF1BotSrvLauncher.exe'))) { throw 'Select an extracted launcher release directory.' }
$files = @(Get-LauncherFiles) + 'manifest.json'
$encoding = [Text.UTF8Encoding]::new($false)
$journalPath = Join-Path $root '.bf1-update-journal.json'

function Assert-OrdinaryPath([string]$Path) {
    $item = [IO.Path]::GetFullPath($Path)
    while ($item) {
        if (Test-Path -LiteralPath $item) {
            if ((Get-Item -LiteralPath $item -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) {
                throw "Linked update path: $item"
            }
        }
        if ($item -eq $root) { return }
        $item = [IO.Path]::GetDirectoryName($item)
    }
    throw 'Update path is outside the installation'
}

function Clear-Stage([string]$Stage) {
    # Only remove known work files and empty directories inside our staging area.
    if ([IO.Path]::GetDirectoryName($Stage) -ne $root -or
        [IO.Path]::GetFileName($Stage) -notmatch '^\.bf1-update-[a-f0-9]{32}$') { throw 'Invalid staging path' }
    Assert-OrdinaryPath $Stage
    foreach ($sub in 'new','before') {
        $folder = Join-Path $Stage $sub
        foreach ($name in $files) {
            $p = Join-Path $folder $name
            Assert-OrdinaryPath $p
            if ([IO.File]::Exists($p)) { [IO.File]::Delete($p) }
        }
        foreach ($name in 'assets/profiles','assets','tools','') {
            $p = if ($name) { Join-Path $folder $name } else { $folder }
            if ([IO.Directory]::Exists($p)) { [IO.Directory]::Delete($p) }
        }
    }
    foreach ($name in 'download.zip','checksum.txt','journal.tmp') { [IO.File]::Delete((Join-Path $Stage $name)) }
    if ([IO.Directory]::Exists($Stage)) { [IO.Directory]::Delete($Stage) }
}

function Restore-InterruptedUpdate {
    if (![IO.File]::Exists($journalPath)) { return }
    $j = [IO.File]::ReadAllText($journalPath) | ConvertFrom-Json
    if ($j.stage -notmatch '^\.bf1-update-[a-f0-9]{32}$') { throw 'Invalid recovery journal' }
    $stagePath = Join-Path $root $j.stage
    foreach ($name in $files) {
        $dst = Join-Path $root $name
        $before = Join-Path (Join-Path $stagePath 'before') $name
        Assert-OrdinaryPath $dst
        Assert-OrdinaryPath $before
        if ($name -in $j.existed) {
            if (![IO.File]::Exists($before)) { throw "Recovery data missing: $name" }
            if ([IO.File]::Exists($dst) -and (Get-FileHash -LiteralPath $dst).Hash -eq (Get-FileHash -LiteralPath $before).Hash) { continue }
            [IO.File]::Copy($before,$dst,$true)
        } elseif ([IO.File]::Exists($dst)) { [IO.File]::Delete($dst) }
    }
    [IO.File]::Delete($journalPath)
    Clear-Stage $stagePath
}

function Read-Checksum([string]$Text) {
    if ($Text.Trim() -notmatch '^([0-9a-fA-F]{64})(?:\s+[* ]?[^\r\n]+)?$') { throw 'Invalid SHA-256 checksum' }
    return $Matches[1]
}

function Expand-VerifiedPackage([string]$Source,[string]$Digest,[string]$Stage) {
    $stream = [IO.File]::OpenRead($Source)
    try {
        if ($stream.Length -gt 64MB) { throw 'Unexpected package size' }
        if ((Get-StreamHash $stream) -ne $Digest) { throw 'Archive SHA-256 mismatch' }
        $stream.Position = 0
        $zip = [IO.Compression.ZipArchive]::new($stream,[IO.Compression.ZipArchiveMode]::Read,$true)
        try {
            if ($zip.Entries.Count -ne $files.Count) { throw 'Unexpected number of archive entries' }
            $seen = @{}
            [long]$total = 0
            foreach ($entry in $zip.Entries) {
                $name = $entry.FullName
                if ($name -cnotin $files -or $seen.ContainsKey($name)) { throw "Unexpected package entry: $name" }
                $seen[$name]=$true
                $total += $entry.Length
                if ($total -gt 64MB) { throw 'Unexpected unpacked size' }
                $p = Join-Path $Stage $name
                [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($p))
                [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,$p)
            }
        } finally { $zip.Dispose() }
    } finally { $stream.Dispose() }
    $m = [IO.File]::ReadAllText((Join-Path $Stage 'manifest.json')) | ConvertFrom-Json
    if ($m.product -cne 'BF1BotSrvLauncher') { throw 'Wrong product' }
    $version = Read-LauncherVersion $m.version
    if ($version -ne (Read-LauncherVersion ([IO.File]::ReadAllText((Join-Path $Stage 'VERSION'))))) { throw 'Version mismatch' }
    foreach ($name in Get-LauncherFiles) {
        $hash = $m.files.PSObject.Properties[$name]
        if (!$hash -or $hash.Value -notmatch '^[0-9a-f]{64}$' -or
            (Get-FileHash -LiteralPath (Join-Path $Stage $name)).Hash -ne $hash.Value) { throw "File verification failed: $name" }
    }
    return $version
}

function Get-ReleaseAsset($Release,[string]$Name) {
    $assets = @($Release.assets | Where-Object { $_.name -ceq $Name -and $_.state -eq 'uploaded' })
    if ($assets.Count -ne 1) { throw "Missing release asset: $Name" }
    $uri = [uri]$assets[0].browser_download_url
    if ($uri.Scheme -ne 'https' -or $uri.Host -ne 'github.com' -or
        !$uri.AbsolutePath.StartsWith('/AlphonseZetta10/bf1_bot-Optimize/releases/download/',[StringComparison]::OrdinalIgnoreCase)) {
        throw 'Unexpected release asset URL'
    }
    return $uri
}

Assert-OrdinaryPath $journalPath
$lockPath = Join-Path $root '.bf1-update.lock'
Assert-OrdinaryPath $lockPath
$lock = [IO.File]::Open($lockPath,'OpenOrCreate','ReadWrite','None')
$stage = $null
try {
    Restore-InterruptedUpdate
    $current = Read-LauncherVersion ([IO.File]::ReadAllText((Join-Path $root 'VERSION')))
    $stage = Join-Path $root ('.bf1-update-'+[guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($stage)
    if ($PSCmdlet.ParameterSetName -eq 'Online') {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $headers=@{'User-Agent'='BF1BotSrvLauncher'; 'Accept'='application/vnd.github+json'}
        $release=Invoke-RestMethod -Uri 'https://api.github.com/repos/AlphonseZetta10/bf1_bot-Optimize/releases/latest' -Headers $headers -TimeoutSec 30
        $available=Read-LauncherVersion ($release.tag_name -replace '^v','')
        if ($available -le $current) { "Current version: $current"; return }
        $name="BF1BotSrvLauncher-v$available-win-x64.zip"
        $uri=Get-ReleaseAsset $release $name
        $sumUri=Get-ReleaseAsset $release "$name.sha256"
        if ($CheckOnly) { "Update available: $current -> $available"; return }
        $Archive=Join-Path $stage 'download.zip'
        $checksum=Join-Path $stage 'checksum.txt'
        Invoke-WebRequest -UseBasicParsing -Uri $sumUri -OutFile $checksum -TimeoutSec 30
        $Sha256=Read-Checksum ([IO.File]::ReadAllText($checksum))
        Invoke-WebRequest -UseBasicParsing -Uri $uri -OutFile $Archive -TimeoutSec 120
    } elseif (!$Sha256) {
        $Sha256=Read-Checksum ([IO.File]::ReadAllText((Resolve-Path -LiteralPath "$Archive.sha256").Path))
    }
    if ($Sha256 -notmatch '^[0-9a-f]{64}$') { throw 'Invalid expected SHA-256' }
    $new=Join-Path $stage 'new'
    $version=Expand-VerifiedPackage (Resolve-Path -LiteralPath $Archive).Path $Sha256 $new
    if ($available -and $version -ne $available) { throw 'Release tag and package version differ' }
    if ($version -lt $current) { throw "Downgrade refused: $version < $current" }
    if ($CheckOnly) { "Verified package: $version"; return }
    $existing=@()
    foreach ($name in $files) {
        $dst=Join-Path $root $name
        Assert-OrdinaryPath $dst
        if ([IO.File]::Exists($dst)) {
            $backup=Join-Path (Join-Path $stage 'before') $name
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($backup))
            [IO.File]::Copy($dst,$backup)
            $existing+=$name
        }
    }
    $marker=Join-Path $stage 'journal.tmp'
    [IO.File]::WriteAllText($marker,(@{stage=[IO.Path]::GetFileName($stage);existed=$existing}|ConvertTo-Json),$encoding)
    [IO.File]::Move($marker,$journalPath)
    try {
        foreach ($name in $files) {
            $dst=Join-Path $root $name
            $src=Join-Path $new $name
            [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dst))
            if ([IO.File]::Exists($dst)) { [IO.File]::Replace($src,$dst,[NullString]::Value) }
            else { [IO.File]::Move($src,$dst) }
        }
        [IO.File]::Delete($journalPath)
    } catch { Restore-InterruptedUpdate; throw }
    "Updated BF1BotSrvLauncher to $version"
} finally {
    try {
        if ($stage -and [IO.Directory]::Exists($stage) -and ![IO.File]::Exists($journalPath)) { Clear-Stage $stage }
    } finally { $lock.Dispose() }
}
