# ADR: Plugin dependencies and a reviewed, fragment-based release

**Status:** Accepted (2026-12-11).

**Date:** 2026-12-11

**Amends:** [`plugin-distribution.md`](plugin-distribution.md) (tag format),
[`tooling-repo-consolidation.md`](tooling-repo-consolidation.md) (tags, `crossTool`, "a merge that
bumps a version is the release") and [`cross-tool-plugin-output.md`](cross-tool-plugin-output.md)
(`crossTool` in the manifest, the `plugin-version-bump` job). Each carries a dated note pointing
here; their history is not rewritten.

**Relates to:** [`content-sanitization-for-public-tooling.md`](content-sanitization-for-public-tooling.md)
(this ADR is category-level on purpose: the repo is public).

## Context

The plugins are being split into smaller ones that depend on each other with Claude Code's native
plugin `dependencies`, across this public marketplace and the internal staff marketplace. A probe
on Claude Code 2.1.346 found four things that stop that from working with our conventions:

1. **Our tags are invisible to version ranges.** Claude Code resolves a dependency's range against
   `<plugin>--v<version>` tags, the format `claude plugin tag` writes. We tag `<name>-v<version>`.
   With our tags the range is checked against the marketplace head at load time: a floor (`>=`)
   happens to work, but a ceiling or a pin disables the dependent plugin as soon as the head leaves
   the range.
2. **A cross-marketplace dependency needs an allowlist** in the dependent's marketplace
   (`allowCrossMarketplaceDependenciesOn`). Declared in `plugin.json` without it, the install
   "succeeds" and the plugin silently fails to load; declared in the marketplace entry, the install
   is refused with a clear message. The other marketplace is never added automatically.
3. **An update installs newly added dependencies** (Claude Code 2.1.319 and later), so a hand-rolled
   install hook in an internal plugin rested on an out-of-date assumption and can give way to
   native dependencies.
4. **`claude plugin validate --strict` failed** on every public plugin: our `crossTool` manifest
   field is unknown to Claude Code's schema, and `author` was missing on two plugins. So CI could
   not run `--strict`.

A fifth pressure is not a finding but a cost: with many contributors, "every PR bumps the plugin's
version and edits its `CHANGELOG.md`" makes concurrent PRs to one plugin race for the next version
and rebase against each other.

## Decisions

### 1. Dual tags: `<name>-v<version>` and `<name>--v<version>`

Every plugin version gets two annotated tags on the **same commit**. `<name>-v<version>` is the
tag this repo has always used and is the only one that gets a GitHub Release.
`<name>--v<version>` is the tag Claude Code resolves ranges against; it has no Release.
`release-tag.yml` writes both, each idempotent on its own: `-v` new means both are created, `-v`
present and `--v` missing (every plugin on the first run after this lands, and bluestep-tools'
legacy `plugin-v` versions) means `--v` is created on the commit `-v` points to, and both present
is a no-op. The push is race-safe and never forced.

**Rejected: a single `--v` scheme.** Renaming would break everything that already reads `-v`
(Releases, links in changelogs and emails, the old-tag handling, installed notes), and
`claude plugin tag`'s format is not ours to change. Two tags cost one extra ref per release.

### 2. Nothing that looks for "the previous release" may match a `--v` tag

The rule: a lookup for the previous release reads `<name>-v…` tags or GitHub Releases, never a
pattern that a `--v` tag also matches. Each lookup was checked:

- `newest_tag "<name>-v"` in `release-tag.yml` matches by prefix, and `bluestep-tools--v0.62.0`
  does not start with `bluestep-tools-v`.
- `tag_exists` in the release check (formerly the version-bump job) matches the exact tag name.
- The release-notes skill's `git describe --match '<name>-v*'` gives the same result for the same
  reason (the glob needs `-v` right after the name). That skill lives in the internal repo.
- The release-update email and the triage skill read GitHub Releases, which `--v` tags never get.
- `publish.yml`, which cuts a Release for a human-pushed `*-vX.Y.Z` tag, ignores `*--v*`
  (a `'!*--v*'` pattern, and an `if:` on the job as a second guard) in case a dependency tag is
  ever pushed by hand. This covers only commits that carry the exclusion: for a tag push GitHub
  runs the workflow file of the tagged commit, so a `--v` tag pushed by hand onto a commit that
  does not contain 856d716 runs the old `publish.yml` and gets a Release. That happened once, to
  `bluestep-one--v0.1.0` during the backfill (the Release was deleted, the tag kept). No workflow
  change can prevent it, and the `if:` changes no outcome today (a commit that has it also has
  the pattern). The versions still open to it are the ones the backfill left without a `--v`
  tag, bluestep-tools 0.42.0 to 0.51.3 (27 tags): pushing one of those by hand is a first push
  and creates a Release. For every other old version it takes deleting and re-pushing its tag.

A new lookup has to keep that rule. The `--v` tag is pushed with `GITHUB_TOKEN`, so it triggers no
other workflow either way.

### 3. Backfill

Dependency ranges can only name versions that have a `--v` tag, so a one-off `workflow_dispatch`
job, `backfill-dep-tags.yml`, creates them for released versions: bluestep-tools from 0.52.0 (the
oldest floor a dependency names) and **every** version of the other plugins, each on the same
commit as its `-v` tag, annotated, never forced. The `push` input defaults to false, which only
lists what it would create. A PR deleted the workflow after the run was checked.

### 4. `crossTool` moves out of `plugin.json`

`tools/gen-cross-tool/cross-tool.json` now holds `{ "<plugin>": true | false }` for every folder
under `plugins/`. The loader in `lib.mjs` validates it (an entry for every folder, booleans only,
no stray entries) and treats a `crossTool` key left in a manifest as an error that names the new
file. `plugin.json` keeps only Claude Code's schema, which is what lets `--strict` pass. The
emitters already never copied `crossTool`, so `dist/` is byte-identical: `npm run gen` giving no
diff is the proof. CI's `validate` job and the release check read the new file.

### 5. `claude plugin validate --strict` in CI, with a pinned CLI

A `validate-strict` job installs `@anthropic-ai/claude-code` at a pinned version and runs
`--strict` on every `plugins/*` and on `.claude-plugin/marketplace.json` (the Cursor and Codex
manifests are not Claude's schema). The version is pinned in the workflow so a validator upgrade
is a deliberate change, not a CI surprise. `author` is added to the two manifests that lacked it.

### 6. Changelog fragments instead of a version bump per PR

A PR that changes a plugin adds `changes/<plugin>/<slug>.md`: a front-matter `level`
(`patch|minor|major`) and `section` (`Added|Changed|Fixed|Removed`) and the entry as it should read
in the changelog. Fragments live at the repo root, outside `plugins/`, so they never ship and the
generator never sees them. `tools/release/release.mjs` is plain Node with no dependencies and two
commands:

- `check --base --head` is CI's `plugin-change-notes` job: each plugin whose files a PR changes
  needs a fragment, or the PR must be a well-formed release. The rules the old bump job had carry
  over as "needs a fragment": a change under `tools/gen-cross-tool/**` needs one for every
  `crossTool` plugin, a change to `tool-versions.json` one for bluestep-tools (the file sits
  under `plugins/bluestep-tools/`, so the plugin rule covers it); a new plugin's
  first version needs none; a version whose tag already exists fails. A version change outside a
  release PR fails. A release must delete every pending fragment of the plugin and add a heading
  for the new version to the plugin's `CHANGELOG.md`, in any shape `prepare` writes, with the
  entry of each deleted fragment under that heading: the fragment's text as written (line endings
  and trailing spaces do not count), in the new version's section and not just somewhere in the
  file, because a stock entry such as "internal tidy-up" can be there from an older release. So a
  hand-made bump cannot drop an entry, and neither can deleting a fragment that reached `main`
  after the release was prepared; that release is made again from an up-to-date `main`. A
  heading inside a fenced code block is a format example, not a heading, for `check` and for
  `prepare`. The cost, accepted: an entry cannot be reworded inside the release PR; reword it in
  its fragment, in a PR before the release. What the check does not see: text added to the
  section beyond the fragments' entries, and whether the bump matches the fragments' levels;
  those stay with the reviewer. Deleting a pending fragment without releasing its plugin fails too (to
  reword an entry, edit the file in place; that passes with a warning). Two deletions pass, each
  with a warning that names the file for the reviewer: a fragment moved or renamed with its entry
  unchanged (same level, section and text; line endings and blank lines do not count), and one
  the PR replaces with an entry of its own for the same plugin, which is how the revert of an
  unreleased change gets through. A moved fragment is never the PR's own entry: it does not meet
  "needs a fragment" for the plugin it lands in, and each new file stands for one deleted
  fragment only, the same plugin first. Two limits, both left to the reviewer through the
  warning. Text is all the check has, so a move to another plugin looks the same as a PR that
  drops one plugin's entry and adds an entry with the same text elsewhere; that warning says
  which plugin lost the entry. And the check cannot tell a replacement from a PR that adds its
  own entry and drops someone else's. A plugin folder that is removed takes its fragments with
  it, with a warning. There is no opt-out: a change that needs no release still gets a `patch`
  fragment ("internal tidy-up"), so nothing goes unreleased by accident.
- `prepare <plugin>…` bumps each version by the highest fragment level (`major` moves the minor
  while a plugin is 0.x), writes the `CHANGELOG.md` block in the shape of the file's newest
  heading, and deletes the fragments.

### 7. The release is a PR opened locally by a reviewer

A reviewer runs `/release <plugin>` (`.claude/skills/release/`): it makes a `release/<plugin>-<ver>`
branch from `origin/main`, runs `prepare`, shows the diff, and opens the PR with the reviewer's own
`gh`. A different reviewer approves it (one approval, the ruleset's rule), and the merge triggers
`release-tag.yml`, which writes both tags and the Release as before.

**Why local:** a pull request opened by a workflow with `GITHUB_TOKEN` triggers no CI, so the
ruleset's required checks would never run on it, and the PR could never merge without a bypass.
Opened with the reviewer's credentials it runs CI like any PR. The ruleset's one bypass actor is the
repository admin role, in pull-request mode, kept for emergencies; releases never use it, and nothing
pushes to `main` directly.

**Why the branch must be up to date:** `check` compares a release PR with its merge base. A release
PR left open while a plugin PR with a fragment merges would still pass, and the tag would land on a
merge commit holding a change its CHANGELOG block does not list. The ruleset requires branches to be
up to date, so the release PR is updated first, the unconsumed fragment fails the check, and
`prepare` is run again. The `bootstrap/` stream is not a plugin and keeps its hand-made bump.

### 8. `tools/release/` is a copy in the internal plugin repo

The internal repo runs the same tool, minus the generator and `tool-versions.json` rules and with
its own heading shape. Neither repo imports the other, so it is a copy: **a change to one copy is
made to both**, like the two phi-detect copies in this repo.

### 9. Cross-marketplace dependencies are allowlisted by the dependent's marketplace

The internal staff marketplace sets `allowCrossMarketplaceDependenciesOn` to the public
marketplace and declares its dependencies in **both** the marketplace entry and `plugin.json`,
with the same values (a test keeps them equal; Claude Code does not check). Tested on Claude Code
2.1.346: the entry gives a clear refusal when a fresh install cannot resolve a dependency (finding
2), and only the `plugin.json` declaration makes an **update** of an existing install bring
dependencies it newly declares. An update that cannot resolve one installs anyway and the plugin
fails to load, with Claude Code naming the missing dependency; adding the public marketplace then
installs it. A thin read-only session check covers the cases where the plugin still loads (a
dependency missing or too old) and prints the direct `claude plugin install` lines. Internals of
that repo are not recorded here.

## Consequences

- A range with a ceiling on a public plugin, such as `~0.62.0`, resolves against a real tag.
- Contributors no longer touch `version` or `CHANGELOG.md`, and concurrent PRs to one plugin do not
  collide on the next version. The cost: a merge ships nothing until a reviewer runs `/release`,
  and a release now takes a second PR and a second approval.
- Merged changes stay dormant until released, as before (an unchanged `version` is skipped on
  update by every tool).
- Every release creates two tags; `bootstrap-v` is unchanged.
- The generator's `crossTool` is no longer visible in a plugin's own manifest; a reader finds it in
  `tools/gen-cross-tool/cross-tool.json`.
- The required status check for the old bump job is renamed ("Plugin change notes check"), and
  "Claude plugin validate --strict" is added; the ruleset has to list both before the first PR
  merges.
- Whether a claude.ai-synced marketplace honours the allowlist, `--v` ranges and plugin hooks is
  checked at onboarding, not here. The design targets git-based installs.

## Alternatives rejected

- **A single `--v` tag scheme** (see decision 1).
- **A GitHub App with a bypass actor** that opens and merges the release PR itself: it adds a
  credential and a standing bypass that every release would use, for a step a reviewer does in a minute.
- **Bump the version in the feature PR**, as before: the race for the next version and the
  rebase churn it causes are the reason for this change.
- **A workflow-opened release PR**: runs no CI (see decision 7).
