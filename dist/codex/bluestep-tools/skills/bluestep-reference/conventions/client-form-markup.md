---
description: "What the BlueStep Docs do not have yet about fields the platform draws: where the input sits differs per field type, justSigned (not a BSJS name; if it exists, RelateScript's), and that the short id in a relationship option's value is the same as selected()[0].id().shortId() on the server; as reported, not re-run"
---

# Fields the platform draws — what the Docs do not have yet

> This page holds only what the BlueStep Docs do not have yet: where the input sits per field type, `justSigned`, and the server half of a relationship field's value. The rest is in the BlueStep Docs, BlueStep.js (BSJS) → Client code on forms, "Fields the platform draws": read the live DOM first, find a field's row by its `<className>Label` class (the field's own class, the input and `data-fid` are missing when the viewer cannot edit the field; a relationship `<select>` has no `data-fid`), one input per field on a page, a SIMPLE signature is a checkbox inside a label (what a regular user, an organization administrator and a super user get after the save; "signed" is the saved value or `checked`; no `MutationObserver`), a relationship option's `value` is the related entry's full id (read the short id with `/___(\d+)/`), and an option field's `value` is the option id, not the export value (match both). Where this page and the Docs disagree, the Docs win.

Everything below is as reported 2026-10, not re-run here.

- **Where the input sits differs from field to field.** The field's CSS class is on its editable
  input, and where that input sits in the markup depends on the field type. The run did not
  compare field types.
- **`justSigned` is server-side only** (RelateScript calculations and save formulas). The name is
  not in the BSJS declarations; if it exists, it is RelateScript's. In BSJS a signature field gives
  `optTimeStamp()` and `optUser()` (BlueStep Docs, BlueStep.js (BSJS) → The B API, "Read a field's
  value", section "The value type of each field").
- **The short id in a relationship option's value is the server's short id.** The number after
  `___` is the related entry's short id, the same as `selected()[0].id().shortId()` on the
  server. The run read the value in the browser only.
