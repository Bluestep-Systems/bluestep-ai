# Common Gotchas

> This page holds only the traps the BlueStep Docs do not have yet: the browser side of a merge report, the dialog library version, npm packages, GraalVM limits, matching options across fields, a post-save that runs only on a change, and grouping a report on a date-time. The traps of the `B` API (Java optionals, "Unknown identifier" when a script runs, what the type check misses) are in the BlueStep Docs, BlueStep.js (BSJS) → The B API, "Mistakes that fail without an error", which links the page for each. Where this page and the Docs disagree, the Docs win.

## Server vs client separation

`scripts/app.ts` runs on the server (has `B`, no DOM); `static/script.js` runs in the browser (has the DOM, no `B`). DOM access in server code, or `B` in client code, throws `not defined`. A file only runs if it is an automatic entry point or is explicitly imported — an unimported file never executes.

→ Full execution model and entry points: [file-execution](../reference/file-execution.md).

## Merge report HTML structure

A merge report's `static/index.html` is embedded into an existing page — never emit `<!DOCTYPE html>` / `<html>` / `<head>` / `<body>`, only the content plus `<link>` / `<script>` references. Use `<script type="module">` when the client script uses ES imports, or it throws `Cannot use import statement outside a module`.

→ Detail: [file-execution](../reference/file-execution.md#html-structure).

## Merge report script timing race

`DOMContentLoaded` fires *before* the inline `<script>` that `B.out` emits runs, so client code that reads a `window` global set by that inline script sees `undefined`. Push the value to a queue server-side and drain it from a lazy-init function client-side instead of relying on `DOMContentLoaded`.

→ Full queue / lazy-init pattern: [code-patterns](../reference/code-patterns.md#passing-per-row-data-queue--lazy-init-pattern).

## Component library

Use the generic component library (`tableF`, `svgF`, …) instead of hand-writing HTML for tables, icons, and other components that already exist.

→ Catalog, registration, and the CSS anti-pattern: [component-library](../reference/component-library.md).

## SweetAlert2 Version Differences

⚠️ **We use SweetAlert2 v8.18.4, NOT v11.** Use the v8 API.

```typescript
// ✅ Correct - v8.18.4 API
Swal.fire({
  onOpen: () => { ... },          // v8 uses onOpen
  // ...
}).then((result) => {
  if (result.value) { ... }       // v8 uses value
  if (result.dismiss) { ... }     // v8 uses dismiss for cancellation
});
```

<details>
<summary>SweetAlert2 v11 API — we do NOT use this (reference only)</summary>

```typescript
// ❌ Wrong - v11 API (we don't use this version)
Swal.fire({
  didOpen: () => { ... },         // v11 uses didOpen
  // ...
}).then((result) => {
  if (result.isConfirmed) { ... } // v11 uses isConfirmed
});
```

</details>

## NPM packages

Arbitrary npm packages are not available (not run here: a draft that imports one saves with a type warning) — use what the platform provides. Server-side: the `B` object and the Java standard library. Client-side: jQuery, Bootstrap, SweetAlert2 (v8), and the other libraries the platform already ships.

```typescript
// ❌ Wrong - can't use arbitrary npm packages
import axios from 'axios';
import lodash from 'lodash';
```

## Graal limits

Server-side runs on GraalVM (not Node), so avoid the newest ECMAScript proposals; test before relying on a new language feature.

→ tsconfig and Graal compatibility: [bsjs-development](../bsjs-development.md#typescript-configuration--graal-compatibility).

## Option matching across fields

Option-list items can have **no export values** — a list can carry only ids and display names.
Matching two fields on the same option list by `exportValue()` then silently fails open:
`'' === ''` matches everything, so a per-option lookup pairs nothing (or the wrong thing) while the
default path still works. **Match by `displayName()` (or the option's id), not `exportValue()`**,
unless export values are known to be populated for that list. (MCP-created/edited option lists
lacking export values is a platform-side gap, tracked separately.)

For an approval snapshot or any change detection, record a select by its **option id** — not
`displayName()` (renaming an option would un-approve every record) and not `exportValue()` (it can be
blank, as above). (reported 2026-09 from production, not re-run here)

How to read an option's id, name and export value: BlueStep Docs, BlueStep.js (BSJS) → The B API,
"Read, match and copy a choice field".

## A post-save runs only when data changed

A post-save formula fires only on a real data change. Re-saving a record without changing anything
does nothing, so it is no way to re-run the formula. Tip: keep a harmless boolean on the form that the
formula does not read, and flip it to force a run. (reported 2026-09 from production, not re-run here)

## Never group a report on a DateTime or Signature field

Every value is its own group, so each row becomes a group and the grouping shows nothing. A search on such a field works, but each one has to widen a plain date to a range. A hidden plain-date field next to it fixes both: add it when the form is built (as reported, not run here).
