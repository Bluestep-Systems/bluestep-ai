# bluestep-ai — BlueStep tooling for spec-driven development

This repo (`Bluestep-Systems/bluestep-ai`) ships BlueStep's agent plugins: **`bluestep-tools`**
(Claude Code, Cursor, Codex) sets up BlueStep projects with skills, subagents, hooks, a guide to
the public BlueStep Docs (the platform reference), and spec-driven conventions; **`phi-guard`** is the opt-in write-time
client-data hook; **`core-tools`** is the base workflow set for non-BlueStep repos (Claude Code
only); **`bluestep-one`** builds BlueStep One components (Claude Code only). It is a plain git
repo — no npm package, no binary — and doubles as **three marketplaces**. All tooling lives in
`plugins/`. The repo was called `bspecs` until phase 2 of
`tooling-repo-consolidation.md`; old registrations reach it through GitHub's redirect, so no repo
may ever take the old name again.

**Every "why" below is an ADR.** `docs/decisions/` is the source of truth for the reasoning; this
file carries only what a session needs before touching anything.

## Architecture

```text
.claude-plugin/marketplace.json   ← Claude Code marketplace ("bluestep"): the four plugins (one-tools is internal since phase 3)
.cursor-plugin/marketplace.json   ← GENERATED Cursor marketplace, serves dist/cursor/
.agents/plugins/marketplace.json  ← GENERATED Codex marketplace, serves dist/codex/
plugins/<name>/                   ← THE SOURCE OF TRUTH — author only here
  .claude-plugin/plugin.json      ← manifest: `version` (one stream per plugin), Claude Code's schema only
plugins/bluestep-tools/           ← crossTool true
  skills/                         ← one folder per skill, incl. bluestep-reference (where to read the Docs)
  agents/                         ← three subagents
  hooks/                          ← hooks.json + block-generated-files, tab-guard, token-guard, canary, docs-refresh, lib/hook-input.sh
  .mcp.json                       ← bundles the bluestep-gateway MCP server (token from b6p via headersHelper)
  mcp/b6p-mcp-headers             ← the headersHelper launcher: finds b6p, runs `b6p auth mcp-headers`
plugins/phi-guard/                ← crossTool true — hooks/phi-guard.sh + hooks/lib/{hook-input,phi-detect}.sh
plugins/core-tools/               ← crossTool false (Claude Code only) — skills/, lane/, docs/, tools/
plugins/bluestep-one/             ← crossTool false (Claude Code only) — skills/, tools/, hooks/ (Node + mod), config/
tools/gen-cross-tool/             ← the generator over plugins/* — npm run gen / gen:check
  cross-tool.json                 ← `crossTool` per plugin: true → Cursor/Codex, false → Claude Code only
tools/release/                    ← release.mjs: `check` (CI fragment gate), `prepare` (release PR); copied into the internal plugin repo
changes/<plugin>/<slug>.md        ← changelog fragments, outside plugins/ so they never ship (format: changes/README.md)
bootstrap/                        ← bootstrap.ps1, the machine setup the user runs, and install.ps1, the launcher the pasted line runs; bootstrap-v* tags from version.json
dist/{cursor,codex}/<name>/       ← GENERATED per crossTool plugin, committed, never hand-edited
.github/scripts/                  ← the frontmatter and content checks ci.yml runs
.github/workflows/                ← ci.yml, release-tag.yml, publish.yml (manual-tag path)
```

Plugins serve content **verbatim** — there is no `{{VAR}}` templating anywhere in `plugins/`. The
per-project files that need substitution ship with `/b6p-setup` and are filled in
conversationally.

## Key behaviors

- **One source, three surfaces.** `plugins/**` is the only place content is authored; `npm run gen`
  emits the committed `dist/` trees and the two generated marketplace manifests for every
  `crossTool: true` plugin. CI's `cross-tool-drift` job regenerates and diffs, so stale or
  hand-edited output cannot merge. → `cross-tool-plugin-output.md`
