---
description: "What the staff-permission gate still needs from the plugin — reusing a query with no fixed run unit (currentUnit on the signed-in user's own record), the browser side of the gate on a memo-JSON widget, and the authoring side: a permission/security query carries exactly one display column, the staff Full Name field, set at CREATE and resolved by name"
---

# Staff-permission gate: what the Docs do not have yet

> The gate itself (match the signed-in user to a staff record through a query, read one choice field, hand the page yes-or-no flags, fail closed), the fixed run unit the staff query needs (`unitKey`), how to test it and what it does not protect are in the BlueStep Docs, BlueStep.js (BSJS) → Forms and queries, "Gate a merge report by a staff permission". This page holds only what that page does not have yet. Where this page and the Docs disagree, the Docs win.

## Reusing a query with no fixed run unit

`get_view` does not show a query's run unit; read `unitKey` over GraphQL
([gql-in-a-tab.md](gql-in-a-tab.md) picks the route), and see the read-back table in
[../conventions/mcp-platform-authoring.md](../conventions/mcp-platform-authoring.md).

If you must reuse a query with no fixed run unit, point it at the unit of the signed-in user's own
record before the lookup — not the page's record:

```ts
// u: the signed-in user; none: your "no access" result; query: the staff query
const record = u.record();          // User.record(): the user's BaseRecord, or null (a super has none)
if (!record) return none;
query.currentUnit(record.unit());   // run the query where that record sits
if (!query.meetsCriteria(record.id())) return none;
const f = query.optById(record.id());
```

In a merge report this found a non-super user whose staff record sits above the page's unit, with
the same count a super gets (as reported 2026-10, not re-run here; not checked in endpoint context). A query with a fixed run unit is still the
better fix when one fits. For a formula, see
[gotchas/meetscriteria-formula-context.md](../gotchas/meetscriteria-formula-context.md): one report says `currentUnit` does not help there (not re-run).

What `meetsCriteria` and `optById` return for a record that fails the query's criteria was run in a
formula on a top-level query; it was not re-run from an endpoint or a merge report.

`user.primaryId()` is the id of the user's record, and falls back to the user's own id.

## Client enforcement on a memo-JSON widget

For a gate in front of a memo-JSON widget (BlueStep Docs, BlueStep.js (BSJS) → Merge reports, "Merge reports in a form") or
[multi entry in multi entry](multi-entry-in-multi-entry.md) widget:

- **ALWAYS hide the memo field row first**, in every branch — even when the whole table is hidden (the hidden JSON must never be visible).
- `!canView` → render nothing, never touch the memo.
- Gate the New Entry button on `canAdd`; the Actions column + edit/delete on `canEditDelete`.
- Wire `submitForm` hook + `syncToField()` **only when canAdd||canEditDelete** — Readers/No-Access never write to the memo (not even the canonicalization pass).

This gates the page only. The memo is a real field on the form, so a user with no access or read-only access could still see or change it through the form or the browser's tools unless that field's own view and edit permissions are locked (not run here).

## Authoring side — creating the permission query

**Every permission/security query carries EXACTLY ONE display column: the staff `Full Name` field.**
This is the shape of the pattern, not a stylistic preference — a permission query answers "is this user
in this set?", so one human-readable identifying column *is* the whole display. Give a new permission
query that one column and nothing else.

⚠️ **Resolve the field BY NAME (`Full Name`), never by a remembered id.** A topId is **per-org** —
copying one between orgs points the column at nothing (or at the wrong field). Look the form/field up
in the target org with the read-only discovery tools, then build the column from what came back:

```
displayColumns: [{ formId: "<staff form topId>", fieldId: "<Full Name field topId>", sortOrder: 1 }]
```

**Set it at CREATE.** Column edits on an existing view/query cannot be made through MCP at all — they
die on the AI-tools DELETE guard and can only be fixed by hand in the platform UI. Then **read the
created query back** with `get_view`: non-empty `displayFields`, the expected `recordTypes`, and
non-empty `searchComponents` unless the query filters by category only. `get_view` does **not** show
`mustHave`/`mustNotHaveCategories` or the run unit, so `get_view` alone cannot prove the query is
safe: read the categories with `inspector` (its `uses` entries), or over GraphQL when it cannot run or
a category is missing, and `unitKey` over GraphQL ([gql-in-a-tab.md](gql-in-a-tab.md)); if the
categories or the unit cannot be read, the query is not proven safe. A
permission query with no criteria **and** no category filter **fails open** — it admits everyone. Full
rules and quirks:
[../conventions/mcp-platform-authoring.md](../conventions/mcp-platform-authoring.md); the shape of
`displayColumns`: BlueStep Docs, Agent user manual → "Views and queries".
