---
description: "As seen once: a form propagated from a Config org to descendant client orgs does not carry matching field ids — a field built before a descendant org existed tends to share its id there, anything built after very likely diverges, and any match should be treated as coincidence, so platform work looks every id up in the org it runs against"
---

# Field ids are not portable across org propagation

> This page holds only what the BlueStep Docs do not have yet: field ids that differ between organizations of one propagation chain, and the rule for platform work that follows. That a script finds a field by its formula id, taken from `get_script_declarations` (so script code is not touched by this), and looking things up by name before creating are in the BlueStep Docs, Agent user manual → "Build a data model" and "Scripts and endpoints". Where this page and the Docs disagree, the Docs win.

This rests on one sighting (2026-09, two organizations, three fields); it was not re-run here.

## Symptom

The same form, propagated from a Config org down to several descendant client orgs, holds
different field ids for the same field depending on which org you read it from. Platform work
written against one org's ids (a topId gathered while testing in org A) silently targets the
wrong field — or no field — when pointed at org B.

## Cause

Propagation does not guarantee matching ids across orgs. A field created on the form **before**
a descendant org existed tends to carry the same id in that org. A field created **after** the
descendant org existed is very unlikely to match. Seen live (2026-09): on a form shared by
two descendant orgs, one of the form's oldest fields carried the same id in both, while two
newer fields on the same form carried different ids per org. Treat any match as
coincidence, not as something to build on. Assume divergence by default.

## Rule

- **Platform work is not insulated.** Field creation, wiring, and any gateway MCP call that
  takes a topId must re-resolve every id against the specific org being targeted. Never carry an
  id gathered in one org into a call against another org, upstream or downstream in the
  propagation chain — resolve by name in the org you are actually operating on.
- BsJs code is not touched by this: it reaches a field by its formula id through the generated
  types, which are made per org (the Docs pages above).

## Related

How the procedure resolves a form or field id by name in the target org:
[mcp platform authoring](../conventions/mcp-platform-authoring.md), step 4.
