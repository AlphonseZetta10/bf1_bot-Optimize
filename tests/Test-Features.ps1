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
    # Test-only PE fixtures and fault injection stay in a separate unit directory.
    $proxyTest = Join-Path $out 'proxy-test'
    [void][IO.Directory]::CreateDirectory($proxyTest)
    $testExe = Join-Path $proxyTest 'TestProxyDeployment.exe'
    $priorHash = $env:BF1BOT_PROXY_SHA256
    try {
        foreach ($phase in 'fixture','test') {
            & $Compiler -B -gl -dPROXY_TEST "-Fu$root/src" "-FE$proxyTest" "-FU$proxyTest" (Join-Path $PSScriptRoot 'TestProxyDeployment.lpr') | Out-Host
            if ($LASTEXITCODE) { throw "Proxy test compilation failed: $phase" }
            & $testExe $phase
            if ($LASTEXITCODE) { throw "Proxy test failed: $phase" }
            $env:BF1BOT_PROXY_SHA256 = (Get-FileHash -LiteralPath "$proxyTest/proxy/dinput8.dll").Hash
        }
        foreach ($stage in 'bf1bot.dll','dinput8.dll') {
            $case = [IO.Directory]::CreateDirectory((Join-Path $out $stage)).FullName
            Copy-Item -LiteralPath $testExe,"$proxyTest/proxy","$proxyTest/VERSION" -Destination $case -Recurse
            $manifest = @{ product='BF1BotSrvLauncher'; version='1.0.0'; files=@{'proxy/dinput8.dll'=$env:BF1BOT_PROXY_SHA256} }
            $manifest | ConvertTo-Json | Set-Content -LiteralPath "$case/manifest.json" -Encoding ASCII
            & "$case/TestProxyDeployment.exe" stop $stage
            if ($LASTEXITCODE -ne 73) { throw "Fault injection failed: $stage" }
            $expected = if ($stage -eq 'bf1bot.dll') { 'partial' } else { 'completed' }
            & "$case/TestProxyDeployment.exe" recover $expected
            if ($LASTEXITCODE) { throw "Recovery failed: $stage" }
        }
    } finally { $env:BF1BOT_PROXY_SHA256 = $priorHash }
    # The GUI test creates its own temporary directory and long-path fixtures.
    $env:TEMP=$previousTemp
    $env:TMP=$previousTmp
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
