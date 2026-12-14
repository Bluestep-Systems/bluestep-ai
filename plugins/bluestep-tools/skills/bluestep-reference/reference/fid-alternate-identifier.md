---
description: "How a component ACQUIRES the stable name code resolves it by: the FID=<name> alternate identifier (formulas/reports/queries), the field's dedicated Formula ID property, and the ON_DEMAND Identifier — three different mechanisms; which one resolves what"
---

# `FID=<name>` and friends — how a component gets its code-facing name

The runtime docs consume FIDs everywhere — `entry.fields.<name>`, the bare query variable, the
`__FID_<name>` id encoding, `runFormula("<name>")` — but a component only answers to a name it was
**given**. There are **three different naming mechanisms**, and they are not interchangeable.

## The taxonomy — which mechanism resolves what

| Mechanism | Set where | Resolves |
| --- | --- | --- |
| **`FID=<name>` alternate identifier** — a key/value entry (key `FID`) in the object's alternate-identifier / custom-lookup list | platform UI (the object's Alt IDs / custom lookup properties), or the MCP `altIds` param | name-addressability of **formulas, merge reports, and queries**: the `__FID_<name>` full-id encoding, `B.find.mergeReport("…__FID_<name>")`, `optApplicable*("FID", "<name>")` custom-prop lookups (args = alt-id key, value), `.altIds()` walks — and observed live making `runFormula("<name>")` resolve (2026-08) |
| **Field `formulaId`** — a dedicated "Formula ID" property on **fields** | field CREATE (or a repair UPDATE) — the `formulaId` param on the MCP `batch_fields` tool (`field` on an older-release org) | the field's **property key in the generated BSJS declarations** (`entry.fields.<name>`, `readonly <name>:` in `declarations/`) |
| **ON_DEMAND `Identifier`** (`uniqueId`) — a required, plain single-value text field on ON_DEMAND formulas | `onDemandIdentifier` on `create_script` / `update_script` (unique across the org, at most 100 characters), or the platform UI ("Edit Formula Options") | the platform's documented key for **scheduling** the on-demand formula from other code; the tool describes it as the string `runFormula("...")` resolves |

Three consequences of "three different things":

- An `altIds` `FID=` entry on a **field** does **not** set `formulaId` — the field stays out of the
  declarations (no `formulaId`) and the tool warns about it. (verified 2026-08 — see the quirks in
  [conventions/mcp-platform-authoring.md](../conventions/mcp-platform-authoring.md))
- **Before any `batch_fields` UPDATE that sets `formulaId`, confirm the field has none.**
  `list_applicable_fields` lists only the fields that have a `formulaId`, with its value — a field
  missing from that list has none. `describe_form` and `get_form` do not return it. Only on a field
  with none is the UPDATE safe: it adds a name where there was none. If the field already has one,
  stop — do not UPDATE it. The UPDATE swaps the value with no warning and leaves every reference to
  the old name in place: field formulas on forms and BsJs code both still use it and break silently.
  Changing an existing identifier is the platform UI **Rename** (the field's Advanced Options) — hand
  it to the user. The Rename updates the field formulas that use the name, but **not** BsJs code:
  every script that uses the old name still has to be edited by hand. A field missing from the
  declarations while it already has a `formulaId` has a different cause (access grant, stale pull) —
  look there instead. (verified 2026-10)
- An `altIds` entry keyed `uniqueId` does **not** set the ON_DEMAND `Identifier` — it just appends
  an unrelated alt-id while the required field stays blank (false success; same quirks list).
  Set it with `onDemandIdentifier`.
- `runFormula("<name>")` resolution has been observed to work off a `FID=<name>` alt-id (a target
  with no alt-id resolved to nothing; adding `FID=<name>` made it resolve, 2026-08), while the
  platform's own UI describes the ON_DEMAND `Identifier` as the scheduling key. Until the platform
  documents the lookup order: **always fill the required `Identifier`** (the formula is incomplete
  without it), and give the formula a matching `FID=<name>` alt-id — keep the two the same string.

## Concrete example

On the platform, add alternate identifier `FID=clientHeader` to a merge report. Its full id then
carries the encoding — `530024__FID_clientHeader` — and code resolves it by that name:

```typescript
B.find.mergeReport("530024__FID_clientHeader").viewUrl()      // full-id lookup
formEntry.optApplicableBsJsMergeReport("FID", "clientHeader") // custom-prop lookup: (alt-id key, value)
```

## Where the runtime surfaces are documented

- Forms and fields by name, the bare top-level query variable, and a query run by hand with
  `B.queries.byFID['<name>'].query()`: BlueStep Docs, BlueStep.js (BSJS) → Forms and queries,
  "Read a query and its records".
- The `__FID_<name>` encoding, `altIds()`, and `optApplicable*` lookups: BlueStep Docs,
  BlueStep.js (BSJS) → Merge reports, "Merge report URLs".
- Invoking an on-demand formula by name (`runFormula` / the `FormulaScheduler` builder):
  BlueStep Docs, BlueStep.js (BSJS) → Formulas, "Start an on-demand formula" (the call takes the
  on-demand Identifier, not the FID).