- **Hooks.** bluestep-tools has three guardrails (`PreToolUse`: `block-generated-files`;
  `tab-guard`, Claude Code only, which asks before a browser script runs a GraphQL mutation; and
  `token-guard`, Claude Code and Codex, accident prevention and not a security boundary, which blocks
  the ordinary spellings of commands that print a credential: `b6p auth mcp-headers` / `git-credential`
  / `token create` / `rotate`, the `mcp/` launcher, `git credential fill`, printing the environment) plus
  `canary.sh` (`SessionStart`, Claude Code only; it also nudges when a project runs the git
  client-data check but phi-guard is not installed). The **phi-guard plugin** blocks a write that
  looks like real client data in a B6P project; the git hooks `/b6p-setup` copies into projects
  are separate. The detector has two copies that must match —
  `plugins/phi-guard/hooks/lib/phi-detect.sh` and
  `plugins/bluestep-tools/skills/b6p-setup/assets/phi-guard/phi-detect.sh` (same for the two
  `hook-input.sh`); `gen:check` and `test:hooks` fail when they differ → `client-data-guard.md`.
  Hooks run in **whatever shell hosts the agent — Git Bash on Windows, not WSL** — so they must
  not assume `jq` or WSL tools; that assumption is why they silently allowed everything for 77
  days. Parser fallback is jq → python3 → python → node, and the guardrails **fail closed**.
  Two hooks are the exception and **fail open**; neither is a guardrail and both need node.
  `change-log.sh` (`PostToolUse` and `PostToolUseFailure`, Claude Code only) logs platform
  writes for `/b6p-propagate`; it never blocks and never prints → `change-propagation.md`.
  `docs-refresh.sh` (`SessionStart`, Claude Code only) keeps a local copy of the public BlueStep
  Docs at `~/.bluestep/docs-copy/`, which agents read for what the Docs cover; it starts the refresh in the
  background so the session never waits; `BLUESTEP_DOCS_REFRESH=off` turns it off. The refresh
  itself is `skills/bluestep-reference/scripts/docs-refresh.mjs`, one copy that ships to all three
  tools; `/b6p-setup` and the skill run it where there is no hook, and neither trusts its exit
  code (it is silent and exits 0) → `docs-and-plugin-reference.md`.
- **Machine bootstrap.** `bootstrap/bootstrap.ps1` installs the tools per user at the versions and
  SHA-256 in `plugins/bluestep-tools/skills/b6p-setup/assets/tool-versions.json`, the one file the
  skills also read minimums from. The user runs it; an agent hands it over, never runs it. The
  line people paste runs `bootstrap/install.ps1` from `main`, a launcher that picks the newest
  `bootstrap-v*` tag whose Release is not a pre-release and whose commit is on `main`, so no page names a version (marking a
  Release pre-release pulls it back); test it with `tools/bootstrap-test/launcher-test.ps1`. A change
  under `bootstrap/**` (except `install.ps1`, which has no version) or to that file needs a `bootstrap/version.json` bump. → `machine-bootstrap.md`
- **The gateway token comes from b6p.** `.mcp.json` sets `headersHelper` to `mcp/b6p-mcp-headers`
  (finds `b6p`, runs `b6p auth mcp-headers`, b6p 1.8.0+); the static `${B6PT_TOKEN:-}` header beside it
  is Claude Code's fallback for one release only. The Codex emitter turns the helper into an
  `http_headers_helper` that runs the launcher by absolute path in `~/.codex/plugins/cache/…` (one
  string for sh and cmd.exe; no `bearer_token_env_var`: it would win). The launchers take `b6p` only from
  absolute, trusted places, never the current folder;
  the Cursor emitter drops it and keeps `${env:B6PT_TOKEN}` (Cursor has no command-based headers).
  → `platform-mcp-integration.md`
- **Everything else: read the skill file for what it does, the ADR for why.** Gateway MCP and
  `[PLATFORM]` authoring → `platform-mcp-integration.md` and the single-source procedure page
  `plugins/bluestep-tools/skills/bluestep-reference/conventions/mcp-platform-authoring.md`. Bare
  `b6p` → `b6p-cli-distribution.md`. `/b6p-setup` (one skill for machine, project and update since 0.37.0; why migrations are
  catalogue assets, not steps in the skill) → `per-project-migrations.md`. On-demand reference, no
  `@`-imports → `instruction-tree-and-claude-only.md`. Delegated `/spec-execute` →
  `subagents-and-delegated-execution.md`. `/bspecs-feedback` intake and its close-email path →
  `feedback-intake-bluehq-endpoint.md`. Several plugins in one repo, phi-guard opt-in, phase order
  → `tooling-repo-consolidation.md`. The public Docs as the one source of
  platform knowledge, the local copy agents read, and the move of `bluestep-reference` into them
  → `docs-and-plugin-reference.md`.
- **A team's own rules plugin.** A project names the plugins it needs in `.claude/settings.json`
  `enabledPlugins`; `/b6p-setup` checks them read-only. Two layers warn when one is not loaded: an optional
  `CLAUDE.md` hint for the one plugin that carries the team's rules (model-followed, about half the time), and an opt-in
  project `SessionStart` hook (`required-plugins-check.sh`, committed in the project) that shows the person a warning for
  any declared non-`@bluestep` plugin that is not installed or is switched off, and lets the session carry on →
  `required-plugins-and-load-check.md`.

## Editing the plugins

