param([string]$Lazbuild='lazbuild')
$ErrorActionPreference='Stop'
$caseName='bf1-gui-accept-'+[guid]::NewGuid().ToString('N')
$parent=[IO.Path]::GetTempPath()
$case=Join-Path $parent $caseName
$repo=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
[void][IO.Directory]::CreateDirectory($case)
try {
  Copy-Item -LiteralPath (Join-Path $repo 'src') -Destination (Join-Path $case 'src') -Recurse
  $fixtureDir=Join-Path $case 'src'
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'TestNativeForms.lpr') -Destination (Join-Path $fixtureDir 'BF1Native.lpr') -Force
  Copy-Item -LiteralPath (Join-Path $repo 'assets') -Destination (Join-Path $case 'assets') -Recurse
  Copy-Item -LiteralPath (Join-Path $repo 'VERSION') -Destination $case
  Copy-Item -LiteralPath (Join-Path $repo 'LICENSE') -Destination $case
  $game=Join-Path $case 'fixture game'
  [void][IO.Directory]::CreateDirectory($game)
  [IO.File]::WriteAllText((Join-Path $game 'bf1.exe'),'')
  & $Lazbuild --widgetset=win32 (Join-Path $case 'src/BF1Native.lpi') | Select-Object -Last 8
  if ($LASTEXITCODE) { throw 'GUI test build failed' }
  $proc=Start-Process -FilePath (Join-Path $case 'build/lite/BF1BotSrvLauncher.exe') -ArgumentList ('"'+$case+'" "'+$game+'"') -WindowStyle Hidden -PassThru
  if (!$proc.WaitForExit(12000)) { $proc.Kill(); $proc.WaitForExit(); throw 'GUI flow timed out' }
  if ($proc.ExitCode) { $message=Get-Content -LiteralPath (Join-Path $case 'gui-error.txt') -ErrorAction SilentlyContinue; throw "GUI flow failed: $($proc.ExitCode) $message" }
  'PASS: Lite forms, missing component, nickname save/cancel, all nine v0.4 options, unknown and missing fields, about and DPI layout'
} finally {
  $actual=(Resolve-Path -LiteralPath $case).Path
  if ([IO.Path]::GetDirectoryName($actual) -eq $parent.TrimEnd('\') -and [IO.Path]::GetFileName($actual) -eq $caseName) {
    Remove-Item -LiteralPath $actual -Recurse -Force
  }
}
