---
description: "What the BlueStep Docs do not have yet about loading a merge report from a RelateScript caller: a RelateMergeReport has no contentOnlyUrl property or method (an unresolved [out], or a refused save), so from a Relate field template use inline .resolve() and hand the entry id from the server; as reported, not re-run"
---

# Loading a merge report from RelateScript — what the Docs do not have yet

> This page holds only what the BlueStep Docs do not have yet: the RelateScript caller. The rest is in the BlueStep Docs, BlueStep.js (BSJS) → Merge reports, "Load a merge report after the page": the **Asynchronous Loading** box (step 3, **Usage**, **Advanced Usage Options**; `async` in GraphQL), what the page holds before the load (the `index.html` text and the client script stay, only the `B.out` text is fetched from `/mr` at the page's `load`), what the client script finds (nothing at run, at `DOMContentLoaded` or at `load`: put that code in a script inside `B.out`), a parent with child reports, a report inside a form, and a child brought in with `<b-include>`. A report's `contentOnlyUrl()` and `resolve()` in BSJS are on "Merge report URLs" in the same folder. Where this page and the Docs disagree, the Docs win.

Everything below is as reported 2026-08, not re-run here: no RelateScript caller was run.

- **`contentOnlyUrl` is BSJS only.** A RelateScript caller's `RelateMergeReport` has no
  `.contentOnlyUrl` property (it shows as an unresolved `[out]`) and no `.contentOnlyUrl()` method
  (the save is refused with "Cannot find method with matching name and arguments for
  RelateMergeReport data type"). So a RelateScript caller cannot build a `<b-include>` from it.
  One older plugin line said the opposite (a property in RelateScript); see
  [merge-report-urls](merge-report-urls.md).
- **From a Relate field template**, draw the report inline with `.resolve()`, and hand the
  entry's id to the client script from the server code (BlueStep Docs, Merge reports, "The static
  bundle", sections "The entry's id in server code" and "Pass data from the server to the client
  script").

The `<b-include>` recipe with `run-scripts="true"` (each section loads on its own) is in the
BlueStep Docs, Merge reports, "Load a fragment with b-include", section "Load the sections of a
merge report one by one".
