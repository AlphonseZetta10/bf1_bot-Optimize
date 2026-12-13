[CmdletBinding()]
param([string]$OutputDirectory, [string]$Lazbuild = 'lazbuild', [string]$Gcc = 'gcc.exe')
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'ReleaseLayout.ps1')
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$version = Read-LauncherVersion ([IO.File]::ReadAllText((Join-Path $root 'VERSION')))
$compiler = (Get-Command $Gcc -CommandType Application -ErrorAction Stop).Source
$proxy = Join-Path $root 'build/dinput8.dll'
& (Join-Path $root 'proxy/build.ps1') -Gcc $compiler -Out $proxy
if ((Get-Item -LiteralPath $proxy).VersionInfo.ProductVersion -cne $version.ToString()) {
    throw 'Proxy version does not match VERSION'
}
$previousDigest = $env:BF1BOT_PROXY_SHA256
$proxyDigest = (Get-FileHash -LiteralPath $proxy -Algorithm SHA256).Hash
try {
    $env:BF1BOT_PROXY_SHA256 = $proxyDigest
    & $Lazbuild --build-all --widgetset=win32 (Join-Path $root 'src/BF1Native.lpi') | Out-Host
    if ($LASTEXITCODE) { throw 'Launcher build failed' }
    $exe = [IO.File]::ReadAllBytes((Join-Path $root 'build/BF1BotSrvLauncher.exe'))
    if (![Text.Encoding]::ASCII.GetString($exe).Contains($proxyDigest)) { throw 'Missing embedded proxy digest' }
} finally { $env:BF1BOT_PROXY_SHA256 = $previousDigest }
if (!$OutputDirectory) { $OutputDirectory = Join-Path $root 'build/release' }
$folder = [IO.Directory]::CreateDirectory($OutputDirectory).FullName
$name = "BF1BotSrvLauncher-v$version-win-x64.zip"
$dest = Join-Path $folder $name
$token = [guid]::NewGuid().ToString('N')
$temp = Join-Path $folder "$name.$token.tmp"
$checksumTemp = "$temp.sha256"
$encoding = [Text.UTF8Encoding]::new($false)
try {
    $manifest = [ordered]@{ product='BF1BotSrvLauncher'; version=$version.ToString(); files=[ordered]@{} }
    $zip = [IO.Compression.ZipFile]::Open($temp,'Create')
    try {
        foreach ($relative in Get-LauncherFiles) {
            $source = Join-Path $root $relative
            if ($relative -eq 'BF1BotSrvLauncher.exe') { $source = Join-Path $root "build/$relative" }
            if ($relative -eq 'proxy/dinput8.dll') { $source = $proxy }
            $inputFile = [IO.File]::OpenRead($source)
            try {
                $manifest.files[$relative] = Get-StreamHash $inputFile
                if ($relative -eq 'proxy/dinput8.dll' -and $manifest.files[$relative] -ne $proxyDigest) {
                    throw 'Proxy changed during packaging'
                }
                $inputFile.Position = 0
                $entry = $zip.CreateEntry($relative).Open()
                try { $inputFile.CopyTo($entry) } finally { $entry.Dispose() }
            } finally { $inputFile.Dispose() }
        }
        $entry = $zip.CreateEntry('manifest.json').Open()
        try {
            $bytes = $encoding.GetBytes(($manifest | ConvertTo-Json -Depth 5))
            $entry.Write($bytes,0,$bytes.Length)
        } finally { $entry.Dispose() }
    } finally { $zip.Dispose() }
    $digest = (Get-FileHash -LiteralPath $temp -Algorithm SHA256).Hash.ToLowerInvariant()
    [IO.File]::WriteAllText($checksumTemp,"$digest  $name" + [Environment]::NewLine,$encoding)
    foreach ($pair in @(@($temp,$dest),@($checksumTemp,"$dest.sha256"))) {
        if ([IO.File]::Exists($pair[1])) { [IO.File]::Replace($pair[0],$pair[1],[NullString]::Value) }
        else { [IO.File]::Move($pair[0],$pair[1]) }
    }
    Write-Output $dest
} finally {
    [IO.File]::Delete($temp)
    [IO.File]::Delete($checksumTemp)
}
