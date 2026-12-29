---
name: release
description: Turn the pending changelog fragments under changes/<plugin>/ into a release PR (version bump, CHANGELOG entry, fragments deleted), then verify the tags after the merge. Use when a reviewer (a code owner) wants to ship one or more plugins from this repo, or on request ("release bluestep-tools", "cut a release").
---

# /release — Release plugins from pending fragments

A release **is** a `version` bump in `plugins/<name>/.claude-plugin/plugin.json` merged to `main`.
Contributors add fragments (`changes/README.md`); this skill turns them into the release PR.
`tools/release/release.mjs` does the bump, the `CHANGELOG.md` block and the fragment deletion. The
`bootstrap/` stream is not covered here: it still bumps `bootstrap/version.json` by hand.

Never push a tag by hand, never `--force`, never `claude plugin tag` (CI writes both tags).

## Steps

1. **Preconditions.** `git status --short` must be clean (stop and say so if not), then
   `git fetch origin --tags`. List the plugins with pending fragments (`ls changes/*/`, ignoring
   `changes/README.md`; read each fragment's `level`) and show them to the reviewer. If the
   reviewer named plugins, confirm them against the list; otherwise let them pick one or several.
   Stop if none have fragments on `origin/main`.
2. **Branch** from `origin/main`: `git switch -c release/wip origin/main`. After `prepare` prints
   the versions, rename it: `git branch -m release/<plugin>-<ver>` (several plugins:
   `release/<YYYY-MM-DD>-<n>`).
3. **Prepare:** `node tools/release/release.mjs prepare <plugin>…`. It bumps each version by the
   highest fragment level (`major` moves the minor while 0.x), writes the `CHANGELOG.md` block,
   deletes the fragments and prints each new version. Then:
   - `npm run gen` (the version reaches `dist/` and the generated marketplaces for crossTool plugins);
   - `npm run gen:check`;
   - only if the release adds or drops a skill, update the plugin's `description` in its
     `plugin.json` and in `.claude-plugin/marketplace.json`, then `npm run gen` again.
4. **Prove it reads as a release.** Commit locally (`release(<plugin>): <ver>`), then run
   `node tools/release/release.mjs check --base origin/main --head HEAD`. It needs the tags from
   origin (it runs `git ls-remote --tags origin`), so be online. Fix and amend until it passes.
   Leave the entries in the `CHANGELOG.md` block as `prepare` wrote them: the check looks for each
   deleted fragment's text under the new version's heading. To reword one, change its fragment in
   a PR of its own first.
5. **Show and confirm.** Show `git diff origin/main --stat` and the CHANGELOG blocks. Ask the
   reviewer for a yes. Only then `git push -u origin HEAD` and
   `gh pr create --base main` with a title `release(<plugin>): <ver>` and a body that lists each
   plugin's new version and pastes its CHANGELOG block. Then ask a different reviewer to approve:
   the author cannot approve their own PR.
6. **If `main` moves before the merge.** The ruleset requires the branch to be up to date, so a
   release PR behind `main` cannot merge until it is updated. When a plugin PR with a fragment
   merged meanwhile, the updated branch fails `plugin-change-notes` (the fragment is not consumed):
   close that PR, delete its branch and run `/release` again from step 1. Do not just delete the
   fragment (the check fails: its entry is not in the changelog) and do not run `prepare` again on
   the same branch (it bumps the version a second time).

## Why the PR is opened locally

A PR opened by a workflow with `GITHUB_TOKEN` triggers no CI, so the ruleset's required checks
would never run on it. Opening it with the reviewer's own `gh` keeps CI and needs no bypass actor.

## After the merge

`.github/workflows/release-tag.yml` runs on `main` and writes, per plugin, `<name>-v<ver>` (with
its GitHub Release) and `<name>--v<ver>` (no Release; the tag dependencies resolve on). Check:

- `git ls-remote --tags origin '<name>-v<ver>' '<name>--v<ver>'`: both exist and the peeled
  (`^{}`) lines show the merge commit;
- `gh release view <name>-v<ver>` shows the Release, and `gh release list` shows "Latest" is still
  a bluestep-tools release.

If the job failed, re-run the `release-tag` workflow run from the Actions tab or with
`gh run rerun <id>`; it is idempotent. Do not push tags by hand, do not use `--force`.

## Optional: verify from a scratch profile

Not from this checkout and not on your own install. With `CLAUDE_CONFIG_DIR` set to an empty temp
folder: `claude plugin marketplace add Bluestep-Systems/bluestep-ai`, then
`claude plugin install <name>@bluestep --scope user`, and check
`$CLAUDE_CONFIG_DIR/plugins/cache/bluestep/<name>/` ends in the new version and carries the new
files.
