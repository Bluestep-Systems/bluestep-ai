<#
.SYNOPSIS
  Tests bootstrap/install.ps1 (the launcher) against a local stand-in for GitHub.

.DESCRIPTION
  Starts tools/bootstrap-test/fake-github.mjs, points the launcher at it through
  BLUESTEP_BOOTSTRAP_API and BLUESTEP_BOOTSTRAP_RAW, and runs it under every PowerShell host on
  the machine (Windows PowerShell 5.1 and PowerShell 7 when present). The fake serves a stub
  bootstrap.ps1 that only prints what it was given, so nothing on the machine is changed.

  Run it from anywhere:  pwsh -NoProfile -File tools/bootstrap-test/launcher-test.ps1
  Exit code 0 when every case passes. Needs node on the PATH.
#>
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$launcher = Join-Path (Split-Path -Parent (Split-Path -Parent $here)) 'bootstrap\install.ps1'
$fake = Join-Path $here 'fake-github.mjs'

$hosts = @()
$ps51 = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
if (Test-Path -LiteralPath $ps51) { $hosts += $ps51 }
$pwsh = Get-Command pwsh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
if ($pwsh) { $hosts += $pwsh.Source }

$script:failed = 0
function Assert-Case([string]$Name, [bool]$Ok, [string]$Detail) {
    if ($Ok) { Write-Host "ok   $Name" } else { Write-Host "FAIL $Name`n     $Detail"; $script:failed++ }
}

function Start-Fake([bool]$Mismatch, [string]$ExitCode = '') {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = (Get-Command node -CommandType Application | Select-Object -First 1).Source
    $psi.Arguments = '"' + $fake + '" "' + $launcher + '"'
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.EnvironmentVariables['FAKE_MISMATCH'] = $(if ($Mismatch) { '1' } else { '' })
    $psi.EnvironmentVariables['FAKE_EXIT'] = $ExitCode
    $p = [System.Diagnostics.Process]::Start($psi)
    $line = $p.StandardOutput.ReadLine()
    if ($line -notmatch '^PORT (\d+)$') { try { $p.Kill() } catch { }; throw "fake-github did not start: $line" }
    return [pscustomobject]@{ Process = $p; Port = [int]$Matches[1] }
}

function Invoke-Host([string]$Shell, [string]$Command, [int]$Port) {
    # Runs $Command in a new $Shell with the launcher pointed at the fake. Returns Code and Text.
    $env:BLUESTEP_BOOTSTRAP_API = "http://127.0.0.1:$Port/api"
    $env:BLUESTEP_BOOTSTRAP_RAW = "http://127.0.0.1:$Port/raw"
    try {
        $out = & $Shell -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command $Command 2>&1
        return [pscustomobject]@{ Code = $LASTEXITCODE; Text = (($out | ForEach-Object { "$_" }) -join "`n") }
    } finally {
        Remove-Item Env:BLUESTEP_BOOTSTRAP_API, Env:BLUESTEP_BOOTSTRAP_RAW -ErrorAction SilentlyContinue
    }
}

# ASCII and parse check of the launcher (the parser of the host running this test).
$tokens = $null; $errors = $null
[void][System.Management.Automation.Language.Parser]::ParseFile($launcher, [ref]$tokens, [ref]$errors)
Assert-Case 'install.ps1 parses' (-not $errors.Count) (($errors | ForEach-Object { $_.Message }) -join '; ')
$bytes = [IO.File]::ReadAllBytes($launcher)
Assert-Case 'install.ps1 is pure ASCII' (-not ($bytes | Where-Object { $_ -gt 127 } | Select-Object -First 1)) 'a byte above 0x7F'

