---
description: "What the BlueStep Docs do not have yet about a widget that keeps its state as JSON in a memo field: reading the state back on load (memo.value, then the server's copy, then a default), a modal on document.body so its controls are not sent, and the platform's icons with window.fixAllSVG(); not run"
---

# A widget with JSON in a memo field — what the Docs do not have yet

> This page holds only what the BlueStep Docs do not have yet about the "widget state in a memo field" pattern. The rest is in the BlueStep Docs, BlueStep.js (BSJS) → Merge reports, "Merge reports in a form", section "Keep a widget's state in a memo field": find the memo with `document.querySelector('[data-fid="<formula id>"]')`, wrap the page's `submitForm` and write the JSON into the memo just before the form is sent (the wrapper ran three times for one **Save**, so make it safe to repeat), check that `submitForm` is there, and give your own controls no `name`. How the server code hands data to the client script (a JSON `<script>` block or a `window` value written from `B.out`, read from `DOMContentLoaded` on) is in "The static bundle", section "Pass data from the server to the client script". Gating such a widget by a staff permission: BlueStep.js (BSJS) → Forms and queries, "Gate a merge report by a staff permission". Where this page and the Docs disagree, the Docs win.

Everything below is as reported, not re-run here: the run behind the Docs page wrote the memo and
did not read it back, tried no modal, and used no platform icon.

- **Read the state back on load** from the memo's live value (`memo.value`), else from the copy
  the server sent, else start with a default such as `{ schemaVersion, entries: [] }`. The order
  of the fallbacks is a design choice.
- **Put a modal on `document.body`**, so it is outside the form and its controls are not sent
  with the save.
- **Use the platform's own icons** (`/static/.../relate-icons/pencil.svg`, `trash.svg`; the path is
  cut short here, read the full one from a platform list page) and call `window.fixAllSVG()` after
  drawing, so they take the colour of the platform's lists.

Hiding the memo field's row (from the label class of a CSS class set on the field) is in the
BlueStep Docs, BlueStep.js (BSJS) → Client code on forms, "Fields the platform draws"; the
platform's header classes and button colors are in Merge reports, "Colors, theme classes and the
dashboard look".
