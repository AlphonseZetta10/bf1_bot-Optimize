$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../tools/component_version.ps1')

$root = Join-Path ([IO.Path]::GetTempPath()) ('bf1 version ' + [guid]::NewGuid().ToString('N'))
$versionPath = Join-Path $root 'VERSION'
$manifestPath = Join-Path $root 'manifest.json'
function Assert-InvalidBuildInfo {
    try { $null = Get-ComponentBuildInfo -Root $root }
    catch { return }
    throw 'Invalid build metadata was accepted.'
}

[void][IO.Directory]::CreateDirectory($root)
try {
    foreach ($invalid in 'v1.2.3','1.2','01.2.3','1.2.3-beta.02','1.2.3-rc.0','1.2.3-ALPHA.1',
                         '1.2.3+','1.2.3+one..two','65535.0.0',"1.2.3`n`n") {
        [IO.File]::WriteAllText($versionPath, $invalid)
        Assert-InvalidBuildInfo
    }
    foreach ($channel in 'alpha','beta','rc') {
        $version = "1.4.2-$channel.10+sdk.3"
        [IO.File]::WriteAllText($versionPath, "$version`r`n")
        $info = Get-ComponentBuildInfo -Root $root
        if ($info.channel -cne $channel -or $info.tag -cne "v$version" -or
            $info.windows_version -ne '1.4.2.0' -or $info.revision -ne 'unknown' -or
            $info.git_commit -ne 'unknown' -or $null -ne $info.dirty) { throw 'Invalid source metadata.' }
    }

    [IO.File]::WriteAllText($versionPath, '1.2.3')
    $release = @{version='1.2.3'; git_commit=('a1' * 20); dirty=$false; revision=('a1' * 6)}
    [IO.File]::WriteAllText($manifestPath, ($release | ConvertTo-Json))
    $info = Get-ComponentBuildInfo -Root $root
    if ($info.channel -ne 'stable' -or $info.revision -ne $release.revision -or $info.dirty -ne $false) {
        throw 'Cannot read release metadata.'
    }
    foreach ($bad in @(@{version='1.2.4'},@{dirty=$true},@{dirty='false'},@{development='false'},
                       @{git_commit='bad'},@{tag='v0'},@{revision='bad'},@{windows_version='1.2.4.0'})) {
        $invalid = $release.Clone()
        foreach ($key in $bad.Keys) { $invalid[$key] = $bad[$key] }
        [IO.File]::WriteAllText($manifestPath, ($invalid | ConvertTo-Json))
        Assert-InvalidBuildInfo
    }
    $release.development = $true
    $release.dirty = $true
    $release.revision += '-dirty'
    [IO.File]::WriteAllText($manifestPath, ($release | ConvertTo-Json))
    if ((Get-ComponentBuildInfo -Root $root).revision -ne $release.revision) { throw 'Invalid development revision.' }
    'PASS: component versions, release metadata and invalid inputs'

    if (Get-Command git.exe -CommandType Application -ErrorAction SilentlyContinue) {
        git -C $root init --quiet
        if ($LASTEXITCODE) { throw 'Cannot create temporary Git repository.' }
        git -C $root add -- VERSION manifest.json
        if ($LASTEXITCODE) { throw 'Cannot stage fixture files.' }
        git -C $root -c user.name=Test -c user.email=test@example.invalid -c commit.gpgsign=false commit -qm fixture
        if ($LASTEXITCODE) { throw 'Cannot commit fixture files.' }
        $sha = git -C $root rev-parse HEAD
        $info = Get-ComponentBuildInfo -Root $root
        if ($info.git_commit -ne $sha -or $info.revision -ne $sha.Substring(0,12) -or $info.dirty -ne $false) {
            throw 'Git checkout must take precedence over manifest.'
        }
        [IO.File]::WriteAllText((Join-Path $root 'new.txt'), 'test')
        if ((Get-ComponentBuildInfo -Root $root).revision -ne ($info.revision + '-dirty')) { throw 'Untracked file missed.' }
        git -C $root add -- new.txt
        if ($LASTEXITCODE -or !(Get-ComponentBuildInfo -Root $root).dirty) { throw 'Staged change missed.' }
        'PASS: Git revision and working tree state'
    }
} finally {
    $actual = (Resolve-Path -LiteralPath $root).Path
    if ($actual -eq [IO.Path]::GetFullPath($root) -and [IO.Path]::GetFileName($actual) -match '^bf1 version [0-9a-f]{32}$') {
        Remove-Item -LiteralPath $actual -Recurse -Force
    }
}
