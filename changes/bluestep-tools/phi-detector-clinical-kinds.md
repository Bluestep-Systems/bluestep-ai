---
level: minor
section: Changed
---
- **The git client-data check finds more kinds.** `/b6p-setup` refreshes a project's
  `scripts/hooks/` phi-guard files (marker 2). They now also report phone numbers written with
  single spaces, SSNs written `NNN-NN-NNNN`, and, only next to their label, a date of birth, a
  medical record number, a prescription number, a member / subscriber / policy id, 9 SSN digits
  and an NPI. A bare date or id never counts. Test data that only looks real takes `phi-ok` on the
  line, as before. The `bluestep-reference` page `conventions/client-data.md` describes the new
  kinds and the phi-guard plugin's new shell-write check.
