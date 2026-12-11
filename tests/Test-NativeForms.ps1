param([string]$Lazbuild='lazbuild')
$ErrorActionPreference='Stop'
$caseName='bf1-gui-accept-'+[guid]::NewGuid().ToString('N')
$parent=[IO.Path]::GetTempPath()
$case=Join-Path $parent $caseName
$repo=(Get-Location).Path
[void][IO.Directory]::CreateDirectory($case)
try {
  Copy-Item -LiteralPath src -Destination (Join-Path $case 'src') -Recurse
  $fixtureDir=Join-Path $case 'src'
  Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'TestNativeForms.lpr') -Destination (Join-Path $fixtureDir 'BF1Native.lpr') -Force
  Copy-Item -LiteralPath assets -Destination (Join-Path $case 'assets') -Recurse
  Copy-Item -LiteralPath VERSION -Destination $case
  $game=Join-Path $case 'fixture game'
  [void][IO.Directory]::CreateDirectory($game)
  [IO.File]::WriteAllText((Join-Path $game 'bf1.exe'),'')
  & $Lazbuild --widgetset=win32 (Join-Path $case 'src/BF1Native.lpi') | Select-Object -Last 8
  if ($LASTEXITCODE) { throw 'GUI test build failed' }
  $proc=Start-Process -FilePath (Join-Path $case 'build/BF1BotSrvLauncher.exe') -ArgumentList ('"'+$case+'" "'+$game+'"') -WindowStyle Hidden -PassThru
  if (!$proc.WaitForExit(12000)) { $proc.Kill(); $proc.WaitForExit(); throw 'GUI flow timed out' }
  if ($proc.ExitCode) { throw "GUI flow failed: $($proc.ExitCode)" }
  'PASS: native main form -> training-range preset -> edit dialog -> game files -> diagnostic history'
} finally {
  $actual=(Resolve-Path -LiteralPath $case).Path
  if ([IO.Path]::GetDirectoryName($actual) -eq $parent.TrimEnd('\') -and [IO.Path]::GetFileName($actual) -eq $caseName) {
    Remove-Item -LiteralPath $actual -Recurse -Force
  }
}
