# Plugins this project requires (read by `/b6p-setup` step 2b, Claude Code)

A team can put its own rules on top of BlueStep's: an organization plugin whose `SessionStart` hook injects them, plus
project files. When that plugin is off, missing, out of date or (on Codex) not trusted, the session runs without the
rules and says nothing, because a plugin cannot report its own absence. This check is the machine half of the answer;
the session half is a best-effort `CLAUDE.md` hint (the commented block in `templates/CLAUDE.md.template`, followed about half the time, for the one plugin that carries the team's rules) and, reliably, an optional project SessionStart hook (`assets/required-plugins/required-plugins-check.sh`, added by the `required-plugins-check` migration) that shows the person a warning for any declared plugin that is not loaded, and lets the session carry on.

**Read-only.** Report and hand over commands. Never install, enable or edit a settings file here.

## Claude Code: what the project declares

Read `.claude/settings.json` in the project and take every `enabledPlugins` key whose value is `true` (the keys look like
`plugin-name@marketplace`). Skip `bluestep-tools@bluestep` and `phi-guard@bluestep`: step 1 and the migrations own them. (The `required-plugins-check` migration skips every `@bluestep` plugin when it asks which one carries the team's rules; this check still reports the others.)
Read `.claude/settings.local.json` too: a `false` there for the same key turns it off for this person, say so. No such key →
print one line, "this project declares no plugins of its own", and stop. (Claude Code's own declaration is the one to use;
there is no second file.)

## Claude Code: what to read, per declared plugin

All read only, none of it written:

- **Installed.** `~/.claude/plugins/installed_plugins.json`: a row for the key at user scope, or at project scope for this
  project. No row → red.
- **Enabled.** A project-scope `true` loads it here. A user-scope `false` in `~/.claude/settings.json` is overridden by the
  project's `true`; a `false` in `.claude/settings.local.json` is not. Installed but off → red.
- **Marketplace registered.** `~/.claude/plugins/known_marketplaces.json` (or the project's `extraKnownMarketplaces`) holds
  the part after `@`. Not registered → red, and the install cannot be found until it is.
- **Version.** The installed row's `version` with any `-<commit sha>` suffix stripped (a row can read `0.65.4-9a0dd2cacc60`;
  under semver that sorts older than the marketplace's `0.65.4`, so compare the part before the first `-` followed by hex, or
  the row's `gitCommitSha` against the marketplace copy's when it lists one), against the version the marketplace's local copy lists for that plugin
  (`~/.claude/plugins/marketplaces/<marketplace>/.claude-plugin/marketplace.json`, the plugin's `version`, or the
  `plugin.json` in the folder its `source` names). That copy is only as new as the last marketplace refresh, so say
  "as of the last refresh" and, when the installed one is older, hand over the refresh. Either side unreadable → leave the
  version out of the line rather than guess.

## Claude Code: what to print

One line per plugin, green or red like the other checks, red lines first, each red with its one command for the person to run:

```text
[ok]  acme-rules@acme       installed 1.4.0, enabled, current as of the last marketplace refresh
[red] acme-rules@acme       not installed. Run: claude plugin marketplace add <the marketplace source>
                            then: claude plugin install acme-rules@acme --scope user
[red] acme-rules@acme       installed 1.2.0, the marketplace lists 1.4.0. Run: claude plugin marketplace update acme
                            then: claude plugin update acme-rules@acme
[red] acme-rules@acme       installed but switched off for you in .claude/settings.local.json
```

The marketplace source is in the project's `extraKnownMarketplaces`; quote it when it is there, otherwise say the person
needs the marketplace's address from their team. Plugin-bundled hooks load at session start: after a fix, a fresh session.

## Codex

Codex has no per-project plugin declaration, so there is nothing to read and the check cannot name the plugin. It can
only say this: a plugin's hooks do nothing until trusted (`/hooks` in the CLI, Review then trust on the plugin's page),
and need trust again after an update that changes a hook. If the project's `CLAUDE.md` carries a load check, say that
Codex does not read `CLAUDE.md` and so does not run it. Whether the hooks are trusted cannot be read from files: say so,
never report them as trusted.

## What it cannot see

Whether the plugin's hook actually injected the rules in a given session. That is the session-start hook's job (a hint in `CLAUDE.md` helps when it is not installed).
