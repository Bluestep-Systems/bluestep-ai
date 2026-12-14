---
level: minor
section: Added
---
- **`.phi-allow` takes `path:<glob>` lines for files that hold made-up test data.** A fixture or
  seed folder with invented but realistic values no longer needs `phi-ok` on every line:
  `path:tests/fixtures/` (a trailing `/` is the folder and everything in it), `path:db/seed-*.sql`,
  `path:**/*.fixture.json`. Globs are relative to the project root; `*` stays within one folder
  name, `**` crosses folders. An absolute glob, one with `..`, or one that matches everything
  (`**`, `**/*`) is ignored with a warning, and a `*` line keeps its old meaning. Nothing is
  allowed by default: a path line is a hole the team agrees to, committed and reviewed. The hook
  (Edit, Write, MultiEdit and the Bash write check) and the git checks decide through the same
  code in the detector, so they always agree.
