# Migration `required-plugins-check` — the session says when the team's rules plugin is not loaded

**Says to the user:** "the session will not say when your team's rules plugin is missing".

## Claude Code: detect

**Detect.** Claude Code only. `.claude/settings.json` enables (`true`) at least one plugin **not from the `bluestep`
marketplace** (a key not ending in `@bluestep`: those are BlueStep's own, and step 1 and the other migrations own them), and
one of these holds. A recorded answer is a line of `CLAUDE.md` that is exactly one of the three markers below, nothing else on
the line. The template's guidance comment starts `<!-- required-plugins-check: optional.` and is none of them, so it never
counts.

- `CLAUDE.md` (or the folder, if there is none yet) holds none of the three markers: ask the first question.
- It holds `<!-- required-plugins-check -->` (the block is there), no `<!-- required-plugins-check: no-hook -->`, and
  `scripts/hooks/required-plugins-check.sh` is missing or its line 2 number is below the shipped one: offer the hook only.

`<!-- required-plugins-check: none -->` (no declared plugin carries the team's rules) ends it: nothing is asked, whatever else
the project declares. Row 5 of `index.md` carries this same detector.

**What it fixes.** A plugin cannot report its own absence. When a team's rules plugin is off, missing, out of date or
not trusted, the session runs without its rules and nobody is told. Two things load whatever plugins do: a line in `CLAUDE.md`, a best-effort hint that a model follows about half the time,
and a project hook that checks the declaration itself and shows the person a warning (the session carries on). `references/required-plugins.md` is the machine-side check.

## Ask once which plugin carries the team's rules; then write the block

Of the declared plugins that are not from the `bluestep` marketplace, only the team's own rules plugin gets a block;
an editor-support or tooling plugin has no rules to describe. Ask one question, once for the project, naming every candidate:

> This project enables `acme-rules@acme` and `acme-lsp@acme`. Does one of them carry your team's own rules (for example
> naming and review conventions)? If so, which, and in a few words what do its rules cover? If none does, say so and I will
> not ask again.

- **One is named, with what it covers** → append the `## Required plugin` section from `CLAUDE.md.template` to `CLAUDE.md`,
  without the comment markers and the guidance comment, with that plugin's key and the words filled in, preceded by a line
  `<!-- required-plugins-check -->`, after `@AGENTS.md` and after anything already there. Create `CLAUDE.md` from the
  template first if it does not exist. Keep the block in `CLAUDE.md`: in testing it warned about half the time there and
  never from `AGENTS.md` alone. Never quote text the plugin's rules start with, and never ask the user for their opening
  words: the block describes the rules, and checks the session's context, not a literal string.
- **None** → append the line `<!-- required-plugins-check: none -->` to `CLAUDE.md` (creating it from the template first if
  needed). That records the answer in the project, for the whole team, so it is not asked again; say that deleting the line
  asks again. The session-start warning below is not offered either.
- **No answer, or unclear** → write nothing and ask again next run.

## Then offer the session-start warning (the reliable half)

Only when a block was written. Ask a second, separate question, once: "Also add a warning that appears when a session starts without the plugin? It
is a small script in `scripts/hooks/` that runs for everyone who opens the project, plugin or not." On a yes:

1. Copy `${CLAUDE_PLUGIN_ROOT}/skills/b6p-setup/assets/required-plugins/required-plugins-check.sh` byte for byte to
   `scripts/hooks/required-plugins-check.sh`, creating the folder, and `chmod +x` it. A refresh is a plain overwrite
   when line 2's `# bluestep-tools required-plugins-check N` is below the shipped one.
2. Claude Code: merge into `.claude/settings.json`, touching nothing else, a `SessionStart` entry
   `{ "matcher": "startup", "hooks": [{ "type": "command", "command": "sh \"$CLAUDE_PROJECT_DIR/scripts/hooks/required-plugins-check.sh\"" }] }`
   under `hooks`, unless a hook already calls that script.
3. Say that it needs a fresh session, and that it only warns: it never blocks, and it stays silent when every
   declared plugin is installed and on.

On Claude Code it is not part of a new project's files: `.claude/settings.json` stays hook-free until someone opts in here. A no
appends the line `<!-- required-plugins-check: no-hook -->` to `CLAUDE.md`, so it is not offered again; no answer writes
nothing and is offered again next run. The hook only warns and the session carries on: it never asks anyone to stop or wait.

Report it in one line:

> `riverside-forms` — added a check to `CLAUDE.md`: a session now says so when `acme-rules@acme` is not loaded.

or, on a "none": "`riverside-forms` — recorded that no declared plugin carries your team's rules; this is not asked again."

## Always

- Uncommitted diff only; name the file in the report.
- Skip a project that opted out of `bluestep-tools@bluestep` with `false`: it is not a B6P workspace.
