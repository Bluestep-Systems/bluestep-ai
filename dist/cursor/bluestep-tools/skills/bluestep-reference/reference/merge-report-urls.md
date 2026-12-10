---
description: "What the BlueStep Docs do not have yet about merge report lookups: the RelateScript side (form.System.lookupMergeReport and lookupMergeReportScript, their result's viewURL, printURL, name, label, customProps, contentOnlyUrl) mapped to BSJS, and calling optApplicable* on an entry of another form; not run"
---

# Merge report lookups: the RelateScript side — what the Docs do not have yet

> This page holds only what the BlueStep Docs do not have yet: the RelateScript names and how they map to BSJS, and the lookup for a report whose primary form is another form. The BSJS side is in the BlueStep Docs, BlueStep.js (BSJS) → Merge reports, "Merge report URLs": `B.find.mergeReport` (number form and Fixed Id form) and its record-less `viewUrl()` ("No Record Selected"), the address of a report on one record (`_event=view`, `_id`, `_id2`), `entry.optApplicableBsJsMergeReport` and `optApplicableMergeReport` (the `BsJs` prefix names the target), the Primary Form rule and `applicableBsJsMergeReportResults(...).message`, `B.net.toFullyQualifiedUrl`, `contentOnlyUrl()` and `resolve()`, an entry link wrapped in `javascript:submitForm(...)` inside a form, and `mergeTagResult()` (deprecated, always `null`). Where this page and the Docs disagree, the Docs win.

Everything below is as reported and was not re-run: RelateScript callers need a legacy RelateScript
object on a test org, and none was run.

## RelateScript names

RelateScript has `form.System.lookupMergeReport("id","x")` and `lookupMergeReportScript("id","x")`,
each returning `{name, label, viewURL, printURL, customProps}`. BSJS splits this over two calls:
`entry.optApplicableBsJsMergeReport(...)` is the match of `lookupMergeReportScript` (a BSJS target),
and `entry.optApplicableMergeReport(...)` the match of `lookupMergeReport` (a RelateScript target).

| RelateScript | BSJS |
|---|---|
| `result.viewURL` | `viewUrl()` |
| `result.printURL` | `printUrl()` |
| `x.contentOnlyUrl` | `contentOnlyUrl()` |
| `result.name` | `displayName()` (or `id()` for the id) |
| `result.label` | `displayName()` |
| `result.customProps` | no enumerator: pass them as the lookup's name and value, or walk `altIds()` |

`name` and `label` mapped to one call looks like a guess; print the three on one report before
relying on it.

**`contentOnlyUrl` in RelateScript is not settled.** One plugin line called it a property in
RelateScript and a method in BSJS. Another (the RelateScript-caller note in
[merge-report-async-loading](merge-report-async-loading.md)) says a RelateScript caller's
`RelateMergeReport` has it neither as a property nor as a method, so it is BSJS only.

## A report whose primary form is another form

`optApplicable*` finds a report only when called on an entry of the report's primary form (the
Docs page above). For a sibling report whose primary form is not the current record's form, wire
that form on the script (BlueStep Docs, Agent user manual, "Wire a script") and call
`optApplicable*` on an entry of it, never on the current record's entry. Not run: the run behind
the Docs called no entry of another form.
