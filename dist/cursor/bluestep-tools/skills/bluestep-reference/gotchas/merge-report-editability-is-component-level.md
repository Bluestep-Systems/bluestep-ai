---
description: "What the BlueStep Docs do not have yet about editable fields in a merge report: the declarations write a field the script may write and one it may only read the same way (readonly ... Field), so never tell from them whether a field can be edited, and the field's own permissions still apply for the viewer; not run"
---

# Editable fields in a merge report — what the Docs do not have yet

> This page holds only what the BlueStep Docs do not have yet: what the declarations say about a field's writability, and the viewer's own rights. The rest is in the BlueStep Docs, BlueStep.js (BSJS) → Merge reports, "Edit entries from a merge report": the one box **Allow this merge report to be used to edit data** (step 3, **Usage**, **Advanced Usage Options**; `useForEditing` in GraphQL), what `mergeTag("F")` draws with the box off and on, on the report's own page and inside a form (there it draws text), that the script's field access does not decide it (a read-only field was drawn as an input and saved), and that `isWritable()` returned `false` every time, so don't use it to decide. Where this page and the Docs disagree, the Docs win.

Everything below is as reported, not re-run here.

- **The declarations cannot tell you.** In `declarations/index.d.ts` a field the script may write
  and one it may only read look the same: `readonly foo: Bluestep.Relate.SomeField`. `readonly`
  is the TypeScript word on the declaration and says nothing about writing. Never tell from the
  declarations whether a field can be edited; read the script's field access instead (BlueStep
  Docs, Agent user manual, "Wire a script").
- **The field's own permissions still apply** on top of the box, for the person viewing the
  report; the script and its field access do not control them. Not run: the run behind the Docs
  page was a super user only.
