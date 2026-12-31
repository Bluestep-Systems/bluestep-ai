---
level: patch
section: Fixed
---
- **The change log no longer misses `b6p-legacy` publishes.** In a project with change propagation, the
  hook that writes `.bluestep/changes.jsonl` now also sees `b6p-legacy`, `b6p` called by its full path,
  and a push inside `bash -c`. Several pushes in one command get one entry each, and a failed push is
  no longer logged with the result of the next one: when the hook cannot tell which result belongs to
  which push, it logs nothing. `/b6p-push` now runs each push as one plain
  command, because the hook reads the result from the command's output, and the close-out names any
  push of the session that the log lacks and adds it.
