---
description: "What the BlueStep Docs do not have yet about a legacy merge report's RelateScript: the <img bsid> data markers in its Report Content (formula:NAME, a field's value, an editable field, a status image, a nested report, pagelet), their title attribute, and one marker or many; as reported, not re-run"
---

# Data markers in a legacy merge report — what the Docs do not have yet

> This page holds only what the BlueStep Docs do not have yet: the data markers inside a legacy merge report's content. The rest is in the BlueStep Docs, BlueStep.js (BSJS) → Formulas, "Read and review legacy RelateScript": `get_script` and `read_script_draft` read BSJS scripts only and answer `An unexpected server error occurred.` on a legacy formula or merge report (read that as "this is legacy RelateScript", not as missing or broken, and do not try other script readers); the three ways to read the code (ask the person to paste it; on the screen, **Relate → Admin → Formulas**, **Next** twice, and leave without **Save**; over GraphQL from a signed-in tab, `remoteObject(id) { xml }`); a legacy merge report's own wizard with its **Report Content** step (**Relate → Admin → Merge Reports**); and the `inspector` tool for what an object depends on. Where this page and the Docs disagree, the Docs win.

Everything below is as reported 2026-09 from a customer org, not re-run here: on a test report no
data marker could be inserted from the browser pane.

- **Where the code lives.** The report's RelateScript sits in its **merge content** as
  `<img bsid="...">` markers. These are not Formula objects: they never show in Relate Structure →
  Formulas, the formula wizard does not apply, and `b6p script pull` cannot fetch them (they are
  not a BSJS script).
- **Read the merge content first.** On the **Report Content** step, read `textarea[name=content]`
  to get the list of markers before anything else. The shape varies a lot: one marker can carry the
  whole report (`formula:out` and `formula:htmlOut` are common), or the content can be full HTML
  with a dozen named formulas doing the work. Do not assume the one-marker shape.
- **Marker vocabulary** (the `bsid` attribute):

  | `bsid` | Meaning |
  |---|---|
  | `formula:NAME` | a RelateScript formula on the report; `NAME` is arbitrary |
  | `<fieldId>` | Field Value (renders the value) |
  | `<fieldId>:F` | Field Edit (an editable field) |
  | `<fieldId>:I` | Field Status / merge tag |
  | `<mergeReportId>` | a **nested** merge report — open it too, it can hold more RelateScript |
  | `pagelet` | a placeholder on custom pages; the `_pageName=` sits in the text next to it |

  Each marker's `title` attribute names its type and owning form (`Field Edit: <field> / Form:
  <form>`). Read that instead of decoding ids.

When you extend a RelateScript formula instead of porting it, it needs no per-field imports — see
"RelateScript formulas need no per-field imports" in
[reference/import-scope.md](../reference/import-scope.md) (as reported, not re-run).