$f = Start-Fake $false
try {
    $rawUrl = "http://127.0.0.1:$($f.Port)/raw/main/bootstrap/install.ps1"
    foreach ($h in $hosts) {
        $n = Split-Path -Leaf $h

        $r = Invoke-Host $h "& '$launcher'; exit `$LASTEXITCODE" $f.Port
        Assert-Case "$n file: picks 1.10.0 (above 1.9.0; pre-release, draft, no-Release and off-main tags skipped), exit 0" ($r.Code -eq 0 -and $r.Text -match '1\.14\.0 is not on the main branch' -and $r.Text -match 'STUB bootstrap 1\.10\.0 DryRun=False' -and $r.Text -match '1\.11\.0 is a draft or marked pre-release' -and $r.Text -match '1\.13\.0 is a draft or marked pre-release' -and $r.Text -match '1\.12\.0 has no published Release') "exit $($r.Code)`n$($r.Text)"

        $r = Invoke-Host $h "& '$launcher' -NoSuchOption; exit `$LASTEXITCODE" $f.Port
        Assert-Case "$n file: an option the picked version lacks stops the run, exit 1" ($r.Code -eq 1 -and $r.Text -match 'has no option -NoSuchOption' -and $r.Text -notmatch 'STUB') "exit $($r.Code)`n$($r.Text)"

        $r = Invoke-Host $h "& '$launcher' -Dry; exit `$LASTEXITCODE" $f.Port
        Assert-Case "$n file: a shortened option name still passes" ($r.Text -match 'STUB bootstrap 1\.10\.0 DryRun=True') $r.Text

        $r = Invoke-Host $h "& '$launcher' -DryRun -VersionsFile 'C:\x y\v.json'; exit `$LASTEXITCODE" $f.Port
        Assert-Case "$n file: options reach the bootstrap" ($r.Text -match 'STUB bootstrap 1\.10\.0 DryRun=True SkipGitHub=False VersionsFile=C:\\x y\\v\.json') $r.Text

        $r = Invoke-Host $h "`$ProgressPreference='SilentlyContinue'; irm '$rawUrl' | iex; 'AFTER-IEX'" $f.Port
        Assert-Case "$n irm | iex: runs the stub and leaves the shell open" ($r.Text -match 'STUB bootstrap 1\.10\.0 DryRun=False' -and $r.Text -match 'AFTER-IEX') $r.Text

        $r = Invoke-Host $h "`$ProgressPreference='SilentlyContinue'; & ([scriptblock]::Create((irm '$rawUrl'))) -DryRun -SkipGitHub" $f.Port
        Assert-Case "$n scriptblock form: options reach the bootstrap" ($r.Text -match 'STUB bootstrap 1\.10\.0 DryRun=True SkipGitHub=True') $r.Text
    }
} finally {
    try { $f.Process.Kill() } catch { }
}

# GitHub cannot be reached: the port the fake just left.
foreach ($h in $hosts) {
    $n = Split-Path -Leaf $h
    $r = Invoke-Host $h "& '$launcher'; exit `$LASTEXITCODE" $f.Port
    Assert-Case "$n GitHub unreachable: stops, runs nothing, exit 1" ($r.Code -eq 1 -and $r.Text -match 'did not start' -and $r.Text -notmatch 'STUB') "exit $($r.Code)`n$($r.Text)"
}

# The bootstrap's exit code comes back through the launcher.
$f = Start-Fake $false '3'
try {
    foreach ($h in $hosts) {
        $n = Split-Path -Leaf $h
        $r = Invoke-Host $h "& '$launcher'; exit `$LASTEXITCODE" $f.Port
        Assert-Case "$n file: the bootstrap's exit code (3) is the launcher's" ($r.Code -eq 3 -and $r.Text -match 'STUB bootstrap 1\.10\.0') "exit $($r.Code)`n$($r.Text)"
        $r = Invoke-Host $h "`$ProgressPreference='SilentlyContinue'; irm 'http://127.0.0.1:$($f.Port)/raw/main/bootstrap/install.ps1' | iex; 'LEFT=' + [bool](Get-Variable BlueStepBootstrapExitCode -Scope Global -ErrorAction SilentlyContinue)" $f.Port
        Assert-Case "$n irm | iex: no variable is left in the shell" ($r.Text -match 'LEFT=False') $r.Text
    }
} finally {
    try { $f.Process.Kill() } catch { }
}

# The script at the tag names another version.
$f = Start-Fake $true
try {
    foreach ($h in $hosts) {
        $n = Split-Path -Leaf $h
        $r = Invoke-Host $h "& '$launcher'; exit `$LASTEXITCODE" $f.Port
        Assert-Case "$n version mismatch: refused, exit 1" ($r.Code -eq 1 -and $r.Text -match 'does not say it is version 1\.10\.0' -and $r.Text -notmatch 'STUB') "exit $($r.Code)`n$($r.Text)"
    }
} finally {
    try { $f.Process.Kill() } catch { }
}

if ($script:failed) { Write-Host "$script:failed case(s) failed"; exit 1 }
Write-Host "all launcher cases passed under: $(($hosts | ForEach-Object { Split-Path -Leaf $_ }) -join ', ')"
exit 0
