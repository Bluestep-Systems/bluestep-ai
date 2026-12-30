<#
.SYNOPSIS
  BlueStep machine bootstrap for Windows: installs the tools the BlueStep agent plugins need,
  per user, with no admin rights.

.DESCRIPTION
  Run it in your own terminal (never from an agent). What it does, in order:
    1. Detects the OS, architecture and the agent tools present (Claude Code CLI, Claude desktop
       app, Cursor, Codex), prints its own version and opens a log file under
       %USERPROFILE%\.bluestep\bootstrap\.
    2. Loads tool-versions.json (pinned versions, download URLs, SHA-256) from this script's own
       release tag, or from -Ref / -VersionsFile.
    3. For node, git, gh (only with -Internal), b6p, b6p-legacy and the Claude Code CLI: a copy that works and is at or above the
       minimum is left alone (never downgraded), except the script's own copy of node, gh or b6p
       under %LOCALAPPDATA%\BlueStep\tools\, which is brought up to the pinned version when it is
       older ("updated"). A missing, old or broken one is downloaded at the
       pinned version, its SHA-256 is checked against tool-versions.json BEFORE it is unpacked or
       run, and it is installed per user under %LOCALAPPDATA%\BlueStep\tools\ (Git and the Claude
       CLI use their own per-user installers). The user PATH and this session's PATH are updated.
       If another copy still wins in a new shell, the item is reported as "needs you".
   3b. Git author: b6p 1.0 saves every push as a git commit under a name and email. When
       "git config --global" has no user.name or user.email, asks for your name and work email
       once and sets them there. Enter on an empty line skips it; nothing is ever guessed.
    4. GitHub login, only with -Internal: everything outside BlueStep's staff tools is public and
       installs without a GitHub account. When gh is not signed in, asks first: Enter signs in, S skips (no GitHub
       account, or no way to sign in now). The sign-in runs "gh auth login --web" with gh's
       keyboard closed: gh prints a one-time code, this script opens the browser, and Esc in
       this window stops the wait. Then "gh auth setup-git", so git can read private repos. A skipped
       sign-in stops nothing: the BlueStep sign-in and the public plugins still run.

  Every point where you must act shows a "YOUR TURN (n of N)" block with a beep, and the
  window title says "Waiting for you". Anything that takes more than a few seconds says what
  it is doing and prints "still working... N s" every 10 seconds.
    5. Platform token: kept by b6p, which the gateway MCP gets it from. Keeps a token b6p
       already holds when the gateway accepts it ("b6p auth status --check"). Otherwise moves an
       older B6PT_TOKEN user variable into b6p when the gateway accepts it. Otherwise offers the
       browser sign-in: "b6p auth login" runs in this console (b6p shows a one-time code, you
       allow the sign-in in the browser, and b6p stores a token of its own; its questions are
       yours to answer), then "b6p auth status --check" confirms the gateway takes it. The second
       choice, for a computer with no browser (or when the sign-in does not finish): asks for a
       token with hidden input, checks it against the gateway, and stores it in b6p ("b6p auth
       set", token on its stdin). No environment variable is written; an existing B6PT_TOKEN is
       left alone (Cursor still reads it) and the summary says it can be removed.
    6. Plugins, for each agent tool found:
       - Claude Code (CLI and desktop app, which share ~\.claude): reads the "bluestep"
         marketplace registration first. Absent -> "claude plugin marketplace add" (user scope).
         Registered under the repo's old name, from managed settings, or from another source ->
         left exactly as it is, and the plugins install against it. A marketplace is never
         removed (that uninstalls its plugins and deletes their saved data). Then installs
         bluestep-tools and core-tools at user scope when they are not installed yet, and the
         opt-ins you choose: phi-guard, one-tools (only with -Internal; private: the GitHub login must be able to
         read its repo first; if not, you are told whom to ask and the rest goes on; with no
         GitHub sign-in at all it is not offered), and
         bluestep-one (asked only when one-tools is not chosen: one-tools needs it, so it then
         comes with it). Which plugin needs which, and the lowest version each must be at, come
         from tool-versions.json ("requires", "min"); a plugin is installed only once what it
         requires is at its minimum. A plugin installed below its minimum is updated ("claude
         plugin update"), then installed again so any dependency the new version adds is
         installed too, and turned off again if you had turned it off. Last, auto-update is
         turned on for the bluestep marketplace (and bluestep-internal, with one-tools):
         "autoUpdate": true on its extraKnownMarketplaces entry in your ~\.claude\settings.json.
         The file is rewritten with two-space indents, and a backup of it as it was before the
         run is kept next to it. A value you set yourself, on or off, is left as it is.
       - Codex: the same read-first rule for its marketplace, then "codex plugin add" for
         bluestep-tools and phi-guard if chosen (one-tools is Claude Code only). Codex asks you to
         trust each plugin's hooks once: Plugins -> the plugin -> Review -> trust.
       - Cursor: has no command for this; the report lists the clicks.
    7. Report: one table (item, status, detail), the script version, the log file, and the next
       step: quit the app fully, reopen it, open your project folder and run /b6p-setup.

  It never asks for elevation, never edits the machine PATH, never uses setx, and writes no
  secret to the screen or the log.

  Statuses in the report: ok (already fine, nothing changed), installed (done by this run),
  updated (a plugin below its minimum version, or this script's own copy of a tool below the
  pinned version, brought up to date by this run), would install
  and would update (dry run), needs you (a step only you can do; the detail says which), needs
  IT, failed, skipped.

.PARAMETER DryRun
  Read-only: detect, resolve and print what would be downloaded and installed, whether a GitHub
  login is needed, and whether a token and a b6p login are stored. Nothing is downloaded, no
  prompt is shown, the token is not sent anywhere, and nothing is written except the log file.

.PARAMETER VersionsFile
  Path to a local tool-versions.json, instead of the one at this script's release tag.

.PARAMETER Ref
  Git ref (branch, tag or commit) of Bluestep-Systems/bluestep-ai to load tool-versions.json from,
  instead of this script's release tag. Ignored when -VersionsFile is given.

.PARAMETER Internal
  For BlueStep staff. Also installs gh, offers the GitHub login (step 4), and asks about
  one-tools, which lives in a private repo. Without it none of the three is mentioned, since
  everything else is public. An installed one-tools, or this script's own copy of gh, is still
  kept up to date without it.

.PARAMETER SkipToken
  Skip the GitHub login and platform token steps (steps 4-5). Both are reported as skipped.

.PARAMETER SkipGitHub
  With -Internal: skip only the GitHub login (step 4). The BlueStep sign-in and the public
  plugins still run; one-tools (a private repo) is not offered. Without -Internal it changes
  nothing: there is no GitHub login to skip.

.PARAMETER SkipGitAuthor
  Skip the git author step (step 3b): your name and work email are not asked for. Reported as
  skipped. The step also skips itself when no one can answer (input is redirected).

.PARAMETER SkipPlugins
  Skip the plugin step (step 6). Also skips installing the Claude Code CLI, which only that step
  needs.

.PARAMETER PhiGuard
  Install the phi-guard opt-in plugin (Claude Code, Codex; Cursor gets the click) without asking.

.PARAMETER OneTools
  Install the one-tools opt-in plugin (Claude Code only) without asking. Implies -Internal. Needs read access to its
  private repo with your GitHub login.

.PARAMETER BluestepOne
  Install the bluestep-one opt-in plugin (Claude Code only) without asking, for building BlueStep
  One components without one-tools. With one-tools it is installed anyway.

.PARAMETER NoOptIns
  Do not ask about the opt-in plugins and do not install them. -PhiGuard, -OneTools and
  -BluestepOne still win for the one they name. Opt-ins already installed are kept either way
  (and still updated when below their minimum).

.EXAMPLE
  # Run from a file you downloaded, checked and read:
  powershell -NoProfile -ExecutionPolicy Bypass -File .\bootstrap.ps1 -DryRun

.EXAMPLE
  # One-liner with no options (install.ps1 finds the newest published bootstrap and runs it):
  irm https://raw.githubusercontent.com/Bluestep-Systems/bluestep-ai/main/bootstrap/install.ps1 | iex

.EXAMPLE
  # One-liner with options (iex cannot pass parameters; a script block can):
  & ([scriptblock]::Create((irm https://raw.githubusercontent.com/Bluestep-Systems/bluestep-ai/main/bootstrap/install.ps1))) -DryRun

.NOTES
  Exit code (when run as a file): 0 when no item failed, also when some items say "needs you"
  or "needs IT"; 1 when any item failed or the run stopped early.
  This file must stay pure ASCII: Windows PowerShell 5.1 reads a BOM-less file as ANSI.
  The whole body is one function called on the last line, so a download cut off halfway runs
  nothing.
#>
param(
    [switch]$DryRun,
    [string]$VersionsFile,
    [string]$Ref,
    [switch]$SkipToken,
    [switch]$SkipGitHub,
    [switch]$SkipGitAuthor,
    [switch]$SkipPlugins,
    [switch]$PhiGuard,
    [switch]$OneTools,
    [switch]$BluestepOne,
    [switch]$NoOptIns,
    [switch]$Internal
)

function Invoke-BlueStepBootstrap {
    param(
        [switch]$DryRun,
        [string]$VersionsFile,
        [string]$Ref,
        [switch]$SkipToken,
        [switch]$SkipGitHub,
        [switch]$SkipGitAuthor,
        [switch]$SkipPlugins,
        [switch]$PhiGuard,
        [switch]$OneTools,
        [switch]$BluestepOne,
        [switch]$NoOptIns,
        [switch]$Internal
    )

    # Keep in step with bootstrap/version.json (the script cannot read that file under iex).
    $ScriptVersion = '1.7.0'
    $TokenDocsUrl = 'https://gateway.bluestep.net/support/docs/Building/Authentication-and-tokens/Create-a-platform-token'
    $RepoSlug = 'Bluestep-Systems/bluestep-ai'
    $VersionsPathInRepo = 'plugins/bluestep-tools/skills/b6p-setup/assets/tool-versions.json'
    $GatewayUrl = 'https://gateway.bluestep.net/mcp'
    # The marketplace this repo serves. Its old repo name still works through GitHub's redirect
    # (docs/decisions/tooling-repo-consolidation.md, phase 2), so a registration under it is kept.
    $MarketplaceName = 'bluestep'
    $OldRepoSlug = 'Bluestep-Systems/bspecs'

    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'

    # Only one-tools needs a GitHub account (its repo is private), so only staff are asked for one.
    $staff = [bool]($Internal -or $OneTools)

    # ---------------------------------------------------------------- run state

    $results = New-Object System.Collections.Generic.List[object]   # item, status, detail (report: task 6)
    $secrets = New-Object System.Collections.Generic.List[string]   # values Hide-Secret removes (token: task 5)
    $agents = [ordered]@{}                                          # agent tools found (step 6)
    $optIns = @{}                                                   # opt-in choices, asked once per run
    $runFlags = @{}                                                 # facts the report needs (one-tools ready)
    $turnState = @{ Used = 0; Last = ''; Planned = (New-Object System.Collections.Generic.List[string]) }   # YOUR TURN numbering
    $logFile = $null
    $toolsRoot = Join-Path $env:LOCALAPPDATA 'BlueStep\tools'
    $sessionPathBefore = $env:Path

    # ---------------------------------------------------------------- log and redaction

    function Register-Secret([string]$Value) {
        # Task 5 registers the token here as soon as it is read, before anything can print it.
        if ($Value -and $Value.Length -ge 4 -and -not $secrets.Contains($Value)) { $secrets.Add($Value) }
    }

    function Hide-Secret([string]$Text) {
        if ($null -eq $Text) { return '' }
        $out = $Text
        foreach ($s in $secrets) { $out = $out.Replace($s, '[redacted]') }
        # Token shapes, in case one reaches a message without being registered first.
        $out = [regex]::Replace($out, '\b(b6pt_|b6p_[gto]_)[A-Za-z0-9_\-\.]+', '$1[redacted]')
        $out = [regex]::Replace($out, '\b(gh[pousr]_|github_pat_)[A-Za-z0-9_]+', '$1[redacted]')
        $out = [regex]::Replace($out, '(?i)(authorization:\s*(bearer|token|basic)\s+)\S+', '$1[redacted]')
        return $out
    }

    function Write-Log([string]$Message, [string]$Level = 'info') {
        $clean = Hide-Secret $Message
        if ($logFile) {
            $line = '{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $clean
            try { [IO.File]::AppendAllText($logFile, $line + [Environment]::NewLine, (New-Object Text.UTF8Encoding($false))) } catch { }
        }
    }

    function Say([string]$Message, [string]$Level = 'info') {
        Write-Log $Message $Level
        $clean = Hide-Secret $Message
        switch ($Level) {
            'warn'  { Write-Host $clean -ForegroundColor Yellow }
            'error' { Write-Host $clean -ForegroundColor Red }
            'step'  { Write-Host ''; Write-Host $clean -ForegroundColor Cyan }
            'ok'    { Write-Host $clean -ForegroundColor Green }
            default { Write-Host $clean }
        }
    }

    function Add-Result([string]$Item, [string]$Status, [string]$Detail) {
        # Status: ok | installed | updated | would install | would update | needs you | needs IT |
        # failed | skipped
        $results.Add([pscustomobject]@{ Item = $Item; Status = $Status; Detail = (Hide-Secret $Detail) })
        $level = switch ($Status) { 'ok' { 'ok' } 'installed' { 'ok' } 'updated' { 'ok' } 'failed' { 'error' } 'needs you' { 'warn' } 'needs IT' { 'warn' } default { 'info' } }
        Say ('  {0}: {1} - {2}' -f $Item, $Status, $Detail) $level
    }

    # ---------------------------------------------------------------- progress (waits the user can see)

    function Write-Activity([string]$What, [string]$Eta) {
        # One plain line before anything that can take more than a few seconds, so a silent wait
        # does not look stuck. It goes to the log too; the heartbeats below do not.
        if ($Eta) { Say "    $What - $Eta..." } else { Say "    $What..." }
    }

    function Wait-WithHeartbeat([scriptblock]$Until, [int]$TimeoutSec = 0, [scriptblock]$Note) {
        # Calls $Until (which itself waits up to about a second) until it returns $true, printing
        # "still working... N s" every 10 s to the console only. $Note may add a short text (e.g.
        # MB so far). $TimeoutSec 0 = no limit. Returns $true when done, $false on timeout.
        $hbClock = [Diagnostics.Stopwatch]::StartNew()
        $hbNext = 10
        while (-not (& $Until)) {
            $hbSec = $hbClock.Elapsed.TotalSeconds
            if ($TimeoutSec -gt 0 -and $hbSec -ge $TimeoutSec) {
                Write-Log ('    stopped waiting after {0} s' -f [int]$hbSec)
                return $false
            }
            if ($hbSec -ge $hbNext) {
                $hbExtra = ''
                if ($Note) { try { $hbExtra = [string](& $Note) } catch { $hbExtra = '' } }
                Write-Host ('      still working... {0} s{1}' -f $hbNext, $hbExtra) -ForegroundColor DarkGray
                $hbNext += 10
            }
        }
        Write-Log ('    finished after {0} s' -f [int]$hbClock.Elapsed.TotalSeconds)
        return $true
    }

    function Wait-NetTask($Task, [int]$TimeoutSec, [scriptblock]$Note) {
        # A .NET Task (WebClient download or upload) with heartbeats. WaitAny never throws for a
        # faulted task; the caller reads IsFaulted / Exception afterwards.
        $tasks = [Threading.Tasks.Task[]]@($Task)
        return (Wait-WithHeartbeat { [Threading.Tasks.Task]::WaitAny($tasks, 1000) -ge 0 } $TimeoutSec $Note)
    }

    # ---------------------------------------------------------------- your turn (questions)

    # Every point where the user must act shows the same block: a rule, "YOUR TURN (n of N) -
    # <title>", plain lines, then the question. n counts the blocks shown so far; N is n plus
    # the ones still planned (Get-PlannedTurns), so a skipped one lowers N instead of leaving
    # a gap. A retry of the same question keeps its number.

    function Get-TurnNumber([string]$Key) {
        if ($null -eq $turnState) { return @(1, 1) }
        if ($turnState.Last -ne $Key) {
            $turnState.Used++
            $turnState.Last = $Key
            [void]$turnState.Planned.Remove($Key)
        }
        return @($turnState.Used, ($turnState.Used + $turnState.Planned.Count))
    }

    function Skip-Turn([string[]]$Keys) {
        if ($null -eq $turnState) { return }
        foreach ($k in $Keys) { [void]$turnState.Planned.Remove($k) }
    }

    function Get-RuleWidth {
        $w = 72
        try { if (-not [Console]::IsOutputRedirected) { $w = $Host.UI.RawUI.WindowSize.Width - 1 } } catch { $w = 72 }
        if ($w -lt 40) { $w = 40 }
        if ($w -gt 120) { $w = 120 }
        return $w
    }

    function Show-TurnBlock([string]$Key, [string]$Title, [string[]]$Lines) {
        $num = Get-TurnNumber $Key
        $heading = 'YOUR TURN ({0} of {1}) - {2}' -f $num[0], $num[1], $Title
        Write-Log $heading
        Write-Host ''
        Write-Host ('=' * (Get-RuleWidth)) -ForegroundColor Yellow
        Write-Host $heading -ForegroundColor Black -BackgroundColor Yellow
        Write-Host ''
        foreach ($l in $Lines) { Write-Host (Hide-Secret $l) }
    }

    function Send-Attention {
        # A beep, only when a person is at a real console (never in a dry run or with redirected
        # output; a host without a console throws, which is ignored).
        if ($DryRun) { return }
        try { if (-not [Console]::IsOutputRedirected -and -not [Console]::IsInputRedirected) { [Console]::Beep() } } catch { }
    }

    function Enter-TurnWait([string]$Title) {
        # Beep and "Waiting for you: <title>" in the window title. Returns the old title for
        # Exit-TurnWait ($null when the title could not be read or set).
        if ($DryRun) { return $null }
        Send-Attention
        $old = $null
        try { $old = $Host.UI.RawUI.WindowTitle; $Host.UI.RawUI.WindowTitle = "Waiting for you: $Title" } catch { $old = $null }
        return $old
    }

    function Exit-TurnWait($Old) {
        if ($null -ne $Old) { try { $Host.UI.RawUI.WindowTitle = $Old } catch { } }
    }

    function Read-TurnAnswer([string]$Title, [string]$Question, [switch]$Secure) {
        # The question on its own line, while the title says we wait. Read-Host errors (no
        # terminal) reach the caller.
        Write-Host ''
        $old = Enter-TurnWait $Title
        try {
            if ($Secure) { return (Read-Host -Prompt $Question -AsSecureString) }
            return (Read-Host -Prompt $Question)
        } finally {
            Exit-TurnWait $old
        }
    }

    function Write-TurnEcho([string]$Text) {
        Write-Host ''
        Write-Host "-> $Text" -ForegroundColor Green
        Write-Log "-> $Text"
    }

    # ---------------------------------------------------------------- versions

    function ConvertTo-VersionParts([string]$Text) {
        # Accepts "v26.13.0", "git version 2.56.0.windows.4", "gh version 2.103.3 (...)",
        # "2.1.318 (Claude Code)". Returns an int array, or $null when no version is found.
        if (-not $Text) { return $null }
        $t = $Text -replace '\.windows\.', '.'
        $m = [regex]::Match($t, '\d+(\.\d+)+')
        if (-not $m.Success) { return $null }
        # A part too long for a number (a commit hash that happens to look like one) is no version.
        try { return ,([long[]]($m.Value.Split('.') | ForEach-Object { [long]$_ })) } catch { return $null }
    }

    function Compare-Version([string]$A, [string]$B) {
        # -1 / 0 / 1, part by part, missing parts count as 0 (git has four parts).
        $pa = ConvertTo-VersionParts $A
        $pb = ConvertTo-VersionParts $B
        $n = [Math]::Max($pa.Length, $pb.Length)
        for ($i = 0; $i -lt $n; $i++) {
            $x = if ($i -lt $pa.Length) { $pa[$i] } else { 0 }
            $y = if ($i -lt $pb.Length) { $pb[$i] } else { 0 }
            if ($x -lt $y) { return -1 }
            if ($x -gt $y) { return 1 }
        }
        return 0
    }

    function Get-VersionString([string]$Text) {
        $p = ConvertTo-VersionParts $Text
        if ($null -eq $p) { return $null }
        return ($p -join '.')
    }

    # ---------------------------------------------------------------- processes

    function ConvertTo-ArgString([string]$Arg) {
        if ($Arg -eq '') { return '""' }
        if ($Arg -notmatch '[\s"]') { return $Arg }
        return '"' + ($Arg -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
    }

    function Invoke-Captured([string]$FilePath, [string[]]$ArgumentList = @(), [int]$TimeoutSec = 60, [string]$StdinText, [string]$Activity, [string]$Eta) {
        # Runs a program with stdout/stderr captured and a timeout, so a stub that waits for
        # input or opens a window cannot hang the run. Never pass a secret in $ArgumentList;
        # a secret goes in $StdinText, which is written to the program's stdin and then closed.
        # With $Activity, prints "<Activity> - <Eta>..." first and a heartbeat every 10 s.
        $quoted = @($ArgumentList | ForEach-Object { ConvertTo-ArgString $_ })
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $ext = [IO.Path]::GetExtension($FilePath).ToLowerInvariant()
        if ($ext -eq '.cmd' -or $ext -eq '.bat') {
            $psi.FileName = $env:ComSpec
            $psi.Arguments = '/d /s /c "' + (ConvertTo-ArgString $FilePath) + ' ' + ($quoted -join ' ') + '"'
        } else {
            $psi.FileName = $FilePath
            $psi.Arguments = ($quoted -join ' ')
        }
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.RedirectStandardInput = $true
        $psi.CreateNoWindow = $true
        # Windows PowerShell 5.1 (.NET Framework) opens the child's stdin with the console input
        # encoding and writes its preamble first: on a UTF-8 console that is a BOM in front of
        # the text. Switch to UTF-8 without a BOM while the process starts, then put it back.
        $savedInputEncoding = $null
        if ($StdinText) {
            try {
                if ([Console]::InputEncoding.GetPreamble().Length -gt 0) {
                    $savedInputEncoding = [Console]::InputEncoding
                    [Console]::InputEncoding = New-Object Text.UTF8Encoding($false)
                }
            } catch { $savedInputEncoding = $null }
        }
        try {
            $p = [System.Diagnostics.Process]::Start($psi)
        } catch {
            return [pscustomobject]@{ ExitCode = -1; Output = ''; Error = $_.Exception.Message; TimedOut = $false; Started = $false }
        } finally {
            if ($savedInputEncoding) { try { [Console]::InputEncoding = $savedInputEncoding } catch { } }
        }
        $outTask = $p.StandardOutput.ReadToEndAsync()
        $errTask = $p.StandardError.ReadToEndAsync()
        if ($StdinText) {
            try { $p.StandardInput.Write($StdinText); $p.StandardInput.Flush() } catch { }
        }
        try { $p.StandardInput.Close() } catch { }
        if ($Activity) {
            Write-Activity $Activity $Eta
            $finished = Wait-WithHeartbeat { $p.WaitForExit(1000) } $TimeoutSec
        } else {
            $finished = $p.WaitForExit($TimeoutSec * 1000)
        }
        if (-not $finished) {
            try { $p.Kill() } catch { }
            return [pscustomobject]@{ ExitCode = -1; Output = ''; Error = "timed out after $TimeoutSec s"; TimedOut = $true; Started = $true }
        }
        $p.WaitForExit()
        return [pscustomobject]@{
            ExitCode = $p.ExitCode; Output = $outTask.Result; Error = $errTask.Result; TimedOut = $false; Started = $true
        }
    }

    function Test-ToolCopy([string]$Path) {
        # Runs "<path> --version". Returns Works, Version, Note. A copy that does not start, exits
        # non-zero, times out or prints no version is broken (e.g. a Store alias stub).
        $r = Invoke-Captured $Path @('--version') 30
        $text = (($r.Output, $r.Error) -join "`n").Trim()
        $first = ($text -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1)
        if (-not $r.Started) { return [pscustomobject]@{ Works = $false; Version = $null; Note = "does not start: $($r.Error)" } }
        if ($r.TimedOut) { return [pscustomobject]@{ Works = $false; Version = $null; Note = $r.Error } }
        $v = Get-VersionString $text
        if ($r.ExitCode -ne 0 -or -not $v) {
            return [pscustomobject]@{ Works = $false; Version = $v; Note = "--version exit $($r.ExitCode): $first" }
        }
        return [pscustomobject]@{ Works = $true; Version = $v; Note = $first }
    }

    # ---------------------------------------------------------------- PATH

    function Split-PathList([string]$Value) {
        if (-not $Value) { return @() }
        return @($Value.Split(';') | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }

    function Get-NormalDir([string]$Dir) {
        try { $e = [Environment]::ExpandEnvironmentVariables($Dir) } catch { $e = $Dir }
        return $e.Trim().TrimEnd('\').ToLowerInvariant()
    }

    function Get-MachinePathRaw {
        $k = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SYSTEM\CurrentControlSet\Control\Session Manager\Environment', $false)
        if (-not $k) { return '' }
        try { return [string]$k.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) } finally { $k.Close() }
    }

    function Get-UserPathRaw {
        $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $false)
        if (-not $k) { return '' }
        try { return [string]$k.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames) } finally { $k.Close() }
    }

    function Get-NewShellDirs {
        # What a shell started now would get: machine PATH first, then user PATH, expanded.
        $dirs = @()
        foreach ($d in (Split-PathList (Get-MachinePathRaw)) + (Split-PathList (Get-UserPathRaw))) {
            $dirs += [Environment]::ExpandEnvironmentVariables($d)
        }
        return $dirs
    }

    function Find-InNewShell([string]$Name) {
        $exts = @(Split-PathList $env:PATHEXT)
        if ($exts.Count -eq 0) { $exts = @('.COM', '.EXE', '.BAT', '.CMD') }
        foreach ($d in Get-NewShellDirs) {
            foreach ($x in $exts) {
                try {
                    $c = Join-Path $d ($Name + $x)
                    if (Test-Path -LiteralPath $c -PathType Leaf) { return $c }
                } catch { }
            }
        }
        return $null
    }

    function Test-OnMachinePath([string]$Dir) {
        $n = Get-NormalDir $Dir
        foreach ($d in Split-PathList (Get-MachinePathRaw)) { if ((Get-NormalDir $d) -eq $n) { return $true } }
        return $false
    }

    function Send-EnvironmentChange {
        # Tells Explorer and other running programs that the user environment changed, so apps
        # started afterwards from the Start menu see the new PATH (what setx does, without setx).
        if (-not ('BlueStepBootstrap.NativeMethods' -as [type])) {
            Add-Type -Namespace BlueStepBootstrap -Name NativeMethods -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
'@
        }
        $out = [UIntPtr]::Zero
        # HWND_BROADCAST = 0xffff, WM_SETTINGCHANGE = 0x1A, SMTO_ABORTIFHUNG = 0x2
        [void][BlueStepBootstrap.NativeMethods]::SendMessageTimeout([IntPtr]0xffff, 0x1A, [UIntPtr]::Zero, 'Environment', 2, 5000, [ref]$out)
    }

    function Add-UserPathEntry([string]$Dir) {
        # Appends $Dir to the user PATH if it is not there. Reads the raw value (keeps %VAR%
        # entries) and writes it back as REG_EXPAND_SZ. Returns $true when it changed something.
        $n = Get-NormalDir $Dir
        $raw = Get-UserPathRaw
        foreach ($d in Split-PathList $raw) { if ((Get-NormalDir $d) -eq $n) { return $false } }
        if ($DryRun) { Say "    would add to the user PATH: $Dir"; return $false }
        $new = if ($raw -and $raw.Trim()) { $raw.TrimEnd(';') + ';' + $Dir } else { $Dir }
        $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
        if (-not $k) { $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Environment') }
        try { $k.SetValue('Path', $new, [Microsoft.Win32.RegistryValueKind]::ExpandString) } finally { $k.Close() }
        try { Send-EnvironmentChange } catch { Write-Log "WM_SETTINGCHANGE broadcast failed: $($_.Exception.Message)" 'warn' }
        Say "    added to the user PATH: $Dir"
        return $true
    }

    function Add-SessionPathEntry([string]$Dir, [switch]$Front) {
        # This session only, so later steps of the run find the copy just installed.
        $n = Get-NormalDir $Dir
        $rest = @(Split-PathList $env:Path | Where-Object { (Get-NormalDir $_) -ne $n })
        if ($Front) { $env:Path = (@($Dir) + $rest) -join ';' } else { $env:Path = ($rest + @($Dir)) -join ';' }
    }

    function Sync-SessionPath {
        # A terminal opened before an earlier run (or before an installer) misses new user PATH
        # entries. Append whatever a new shell would have, so this run sees what a new shell sees.
        $have = @{}
        foreach ($d in Split-PathList $env:Path) { $have[(Get-NormalDir $d)] = $true }
        $added = 0
        foreach ($d in Get-NewShellDirs) {
            $n = Get-NormalDir $d
            if (-not $have.ContainsKey($n)) { $env:Path = $env:Path.TrimEnd(';') + ';' + $d; $have[$n] = $true; $added++ }
        }
        if ($added) { Write-Log "session PATH: appended $added entr(ies) from the registry PATH" }
    }

    # ---------------------------------------------------------------- downloads

    function New-EmptyDir([string]$Parent, [string]$Prefix) {
        $d = Join-Path $Parent ($Prefix + '-' + [Guid]::NewGuid().ToString('N').Substring(0, 8))
        [void](New-Item -ItemType Directory -Path $d -Force)
        return $d
    }

    function Remove-DirQuiet([string]$Dir) {
        if ($Dir -and (Test-Path -LiteralPath $Dir)) { try { Remove-Item -LiteralPath $Dir -Recurse -Force } catch { Write-Log "could not remove ${Dir}: $($_.Exception.Message)" 'warn' } }
    }

    function New-WebClient {
        # WebClient uses the system proxy (WebRequest.DefaultWebProxy, which main gives the
        # user's own credentials) on Windows PowerShell 5.1 and on PowerShell 7, and its Task
        # methods let the run print heartbeats while it waits.
        $wc = New-Object System.Net.WebClient
        $wc.Headers['User-Agent'] = "bluestep-bootstrap/$ScriptVersion (WindowsPowerShell)"
        return $wc
    }

    function Get-NetTaskError($Task) {
        # The WebException (or other error) inside a faulted Task.
        if ($Task.Exception -and $Task.Exception.InnerException) { return $Task.Exception.InnerException }
        return $Task.Exception
    }

    function Receive-WebFile([string]$Url, [string]$File, [int]$TimeoutSec = 1800) {
        # Throws with the reason when the download fails or takes longer than $TimeoutSec.
        $wc = New-WebClient
        try {
            $task = $wc.DownloadFileTaskAsync([Uri]$Url, $File)
            $sizeNote = {
                if (Test-Path -LiteralPath $File -PathType Leaf) {
                    $mb = (Get-Item -LiteralPath $File).Length / 1MB
                    if ($mb -ge 0.1) { return (' ({0} MB so far)' -f [Math]::Round($mb, 1).ToString([Globalization.CultureInfo]::InvariantCulture)) }
                }
                return ''
            }
            if (-not (Wait-NetTask $task $TimeoutSec $sizeNote)) {
                try { $wc.CancelAsync() } catch { }
                throw "no end after $TimeoutSec s"
            }
            if ($task.IsFaulted) { throw (Get-NetTaskError $task).Message }
            if ($task.IsCanceled) { throw 'cancelled' }
        } finally {
            $wc.Dispose()
        }
    }

    function Get-VerifiedDownload([string]$Url, [string]$Sha256, [string]$Dir, [string]$What, [string]$Eta) {
        # Downloads into its own empty folder and checks the SHA-256 from tool-versions.json
        # before the caller unpacks or runs anything. Throws with the URL on any failure.
        if ($Url -notmatch '^https://') { throw "refusing a non-HTTPS URL: $Url" }
        $name = [IO.Path]::GetFileName(([Uri]$Url).AbsolutePath)
        $file = Join-Path $Dir $name
        $label = if ($What) { $What } else { $name }
        $time = if ($Eta) { $Eta } else { 'about a minute' }
        Write-Log "    downloading $Url"
        Write-Activity "Downloading $label" $time
        try {
            Receive-WebFile $Url $file
        } catch {
            throw "download failed: $Url : $($_.Exception.Message)"
        }
        $got = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash
        if ($got -ine $Sha256) {
            Remove-Item -LiteralPath $file -Force -ErrorAction SilentlyContinue
            throw "SHA-256 mismatch for $Url (expected $Sha256, got $got); nothing was installed from it"
        }
        Say "    SHA-256 ok ($($got.Substring(0, 12).ToLowerInvariant())...)"
        return $file
    }

    function Expand-ZipTo([string]$Zip, [string]$Dest) {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [IO.Compression.ZipFile]::ExtractToDirectory($Zip, $Dest)
    }

    function Set-ToolFolder([string]$Source, [string]$Target) {
        # Replaces our own folder for a tool (never anything outside %LOCALAPPDATA%\BlueStep\tools).
        # A swap: the old folder is set aside, the new one is moved in, and only then is the old
        # one deleted. When the new one cannot be moved in, the old one goes back, so a failed
        # update never leaves the tool missing. A failure here sets ReplaceFailed, which is how
        # Invoke-ToolStep tells "could not replace a working copy" from a bad download.
        $old = $null
        try {
            if (Test-Path -LiteralPath $Target) {
                $old = $Target + '.old-' + (Get-Date -Format 'yyyyMMddHHmmss')
                Rename-Item -LiteralPath $Target -NewName (Split-Path -Leaf $old)
            }
            [IO.Directory]::Move($Source, $Target)
        } catch {
            $err = $_
            $runFlags.ReplaceFailed = $true
            if ($old -and (Test-Path -LiteralPath $old)) {
                try {
                    if (Test-Path -LiteralPath $Target) { Remove-Item -LiteralPath $Target -Recurse -Force }
                    Rename-Item -LiteralPath $old -NewName (Split-Path -Leaf $Target)
                } catch { Write-Log "could not put $old back as ${Target}: $($_.Exception.Message)" 'warn' }
            }
            throw $err
        }
        # A file still in use (a running node.exe) stays behind in the old folder; the next
        # run removes it (Remove-StaleToolFolders).
        if ($old) { Remove-DirQuiet $old }
    }

    function Remove-StaleToolFolders {
        # Old tool folders an earlier run could not delete, because a program in them was running.
        if ($DryRun -or -not (Test-Path -LiteralPath $toolsRoot)) { return }
        foreach ($d in @(Get-ChildItem -LiteralPath $toolsRoot -Directory -Filter '*.old-*' -ErrorAction SilentlyContinue)) { Remove-DirQuiet $d.FullName }
    }

    function Find-Exe([string]$Root, [string]$Exe) {
        if (-not (Test-Path -LiteralPath $Root)) { return $null }
        $hit = Get-ChildItem -LiteralPath $Root -Filter $Exe -Recurse -File -ErrorAction SilentlyContinue |
            Sort-Object { $_.FullName.Length } | Select-Object -First 1
        if ($hit) { return $hit.FullName }
        return $null
    }

    # ---------------------------------------------------------------- per-tool install

    function Install-ZipTool([string]$Tool, [string]$Exe, $Asset, $Meta) {
        $dl = New-EmptyDir (Join-Path $toolsRoot '.download') $Tool
        $stage = New-EmptyDir (Join-Path $toolsRoot '.staging') $Tool
        try {
            $zip = Get-VerifiedDownload $Asset.url $Asset.sha256 $dl $Meta.Label $Meta.DlEta
            Write-Activity "Unpacking $($Meta.Label)" 'a few seconds'
            Expand-ZipTo $zip $stage
            # A zip with one top folder (node-vX-win-x64\) is flattened into tools\<tool>.
            $root = $stage
            $items = @(Get-ChildItem -LiteralPath $stage -Force)
            if ($items.Count -eq 1 -and $items[0].PSIsContainer) { $root = $items[0].FullName }
            if (-not (Find-Exe $root $Exe)) { throw "$Exe not found in $($Asset.url)" }
            $target = Join-Path $toolsRoot $Tool
            Set-ToolFolder $root $target
            $exePath = Find-Exe $target $Exe
            return (Split-Path -Parent $exePath)
        } finally {
            Remove-DirQuiet $dl
            Remove-DirQuiet $stage
        }
    }

    function Install-ExeTool([string]$Tool, [string]$Exe, $Asset, $Meta) {
        $dl = New-EmptyDir (Join-Path $toolsRoot '.download') $Tool
        try {
            $file = Get-VerifiedDownload $Asset.url $Asset.sha256 $dl $Meta.Label $Meta.DlEta
            $target = Join-Path $toolsRoot $Tool
            [void](New-Item -ItemType Directory -Path $target -Force)
            # Copied next to the old file first, then moved over it in one step, so a copy cut
            # off halfway never replaces a working exe.
            $new = Join-Path $target ($Exe + '.new')
            try {
                Copy-Item -LiteralPath $file -Destination $new -Force
                Move-Item -LiteralPath $new -Destination (Join-Path $target $Exe) -Force
            } catch {
                $err = $_
                $runFlags.ReplaceFailed = $true
                Remove-Item -LiteralPath $new -Force -ErrorAction SilentlyContinue
                throw $err
            }
            return $target
        } finally {
            Remove-DirQuiet $dl
        }
    }

    function Get-GitInstallLocation {
        # Where Git for Windows' installer says Git lives (its Inno Setup uninstall entry), user
        # entry first. $null when there is none.
        $sub = 'Software\Microsoft\Windows\CurrentVersion\Uninstall\Git_is1'
        foreach ($hive in [Microsoft.Win32.Registry]::CurrentUser, [Microsoft.Win32.Registry]::LocalMachine) {
            $k = $null
            try {
                $k = $hive.OpenSubKey($sub)
                if ($k) {
                    $v = [string]$k.GetValue('Inno Setup: App Path')
                    if (-not $v) { $v = [string]$k.GetValue('InstallLocation') }
                    if ($v) { return $v.TrimEnd('\') }
                }
            } catch { } finally { if ($k) { $k.Close() } }
        }
        return $null
    }

    function Install-GitTool($Asset, $Meta) {
        # Git for Windows' own installer, per user (Run 1: /VERYSILENT /NORESTART /CURRENTUSER,
        # no UAC, installs under %LOCALAPPDATA%\Programs\Git and adds its cmd folder to the user PATH).
        # The installer reuses the folder of an earlier Git install it finds in the registry (a
        # machine-wide Git in Program Files, first seen on a CI runner), so the per-user folder is
        # always passed with /DIR, which wins over the remembered one.
        $target = Join-Path $env:LOCALAPPDATA 'Programs\Git'
        $dl = New-EmptyDir (Join-Path $toolsRoot '.download') 'git'
        try {
            $file = Get-VerifiedDownload $Asset.url $Asset.sha256 $dl $Meta.Label $Meta.DlEta
            $instArgs = @($Asset.args | ForEach-Object { [string]$_ })
            if (-not ($instArgs | Where-Object { $_ -like '/DIR=*' })) { $instArgs += "/DIR=$target" }
            Write-Log "    running the Git installer: $([IO.Path]::GetFileName($file)) $($instArgs -join ' ')"
            $r = Invoke-Captured $file $instArgs 1200 -Activity 'Installing Git (no window opens)' -Eta 'about a minute'
            if ($r.ExitCode -ne 0) { throw "Git installer exit $($r.ExitCode) $($r.Error)" }
            $cmdDir = Join-Path $target 'cmd'
            if (Test-Path -LiteralPath (Join-Path $cmdDir 'git.exe')) { return $cmdDir }
            # Not where we asked: say where it went instead of a bare "missing".
            $actual = Get-GitInstallLocation
            if ($actual -and (Test-Path -LiteralPath (Join-Path $actual 'cmd\git.exe'))) {
                Say "    the Git installer used $actual (the folder of an earlier Git install), not $target" 'warn'
                return (Join-Path $actual 'cmd')
            }
            $where = if ($actual) { "; the installer reports its folder as $actual, left by an earlier Git install" } else { '' }
            throw "the Git installer finished but git.exe is not in $cmdDir$where"
        } finally {
            Remove-DirQuiet $dl
        }
    }

    function Install-ClaudeTool($Asset, [string]$Pinned, $Meta) {
        # Anthropic's binary, checked against our pin, then "claude.exe install <version>" sets up
        # the launcher under %USERPROFILE%\.local\bin (Run 1: a bare "install" moves to latest,
        # and it does not touch the user PATH, so the caller adds it).
        $dl = New-EmptyDir (Join-Path $toolsRoot '.download') 'claude'
        try {
            $file = Get-VerifiedDownload $Asset.url $Asset.sha256 $dl $Meta.Label $Meta.DlEta
            Write-Log "    running: claude.exe install $Pinned"
            $r = Invoke-Captured $file @('install', $Pinned) 1200 -Activity "Setting up the Claude Code CLI $Pinned" -Eta 'about a minute'
            Write-Log ("claude install output: " + (($r.Output, $r.Error) -join ' ').Trim())
            if ($r.ExitCode -ne 0) { throw "claude.exe install exit $($r.ExitCode): $((($r.Output, $r.Error) -join ' ').Trim())" }
            return (Join-Path $env:USERPROFILE '.local\bin')
        } finally {
            Remove-DirQuiet $dl
        }
    }

    function Invoke-ToolStep([string]$Tool, $Spec, [string]$Pair) {
        # One item: resolve, keep or install, then resolve again as a new shell would.
        $meta = @{
            # Label and DlEta: what the progress lines call it, and a rough download time.
            node   = @{ Exe = 'node.exe';   Kind = 'zip';       OurDir = (Join-Path $toolsRoot 'node');                  Label = 'Node.js';         DlEta = 'under a minute' }
            git    = @{ Exe = 'git.exe';    Kind = 'installer'; OurDir = (Join-Path $env:LOCALAPPDATA 'Programs\Git\cmd'); Label = 'Git';             DlEta = 'about a minute' }
            gh     = @{ Exe = 'gh.exe';     Kind = 'zip';       OurDir = (Join-Path $toolsRoot 'gh');                    Label = 'GitHub CLI (gh)'; DlEta = 'under a minute' }
            b6p    = @{ Exe = 'b6p.exe';    Kind = 'exe';       OurDir = (Join-Path $toolsRoot 'b6p');                   Label = 'b6p';             DlEta = 'under a minute' }
            # Temporary: b6p 0.8.2 for orgs without the git-only web release; removed once every
            # namespace has it. Its own name, so it never shadows b6p 1.0.
            'b6p-legacy' = @{ Exe = 'b6p-legacy.exe'; Kind = 'exe'; OurDir = (Join-Path $toolsRoot 'b6p-legacy');  Label = 'b6p-legacy (b6p 0.8.2)'; DlEta = 'under a minute' }
            claude = @{ Exe = 'claude.exe'; Kind = 'claude';    OurDir = (Join-Path $env:USERPROFILE '.local\bin');      Label = 'Claude Code CLI'; DlEta = 'one to three minutes' }
        }[$Tool]
        $min = [string]$Spec.min
        $pinned = [string]$Spec.pinned
        Say "[$Tool] minimum $min, pinned $pinned" 'step'

        # 1. What this shell resolves today.
        $cmd = Get-Command $Tool -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        $why = $null
        $updateFrom = $null   # set when our own copy works but is older than the pin
        if ($cmd) {
            $t = Test-ToolCopy $cmd.Source
            Say "    found $($cmd.Source): $(if ($t.Version) { $t.Version } else { 'no version' })"
            Write-Log "    $Tool --version: $($t.Note)"
            if ($t.Works -and (Compare-Version $t.Version $min) -ge 0) {
                # A copy this script installed (node, gh, b6p under BlueStep\tools) follows the
                # pin, so running the script again is how it is updated. Anyone else's copy at
                # or above the minimum is left alone.
                $ours = ($meta.Kind -eq 'zip' -or $meta.Kind -eq 'exe') -and
                    ((Get-NormalDir (Split-Path -Parent $cmd.Source)) + '\').StartsWith((Get-NormalDir $meta.OurDir) + '\')
                if (-not $ours -or (Compare-Version $t.Version $pinned) -ge 0) {
                    Add-Result $Tool 'ok' "$($t.Version) at $($cmd.Source)"
                    return
                }
                $updateFrom = $t.Version
            }
            $why = if ($updateFrom) { "our own copy is $updateFrom; the tested version is now $pinned" }
                elseif (-not $t.Works) { "broken ($($t.Note))" } else { "$($t.Version) is below $min" }
        } else {
            $why = 'not found'
        }
        Say "    $why"

        # 2. Our own copy may already be there (a run stopped before the PATH edit).
        $ourExe = Find-Exe $meta.OurDir $meta.Exe
        if ($ourExe -and -not $updateFrom -and $ourExe -ne $cmd.Source) {
            $t = Test-ToolCopy $ourExe
            if ($t.Works -and (Compare-Version $t.Version $min) -ge 0) {
                Say "    our copy is already installed: $ourExe ($($t.Version))"
                $binDir = Split-Path -Parent $ourExe
                if ($DryRun) {
                    [void](Add-UserPathEntry $binDir)
                    Add-Result $Tool 'would install' "PATH only: $binDir ($($t.Version))"
                    return
                }
                Complete-ToolStep $Tool $meta $binDir $min 'PATH fixed'
                return
            }
        }

        # 3. Download and install the pinned version.
        $assetProp = $Spec.assets.PSObject.Properties[$Pair]
        if (-not $assetProp -or -not $assetProp.Value.url) {
            Add-Result $Tool 'failed' "$why; tool-versions.json has no $Pair download for $Tool"
            return
        }
        $asset = $assetProp.Value
        if ($DryRun) {
            Say "    would download $($asset.url)"
            Say "    would check SHA-256 $($asset.sha256)"
            switch ($meta.Kind) {
                'installer' { Say "    would run it with: $(@($asset.args) -join ' ') /DIR=$(Split-Path -Parent $meta.OurDir)" }
                'claude'    { Say "    would run: claude.exe install $pinned (launcher in $($meta.OurDir))" }
                default     { Say "    would install it under $($meta.OurDir)" }
            }
            if ($meta.Kind -ne 'installer') { [void](Add-UserPathEntry $meta.OurDir) }
            if ($cmd -and (Test-OnMachinePath (Split-Path -Parent $cmd.Source))) {
                Say "    note: $($cmd.Source) is on the machine PATH and would still win in a new shell" 'warn'
            }
            if ($updateFrom) { Add-Result $Tool 'would update' "$updateFrom -> $pinned" }
            else { Add-Result $Tool 'would install' "$pinned ($why)" }
            return
        }
        $runFlags.ReplaceFailed = $false
        try {
            $binDir = switch ($meta.Kind) {
                'zip'       { Install-ZipTool $Tool $meta.Exe $asset $meta }
                'exe'       { Install-ExeTool $Tool $meta.Exe $asset $meta }
                'installer' { Install-GitTool $asset $meta }
                'claude'    { Install-ClaudeTool $asset $pinned $meta }
            }
        } catch {
            if ($updateFrom -and $runFlags.ReplaceFailed) {
                # Only the swap itself failed (a file in use, or something holding the folder):
                # the old copy was put back and still works. A failed download or a SHA-256
                # that does not match is never this case: it stays "failed" below.
                Add-Result $Tool 'needs you' "$updateFrom is still there and works, but it could not be replaced with $pinned ($($_.Exception.Message)). Quit Claude, Cursor and Codex fully and run this script again"
                return
            }
            Add-Result $Tool 'failed' $_.Exception.Message
            return
        }
        if ($updateFrom) { Complete-ToolStep $Tool $meta $binDir $min "$updateFrom -> $pinned" 'updated' }
        else { Complete-ToolStep $Tool $meta $binDir $min "$pinned installed" }
    }

    function Get-CopyFixHint([string]$Tool, [string]$Winner, [string]$Min) {
        # What to do about another copy that a new shell finds first. This script never
        # changes or removes a copy it did not install.
        if ($Tool -eq 'b6p') {
            $dir = Split-Path -Parent $Winner
            if (Test-Path -LiteralPath (Join-Path $dir 'node_modules\@bluestep-systems\b6p-cli')) {
                return 'it was installed with npm, so remove it with: npm uninstall -g @bluestep-systems/b6p-cli (then open a new terminal)'
            }
            return "delete that file, or replace it with b6p $Min or newer (then open a new terminal)"
        }
        if ($Tool -eq 'node') { return "update that Node.js to $Min or newer the way you installed it, or remove it" }
        return 'remove or update that copy'
    }

    function Complete-ToolStep([string]$Tool, $Meta, [string]$BinDir, [string]$Min, [string]$Done, [string]$Status = 'installed') {
        $exe = Join-Path $BinDir $Meta.Exe
        if (-not (Test-Path -LiteralPath $exe)) { Add-Result $Tool 'failed' "$exe is missing after the install"; return }
        $t = Test-ToolCopy $exe
        if (-not $t.Works) {
            # Installed but cannot run from the user folder: AppLocker / WDAC, or antivirus.
            Add-Result $Tool 'needs IT' "$exe does not run ($($t.Note)); ask IT whether programs may run from this folder"
            return
        }
        if ((Compare-Version $t.Version $Min) -lt 0) { Add-Result $Tool 'failed' "$exe reports $($t.Version), below $Min"; return }
        try {
            [void](Add-UserPathEntry $BinDir)
        } catch {
            Add-Result $Tool 'failed' "installed at $exe but the user PATH could not be updated: $($_.Exception.Message)"
            return
        }
        Add-SessionPathEntry $BinDir -Front
        # Resolve the way a new shell would: machine PATH first, then user PATH.
        $winner = Find-InNewShell $Tool
        if ($winner -and ((Get-NormalDir (Split-Path -Parent $winner)) -ne (Get-NormalDir $BinDir))) {
            $wt = Test-ToolCopy $winner
            $wv = if ($wt.Version) { $wt.Version } else { 'broken' }
            $where = if (Test-OnMachinePath (Split-Path -Parent $winner)) { 'the machine PATH' } else { 'earlier on the user PATH' }
            Add-Result $Tool 'needs you' "$Done at $exe, but a new shell finds $winner ($wv, $where) first; $(Get-CopyFixHint $Tool $winner $Min)"
            return
        }
        if (-not $winner) {
            Add-Result $Tool 'needs you' "$Done at $exe, but a new shell does not find it on the PATH"
            return
        }
        Add-Result $Tool $Status "$($t.Version) at $exe ($Done)"
    }

    # ---------------------------------------------------------------- detect (step 1)

    function Get-Platform {
        $isWin = $true
        if ($PSVersionTable.PSVersion.Major -ge 6) { $isWin = [bool]$IsWindows }
        if (-not $isWin) { return [pscustomobject]@{ Os = 'other'; Arch = ''; Pair = '' } }
        $a = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
        $arch = switch ($a) { 'AMD64' { 'x64' } 'ARM64' { 'arm64' } 'x86' { 'x86' } default { "$a".ToLowerInvariant() } }
        return [pscustomobject]@{ Os = 'windows'; Arch = $arch; Pair = "windows-$arch" }
    }

    function Find-AgentTools {
        $c = Get-Command claude -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        $agents['Claude Code CLI'] = if ($c) { $c.Source } elseif (Test-Path -LiteralPath (Join-Path $env:USERPROFILE '.local\bin\claude.exe')) { (Join-Path $env:USERPROFILE '.local\bin\claude.exe') + ' (not on PATH)' } else { $null }
        # The desktop app installs as the MSIX package "Claude"; its per-user data folder is
        # %LOCALAPPDATA%\Packages\Claude_<publisher id>. Older installs used AnthropicClaude.
        $pkg = Get-ChildItem -LiteralPath (Join-Path $env:LOCALAPPDATA 'Packages') -Directory -Filter 'Claude_*' -ErrorAction SilentlyContinue | Select-Object -First 1
        $old = Join-Path $env:LOCALAPPDATA 'AnthropicClaude'
        $agents['Claude desktop app'] = if ($pkg) { "MSIX package ($($pkg.Name))" } elseif (Test-Path -LiteralPath $old) { $old } else { $null }
        $cur = Join-Path $env:LOCALAPPDATA 'Programs\cursor\Cursor.exe'
        $cc = Get-Command cursor -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        $agents['Cursor'] = if (Test-Path -LiteralPath $cur) { $cur } elseif ($cc) { $cc.Source } else { $null }
        $cx = Get-Command codex -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        $cxPkg = Get-ChildItem -LiteralPath (Join-Path $env:LOCALAPPDATA 'Packages') -Directory -Filter 'OpenAI.Codex_*' -ErrorAction SilentlyContinue | Select-Object -First 1
        $agents['Codex'] = if ($cx) { $cx.Source } elseif ($cxPkg) { "MSIX package ($($cxPkg.Name))" } else { $null }
    }

    # ---------------------------------------------------------------- versions file (step 2)

    function Get-ToolVersions {
        if ($VersionsFile) {
            $p = (Resolve-Path -LiteralPath $VersionsFile).ProviderPath
            Say "versions file: $p (local, -VersionsFile)"
            $json = [IO.File]::ReadAllText($p)
        } else {
            $r = if ($Ref) { $Ref } else { "bootstrap-v$ScriptVersion" }
            $url = "https://raw.githubusercontent.com/$RepoSlug/$r/$VersionsPathInRepo"
            Say "versions file: $url"
            try {
                $json = (Invoke-WebRequest -Uri $url -UseBasicParsing).Content
            } catch {
                throw "could not load the versions file from $url : $($_.Exception.Message)"
            }
            if ($json -is [byte[]]) { $json = [Text.Encoding]::UTF8.GetString($json) }
        }
        $v = $json | ConvertFrom-Json
        if ($v.schema -ne 1) { throw "unsupported tool-versions.json schema '$($v.schema)' (this script reads schema 1)" }
        return $v
    }

    # ---------------------------------------------------------------- GitHub login (step 4)

    function Get-GhStatus([string]$Gh) {
        # "gh auth status" for github.com: LoggedIn, and the account line for the report.
        $r = Invoke-Captured $Gh @('auth', 'status', '--hostname', 'github.com') 30
        $text = (($r.Output, $r.Error) -join "`n")
        $m = [regex]::Match($text, 'Logged in to [^\r\n]*')
        $line = if ($m.Success) { $m.Value.Trim() } else { 'logged in to github.com' }
        return [pscustomobject]@{ LoggedIn = ($r.ExitCode -eq 0); Line = $line }
    }

    function Test-GhLoginFlag([string]$Gh, [string]$Flag) {
        # Read only: does this gh's "auth login --help" list the flag? (--clipboard is newer
        # than some gh versions at or above the minimum.)
        $r = Invoke-Captured $Gh @('auth', 'login', '--help') 30
        return ($r.ExitCode -eq 0 -and ((($r.Output, $r.Error) -join "`n") -match ('(?m)\s' + [regex]::Escape($Flag) + '\b')))
    }

    function Get-GitHubSkipDetail([string]$How, [string]$Again = 'run this script again') {
        # One wording for every way the GitHub sign-in is left out: what still works, and how
        # to come back to it.
        return "$How; the public plugins install without it. To sign in later: $Again"
    }

    function Read-GitHubChoice {
        # signin (Enter) | skip (S) | noinput (this terminal cannot read an answer). Asked
        # before gh starts, so a user with no GitHub account never has to stop the run.
        $lines = @(
            'GitHub''s own tool (gh) signs you in through your browser, so this computer can',
            'download plugins that live in private repositories.',
            '  - Press Enter to sign in (the usual way).',
            '  - No GitHub account, or you cannot sign in right now? Type S and press Enter.',
            '    The rest of the setup goes on, and the public plugins install without it.'
        )
        for ($try = 1; $try -le 3; $try++) {
            Show-TurnBlock 'github' 'GitHub sign-in' $lines
            try {
                $answer = [string](Read-TurnAnswer 'GitHub sign-in' 'Press Enter to sign in (or type S to skip)')
            } catch {
                return 'noinput'
            }
            $answer = $answer.Trim()
            if ($answer -eq '' -or $answer -match '^(?i:y|yes)$') { Write-TurnEcho 'GitHub sign-in: through the browser'; return 'signin' }
            if ($answer -ieq 's') { return 'skip' }
            Say '    Type only S here, or press Enter alone.' 'warn'
        }
        return 'skip'
    }

    function Invoke-GitHubLoginStep {
        # gh auth status ok -> nothing to do (git may already have its own GitHub login, e.g.
        # Git Credential Manager; that is left alone). Otherwise the user chooses: sign in, or
        # skip. The sign-in is "gh auth login --web" with gh's keyboard closed, then
        # "gh auth setup-git", so git reads private repos for plugin installs and updates.
        $item = 'github login'
        Say '[github login]' 'step'
        $gh = Get-Command gh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $gh) { Add-Result $item 'needs you' 'gh is not installed (see the gh item); run this script again once it is'; return }
        $status = Get-GhStatus $gh.Source
        if ($status.LoggedIn) { $runFlags.GitHubIn = $true; Add-Result $item 'ok' $status.Line; return }
        if ($DryRun) { Add-Result $item 'would install' 'not signed in; would ask whether to sign in (gh auth login --web, then gh auth setup-git) or to skip'; return }
        if (-not (Test-ConsoleInteractive)) {
            Add-Result $item 'needs you' 'not signed in, and this window cannot read an answer; run the script in a terminal, or run gh auth login yourself'
            return
        }

        $choice = Read-GitHubChoice
        if ($choice -eq 'noinput') {
            Add-Result $item 'needs you' 'not signed in, and this window cannot read an answer; run the script in a terminal, or run gh auth login yourself'
            return
        }
        if ($choice -eq 'skip') {
            Write-TurnEcho 'GitHub sign-in: skipped (run this script again to sign in)'
            Add-Result $item 'skipped' (Get-GitHubSkipDetail 'you skipped it')
            return
        }

        # gh runs with its keyboard closed. Measured with gh 2.101.0: it then prints the
        # one-time code and the address, asks nothing ("Press Enter", "Authenticate Git with
        # your GitHub credentials?") and waits for the browser approval. So this script opens
        # the browser itself and keeps the keyboard: Esc stops the wait, which gh's own prompt
        # never allowed (three adopters, 2026-12-17: no account, no way out but -SkipToken).
        $loginArgs = @('auth', 'login', '--hostname', 'github.com', '--git-protocol', 'https', '--web')
        if (Test-GhLoginFlag $gh.Source '--clipboard') { $loginArgs += '--clipboard' }
        $url = 'https://github.com/login/device'
        Write-Host ''
        Write-Host 'A one-time code appears below, and your browser opens on GitHub.'
        Write-Host '  1. In the browser, sign in if asked, then enter the code (if a line below says it'
        Write-Host '     was copied, paste it with Ctrl+V) and approve.'
        Write-Host '  2. Come back to this window: the script goes on by itself.'
        Write-Host "No browser opened? Open $url yourself and enter the code there."
        Write-Host 'To give up, press Esc in this window: the setup goes on without GitHub.'
        Write-Host ''
        Write-Log "running: gh $($loginArgs -join ' ') (stdin closed)"
        $gaveUp = $false
        $code = -1
        $old = Enter-TurnWait 'GitHub sign-in'
        try {
            $psi = New-Object System.Diagnostics.ProcessStartInfo
            $psi.FileName = $gh.Source
            $psi.Arguments = (@($loginArgs | ForEach-Object { ConvertTo-ArgString $_ }) -join ' ')
            $psi.UseShellExecute = $false
            $psi.RedirectStandardInput = $true
            $p = [System.Diagnostics.Process]::Start($psi)
            $p.StandardInput.Close()
            # Give gh a moment to print the code before the browser covers this window.
            Start-Sleep -Seconds 3
            if (-not $p.HasExited) {
                try { Start-Process $url } catch { Write-Log "could not open the browser: $($_.Exception.Message)" 'warn' }
            }
            # gh alone is waited for (never Start-Process -Wait, which also waits for the
            # browser's processes). GitHub's code lasts 15 minutes; gh then exits by itself.
            $deadline = (Get-Date).AddMinutes(16)
            while (-not $p.HasExited) {
                Start-Sleep -Milliseconds 250
                try {
                    while ([Console]::KeyAvailable) {
                        # Esc, not a letter: a one-time code typed or pasted into this window
                        # by mistake can hold any letter, and must not end the sign-in.
                        if ([Console]::ReadKey($true).Key -eq [ConsoleKey]::Escape) { $gaveUp = $true }
                    }
                } catch { }
                if ($gaveUp -or (Get-Date) -gt $deadline) { break }
            }
            if (-not $p.HasExited) {
                # Only the gh this step started, with what it started: behind a shim (Scoop)
                # the real gh.exe is a child and would go on waiting for the browser.
                try { $null = & (Join-Path $env:SystemRoot 'System32\taskkill.exe') /T /F /PID $p.Id 2>&1 } catch { }
                try { if (-not $p.HasExited) { $p.Kill() } } catch { }
                [void]$p.WaitForExit(5000)
            }
            if ($p.HasExited) { $code = $p.ExitCode }
        } catch {
            Write-TurnEcho 'GitHub: not signed in (gh did not start)'
            Add-Result $item 'failed' "could not start gh auth login: $($_.Exception.Message)"
            return
        } finally {
            Exit-TurnWait $old
        }
        Write-Log "gh auth login: exit $code$(if ($gaveUp) { ' (stopped: Esc pressed)' })"
        $status = Get-GhStatus $gh.Source
        if (-not $status.LoggedIn) {
            if ($gaveUp) {
                Write-TurnEcho 'GitHub sign-in: skipped (run this script again to sign in)'
                Add-Result $item 'skipped' (Get-GitHubSkipDetail 'you stopped the sign-in')
                return
            }
            Write-TurnEcho 'GitHub: not signed in (run this script again to retry)'
            Add-Result $item 'needs you' "gh auth login did not finish (exit $code); the public plugins install without it. Run this script again to retry"
            return
        }
        $runFlags.GitHubIn = $true
        Write-TurnEcho 'GitHub: signed in'
        $sg = Invoke-Captured $gh.Source @('auth', 'setup-git', '--hostname', 'github.com') 60 -Activity 'Letting git use your GitHub sign-in' -Eta 'a few seconds'
        if ($sg.ExitCode -ne 0) {
            Add-Result $item 'failed' "$($status.Line), but gh auth setup-git failed (exit $($sg.ExitCode)): $((($sg.Output, $sg.Error) -join ' ').Trim())"
            return
        }
        Add-Result $item 'installed' "$($status.Line) (signed in; git uses the gh login)"
    }

    # ---------------------------------------------------------------- platform token (step 5)

    function Get-UserTokenValue {
        return [Environment]::GetEnvironmentVariable('B6PT_TOKEN', 'User')
    }

    function Get-B6pCheck {
        # b6p's own answer (b6p 1.8.0, "auth status --check"): is a token stored, and does the
        # gateway take it for the MCP? b6p reads the token from its store itself, so the token
        # never passes through this script, and the command never prints it or prompts.
        # Returns Ran (b6p answered with a check), Mcp ($true | $false | $null), Reason, Detail.
        $b6p = Get-Command b6p -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $b6p) { return [pscustomobject]@{ Ran = $false; Mcp = $null; Reason = ''; Detail = 'b6p is not installed (see the b6p item)' } }
        $r = Invoke-Captured $b6p.Source @('--json', 'auth', 'status', '--check') 45 -Activity 'Asking b6p whether the gateway takes its token' -Eta 'a few seconds'
        Write-Log "b6p auth status --check: exit $($r.ExitCode) $(($r.Error).Trim())"
        $check = $null
        try { $check = Get-JsonProp (ConvertFrom-JsonText $r.Output) 'check' } catch { $check = $null }
        if ($null -eq $check) {
            $why = if ($r.TimedOut) { $r.Error } else { "b6p gave no check (exit $($r.ExitCode)); b6p 1.8.0 or newer has it" }
            return [pscustomobject]@{ Ran = $false; Mcp = $null; Reason = ''; Detail = $why }
        }
        $scopes = Get-JsonProp $check 'scopes'
        $mcp = Get-JsonProp $scopes 'mcp'
        $reason = [string](Get-JsonProp $check 'reason')
        $missing = [string](Get-JsonProp $check 'missingScope')
        # kb:read missing alone does not matter to the gateway: the MCP took the token.
        $ok = ($mcp -eq $true) -and ($reason -ne 'token-invalid')
        $detail = if ($ok) { 'the gateway takes b6p''s token' } elseif ($reason -eq 'scope-missing') { "the token has no $missing scope" } elseif ($reason) { $reason } else { 'unknown' }
        if ($reason -eq 'unreachable') {
            $e = [string](Get-JsonProp $check 'error')
            if ($e) { $detail = "unreachable: $e" }
        }
        return [pscustomobject]@{ Ran = $true; Mcp = $(if ($ok) { $true } elseif ($reason -eq 'unreachable') { $null } else { $false }); Reason = $reason; Detail = $detail }
    }

    function Get-OldVariableNote {
        # The B6PT_TOKEN user variable earlier bootstraps wrote. Left alone: Cursor's gateway still
        # reads it, and removing a user's setting is theirs to decide. One sentence for the summary.
        if (-not (Get-UserTokenValue)) { return '' }
        return "; the B6PT_TOKEN user variable an earlier setup wrote is no longer needed except by Cursor (to remove it: [Environment]::SetEnvironmentVariable('B6PT_TOKEN', `$null, 'User'))"
    }

    function Get-B6pStoreState {
        # b6p keeps its login encrypted in ~\.b6p\secrets.enc. b6p 0.8.2 has no "auth status",
        # so this file (present, and rewritten by "auth set") is the only signal we have.
        $f = Join-Path $env:USERPROFILE '.b6p\secrets.enc'
        if (Test-Path -LiteralPath $f -PathType Leaf) {
            $i = Get-Item -LiteralPath $f -Force
            return [pscustomobject]@{ Path = $f; Exists = $true; Time = $i.LastWriteTimeUtc; Length = $i.Length }
        }
        return [pscustomobject]@{ Path = $f; Exists = $false; Time = $null; Length = -1 }
    }

    function Set-B6pLogin([string]$Token, [int]$TimeoutSec = 60) {
        # b6p auth clear, then the token on b6p auth set's stdin (never in its arguments).
        # Returns Ok and Detail.
        $b6p = Get-Command b6p -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $b6p) { return [pscustomobject]@{ Ok = $false; Detail = 'b6p is not installed (see the b6p item)' } }
        $c = Invoke-Captured $b6p.Source @('auth', 'clear') $TimeoutSec
        $cText = (($c.Output, $c.Error) -join ' ').Trim()
        Write-Log "b6p auth clear: exit $($c.ExitCode) $cText"
        if ($c.ExitCode -ne 0) { return [pscustomobject]@{ Ok = $false; Detail = "b6p auth clear exit $($c.ExitCode): $cText" } }
        $before = Get-B6pStoreState
        $r = Invoke-Captured $b6p.Source @('auth', 'set') $TimeoutSec -StdinText ($Token + "`n")
        $after = Get-B6pStoreState
        $text = (($r.Output, $r.Error) -join ' ').Trim()
        Write-Log "b6p auth set: exit $($r.ExitCode) $text"
        if ($r.TimedOut) { return [pscustomobject]@{ Ok = $false; Detail = "b6p auth set $($r.Error)" } }
        $rewritten = $after.Exists -and ((-not $before.Exists) -or $after.Time -ne $before.Time -or $after.Length -ne $before.Length)
        if ($r.ExitCode -eq 0) {
            # Exit 0 with this text means b6p kept an older token: the clear did not take.
            if ($text -match 'No changes made') { return [pscustomobject]@{ Ok = $false; Detail = "b6p kept its old token (auth clear did not clear it): $text" } }
            return [pscustomobject]@{ Ok = $true; Detail = 'b6p login saved' }
        }
        # b6p 0.8.2 on an empty store takes the token at its first prompt, saves it, then hits
        # end of input at a second prompt and exits 1 (spec prove-out, Run 2). That exit is a
        # success only with this exact message and a rewritten store file. This special case
        # goes away when a b6p release ships the single-prompt "auth set" (b6p-cli PR 33).
        if ($r.ExitCode -eq 1 -and $text.Contains('No input available for prompt: "Enter new access token') -and $rewritten) {
            return [pscustomobject]@{ Ok = $true; Detail = 'b6p login saved (b6p 0.8.2 second-prompt exit 1, expected)' }
        }
        $store = if ($rewritten) { 'store file rewritten' } else { 'store file not rewritten' }
        return [pscustomobject]@{ Ok = $false; Detail = "b6p auth set exit $($r.ExitCode), ${store}: $text" }
    }

    function Test-GatewayToken([string]$Token) {
        # One MCP "initialize" call, in-process. The Authorization header is built here, never on
        # a command line, and never logged. Status: ok | refused | http | unreachable.
        $body = '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"bluestep-bootstrap","version":"' + $ScriptVersion + '"}}}'
        # WebClient (not Invoke-WebRequest) so the wait can show a heartbeat; a 2xx answer
        # completes the task, any other status faults it with a WebException that has the code.
        $wc = New-WebClient
        try {
            $wc.Encoding = New-Object Text.UTF8Encoding($false)
            $wc.Headers['Authorization'] = 'Bearer ' + $Token
            $wc.Headers['Accept'] = 'application/json, text/event-stream'
            $wc.Headers['Content-Type'] = 'application/json'
            Write-Activity 'Checking the token with the BlueStep gateway' 'a few seconds (up to 20)'
            $task = $wc.UploadStringTaskAsync([Uri]$GatewayUrl, 'POST', $body)
            if (-not (Wait-NetTask $task 20)) {
                try { $wc.CancelAsync() } catch { }
                return [pscustomobject]@{ Status = 'unreachable'; Code = 0; Message = 'no answer within 20 s' }
            }
            if (-not $task.IsFaulted -and -not $task.IsCanceled) { return [pscustomobject]@{ Status = 'ok'; Code = 200; Message = 'HTTP 2xx' } }
            $ex = Get-NetTaskError $task
            $code = 0
            $resp = $null
            try { $resp = $ex.Response } catch { $resp = $null }
            if ($resp) { try { $code = [int]$resp.StatusCode } catch { $code = 0 } }
            if ($code -eq 401 -or $code -eq 403) { return [pscustomobject]@{ Status = 'refused'; Code = $code; Message = "HTTP $code" } }
            if ($code) { return [pscustomobject]@{ Status = 'http'; Code = $code; Message = "HTTP $code" } }
            $msg = if ($ex) { $ex.Message } else { 'cancelled' }
            return [pscustomobject]@{ Status = 'unreachable'; Code = 0; Message = $msg }
        } finally {
            $wc.Headers.Clear()
            $wc.Dispose()
        }
    }

    function Read-PlatformToken {
        # Hidden input from this console. Returns Token ($null when none) and Why. The plain
        # value exists only in memory, is registered for redaction at once, and the BSTR is zeroed.
        $lines = @(
            # No token prefix plus a character after it here: Hide-Secret would redact it as a token shape.
            'Paste your BlueStep platform token (it starts with b6p_g_ or b6p_t_ and has no spaces).',
            'No token yet? This page says how to create one (pick the "b6p CLI" scopes):',
            "  $TokenDocsUrl",
            'What you paste does NOT show on screen. That is normal: paste it once',
            '(right-click, or Ctrl+V) and press Enter. Enter alone skips this for now.'
        )
        for ($try = 1; $try -le 3; $try++) {
            $title = if ($try -gt 1) { "Platform token (try $try of 3)" } else { 'Platform token' }
            Show-TurnBlock 'token' $title $lines
            try {
                $sec = Read-TurnAnswer 'Platform token' 'Paste the token, then press Enter' -Secure
            } catch {
                return [pscustomobject]@{ Token = $null; Why = "this terminal cannot read input ($($_.Exception.Message)); run the script in a terminal, or use -SkipToken" }
            }
            $plain = $null
            $bstr = [IntPtr]::Zero
            try {
                $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
                $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
            } finally {
                if ($bstr -ne [IntPtr]::Zero) { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
                if ($sec) { $sec.Dispose() }
            }
            Register-Secret $plain
            if ($plain) { $plain = $plain.Trim() }
            Register-Secret $plain
            if (-not $plain) {
                Write-TurnEcho 'platform token: skipped (run this script again to add it)'
                return [pscustomobject]@{ Token = $null; Why = 'no token entered' }
            }
            if ($plain -cmatch '^(b6p_[gt]_|b6pt_)\S+$') {
                Write-TurnEcho 'platform token: received (hidden); checking it next'
                return [pscustomobject]@{ Token = $plain; Why = '' }
            }
            $plain = $null
            Write-TurnEcho 'platform token: that is not a token'
            Say "    That does not look like a platform token: it starts with b6p_g_ or b6p_t_ and has no spaces (try $try of 3)." 'warn'
        }
        return [pscustomobject]@{ Token = $null; Why = 'three entries did not look like a platform token' }
    }

    function Test-B6pHasLogin([string]$B6p) {
        # Read only: does this b6p have "auth login" (b6p 1.8.0 and newer)? Its own --help says so.
        $r = Invoke-Captured $B6p @('auth', 'login', '--help') 30
        return ($r.ExitCode -eq 0 -and ((($r.Output, $r.Error) -join "`n") -match 'Usage:\s+\S+\s+auth\s+login\b'))
    }

    function Read-SignInChoice {
        # How to give b6p its token: browser (Enter) | token (T) | skip (S) | noinput (this
        # terminal cannot read an answer). Asked with plain input, so the block never says
        # "paste": a token typed here would show on screen. One that is typed anyway is
        # registered for redaction and not used.
        $lines = @(
            'b6p signs you in to BlueStep through your browser. There is no token to create.',
            '  - Press Enter to sign in through the browser (the usual way).',
            '  - No browser on this computer? Type T and press Enter: the next question takes a',
            '    platform token you created.',
            '  - Type S and press Enter to skip this for now.'
        )
        for ($try = 1; $try -le 3; $try++) {
            Show-TurnBlock 'token' 'BlueStep sign-in' $lines
            try {
                $answer = [string](Read-TurnAnswer 'BlueStep sign-in' 'Press Enter for the browser sign-in (or type T or S)')
            } catch {
                return 'noinput'
            }
            $answer = $answer.Trim()
            if ($answer -eq '') { Write-TurnEcho 'BlueStep sign-in: through the browser'; return 'browser' }
            if ($answer -ieq 't') { Write-TurnEcho 'BlueStep sign-in: a platform token, asked for next'; return 'token' }
            if ($answer -ieq 's') { Write-TurnEcho 'BlueStep sign-in: skipped (run this script again to add it)'; return 'skip' }
            # Something this long is a token pasted in the wrong place. A short word is not: hiding
            # "skip" would hide it in every line after this one.
            if ($answer.Length -ge 12) { Register-Secret $answer }
            $answer = $null
            Say '    Type only T or S here, or press Enter alone. A token goes in the next question (type T), where it stays hidden.' 'warn'
        }
        Write-TurnEcho 'BlueStep sign-in: skipped (no answer this script understands)'
        return 'skip'
    }

    function Invoke-B6pBrowserLogin([string]$B6p, [bool]$HoldsToken) {
        # "b6p auth login" on this console, the way step 4 runs gh: b6p shows a one-time code,
        # waits for Enter, opens the gateway's sign-in page, and stores a token of its own (90
        # days, renewed while b6p is used). It prints no token. Its questions are the user's to
        # answer (b6p 1.8.0, src/loginRun.ts): whether to replace a token it already holds, and
        # whether to set git up (b6p auth setup-git, which adds b6p as git's credential helper
        # for BlueStep's hosts only). The global --yes would answer both and skip the Enter
        # pause, but it replaces a sign-in without asking, so it is not used.
        # Returns Started and ExitCode; the caller checks the result with Get-B6pCheck.
        $lines = @('b6p signs you in now. Do this, in order:')
        if ($HoldsToken) { $lines += '  0. If it first asks whether to sign in again or to replace the token it holds, choose Yes.' }
        $lines += '  1. It shows a one-time code and says "Press Enter": press Enter HERE (in this window).'
        $lines += '  2. A browser opens: enter the code there and allow the sign-in.'
        $lines += '  3. Come back to this window. If it asks "Set up git to use this token", choose Yes.'
        $lines += 'If the browser cannot open, b6p prints the address: open it on any device and enter the code.'
        Show-TurnBlock 'token' 'BlueStep sign-in' $lines
        Write-Host ''
        $file = $B6p
        $loginArgs = @('auth', 'login')
        $ext = [IO.Path]::GetExtension($B6p).ToLowerInvariant()
        if ($ext -eq '.cmd' -or $ext -eq '.bat') {
            # An npm-installed b6p is a .cmd shim: run it through cmd.exe, as Invoke-Captured does.
            $file = $env:ComSpec
            $loginArgs = @('/d', '/s', '/c', ('"' + (ConvertTo-ArgString $B6p) + ' auth login"'))
        }
        Write-Log "running: b6p auth login ($B6p)"
        $old = Enter-TurnWait 'BlueStep sign-in'
        try {
            # Start-Process -NoNewWindow keeps b6p on this console (its prompts need a terminal)
            # and out of this function's output. No -Wait: it also waits for every process b6p
            # started, and the browser b6p opens outlives it (first VM run: b6p had exited and
            # the script waited on Edge's background processes for good). WaitForExit waits for
            # b6p alone. The handle is read first so ExitCode is there afterwards.
            $p = Start-Process -FilePath $file -ArgumentList $loginArgs -NoNewWindow -PassThru
            $null = $p.Handle
            $p.WaitForExit()
            $code = $p.ExitCode
        } catch {
            Write-Log "could not start b6p auth login: $($_.Exception.Message)" 'warn'
            return [pscustomobject]@{ Started = $false; ExitCode = -1; Detail = $_.Exception.Message }
        } finally {
            Exit-TurnWait $old
        }
        Write-Log "b6p auth login: exit $code"
        return [pscustomobject]@{ Started = $true; ExitCode = $code; Detail = '' }
    }

    function Invoke-TokenStep {
        # The token b6p signs in with, which the gateway MCP gets from b6p (bluestep-tools 0.52.0,
        # b6p 1.8.0). b6p's store is the only place it is kept: no environment variable is
        # written. First choice: b6p's own browser sign-in (b6p auth login), where no token
        # passes through this script at all. Second choice: a pasted token, checked against the
        # gateway first and only then stored in b6p (b6p auth set, token on stdin). Never on a
        # command line, never on screen, never in the log.
        $item = 'platform token'
        Say '[platform token]' 'step'
        $userTok = Get-UserTokenValue
        $procTok = $env:B6PT_TOKEN
        Register-Secret $userTok
        Register-Secret $procTok
        $old = if ($userTok) { $userTok } else { $procTok }
        $note = Get-OldVariableNote
        $store = Get-B6pStoreState
        $storeText = if ($store.Exists) { 'b6p login file present' } else { 'no b6p login file' }

        if ($DryRun) {
            $oldText = if ($old) { '; a B6PT_TOKEN variable is set (would be moved into b6p if b6p has none)' } else { '' }
            if ($store.Exists) { Add-Result $item 'ok' "$storeText; gateway not checked (dry run)$oldText" }
            else { Add-Result $item 'would install' "$storeText; would offer the browser sign-in (would run: b6p auth login, then b6p auth status --check), or ask for a token and store it with b6p auth set$oldText" }
            $old = $null; $userTok = $null; $procTok = $null
            return
        }

        $plain = $null
        try {
            # 1. b6p holds a token: keep it if the gateway takes it.
            $refused = $false
            $holdsToken = $store.Exists
            if ($store.Exists) {
                $c = Get-B6pCheck
                if ($c.Ran -and $c.Mcp -eq $true) {
                    Say '    b6p''s token works (the gateway accepted it)'
                    Add-Result $item 'ok' "b6p holds a token the gateway accepts$note"
                    return
                }
                if (-not $c.Ran -or $null -eq $c.Mcp) {
                    # Cannot tell whether the token is good (b6p too old to check, or the gateway
                    # could not be reached): keep it.
                    Add-Result $item 'needs you' "b6p holds a token, but it could not be checked ($($c.Detail)); run b6p auth status --check later$note"
                    return
                }
                if ($c.Reason -eq 'token-missing') {
                    # The login file outlives "b6p auth clear" and "b6p auth logout" (seen in the
                    # VM): the file is there, the token is not. That is "no token", not a refusal.
                    Say '    b6p has a login file but no token in it (signed out or cleared).'
                    $holdsToken = $false
                } else {
                    Say "    b6p's token was refused ($($c.Detail)): it is expired, revoked, or lacks the mcp scope. A new one is needed." 'warn'
                    $refused = $true
                }
            }

            # 2. No usable token in b6p, but an earlier setup left one in B6PT_TOKEN: move it into
            #    b6p when the gateway accepts it. The variable itself is left as it is.
            if ($old) {
                $g = Test-GatewayToken $old
                if ($g.Status -eq 'ok') {
                    $b = Set-B6pLogin $old
                    if ($b.Ok) { Add-Result $item 'installed' "the gateway accepted the token from B6PT_TOKEN; stored in b6p$note" }
                    else { Add-Result $item 'failed' "the gateway accepted the token from B6PT_TOKEN, but $($b.Detail)" }
                    return
                }
                if ($g.Status -ne 'refused' -and -not $holdsToken) {
                    # Cannot judge it, and b6p has nothing: store it rather than lose it.
                    $b = Set-B6pLogin $old
                    $bText = if ($b.Ok) { 'stored it in b6p unchecked' } else { $b.Detail }
                    Add-Result $item 'needs you' "could not reach the gateway ($GatewayUrl, $($g.Message)) to check the token from B6PT_TOKEN; $bText$note"
                    return
                }
                if ($g.Status -eq 'refused') { Say "    the B6PT_TOKEN variable holds a token the gateway refuses ($($g.Message))." 'warn'; $refused = $true }
            }

            # 3. The browser sign-in, when someone can answer and this b6p has it (1.8.0+). b6p
            #    stores the token itself; "b6p auth status --check" (which prints no token) then
            #    says whether the gateway takes it. T at the question, a terminal that cannot
            #    read an answer, or a sign-in that did not finish all go on to the pasted token.
            $b6pCmd = Get-Command b6p -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($b6pCmd -and (Test-ConsoleInteractive) -and (Test-B6pHasLogin $b6pCmd.Source)) {
                $choice = Read-SignInChoice
                if ($choice -eq 'skip') {
                    $state = if ($refused) { 'the gateway refused the stored token' } else { 'no token stored' }
                    Add-Result $item 'needs you' "$state (sign-in skipped); run this script again, or run b6p auth login in your own terminal$note"
                    return
                }
                if ($choice -eq 'browser') {
                    $login = Invoke-B6pBrowserLogin $b6pCmd.Source $holdsToken
                    if ($login.Started) {
                        $c = Get-B6pCheck
                        if ($c.Ran -and $c.Mcp -eq $true) {
                            Write-TurnEcho 'BlueStep: signed in'
                            Add-Result $item 'installed' "signed in through the browser (b6p auth login); b6p holds a token the gateway accepts$note"
                            return
                        }
                        if ($login.ExitCode -eq 0 -and (-not $c.Ran -or $null -eq $c.Mcp) -and (Get-B6pStoreState).Exists) {
                            Write-TurnEcho 'BlueStep: signed in (not checked yet)'
                            Add-Result $item 'needs you' "b6p auth login finished and b6p holds a token, but it could not be checked ($($c.Detail)); run b6p auth status --check later$note"
                            return
                        }
                        Write-TurnEcho 'BlueStep: not signed in'
                        Say "    The browser sign-in did not leave b6p with a token the gateway accepts (b6p auth login exit $($login.ExitCode); check: $($c.Detail))." 'warn'
                    } else {
                        Write-TurnEcho 'BlueStep: not signed in (b6p did not start)'
                        Say "    Could not start b6p auth login: $($login.Detail)" 'warn'
                    }
                    Say '    Next: paste a platform token instead, or press Enter there to skip and run this script again later.' 'warn'
                }
            }

            # 4. Ask for a token (Read-PlatformToken says where to create one).
            for ($round = 1; $round -le 2; $round++) {
                $read = Read-PlatformToken
                $plain = $read.Token
                $why = $read.Why
                $read = $null
                if (-not $plain) {
                    $state = if ($refused) { 'the gateway refused the stored token' } else { 'no token stored' }
                    Add-Result $item 'needs you' "$state ($why); run this script again, or run b6p auth login in your own terminal$note"
                    return
                }
                # 5. Does the gateway accept it? Checked before anything is stored, so a refused
                #    token never replaces the one already saved.
                $g = Test-GatewayToken $plain
                if ($g.Status -eq 'refused') {
                    if ($round -eq 1) {
                        Say "    The gateway refused that token ($($g.Message)). Check that you copied all of it, or create a new one with the b6p CLI scope preset (it includes mcp)." 'warn'
                        $plain = $null
                        $refused = $true
                        continue
                    }
                    Add-Result $item 'needs you' "the gateway refused the token ($($g.Message)); nothing was saved; create a new one and run this script again$note"
                    return
                }
                # 6. Accepted, or the gateway could not be reached (the token cannot be judged, so it
                #    is kept rather than lost): store it in b6p.
                $b = Set-B6pLogin $plain
                if ($g.Status -eq 'ok') {
                    if ($b.Ok) { Add-Result $item 'installed' "the gateway accepted it; stored in b6p$note" }
                    else { Add-Result $item 'failed' "the gateway accepted it, but $($b.Detail)" }
                    return
                }
                $bText = if ($b.Ok) { 'stored in b6p unchecked' } else { $b.Detail }
                Add-Result $item 'needs you' "could not reach the gateway ($GatewayUrl, $($g.Message)); $bText$note"
                return
            }
        } finally {
            $plain = $null
            $old = $null
            $userTok = $null
            $procTok = $null
        }
    }

    function Invoke-CursorTokenStep {
        # Cursor's gateway cannot ask b6p for its header, so it still reads the B6PT_TOKEN user
        # variable, and this script no longer writes it. When Cursor is on this machine, report
        # that as its own item: done only when the variable holds a token the gateway accepts,
        # otherwise "needs you" with the manual steps. The token is never written here.
        if (-not $agents['Cursor']) { return }
        $item = 'cursor: gateway token'
        $steps = "set it yourself: bootstrap/README.md, section 'Cursor' (PowerShell, hidden input, User scope), then quit and reopen Cursor"
        $userTok = Get-UserTokenValue
        Register-Secret $userTok
        try {
            if (-not $userTok) {
                Add-Result $item 'needs you' "Cursor reads the platform token from the B6PT_TOKEN user variable, which is not set and which this script does not write; $steps"
                return
            }
            if ($DryRun) { Add-Result $item 'ok' 'B6PT_TOKEN is set for Cursor; gateway not checked (dry run)'; return }
            $g = Test-GatewayToken $userTok
            if ($g.Status -eq 'ok') { Add-Result $item 'ok' 'B6PT_TOKEN is set for Cursor and the gateway accepts it'; return }
            if ($g.Status -eq 'refused') {
                Add-Result $item 'needs you' "the B6PT_TOKEN user variable Cursor reads holds a token the gateway refuses ($($g.Message)): expired, revoked or replaced; put a token you created there instead (the browser sign-in's token stays inside b6p): $steps"
                return
            }
            Add-Result $item 'needs you' "could not reach the gateway ($GatewayUrl, $($g.Message)) to check the B6PT_TOKEN variable Cursor reads; run this script again later"
        } finally {
            $userTok = $null
        }
    }

    # ---------------------------------------------------------------- git author (step 3b)

    function Test-ConsoleInteractive {
        # A person can answer Read-Host: input is not redirected (CI, a pipe, a scheduled task).
        try { return (-not [Console]::IsInputRedirected) } catch { return $false }
    }

    function Get-GitGlobal([string]$Git, [string]$Key) {
        # One git config --global value, trimmed; '' when it is not set ("git config" exits 1).
        $r = Invoke-Captured $Git @('config', '--global', $Key) 30
        if ($r.ExitCode -ne 0) { return '' }
        return ([string]$r.Output).Trim()
    }

    function Test-GitEmail([string]$Text) {
        return ($Text -match '^[^\s@]+@[^\s@]+\.[^\s@]+$')
    }

    function Invoke-GitAuthorStep {
        # b6p 1.0 commits every push and needs an author. It takes git's user.name and
        # user.email when nothing else is set (b6p-core GitIdentity runs the git executable), so
        # this sets them for the user, once, from what the user types. Never guessed: an empty
        # answer skips. Not "b6p config set author": b6p 1.0 cannot read that value back.
        $item = 'git author'
        Say '[git author]' 'step'
        $gitCmd = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $gitCmd) { Add-Result $item 'skipped' 'git is not installed (see the git item)'; return }
        $git = $gitCmd.Source
        $name = Get-GitGlobal $git 'user.name'
        $email = Get-GitGlobal $git 'user.email'
        if ($name -and $email) {
            Add-Result $item 'ok' "pushes will carry $name <$email> (git config --global)"
            return
        }
        $missing = @()
        if (-not $name) { $missing += 'user.name' }
        if (-not $email) { $missing += 'user.email' }
        $missingText = $missing -join ' and '
        if ($DryRun) { Add-Result $item 'would install' "git config --global has no $missingText; would ask for it"; return }
        if ($SkipGitAuthor) { Add-Result $item 'skipped' "-SkipGitAuthor; git config --global has no $missingText; /b6p-push will ask for it later"; return }
        if (-not (Test-ConsoleInteractive)) { Add-Result $item 'skipped' "no one to ask (input is redirected); git config --global has no $missingText; /b6p-push will ask for it later"; return }

        $lines = @(
            'Every change you push to a BlueStep script is saved under your name and work email,',
            'so your team can see who made it. They are saved once, for your user only.'
        )
        if ($name) { $lines += "Your name is already set: $name" }
        if ($email) { $lines += "Your work email is already set: $email" }
        $lines += 'Press Enter on an empty line to skip this; /b6p-push will ask for it later.'
        Show-TurnBlock 'git-author' 'Your name on script changes' $lines

        try {
            if (-not $name) {
                $name = ([string](Read-TurnAnswer 'Your name on script changes' 'Your full name (for example Jane Doe)')).Trim()
                if (-not $name) {
                    Write-TurnEcho 'git author: skipped'
                    Add-Result $item 'skipped' 'no name entered; /b6p-push will ask for it later'
                    return
                }
            }
            if (-not $email) {
                for ($try = 1; $try -le 2; $try++) {
                    $email = ([string](Read-TurnAnswer 'Your name on script changes' 'Your work email')).Trim()
                    if (-not $email) { break }
                    if (Test-GitEmail $email) { break }
                    Say "    That does not look like an email address (try $try of 2)." 'warn'
                    $email = ''
                }
                if (-not $email) {
                    Write-TurnEcho 'git author: skipped'
                    Add-Result $item 'skipped' 'no email entered; /b6p-push will ask for it later'
                    return
                }
            }
        } catch {
            Add-Result $item 'skipped' "this terminal cannot read input ($($_.Exception.Message)); /b6p-push will ask for it later"
            return
        }

        foreach ($pair in @(@('user.name', $name), @('user.email', $email))) {
            if ((Get-GitGlobal $git $pair[0]) -eq $pair[1]) { continue }
            $r = Invoke-Captured $git @('config', '--global', $pair[0], $pair[1]) 30
            if ($r.ExitCode -ne 0) {
                Add-Result $item 'failed' "git config --global $($pair[0]) exit $($r.ExitCode): $(([string]$r.Error).Trim())"
                return
            }
        }
        $backName = Get-GitGlobal $git 'user.name'
        $backEmail = Get-GitGlobal $git 'user.email'
        if ($backName -ne $name -or $backEmail -ne $email) {
            Add-Result $item 'failed' "git config --global reads back '$backName' <$backEmail>, not what was entered"
            return
        }
        Write-TurnEcho "git author: $name <$email>"
        Add-Result $item 'installed' "pushes will carry $name <$email> (git config --global)"
    }

    # ---------------------------------------------------------------- plugins (step 6)

    function Get-JsonProp($Obj, [string]$Name) {
        if ($null -eq $Obj -or $Obj -is [string]) { return $null }
        if ($Obj -is [hashtable]) { return $Obj[$Name] }
        $p = $Obj.PSObject.Properties[$Name]
        if ($p) { return $p.Value }
        return $null
    }

    function ConvertFrom-JsonText([string]$Text) {
        # A CLI's --json output, skipping anything printed before the JSON starts.
        $i = $Text.IndexOfAny([char[]]'[{')
        if ($i -lt 0) { throw 'no JSON in the output' }
        return ($Text.Substring($i) | ConvertFrom-Json)
    }

    function Read-JsonFile([string]$Path) {
        # Read only. $null when the file is missing or is not JSON.
        if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $null }
        try { return ([IO.File]::ReadAllText($Path) | ConvertFrom-Json) } catch { Write-Log "could not read ${Path}: $($_.Exception.Message)" 'warn'; return $null }
    }

    function Get-OutputTail($R) {
        if ($R.TimedOut) { return $R.Error }
        $lines = @((($R.Output, $R.Error) -join "`n") -split "`r?`n" | Where-Object { $_.Trim() })
        $t = (($lines | Select-Object -Last 2) -join ' / ').Trim()
        if ($t.Length -gt 300) { $t = $t.Substring(0, 300) + '...' }
        return $t
    }

    function Invoke-PluginCommand([string]$Exe, [string]$Shown, [string[]]$ArgList, [int]$TimeoutSec = 600, [string]$What, [string]$Eta = 'up to a minute') {
        # Every command that changes a plugin or a marketplace goes through here (never in a dry
        # run). $What is the plain progress line; the exact command goes to the log.
        Write-Log "    running: $Shown $($ArgList -join ' ')"
        if (-not $What) { $What = "Running $Shown $($ArgList -join ' ')" }
        $r = Invoke-Captured $Exe $ArgList $TimeoutSec -Activity $What -Eta $Eta
        Write-Log ("$Shown exit $($r.ExitCode): " + (($r.Output, $r.Error) -join ' ').Trim())
        return $r
    }

    function Get-RepoSlug([string]$Text) {
        # "owner/repo" in lower case from a GitHub source: owner/repo, or an https://, ssh://git@
        # or git@github.com: URL, with or without .git or a trailing slash. $null otherwise, so
        # "bspecs-something" or another host never counts as the same repo.
        if (-not $Text) { return $null }
        $t = $Text.Trim()
        $m = [regex]::Match($t, '(?i)^(?:https?://(?:[^@/]+@)?(?:www\.)?github\.com/|ssh://git@github\.com/|git@github\.com:)([A-Za-z0-9_.\-]+)/([A-Za-z0-9_.\-]+?)(?:\.git)?/*$')
        if (-not $m.Success) { $m = [regex]::Match($t, '^([A-Za-z0-9_\-][A-Za-z0-9_.\-]*)/([A-Za-z0-9_.\-]+?)(?:\.git)?$') }
        if (-not $m.Success) { return $null }
        return ($m.Groups[1].Value + '/' + $m.Groups[2].Value).ToLowerInvariant()
    }

    function Get-SourceInfo($Src) {
        # A marketplace source as Claude Code stores it ({ source: github, repo } / { source: git,
        # url } / { source: directory, path }): Kind, Value, Slug (GitHub repo or $null), Text.
        if ($Src -is [string]) { return [pscustomobject]@{ Kind = ''; Value = $Src; Slug = (Get-RepoSlug $Src); Text = $Src } }
        $kind = [string](Get-JsonProp $Src 'source')
        $value = ''
        foreach ($k in 'repo', 'url', 'path') { $v = [string](Get-JsonProp $Src $k); if ($v) { $value = $v; break } }
        $slug = $null
        if ($value -and $kind -ne 'directory' -and $kind -ne 'file') { $slug = Get-RepoSlug $value }
        return [pscustomobject]@{ Kind = $kind; Value = $value; Slug = $slug; Text = ("$kind $value").Trim() }
    }

    function Compare-MarketplaceSource($Info, [string]$Wanted) {
        # same | old (this repo's old name, kept: it works through the redirect) | other
        $w = Get-RepoSlug $Wanted
        if ($Info.Slug -and $w -and $Info.Slug -eq $w) { return 'same' }
        if ($Info.Slug -and $w -eq (Get-RepoSlug $RepoSlug) -and $Info.Slug -eq (Get-RepoSlug $OldRepoSlug)) { return 'old' }
        return 'other'
    }

    function Get-PhiGuardWhat {
        return @('phi-guard stops the AI agent when it is about to write what looks like real',
            'client data into a B6P project.')
    }

    function Get-OneToolsWhat([string]$Name, [string]$Repo) {
        return @("$Name adds the BlueStep One team tools. It is only for BlueStep One work, and",
            "your GitHub login needs access to $Repo (this script checks that first).")
    }

    function Get-BluestepOneWhat([string]$Name) {
        return @("$Name builds BlueStep One components in Claude Code: it sets up a component folder,",
            'then builds, publishes and checks a component one step at a time. Only for that work.')
    }

    function Get-OptIn([string]$Key, [string]$Name, [string[]]$What) {
        # Asked once per run, and only when a tool still lacks the plugin. Yes, How.
        # $Name is the plugin as the user sees it; $What says in plain words what it does.
        if ($optIns.ContainsKey($Key)) { return $optIns[$Key] }
        $switches = @{ 'phi-guard' = [bool]$PhiGuard; 'one-tools' = [bool]$OneTools; 'bluestep-one' = [bool]$BluestepOne }
        $sw = switch ($Key) { 'phi-guard' { '-PhiGuard' } 'one-tools' { '-OneTools' } default { '-BluestepOne' } }
        if ($switches[$Key]) { $a = [pscustomobject]@{ Yes = $true; How = $sw } }
        elseif ($NoOptIns) { $a = [pscustomobject]@{ Yes = $false; How = '-NoOptIns' } }
        elseif ($DryRun) { $a = [pscustomobject]@{ Yes = $false; How = "dry run, not asked; a real run asks y/N, or pass $sw" } }
        else {
            Show-TurnBlock $Key "Install ${Name}?" (@($What) + @('y = install it now, n = skip it (you can add it later by running this again)'))
            try {
                $ans = Read-TurnAnswer "Install ${Name}?" "Install $Name now? [y/N]"
                $yes = [bool]($ans -match '^\s*(?i:y|yes)\s*$')
                $a = [pscustomobject]@{ Yes = $yes; How = $(if ($yes) { 'you answered y' } else { 'you answered N' }) }
                Write-TurnEcho $(if ($yes) { "${Name}: will be installed" } else { "${Name}: skipped" })
            } catch {
                $a = [pscustomobject]@{ Yes = $false; How = "this terminal cannot read input; pass $sw to install it" }
                Write-TurnEcho "${Name}: skipped (this window cannot read an answer)"
            }
        }
        $optIns[$Key] = $a
        Write-Log "opt-in ${Key}: $($a.Yes) ($($a.How))"
        return $a
    }

    function Test-GitHubSignedIn {
        # Read only. True when the GitHub step signed in or found a sign-in; with -SkipToken or
        # -SkipGitHub that step did not look, so gh is asked here.
        if ($runFlags.GitHubIn) { return $true }
        $gh = Get-Command gh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $gh) { return $false }
        $runFlags.GitHubIn = [bool](Get-GhStatus $gh.Source).LoggedIn
        return $runFlags.GitHubIn
    }

    function Test-GitHubRepoAccess([string]$Repo) {
        # Read only: can this machine's GitHub login see the repo? Ok, Detail.
        $gh = Get-Command gh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if (-not $gh) { return [pscustomobject]@{ Ok = $false; Detail = 'gh is not installed, so access cannot be checked (see the gh item)' } }
        $r = Invoke-Captured $gh.Source @('api', "repos/$Repo", '--jq', '.full_name') 60 -Activity "Checking that your GitHub login can open $Repo" -Eta 'a few seconds'
        Write-Log "gh api repos/${Repo}: exit $($r.ExitCode) $((($r.Output, $r.Error) -join ' ').Trim())"
        if ($r.ExitCode -eq 0) { return [pscustomobject]@{ Ok = $true; Detail = 'access ok' } }
        $text = (($r.Output, $r.Error) -join ' ')
        $why = if ($text -match 'auth login|not logged in|authentication required') { 'not signed in to GitHub (see the github login item)' }
            elseif ($text -match '(?i)SAML|SSO') { "your GitHub login is not authorized for the organization's single sign-on" }
            elseif ($text -match '404|Not Found') { 'your GitHub login cannot see it' }
            else { "gh api exit $($r.ExitCode): $(Get-OutputTail $r)" }
        return [pscustomobject]@{ Ok = $false; Detail = $why }
    }

    # ---- Claude Code

    function Get-ClaudeConfigDir {
        if ($env:CLAUDE_CONFIG_DIR) { return $env:CLAUDE_CONFIG_DIR }
        return (Join-Path $env:USERPROFILE '.claude')
    }

    function Find-ClaudeCli {
        $c = Get-Command claude -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($c) { return $c.Source }
        $p = Join-Path $env:USERPROFILE '.local\bin\claude.exe'
        if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
        return $null
    }

    function Get-ManagedSettingsSources {
        # Claude Code's managed (organization) settings on Windows, read only: the files under
        # Program Files\ClaudeCode (and the older ProgramData path) and the policy registry value.
        $out = @()
        $files = @()
        if ($env:ProgramFiles) {
            $files += Join-Path $env:ProgramFiles 'ClaudeCode\managed-settings.json'
            $d = Join-Path $env:ProgramFiles 'ClaudeCode\managed-settings.d'
            if (Test-Path -LiteralPath $d) { $files += @(Get-ChildItem -LiteralPath $d -Filter '*.json' -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName }) }
        }
        if ($env:ProgramData) { $files += Join-Path $env:ProgramData 'ClaudeCode\managed-settings.json' }
        foreach ($f in $files) { $j = Read-JsonFile $f; if ($j) { $out += [pscustomobject]@{ Where = $f; Json = $j } } }
        foreach ($key in 'HKLM:\SOFTWARE\Policies\ClaudeCode', 'HKCU:\SOFTWARE\Policies\ClaudeCode') {
            try {
                $v = (Get-ItemProperty -LiteralPath $key -Name 'Settings' -ErrorAction Stop).Settings
                if ($v) { $out += [pscustomobject]@{ Where = "$key\Settings"; Json = ($v | ConvertFrom-Json) } }
            } catch { }
        }
        return $out
    }

    function Get-ManagedMarketplace([string]$Name) {
        foreach ($s in @(Get-ManagedSettingsSources)) {
            $e = Get-JsonProp (Get-JsonProp $s.Json 'extraKnownMarketplaces') $Name
            if ($e) { return [pscustomobject]@{ Where = $s.Where; Source = (Get-JsonProp $e 'source') } }
        }
        return $null
    }

    function Get-ClaudeState([string]$Claude) {
        # Registered marketplaces (name -> source) and plugins installed at user or managed scope
        # (id -> entry). From the CLI's --json output, or, in a dry run before the CLI exists,
        # from the two files it keeps under ~\.claude\plugins. Throws when they cannot be read.
        $st = [pscustomobject]@{ Marketplaces = @{}; Installed = @{} }
        if ($Claude) {
            $r = Invoke-Captured $Claude @('plugin', 'marketplace', 'list', '--json') 120 -Activity 'Reading the Claude Code plugin marketplaces' -Eta 'a few seconds'
            if ($r.ExitCode -ne 0) { throw "claude plugin marketplace list exit $($r.ExitCode): $(Get-OutputTail $r)" }
            foreach ($m in @(ConvertFrom-JsonText $r.Output)) { if ($m.name) { $st.Marketplaces[[string]$m.name] = $m } }
            $r = Invoke-Captured $Claude @('plugin', 'list', '--json') 120 -Activity 'Reading the installed Claude Code plugins' -Eta 'a few seconds'
            if ($r.ExitCode -ne 0) { throw "claude plugin list exit $($r.ExitCode): $(Get-OutputTail $r)" }
            foreach ($p in @(ConvertFrom-JsonText $r.Output)) {
                if ($p.id -and ($p.scope -eq 'user' -or $p.scope -eq 'managed')) { $st.Installed[[string]$p.id] = $p }
            }
            return $st
        }
        $dir = Join-Path (Get-ClaudeConfigDir) 'plugins'
        $km = Read-JsonFile (Join-Path $dir 'known_marketplaces.json')
        if ($km) { foreach ($p in $km.PSObject.Properties) { $st.Marketplaces[$p.Name] = (Get-JsonProp $p.Value 'source') } }
        $ip = Get-JsonProp (Read-JsonFile (Join-Path $dir 'installed_plugins.json')) 'plugins'
        if ($ip) {
            foreach ($p in $ip.PSObject.Properties) {
                foreach ($e in @($p.Value)) { if ($e.scope -eq 'user' -or $e.scope -eq 'managed') { $st.Installed[$p.Name] = $e } }
            }
        }
        return $st
    }

    function Confirm-ClaudeMarketplace([string]$Claude, $State, [string]$Name, [string]$Source) {
        # Read first, add only when absent, never remove ("marketplace remove" uninstalls its
        # plugins and deletes their saved options and secrets). Returns $true when plugins can be
        # installed against it (or would be, in a dry run).
        $item = "claude-code: marketplace $Name"
        $managed = Get-ManagedMarketplace $Name
        $reg = $State.Marketplaces[$Name]
        if ($reg) {
            $info = Get-SourceInfo $reg
            $origin = if ($managed) { "from managed settings ($($managed.Where)), " } else { '' }
            switch (Compare-MarketplaceSource $info $Source) {
                'same'  { Add-Result $item 'ok' "registered, ${origin}$($info.Text)" }
                'old'   { Add-Result $item 'ok' "registered under the old name, ${origin}$($info.Text); it keeps working through GitHub's redirect, so it is left as is" }
                default { Add-Result $item 'ok' "registered, ${origin}from another source ($($info.Text)); left as is, plugins install from it" }
            }
            return $true
        }
        if ($managed) {
            Add-Result $item 'ok' "defined by managed settings ($($managed.Where)) and not registered here yet; left to your organization; the installs below try it"
            return $true
        }
        # Not registered. A user settings entry for this name decides the source: an add from any
        # other source is refused while it exists, and this script does not change its source
        # (the only key it writes there is autoUpdate, in Set-MarketplaceAutoUpdate).
        $addSrc = $Source
        $why = 'not registered'
        $userEntry = Get-JsonProp (Get-JsonProp (Read-JsonFile (Join-Path (Get-ClaudeConfigDir) 'settings.json')) 'extraKnownMarketplaces') $Name
        if ($userEntry) {
            $ui = Get-SourceInfo (Get-JsonProp $userEntry 'source')
            if ($ui.Value -and @('github', 'git', 'url', 'directory') -contains $ui.Kind) {
                $addSrc = $ui.Value
                $why = "not registered; your settings.json lists it from $($ui.Text), so it is added from there"
            }
        }
        if ($DryRun) { Add-Result $item 'would install' "${why}; would run: claude plugin marketplace add $addSrc --scope user"; return $true }
        $r = Invoke-PluginCommand $Claude 'claude' @('plugin', 'marketplace', 'add', $addSrc, '--scope', 'user') -What "Adding the $Name plugin marketplace to Claude Code" -Eta 'up to a minute'
        if ($r.ExitCode -ne 0) { Add-Result $item 'failed' "claude plugin marketplace add $addSrc exit $($r.ExitCode): $(Get-OutputTail $r)"; return $false }
        Add-Result $item 'installed' "added from $addSrc (user scope)"
        return $true
    }

    function Install-ClaudePlugin([string]$Claude, $State, [string]$Id, [bool]$Ready, [string]$Min, [string]$Why) {
        # User scope. Already installed: left alone, unless its version is below $Min (from
        # tool-versions.json); then it is updated. $Why ("needed by one-tools") goes in the
        # detail. Records in $runFlags.PluginOk whether the plugin is (or, in a dry run, would be)
        # installed at or above $Min, which the plugins that require it check. Returns $true when
        # it is (or would be) installed.
        $name = ($Id -split '@')[0]
        $item = 'claude-code: ' + $name
        $for = if ($Why) { "; $Why" } else { '' }
        $have = $State.Installed[$Id]
        if ($have) {
            $off = ($have.enabled -eq $false)
            $note = if ($off) { ', disabled (left as is)' } else { '' }
            $ver = [string]$have.version
            $parts = ConvertTo-VersionParts $ver
            $below = $false
            if ($Min -and $parts) {
                $cmp = Compare-Version $ver $Min
                # A pre-release of the minimum (0.46.0-beta) is still below it.
                $below = ($cmp -lt 0) -or ($cmp -eq 0 -and $ver -match '^\s*v?\d+(\.\d+)*-')
            } elseif ($Min) {
                $note += "; its version '$ver' could not be compared with the $Min this setup needs"
            }
            if (-not $below) {
                Add-Result $item 'ok' "installed ($($have.scope) scope$(if ($ver) { ', ' + $ver })$note$for)"
                $runFlags.PluginOk[$Id] = $true
                return $true
            }
            if ($have.scope -ne 'user') {
                Add-Result $item 'needs IT' "$ver is installed at $($have.scope) scope, below the $Min this setup needs; ask IT to update it"
                $runFlags.PluginOk[$Id] = $false
                return $true
            }
            $runFlags.PluginOk[$Id] = [bool](Update-ClaudePlugin $Claude $State $Id $ver $Min $for $off)
            return $true
        }
        if (-not $Ready) { Add-Result $item 'skipped' "its marketplace is not registered (see the marketplace item)"; $runFlags.PluginOk[$Id] = $false; return $false }
        if ($DryRun) { Add-Result $item 'would install' "would run: claude plugin install $Id --scope user$for"; $runFlags.PluginOk[$Id] = $true; return $true }
        # No -y: it would also accept a marketplace-declared install command nobody saw.
        $r = Invoke-PluginCommand $Claude 'claude' @('plugin', 'install', $Id, '--scope', 'user') -What "Installing $name for Claude Code" -Eta 'up to a minute'
        if ($r.ExitCode -ne 0) { Add-Result $item 'failed' "claude plugin install $Id exit $($r.ExitCode): $(Get-OutputTail $r)"; $runFlags.PluginOk[$Id] = $false; return $false }
        Add-Result $item 'installed' "$Id (user scope$for)"
        $runFlags.PluginOk[$Id] = $true
        return $true
    }

    function Update-ClaudePlugin([string]$Claude, $State, [string]$Id, [string]$From, [string]$Min, [string]$For, [bool]$WasDisabled) {
        # A user-scope plugin below its minimum: "claude plugin update" (it refreshes the
        # marketplace first), then "claude plugin install" again, because an update does not
        # install a dependency the new version adds and an install of an installed plugin does.
        # That install also turns a disabled plugin back on, so a plugin the user had disabled is
        # disabled again. Then the version is read back. Returns $true when it reached $Min.
        $name = ($Id -split '@')[0]
        $item = 'claude-code: ' + $name
        $kept = if ($WasDisabled) { ', kept disabled' } else { '' }
        if ($DryRun) {
            $again = if ($WasDisabled) { ", then claude plugin disable $Id --scope user (it is disabled now)" } else { '' }
            Add-Result $item 'would update' "$From is below $Min; would run: claude plugin update $Id --scope user, then claude plugin install $Id --scope user$again$For"
            return $true
        }
        $r = Invoke-PluginCommand $Claude 'claude' @('plugin', 'update', $Id, '--scope', 'user') -What "Updating $name for Claude Code ($From is below $Min)" -Eta 'up to a minute'
        if ($r.ExitCode -ne 0) { Add-Result $item 'failed' "$From is below $Min, and claude plugin update $Id exit $($r.ExitCode): $(Get-OutputTail $r)"; return $false }
        $r = Invoke-PluginCommand $Claude 'claude' @('plugin', 'install', $Id, '--scope', 'user') -What "Installing what the new $name needs" -Eta 'up to a minute'
        $deps = if ($r.ExitCode -ne 0) { "; then claude plugin install $Id (for what the new version needs) exit $($r.ExitCode): $(Get-OutputTail $r)" } else { '' }
        $stillOn = ''
        if ($WasDisabled) {
            $r = Invoke-PluginCommand $Claude 'claude' @('plugin', 'disable', $Id, '--scope', 'user') -What "Turning $name off again, as it was" -Eta 'a few seconds'
            if ($r.ExitCode -ne 0) { $stillOn = "; it was disabled, the update turned it on, and claude plugin disable $Id exit $($r.ExitCode): $(Get-OutputTail $r)" }
        }
        $now = $null
        try {
            $fresh = Get-ClaudeState $Claude
            foreach ($k in @($fresh.Installed.Keys)) { $State.Installed[$k] = $fresh.Installed[$k] }
            if ($fresh.Installed[$Id]) { $now = [string]$fresh.Installed[$Id].version }
        } catch { Write-Log "could not read the plugins back after updating ${Id}: $($_.Exception.Message)" 'warn' }
        if (-not (ConvertTo-VersionParts $now)) { Add-Result $item 'failed' "updated from $From, but its new version could not be read back$deps$stillOn"; return $false }
        if ((Compare-Version $now $Min) -lt 0) { Add-Result $item 'failed' "claude plugin update left it at $now, still below $Min (its marketplace may not serve $Min yet)$deps$stillOn"; return $false }
        if ($deps) { Add-Result $item 'failed' "updated $From -> $now$deps$stillOn"; return $true }
        if ($stillOn) { Add-Result $item 'needs you' "updated $From -> $now$stillOn; turn it off again in /plugin if you want it off"; return $true }
        Add-Result $item 'updated' "$From -> $now (user scope$kept$For)"
        return $true
    }

    function Test-EnvOn($Value) {
        # "1" or "true" (any case); "0", "false" and empty do not count.
        if ($null -eq $Value) { return $false }
        return (@('1', 'true') -contains ([string]$Value).Trim().ToLowerInvariant())
    }

    function Get-AutoUpdateBlockers {
        # User-level values that turn the whole plugin auto-update pass off (Claude Code docs,
        # plugins/loading, "When auto-update runs"), unless FORCE_AUTOUPDATE_PLUGINS is set: the
        # user environment and the env block of the user settings.json. This window's own
        # environment is not read: a terminal opened from an app can inherit that app's values.
        $envBlock = Get-JsonProp (Read-JsonFile (Join-Path (Get-ClaudeConfigDir) 'settings.json')) 'env'
        if ((Test-EnvOn ([Environment]::GetEnvironmentVariable('FORCE_AUTOUPDATE_PLUGINS', 'User'))) -or (Test-EnvOn (Get-JsonProp $envBlock 'FORCE_AUTOUPDATE_PLUGINS'))) { return @() }
        $out = @()
        foreach ($n in 'DISABLE_UPDATES', 'DISABLE_AUTOUPDATER', 'CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC') {
            if (Test-EnvOn ([Environment]::GetEnvironmentVariable($n, 'User'))) { $out += "$n (user environment)" }
            elseif (Test-EnvOn (Get-JsonProp $envBlock $n)) { $out += "$n (settings.json env)" }
        }
        return $out
    }

    function ConvertFrom-JsonKeepText([string]$Text) {
        # PowerShell 7 turns date-like strings into dates; 7.5+ can be told not to.
        if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { return ($Text | ConvertFrom-Json -DateKind String) }
        return ($Text | ConvertFrom-Json)
    }

    function ConvertTo-JsonString([string]$Text) {
        # A JSON string literal that escapes only what JSON requires (quote, backslash, control
        # characters). ConvertTo-Json on Windows PowerShell 5.1 also escapes & < > and ', which
        # would turn a hook's "a && b" into "a && b" in the user's file.
        $sb = New-Object System.Text.StringBuilder
        [void]$sb.Append('"')
        foreach ($ch in $Text.ToCharArray()) {
            switch ($ch) {
                '"' { [void]$sb.Append('\"'); continue }
                '\' { [void]$sb.Append('\\'); continue }
                "`n" { [void]$sb.Append('\n'); continue }
                "`r" { [void]$sb.Append('\r'); continue }
                "`t" { [void]$sb.Append('\t'); continue }
                default {
                    if ([int]$ch -lt 0x20) { [void]$sb.Append(('\u{0:x4}' -f [int]$ch)) } else { [void]$sb.Append($ch) }
                }
            }
        }
        [void]$sb.Append('"')
        return $sb.ToString()
    }

    function ConvertTo-IndentedJson($Value, [int]$Depth = 0) {
        # Two-space JSON, the layout Claude Code writes its settings in (Windows PowerShell 5.1's
        # ConvertTo-Json pads with long runs of spaces). Strings keep their characters; numbers are
        # written in their plain invariant form (so 1e3 comes back as 1000).
        $pad = '  ' * ($Depth + 1)
        $end = '  ' * $Depth
        $inv = [Globalization.CultureInfo]::InvariantCulture
        if ($null -eq $Value) { return 'null' }
        if ($Value -is [bool]) { if ($Value) { return 'true' } else { return 'false' } }
        if ($Value -is [string]) { return (ConvertTo-JsonString $Value) }
        if ($Value -is [datetime]) { return (ConvertTo-JsonString $Value.ToString('o', $inv)) }
        if ($Value -is [double] -or $Value -is [single]) { return $Value.ToString('R', $inv) }
        # BigInteger (PowerShell 7, for very long integers) by name: its type may not be loaded on 5.1.
        if ($Value -is [int] -or $Value -is [long] -or $Value -is [decimal] -or $Value.GetType().FullName -eq 'System.Numerics.BigInteger') { return $Value.ToString($null, $inv) }
        if ($Value -is [ValueType]) { return (ConvertTo-JsonString ([string]$Value)) }
        if ($Value -is [System.Collections.IDictionary]) {
            if (-not $Value.Count) { return '{}' }
            $parts = foreach ($k in $Value.Keys) { $pad + (ConvertTo-JsonString ([string]$k)) + ': ' + (ConvertTo-IndentedJson $Value[$k] ($Depth + 1)) }
            return "{`n" + ($parts -join ",`n") + "`n$end}"
        }
        if ($Value -is [System.Collections.IEnumerable]) {
            $items = @($Value)
            if (-not $items.Count) { return '[]' }
            $parts = foreach ($i in $items) { $pad + (ConvertTo-IndentedJson $i ($Depth + 1)) }
            return "[`n" + ($parts -join ",`n") + "`n$end]"
        }
        $props = @($Value.PSObject.Properties)
        if (-not $props.Count) { return '{}' }
        $parts = foreach ($p in $props) { $pad + (ConvertTo-JsonString $p.Name) + ': ' + (ConvertTo-IndentedJson $p.Value ($Depth + 1)) }
        return "{`n" + ($parts -join ",`n") + "`n$end}"
    }

    function Set-MarketplaceAutoUpdate([string]$Name) {
        # Turns on auto-update for a marketplace this setup installs from, so its plugins keep
        # up after this run: "autoUpdate": true on its extraKnownMarketplaces entry in the user
        # settings.json, the first place Claude Code reads it from (docs: plugins/loading, "Which
        # marketplaces and plugins auto-update"). A value already set (managed settings, user
        # settings, or the /plugin toggle, which writes known_marketplaces.json and the settings
        # entry when there is one) is left as it is. The one key this script writes in
        # settings.json; the backup is the file as it was when the Claude Code step began.
        $item = "claude-code: auto-update $Name"
        $click = "in Claude Code: /plugin -> Marketplaces -> $Name -> Enable auto-update"
        $blockers = @(Get-AutoUpdateBlockers)
        $off = if ($blockers.Count) { "; note: $($blockers -join ', ') turns all plugin auto-updates off (unless FORCE_AUTOUPDATE_PLUGINS=1 is set too)" } else { '' }
        $desk = if ($agents['Claude desktop app']) { '; in the Claude desktop app it does not run (the app starts its sessions with Claude Code''s auto-updater off), so run this script again from time to time' } else { '' }
        foreach ($s in @(Get-ManagedSettingsSources)) {
            $v = Get-JsonProp (Get-JsonProp (Get-JsonProp $s.Json 'extraKnownMarketplaces') $Name) 'autoUpdate'
            if ($null -ne $v) {
                $what = if ($v -is [bool]) { if ($v) { 'on' } else { 'off' } } else { "set to $(ConvertTo-IndentedJson $v)" }
                Add-Result $item 'ok' "$what, by managed settings ($($s.Where)); left to your organization$off$desk"
                return
            }
        }
        $dir = Get-ClaudeConfigDir
        $path = Join-Path $dir 'settings.json'
        $settings = $null
        if (Test-Path -LiteralPath $path -PathType Leaf) {
            try { $settings = ConvertFrom-JsonKeepText ([IO.File]::ReadAllText($path)) }
            catch { Add-Result $item 'needs you' "$path could not be read as JSON ($($_.Exception.Message)), so it was not changed; $click"; return }
        }
        $ekm = Get-JsonProp $settings 'extraKnownMarketplaces'
        $entry = Get-JsonProp $ekm $Name
        $v = Get-JsonProp $entry 'autoUpdate'
        if ($v -is [bool] -and $v) { Add-Result $item 'ok' "on (your settings.json)$off$desk"; return }
        if ($v -is [bool]) { Add-Result $item 'ok' "off, as your settings.json says (left as is); to turn it on: $click$off"; return }
        if ($null -ne $v) { Add-Result $item 'needs you' "autoUpdate is $(ConvertTo-IndentedJson $v) in your settings.json, not true or false; left as is; $click"; return }
        $known = Get-JsonProp (Read-JsonFile (Join-Path $dir 'plugins\known_marketplaces.json')) $Name
        $v = Get-JsonProp $known 'autoUpdate'
        if ($v -is [bool] -and $v) { Add-Result $item 'ok' "on$off$desk"; return }
        if ($v -is [bool]) { Add-Result $item 'ok' "off, turned off in Claude Code (left as is); to turn it on: $click$off"; return }
        if ($DryRun) { Add-Result $item 'would install' "would set `"autoUpdate`": true on extraKnownMarketplaces.$Name in $path (after a backup copy)$off$desk"; return }
        # No entry yet (a marketplace added before Claude Code wrote one): it gets the source the
        # marketplace is registered from, so the declared and the registered source agree.
        $src = if ($entry) { $null } else { Get-JsonProp $known 'source' }
        if (-not $entry -and -not $src) { Add-Result $item 'needs you' "its registration could not be read, so auto-update was not turned on; $click"; return }
        if ($entry -and -not ($entry -is [System.Management.Automation.PSCustomObject])) { Add-Result $item 'needs you' "extraKnownMarketplaces.$Name in your settings.json is not an object; left as is; $click"; return }
        $ekmEmpty = ($null -eq $ekm) -or (($ekm -is [array]) -and -not $ekm.Count)
        if (-not $ekmEmpty -and -not ($ekm -is [System.Management.Automation.PSCustomObject])) { Add-Result $item 'needs you' "extraKnownMarketplaces in your settings.json is not an object; left as is; $click"; return }
        if ((Test-Path -LiteralPath $path -PathType Leaf) -and (Get-Item -LiteralPath $path).IsReadOnly) { Add-Result $item 'needs you' "$path is read-only, so it was not changed; $click"; return }
        $backup = $null
        $prior = $null      # the file before this write, put back if the write goes wrong
        $wrote = $false
        try {
            if (Test-Path -LiteralPath $path -PathType Leaf) { $prior = [IO.File]::ReadAllBytes($path) }
            if ($null -eq $settings) { $settings = New-Object psobject }
            if ($ekmEmpty) { $ekm = New-Object psobject; $settings | Add-Member -NotePropertyName 'extraKnownMarketplaces' -NotePropertyValue $ekm -Force }
            if ($null -eq $entry) {
                $entry = New-Object psobject
                $entry | Add-Member -NotePropertyName 'source' -NotePropertyValue $src
                $ekm | Add-Member -NotePropertyName $Name -NotePropertyValue $entry -Force
            }
            $entry | Add-Member -NotePropertyName 'autoUpdate' -NotePropertyValue $true -Force
            # One backup per run: the file as it was when the Claude Code step began, before any
            # "claude plugin" command of this run changed it.
            $backup = $runFlags.SettingsBackup
            if (-not $backup -and $null -ne $runFlags.SettingsBefore) {
                $backup = "$path.bootstrap-$(Get-Date -Format 'yyyyMMdd-HHmmss').bak"
                [IO.File]::WriteAllBytes($backup, $runFlags.SettingsBefore)
                $runFlags.SettingsBackup = $backup
            }
            if (-not (Test-Path -LiteralPath $dir)) { [void](New-Item -ItemType Directory -Path $dir -Force) }
            $json = ConvertTo-IndentedJson $settings
            $wrote = $true
            [IO.File]::WriteAllText($path, $json + "`n", (New-Object Text.UTF8Encoding($false)))
            $back = Get-JsonProp (Get-JsonProp (ConvertFrom-JsonKeepText ([IO.File]::ReadAllText($path))) 'extraKnownMarketplaces') $Name
            if ((Get-JsonProp $back 'autoUpdate') -ne $true) { throw 'the new value did not read back' }
        } catch {
            $why = $_.Exception.Message
            if ($wrote) {
                try {
                    if ($null -ne $prior) { [IO.File]::WriteAllBytes($path, $prior) } else { Remove-Item -LiteralPath $path -Force }
                    $why += '; the file was put back as it was'
                } catch { $why += "; putting it back failed too$(if ($backup) { ", the copy from before this run is at $backup" })" }
            }
            Add-Result $item 'failed' "could not turn auto-update on in ${path}: $why; $click"
            return
        }
        $bk = if ($backup) { " (backup from before this run: $backup)" } elseif ($null -eq $runFlags.SettingsBefore) { ' (there was no settings.json before this run)' } else { '' }
        Add-Result $item 'installed' ("turned on: `"autoUpdate`": true in $path$bk; Claude Code updates these plugins in the background, a few minutes into a session$off$desk")
    }

    function Invoke-ClaudePlugins {
        Say '[plugins: Claude Code]' 'step'
        $claude = Find-ClaudeCli
        if (-not $claude -and -not $DryRun) {
            Add-Result 'claude-code: plugins' 'needs you' 'the claude CLI is not available (see the claude item); run this script again once it is'
            return
        }
        if (-not $claude) { Say '    the claude CLI is not installed yet: reading its plugin files instead' }
        try { $state = Get-ClaudeState $claude } catch { Add-Result 'claude-code: plugins' 'failed' "could not read the plugin state: $($_.Exception.Message)"; return }

        # The user settings.json before any "claude plugin" command of this run touches it: the
        # backup Set-MarketplaceAutoUpdate writes is this, so it undoes the whole run there.
        $runFlags.PluginOk = @{}
        $runFlags.SettingsBefore = $null
        $sp = Join-Path (Get-ClaudeConfigDir) 'settings.json'
        if (Test-Path -LiteralPath $sp -PathType Leaf) { try { $runFlags.SettingsBefore = [IO.File]::ReadAllBytes($sp) } catch { Write-Log "could not read ${sp}: $($_.Exception.Message)" 'warn' } }

        # plugins.<name> in tool-versions.json: its id, the lowest version it must be at ("min"),
        # and the other entries it needs ("requires", installed first and checked before it).
        $spec = @{}
        if ($versions.plugins) { foreach ($p in $versions.plugins.PSObject.Properties) { if ((Get-JsonProp $p.Value 'id')) { $spec[$p.Name] = $p.Value } } }
        $done = @{}        # entries already handled in this run
        $autoUpdate = New-Object System.Collections.Generic.List[string]

        $ready = Confirm-ClaudeMarketplace $claude $state $MarketplaceName $RepoSlug
        if ($ready) { $autoUpdate.Add($MarketplaceName) }

        function Get-SpecReady([string]$Key) {
            # Whether the marketplace of plugins.<Key> is registered (or added now).
            $mk = $spec[$Key].marketplace
            if (-not $mk -or -not $mk.name -or [string]$mk.name -eq $MarketplaceName) { return $ready }
            $ok = Confirm-ClaudeMarketplace $claude $state ([string]$mk.name) ([string]$mk.source)
            if ($ok) { $autoUpdate.Add([string]$mk.name) }
            return $ok
        }

        function Install-SpecPlugin([string]$Key, [bool]$Ready, [string]$Why) {
            # plugins.<Key>, once what it requires is at its minimum; otherwise it is not installed
            # (or, when it already is, the item says what it still needs).
            $s = $spec[$Key]
            $id = [string]$s.id
            $item = 'claude-code: ' + ($id -split '@')[0]
            $done[$Key] = $true
            $unmet = @(foreach ($r in @($s.requires)) { if ($r -and $spec[[string]$r] -and -not $runFlags.PluginOk[[string]$spec[[string]$r].id]) { [string]$r } })
            if ($unmet.Count) {
                $need = "needs $($unmet -join ' and ') at the version this setup needs first (see that item); run this script again once it is"
                if ($state.Installed[$id]) { Add-Result $item 'needs you' "installed, but it $need" } else { Add-Result $item 'skipped' "not installed: it $need" }
                $runFlags.PluginOk[$id] = $false
                return $false
            }
            return (Install-ClaudePlugin $claude $state $id $Ready ([string]$s.min) $Why)
        }

        function Install-Requires([string]$Key) {
            # What plugins.<Key> requires and this run has not handled yet, installed first.
            foreach ($r in @($spec[$Key].requires)) {
                if (-not $r -or $done[[string]$r]) { continue }
                $r = [string]$r
                $done[$r] = $true
                if (-not $spec[$r]) { Add-Result "claude-code: $r" 'failed' "tool-versions.json has no plugins.$r entry, which $Key requires"; continue }
                Install-Requires $r
                [void](Install-SpecPlugin $r (Get-SpecReady $r) "needed by $(($spec[$Key].id -split '@')[0])")
            }
        }

        foreach ($n in 'bluestep-tools', 'core-tools') {
            if ($spec[$n]) { Install-Requires $n; [void](Install-SpecPlugin $n $ready '') }
            else { [void](Install-ClaudePlugin $claude $state "$n@$MarketplaceName" $ready '' '') }
            $done[$n] = $true
        }

        $pg = "phi-guard@$MarketplaceName"
        if ($state.Installed[$pg]) { [void](Install-ClaudePlugin $claude $state $pg $ready '' '') }
        else {
            $c = Get-OptIn 'phi-guard' 'phi-guard' (Get-PhiGuardWhat)
            if ($c.Yes) { [void](Install-ClaudePlugin $claude $state $pg $ready '' '') } else { Add-Result 'claude-code: phi-guard' 'skipped' "opt-in, not chosen ($($c.How))" }
        }

        # one-tools: decided here, installed last, so what it requires is in place before it.
        # Its id, marketplace and access repo come only from tool-versions.json.
        $ot = $spec['one-tools']
        $otGo = $null       # install (or check) one-tools at the end: @{ Ready }
        $otWants = $false   # installed or chosen: what it requires is installed as well
        if (-not $ot -or -not $ot.marketplace -or -not $ot.marketplace.name -or -not $ot.marketplace.source) {
            Add-Result 'claude-code: one-tools' 'skipped' 'tool-versions.json has no complete plugins.one-tools entry'
        } else {
            $otId = [string]$ot.id
            $otName = ($otId -split '@')[0]
            $otItem = 'claude-code: ' + $otName
            $mName = [string]$ot.marketplace.name
            $mSrc = [string]$ot.marketplace.source
            # The same plugin from another marketplace (one-tools@bluestep, before it moved): never
            # install a second copy, since a session loads only one of them.
            $other = @($state.Installed.Keys | Where-Object { ($_ -split '@')[0] -eq $otName -and $_ -ne $otId })
            if ($state.Installed[$otId]) {
                $otWants = $true
                $otGo = @{ Ready = $true }
                if ($mName -ne $MarketplaceName -and $state.Marketplaces[$mName]) { $autoUpdate.Add($mName) }
            } elseif ($other.Count) {
                Add-Result $otItem 'needs you' "$($other -join ', ') is installed from another marketplace; switch to $otId as its README says (do not keep both)"
                $runFlags.OneTools = $true
                $otWants = $true
            } elseif (-not $staff) {
                # Not staff: one-tools is not for them, so it is neither asked about nor reported.
                Write-Log 'one-tools: not offered (no -Internal)'
            } elseif (-not $DryRun -and -not $OneTools -and -not $NoOptIns -and $ot.accessRepo -and -not (Test-GitHubSignedIn)) {
                # A private repo: without a GitHub sign-in the install cannot work, so the
                # question is not asked. -OneTools still tries and says what is missing.
                Skip-Turn 'one-tools'
                Add-Result $otItem 'skipped' "not offered: it needs a GitHub sign-in with access to $($ot.accessRepo). Run this script again and sign in to GitHub to add it"
            } else {
                $c = Get-OptIn 'one-tools' $otName (Get-OneToolsWhat $otName ([string]$ot.accessRepo))
                if (-not $c.Yes) { Add-Result $otItem 'skipped' "opt-in, not chosen ($($c.How))" }
                else {
                    # Chosen: what it requires comes too, even while access to it is still missing.
                    $otWants = $true
                    $acc = if ($ot.accessRepo) { Test-GitHubRepoAccess ([string]$ot.accessRepo) } else { [pscustomobject]@{ Ok = $true } }
                    if (-not $acc.Ok) { Add-Result $otItem 'needs you' "ask for access to $($ot.accessRepo): $($acc.Detail); then run this script again" }
                    else { $otGo = @{ Ready = (Get-SpecReady 'one-tools') } }
                }
            }
        }
        if ($otWants) {
            Install-Requires 'one-tools'
            Skip-Turn 'bluestep-one'
        }

        # bluestep-one on its own: an opt-in for building components without one-tools.
        $bo = $spec['bluestep-one']
        if ($bo -and -not $done['bluestep-one']) {
            $boId = [string]$bo.id
            $boName = ($boId -split '@')[0]
            $boYes = [bool]$state.Installed[$boId]
            if (-not $boYes) {
                $c = Get-OptIn 'bluestep-one' $boName (Get-BluestepOneWhat $boName)
                $boYes = $c.Yes
                if (-not $boYes) { Add-Result "claude-code: $boName" 'skipped' "opt-in, not chosen ($($c.How))" }
            }
            if ($boYes) { Install-Requires 'bluestep-one'; [void](Install-SpecPlugin 'bluestep-one' $ready '') }
        }
        if ($bo) { $runFlags.BluestepOne = [bool]$runFlags.PluginOk[[string]$bo.id] }

        if ($otGo) { $runFlags.OneTools = [bool](Install-SpecPlugin 'one-tools' $otGo.Ready '') }

        foreach ($m in @($autoUpdate | Select-Object -Unique)) {
            try { Set-MarketplaceAutoUpdate $m } catch { Add-Result "claude-code: auto-update $m" 'failed' $_.Exception.Message }
        }
    }

    # ---- Codex

    function Find-CodexCli {
        # On PATH (the CLI), or inside the desktop app's MSIX package (app\resources\codex.exe).
        $c = Get-Command codex -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($c) { return $c.Source }
        try {
            $pkg = Get-AppxPackage -Name 'OpenAI.Codex' -ErrorAction Stop | Select-Object -First 1
            if ($pkg -and $pkg.InstallLocation) {
                $p = Join-Path $pkg.InstallLocation 'app\resources\codex.exe'
                if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
            }
        } catch { Write-Log "Get-AppxPackage OpenAI.Codex: $($_.Exception.Message)" }
        return $null
    }

    function Read-CodexConfig {
        # Read only, the parts of config.toml step 6 needs: [marketplaces.<name>] (source_type,
        # source), [plugins."<id>"] (installed), [hooks.state."<id>:..."] with trusted_hash.
        $codexHome = if ($env:CODEX_HOME) { $env:CODEX_HOME } else { Join-Path $env:USERPROFILE '.codex' }
        $cfg = [pscustomobject]@{ Path = (Join-Path $codexHome 'config.toml'); Marketplaces = @{}; Plugins = @{}; Trusted = @{} }
        if (-not (Test-Path -LiteralPath $cfg.Path -PathType Leaf)) { return $cfg }
        $parts = @()
        foreach ($line in [IO.File]::ReadAllLines($cfg.Path)) {
            $l = $line.Trim()
            if ($l -match '^\[([^\[\]]+)\]\s*(#.*)?$') {
                $parts = @([regex]::Matches($Matches[1], '"((?:[^"\\]|\\.)*)"|''([^'']*)''|([^.\s"'']+)') | ForEach-Object {
                    if ($_.Groups[1].Success) { $_.Groups[1].Value } elseif ($_.Groups[2].Success) { $_.Groups[2].Value } else { $_.Groups[3].Value } })
                if ($parts.Count -eq 2 -and $parts[0] -eq 'marketplaces') { $cfg.Marketplaces[$parts[1]] = @{} }
                if ($parts.Count -eq 2 -and $parts[0] -eq 'plugins') { $cfg.Plugins[$parts[1]] = $true }
                continue
            }
            if ($l -notmatch '^([A-Za-z0-9_\-]+)\s*=\s*(.+)$') { continue }
            $key = $Matches[1]
            $raw = $Matches[2].Trim()
            $val = if ($raw -match '^"((?:[^"\\]|\\.)*)"') { $Matches[1] -replace '\\(.)', '$1' } elseif ($raw -match "^'([^']*)'") { $Matches[1] } else { $raw }
            if ($parts.Count -eq 2 -and $parts[0] -eq 'marketplaces') { $cfg.Marketplaces[$parts[1]][$key] = $val }
            if ($parts.Count -eq 3 -and $parts[0] -eq 'hooks' -and $parts[1] -eq 'state' -and $key -eq 'trusted_hash') {
                $cfg.Trusted[($parts[2] -split ':')[0]] = $true
            }
        }
        return $cfg
    }

    function Invoke-CodexPlugins {
        Say '[plugins: Codex]' 'step'
        $codex = Find-CodexCli
        $cfg = Read-CodexConfig
        $clicks = "in Codex: Plugins -> add the marketplace $RepoSlug -> install bluestep-tools, then Review -> trust its hooks"
        if (-not $codex) { Add-Result 'codex: plugins' 'needs you' "no codex command found; $clicks"; return }
        Say "    codex: $codex"
        # codex-cli 0.166.0 "codex plugin --help": add (install from a configured marketplace),
        # list, remove, marketplace add|list|upgrade|remove. "codex plugin add --help": the
        # argument is PLUGIN@MARKETPLACE (or PLUGIN --marketplace NAME). Older builds lack "add".
        $h = Invoke-Captured $codex @('plugin', '--help') 30 -Activity 'Checking what this Codex can do with plugins' -Eta 'a few seconds'
        $canAdd = ($h.ExitCode -eq 0) -and ((($h.Output, $h.Error) -join "`n") -match '(?m)^\s+add\s')
        $item = "codex: marketplace $MarketplaceName"
        $mk = $cfg.Marketplaces[$MarketplaceName]
        $ready = $true
        if ($mk) {
            $kind = if ($mk['source_type'] -eq 'local') { 'directory' } else { [string]$mk['source_type'] }
            $info = Get-SourceInfo ([pscustomobject]@{ source = $kind; url = [string]$mk['source'] })
            switch (Compare-MarketplaceSource $info $RepoSlug) {
                'same'  { Add-Result $item 'ok' "registered, $($info.Text)" }
                'old'   { Add-Result $item 'ok' "registered under the old name, $($info.Text); it keeps working through GitHub's redirect, so it is left as is" }
                default { Add-Result $item 'ok' "registered from another source ($($info.Text)); left as is, plugins install from it" }
            }
        } elseif (-not $canAdd) {
            Add-Result 'codex: plugins' 'needs you' "this Codex has no plugin commands; $clicks"
            return
        } elseif ($DryRun) {
            Add-Result $item 'would install' "not registered; would run: codex plugin marketplace add $RepoSlug"
        } else {
            # Codex refuses a second add of the same name from another source; the read above
            # keeps that from happening, and nothing here ever removes a marketplace.
            $r = Invoke-PluginCommand $codex 'codex' @('plugin', 'marketplace', 'add', $RepoSlug) -What "Adding the $MarketplaceName plugin marketplace to Codex" -Eta 'up to a minute'
            if ($r.ExitCode -ne 0) { Add-Result $item 'failed' "codex plugin marketplace add $RepoSlug exit $($r.ExitCode): $(Get-OutputTail $r)"; $ready = $false }
            else { Add-Result $item 'installed' "added from $RepoSlug" }
        }

        $want = @("bluestep-tools@$MarketplaceName")
        $pg = "phi-guard@$MarketplaceName"
        $pgSkip = $null
        if ($cfg.Plugins.ContainsKey($pg)) { $want += $pg }
        else {
            $c = Get-OptIn 'phi-guard' 'phi-guard' (Get-PhiGuardWhat)
            if ($c.Yes) { $want += $pg } else { $pgSkip = "opt-in, not chosen ($($c.How))" }
        }
        $have = @()
        foreach ($id in $want) {
            $pItem = 'codex: ' + ($id -split '@')[0]
            if ($cfg.Plugins.ContainsKey($id)) { Add-Result $pItem 'ok' 'installed'; $have += $id; continue }
            if (-not $ready) { Add-Result $pItem 'skipped' 'its marketplace is not registered (see the marketplace item)'; continue }
            if (-not $canAdd) { Add-Result $pItem 'needs you' "in Codex: Plugins -> $MarketplaceName -> install $(($id -split '@')[0])"; $have += $id; continue }
            if ($DryRun) { Add-Result $pItem 'would install' "would run: codex plugin add $id"; $have += $id; continue }
            $r = Invoke-PluginCommand $codex 'codex' @('plugin', 'add', $id) -What "Installing $(($id -split '@')[0]) for Codex" -Eta 'up to a minute'
            if ($r.ExitCode -ne 0) { Add-Result $pItem 'failed' "codex plugin add $id exit $($r.ExitCode): $(Get-OutputTail $r)"; continue }
            Add-Result $pItem 'installed' $id
            $have += $id
        }
        if ($pgSkip) { Add-Result 'codex: phi-guard' 'skipped' $pgSkip }
        if ($optIns.ContainsKey('one-tools') -and $optIns['one-tools'].Yes) {
            # Not in this repo's Codex marketplace (.agents/plugins/marketplace.json): Claude Code only.
            Add-Result 'codex: one-tools' 'skipped' 'Claude Code only; Codex does not get it'
        }
        if ($optIns.ContainsKey('bluestep-one') -and $optIns['bluestep-one'].Yes) {
            # crossTool false in its plugin.json: not in the Codex or Cursor marketplace.
            Add-Result 'codex: bluestep-one' 'skipped' 'Claude Code only; Codex does not get it'
        }
        $untrusted = @($have | Where-Object { -not $cfg.Trusted.ContainsKey($_) } | ForEach-Object { ($_ -split '@')[0] })
        if ($untrusted.Count) {
            Add-Result 'codex: hook trust' 'needs you' ("Codex runs a plugin's hooks only after you trust them, once: open Codex -> Plugins -> " + ($untrusted -join ' and ') + ' -> Review -> trust. Again after an update that changes a hook.')
        }
    }

    # ---- Cursor

    function Invoke-CursorPlugins {
        # Cursor has no command to import a marketplace or install a plugin, so this only looks
        # for the plugin folders Cursor keeps (~\.cursor\plugins\cache\<owner>-<repo>\<plugin>,
        # old or new repo name) and otherwise lists the clicks.
        Say '[plugins: Cursor]' 'step'
        $cache = Join-Path $env:USERPROFILE '.cursor\plugins\cache'
        $dirs = @($RepoSlug, $OldRepoSlug | ForEach-Object { $_.Replace('/', '-') })
        $want = @('bluestep-tools')
        $found = @{}
        foreach ($p in 'bluestep-tools', 'phi-guard') {
            foreach ($d in $dirs) { if (Test-Path -LiteralPath (Join-Path $cache "$d\$p")) { $found[$p] = $true } }
        }
        if (-not $found['phi-guard']) {
            $c = Get-OptIn 'phi-guard' 'phi-guard' (Get-PhiGuardWhat)
            if ($c.Yes) { $want += 'phi-guard' }
        }
        $missing = @($want | Where-Object { -not $found[$_] })
        $present = @($found.Keys | Sort-Object)
        if (-not $missing.Count) { Add-Result 'cursor: plugins' 'ok' ("installed through Cursor: " + ($present -join ', ')); return }
        $steps = "in Cursor: (1) connect GitHub to Cursor (Connect GitHub in the sidebar, or Cursor settings); without it the import does nothing and shows no error; " +
            "(2) plugins -> Add Marketplace -> Import from Repo -> https://github.com/$RepoSlug; " +
            "(3) install " + ($missing -join ' and ') + " from it, and turn it on in Manage if it is off. Open your project folder first."
        Add-Result 'cursor: plugins' 'needs you' $steps
    }

    function Invoke-PluginsStep {
        $claudeHere = [bool]($agents['Claude Code CLI'] -or $agents['Claude desktop app'])
        if (-not $claudeHere -and -not $agents['Codex'] -and -not $agents['Cursor']) {
            Say '[plugins]' 'step'
            Add-Result 'plugins' 'skipped' 'no agent tool found (Claude Code CLI or desktop app, Cursor, Codex); install one and run this script again'
            return
        }
        # Run 1 of the prove-out: the desktop app's Code tab loads what the CLI installs, so the
        # Claude Code part covers both and the desktop app needs no clicks.
        if ($claudeHere) { try { Invoke-ClaudePlugins } catch { Add-Result 'claude-code: plugins' 'failed' $_.Exception.Message } }
        if ($agents['Codex']) { try { Invoke-CodexPlugins } catch { Add-Result 'codex: plugins' 'failed' $_.Exception.Message } }
        if ($agents['Cursor']) { try { Invoke-CursorPlugins } catch { Add-Result 'cursor: plugins' 'failed' $_.Exception.Message } }
    }

    function Get-PlannedTurns {
        # The YOUR TURN blocks this run expects to show, in order, from cheap read-only checks
        # (gh status, whether a token is set, the plugin files). The steps lower the count with
        # Skip-Turn when one is not needed after all, or add one (a refused token).
        $plan = New-Object System.Collections.Generic.List[string]
        if ($DryRun) { return ,$plan }
        if (-not $SkipGitAuthor -and (Test-ConsoleInteractive)) {
            $g = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($g -and (-not (Get-GitGlobal $g.Source 'user.name') -or -not (Get-GitGlobal $g.Source 'user.email'))) { $plan.Add('git-author') }
        }
        if (-not $SkipToken) {
            $gh = Get-Command gh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($staff -and -not $SkipGitHub -and $gh -and -not (Get-GhStatus $gh.Source).LoggedIn -and (Test-ConsoleInteractive)) { $plan.Add('github') }
            if (-not (Get-B6pStoreState).Exists -and -not (Get-UserTokenValue) -and -not $env:B6PT_TOKEN) { $plan.Add('token') }
        }
        if (-not $SkipPlugins -and -not $NoOptIns) {
            $claudeHere = [bool]($agents['Claude Code CLI'] -or $agents['Claude desktop app'])
            $cst = $null
            if ($claudeHere) { try { $cst = Get-ClaudeState $null } catch { $cst = $null } }
            $pg = "phi-guard@$MarketplaceName"
            if (-not $PhiGuard) {
                $lacks = $claudeHere -and -not ($cst -and $cst.Installed[$pg])
                if (-not $lacks -and $agents['Codex']) { $lacks = -not (Read-CodexConfig).Plugins.ContainsKey($pg) }
                if (-not $lacks -and $agents['Cursor']) {
                    $cache = Join-Path $env:USERPROFILE '.cursor\plugins\cache'
                    $lacks = -not (@($RepoSlug, $OldRepoSlug) | Where-Object { Test-Path -LiteralPath (Join-Path $cache ($_.Replace('/', '-') + '\phi-guard')) })
                }
                if ($lacks) { $plan.Add('phi-guard') }
            }
            $ot = Get-JsonProp $versions.plugins 'one-tools'
            # Asked only with a GitHub sign-in, so not when that step is skipped and there is none.
            $gh = Get-Command gh -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            $ghPossible = -not ($SkipGitHub -or $SkipToken) -or ($gh -and (Get-GhStatus $gh.Source).LoggedIn)
            if ($staff -and $ghPossible -and -not $OneTools -and $claudeHere -and $ot -and $ot.id -and -not ($cst -and $cst.Installed[[string]$ot.id])) { $plan.Add('one-tools') }
            # Asked only when one-tools is not chosen; a yes to one-tools drops it again (Skip-Turn).
            $bo = Get-JsonProp $versions.plugins 'bluestep-one'
            $otHave = [bool]($ot -and $ot.id -and $cst -and $cst.Installed[[string]$ot.id])
            if (-not $BluestepOne -and -not $OneTools -and -not $otHave -and $claudeHere -and $bo -and $bo.id -and -not ($cst -and $cst.Installed[[string]$bo.id])) { $plan.Add('bluestep-one') }
        }
        $plan.Add('next')
        return ,$plan
    }

    # ---------------------------------------------------------------- report (step 7)

    function Write-Report {
        Say 'Summary' 'step'
        $w = 12
        foreach ($r in $results) { if ($r.Item.Length -gt $w) { $w = $r.Item.Length } }
        Say ('  {0} {1} {2}' -f 'item'.PadRight($w), 'status'.PadRight(13), 'detail')
        Say ('  {0} {1} {2}' -f ('-' * $w), ('-' * 13), ('-' * 6))
        foreach ($r in $results) {
            $level = switch ($r.Status) { 'ok' { 'ok' } 'installed' { 'ok' } 'updated' { 'ok' } 'failed' { 'error' } 'needs you' { 'warn' } 'needs IT' { 'warn' } default { 'info' } }
            Say ('  {0} {1} {2}' -f $r.Item.PadRight($w), $r.Status.PadRight(13), $r.Detail) $level
        }
        Say ''
        Say "script version: $ScriptVersion"
        Say "log: $logFile"
        $failed = @($results | Where-Object { $_.Status -eq 'failed' }).Count
        $yours = @($results | Where-Object { $_.Status -eq 'needs you' -or $_.Status -eq 'needs IT' }).Count
        if ($failed) { Say "$failed item(s) failed (exit code 1). Fix what the detail says and run this script again: it keeps what works and repairs the rest." 'error' }
        if ($yours) { Say "$yours item(s) need you or IT: the detail says what to do. They alone do not fail the run." 'warn' }
        $next = 'quit the app fully (tray icon / menu bar -> Quit; closing the window is not enough), reopen it, open your project folder and run /b6p-setup'
        if ($runFlags.OneTools) { $next += ', and /one-setup for BlueStep One work' }
        elseif ($runFlags.BluestepOne) { $next += ', and /bluestep-one:setup in a BlueStep One component folder' }
        if ($DryRun) {
            # A dry run never beeps, asks or changes the window title: plain lines only.
            Say 'Dry run: nothing was changed. Run it again without -DryRun to apply.' 'step'
            Say "After that run: $next."
            return
        }
        Write-Log "Next: $next."
        if ($null -ne $turnState) { foreach ($k in @($turnState.Planned)) { if ($k -ne 'next') { Skip-Turn $k } } }
        $lines = @(
            'The tools are set up. To start using them:',
            '  1. Quit the app fully: tray icon / menu bar -> Quit; closing the window is not enough.',
            '     (Claude, Cursor or Codex: whichever you use.)',
            '  2. Open the app again.',
            '  3. Open your project folder in it.',
            '  4. Type /b6p-setup and press Enter.'
        )
        if ($runFlags.OneTools) { $lines += '  5. For BlueStep One work, also type /one-setup and press Enter.' }
        elseif ($runFlags.BluestepOne) { $lines += '  5. In a BlueStep One component folder, type /bluestep-one:setup and press Enter.' }
        if ($failed -or $yours) { $lines += 'First, look at the items above marked failed or needs you: their detail says what to do.' }
        Show-TurnBlock 'next' 'Restart the app' $lines
        Send-Attention
        Write-Host ''
    }

    # ---------------------------------------------------------------- main

    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    } catch { }
    try {
        # Corporate proxies: use the system proxy with the user's own credentials.
        [Net.WebRequest]::DefaultWebProxy.Credentials = [Net.CredentialCache]::DefaultNetworkCredentials
    } catch { }

    $platform = Get-Platform
    if ($platform.Os -ne 'windows') {
        Write-Host 'This script is for Windows. On macOS or Linux use bootstrap.sh.' -ForegroundColor Red
        return 1
    }

    $logDir = Join-Path $env:USERPROFILE '.bluestep\bootstrap'
    try {
        [void](New-Item -ItemType Directory -Path $logDir -Force)
        $logFile = Join-Path $logDir ((Get-Date -Format 'yyyyMMdd-HHmmss') + '.log')
        [IO.File]::WriteAllText($logFile, '', (New-Object Text.UTF8Encoding($false)))
    } catch {
        Write-Host "Could not open a log file in ${logDir}: $($_.Exception.Message). Going on without a log." -ForegroundColor Yellow
        $logFile = $null
    }

    try {
        Say "BlueStep bootstrap $ScriptVersion$(if ($DryRun) { ' (dry run: nothing is downloaded or changed)' })" 'step'
        Say "log: $logFile"
        Write-Log "PowerShell $($PSVersionTable.PSVersion) $($PSVersionTable.PSEdition); Windows $([Environment]::OSVersion.Version)"
        $elevated = $false
        try { $elevated = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) } catch { }
        if ($elevated) {
            # Run as administrator, Git for Windows' installer writes the machine PATH instead of
            # yours (seen on a CI runner), so warn before anything is installed.
            Say ''
            Say 'WARNING: this window runs as administrator. This script sets things up for your own user and' 'warn'
            Say '  does not need it; as administrator, the Git installer changes the PATH for every user of this' 'warn'
            Say '  computer. Best: close this window, open PowerShell normally (not "Run as administrator") and' 'warn'
            Say '  run the script again. To go on anyway, wait: it starts in 10 seconds (Ctrl+C stops it).' 'warn'
            Write-Log 'running elevated: warned the user'
            if (-not $DryRun -and -not [Console]::IsInputRedirected) { Start-Sleep -Seconds 10 }
        }

        # Step 1: detect.
        Say "platform: $($platform.Pair)"
        Sync-SessionPath
        Find-AgentTools
        foreach ($k in $agents.Keys) { Say ('  {0,-19} {1}' -f $k, $(if ($agents[$k]) { $agents[$k] } else { 'not found' })) }

        # Step 2: versions file.
        try {
            $versions = Get-ToolVersions
        } catch {
            Say "Stopped: $($_.Exception.Message)" 'error'
            return 1
        }
        $pairs = @{}
        foreach ($tp in $versions.tools.PSObject.Properties) {
            foreach ($ap in $tp.Value.assets.PSObject.Properties) { $pairs[$ap.Name] = $true }
        }
        if (-not $pairs.ContainsKey($platform.Pair)) {
            $supported = ($pairs.Keys | Where-Object { $_ -like 'windows-*' } | Sort-Object) -join ', '
            Say "Stopped: $($platform.Pair) is not supported (supported on Windows: $supported)." 'error'
            return 1
        }

        # Step 3: tools, in order. Node first: the guardrail hooks need a JSON parser.
        Remove-StaleToolFolders
        foreach ($tool in @('node', 'git', 'gh', 'b6p', 'b6p-legacy', 'claude')) {
            if ($tool -eq 'gh' -and -not $staff -and -not (Test-Path -LiteralPath (Join-Path $toolsRoot 'gh'))) { continue }
            $spec = $versions.tools.PSObject.Properties[$tool]
            if (-not $spec) { Add-Result $tool 'failed' 'missing from tool-versions.json'; continue }
            if ($tool -eq 'claude') {
                # The CLI is needed only to install plugins for Claude (step 6).
                if ($SkipPlugins) { Add-Result 'claude' 'skipped' '-SkipPlugins'; continue }
                if (-not $agents['Claude Code CLI'] -and -not $agents['Claude desktop app']) {
                    Add-Result 'claude' 'skipped' 'no Claude Code CLI or desktop app found'
                    continue
                }
            }
            try {
                Invoke-ToolStep $tool $spec.Value $platform.Pair
            } catch {
                Add-Result $tool 'failed' $_.Exception.Message
            }
        }

        # Steps 4-6. First count the questions ahead, so each YOUR TURN block says "n of N".
        try { $turnState.Planned = Get-PlannedTurns } catch { Write-Log "could not plan the questions: $($_.Exception.Message)" 'warn' }
        if ($turnState.Planned.Count) { Write-Log ('questions planned: ' + ($turnState.Planned -join ', ')) }
        try { Invoke-GitAuthorStep } catch { Add-Result 'git author' 'failed' $_.Exception.Message }
        Skip-Turn 'git-author'
        if ($SkipToken) {
            Say "[$(if ($staff) { 'github login, ' })platform token] skipped (-SkipToken)" 'step'
            if ($staff) { Add-Result 'github login' 'skipped' '-SkipToken' }
            Add-Result 'platform token' 'skipped' '-SkipToken'
        } else {
            if (-not $staff) {
                Write-Log 'github login: not offered (no -Internal)'
            } elseif ($SkipGitHub) {
                Say '[github login] skipped (-SkipGitHub)' 'step'
                Add-Result 'github login' 'skipped' (Get-GitHubSkipDetail '-SkipGitHub' 'run this script again without -SkipGitHub')
            } else {
                try { Invoke-GitHubLoginStep } catch { Add-Result 'github login' 'failed' $_.Exception.Message }
            }
            Skip-Turn 'github'
            Invoke-TokenStep
            Skip-Turn 'token'
            try { Invoke-CursorTokenStep } catch { Add-Result 'cursor: gateway token' 'failed' $_.Exception.Message }
        }
        if ($SkipPlugins) { Say '[plugins] skipped (-SkipPlugins)' 'step'; Add-Result 'plugins' 'skipped' '-SkipPlugins' } else { Invoke-PluginsStep }
        Skip-Turn 'phi-guard', 'one-tools', 'bluestep-one'

        # Step 7.
        Write-Report
        if (@($results | Where-Object { $_.Status -eq 'failed' }).Count) { return 1 }
        return 0
    } catch {
        Say "Stopped by an unexpected error: $($_.Exception.Message)" 'error'
        Write-Log $_.ScriptStackTrace 'error'
        return 1
    } finally {
        if ($DryRun) { $env:Path = $sessionPathBefore }
    }
}

# Exit with a code only when run as a file (-File, CI). Under iex an exit would close the
# caller's terminal or script, so there the function is just removed again.
$bsFromFile = [bool]${function:Invoke-BlueStepBootstrap}.File
$bsExitCode = Invoke-BlueStepBootstrap @PSBoundParameters | Select-Object -Last 1
if ($bsFromFile) { exit $bsExitCode }
# The launcher (install.ps1) creates this variable before it runs the script, to get the code back.
if (Test-Path -LiteralPath variable:global:BlueStepBootstrapExitCode) { $global:BlueStepBootstrapExitCode = $bsExitCode }
Remove-Item -Path function:Invoke-BlueStepBootstrap -ErrorAction SilentlyContinue
Remove-Variable -Name bsExitCode, bsFromFile -ErrorAction SilentlyContinue
