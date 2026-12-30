# ADR: A machine bootstrap script the user runs, with pinned and hashed tools

**Status:** Accepted (2026-11-05). The Windows script (`bootstrap/bootstrap.ps1`) is bootstrap
1.6.0 (1.1.0, 2026-11-09: decisions 10 and 11 and the `requires` / `min` part of 3; 1.2.0,
2026-11-17: b6p 1.0 and `b6p-legacy`; 1.3.0: decision 12; 1.4.0, 2026-12-05: decision 4 amended, the
token is stored in `b6p` only and the `B6PT_TOKEN` variable is no longer written; 1.5.0,
2026-12-08: decision 13, the browser sign-in comes first and the pasted token second; 1.6.0,
2026-12-17: decisions 14 to 16, a GitHub sign-in the user can skip, the script's own tools
follow the pin, and a launcher so the one-liner carries no version; 1.7.0, 2026-12-30: decisions 17
to 20, the Mac script and GitHub for staff only). There is no Linux script. Where the macOS plan in
decisions 1 to 9 differs from decisions 18 to 20, those win.

**Date:** 2026-11-05

**Supersedes in part:** [`b6p-cli-distribution.md`](b6p-cli-distribution.md) (Option C's "print
the commands, no half-failed automatic setup") and [`setup-consolidation.md`](setup-consolidation.md)
(decision 6, README prompt 1, where the agent runs the npm install of `b6p`).

**Relates to:** [`platform-mcp-integration.md`](platform-mcp-integration.md) (the token is never
passed as a command literal), [`tooling-repo-consolidation.md`](tooling-repo-consolidation.md)
(the marketplace layout, the old repo name, and phase 3's internal marketplace for one-tools),
[`content-sanitization-for-public-tooling.md`](content-sanitization-for-public-tooling.md) (the
script is public).

## Context

A new helper's setup on Windows (2026-11-03) took about an hour. Most of it went to things no
skill can do from inside a session:

- Node's only winget installer is a machine-wide MSI that asks for an admin password. The GitHub
  CLI's MSI does too. The helper had no admin rights.
- Without Node (or another JSON parser), the guardrail hooks fail closed and block every
  browser-pane call, so the setup's own checks could not run until Node was there.
- one-tools comes from a private repo. The desktop app said only "Plugin couldn't be installed"
  until git had a GitHub login.
- `b6p` was 0.4.0 and was still reported ok; `/b6p-push` stops below 0.8.1.

`/b6p-setup` step 1 only checks the machine and hands over commands. That is right for an agent:
it must never ask for a credential in chat or download a binary. But it makes every missing piece a
round trip through the user.

What only a person can do: sign in to GitHub in a browser, paste the platform token (since
bootstrap 1.5.0, sign in to BlueStep in a browser; decision 13), click in a GUI that has no
command (Cursor), and quit and reopen the app.

## Decision

1. **A script the user runs in their own terminal, never the agent.** `bootstrap/bootstrap.ps1`
   (Windows) and, planned, `bootstrap/bootstrap.sh` (macOS, Linux). The run needs a browser
   sign-in and a secret, and the skills' rules keep both away from the agent. The agent's part is
   to hand over the one-liner (`/b6p-setup` step 1, when a machine item is missing or below its
   minimum) and to check the machine afterwards. "Never download a binary yourself" still binds the
   agent; a person who can read the script first is the line.
2. **Per user, no admin.** Node, gh and `b6p` go under `%LOCALAPPDATA%\BlueStep\tools\`. Git uses
   its own installer per user. The Claude Code CLI is set up with `claude install <pinned
   version>` when a Claude tool is on the machine. The script adds to the user `PATH` and the
   session's `PATH`, and never edits the machine `PATH` itself (see 7 for the Git installer). A tool that works and is at or above its
   minimum is left alone, never downgraded. After an install the tool is resolved the way a new
   shell would; if another copy still wins, the item says "needs you" with that copy's path. A tool
   that installs but does not run from the user folder (AppLocker, WDAC, antivirus) says "needs
   IT". (Since 1.6.0 the script's own copies of Node, gh and `b6p` are the exception to "left
   alone": decision 15.) The body is one function called on the last line, so a download cut off halfway runs
   nothing. Each step checks state before it acts, so a second run changes nothing that works and
   a stopped run continues.
3. **Pinned versions and SHA-256 in one versions file.**
   `plugins/bluestep-tools/skills/b6p-setup/assets/tool-versions.json` holds, per tool and per OS /
   architecture pair, the pinned version, the official download URL and its SHA-256 (for `b6p` from
   npm, the `integrity`), plus each tool's minimum. The script fetches it at its own tag and checks
   each download's hash against it before anything is unpacked or run; a wrong hash stops that item
   and installs nothing. The skills read the minimum `b6p` from the same file, so there is one
   number. CI checks the file (every `min` ≤ its `pinned`, the `b6p-push` frontmatter number equals
   the `b6p` minimum). A weekly workflow compares each pin with the latest release and opens or
   updates one issue; a Node security release is listed first. It never opens the bump PR. The file
   also holds where one-tools comes from (`plugins.one-tools`: plugin id, marketplace name and
   source, the repo to check access on), so the scripts name none of it. Since 1.1.0 each
   `plugins.<name>` entry can carry `min` (the lowest version the plugin must be at) and `requires`
   (other entries it needs, installed before it); CI checks that every id is `<name>@<marketplace>`,
   that `requires` names other entries, and that a `min` for a plugin this repo serves is not above
   its released version.
4. **The token never touches a command line.** (Since bootstrap 1.5.0 this is the second choice,
   for a machine with no browser; the browser sign-in of decision 13 comes first.) It is read once with hidden input from the
   terminal, checked against the gateway with a header built in the process, and only then stored.
   A refused token is never saved; when the gateway cannot be reached, the token is kept, unchecked,
   and the item says so. No `setx`, no `Start-Transcript`, and the log never holds it. Where it is
   stored, per OS:
   - **Amended 2026-12-05 (bootstrap 1.4.0):** on every OS the token is stored **only in `b6p`**
     (`b6p auth set`, the token on its stdin). The plugin's gateway MCP gets it from `b6p` through a
     header helper (bluestep-tools 0.52.0, b6p 1.8.0; see `platform-mcp-integration.md`, 2026-12-05
     addendum), so the environment variable below is no longer written, and the per-OS variable
     plans below are dropped. An existing `B6PT_TOKEN` User variable is left alone (Cursor still reads
     it); the run says once that it can be removed. The text below is the 1.0–1.3 design, kept as
     written.
   - **Windows:** the user environment variable `B6PT_TOKEN`, set in-process with
     `[Environment]::SetEnvironmentVariable('B6PT_TOKEN', <value>, 'User')`. It is plaintext in the
     user's registry, not a file. A program started afterwards sees it without a sign-out (measured).
     `b6p` gets its own copy through `b6p auth set`, with the token on its stdin.
   - **macOS (planned):** the login Keychain (`security add-generic-password … -w` with no value,
     so `security` prompts on the terminal itself), plus a LaunchAgent that at login reads the
     Keychain and calls `launchctl setenv`, because GUI apps read no shell profile and a plain
     `launchctl setenv` is lost at logout. No file holds the token. The cost: at login,
     `launchctl setenv` has the token in its arguments, so another local process could see it for a
     moment. That is less exposure than a file, and it is still exposure. Not proven yet.
   - **Linux (planned):** `~/.config/bluestep/b6pt.env`, mode 600, sourced from `~/.profile`.
   - Later, for Claude Code on every OS: plugin `userConfig` with `sensitive: true` (the OS secure
     store). A follow-up, not part of this.
5. **The scripts are their own release stream.** `bootstrap/version.json` holds the version;
   `release-tag.yml` tags `bootstrap-v<version>` on merge to `main` (tag-exists skip, no
   `--force`), and the Release notes carry the SHA-256 of each script and the one-liners pinned to
   that tag. The documented one-liner names the tag, and the "download, check the hash, read, run"
   form sits next to it. CI fails a change under `bootstrap/**` or to `tool-versions.json` without a
   `bootstrap/version.json` bump that is not tagged yet (**amended in 1.6.0:** the documented
   one-liner no longer names a tag, it runs the launcher of decision 16; only the "download,
   check the hash, read, run" form still names one), and fails when the script's own
   `$ScriptVersion` differs from `version.json` (the script cannot read that file when it runs
   through `iex`). One step is by hand: after each bootstrap tag, its note goes into the AI Dev
   Kit release notes, because the Support page "BlueStep machine setup" takes the version it
   shows from the newest bootstrap note there (reported by the BlueStep Docs owner on 2026-12-08;
   not checked by us).
6. **Git on Windows: the per-user installer, with two fixed options.** `Git-<v>-64-bit.exe` from
   the Git for Windows release, run with `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /CURRENTUSER
   /ALLOWDOWNGRADE=1 /o:PathOption=Cmd`, and the script adds `/DIR=%LOCALAPPDATA%\Programs\Git`.
   `/ALLOWDOWNGRADE=1` and `/SUPPRESSMSGBOXES` were added in bootstrap 1.4.0: when the registry
   holds a newer Git than the pinned one (a machine-wide Git that is not on the `PATH`; the CI
   runner image from 2026-11-23 on), the installer asks "Do you really want to downgrade?" in a
   window nobody can see, and the step waited out its 1200 s limit. It brings Git Credential Manager, which
   PortableGit and MinGit do not wire up. The first CI runs showed why both options are needed: the
   installer reuses the folder of an earlier Git install it finds in the registry, so `/DIR` is
   always passed (and the report says where Git went if it still lands elsewhere); and, run
   elevated, it reused that install's "Unix tools on PATH" choice, so `/o:PathOption=Cmd` keeps
   only Git's `cmd` folder on the `PATH`.
7. **Warn when elevated.** Run as administrator, the Git installer writes the machine `PATH` for
   every user instead of the user's own. The script does not need admin, so it says so, asks the
   user to reopen PowerShell normally, and waits 10 seconds before it goes on (Ctrl+C stops it).
8. **A special case for `b6p` 0.8.2's `auth set`.** On 0.8.2, `auth set` asks twice on a fresh
   store, and with the token on stdin the second question hits end of input and exits 1, after
   the token was stored correctly (measured). On a store that already holds a token, a piped token
   is ignored. So the script runs `b6p auth clear`, then pipes the token, and treats exit 1 as
   success only when the output names that second question and `~\.b6p\secrets.enc` was rewritten.
   When a `b6p` release ships the single-prompt `auth set` and `auth status`, the pin moves to it
   and this case goes.
9. **Plugins: read first, never remove.** On Claude Code the script reads the marketplace
   registration first. Absent → it adds it at user scope. Registered under the repo's old name,
   from managed settings, or from another source → it leaves it as it is and installs against it.
   It never runs `marketplace remove`, which uninstalls the plugins and deletes their saved data.
   one-tools installs only after `gh api` shows the GitHub login can read its repo; otherwise the
   item says to ask for access and the rest goes on. Codex: the same read-first add, then
   `codex plugin add`. Cursor has no command for this, so the report lists the clicks.
10. **Keep the Claude Code plugins current, not just installed (1.1.0).** A plugin installed at
    user scope below its `min` is updated with `claude plugin update <id> --scope user`, then
    installed again with `claude plugin install <id> --scope user`, and its version is read back:
    `updated` (old → new) when it reached the minimum, `failed` when it did not. The second install
    is there because an update does not install a dependency the new version declares, and an
    install of a plugin that is already installed does (the Claude Code docs list the operations
    that install a missing dependency; `update` is not one of them). That install also turns a
    disabled plugin back on (measured), so a plugin the user had disabled is disabled again with
    `claude plugin disable` and reported "kept disabled". A plugin below its minimum at managed
    scope is left to IT (`needs IT`). `requires` orders and gates: what an entry requires is handled
    first, and the entry is installed only when each of those is at its minimum. Installing
    bluestep-one over bluestep-tools 0.45.0 fails on its `>=0.46.0` constraint and still leaves
    bluestep-one listed as installed (measured), so `plugins.bluestep-one.requires` names
    bluestep-tools and a failed or IT-blocked bluestep-tools update skips bluestep-one (an
    installed one is reported `needs you`). bluestep-one is installed with one-tools
    (`plugins.one-tools.requires`; one-tools declares no dependency of its own), also while the
    user still waits for access to one-tools, and is otherwise an opt-in of its own, for building
    components without one-tools. Both are Claude Code only. `requires` and `min` are read for the
    plugins the script handles by name; a new plugin needs a script change too.
11. **Turn on marketplace auto-update in the user settings (1.1.0).** For the `bluestep`
    marketplace, and for `bluestep-internal` when one-tools is installed or chosen, the script sets
    `"autoUpdate": true` on the marketplace's `extraKnownMarketplaces` entry in the user
    `settings.json` (adding the entry with the registered source if it is missing), the only key it
    writes in that file. Claude Code reads auto-update first from that entry in a settings file,
    then from `known_marketplaces.json` (where the `/plugin` toggle writes, and in the settings
    entry too when there is one, so the toggle still works afterwards), then from a default
    that is off for every marketplace that is not an official one (docs: plugins/loading, "Which
    marketplaces and plugins auto-update"). `known_marketplaces.json` is Claude Code's own state
    file, so the script does not write it. A value already set (managed settings, user settings, or
    the toggle) is left as it is and reported, with the clicks to turn it on; a value that is not
    `true` or `false` is reported `needs you`. The file is read when the Claude Code step begins,
    before any `claude plugin` command of the run changes it, and that copy becomes
    `settings.json.bootstrap-<time>.bak` at the first write, so the backup undoes the whole run in
    that file. The file is written by the script's own serializer (two-space indents; strings keep
    their characters, where Windows PowerShell 5.1's `ConvertTo-Json` would turn `&&` into
    `&&`; numbers in their plain form, so `1e3` comes back as `1000`), read back, and put
    back as it was if the value does not read back. A read-only file is left alone (`needs you`).
    Measured in a scratch profile: Claude Code copies the settings value into
    `known_marketplaces.json` at startup. The pass itself runs only in an interactive session, a
    few minutes after the first message, and `DISABLE_AUTOUPDATER`, `DISABLE_UPDATES` or
    `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC` turn it off unless `FORCE_AUTOUPDATE_PLUGINS` is set.
    The Claude desktop app sets `DISABLE_AUTOUPDATER=1` for its Code sessions (seen in a session's
    environment), so there the setting does not update anything; the report says so when the
    desktop app is on the machine, notes when a user-level value turns the pass off, and the README
    says to run the script again from time to time.

Exit code (when run as a file): 0 when no item failed, also when some say "needs you" or "needs
IT"; 1 when an item failed or the run stopped early.
12. **Set the git commit author when it is missing (1.3.0).** b6p 1.0 saves every push as a git
    commit and stops with "No commit author found" when it has none; after `--author` and
    `b6p config set author` it reads `git config user.name` / `user.email` by running git
    (b6p-core `GitIdentity`). The script installs Git but set no identity, so a new user failed
    their first push. After the tools, when `git config --global` lacks either value and a person
    can answer (input not redirected, no `-SkipGitAuthor`, not a dry run), the script asks once
    for the name and work email with the usual YOUR TURN block and sets them with
    `git config --global`, then reads them back. An empty answer skips it (`/b6p-push` asks
    later); nothing is ever guessed. Git config rather than `b6p config set author`, because
    b6p 1.0 has no command that reads its own value back, so no check could confirm it. A run
    with redirected input (CI) reports the step as skipped and never waits.
13. **The browser sign-in first, the pasted token second (1.5.0).** The BlueStep Docs lead with
    `b6p auth login` (b6p 1.8.0, the pinned minimum), and until 1.5.0 they told Windows users to
    skip the script's token question and run it afterwards. When `b6p` has no token the gateway
    accepts and there is no older `B6PT_TOKEN` to move, the script asks one question: Enter for
    the browser sign-in, `T` to paste a token (a machine with no browser), `S` to skip. The
    sign-in is `b6p auth login` run on the user's console, the way step 4 runs `gh auth login`:
    `b6p` shows a one-time code, waits for Enter, opens the gateway's sign-in page and stores a
    token of its own (90 days, renewed while `b6p` is used), so no token passes through the
    script. `b6p`'s own questions stay the user's: whether to replace a token it already holds,
    and whether to set git up (`b6p auth setup-git`; the block says to choose Yes, as the Docs
    do). The global `--yes` is not passed: it would answer both, and it replaces a sign-in
    without asking. Afterwards `b6p --json auth status --check`, which prints no token, says
    whether the gateway takes it: yes → `installed`; `b6p` holds a token that could not be
    checked → `needs you`; anything else → the script says so and goes on to the pasted token of
    decision 4, where Enter skips. The offer is made only when a person can answer (input not
    redirected) and this `b6p` has the command (`b6p auth login --help`, read-only); otherwise
    the pasted token is asked for as before. The paste block points at the Docs page on creating
    a token instead of naming menu paths. What `b6p` asks was read from `b6p` 1.8.0's source
    (`src/loginRun.ts`). The script waits for `b6p` alone (`WaitForExit`), not with
    `Start-Process -Wait`, which also waits for every process `b6p` started: on the first VM run
    (2026-12-08) the sign-in finished, `b6p` exited, and the script waited on the background
    processes of the browser `b6p` had opened until they were stopped by hand. That run then
    reported `installed`, with a token carrying `mcp`, `kb:read`, `kb:push`, `registry:read` and
    `tokens:self`. `b6p auth clear` leaves the login file in place with no token in it, and the
    check then answers `token-missing`: the script treats that as "no token", not as a refused
    one. Measured the same day in the test VM (clean checkpoint, standard user, Windows
    PowerShell 5.1) with the fixed script: a new machine with a browser (the sign-in took about
    a minute and the script went on by itself), a second run (`ok`, 10 s, no question),
    `-SkipToken`, `-DryRun`, `T` with a pasted token, `S`, an answer that is none of the three
    (asked again), and an old `B6PT_TOKEN` moved into `b6p`. Not run: a sign-in that does not
    finish, a refused token in `b6p`, and the Cursor and Codex lines with the final script.

14. **The GitHub sign-in can be skipped from inside the run (1.6.0).** On 2026-12-17 three
    outside adopters ran the script on a call: two had no GitHub account and one could not sign
    in. `gh auth login` gave no way out, and the only escape, `-SkipToken`, also dropped the
    BlueStep sign-in, which they then did by hand. The public plugins installed without GitHub.
    So the step now asks first, the way decision 13 asks: Enter signs in, `S` skips. For the
    sign-in, `gh auth login --web` runs with its keyboard closed. Measured with gh 2.101.0 in a
    scratch `GH_CONFIG_DIR`: it then prints the one-time code and the address, asks nothing
    (neither "Press Enter" nor "Authenticate Git with your GitHub credentials?") and waits for
    the approval. The script opens the browser itself and keeps the keyboard, so `Esc` during
    the wait stops the `gh` it started (and anything that `gh` started, for a `gh` behind a
    shim) and the run goes on. `Esc` and not a letter: a one-time code typed or pasted into the
    window by mistake can hold any letter. It waits for `gh` alone, never with
    `Start-Process -Wait` (the hang decision 13 found for `b6p`). The code that set gh as git's
    credential helper before the login is gone: it existed only to keep gh from asking that
    question. A skipped sign-in is reported `skipped`, with "the public plugins install without
    it" and "run this script again" in the line. `-SkipGitHub` skips only this step;
    `-SkipToken` still skips both. The plugin step always runs. Without a GitHub sign-in the
    one-tools question is not asked (its repo is private) and its line says what it needs;
    `-OneTools` still tries and reports the missing access.
15. **The script's own tools follow the pin; Node 24 is the minimum (1.6.0).** Until 1.6.0 a
    tool at or above its minimum was never touched, so a machine set up by an older bootstrap
    stayed on that bootstrap's versions, and "run the bootstrap again" could not update `b6p`.
    Now a copy of Node, gh or `b6p` that the script installed (it resolves under
    `%LOCALAPPDATA%\BlueStep\tools\`) and is below `pinned` is replaced with the pinned version
    and reported `updated`. The replace is a swap: the old folder is set aside, the new one
    moved in, and the old one deleted only then; if the new one cannot be moved in, the old one
    goes back and the line says `needs you` (quit the apps, run again). Only a failed swap gets
    that line: a failed download or a SHA-256 that does not match is `failed`, as for a first
    install. Windows lets a folder be renamed while a program in it runs (an adversarial review
    probed it), so a running `node.exe` does not block the update; what is left of the old
    folder is removed by the next run. Anyone else's copy is still left alone.
    The Node minimum goes from 20 to 24, the version `b6p` from npm needs: on the same call a
    user's own Node 22 was kept, an agent handed over `npm i -g @bluestep-systems/b6p-cli@latest`,
    and the `b6p` it installed refused to start. A user's own Node below 24 is not changed: the
    script installs its copy next to it and the line says to update or remove the other one.
    When another `b6p` wins on the `PATH`, the line gives the command (`npm uninstall -g
    @bluestep-systems/b6p-cli` for an npm copy); the script does not reorder the `PATH`. Why
    that machine had `b6p` 1.8.0, below the 1.8.1 minimum: bootstrap 1.5.0 pins 1.8.0, and
    release 1.5.1 moved the pin but not the one-liner in `/b6p-setup` and the root README, so
    the plugin kept handing over 1.5.0. Decision 16 removes the number those pages could forget.
16. **A launcher, so the one-liner carries no version (1.6.0).** `bootstrap/install.ps1`, served
    from `main`, is what the documented line runs. It lists the `bootstrap-v*` tags (GitHub API,
    `git/matching-refs`), takes the newest whose Release is published and not a pre-release
    (`releases/tags/<tag>`) and whose commit is on `main` (`compare/main...<tag>` with
    `ahead_by` 0), downloads that tag's `bootstrap.ps1`, checks that its
    `$ScriptVersion` is the tag's version, and runs it with the options it was given. The script
    still loads `tool-versions.json` from its own tag, so the two never mix, and `bootstrap.ps1`
    from `main` is never run. GitHub's `releases/latest` is no use here: the repo's "Latest" is
    always a bluestep-tools release. When the API cannot be reached (or its limit of 60 calls an
    hour per address is hit) the launcher stops and runs nothing; it never guesses a version.
    It also stops when the picked version has no option the user passed (a new option while an
    older version is the published one), and it hands the script's exit code back when run as a
    file. A change to `install.ps1` alone needs no `version.json` bump: it belongs to no tag.
    **Pulling a release back** is marking its Release as pre-release: no tag moves and no PR.
    Every new user gets a new release at once, so that switch is the control. The launcher
    The `main` check is there because CI tags only what a reviewed merge put on `main`, while a
    tag and a Release can be made by hand by anyone with push rights; without it such a tag
    would reach every new user. It does not replace the tag ruleset below, which also keeps the
    existing tags from being moved. The launcher
    lives on `main` because a merge to `main` already decides what is tagged, so it adds no new
    trust, and a fix to it reaches every page; the cost is that a launcher change is live at
    merge, so it stays small and `tools/bootstrap-test/launcher-test.ps1` runs it in CI against
    a local stand-in for GitHub (tag order, pre-release and no-Release tags skipped, options
    passed through `irm | iex` and the script-block form, GitHub unreachable, a script that
    names another version). **Rejected: a moving `bootstrap-latest` tag.** No API and no
    launcher, but every release would force-move a tag, which decision 5 forbids, anyone who can
    move it changes what everyone runs with no review, and a pull-back is one more forced move.
    The "download, check the hash, read, run" form keeps a pinned tag, because a hash means
    something only for one exact file.
17. **GitHub is for staff only: `-Internal` / `--internal` (1.7.0, amends 14).** Colleagues asked
    why the script wants a GitHub account at all. It does not need one: this repo and the `b6p`
    repos are public, and no public plugin uses `gh`. Only `one-tools` is in a private repo. So the
    normal line installs no `gh`, shows no GitHub sign-in and does not mention `one-tools`; the same
    line with `-Internal` does all three, the way decision 14 describes. `-OneTools` implies it.
    What is already on the machine is still looked after: a `gh` this script installed follows the
    pin, and an installed `one-tools` is still updated. The staff line belongs in the private
    repo's README; here it is only an option. **Rejected: two scripts**, the same thousand lines
    twice.
18. **The Mac script is bash 3.2, and the plugin step is Node (1.7.0).** `bootstrap.sh` runs in the
    `/bin/bash` every Mac has. The plugin rules of decisions 9 to 11 read and write nested JSON,
    which bash cannot do safely, and Node is installed by then: `claude-plugins.mjs` holds them,
    fetched from the script's own tag and checked against a SHA-256 in the script. It reads questions
    from `/dev/tty`, because `curl | bash` uses the normal input for the script itself. Tools go in
    `~/.bluestep/tools`, with links in `~/.bluestep/bin` and one line in the shell profile.
19. **Git on a Mac is a portable copy, never Apple's installer (1.7.0).** A new Mac has only a
    `/usr/bin/git` stub that opens a window for a long download, and that install can ask for an
    admin. When no Git works, the script installs `dugite-native`, the build GitHub Desktop ships,
    pinned and hashed as `git-portable`. It runs through a small wrapper that sets
    `GIT_EXEC_PATH`, `GIT_TEMPLATE_DIR` and `GIT_CONFIG_SYSTEM`, as GitHub Desktop does.
20. **On a Mac the token lives only in `b6p` (1.7.0).** The earlier plan (Keychain plus
    `launchctl setenv`) is dropped: since decision 4 was amended, `b6p` keeps the token and gives it
    to the gateway. An app opened from the Dock does not read the shell profile, so
    `b6p-mcp-headers` also looks in `~/.bluestep/bin`.

## Consequences

**Good.** One command, one answer that is the user's (the BlueStep sign-in, or the token; staff also
sign in to GitHub) plus the opt-in choices, and no admin password. Measured on a clean Windows 11 account without
admin rights (`.claude/specs/machine-bootstrap/tasks.md`, task 7): about seven and a half minutes,
three of them the GitHub sign-in; no UAC prompt; every tool at its pinned version; the token in no
process command line, log or history; after a full app restart, all plugins loaded and `/b6p-setup`
step 1 reported every machine item ok. A second run took 8 seconds and changed nothing. A tool
version is a value in one file, checked by CI and watched weekly.

**Costs and risks.**

- **A runnable artifact outside `plugins/`.** The generator does not see it, and it has no unit
  suite. The `bootstrap-smoke` CI job runs it on `windows-latest`: a dry run under Windows
  PowerShell 5.1 and PowerShell 7, a real run with `-SkipToken -SkipPlugins`, a check that each
  tool resolves at its pinned version, then a second run that must change nothing. GitHub's
  runners have admin, so the no-admin claim is checked only by hand, per release. The Mac script has
  both: tests in Docker with bash 3.2 and made-up tools (`tools/bootstrap-test/mac/run-local.sh`),
  and `macos-smoke.sh` on GitHub's Apple silicon and Intel Macs, as a new user without admin and
  with Apple's developer tools moved aside.
- **Whoever can move a `bootstrap-v*` tag changes what helpers run.** The published hash lets a
  careful user notice; the tag ruleset below is the control.
- **Pins go stale.** The weekly issue is the control; a bump is one change to the versions file
  plus a re-test.
- **The token is plaintext at rest on Windows** (the user registry), as it was with `setx`. What
  changes is that it is never on a command line.
- **The skills still hand over per-item commands** for a machine where the script is not
  available (Linux today) or for a user who prefers them.
- **The script now writes one key of the user's `settings.json`** (decision 11) and rewrites the
  file around it. A file that does not parse as JSON (on 5.1 that includes comments and trailing
  commas) is left alone and reported (`needs you`); the pre-run backup and the read-back cover a
  bad write. On PowerShell 7 before 7.5, a string that looks like a date is written back in .NET's
  round-trip form.

**Measured for 1.1.0** (scratch Claude Code and Codex profiles through `CLAUDE_CONFIG_DIR` and
`CODEX_HOME`, `-SkipToken -NoOptIns`): bluestep-tools 0.45.0 → `updated 0.45.0 -> 0.46.0` and
auto-update turned on; a second run changed nothing; one-tools without bluestep-one → bluestep-one
installed, auto-update on for both marketplaces, one backup holding the file as it was before the
run; one-tools 0.12.0 → bluestep-one installed first, then `updated 0.12.0 -> 0.13.0`;
`-BluestepOne` alone → installed, Codex skipped. A dry run on a maintainer machine reported the
updates as `would update` and left an `autoUpdate: false` alone. After an adversarial review:
bluestep-tools 0.45.0 disabled → `updated ... (user scope, kept disabled)`, still disabled, and the
backup byte-equal to the file before the run; a bluestep-tools minimum the marketplace cannot meet
→ bluestep-tools `failed` and bluestep-one `skipped`; `extraKnownMarketplaces: null` and a hook
holding `&&`, quotes and a non-ASCII character → entry written, hook text unchanged;
`"autoUpdate": "true"` (a string) → `needs you`; a read-only `settings.json` → `needs you`, no
backup left behind.

**Not observed yet.** The `irm … | iex` one-liner from a published tag; the GitHub, token and
plugin steps under PowerShell 7 (CI runs only the tool steps there); a run stopped halfway and run
again; the Mac script on a person's own Mac, with the browser sign-in; the background auto-update pass actually updating a plugin
after the script turned it on (it needs a signed-in interactive session in the scratch profile).

## Open admin step

After the first merge: a repository ruleset that blocks moving or deleting `bootstrap-v*` tags. Until
it exists, a tag can be moved by anyone with push rights. On 2026-12-17 the repo had only the
`main` branch ruleset; with the launcher of decision 16 a moved or new `bootstrap-v*` tag with a
Release reaches every new user, so this step matters more. Then confirm that the first
`bootstrap-v1.0.0` Release shows the script's SHA-256.

## Testing

Where each kind of test runs (GitHub runners, the Hyper-V VM for Windows without admin, a real Mac
with a standard account, a pilot laptop under device management) is in
[`docs/windows-test-vm.md`](../windows-test-vm.md) → "Where this fits: the test matrix". Each
bootstrap release gets one full run on a clean Windows account without admin, in that VM.

## References

- Spec: `.claude/specs/machine-bootstrap/{requirements,design,tasks}.md` (the design's "Prove-out"
  section and the task notes hold the measured results)
- Scripts: [`bootstrap/`](../../bootstrap/) — `bootstrap.ps1`, `bootstrap.sh`, `claude-plugins.mjs`,
  the launchers, `version.json`,
  [`README.md`](../../bootstrap/README.md) (for users: the one-liner, options, undo)
- Versions file:
  [`tool-versions.json`](../../plugins/bluestep-tools/skills/b6p-setup/assets/tool-versions.json)
- CI / release: `.github/workflows/ci.yml` (versions-file check, bump check, `bootstrap-smoke`),
  `.github/workflows/release-tag.yml`, `.github/workflows/bootstrap-versions-check.yml`
