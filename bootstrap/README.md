# BlueStep machine setup (bootstrap)

One command that gets your computer ready for the BlueStep AI tools. You run it once, in your own
terminal. It installs what is missing, signs you in where needed, and tells you what is left.

It does not need admin rights, and it never asks for an admin password.

## What it does

1. **Looks at your computer:** which AI apps you have (Claude, Cursor, Codex) and which tools are
   already there.
2. **Installs the tools** the BlueStep plugins need, for your user only: Git, Node.js, the `b6p`
   CLI, `b6p-legacy` (b6p 0.8.2, for orgs that do not have the git-only web release yet; removed
   once they all do), and the Claude Code CLI when you use Claude. Each one is a version we
   tested, and the script checks every download against a known fingerprint (SHA-256) before it
   uses it. A tool you already have that works and is new enough is left alone. The copies this
   script installed itself (Node.js and `b6p` in `%LOCALAPPDATA%\BlueStep\tools`) are brought up
   to the tested version when they are older, so running the script again is how you update them.
3. **Asks for your name and work email**, once, if Git does not have them yet. Every change you
   push to a BlueStep script is saved under them, so your team can see who made it. Press Enter on
   an empty line to skip it; `/b6p-push` asks for them later. Nothing is ever guessed.
4. **Asks for no GitHub account.** Everything it installs is public. Only BlueStep staff who need
   `one-tools` (a private repo) sign in to GitHub: they run the same line with `-Internal`.
