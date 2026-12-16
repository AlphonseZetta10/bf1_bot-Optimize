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
    if ($p.ExitCode -ne $Expected) { throw "Expected $Expected, got $($p.ExitCode)" }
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
var F: Text; I: Integer;
begin
  Assign(F,'received.txt'); Rewrite(F); SetTextCodePage(F, CP_UTF8);
  Writeln(F, ParamCount);
  Writeln(F, UTF8Encode(UnicodeString(GetCommandLineW)));
  Close(F);
  Assign(F,'started'); Rewrite(F); Close(F);
  for I := 1 to 150 do begin
    if FileExists('finish') then Break;
    Sleep(100);
  end;
end.
'@)
    & $Compiler "-FE$case" "-FU$case" $fixture | Out-Host
    if ($LASTEXITCODE) { throw 'Could not build test fixture' }
    Copy-Item -LiteralPath (Join-Path $case 'bf1_no_drm.exe') -Destination $game
    $argsText = '--root "' + $root + '" --play --game-dir "' + $game + '"'
    CheckExit '--unknown' 2
    CheckExit ('--root "' + $root + '" --play --game-dir "' + (Join-Path $case 'missing') + '"') 1
    CheckExit ($argsText + ' --extra') 2
    CheckExit $argsText 1
    $msk = Join-Path $game 'dinput8.dll'
    [IO.File]::WriteAllText($msk, 'invalid')
    CheckExit $argsText 1
    if (Test-Path -LiteralPath (Join-Path $game 'started')) { throw 'Missing or invalid MSK was accepted' }
    & $Compiler "-Fu$root/src" "-FE$case" "-FU$case" (Join-Path $PSScriptRoot 'TestInstallationReport.lpr') | Out-Host
    if ($LASTEXITCODE) { throw 'Could not build MSK fixture helper' }
    & (Join-Path $case 'TestInstallationReport.exe') --fixture
    if ($LASTEXITCODE) { throw 'Could not create MSK fixture' }
    Copy-Item -LiteralPath (Join-Path $case 'sample.bin') -Destination $msk -Force
    $digest = (Get-FileHash -LiteralPath $msk).Hash
    CheckExit $argsText 0
    $ready = Join-Path $game 'started'
    $limit = (Get-Date).AddSeconds(8)
    while (!(Test-Path -LiteralPath $ready) -and (Get-Date) -lt $limit) { Start-Sleep -Milliseconds 100 }
    if (!(Test-Path -LiteralPath $ready)) { throw 'Wrong child working directory or child failed to start' }
    CheckExit $argsText 1
    $received = Join-Path $game 'received.txt'
    if ((Get-Content -LiteralPath $received -Encoding utf8)[0] -ne '0') { throw 'Vanilla received extra arguments' }
    if ((Get-FileHash -LiteralPath $msk).Hash -ne $digest) { throw 'MSK was changed' }
    if ((Get-ChildItem -LiteralPath $game -File).Count -ne 4) { throw 'Unexpected game directory writes' }
    'PASS: stock MSK launch, Unicode path, no extra arguments, unchanged DLL, working directory and duplicate process'
} finally {
    [IO.File]::WriteAllText((Join-Path $game 'finish'), '')
    $fixtureExe = Join-Path $game 'bf1_no_drm.exe'
    $limit = (Get-Date).AddSeconds(5)
    while ((Get-Process -Name bf1_no_drm -ErrorAction SilentlyContinue | Where-Object Path -eq $fixtureExe) -and (Get-Date) -lt $limit) { Start-Sleep -Milliseconds 100 }
    $actual = (Resolve-Path -LiteralPath $case).Path
    if ([IO.Path]::GetFullPath($actual) -eq [IO.Path]::GetFullPath($case) -and
        [IO.Path]::GetFileName($actual) -match '^bf1-lcl-[0-9a-f]{32}$' -and
        [IO.Path]::GetDirectoryName($actual) -eq $parent.TrimEnd('\')) {
        Remove-Item -LiteralPath $actual -Recurse -Force
    }
}
