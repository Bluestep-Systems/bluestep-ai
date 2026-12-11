---
description: "What the BlueStep Docs do not have yet about controls without a name in a merge report on a form: radios need no name when the code sets checked from its own state after each change; not run"
---

# Radios without a name — what the Docs do not have yet

> This page holds only what the BlueStep Docs do not have yet: radios with no `name`. The rest is in the BlueStep Docs, BlueStep.js (BSJS) → Merge reports, "Merge reports in a form": the report's markup sits inside the form's own `<form>`, so give your own `<input>`, `<select>` and `<textarea>` no `name` (a named one makes **Save** fail with "There was a problem storing the data."), write `type="button"` on every button (a `<button>` with `type="submit"` or with no `type` submits the form), don't write a `<form>` of your own, and keep a widget's state in a memo field. Where this page and the Docs disagree, the Docs win.

As reported, not re-run here: radios were not part of the run.

Radios need no `name` when your code sets `checked` from its own state after each change. The
browser's grouping by `name` is then not needed, and the radios are not sent with the form.
