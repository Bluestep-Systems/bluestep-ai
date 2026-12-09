---
description: "What the BlueStep Docs do not have yet about a script's field access rows: a field row is fixed when granted (unticking the form's Writable box later does not clear it), removing the write row of a field that has no read row drops the field from the script, so change a level by adding the new row BEFORE removing the old one; verify with list_field_access, never the UI checkboxes or list_applicable_fields"
---

# Field-access writability is independent grant rows, not one flag

> This page holds only what the BlueStep Docs do not have yet: a field row that outlives the form's Writable box, a field that drops out of a script when its only row is removed, and the order for changing a level. How a script gets its forms and fields (`script_forms` with `writable`, `script_field_access` ADD, read-only with no `writable`, a field holding a read-only grant and a writable one at once, a repeated grant adding nothing) is in the BlueStep Docs, Agent user manual → "Wire a script". Where this page and the Docs disagree, the Docs win.

A field's read row and write row are separate rows on the same field (the Docs page above). An
earlier version of this page said a write row gives no read and that reading a write-only field
fails. A run on 2026-12-09 did not show that: a published endpoint read a field that had only the
write row. So a field the script reads and writes was not shown to need both rows; the rest of this
page is about what the rows do when you change them.

## Trap 1 — the form-level row does not recalculate the field rows

A field-level row is **captured at grant time and never recalculated**. Unchecking the form row
afterward does **not** retroactively clear it: a field granted while the row was writable stays
writable. Observed live: row unchecked, saved, reloaded, checkbox visually clear — and
`list_field_access` still reported `writable: true` for the field. **The UI can display the
intended state while the stored grant disagrees.**

## Trap 2 — a write-only field looks complete and vanishes when you "downgrade" it

A field granted only `writable: true` has **one** row. It renders
as a normal writable field everywhere — `list_field_access` shows one entry, `list_applicable_fields`
collapses the pair into a single `access` value and reports `write` (as reported 2026-09; on 2026-12-09 a field with both rows also showed `write`) — so nothing says "there is no
read row underneath". One consequence:

- `script_field_access` REMOVE with `writable: true`, meant as "drop to read-only", removes the **only** row, and
  the field **disappears from the script's access entirely**. On a published component that gap is a
  live failure on the next render.

## The fix — add the new level first, then remove the old one

Never remove first. Adding a level the field already has changes nothing, so with this order the
field is never left with zero access:

```text
# make a writable field read-only
script_field_access(ADD, scriptId, [fieldId], writable: false)    # ensure the read row exists
script_field_access(REMOVE, scriptId, [fieldId], writable: true)  # then drop the write row
list_field_access(scriptId)                              # one entry, writable: false

# make a read-only field writable (keep reading it)
script_field_access(ADD, scriptId, [fieldId], writable: true)     # adds the write row; read row survives
list_field_access(scriptId)                              # two entries for the field
```

Verified 2026-09-22 (scratch formula on a test org): remove-write on a read+write field left the
read row intact; remove-read then remove-write on the same field emptied it; re-adding read restored
it.

## Rules

- **Always verify writability with `list_field_access`**, never by reading the UI checkboxes and
  never from `list_applicable_fields`' single `access` value — only `list_field_access` shows both
  rows.
- Changing a level is **add-then-remove**, never remove-then-add.
- When wiring via MCP, pass the intended `writable` explicitly on **both** `script_forms` and
  `script_field_access` — don't rely on inheritance you can't see.

## Related: MCP reads aren't privilege-gated on endpoints

On an END_POINT script, MCP **reads** (`get_script_declarations`, `list_field_access`) are **not**
gated by the ENGINEER ENDPOINT privilege, even though every endpoint **write** is (no source for
this; not re-run here). An agent without that privilege can still verify a human's UI wiring. The
wiring procedure is in
[conventions/mcp-platform-authoring.md](../conventions/mcp-platform-authoring.md).
