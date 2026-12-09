---
description: "What the BlueStep Docs do not have yet about creating units, records and form rows over GraphQL: the user's yes before each mutation and a separate yes for a unit delete, the deleteUnit signature, organizationEmail being required, fieldValues passed as a variable, and the older-release note (units and records as a UI hand-back)"
---

# Units, records and form rows

> This page holds only what the BlueStep Docs do not have yet: the yes each mutation needs, the `deleteUnit` signature, two small rules for the mutations, and a note for an org on the older tool set. The mutations themselves are in the BlueStep Docs, Agent user manual: "Build a data model" (`createUnit` and its inputs, listing sub-units with `children`, `deleteUnit` with `dryRun: true` and the counts it answers) and "GraphQL" (`createRecord` with a base record type and `parents`, `createFormRow` with `fieldValues` keyed by field id and a record id variable typed `TopId!`, a bad value refusing the whole entry, `deleteRemoteObject` to delete an entry). Where this page and the Docs disagree, the Docs win.

## Every mutation is a platform write

No gateway tool creates a unit, a record or a form row, so they go through GraphQL from a signed-in
tab ([gql-in-a-tab.md](gql-in-a-tab.md)). Each one is a platform write: echo it and get the
user's yes first, as for any other op in
[conventions/mcp-platform-authoring.md](../conventions/mcp-platform-authoring.md) (step 5).

## Units

- `organizationEmail` is required on `createUnit` (non-null in the schema).
- Records can be created in the new unit (verified 2026-11).
- **Deleting a unit is destructive.** The signature is
  `deleteUnit(unitId, dryRun, moveContentsTo, expectedVersion)`; `dryRun` defaults to `false`. Run
  it with `dryRun: true` first, show the user the counts it returns, and run the real delete only
  on a separate, explicit yes.

## Form rows

Pass `fieldValues` as a variable (a JSON literal in the query text is a syntax error).

## An org on the older tool set

`list_org_tools(org)` shows which tool set an org serves: the newer one has `batch_fields`,
`option_list` and `read_log`. On an org on the **older** one, treat units and records as a **UI
hand-back**. There, in 2026-08, `createUnit` made units that could not hold records and could not be
deleted except in the UI, and `createRecord` failed with an opaque `INTERNAL`. Whether any org still
serves the older set was not checked here.
