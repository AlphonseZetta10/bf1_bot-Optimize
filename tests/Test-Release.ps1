param([Parameter(Mandatory)][string]$Package)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$package=(Resolve-Path -LiteralPath $Package).Path
$testName='bf1-release-'+[guid]::NewGuid().ToString('N')
$parent=[IO.Path]::GetTempPath()
$case=Join-Path $parent $testName
$root=Join-Path $case 'portable'
$sum=(Get-FileHash -LiteralPath $package).Hash
function Check([bool]$Condition,[string]$Message) { if (!$Condition) {throw $Message} }
try {
    [void][IO.Directory]::CreateDirectory($case)
    [IO.Compression.ZipFile]::ExtractToDirectory($package,$root)
    $version=[IO.File]::ReadAllText((Join-Path $root 'VERSION')).Trim()
    $updater=Join-Path $root 'tools/Update-Launcher.ps1'
    $preference=Join-Path $root '.lcl-game-directory'
    [IO.File]::WriteAllText($preference,'my game')
    $versionFile=Join-Path $root 'VERSION'
    [IO.File]::WriteAllText($versionFile,'0.0.1')
    $bad=$false
    try { & $updater -Archive $package -Sha256 ('0'*64) } catch {$bad=$true}
    Check ($bad -and [IO.File]::ReadAllText($versionFile) -eq '0.0.1') 'Digest failure changed installed state'
    & $updater -Archive $package -CheckOnly
    Check ([IO.File]::ReadAllText($versionFile) -eq '0.0.1') 'Check-only changed version'
    $hold=[IO.File]::Open((Join-Path $root 'assets/settings.json'),'Open','Read','Read')
    try {
        $failed=$false
        try { & $updater -Archive $package } catch {$failed=$true}
        Check ($failed -and [IO.File]::ReadAllText($versionFile) -eq '0.0.1') 'Failed update did not roll back'
    } finally {$hold.Dispose()}
    & $updater -Archive $package
    Check ([IO.File]::ReadAllText($versionFile).Trim() -eq $version) 'Local update failed'
    [IO.File]::WriteAllText($versionFile,'0.0.1')
    $assetName="BF1BotSrvLauncher-v$version-win-x64.zip"
    function Invoke-RestMethod {
        param($Uri,$Headers,$TimeoutSec)
        if ("$Uri" -notlike 'https://api.github.com/repos/AlphonseZetta10/bf1_bot-Optimize/*') {throw 'Unexpected metadata URL'}
        @{tag_name="v$version";assets=@(foreach ($n in $assetName,"$assetName.sha256") {
            @{name=$n;state='uploaded';browser_download_url="https://github.com/AlphonseZetta10/bf1_bot-Optimize/releases/download/v$version/$n"}
        })}
    }
    function Invoke-WebRequest {
        param([switch]$UseBasicParsing,$Uri,$OutFile,$TimeoutSec)
        if ("$Uri" -like '*.sha256') { [IO.File]::WriteAllText($OutFile,$sum) }
        else { [IO.File]::Copy($package,$OutFile) }
    }
    & $updater -CheckOnly
    & $updater
    Check ([IO.File]::ReadAllText($versionFile).Trim() -eq $version) 'Online fixture upgrade failed'
    Check ([IO.File]::ReadAllText($preference) -eq 'my game') 'User preferences changed'
    Check (!(Test-Path -LiteralPath (Join-Path $root '.bf1-update-journal.json'))) 'Stale update journal'
    'PASS: checksum rejection, check-only, locked-file rollback, local and simulated online update'
} finally {
    if (Test-Path -LiteralPath $case) {
        $actual=(Resolve-Path -LiteralPath $case).Path
        if ([IO.Path]::GetDirectoryName($actual) -eq $parent.TrimEnd('\') -and [IO.Path]::GetFileName($actual) -eq $testName) {
            Remove-Item -LiteralPath $actual -Recurse -Force
        }
    }
}
