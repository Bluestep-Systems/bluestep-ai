<#
.SYNOPSIS
  Finds the newest published BlueStep machine bootstrap and runs it.

.DESCRIPTION
  This is the launcher behind the one line people paste:

    irm https://raw.githubusercontent.com/Bluestep-Systems/bluestep-ai/main/bootstrap/install.ps1 | iex

  With options (iex cannot pass parameters; a script block can):

    & ([scriptblock]::Create((irm https://raw.githubusercontent.com/Bluestep-Systems/bluestep-ai/main/bootstrap/install.ps1))) -DryRun

  It carries no version number, so no page has one to forget. What it does:
    1. Lists the repo's bootstrap-v<X.Y.Z> tags and sorts them, newest first.
    2. Takes the newest one whose GitHub Release is published and is not marked pre-release.
       Marking a Release as pre-release is how a bad bootstrap is pulled back: the launcher
       then runs the one before it.
    3. Downloads bootstrap.ps1 at that tag, checks that the script names the same version, and
       runs it with the options it was given. The script loads tool-versions.json from its own
       tag, so the script and the versions it installs always belong together.

  It never runs the bootstrap from the main branch. When GitHub cannot be asked, it stops and
  runs nothing: it does not guess a version.

  Every option goes to bootstrap.ps1 as it is (-DryRun, -SkipGitHub, ...). The launcher has no
  options of its own; BLUESTEP_BOOTSTRAP_API and BLUESTEP_BOOTSTRAP_RAW replace the two GitHub
  addresses, for tests only.

.NOTES
  Keep this file small and pure ASCII (Windows PowerShell 5.1 reads a BOM-less file as ANSI).
  The body is one function called on the last line, so a download cut off halfway runs nothing.
  It runs on Windows PowerShell 5.1 and PowerShell 7.
#>

function Invoke-BlueStepInstall {
    $LauncherVersion = '1.0.0'
    $RepoSlug = 'Bluestep-Systems/bluestep-ai'
    $api = if ($env:BLUESTEP_BOOTSTRAP_API) { $env:BLUESTEP_BOOTSTRAP_API.TrimEnd('/') } else { "https://api.github.com/repos/$RepoSlug" }
    $raw = if ($env:BLUESTEP_BOOTSTRAP_RAW) { $env:BLUESTEP_BOOTSTRAP_RAW.TrimEnd('/') } else { "https://raw.githubusercontent.com/$RepoSlug" }
    $releasesPage = "https://github.com/$RepoSlug/releases?q=bootstrap"
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'

    function Stop-Install([string]$Why) {
        Write-Host ''
        Write-Host "BlueStep setup did not start: $Why" -ForegroundColor Red
        Write-Host 'Nothing was downloaded or changed. Try again in a few minutes.'
        Write-Host "If it keeps failing, the releases page has a command for one fixed version: $releasesPage"
    }

    function Get-Text([string]$Url) {
        $r = Invoke-WebRequest -Uri $Url -UseBasicParsing -Headers @{ 'User-Agent' = "bluestep-bootstrap-launcher/$LauncherVersion" }
        $c = $r.Content
        if ($c -is [byte[]]) { $c = [Text.Encoding]::UTF8.GetString($c) }
        return [string]$c
    }

    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
    try { [Net.WebRequest]::DefaultWebProxy.Credentials = [Net.CredentialCache]::DefaultNetworkCredentials } catch { }

    Write-Host "BlueStep setup launcher $LauncherVersion - looking for the newest published version..."

    # 1. The bootstrap tags, newest first. Only plain X.Y.Z counts.
    try {
        # Assigned first: Windows PowerShell 5.1's ConvertFrom-Json emits a JSON array as one
        # object, and the assignment is what unwraps it.
        $refs = (Get-Text "$api/git/matching-refs/tags/bootstrap-v") | ConvertFrom-Json
    } catch {
        Stop-Install "GitHub could not be asked for the list of versions ($($_.Exception.Message))."
        return 1
    }
    $versions = @(
        foreach ($r in @($refs)) {
            $m = [regex]::Match([string]$r.ref, '^refs/tags/bootstrap-v(\d+\.\d+\.\d+)$')
            if ($m.Success) { [version]$m.Groups[1].Value }
        }
    ) | Sort-Object -Descending
    if (-not $versions) {
        Stop-Install 'GitHub listed no bootstrap version.'
        return 1
    }

    # 2. The newest one with a published Release that is not a pre-release (at most 5 looked at).
    $picked = $null
    foreach ($v in @($versions | Select-Object -First 5)) {
        $tag = "bootstrap-v$v"
        try {
            $rel = (Get-Text "$api/releases/tags/$tag") | ConvertFrom-Json
        } catch {
            $status = $null
            try { $status = [int]$_.Exception.Response.StatusCode } catch { }
            if ($status -eq 404) { Write-Host "  $tag has no published Release: skipped."; continue }
            Stop-Install "GitHub could not be asked about $tag ($($_.Exception.Message))."
            return 1
        }
        if ($rel.draft -or $rel.prerelease) { Write-Host "  $tag is marked pre-release: skipped."; continue }
        $picked = [string]$v
        break
    }
    if (-not $picked) {
        Stop-Install 'none of the newest bootstrap versions has a published Release.'
        return 1
    }

    # 3. That tag's script. It must name the same version: it loads its versions file by it.
    $tag = "bootstrap-v$picked"
    $url = "$raw/$tag/bootstrap/bootstrap.ps1"
    try {
        $body = Get-Text $url
    } catch {
        Stop-Install "could not download $url ($($_.Exception.Message))."
        return 1
    }
    $m = [regex]::Match($body, '(?m)^\s*\$ScriptVersion\s*=\s*''(\d+\.\d+\.\d+)''')
    if (-not $m.Success -or $m.Groups[1].Value -ne $picked) {
        Stop-Install "the script at $tag does not say it is version $picked."
        return 1
    }
    Write-Host "Running BlueStep bootstrap $picked ($url)"
    Write-Host ''
    & ([scriptblock]::Create($body)) @args
}

# Exit with a code only when run as a file. Under iex an exit would close the caller's
# terminal, so there the function is just removed again.
$bsiFromFile = [bool]${function:Invoke-BlueStepInstall}.File
$bsiExitCode = Invoke-BlueStepInstall @args | Select-Object -Last 1
if ($bsiFromFile) { exit $bsiExitCode }
Remove-Item -Path function:Invoke-BlueStepInstall -ErrorAction SilentlyContinue
Remove-Variable -Name bsiExitCode, bsiFromFile -ErrorAction SilentlyContinue