5. **Signs you in to BlueStep** in your browser, with `b6p auth login`: `b6p` shows a one-time
   code, you allow the sign-in in the browser, and `b6p` keeps a token of its own. There is no
   token to create or paste. When `b6p` asks whether to set git up, say yes. The script then
   checks that BlueStep accepts the sign-in. **No browser on this computer?** Type `T` at that
   question and paste a platform token you created instead; it is checked with BlueStep first,
   and it never shows on screen or in any log. Either way the plugins' gateway gets the token
   from `b6p`, so it is not saved anywhere else. If an earlier run saved it as the `B6PT_TOKEN`
   environment variable, that copy is moved into `b6p` when `b6p` has none, and the variable is
   left where it is (Cursor still reads it); the summary says how to remove it. **On a machine
   with Cursor**, the summary has a `cursor: gateway token` line: Cursor cannot get the token
   from `b6p` and still reads the `B6PT_TOKEN` variable, which the script does not write, so
   unless the variable already holds a token BlueStep accepts, that line says "needs you" and
   points to [Cursor](#cursor) below.
6. **Installs the plugins** for each AI app it found: `bluestep-tools` and `core-tools`, and, if you
   say yes, `phi-guard` and `bluestep-one` (for building BlueStep One components, Claude only). With
   `-Internal` it also asks about `one-tools`, which brings `bluestep-one` with it.
7. **Brings the Claude plugins up to date:** a plugin you already have that is older than the
   version BlueStep needs now is updated, along with anything the new version needs. A plugin you
   turned off stays off. A plugin that needs another one (`bluestep-one` needs `bluestep-tools`)
   is installed only once that one is new enough.
8. **Turns on auto-update** for the BlueStep plugin marketplaces in Claude, so your plugins keep up
   after this run. If you turned auto-update off yourself, it stays off; the summary says where to
   turn it on.
9. **Shows a summary:** one line per item, and what to do next.

On a test computer the first run took under ten minutes. Most of the waiting is downloads.
Anything slow prints what it is doing and a "still working" line every 10 seconds.

## Cursor

Cursor's BlueStep gateway reads the platform token from the `B6PT_TOKEN` user environment
variable (Cursor has no way to ask `b6p` for it), and the script does not write that variable. Set
it yourself, once, in Windows PowerShell (not as administrator). These lines ask for the token
with hidden input and save it for your user, so it never appears on a command line or in the
history:

```powershell
$s = Read-Host -AsSecureString 'Paste your platform token'
$b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
try { [Environment]::SetEnvironmentVariable('B6PT_TOKEN', [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b), 'User') } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
```

Then quit Cursor fully and reopen it. The browser sign-in's token stays inside `b6p`, so Cursor
needs a token you create yourself:
[Create a platform token](https://gateway.bluestep.net/support/docs/Building/Authentication-and-tokens/Create-a-platform-token).
If you pasted a token into the script, use that same one. When you replace the token later, set
this variable again too.

## Before you start

- **Install your AI app first** (Claude, Cursor or Codex). The script sets up plugins only for the
  apps it finds.
- **Be able to sign in to BlueStep in a browser.** The script signs `b6p` in there, so you do not
  need a token. Only on a computer with no browser: create a platform token first (it starts with
  `b6p_g_` or `b6p_t_`, or the older `b6pt_`) and have it ready to paste. The BlueStep Docs say
  how:
  [Create a platform token](https://gateway.bluestep.net/support/docs/Building/Authentication-and-tokens/Create-a-platform-token).
  You can also skip the sign-in and run the script again later.
- **No GitHub account needed.** Only BlueStep staff who use `-Internal` need one, with access to
  the private `one-tools` repo.

## Run it

Supported now: **Windows (64-bit Intel or AMD).** macOS and Linux are coming.

1. Open the Start menu, type **PowerShell**, and open **Windows PowerShell**. Open it normally, not
   with "Run as administrator".
2. Copy this line, paste it into the window (right-click pastes), and press Enter:

   ```powershell
   irm https://raw.githubusercontent.com/Bluestep-Systems/bluestep-ai/main/bootstrap/install.ps1 | iex
   ```

   The line has no version in it. It runs a small launcher that finds the newest published
   setup script, downloads that one and runs it, so this line never goes out of date. If GitHub
   cannot be reached it stops and changes nothing; try again in a few minutes.

3. When it is your turn, the window beeps and shows a **YOUR TURN** block that says what to do.
   They are numbered ("1 of 4", "2 of 4", ...): the BlueStep sign-in, a yes/no for each
   optional plugin, and a last one that says how to finish. A run on a computer that is already
   set up asks fewer, or none.
4. At the end, do what the last block says: **quit the app fully** (from the tray icon next to the
   clock → Quit; closing the window is not enough), open it again, open your project folder, and
   type `/b6p-setup`.

### Download, check, read, then run

If you would rather see the script before it runs, use one fixed version (a hash only means
something for one exact file, so this form names its version):

1. Open the release page,
   [`bootstrap-v1.7.0`](https://github.com/Bluestep-Systems/bluestep-ai/releases/tag/bootstrap-v1.7.0).
   Its notes list the script's SHA-256.
2. In PowerShell, download it and compare the hash (put the hash from the release notes where it
   says `<hash>`):

   ```powershell
   irm https://raw.githubusercontent.com/Bluestep-Systems/bluestep-ai/bootstrap-v1.7.0/bootstrap/bootstrap.ps1 -OutFile bootstrap.ps1
   if ((Get-FileHash .\bootstrap.ps1 -Algorithm SHA256).Hash -eq '<hash>') { 'hash ok' } else { 'HASH MISMATCH - do not run it' }
   ```

3. Read it: `notepad .\bootstrap.ps1`.
4. Run it:

   ```powershell
   powershell -NoProfile -ExecutionPolicy Bypass -File .\bootstrap.ps1
   ```

The release notes have the same commands with the hash already filled in.

## Options

Add an option after the file name when you run the downloaded file, for example
`powershell -NoProfile -ExecutionPolicy Bypass -File .\bootstrap.ps1 -DryRun`. With the one-line
form, use this shape instead (a plain `| iex` cannot take options):

```powershell
& ([scriptblock]::Create((irm https://raw.githubusercontent.com/Bluestep-Systems/bluestep-ai/main/bootstrap/install.ps1))) -DryRun
```

| Option | What it does |
| --- | --- |
| `-DryRun` | Only looks and tells you what it would do. Downloads nothing, asks nothing, changes nothing (it writes only its log file). |
| `-Internal` | For BlueStep staff: also installs the GitHub CLI (`gh`), signs you in to GitHub in your browser, and asks about `one-tools`. Without it the script never mentions GitHub. |
| `-SkipToken` | Skips the BlueStep sign-in (the platform token), and with `-Internal` the GitHub one too. |
| `-SkipGitHub` | With `-Internal`: skips only the GitHub sign-in; `one-tools` is then not offered. Without `-Internal` there is nothing to skip. |
| `-SkipGitAuthor` | Does not ask for your name and work email. The script also skips that question by itself when no one can answer it (for example in an automated run). |
| `-SkipPlugins` | Skips the plugins (and the Claude Code CLI, which only that step needs). |
| `-PhiGuard` | Installs `phi-guard` without asking. It stops the AI agent when it is about to write what looks like real client data into a BlueStep project. |
| `-OneTools` | Like `-Internal`, and installs `one-tools` without asking, and `bluestep-one` with it (Claude only; your GitHub account needs access to its private repo). |
| `-BluestepOne` | Installs `bluestep-one` without asking (Claude only), for building BlueStep One components without `one-tools`. |
| `-NoOptIns` | Does not ask about `phi-guard`, `one-tools` or `bluestep-one` and does not install them. `-PhiGuard`, `-OneTools` and `-BluestepOne` still win. Plugins you already have are kept, and still updated when they are too old. |

## Reading the summary

Each item gets one status:

- **ok** — it was already fine. Nothing changed.
- **installed** — this run set it up.
- **updated** — a plugin you had was older than the version BlueStep needs now, or a tool this
  script installed was older than the tested version; this run updated it. The line shows the
  old and the new version, for example `0.45.0 -> 0.46.0`.
- **needs you** — a step only you can do. The line says what, for example: another copy of a tool
  on your computer is found first (the line gives the command that removes it, or says to update
  it; the script never changes a copy it did not install), the token was refused, or the clicks
  Cursor needs.
- **needs IT** — the tool was installed in your user folder, but Windows would not run it from
  there. This is usually a company policy. Show IT the path in the line.
- **failed** — something went wrong. The line says what. Fix it and run the script again.
- **skipped** — you chose to skip it, or it does not apply to your computer. A skipped GitHub
  sign-in says how to come back to it: run the script again.
- **would install**, **would update** — only in a dry run: what a real run would do.

The `auto-update` lines say whether Claude keeps that marketplace's plugins up to date by itself.
When this run turned it on, the line says so and names a backup of your
`%USERPROFILE%\.claude\settings.json` as it was before the run: the script adds
`"autoUpdate": true` to that marketplace's entry there. It writes the file back with two-space
indents and keeps every other setting; only a number written in an unusual form changes how it
looks (`1e3` comes back as `1000`). Putting the backup back undoes what the run changed in that
file. If auto-update is off because you turned it off, the line gives the clicks to turn it on: in
Claude Code, `/plugin` → Marketplaces → the marketplace → Enable auto-update.

Claude Code runs these updates in the background, a few minutes into a session, and loads them
the next time you start it (or run `/reload-plugins`). The Claude desktop app starts its Code
sessions with Claude Code's auto-updater turned off, and that also stops these plugin updates; run
this script again from time to time, or update from `/plugin`.

The summary also shows the path of the log file. The log is in
`%USERPROFILE%\.bluestep\bootstrap\`, one file per run, and it never holds your token.

## Run it again any time

It keeps what works. A second run on a ready computer takes a few seconds, asks nothing, and
changes nothing. If a run stopped halfway, or something broke later, or there is a new version of
the script, just run it again: it repairs what is missing, updates plugins that are too old, and
brings the tools it installed (Node.js, `gh`, `b6p`) up to the tested versions. That is also how
you update `b6p` on a computer this script set up. If the line for a tool says it could not be
replaced, the copy you had is still there and works: quit Claude, Cursor and Codex fully and run
it again.

## Undo

There is no automatic undo. To remove what the script added:

1. **Plugins** (Claude):
   `claude plugin uninstall bluestep-tools@bluestep`, then the same for `core-tools@bluestep`,
   `phi-guard@bluestep`, `one-tools@bluestep-internal` and `bluestep-one@bluestep` if you have
   them. Codex: `codex plugin remove` for each one. Cursor: remove them from its plugins screen.
   To turn auto-update off again: `/plugin` → Marketplaces → the marketplace → Disable
   auto-update, or put back the `settings.json` backup the summary named.
2. **The `b6p` login:** `b6p auth logout`. It revokes the token the browser sign-in made and
   forgets it; a token you pasted is only forgotten.
3. **The GitHub sign-in** (only if you used `-Internal`): `gh auth logout`. Your name and email in Git stay; to
   remove them: `git config --global --unset user.name` and `git config --global --unset user.email`.
4. **The platform token** in your user environment, if a version before 1.4.0 saved it there (or
   you set it for Cursor):

   ```powershell
   [Environment]::SetEnvironmentVariable('B6PT_TOKEN', $null, 'User')
   ```

   If you will not use a token you created again, also revoke it in BlueStep, on the page you
   created it on.
5. **The tools:** delete the folder `%LOCALAPPDATA%\BlueStep\tools` (Node.js, `b6p`, `b6p-legacy`, and `gh` if you used `-Internal`). Do
   this after steps 2 and 3, which need `b6p` and `gh`.
6. **Git:** Settings → Apps → Installed apps → Git → Uninstall. This is the copy in
   `%LOCALAPPDATA%\Programs\Git`, installed for your user only.
7. **The PATH entries:** open the Start menu, type **environment variables**, open **Edit
   environment variables for your account**, select **Path** → **Edit**, and remove the lines that
   point into `%LOCALAPPDATA%\BlueStep\tools`. Remove `%USERPROFILE%\.local\bin` too, unless you use
   the Claude Code CLI.

Then quit and reopen your AI app.

## For maintainers

`bootstrap.ps1` is pure ASCII and runs on Windows PowerShell 5.1 and PowerShell 7. `bootstrap.sh` is
the same setup for a Mac, in the bash 3.2 every Mac has; it downloads `claude-plugins.mjs` from its
own tag for the plugin step and checks its SHA-256 first. The tool versions,
download URLs and hashes it uses are in
[`tool-versions.json`](../plugins/bluestep-tools/skills/b6p-setup/assets/tool-versions.json),
fetched at the script's own tag. Its `plugins` part says which plugin needs which (`requires`) and
the lowest version each must be at (`min`). For the plugins the script handles (`bluestep-tools`,
`core-tools`, `one-tools`, `bluestep-one`), raising a minimum or adding a need between them is a
change to that file, not to the script; a new plugin also needs a change to the script. A change under `bootstrap/` or to that file needs a bump of
`bootstrap/version.json` (and the matching `$ScriptVersion` in `bootstrap.ps1` and `SCRIPT_VERSION` in `bootstrap.sh`), and a
change to `claude-plugins.mjs` needs its new hash in `HELPER_SHA256` in `bootstrap.sh`; CI checks
all of it. The merge to `main`
then tags `bootstrap-v<version>` and cuts its Release with the hashes.

**The Mac tests.** `bash tools/bootstrap-test/mac/run-local.sh` runs them in Docker, on any computer.
CI also runs `tools/bootstrap-test/macos-smoke.sh` on two real Macs (Apple silicon and Intel).

**The launcher.** [`install.ps1`](install.ps1) (Windows) and [`install.sh`](install.sh) (Mac) are what the one-line command runs, from `main`. Each
lists the `bootstrap-v*` tags, takes the newest one whose Release is published and not marked
pre-release and whose commit is on `main` (so a tag someone pushed by hand from another branch is
never run), and runs that tag's script. So a new release reaches every new user as soon
as its Release exists, with no page to edit. **To pull a bad release back:** open its Release on
GitHub, tick "Set as a pre-release" and save; the launcher then runs the one before it. Untick it
to put it back. If the newest published version does not have an option the user passed, the
launcher stops and says so. A change to the launcher is live for everyone when it merges and needs
no `version.json` bump, so keep it small;
`tools/bootstrap-test/launcher-test.ps1` and `launcher-test.sh` test them against a local stand-in
for GitHub, in CI too. Why it works this way:
[`docs/decisions/machine-bootstrap.md`](../docs/decisions/machine-bootstrap.md).

**After each bootstrap tag: add its note to the AI Dev Kit release notes.** The Support page
"BlueStep machine setup" takes the version it shows from the newest bootstrap note there (it falls
back to 1.3.0), so a tag without its note leaves that page on the older version. Reported by the
BlueStep Docs owner on 2026-12-08; we have not checked the page or the notes ourselves.
