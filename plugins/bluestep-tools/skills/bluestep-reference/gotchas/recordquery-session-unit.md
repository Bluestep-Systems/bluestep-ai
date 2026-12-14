---
description: "What the BlueStep Docs do not have yet about a query that runs in the session's current unit: the unit follows the last site or page the user loaded, a Git Site inherits it, and a top-level query as a source for the unit (all as reported)"
---

# A query runs in the session's current unit

The rule and the fix are in the BlueStep Docs, REST (script) → "Write an endpoint script", section
"A query reads the session's current unit": set the query's unit on every request with
`currentUnit(...)`, from the record the request is about or from the signed-in user, never from an
id written into the code. Read that first.

What the Docs do not have yet, as reported on an endpoint whose data record sat in the top unit and
not re-run here:

- **The current unit follows the last site or page the user loaded.** An endpoint's query reads
  return nothing after the caller last loaded a site that lives in another unit, and the full data
  after an admin page of the right unit: same user, same permissions, no change in the code.
- **A Git Site, or any other cross-origin caller that sends the user's credentials, inherits the
  same session**, so its data appears or vanishes with what the user browsed last.
- **A third source for the unit**: a query set to read the top-level unit only, to find a record
  there and set the unit from it.

Related: [meetscriteria-formula-context.md](meetscriteria-formula-context.md) (a unit-scoped query
inside a formula run).
