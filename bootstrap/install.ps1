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
    2. Takes the newest one whose GitHub Release is published and is not marked pre-release,
       and whose commit is on the main branch (a tag pushed by hand from elsewhere is skipped).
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

    function Stop-Install([string]$Why, [string]$Next = 'Try again in a few minutes.') {
        Write-Host ''
        Write-Host "BlueStep setup did not start: $Why" -ForegroundColor Red
        Write-Host "Nothing was downloaded or changed. $Next"
        Write-Host "If it keeps failing, the releases page has a command for one fixed version: $releasesPage"
    }

    function Get-HttpStatus($ErrorRecord) {
        try { return [int]$ErrorRecord.Exception.Response.StatusCode } catch { return 0 }
    }

    function Stop-ApiError($ErrorRecord, [string]$What) {
        # 403 and 429 are GitHub's limit on questions from one network address (60 an hour
        # without a sign-in), which an office behind one address can reach.
        $status = Get-HttpStatus $ErrorRecord
        if ($status -eq 403 -or $status -eq 429) {
            Stop-Install "GitHub is not answering this network for now ($What): too many requests came from its address." 'The limit clears within an hour: try again later, or from another network.'
        } else {
            Stop-Install "GitHub could not be asked $What ($($ErrorRecord.Exception.Message))."
        }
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
        Stop-ApiError $_ 'for the list of versions'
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

    # 2. The newest one with a published Release that is not a pre-release and whose commit is on
    #    main (at most 5 looked at).
    $picked = $null
    foreach ($v in @($versions | Select-Object -First 5)) {
        $tag = "bootstrap-v$v"
        try {
            $rel = (Get-Text "$api/releases/tags/$tag") | ConvertFrom-Json
        } catch {
            if ((Get-HttpStatus $_) -eq 404) { Write-Host "  $tag has no published Release: skipped."; continue }
            Stop-ApiError $_ "about $tag"
            return 1
        }
        if ($rel.draft -or $rel.prerelease) { Write-Host "  $tag is a draft or marked pre-release: skipped."; continue }
        # The tag's commit must be on main: CI tags only what a reviewed merge put there, so a
        # tag pushed by hand from another branch is never run. main...tag has ahead_by 0 exactly
        # when main already holds the tag's commit.
        try {
            $cmp = (Get-Text "$api/compare/main...$tag") | ConvertFrom-Json
        } catch {
            Stop-ApiError $_ "whether $tag is on the main branch"
            return 1
        }
        if ($null -eq $cmp.ahead_by -or [int]$cmp.ahead_by -ne 0) { Write-Host "  $tag is not on the main branch: skipped."; continue }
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
    $block = [scriptblock]::Create($body)

    # An option the picked version does not have (a newer option while an older version is the
    # published one) stops here, with the reason, instead of failing inside the script.
    $known = @()
    try { if ($block.Ast.ParamBlock) { $known = @($block.Ast.ParamBlock.Parameters | ForEach-Object { $_.Name.VariablePath.UserPath }) } } catch { $known = @() }
    if ($known.Count) {
        foreach ($a in $args) {
            if ($a -is [string] -and $a -match '^-([A-Za-z]\w*)') {
                $name = $Matches[1]
                if (-not @($known | Where-Object { $_ -like "$name*" }).Count) {
                    Stop-Install "bootstrap $picked, the newest published version, has no option -$name." 'Run the command without that option, or try again later if a newer version was just announced.'
                    return 1
                }
            }
        }
    }

    Write-Host "Running BlueStep bootstrap $picked ($url)"
    Write-Host ''
    # The script exits with its code only when run as a file. Run from here it puts the code in
    # this variable when the variable exists (bootstrap 1.6.0 and newer).
    $global:BlueStepBootstrapExitCode = $null
    try {
        & $block @args
        $code = $global:BlueStepBootstrapExitCode
    } finally {
        Remove-Variable -Name BlueStepBootstrapExitCode -Scope Global -ErrorAction SilentlyContinue
    }
    if ($null -ne $code) { return [int]$code }
}

# Exit with a code only when run as a file. Under iex an exit would close the caller's
# terminal, so there the function is just removed again.
$bsiFromFile = [bool]${function:Invoke-BlueStepInstall}.File
$bsiExitCode = Invoke-BlueStepInstall @args | Select-Object -Last 1
if ($bsiFromFile) { exit $bsiExitCode }
Remove-Item -Path function:Invoke-BlueStepInstall -ErrorAction SilentlyContinue
Remove-Variable -Name bsiExitCode, bsiFromFile -ErrorAction SilentlyContinue
