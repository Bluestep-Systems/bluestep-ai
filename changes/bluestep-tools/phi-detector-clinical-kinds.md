---
level: minor
section: Changed
---
- **The git client-data check finds more kinds.** `/b6p-setup` refreshes a project's
  `scripts/hooks/` phi-guard files (marker 2). They now also report SSNs written `NNN-NN-NNNN`,
  E.164 phone numbers (`+1` and ten digits, or another country code), phone numbers written
  with single spaces right after a word like "phone" or "call", and, only next to their label, a
  date of birth, a medical record number, a prescription number, a policy id, a member or
  subscriber id near a clinical word, 9 SSN digits and an NPI. A label may end a camelCase field
  name (`patientDob`) and sit in the table cell next to its value. A bare date or id never
  counts. Test data that only looks real takes `phi-ok` on the line, as before. The
  `bluestep-reference` page `conventions/client-data.md` describes the new kinds and the
  phi-guard plugin's new shell-write check.
