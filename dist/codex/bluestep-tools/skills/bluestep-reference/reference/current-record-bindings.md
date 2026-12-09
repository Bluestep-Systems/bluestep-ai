---
description: "The gateway-tool side of a multi-entry form's two current-record bindings — finding the built-in [all entries] view with list_views, which script types get [current entry] and how Primary Form is set, reading an entry's id through a query, and what a custom MEFR can do"
---

# Current-record bindings on a multi-entry form: the tool side

> What the two bindings are (`[all entries]`, a collection, and `[current entry]`, a single entry), what the built-in view holds, how both behave in one save formula, and the three reasons to build a custom MEFR are in the BlueStep Docs, BlueStep.js (BSJS) → Forms and queries, "Pick all entries or the current entry". This page holds only what that page does not have yet: wiring with the gateway tools, and a few points not yet run. Where this page and the Docs disagree, the Docs win.

## Finding and wiring the built-in [all entries] view

Every multi-entry form has a built-in `[all entries]` MEFR (an unnamed EntityList view). Wiring a
multi-entry form into a script can pass this built-in view's topId to
`script_queries`/`script_forms` directly.

To find it: call `list_views(formId)` and look for the `queryType: EntityList` entry with a
**null `displayName`**. Confirm with `get_view` that its `primaryForm` matches the form and
`maxRows` is `-1`.

A multi-entry form wired by its FORM topId instead (rather than this view's topId) is
excluded from the script's typedoc unless it is also the query's primary form.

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
  creates nothing (verified 2026-11). See the Primary Form bullet in
  [conventions/formula-patterns.md](../conventions/formula-patterns.md) for the order to use.
- **Merge reports** — `primaryFormId` is FORMULA-only; a merge report's Primary Form has to
  be set in the platform UI, or over GraphQL (`primaryForm` — see "Merge Report settings" in
  [mcp-platform-authoring.md](../conventions/mcp-platform-authoring.md)), before its
  `[current entry]` binding exists. Same sequencing trap, one script type later.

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
