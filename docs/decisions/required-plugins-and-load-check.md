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
3. **The project template carries an optional load check.** `CLAUDE.md.template` holds a commented-out block (comments are
   stripped from context, so it costs nothing until used) that a team fills in. Two rules come from testing with Claude Code
   2.1.346: the line must be in `CLAUDE.md` (a line only in `AGENTS.md`, or in a file `AGENTS.md` imports, was read as content
   and not followed), and it must not quote text the injected rules start with (the line itself is in context, so a quoted
   phrase is always found). It describes the rules by what they cover and tells the model to look at its context.
4. **Existing projects get it through a migration** (`required-plugins-check`): a project that enables a plugin of its own
   and has no marker is asked what the rules cover, once, and the block is written.
5. **The block is not "rules to move".** The `rules-file-bridge` migration leaves it in `CLAUDE.md`.

## Alternatives

- **Extend `hooks/canary.sh`.** Rejected for now. It runs only when `bluestep-tools` is loaded, so it cannot help when the
  plugin set itself is wrong; it would test sibling folders in the marketplace cache per marketplace (the phi-guard nudge shows
  the cost); and it cannot see "disabled" or "untrusted". A canary that reads `enabledPlugins` and tests the cache is a possible
  follow-up that complements, not replaces, the `CLAUDE.md` line, which works whatever plugins load.
- **A new `required-plugins` file.** Rejected: two sources of truth beside the settings key that already installs and
  enables the plugin.

## Consequences

- The load check is model-followed, best effort, like every always-on rule; it is the one line that still loads when the
  plugin does not.
- Codex does not read `CLAUDE.md`, so the check does not run there; only the hook-trust reminder applies.
- Not verified here: that Codex hook trust can be detected from files (it cannot, as far as the docs say).
