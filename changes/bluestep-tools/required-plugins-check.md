---
level: minor
section: Added
---
- **`/b6p-setup` checks the plugins a project requires, and can warn when they are not loaded.** A project that lists its
  own plugins under `enabledPlugins` in `.claude/settings.json` now gets one green or red line per plugin: installed,
  enabled, and the installed version against the marketplace's, with the command to run on each red (it changes nothing
  itself). A new migration asks once which declared plugin (other than BlueStep's own) carries your team's rules, remembers
  the answer in `CLAUDE.md` so it is not asked again, and adds an optional hint to `CLAUDE.md` (a model follows it about half
  the time) and an optional small committed session-start script. That script shows a warning to whoever opens the project
  when a declared plugin (other than BlueStep's own) is not installed or is switched off, with or without any plugin loaded, and the session carries
  on; it also recognises Windows project paths. On Codex, where a project cannot declare plugins, setup reminds you to
  trust each plugin's hooks.
