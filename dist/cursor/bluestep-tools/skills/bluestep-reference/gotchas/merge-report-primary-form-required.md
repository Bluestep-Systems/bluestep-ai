---
description: "What the BlueStep Docs do not have yet about a merge report with no Primary Form, seen from a RelateScript field template: System.lookupMergeReportScript(key, value) finds nothing and the field that embeds the report draws [no data]; as reported, not re-run"
---

# A merge report with no Primary Form, from RelateScript — what the Docs do not have yet

> This page holds only what the BlueStep Docs do not have yet: the RelateScript side of a lookup that finds nothing. The BSJS side is in the BlueStep Docs, BlueStep.js (BSJS) → Merge reports, "Merge report URLs", section "The report needs that form as its primary form": `entry.optApplicableBsJsMergeReport(name, value)` is empty, with no error, unless the calling entry's form is the report's **Primary Form**, even when the custom property is set; `applicableBsJsMergeReportResults(name, value).message` names the cause; set the form in the list **Primary Form**, in step 3, **Usage**, of the report's wizard, under **Advanced Usage Options**. The GraphQL name of that setting is on "Edit entries from a merge report" in the same folder. Where this page and the Docs disagree, the Docs win.

Everything below is as reported 2026-08, not re-run here: no RelateScript field template was run.

- From a field template in RelateScript, a BSJS merge report is looked up with
  `System.lookupMergeReportScript(key, value)` (the `Script` suffix names a BSJS target; plain
  `lookupMergeReport` finds a RelateScript report). With no Primary Form on the report it finds
  nothing.
- The field that embeds the report then draws `[no data]`.

The RelateScript names and their BSJS match: [merge-report-urls](../reference/merge-report-urls.md).
