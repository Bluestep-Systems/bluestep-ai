# bluestep-one

Build BlueStep One custom components with Claude Code. It sets up a component workspace, then
builds, publishes and checks one component at a time, through a row of gates: a failed gate stops
the run and says why. It also ships an on-demand BlueStep One reference, a tab guard for the
GraphQL calls a browser tab sends, and a push guard that stops a component that sends its own
GraphQL.

## Who installs what

- **Build-only helpers and customers:** `bluestep-tools` and `bluestep-one`. That is all a
  component workspace needs.
- **BlueStep's own migration helpers:** those two, plus BlueStep's internal migration tooling.
  If you also use that tooling, wait for its release that drops its own build skill before you
  install this, so the build skill and the mod do not load twice.

## Claude Code only, and what needs the desktop app

bluestep-one runs on Claude Code only. Its hooks are Node scripts and it ships a mod, which are
Claude Code features, so there is no Cursor or Codex version.

Setup and build gates 1 to 6 (types, type check and tests, copies, required fields and direct
calls, push to `draft`, build and publish with `b6p component`, b6p 1.9.0 or later) run on the
Claude Code CLI or in the Claude desktop app. What needs a signed-in tab runs only in the **Claude
desktop app's built-in browser pane**: the served, UX, live and design checks (gates 7 to 9) and
`--clone`'s create. Without the desktop app, a build run stops after gate 6.

## Install

The plugin comes from the `bluestep` marketplace (`Bluestep-Systems/bluestep-ai`). Add it once
per machine as the [repo README](../../README.md#plugins) says, then:

- **Claude Code CLI:** `claude plugin install bluestep-one@bluestep --scope user`. Claude Code
  installs `bluestep-tools` with it when it is missing.
- **Claude desktop app:** Customize → Plugins → Browse plugins → **bluestep-one** → Install, and
  **bluestep-tools** too if it is not there yet. Plugins there are managed by your account, so the
  CLI command above does not apply.

bluestep-one asks for `bluestep-tools` at version `>=0.52.0` (the release whose gateway gets its token from `b6p`). With an older one installed, Claude
Code does not load bluestep-one until you update bluestep-tools
(`claude plugin update bluestep-tools@bluestep`, or Customize → Plugins in the desktop app).

Then start a **new** session in the folder where your components will live and run
`/bluestep-one:setup`.

## Skills

- **`/bluestep-one:setup`** — checks the machine first: `bluestep-tools` and the platform
  token `b6p` keeps for it, Node.js, git access to the git host for each component, and the desktop app's
  browser pane with a sign-in on the BlueStep One host. Then it writes the project files that are
  missing: `.claude/bluestep-one.json`, `AGENTS.md`, and two Claude Code files: the `CLAUDE.md`
  bridge and the Claude Code `.claude/settings.json`. It never overwrites a file. `--check`
  reports and writes nothing.
- **`/bluestep-one:build <component name or id> [--clone | --no-publish]`** — one component, from
  commit to a checked screen: fresh types, type check and tests, copies, required-fields and
  direct-call checks, push to `draft`, build with `b6p component build`, publish with
  `b6p component publish` (only a new commit that built green, and
  only after you say yes), served-commit check after a full reload, a measured UX check, a live
  check on your own test record, and for a UI change a design check against an approved canvas
  export. `--clone` first looks up, creates or registers the component (a create only after you
  say yes) and sets up its repo; `--no-publish` stops before the publish.
- **`/bluestep-one:reference`** — the on-demand reference: where the host recipes are and how to
  report a host gap, build and publish steps, the checks, rules, patterns, and gotchas of the host,
  the kit, rights, pages and tooling. Its `SKILL.md` lists one line per file; an agent reads only the file a task needs.

## The project config: `.claude/bluestep-one.json`

Setup writes it; the build skill, the tools and the hooks read it. A folder without it is not a
BlueStep One project, and the hooks do nothing there.

| Key | What it holds |
| --- | --- |
| `one.host` | The BlueStep One host the components are served from. The served, UX, live and design checks and `--clone`'s create run in a tab signed in here. |
| `one.gitHost` | The host whose git serves the component repos. |
| `components` | The components this folder builds: `id`, `name`, and `repo` (the path to its checkout, relative to this folder). A build or publish runs only on an id listed here. |
| `testPrefix` | Name prefix for test data, written out in full. The live check runs only on test records whose names start with it. |
| `uxCheck` | Optional thresholds of the UX check: time to first content, time to the last skeleton gone, `/gql` calls, layout shift, console errors, failed requests, duplicate control names, and how long a step may run. A key left out takes its default. |

The schema is `config/bluestep-one.schema.json`; the `uxCheck` defaults are in
`config/defaults.json`.

## The direct-call check and the push guard

A component reaches data only through its host: a request of its own to `/gql` gives up the
viewer's rights, the offline queue and the conflict prompt. Gate 3c of the build runs
`tools/direct-gql.mjs`, which names each direct GraphQL call in a component's `src` by file and
line. The push guard (`hooks/push-guard.mjs`) runs the same check when a `git push` or a
`b6p component build | publish` aimed at a component repo is typed outside the build, and refuses
it on a hit. A call that waits on a reported host gap passes with a row in the component README's
*Direct calls* table; a repo that held direct calls already can start with a dated baseline. Both
read source text, so they catch mistakes and are not a wall; a push from a plain terminal, Cursor
or Codex is not checked.

## The tab guard

The agent's own GraphQL calls (probes, `--clone`'s create) go to `/gql` from a signed-in tab, and
the tab guard watches those scripts. A script that only reads goes on as usual. Any mutation, a
component's build or publish included, and any script that says it saves or clicks a Save, Submit,
Sign or Delete control on the page, is put to you first, because a tab may be
signed in to any org and only you can tell a test save from a write to a real one. Where mods are
on, the mod shows a fuller card first (what the script says it saves, the site the tab is on,
Proceed or Cancel), and after Proceed the hooks do not ask again. The card shows only in the
desktop app and the terminal: while the session is also open somewhere else (Remote Control from a
phone or tablet, VS Code), no card is held and Claude Code's own prompt asks instead, since that
prompt reaches every device. It is plainer, and shows the script, its opening comment first.
`bluestep-tools` has its own tab guard that runs beside this one and honors the same Proceed. The
guard reads the script's text, so it is a safety net, not a wall: it does not see a mutation built at
run time, a control with another name, a page function the script calls itself, or a click or key
press made with the browser's `computer` tool. For those, Claude's question in chat is the only check.

## Contents

- `skills/` — `setup`, `build`, and `reference` (the reference files).
- `tools/` — the Node scripts the build gates run (types, type check, copies, required fields,
  direct calls, UX check, canvas serving), with their tests in `tools/test/`.
- `hooks/` — `hooks.json`, the push guard (`push-guard.mjs`), the tab guard (`tab-guard.mjs`), the
  mod (`register.tsx`), shared code
  in `hooks/lib/`, tests in `hooks/test/`.
- `templates/` — the component repo files, the change's `design-audit.md`, the canvas `launch.json`.
- `config/` — the config schema and defaults. `types/` and `tests/` — the mod's types and its test.
