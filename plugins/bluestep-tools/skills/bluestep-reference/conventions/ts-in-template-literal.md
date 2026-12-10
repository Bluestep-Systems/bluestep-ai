---
description: "What the BlueStep Docs do not have yet about a script inside a merge report's B.out template literal: an unescaped backtick (also in a comment) ends the literal early and TypeScript then reports false errors far from the cause, and a four-scan lint of the literal; as reported, not re-run"
---

# A backtick inside `B.out` — what the Docs do not have yet

> This page holds only what the BlueStep Docs do not have yet: a stray backtick inside the `B.out` template literal, and a lint for the literal. The rest is in the BlueStep Docs, BlueStep.js (BSJS) → Merge reports, "Client script": a script inside `B.out` is plain JavaScript (a type after a name reaches the page unchanged and the browser throws `SyntaxError`), double each backslash (`\s` reaches the page as `s`), write `\${` for a `${` the browser must get, and the page's own jQuery under `$`. Where client code goes (`static/script.ts` or a script inside `B.out`) is on "File layout" in the same folder. Where this page and the Docs disagree, the Docs win.

Everything below is as reported, not re-run here: the runs behind the Docs page put no backtick
inside the literal.

- **An unescaped backtick ends the literal early**, anywhere inside it, also inside a `//` or
  `/* */` comment of the inline script. Quote words in a comment with single quotes; if the
  client script needs a backtick, escape it as `` \` ``.
- **Then TypeScript misreads the rest of the file**: many false errors far from the cause, such as
  `"," expected` and `Cannot find name 'B'`. The first error sits at or just after the literal.

A quick check after large edits (comment text counts too). `txt` holds the text of `app.ts`; the
scans were not run on a test file:

```js
const inner = txt.slice(txt.indexOf('B.out = `') + 9, txt.lastIndexOf('`;'));
[...inner.matchAll(/\b(var|let|const)\s+\w+\s*:\s*[A-Za-z\[\]<>{}|]+\s*=/g)]; // TS leaks — any match = bug
[...inner.matchAll(/(?<!\\)`/g)];   // UNESCAPED backticks — any match = bug
[...inner.matchAll(/(?<!\\)\$\{/g)]; // review list: every hit must be an INTENDED server-side interpolation
[...inner.matchAll(/(?<!\\)\\[sdwb.]/gi)]; // single-escaped regex escapes — each ships de-escaped (\s → s); double-escape as \\s
// The ${ scan is a review list, not pass/fail — a hit inside a comment is by definition
// unintended (fix it); hits in code are fine only if the interpolation is deliberate.
```
