# Changelog fragments

A pull request that changes a plugin adds a **fragment** here: one small Markdown file per change,
at `changes/<plugin>/<slug>.md`. Fragments live outside `plugins/`, so they never ship. A reviewer
turns the fragments into a release later (`/release <plugin>`), which bumps the version, writes the
`CHANGELOG.md` entry from them and deletes them. CI (`tools/release/release.mjs check`) fails a PR
that changes a plugin without one.

```markdown
---
level: minor        # patch | minor | major
section: Changed    # Added | Changed | Fixed | Removed
---
- **Bold lead sentence.** The entry, written as it should read in CHANGELOG.md.
```

- `<plugin>` is the folder name under `plugins/`, e.g. `changes/bluestep-tools/stop-hook-fix.md`.
- `level` is how big the change is for users. The release takes the highest level among its
  fragments. While a plugin is `0.x`, `major` moves the minor version.
- `section` is the `### …` heading the entry goes under. Entries are copied verbatim, in the order
  Added, Changed, Fixed, Removed.
- The text is the entry as it should read in the changelog, so write it for the user, not for the
  reviewer.
- A change that needs no release, such as a comment typo, still gets a `patch` fragment ("internal
  tidy-up"). There is no opt-out.
- Only a release removes a fragment outright. A PR that deletes one without releasing its plugin
  fails, unless it moves or renames the file with its entry unchanged, or adds an entry of its
  own for the same plugin in its place; those pass with a warning the reviewer checks. To reword
  a pending entry, edit the file in place (also a warning). Do it before the release: the release
  PR must carry each fragment's text as written under the new version's heading, so an entry
  cannot be reworded there.
- A fragment you moved or renamed is not your PR's entry. If the PR changes a plugin, it still
  needs a new fragment for it, with its own text.
- To revert a change that has not been released, delete its fragment and add one that says what
  is left for users (a `patch` "internal tidy-up" entry when nothing is).
- This file is not a fragment.

A PR that changes `tools/gen-cross-tool/**` needs a fragment for every plugin that ships to Cursor
and Codex (`tools/gen-cross-tool/cross-tool.json`). A plugin's own `CHANGELOG.md` alone needs none.
