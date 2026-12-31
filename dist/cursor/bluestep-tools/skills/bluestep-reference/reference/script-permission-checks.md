---
description: "What the BlueStep Docs do not have yet about a script checking its caller's permissions: which other script types are covered, a grant scoped to a unit, names that read [No Access], hidden entries, the super-only calls (verifySecret, selectValue), all as reported; what to check when a setting quietly reads as off; and the rule that the choice of fix is the user's"
---

# Scripts check their caller's permissions (`legacyPermissions`)

> This page holds only what the BlueStep Docs do not have yet: reported behaviour of the caller checks that no run has confirmed, and the rule for the plugin's agent. The checks themselves are in the BlueStep Docs, REST (script) → "What a script's caller may see": a script that runs as its caller reads and writes with that caller's permissions, the refused query ("You may not run this Relate Query: it depends on a field you may not view."), the `legacyPermissions` setting (read it with `get_script` or `lookup_script_by_name`, change it with `update_script`, a change applies to the next call with no publish), the form a caller may not read, which comes back empty with no error, `elevations` for one field, the four ways out, and testing as a real caller. The Agent user manual → "Scripts and endpoints" and "Lessons learned" point there. Where this page and the Docs disagree, the Docs win.

## Reported, not re-run here

- The checks also cover detail reports, formulas and anonymous pages (as reported).
- A grant scoped to a unit, a record or a dynamic group counts as not viewable everywhere and
  refuses the query for now (as reported), so a grant that looks right can still be refused.
- **The name of a record or entry** reads `[No Access]` when it comes from a field the caller may not view
  (as reported).
- **Entries the caller may not read** are left out of the lists, counts and children of a multi-entry
  form; **an id the caller may not see** fails exactly like an unknown id (as reported).
- **Secrets** (`verifySecret()` included), `selectValue` and advanced WHERE/HAVING are for super
  callers only (as reported).

## A setting that reads as off

When a feature is off for regular users and on for a super user, or a script reads a settings form as
blank:

1. Read the script that reads the form with `get_script`. If `legacyPermissions` is true, or
   `runAsSuper` is true on an endpoint, the caller's rights are not why it reads blank: look at the
   code, and propose no grant.
2. If neither is true, read the **form's** permissions with `list_permissions`. A grant on the field
   alone does not open it, and neither does an elevation (the Docs page has the runs).

When you write a script that reads a settings form, tell the user which groups will run it and which
of them have no right on that form.

## The choice is the user's

When a script needs data its caller may not see, the choice among the four ways in the Docs page
(Reader on the form for the callers, Run as Super User, querying only what they may view, or an
elevation on one field) is the user's, because each one changes who can see what. Never widen a
form's permissions on your own so a script can read it, and do not propose Reader for all staff as
the default for settings forms: it shows them the whole form. Adding an elevation is the user's call
in the same way; `update_script` replaces the stored list, so read the current `elevations` with
`get_script` and send them back with the new one. Changing `legacyPermissions` on a live script changes
what its callers get at once, so it is the user's call too, never a side effect of another change.
