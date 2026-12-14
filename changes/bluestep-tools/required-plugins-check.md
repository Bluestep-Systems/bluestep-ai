---
level: minor
section: Added
---
- **`/b6p-setup` checks the plugins a project requires, and the project template can warn when they are not loaded.**
  A project that lists its own plugins under `enabledPlugins` in `.claude/settings.json` now gets one green or red line
  per plugin: installed, enabled, and the installed version against the marketplace's, with the command to run on each
  red (it changes nothing itself). The new `CLAUDE.md` template carries an optional hint a team fills in (a model follows it about half the time), and a new migration offers existing projects both that hint and a small committed session-start script that shows a warning to whoever opens the project when a declared plugin is not installed or is switched off, with or without any plugin loaded. On Codex, where a project cannot declare plugins, setup reminds you to trust each plugin's hooks.
