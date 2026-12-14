---
level: patch
section: Fixed
---
- **`public-facing-api.md` and `reference/csv-parsing.md` no longer say every document read needs
  Run as Super User.** Run on a test organization on 2026-12-14: from an endpoint with Run as
  Super User off, a user who is not a super user read a document in a Shared-Files folder with all
  four content calls when they had Reader on the folder. The older report of a `!isSuperUser` throw
  stays, marked as reported. The [Docs](https://gateway.bluestep.net/support/docs) page "Documents
  and CSV" has the run.
