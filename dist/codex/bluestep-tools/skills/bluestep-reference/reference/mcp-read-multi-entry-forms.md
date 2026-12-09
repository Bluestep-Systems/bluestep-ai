---
description: "What the BlueStep Docs do not have yet about reading a multi-entry form's entries over GraphQL: always pass a limit to formRows, its row selection (data(fields:), leave xml out), formRows takes no filter or sort, fieldData is one field of one entry (batch with aliases), create a List query when none covers a read across records, and get_option_list takes listId"
---

# Reading multi-entry form entries

> This page holds only what the BlueStep Docs do not have yet: the row selection for `formRows`, `fieldData`, and a few rules for picking a read. Which read to use (`formRows` for one record's entries, paged with `limit` and `offset`; `formEntries` and `relateQuery`, which both take `filter` and `sort`; a multi-entry view read with `record:`) is in the BlueStep Docs, Agent user manual → "GraphQL" and "Views and queries". Where this page and the Docs disagree, the Docs win.

There are several ways to read the entries of a multi-entry form, and finding the right one by trial
costs many calls. All of them are GraphQL, run from a signed-in tab
([gql-in-a-tab.md](gql-in-a-tab.md)).

## `formRows`

- Always pass a `limit`: a read of every row timed out on a very large form.
- Ask for values with
  `rows { ... on FormRow { topId data(fields: [<field topIds>]) { field { topId } valueAsString } } }`
  (run 2026-12-09 on a test form).
- The row's `xml` is a heavy blob (about 1,400 characters for a three-field entry in that run), so
  leave it out.
- It takes no filter and no sort (its arguments are `id`, `recordId`, `limit` and `offset`).

## `fieldData`

`fieldData(field, formEntry)` reads one field of one entry per call. For more than a couple of
reads, **batch via GraphQL query aliases** (one request, many `fieldData` selections).

## A read across records

If no stored query covers a cross-record read, **create one** (a `List` view; the create rules are
in the Docs page "Views and queries" and in
[relate query over mefr](../gotchas/relate-query-over-mefr.md)).

## Argument-name gotcha

- `get_option_list` takes **`listId`** (not `optionListId`).
