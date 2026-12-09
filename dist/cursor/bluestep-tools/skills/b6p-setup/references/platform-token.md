# Platform token — kept by `b6p`, used by every tool (read by `/b6p-setup` step 1 when the gateway does not answer)

One platform access token (it starts with `b6p_g_` or `b6p_t_`; an older `b6pt_` token works too) per machine, stored once with `b6p auth login` (or `b6p auth set`). `b6p` uses it for its own
commands, and the plugin's bundled gateway MCP gets it from `b6p` too: there is no environment variable to set
(Cursor is the one exception, below).

The BlueStep platform MCP is reached through a **single bundled gateway** at
`https://gateway.bluestep.net/mcp` that surfaces every org you are allowed to reach. It ships **inside the
`bluestep-tools` plugin** (as the plugin's `bluestep-gateway` MCP server) and **auto-registers** as soon as
the plugin is enabled — there is **no per-org connect flow and no hand-edited MCP config**. When it connects,
the tool asks `b6p` for the `Authorization` header:

- **Claude Code** runs the plugin's header helper (`headersHelper`, the `mcp/b6p-mcp-headers` launcher), which
  finds `b6p` and runs `b6p auth mcp-headers`.
- **Codex** runs the same launcher (`http_headers_helper`) by its absolute path in Codex's plugin cache,
  `~/.codex/plugins/cache/bluestep/bluestep-tools/<version>/mcp/` (a custom `CODEX_HOME` is not supported).
- The launcher takes `b6p` only from absolute, trusted places: never the current folder, never an empty or
  relative `PATH` entry, so a repository cannot ship a `b6p` of its own to read the token.
- **Cursor** has no way to ask a program for a header, so it still reads the `B6PT_TOKEN` environment variable
  ("Cursor" below).

This needs **`b6p` 1.8.0 or newer** (`b6p --version`); `b6p auth mcp-headers` and `b6p auth status --check` arrived
in 1.7.0, and 1.8.0 adds `b6p auth login`.

**First check whether the gateway already answers.** If the `bluestep-gateway` server's
`available_tenants` tool is loaded in this session, call it:

- It lists orgs → the token works; say so and move on.
- It fails → the token is refused; run the check below to see why.

If the tool is not loaded, or it failed, ask `b6p`. It talks to the gateway, never prints the token, and never
prompts:

```
b6p --json auth status --check
```

Read `check.reason` and `check.scopes.mcp` in its JSON (it exits 1 whenever `check.ok` is false, so read the
JSON, not the exit code):

- `check.scopes.mcp` is `true` → `b6p` and the token are fine, and the gateway has not connected since. On
  Claude Code, reconnect `bluestep-gateway` from `/mcp` (or start a new session); on Codex, start a new
  session. Then run `/b6p-setup` again. Still missing → "The gateway does not connect" below.
- `token-missing` → `b6p` has no token: sign in (below).
- `token-malformed` → what is stored is not a whole token (`b6p_g_…`, `b6p_t_…` or `b6pt_…`): run `b6p auth login`, or
  `b6p auth set` again and paste the whole value.
- `token-invalid` → the gateway refused the token: it expired or was revoked. Signed in through the browser →
  the user runs `b6p auth login` again. A pasted token → create a new one and store it (below).
- `scope-missing` with `missingScope` `mcp` → the token was created without the `mcp` scope, which the gateway
  needs. Create a new one with the "b6p CLI" scope preset (below). `missingScope` `kb:read` alone does not
  affect the gateway (it is for `b6p kb`); mention it, nothing more.
- `not-permitted` → the gateway does not let this account use the MCP: see "Access reality" below.
- `unreachable` → the gateway could not be asked (network, proxy, an outage); `check.error` says what
  happened. Try again later; nothing on this machine needs to change.
- The command is unknown, or `b6p --version` is below 1.8.0 → update `b6p` (step 1's first item).

**On Windows, the bootstrap is the first way.** The one-liner in `/b6p-setup` step 1 ("Windows:
the bootstrap first") installs `b6p`, asks for the token with hidden input in the user's own PowerShell window,
checks it against the gateway (a refused token is never saved), and stores it in `b6p` (`b6p auth set`, the token
on its standard input). The token never goes on a command line. The user runs it; you never run it and never see
the token. Then the user fully restarts the app and runs `/b6p-setup` again.

The project files do not depend on the token, so the rest of the setup still runs, but the setup is
**not complete** until `available_tenants` answers.

There are two ways to give `b6p` its token. Both are run by the user, in their own terminal, never in this
session, and `b6p`'s store is the only place the token goes.

**The easy way: `b6p auth login`.** It signs in through the browser and stores a token of its own, with the
scopes BlueStep's tools need, for 90 days. There is no token to create or paste. `b6p` renews it while its
commands are used; someone who only uses the gateway runs `b6p auth refresh` before it expires, or
`b6p auth login` again after. If it says the gateway does not offer sign-in yet, use the second way.

**For CI or a machine with no browser: create a token and paste it into `b6p auth set`.**

> **Where tokens live.** Your own token is created in **My Account**, in its **Access Tokens** section. An
> administrator with the **Super** tab can also create one for someone else (**Tools → Organization Admin →
> Super → Global Users →** the account → **Access Tokens**). If the user sees neither, **request a token / MCP
> enablement from BlueStep** rather than hunting for it. (A later 404 for a specific
> org = that org doesn't expose `/mcp`; see `conventions/mcp-platform-authoring.md`, don't retry.)

1. Create the token (once, in any org — it works globally): BlueStep UI → **My Account →** the
   **Access Tokens** section → create a token. Pick the
   **"b6p CLI"** scope preset (it includes `mcp`, which the gateway needs) and an expiry. Copy the value (it
   starts with `b6p_g_` or `b6p_t_`; older tokens start with `b6pt_`). A token that starts with `b6p_o_` is
   not a platform token and is refused.
2. Run `b6p auth set`, then paste the token when it asks.

Then reconnect the gateway (Claude Code: `/mcp`, or a new session; Codex: a new session) and run `/b6p-setup`
again: it calls `available_tenants` to confirm the gateway answers.

**Never** ask the user to paste the token into the chat, and never write the literal token into a file.

### An old `B6PT_TOKEN` variable

Earlier versions of the plugin read the token from a `B6PT_TOKEN` environment variable. It is no longer needed
(except on Cursor), and the user can remove it once `b6p --json auth status --check` shows `check.scopes.mcp`
true. `available_tenants` answering is not enough: during 0.52.x the gateway may be answering with the
variable's token while `b6p` has none.

- Windows (PowerShell, not as administrator): `[Environment]::SetEnvironmentVariable('B6PT_TOKEN', $null, 'User')`,
  then fully restart the app.
- macOS / Linux: delete the `export B6PT_TOKEN=…` line from the shell profile (`~/.zshrc`, `~/.bashrc`), and
  `launchctl unsetenv B6PT_TOKEN` if it was set that way.
- Claude Code: remove it from the `env` block of `~/.claude/settings.json` or `.claude/settings.local.json` if it is there.

For one release (bluestep-tools 0.52.x), Claude Code still sends the variable's value when `b6p` cannot give
the header (missing, older than 1.8.0, or signed out), so a machine that has the variable keeps working while
`b6p` is updated. A later release drops that fallback, and then only `b6p` counts. Codex stopped reading the
variable in 0.52.0.

### The gateway does not connect

`b6p auth status --check` passes, but the gateway still shows as failed after a reconnect:

- **Claude Code opened from the Dock, Spotlight or the Start menu** does not read the shell profile, so it may
  not see the `PATH` that has `b6p` on it. The plugin's launcher also looks in `~/.local/bin`,
  `~/.npm-global/bin`, `~/.volta/bin`, `~/.bun/bin`, `/opt/homebrew/bin`, `/usr/local/bin`, `/usr/bin`, the
  newest Node version under nvm, and on Windows the bootstrap's install folder and npm's global folder. If `b6p`
  is somewhere else (`command -v b6p` in a terminal says where), hand over a link the user creates in their own
  terminal: `mkdir -p ~/.local/bin && ln -s "$(command -v b6p)" ~/.local/bin/b6p`. Then reconnect.
- **Codex** runs the launcher from `~/.codex/plugins/cache/bluestep/bluestep-tools/<version>/mcp/`. With a
  custom `CODEX_HOME` that path does not exist and the gateway fails: Codex gives the helper no way to find
  its plugin folder.
- **A `b6p` reached only through a relative `PATH` entry** (`.`, `bin`) or sitting in the project folder is
  ignored on purpose. Install it in one of the folders above.
- **A token without the `mcp` scope** is refused at connect: the check above says so.

The tool's own MCP screen (Claude Code: `/mcp`) shows the server's status; it never shows why the helper
failed, which is why the check above comes first.

### Cursor

Cursor cannot ask `b6p` for the header, so its gateway still reads the `B6PT_TOKEN` environment variable (the
same token `b6p` holds). Put it in the environment Cursor starts with:

- Windows: in PowerShell (not as administrator), these lines ask for the token with hidden input and save it at
  **User scope**, so it is never typed on a command line (`setx` would put it there, and in the history):

  ```powershell
  $s = Read-Host -AsSecureString 'Paste your platform token'
  $b = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($s)
  try { [Environment]::SetEnvironmentVariable('B6PT_TOKEN', [Runtime.InteropServices.Marshal]::PtrToStringBSTR($b), 'User') } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($b) }
  ```

- macOS / Linux, Cursor started from a terminal: `export B6PT_TOKEN="b6p_g_…"` in the shell profile, then a new
  terminal. Started from the Dock or Spotlight, GUI apps do not read the shell profile: start Cursor from a
  terminal, or `launchctl setenv B6PT_TOKEN "b6p_g_…"` (macOS; clears on logout).

Then **fully restart Cursor** (quit it, not just a new window): a variable reaches only apps started after it was
set. After rotating the token, update the variable as well as `b6p`.

### Security & token handling

The platform token is a **bearer credential for a global super-user** — whoever holds it can act as the user
across every org. Handle it accordingly, and be honest with the user about its limits.

- **One place.** `b6p` keeps the token encrypted in `~/.b6p/` (a folder only the user can read), with the key
  beside it: that keeps it from other users and from a stray copy of a file, not from a program running as the
  user. The MCP clients get it from `b6p` through a pipe when the gateway connects; it is not in any config file,
  environment variable or command line. Cursor is the exception: there it also sits in plain text in the
  `B6PT_TOKEN` variable.
- **Commands that print a credential are never an agent's to run.** `b6p auth mcp-headers` (and the plugin's
  `mcp/b6p-mcp-headers` launcher) and `b6p auth git-credential` print the token; `b6p auth token create` and
  `rotate` print the new one; `git credential fill` prints the stored password; `env`, `printenv` and
  `echo $B6PT_TOKEN` print the variable on a Cursor machine. In an agent's shell the secret would land in the
  conversation. To check the token, `b6p auth status --check`; creating or rotating one is the user's, in their
  own terminal.
- **The `token-guard` hook is accident prevention, not a security boundary.** On Claude Code and Codex it
  blocks the ordinary spellings of those commands, however they are quoted, and one level of `bash -c`,
  `pwsh -Command`, `cmd /c` and `eval`. An alias, a command assembled at run time, a script written to disk
  and then run, or a language runtime's own process call gets past it, and any program running as the user
  can read `b6p`'s store anyway. It keeps an agent from printing the token by reflex; it does not stop one
  that sets out to.
- **Rotation is one step**, in the user's own terminal. A browser sign-in: `b6p auth refresh` (a fresh 90
  days) or `b6p auth login` again. A pasted token: `b6p auth token rotate` (a refreshable token) or a new
  token with `b6p auth set`. Either way
  the gateway picks it up at its next connect, or after its next refused call, with no restart and nothing else
  to update (Cursor: the variable too).
- **Recommend an expiry + least-privilege scopes at creation.** The Access Tokens screen has Scopes and
  Expires columns; a never-expiring, unscoped global-super token is the riskiest shape. Setting an expiry
  and scopes — and questioning whether it needs to be a global-super token at all — reduces risk more than
  anything about where the token is stored.
- **The "b6p CLI" scope preset.** The Access Tokens dialog offers a "b6p CLI" preset (`mcp`,
  `tokens:self`, `kb:read`, `kb:push`, `registry:read`). The gateway MCP needs `mcp`. Script pulls and pushes
  over the platform's git proxy check the user's own read and edit rights, not token scopes (read in the web
  code, not tested); `b6p auth token` needs `tokens:self`, and `b6p kb` the `kb:` scopes.
- **Never print, echo, or leak the token.** Never paste it into chat, never write the literal value into a
  committed file, never send it anywhere other than the gateway's `Authorization` header over HTTPS. `b6p`
  gives it only for its own gateway. It grants global admin — a leaked value is a full platform compromise.
  If exposed, tell the user to **Revoke** it on that same screen and **rotate**.
