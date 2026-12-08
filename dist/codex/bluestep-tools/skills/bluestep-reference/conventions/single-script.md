---
description: "Only root static/script.ts → .build/script.js is ever loaded by a merge report page (the platform's build compiles subdirectory .ts files too, but nothing loads them); a server-side sibling under scripts/ runs only through an ES import from app.ts"
---

> This rule is the **platform-compiled** path and does **not apply to a Vite bundle** — a Vite bundle is built by Vite, so the platform's `static/` build never runs (nothing here about "only root `static/script.ts` compiles" is in force). See [vite spa merge report](../reference/vite-spa-merge-report.md).

Keep all BlueStep merge-report client code in ONE file: `static/script.ts`. Only the root `static/script.ts` → `.build/script.js` is ever **loaded**: `static/index.html` requests that one file and nothing else. The build does compile every `.ts` under `static/` (each to its own `.build/…js`), but nothing loads `static/util/*.ts`, `static/pages/*.ts`, etc., and a plain `<script>` tag does not follow `import` statements — so code outside the root file never runs.

Symptom when you get this wrong: silent 404s on every subdirectory `.build/*.js`, producing a completely blank page (no errors — the scripts just don't load).

**Why:** Seen in practice while building a dashboard merge report. A modular architecture with `util/escape.ts`, `util/dates.ts`, `pages/overview.ts`, etc. produced an empty `.build/` and a blank page. Consolidating everything into a single `static/script.ts` fixed it immediately.

**Caveat — only a publish makes `static/script.ts` live:**

- With b6p 1.0 the platform builds every push, from each `tsconfig.json` in the draft (`static/`'s included), and b6p moves the local `draft/` to the build commit. A plain push builds the draft but does not publish it.
- What the page loads is the published `.build/script.js`. Treat "I edited `static/script.ts` and saved a draft" as **not** having deployed any client change: publish (`b6p script push --snapshot`) to make it live.
- (Before b6p 1.0 the CLI compiled `static/script.ts` itself, and only on a publish: verified 2026-09-04 on two orgs with b6p 0.6+.)
- Observed shape can differ from the `.build/script.js` claim above: on at least one component the compiled `static/script.js` sat **directly beside** `script.ts` with **no `.build` subfolder** for static assets. Take this as an observed variation in layout, not a contradiction of the compilation description — check `static/index.html` for which path it loads.

**How to apply:**

- Put all merge-report client code in one file: `static/script.ts`.
- Use banner comments to organize logical sections (TYPES, UTILITIES, COMPONENTS, PAGES, ENTRY POINT).
- `static/index.html` should load only `styles.css`, any CDN scripts (e.g. Chart.js), and `.build/script.js`.
- Server-side `scripts/` is different: `scripts/app.ts` is the only file the platform loads **on its own**, and a sibling runtime file is reachable **only through an ES `import` from `app.ts`** (verified 2026-09 on an endpoint: an imported `helper.ts` ran; a sibling declaring a top-level function and never imported compiled to its own `.build/scripts/*.js`, pushed clean, and was `undefined` at runtime). The earlier field failure — a sibling `scripts/runAction.ts` whose functions were called as globals, giving `handleRunAction is not defined` — is that second case, not proof that only `app.ts` can run. See `bsjs-development.md` for the import pattern. The safe default under every reading is still one `app.ts` organised with banner sections.

**Exception — pure type files are safe to keep separate:**

- A `scripts/types.ts` that contains ONLY `interface`/`type`/type-alias declarations (zero runtime emit) can live alongside `app.ts`. TypeScript sees it at compile time; no JS is emitted for it; BlueStep has nothing to load or miss. Verified in practice.
- The moment you add a runtime value (a `const`, `function`, or `class` that emits), it becomes invisible unless `app.ts` **imports** it (server side) or it is merged into the one client file (`static/script.ts`).

**Gotcha — module-level `const` + top-level dispatcher = temporal dead zone (TDZ) errors:**

- If `scripts/app.ts` starts with a top-level `try { ... switch(action) { case "x": handleX(); } }` and `handleX` references a `const` declared *later* in the same file, Graal.js throws `ReferenceError: X is not defined` at runtime. Function declarations hoist; `const` bindings do NOT. See the BlueStep Docs, REST (script) (constants above the code that runs).
- Fix: put all module-level constants ABOVE the top-level dispatcher block. Seen in practice with constants like `MAX_PAGE_SIZE`, `OPS_BY_TYPE`, etc.
- **Merge-report client-bundle variant:** The same trap applies in `static/script.ts` because the file initializes `let state = createEmptyState();` at top level. `createEmptyState` is a function declaration (hoisted), but anything its body reads must already be initialized. Putting the constants it references far below the state initializer breaks the whole merge report — the script throws `ReferenceError` at module load, the app `<div>` is never mounted, and the raw JSON memo field shows through underneath. Fix: move any `const` referenced by `createEmptyState` (or anything else that runs at module load) ABOVE the `let state = createEmptyState()` line.

If the architecture is genuinely too big for one file, concatenate at author time (source section comments, clear banners) rather than relying on module resolution — BlueStep's compiler does not do it for you.
