param(
    [string]$Compiler = 'fpc',
    [string]$Lazbuild = 'lazbuild'
)
$ErrorActionPreference='Stop'
$root=(Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$lazPath=(Get-Command $Lazbuild -CommandType Application -ErrorAction Stop).Source
$units=Join-Path ([IO.Path]::GetDirectoryName($lazPath)) 'components/lazutils/lib/x86_64-win64'
$parent=[IO.Path]::GetTempPath()
$name='bf1-features-'+[guid]::NewGuid().ToString('N')
$out=[IO.Directory]::CreateDirectory((Join-Path $parent $name)).FullName
$previousTemp=$env:TEMP
$previousTmp=$env:TMP
$env:TEMP=$out
$env:TMP=$out
Push-Location -LiteralPath $root
try {
    foreach ($test in 'TestBotNames','TestInstallationReport','TestGameplaySettings','TestScenarios','TestDiagnosticExport','TestFrostyPacks') {
        & $Compiler "-Fu$root/src" "-Fu$units" "-FE$out" "-FU$out" (Join-Path $PSScriptRoot "$test.lpr") | Out-Host
        if ($LASTEXITCODE) { throw "Compile failed: $test" }
        & (Join-Path $out "$test.exe")
        if ($LASTEXITCODE) { throw "$test failed ($LASTEXITCODE)" }
    }
    & (Join-Path $PSScriptRoot 'Test-NativeForms.ps1') -Lazbuild $lazPath
} finally {
    Pop-Location
    $env:TEMP=$previousTemp
    $env:TMP=$previousTmp
    $actual=(Resolve-Path -LiteralPath $out).Path
    if ([IO.Path]::GetDirectoryName($actual) -eq $parent.TrimEnd('\') -and [IO.Path]::GetFileName($actual) -eq $name) {
        Remove-Item -LiteralPath $actual -Recurse -Force
    }
}
