function Get-ComponentGitOutput {
    param([string]$Root, [string]$Arguments)

    $process = [Diagnostics.Process]::new()
    try {
        $process.StartInfo.FileName = 'git.exe'
        $process.StartInfo.WorkingDirectory = $Root
        $process.StartInfo.Arguments = "--no-optional-locks $Arguments"
        $process.StartInfo.UseShellExecute = $false
        $process.StartInfo.CreateNoWindow = $true
        $process.StartInfo.RedirectStandardOutput = $true
        $process.StartInfo.RedirectStandardError = $true
        try { [void]$process.Start() } catch [ComponentModel.Win32Exception] { return }
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if (!$process.WaitForExit(15000)) {
            $process.Kill()
            return
        }
        # An empty string means clean. No output ($null) means Git failed.
        if ($process.ExitCode -eq 0) { return $stdout.Result.Trim() }
    } finally {
        $process.Dispose()
    }
}

function Get-ComponentBuildInfo {
    param([string]$Root = (Join-Path $PSScriptRoot '..'))

    $Root = (Resolve-Path -LiteralPath $Root -ErrorAction Stop).Path
    $lines = [IO.File]::ReadAllLines((Join-Path $Root 'VERSION'))
    $number = '(?:0|[1-9][0-9]*)'
    $pattern = "^(?<core>$number\.$number\.$number)" +
        '(?:-(?<channel>alpha|beta|rc)\.[1-9][0-9]*)?' +
        '(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$'
    if ($lines.Count -ne 1 -or $lines[0] -cnotmatch $pattern) {
        throw 'VERSION must contain one unprefixed version, optionally with -alpha.N, -beta.N or -rc.N and build metadata.'
    }
    $core = $Matches.core
    $channel = if ($Matches.channel) { $Matches.channel } else { 'stable' }
    foreach ($part in $core.Split('.')) {
        if ([int]$part -gt 65534) { throw 'Windows version components must be between 0 and 65534.' }
    }

    $shaPattern = '\A[0-9a-f]{40}(?:[0-9a-f]{24})?\z'
    $commit = $null
    $dirty = $null
    $manifest = $null
    $manifestPath = Join-Path $Root 'manifest.json'
    if (Test-Path -LiteralPath (Join-Path $Root '.git')) {
        $sha = Get-ComponentGitOutput $Root 'rev-parse --verify HEAD^{commit}'
        if ($sha -cmatch $shaPattern) {
            $commit = $sha
            $status = Get-ComponentGitOutput $Root 'status --porcelain=v1 --untracked-files=normal --ignore-submodules=none'
            if ($null -ne $status) { $dirty = $status.Length -gt 0 }
        }
    } elseif (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
        $manifest = [IO.File]::ReadAllText($manifestPath) | ConvertFrom-Json -ErrorAction Stop
        if ($null -eq $manifest -or $manifest.version -cne $lines[0]) {
            throw 'Package manifest version does not match VERSION.'
        }
        $commit = $manifest.git_commit
        $dirty = $manifest.dirty
        if ($null -ne $commit -and ($commit -isnot [string] -or $commit -cnotmatch $shaPattern)) {
            throw 'Invalid Git commit in package manifest.'
        }
        if ($null -ne $dirty -and $dirty -isnot [bool]) { throw 'Invalid dirty flag in package manifest.' }
        if ($manifest.PSObject.Properties['development'] -and $manifest.development -isnot [bool]) {
            throw 'Invalid development flag in package manifest.'
        }
        if (!$manifest.development -and (!$commit -or $dirty -ne $false)) {
            throw 'Release manifest requires a clean, identified source commit.'
        }
    }

    $revision = 'unknown'
    if ($commit -and $null -ne $dirty) {
        $revision = $commit.Substring(0, 12)
        if ($dirty) { $revision += '-dirty' }
    }
    if (!$commit) { $commit = 'unknown' }
    $info = [pscustomobject]@{
        version = $lines[0]
        tag = 'v' + $lines[0]
        channel = $channel
        windows_version = "$core.0"
        git_commit = $commit
        dirty = $dirty
        revision = $revision
    }
    if ($manifest) {
        foreach ($key in 'tag', 'channel', 'revision', 'windows_version') {
            if ($manifest.PSObject.Properties[$key] -and $manifest.$key -cne $info.$key) {
                throw "Inconsistent package manifest field: $key"
            }
        }
    }
    return $info
}

function New-AssemblyVersionSource {
    $info = Get-ComponentBuildInfo
    $source = [IO.Path]::GetTempFileName()
    try {
        $metadata = @"
using System.Reflection;
[assembly: AssemblyVersion("$($info.windows_version)")]
[assembly: AssemblyFileVersion("$($info.windows_version)")]
[assembly: AssemblyInformationalVersion(BF1Bot.ReleaseInfo.Version)]
[assembly: AssemblyDescription("git=$($info.git_commit) revision=$($info.revision)")]

namespace BF1Bot {
    internal static class ReleaseInfo {
        internal const string Version = "$($info.version)";
    }
}
"@
        [IO.File]::WriteAllText($source, $metadata, [Text.Encoding]::ASCII)
        return $source
    } catch {
        [IO.File]::Delete($source)
        throw
    }
}
