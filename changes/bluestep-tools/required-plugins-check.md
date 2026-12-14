---
level: minor
section: Added
---
- **`/b6p-setup` checks the plugins a project requires, and the project template can warn when they are not loaded.**
  A project that lists its own plugins under `enabledPlugins` in `.claude/settings.json` now gets one green or red line
  per plugin: installed, enabled, and the installed version against the marketplace's, with the command to run on each
  red (it changes nothing itself). The new `CLAUDE.md` template carries an optional block a team fills in so a session
  says first when its rules plugin is not loaded, and a new migration offers the block to existing projects. On Codex,
  where a project cannot declare plugins, setup reminds you to trust each plugin's hooks.
