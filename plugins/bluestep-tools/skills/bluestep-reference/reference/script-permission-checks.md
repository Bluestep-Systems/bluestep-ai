---
description: "What the BlueStep Docs do not have yet about a script checking its caller's permissions: which script types are covered, a super user caller, a grant scoped to a unit, [No Access] values and hidden entries, the super-only calls (verifySecret, selectValue), all as reported; and the rule that the choice of fix is the user's"
---

# Scripts check their caller's permissions (`legacyPermissions`)

> This page holds only what the BlueStep Docs do not have yet: reported behaviour of the caller checks that no run has confirmed, and the rule for the plugin's agent. The checks themselves are in the BlueStep Docs, REST (script) → "What a script's caller may see": a script that runs as its caller reads and writes with that caller's permissions, the refused query ("You may not run this Relate Query: it depends on a field you may not view."), the `legacyPermissions` setting (read it with `get_script` or `lookup_script_by_name`, change it with `update_script`, a change applies to the next call with no publish), the three ways out, and testing as a real caller. The Agent user manual → "Scripts and endpoints" and "Lessons learned" point there. Where this page and the Docs disagree, the Docs win.

## Reported, not re-run here

- The checks cover endpoints and merge or detail reports without **Run as Super User**, formulas,
  and anonymous pages (as reported). A super user caller is not checked.
- A grant scoped to a unit, a record or a dynamic group counts as not viewable everywhere and
  refuses the query for now (as reported), so a grant that looks right can still be refused.
- **A field the caller may not view** reads empty or `[No Access]`; **entries the caller may not
  read** are left out of lists, counts and children; **an id the caller may not see** fails exactly
  like an unknown id (as reported).
- **Secrets** (`verifySecret()` included), `selectValue` and advanced WHERE/HAVING are for super
  callers only (as reported).

## The choice is the user's

When a script needs data its caller may not see, the choice among the three ways in the Docs page
(a grant for the callers, Run as Super User, or querying only what they may view) is the user's,
because each one changes who can see what. Never widen a form's permissions on your own so a script
can read it. Changing `legacyPermissions` on a live script changes what its callers get at once, so
it is the user's call too, never a side effect of another change.
