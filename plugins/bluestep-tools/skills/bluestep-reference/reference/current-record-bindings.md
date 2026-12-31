---
description: "The gateway-tool side of a multi-entry form's two current-record bindings — finding the built-in [all entries] view with list_views, which script types get [current entry] and how Primary Form is set, reading an entry's id through a query, and what a custom MEFR can do"
---

# Current-record bindings on a multi-entry form: the tool side

> What the two bindings are (`[all entries]`, a collection, and `[current entry]`, a single entry), what the built-in view holds, how both behave in one save formula, and the three reasons to build a custom MEFR are in the BlueStep Docs, BlueStep.js (BSJS) → Forms and queries, "Pick all entries or the current entry". This page holds only what that page does not have yet: wiring with the gateway tools, and a few points not yet run. Where this page and the Docs disagree, the Docs win.

## Finding and wiring the built-in [all entries] view

How to wire a multi-entry form into a script is in the BlueStep Docs, Agent user manual →
"Wire a script": pass the form's multi-entry view to `script_forms` as `formOrReportId`, not
the form's own id (a form passed by its id is left out of the script's types, unless it is the
script's Primary Form: see "Setting the Primary Form with the tools" below), and never pass the view
to `script_queries`. Read that page for the call, `groupId`, and the check with
`get_script_declarations`.

What that page does not have yet:

- The built-in view is the `list_views(formId)` entry with `queryType: EntityList` and a
  **null `displayName`**. Confirm with `get_view` that its `primaryForm` matches the form and
  `maxRows` is `-1`.
- A multi-entry form wired by its form id is still in the script's types when it is also the
  query's primary form.

## Which binding to pick, and reading an entry's id

Where `[current entry]` is available it is almost always the right choice — binding
`[all entries]` instead forces an `optCurrent()`-style narrowing step by hand that the
platform would otherwise do for you.

Reading an entry's id takes one more hop through a query than through a current-record import
(reported 2026-09 from production, not re-run here). A current-record import declares a bare
`FormEntry`, so the id is `settings.id()`. A query-scoped import needs
`record.forms.settings.entry().id()`.

## Which script types get [current entry]

Any component whose **primary form is a multi-entry form** — not just post-save formulas.
That includes merge reports, and formulas of every non-scheduled type: `PRE_EDIT`,
`PRE_SAVE`, `POST_SAVE`, `PRE_DELETE`, `ON_DEMAND`. Only the scheduled types
(`SCHEDULED_QUERY`, `SCHEDULED_ALL_RELATE`) are excluded — they have no primary form at all.
(Pre-save and post-save formulas are the two that were run; see the Docs page above.)

Setting the Primary Form with the tools:

- **Formulas** — `create_script` accepts `primaryFormId` (requires an explicit
  non-scheduled `formulaType`), so the binding is available immediately at creation — unless the
  formula can reach the form only through a record category: then `create_script` refuses it and
  creates nothing (verified 2026-11). See "Known authoring quirks" → Scripts in
  [mcp-platform-authoring.md](../conventions/mcp-platform-authoring.md) for the order to use.
- **Merge reports** — `primaryFormId` is FORMULA-only; a merge report's Primary Form has to
  be set in the platform UI, or over GraphQL (`primaryForm` — see "Merge Report settings" in
  [mcp-platform-authoring.md](../conventions/mcp-platform-authoring.md)). Then `script_forms` ADD
  with the form's own id and no `groupId` gives the `[current entry]` binding. It took the `FID` id
  and the numeric id, alone and in one call with other forms (run 2026-12-30 on new test reports).
  Before the ADD:
  - **The report must reach the form.** `list_applicable_forms` with the script's id lists the forms
    it can reach. Out of reach, the Primary Form is still accepted, and the ADD answers
    `formsAdded: 0` with no error and adds nothing. (A form that is already there answers 0 too, so
    read the declarations.)
  - **On a new report**, add the form's record type and, when the form belongs only to a category,
    require that category with `set_category_requirement` (`MUST_HAVE`). Then send the same ADD again.
  - **On a report already in use, stop and ask first** (from the platform's code, not run). A required
    category hides the report on every record without it, and a first record type hides it on records
    of other types. A second record type leaves only the forms both types share, and a wired form that
    falls out of reach is deleted at the script's next save, which the `script_forms` ADD is. So read
    `list_form_dependencies` before the change and `list_applicable_forms` after it. If a wired form
    is no longer listed, take the change back before any other write.
  - **Leave `writable` out, on every form of a merge report.** With `writable: true` the whole call
    fails with "An unexpected server error occurred" and adds none of its forms, `useForEditing` on
    or off. The organization log has the reason: "Merge-Report formulas may not modify Relate data."

  Read `get_script_declarations` after it: the form is there as `FormEntry_CurrentRecord_<formulaId>`.
  If it is missing though the answer counted it (reported 2026-12 from one live report, not seen in
  the run above), hand the step to the user: add the form on the report's setup page.

`list_views` surfaces only the `[all entries]` EntityList. Tool output alone never reveals
that `[current entry]` exists for a given component — check the component's Primary Form
setting instead.

## What a custom MEFR can do

A custom MEFR can sort on multiple fields and display connected merge reports instead of raw
fields — but only if configured that way (not run here).

A custom MEFR adds schema with **no MCP inverse** — removal is UI-only.

## See also

- [gotchas/relate-query-over-mefr.md](../gotchas/relate-query-over-mefr.md) — reading entry
  data through a query (a different job from wiring a script import).
