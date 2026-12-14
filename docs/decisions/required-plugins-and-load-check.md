# ADR: A project names the plugins it needs, `/b6p-setup` checks them, and `CLAUDE.md` carries the load check

**Status:** Accepted

**Date:** 2026-12-14

**Relates to:** [`plugin-context-delivery-model.md`](plugin-context-delivery-model.md) (a plugin cannot ship always-on
context), [`per-project-migrations.md`](per-project-migrations.md), [`instruction-tree-and-claude-only.md`](instruction-tree-and-claude-only.md).

## Context

Teams add their own rules on top of BlueStep's: an organization plugin whose `SessionStart` hook injects them, plus
project files. When that plugin is off, missing, out of date or, on Codex, not trusted, the session runs without the
rules and nobody is told. The plugin cannot report its own absence. Every team with a rules plugin has this problem, so the
kit solves it once, generically.

## Decision

1. **The declaration is Claude Code's own.** A project lists the plugins it needs in `.claude/settings.json`
   (`enabledPlugins`, with `extraKnownMarketplaces` for where to find them). No new file, no BlueStep-specific format.
2. **`/b6p-setup` checks the declaration, read-only** (`references/required-plugins.md`, step 2b): for each declared
   plugin, installed, enabled, and installed version against the marketplace's current one as of its last refresh, green or
   red with the exact command on each red. It never installs or edits settings. On Codex there is no declaration to read, so
   it can only remind that plugin hooks need trust, and never reports them trusted.
3. **The project template carries an optional model hint.** `CLAUDE.md.template` holds a commented-out block (comments are
   stripped from context, so it costs nothing until used) that a team fills in. It describes the rules by what they cover and
   tells the model to look at its context, never quoting the rules' opening text (the line itself is in context, so a quoted
   phrase is always found). It is best effort: retested on Claude Code 2.1.346 (Sonnet, 2 runs each) it warned 1 of 2 from
   `CLAUDE.md`, 1 of 2 from an `AGENTS.md` that `CLAUDE.md` imports, and 0 of 2 from `AGENTS.md` alone, with no false warning
   in 4 runs with the plugin loaded. (An earlier test, run in a folder that loaded no project instruction files, wrongly
   concluded imports are read as plain content.) So the block stays in `CLAUDE.md` and is never the only layer.
4. **The deterministic half is a project SessionStart hook.** `/b6p-setup` can ship `scripts/hooks/required-plugins-check.sh`
   into the project (committed, like the git client-data hooks) and register it under `hooks.SessionStart` in the project's
   `.claude/settings.json`, so it runs for a teammate with no plugin at all. It reads the declared `enabledPlugins`,
   `.claude/settings.local.json` and `installed_plugins.json`; when a declared plugin is not installed or is switched off it
   prints JSON with `systemMessage` (shown to the person) and `hookSpecificOutput.additionalContext` (for Claude). POSIX sh, any of
   jq, python3, python or node for parsing, silent when all is well, fails open and always exits 0: a warning, not a guardrail.
   Opt-in, offered by the migration below; new projects' settings stay hook-free.
7. **The block is not "rules to move".** The `rules-file-bridge` migration leaves it in `CLAUDE.md`.

## Alternatives

- **Extend `hooks/canary.sh`.** Rejected for now. It runs only when `bluestep-tools` is loaded, so it cannot help when the
  plugin set itself is wrong; it would test sibling folders in the marketplace cache per marketplace (the phi-guard nudge shows
  the cost); and it cannot see "disabled" or "untrusted". A canary that reads `enabledPlugins` and tests the cache is a possible
  follow-up that complements, not replaces, the `CLAUDE.md` line, which works whatever plugins load.
- **A new `required-plugins` file.** Rejected: two sources of truth beside the settings key that already installs and
  enables the plugin.

## Consequences

- The `CLAUDE.md` hint is model-followed and fires about half the time; the hook is the reliable layer, but it exists only where
  someone opted in, and it cannot see a plugin that is installed and on yet whose hook failed to inject (Codex never runs it).
- Codex does not read `CLAUDE.md`, so the check does not run there; only the hook-trust reminder applies.
- Not verified here: the SessionStart output shape beyond the general hook output rules (the docs page was read up to its general rules); that Codex hook trust can be detected from files (it cannot, as far as the docs say).
