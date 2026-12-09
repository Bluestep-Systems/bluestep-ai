---
description: "What the BlueStep Docs do not have yet about a Relate query over a multi-entry form made with the `view` tool: a healthy-looking view that returns totalSize 0, recordTypes must be the record's BASE type (relateForm can return a category), an update that leaves maxRows out keeps the cap, and the recipe for a List view that reads entries across records"
---

# Relate query over a multi-entry form — what the Docs do not have yet

> This page holds only what the BlueStep Docs do not have yet: the symptom, the `recordTypes` trap, `maxRows` on an update, and the recipe for a read across records. The rest is in the BlueStep Docs, Agent user manual → "Views and queries": `maxRows: 0` means no rows and `-1` no cap, finding a view with `list_views` (by `formId`, or by `search`; at most 100 with no `formId`), the two kinds of view (`List`, `EntityList`), running one with `relateQuery` (`filter` and `sort` are lists, sort directions such as `ASCENDING_NULLS_LAST`), and a multi-entry view that answers a bare `INTERNAL` server error until you pass `record:`. Where this page and the Docs disagree, the Docs win.

None of the points below has a date in this page's history, and none was re-run here.

## What you see

Creating a Relate query (DB view) over a multi-entry form via the MCP `view` tool and reading it
with a GraphQL `relateQuery(...)` fails in ways that look like a platform limitation rather
than a config mistake — a healthy-looking view (columns come back correctly) that returns
`totalSize: 0` against a form that holds entries, or a bare server error.

## The causes the Docs do not have

1. **A cap left in place.** On an update, leaving `maxRows` out keeps the existing cap; send `-1`
   to remove one.
2. **`recordTypes` is required, and it must be the record's BASE type — not the category the form
   reports.** `relateForm { recordTypes }` can return a *category*; the query needs the base record
   type of the records holding the entries. Wrong value or omitted → zero rows.

To check either one on a view you hold the id of, read it with `get_view`: when you hold an id,
`get_view` is the check.

## The recipe for a read across records

For entries **across records**, use a `List` view, which yields one row per entry and honors
`count`. Create it with the `view` tool: `viewType: "List"`, `maxRows: -1`,
`recordTypes: [<base record type topId>]`, plus display columns. Then read it with `relateQuery`
as the Docs page shows.