The rules for any plugin, skill, subagent or hook are in the BlueStep Docs:
[Write your own plugin](https://gateway.bluestep.net/support/docs/building/ai-dev-kit/write-your-own-plugin).
Read it before you write or change one. An agent reads it as plain text at
<https://gateway.bluestep.net/support/docs/building/ai-dev-kit/write-your-own-plugin.md>;
the page itself needs a browser. Below is only what is particular to this repo.

- Skills are verbatim markdown. Every subagent lists its `tools`; its optional `model` is a generic alias, never a dated id.
- For platform facts, which go in the Docs,
  `plugins/bluestep-tools/skills/bluestep-reference/` says where to read them and keeps only what
  the Docs lack; a file added there needs its line in part 6 of its `SKILL.md`. **Every committed reference file is
  category-level only** — no literal customer names, org subdomains, file IDs, employee names,
  domain/sector terms, or business figures. → `content-sanitization-for-public-tooling.md`
- After any change under `plugins/**` or the emitter, **run `npm run gen`** and commit the
  regenerated output. It runs natively from PowerShell or Git Bash on this checkout (LF via
  `.gitattributes`); no WSL.
- A new `.sh` needs its executable bit **in the index**: this checkout has `core.fileMode=false`,
  so `chmod +x` alone does nothing — run `git update-index --chmod=+x` on the script in its
  `plugins/<name>/` folder and on its copies under `dist/cursor/<name>/` and `dist/codex/<name>/`
  (`hooks/shared/`, `hooks/shared/lib/` for a lib script, or the same skill path). The same goes
  for a script under `skills/*/assets/` (the `phi-guard` git hooks); the emitters give any skill
  file that starts with `#!` mode 755.
- Run `npm run test:hooks` (PowerShell or Git Bash) after touching a hook.

## Running / testing

`npm run test:hooks` (the hook harness) and `npm run gen:check` (generator self-test and lint;
it prints its `FAIL` lines on stderr, so never judge it with stderr dropped: keep `2>&1` and check
the exit code) run by hand and in CI's `cross-tool-drift` job, next to the drift diff; the `node-tests` job runs
the `*.test.mjs` files under `plugins/*/hooks/`, `plugins/*/tools/`, `tools/release/` and the content check's. `.github/scripts/`
holds two more checks: `check-frontmatter.cjs` (the same file in bluestep-ai-internal; change both) and
`check-content.mjs`, which only warns. By hand: add the in-repo marketplace, install the plugins into a scratch
project, and confirm the skills appear, the Edit/Write guardrail hooks fire, and
`bluestep-reference` sends the agent to the Docs; then `/b6p-setup` in a scratch dir writes the root
files and a plugin-enabling `.claude/settings.json` with no hooks block.

## Working on tasks

Before substantive changes (implement / add / fix / refactor), skim the latest 3 `## [...]`
blocks of `plugins/bluestep-tools/CHANGELOG.md` (`plugins/core-tools/CHANGELOG.md` for a
core-tools task), and report any match — already planned, already shipped, or covered by an
ADR — before starting. Skip for questions and trivial edits.

When a task is done and the user confirms, **propose** a commit message (title + body) from the
diff. Do not run `git commit` unless the user says so.

A change to a plugin adds a fragment under `changes/<plugin>/` (format in `changes/README.md`), not a
version bump or a `CHANGELOG.md` edit; a reviewer releases it later.

How a change is reviewed and merged (approvals, checks, the reviewer checklist): `CONTRIBUTING.md`.

## Releasing

A release **is** a `version` bump in a plugin's `plugins/<name>/.claude-plugin/plugin.json`, made by
a reviewed **release PR** and merged to `main`. Contributors never bump: a PR that changes a plugin
adds a fragment, `changes/<name>/<slug>.md`, and CI's `plugin-change-notes` job fails it without one.
A reviewer runs `/release <plugin>` (`.claude/skills/release/`), which opens the release PR locally
(a `GITHUB_TOKEN` PR runs no CI); another reviewer approves it. CI then tags `<name>-v<version>` (old
`plugin-v*` tags count for bluestep-tools) with its GitHub Release, plus `<name>--v<version>` with no
Release (the tag Claude Code resolves dependency ranges against), so never push a tag by hand. A merge
without a release ships nothing; a change under `tools/gen-cross-tool/**` needs a fragment for every
`crossTool: true` plugin. Full procedure: **Releasing** under "For maintainers" in `README.md`;
why: `plugin-dependencies-and-release.md`.

## ClickUp

Feedback lives on AI.List (`901414350506`), plugin items tagged `ai-plugin`. Use the REST API, not
the MCP, for anything beyond one task; the token is `$CLICKUP_TOKEN`, set in the Windows user
environment (not WSL). Calls, paging, write endpoints and the close-out order are in
`.claude/skills/bspecs-triage/SKILL.md` → "ClickUp REST API"; that skill owns triage. An
unattended bot triages each new intake — its `🤖 [intake-triage]` comments, lane moves and
`automation = candidate` values are **proposals** an interactive session may overturn, and it never
closes anything (skill → "Unattended half").
