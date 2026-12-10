---
description: "Don't pile CSS/HTML/JS into app.ts — use the dedicated files (styles.css, index.html, script.ts) that the pulled folder already has"
---

> This describes the **platform-compiled** hand-written path (`styles.css` / `index.html` / `script.ts`). For an off-platform Vite/Preact SPA bundle (built off-platform, deployed to `static/` via deploy-lib), see [vite spa merge report](../reference/vite-spa-merge-report.md).

When a BlueStep pull contains dedicated files (`styles.css`, `index.html`, `script.ts`, etc.) alongside `app.ts`, put each kind of content in the file that is named for it. Do not dump all CSS and HTML into a single giant `B.out = ` template literal in `app.ts`.

**Why:** The folder layout exists precisely so concerns are separated — CSS in `styles.css`, markup in `index.html`, client interactivity in `script.ts`. Stuffing everything into `app.ts` defeats the structure and makes the code unmaintainable. The user has called this out multiple times.

**How to apply:**

- Before writing or modifying a BlueStep file, list the folder contents and identify which dedicated files exist.
- Route content to its natural file: CSS → `styles.css`, markup template → `index.html` (or a separate template file), client-side JS → `script.ts`, server-side logic → `app.ts`.
- For merge reports **with a `static/` bundle**: `static/styles.css` and `static/.build/script.js` load because the `<link>` and `<script>` tags in `static/index.html` name them (nothing loads by itself) — leave CSS in `styles.css`; do **not** read or `B.net.fetch` your own stylesheet to inline it. See the BlueStep Docs, BlueStep.js (BSJS) → Merge reports, "File layout" and "The static bundle".
- For older merge reports **without** a `static/` bundle: the server-side TS can read sibling files via `B.io.fromInputStream(...)` (or the appropriate API) and inject them into `B.out` — investigate the existing API rather than inlining.
- For endpoints with `static/` folders: HTML/CSS/JS load from their own files; `app.ts` is the request handler only.
- If unsure how multiple files relate in a given BlueStep component type, check the BlueStep Docs, BlueStep.js (BSJS) → Merge reports, "File layout" (which file runs on the server and which in the browser) and look at how other working components are organized.

**Repeated offense — do not do this again.**
