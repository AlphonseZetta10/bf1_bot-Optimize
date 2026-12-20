param(
    [string]$Compiler = 'fpc',
    [string]$Launcher = (Join-Path $PSScriptRoot '../build/lite/BF1BotSrvLauncher.exe')
)
$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path -LiteralPath $Launcher).Path
$root = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$parent = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$case = Join-Path $parent ('bf1-lcl-' + [guid]::NewGuid().ToString('N'))
$game = Join-Path $case ('game ' + [char]0x6e38 + [char]0x620f)
$null = New-Item -ItemType Directory -Path $game
function CheckExit([string]$Arguments, [int]$Expected) {
    $p = Start-Process -FilePath $exe -ArgumentList $Arguments -PassThru -WindowStyle Hidden
    if (!$p.WaitForExit(8000)) { throw "Launcher did not exit promptly" }
    if ($p.ExitCode -ne $Expected) { throw "Expected $Expected, got $($p.ExitCode) for $Arguments" }
}
function WaitForLaunch([string]$Prefix, [string[]]$Expected) {
    $limit = (Get-Date).AddSeconds(8)
    while (!(Test-Path -LiteralPath (Join-Path $game ($Prefix+'started')))) {
        if ((Get-Date) -gt $limit) { throw "Child did not start in game folder: $Prefix" }
        Start-Sleep -Milliseconds 100
    }
    $received = Get-Content -LiteralPath (Join-Path $game ($Prefix+'received.txt')) -Encoding utf8
    if (($received -join '|') -cne ($Expected -join '|')) { throw "Wrong arguments: $received" }
}
function FinishFixtures {
    [IO.File]::WriteAllText((Join-Path $game 'finish'), '')
    $fixtureExe = Join-Path $game 'bf1_no_drm.exe'
    $limit = (Get-Date).AddSeconds(5)
    while (Get-Process -Name bf1_no_drm -ErrorAction SilentlyContinue | Where-Object Path -eq $fixtureExe) {
        if ((Get-Date) -gt $limit) { throw 'Fixture did not exit' }
        Start-Sleep -Milliseconds 100
    }
    Remove-Item -LiteralPath (Join-Path $game 'finish')
}
try {
    $testSource = Join-Path $PSScriptRoot 'TestSteamInstallation.lpr'
    & $Compiler "-Fu$root/src" "-FE$case" "-FU$case" $testSource | Out-Host
    if ($LASTEXITCODE) { throw 'Could not build Steam detection test' }
    Push-Location -LiteralPath $case
    try {
        & (Join-Path $case 'TestSteamInstallation.exe')
        if ($LASTEXITCODE) { throw 'Steam detection test failed' }
    } finally { Pop-Location }
    'PASS: Steam default and external libraries, original executable and offline-only folders'
    $fixture = Join-Path $case 'bf1_no_drm.lpr'
    [IO.File]::WriteAllText($fixture, @'
program bf1_no_drm;
{$mode objfpc}{$apptype gui}
uses SysUtils, Windows;
var F: Text; I: Integer; Prefix: string;
begin
  Prefix:='';
  if ParamStr(1)='-server' then Prefix:='server-'
  else if ParamStr(1)='-Client.ServerIp' then Prefix:='join-';
  Assign(F,Prefix+'received.txt'); Rewrite(F); SetTextCodePage(F, CP_UTF8);
  Writeln(F, ParamCount);
  for I := 1 to ParamCount do Writeln(F,ParamStr(I));
  Close(F);
  Assign(F,Prefix+'started'); Rewrite(F); Close(F);
  for I := 1 to 300 do begin
    if FileExists('finish') then Break;
    Sleep(100);
  end;
end.
'@)
    & $Compiler "-FE$case" "-FU$case" $fixture | Out-Host
    if ($LASTEXITCODE) { throw 'Could not build test fixture' }
    Copy-Item -LiteralPath (Join-Path $case 'bf1_no_drm.exe') -Destination $game
    $argsText = '--root "' + $root + '" --play --game-dir "' + $game + '"'
    $base = '--root "' + $root + '" --game-dir "' + $game + '"'
    foreach ($invalid in '--play --server','--server --join localhost','--join',
            '--join 256.0.0.1','--join 127.0.0.1:0','--join 127.0.0.1:65536',
            '--join "127.0.0.1 -server"','--join 127.0.0.1:','--join 127.0.1') {
        CheckExit "$base $invalid" 2
    }
    CheckExit '--unknown' 2
    CheckExit ('--root "' + $root + '" --play --game-dir "' + (Join-Path $case 'missing') + '"') 1
    CheckExit ($argsText + ' --extra') 2
    CheckExit $argsText 1
    $msk = Join-Path $game 'dinput8.dll'
    [IO.File]::WriteAllText($msk, 'invalid')
    CheckExit $argsText 1
    CheckExit "$base --server" 1
    CheckExit "$base --join localhost" 1
    if (Test-Path -LiteralPath (Join-Path $game 'started')) { throw 'Missing or invalid MSK was accepted' }
    & $Compiler "-Fu$root/src" "-FE$case" "-FU$case" (Join-Path $PSScriptRoot 'TestInstallationReport.lpr') | Out-Host
    if ($LASTEXITCODE) { throw 'Could not build MSK fixture helper' }
    & (Join-Path $case 'TestInstallationReport.exe') --fixture
    if ($LASTEXITCODE) { throw 'Could not create MSK fixture' }
    Copy-Item -LiteralPath (Join-Path $case 'sample.bin') -Destination $msk -Force
    $digest = (Get-FileHash -LiteralPath $msk).Hash
    CheckExit $argsText 0
    WaitForLaunch '' @('0')
    CheckExit $argsText 1
    CheckExit "$base --join localhost" 1
    if ((Get-FileHash -LiteralPath $msk).Hash -ne $digest) { throw 'MSK was changed' }
    if ((Get-ChildItem -LiteralPath $game -File).Count -ne 4) { throw 'Unexpected game directory writes' }
    'PASS: stock MSK launch, Unicode path, no extra arguments, unchanged DLL, working directory and duplicate process'
    FinishFixtures
    CheckExit "$base --server" 0
    WaitForLaunch 'server-' @('1','-server')
    CheckExit "$base --server" 1
    CheckExit $argsText 1
    CheckExit "$base --join localhost" 0
    WaitForLaunch 'join-' @('2','-Client.ServerIp','127.0.0.1:25200')
    CheckExit "$base --join 127.0.0.1" 1
    FinishFixtures
    Remove-Item -LiteralPath (Join-Path $game 'join-started')
    CheckExit "$base --join 192.0.2.123:25201" 0
    WaitForLaunch 'join-' @('2','-Client.ServerIp','192.0.2.123:25201')
    FinishFixtures
    $client = Start-Process -FilePath (Join-Path $game 'bf1_no_drm.exe') -WorkingDirectory $game -ArgumentList '-Server.OutgoingFrequency 30' -PassThru -WindowStyle Hidden
    CheckExit "$base --join localhost" 1
    if ($client.HasExited) { throw 'Client fixture exited too early' }
    if ((Get-FileHash -LiteralPath $msk).Hash -ne $digest) { throw 'MSK was changed' }
    'PASS: headless server, local client coexistence, custom port, invalid addresses and duplicate guards'
} finally {
    FinishFixtures
    $actual = (Resolve-Path -LiteralPath $case).Path
    if ([IO.Path]::GetFullPath($actual) -eq [IO.Path]::GetFullPath($case) -and
        [IO.Path]::GetFileName($actual) -match '^bf1-lcl-[0-9a-f]{32}$' -and
        [IO.Path]::GetDirectoryName($actual) -eq $parent.TrimEnd('\')) {
        Remove-Item -LiteralPath $actual -Recurse -Force
    }
}
