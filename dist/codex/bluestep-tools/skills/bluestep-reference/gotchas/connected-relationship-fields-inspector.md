---
description: "As reported once, not confirmed by a later run: a relationship field that a formula's source never names can show a 'Formula write' edge in the dependency inspector, because writing one side of a relationship field writes the connected side too — not a stale edge, and not evidence the formula references that field"
---

# Connected relationship fields show up as writes in the dependency inspector

> This page holds only what the BlueStep Docs do not have yet: one sighting of a write edge on the connected side of a relationship field, and how to read it. The `inspector` tool and what it answers (what an object uses, one level per call) are in the BlueStep Docs, Agent user manual → "Platform tools over MCP" and "Wire a script". Where this page and the Docs disagree, the Docs win.

Everything below rests on one sighting (observed 2026-09 on a live org). A run on 2026-12-09 on a
test setup did not show it: the link field a script held writable access on showed the script under
`usedBy` with "Formula write", and its connected field on the other form showed nothing under
`usedBy`. Treat the page as reported, not settled.

## Symptom

Reading a dependency graph — the Relate inspector, or the gateway MCP inspector tool — a
relationship field shows a `Formula write` edge from a formula whose source never names that
field. The field has no `formulaId` of its own, and nothing in the formula's code touches it
directly.

## Cause

A relationship field joins two fields, one on each side of the relationship. Setting a value on
one side necessarily writes the other side too, because they are two views of the same
relationship. The connected side gets the write edge by virtue of being the other half of a
relationship the formula does write — not because the formula's code references it (observed
2026-09 on a live org).

## Rule

- It is **not a stale edge**. Re-saving the formula does not clear it; there is nothing stale to
  clear. The edge is correct — it is just easy to misread as leftover.
- Source text alone **under-describes** what a write touches wherever relationship fields are
  involved. Before trusting a formula's blast radius to match what its code names, check the graph
  for a connected field on the other side of any relationship the formula does write.
- The reverse also holds: do not treat a `Formula write` edge on a relationship field as proof the
  formula's code references that field. It may only be the connected half of a relationship the
  code writes elsewhere.

## Related

Setting a relationship field from a script (`RelationshipField.set()` takes an entry of the target
form) is in the BlueStep Docs, BlueStep.js (BSJS) → The B API, "Set a relationship field".
