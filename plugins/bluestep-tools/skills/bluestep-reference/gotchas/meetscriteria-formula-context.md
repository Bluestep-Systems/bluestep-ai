---
description: "meetsCriteria() on a UNIT-SCOPED RecordQuery returns false in formula run context (on-demand/trigger) even for records that match — gate on the record's own form entries there; reserve meetsCriteria for endpoint/request contexts"
---

# `meetsCriteria()` on unit-scoped queries fails in formula run context

> A run on 2026-12 did not show this for a query with a **fixed run unit**: from an on-demand formula, `meetsCriteria()` gave the same answers as from an endpoint. A query with **no** fixed run unit was read as the unit of the record the formula ran for, and gave `false` for a record outside it. So check the query's run unit first: BlueStep Docs, BlueStep.js (BSJS) → Forms and queries, "Gate a merge report by a staff permission". Where this page and the Docs disagree, the Docs win. The report below stays until a trigger formula is also run.

## Symptom

In **formula run context** (an on-demand or trigger formula), `meetsCriteria()` on a
**unit-scoped** RecordQuery returns `false` for records that genuinely match the query
(verified 2026-08):

- calling `query.currentUnit(record.unit().id())` + `clearSearchAndSort()` first does not help in
  formula context (in a merge report, `currentUnit(user.record().unit())` — the signed-in user's own
  record — did fix a staff lookup that missed a record above the page's unit, as reported 2026-10; see
  [staff-query-permission-gating](../reference/staff-query-permission-gating.md));
- passing a record object vs. an id string makes no difference — both return `false`;
- the **same records iterate fine under the same query** when the code runs in endpoint context.

**Top-level / org-wide queries are unaffected** — their `meetsCriteria()` works in the same
formula context. The failure is specific to the unit-scoped + formula-run combination.

## Why this is dangerous

The false negative is **silent** — no error, no log, just a gate that never passes. In a live
incident, a cache-refresh formula gated its write on `query.meetsCriteria(curRecord)`; the gate
never passed in trigger context, so every tracked-field save silently wrote a null cache section,
corrupting **41.7% of the org's cached records** before the pattern was found.

## Rule

- **In formula run context, gate on the record's own form entries**, not on query membership:
  read the current-record import for the form(s) that define membership, and wrap the access in
  `try/catch` — a missing entry throws, which doubles as a guard against records still mid-creation.
- **Reserve `meetsCriteria()` for endpoint/request contexts** (as first reported; see the note at
  the top). The user-to-staff match (`meetsCriteria(id)`, then `optById(id)`) is in the BlueStep
  Docs, BlueStep.js (BSJS) → Forms and queries, "Gate a merge report by a staff permission".
  It does apply the query's search criteria, whatever its B.d.ts doc suggests (verified 2026-10 on a
  top-level query).

## Diagnostic that proves it

Log `query.meetsCriteria(recordObject)` and `query.meetsCriteria(idString)` side by side from real
save traffic. Both come back `false` in formula context while the same query iterates those records
normally in endpoint context — that contrast is the confirmation, and rules out a bad criteria set.
