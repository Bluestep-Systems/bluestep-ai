---
level: patch
section: Changed
---
- **`reference/git-site-spa.md` keeps only the mounted bundle.** Three deploy details were run on a
  test organization on 2026-12-14, and the Docs were right on each: a BlueStep Git repository works
  as Repository URL (`forge:<name>`, not only github.com); the status line shows `PENDING @`
  while a deploy runs and `FAILED @` with the error when it fails; and a commit a force-push left
  on no branch still deploys by its SHA, so the Agent user manual's force-pushed deploy branch is
  fine. The plugin's three lines that said otherwise are gone. "Set up a GitSite" in the
  [Docs](https://gateway.bluestep.net/support/docs) now names `PENDING`, `FAILED` and the
  "Not an accepted repo URL" error.
