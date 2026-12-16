---
level: minor
section: Changed
---
- **A component reaches data only through its host, and the build stops one that does not.** Rule
  R-16 no longer offers `/gql` as a second path: a component never sends its own GraphQL. The
  host recipes are in the [BlueStep Docs](https://gateway.bluestep.net/support/docs), section
  *Building › BlueStep One components*, and the reference opens with *Host recipes*, which also
  names the one way to report a host gap. New gate 3c (`tools/direct-gql.mjs`) lists each direct
  call by file and line, and a new push guard hook runs the same check on a `git push` or
  `b6p component build | publish` aimed at a component repo. A call that waits on a reported gap
  passes with a dated row in the README's *Direct calls* table; a repo with many can start from a
  baseline that lasts 60 days. Build and publish now run through `b6p component build | status |
  publish` (b6p 1.9.0 or later), so the tab guard asks before every mutation, a build or publish
  included. Gate 3b counts host writes only. The `gql-reads`, `gql-writes-and-saves` and
  `formulas-save-order` gotcha files are removed; what still held is a host recipe or a labelled
  probe. If a repo stops at gate 3c, move the calls to the host, or add a row or a baseline.
