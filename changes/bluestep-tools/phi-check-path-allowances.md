---
level: minor
section: Added
---
- **The git client-data check honours `path:<glob>` lines in `.phi-allow`.** Files they cover
  (made-up test data the team agreed to, such as `path:tests/fixtures/`) are left out of
  `pre-commit`, `pre-push`, `phi-check.sh --all` and the optional model review, by the same rules
  as the phi-guard plugin's write-time check. Entries that are absolute, contain `..` or match
  everything are ignored with a warning. `conventions/client-data.md` describes the line and its
  cost: nothing under it is checked.
