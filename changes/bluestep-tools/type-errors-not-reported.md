---
level: patch
section: Fixed
---
- **`/b6p-push` and `reference/server-side-compile.md` no longer say a type error is a warning.**
  Run again on a test organization on 2026-12-14 with b6p 1.9.0: the platform's build reports no
  plain type error, in `scripts/` or in a merge report's `static/`, with or without
  `--fail-on-type-errors`. It reports an import it cannot find (TS2307) as a warning, and the
  flag fails the push on that. The b6p user manual's "Scripts" page and the Agent user manual now
  say the same in the [Docs](https://gateway.bluestep.net/support/docs).
