---
description: "What the BlueStep Docs do not have yet about legacy RelateScript and an empty relationship field: relField.selected[0] on a field with nothing selected does not throw, .id and .name read null, and a test on relField.selected[0].id is the normal emptiness check; seen on one form formula, not re-run"
---

# An empty relationship field in RelateScript — what the Docs do not have yet

> This page holds only what the BlueStep Docs do not have yet: how legacy RelateScript reads a relationship field with nothing selected. Reading a legacy formula's or merge report's source is in the BlueStep Docs, BlueStep.js (BSJS) → Formulas, "Read and review legacy RelateScript"; that page says it does not cover this subject. Setting a relationship field in BSJS is another subject: BlueStep.js (BSJS) → The B API, "Set a relationship field" (`RelationshipField.set()` takes an entry of the target form, or that entry's id, not a record's id). Where this page and the Docs disagree, the Docs win.

Everything below was seen 2026-09 on one live form formula; the platform team called the read
harmless and gave the check shown below. It was not re-run on a test org.

In RelateScript, indexing an empty relationship field does not throw. `relField.selected[0]` on a
field with nothing selected resolves to a null-ish stand-in, and reading `.id` or `.name` off it
returns `null` rather than raising an error.

## What happens

A line like `someTxt = relField.selected[0].name` runs fine even when `relField` has no selection.
It does not throw, it does not abort the save, and it does not need a length check on
`relField.selected` first. The result is simply `null`.

## The idiomatic check

When the code needs to branch on whether the relationship is empty, check the resolved value, not
the array length:

```
if (relField.selected[0].id == null) {
    // relField is empty
}
```

## Review consequence

An unguarded `relField.selected[0].name` on a possibly-empty relationship field is **not** a
latent null-dereference bug. Reviewers coming from JS/TS instincts will tend to flag it as one --
in RelateScript it is fine, and the idiom above is the normal way to test emptiness, not a
workaround for a bug.
