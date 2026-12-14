# Migration `required-plugins-check` — the session says when the team's rules plugin is not loaded

**Says to the user:** "the session will not say when your team's rules plugin is missing".

## Claude Code: detect

**Detect.** Claude Code only. `.claude/settings.json` enables (`true`) at least one plugin other than
`bluestep-tools@bluestep` and `phi-guard@bluestep`, and `CLAUDE.md` (or the folder, if there is none yet) holds no
`required-plugins-check` marker anywhere, or the marker is there but `scripts/hooks/required-plugins-check.sh` is missing
or older (the second offer below only). A new project already has the marker: `CLAUDE.md.template` carries it in a
commented-out block, so a fresh setup never detects this.

**What it fixes.** A plugin cannot report its own absence. When a team's rules plugin is off, missing, out of date or
not trusted, the session runs without its rules and nobody is told. Two things load whatever plugins do: a line in `CLAUDE.md`, a best-effort hint that a model follows about half the time,
and a project hook that checks the declaration itself and shows the person a message. `references/required-plugins.md` is the machine-side check.

## Ask once what the rules cover; then write the block

The plugin name is known (the settings key). What the rules cover is the team's to say, and the line is only as good
as that description, so ask one concrete question, once per declared plugin:

> This project enables `acme-rules@acme`. In a few words, what do its rules cover (for example "naming and review
> conventions for forms")? I will add a short block to `CLAUDE.md` so a session tells you when that plugin is not loaded.

On an answer, append the `## Required plugin` section from `CLAUDE.md.template` to `CLAUDE.md`, without the comment markers and the
guidance comment, with the plugin key and the words filled in, preceded by a line `<!-- required-plugins-check -->` (the marker), after `@AGENTS.md` and after anything already there. Create `CLAUDE.md` from the template first if it
does not exist. Keep the block in `CLAUDE.md`: in testing it warned about half the time there and never from `AGENTS.md` alone. Never quote text the plugin's rules start with, and never ask the user for their
opening words: the block describes the rules, and checks the session's context, not a literal string.

## Then offer the session-start warning (the reliable half)

Ask a second, separate question, once: "Also add a warning that appears when a session starts without the plugin? It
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
writes nothing and is offered again next run.

Report it in one line:

> `riverside-forms` — added a check to `CLAUDE.md`: a session now says so when `acme-rules@acme` is not loaded.

## No answer, or a decline

Write nothing. Say one line: without the block, a session without the plugin gives no warning. The offer repeats on the
next run (an opt-out is not recorded). Someone who wants it silenced for good adds the line
`<!-- required-plugins-check: declined -->` to `CLAUDE.md` themselves.

## Always

- Uncommitted diff only; name the file in the report.
- Skip a project that opted out of `bluestep-tools@bluestep` with `false`: it is not a B6P workspace.
