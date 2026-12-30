# The type check, the copies check, the required-fields check and the direct-call check

Load before a push to `draft`, and when a check fails.

## Type check

`node "${CLAUDE_PLUGIN_ROOT}/tools/typecheck.mjs" <repo>` type-checks a component repo with its own
gitignored `node_modules/typescript` (7.x), exactly as the editor does. Exit 0 is green. Run it
against freshly downloaded types (`types.md`) before every push that may be published.

- **Why it matters.** `@bluestep/ui` is a federation share, not a bundled dependency, so a renamed
  export builds green, publishes green, and renders *Element type is invalid* on the page.
- **`--files <path>...`** checks only those files (relative to the repo) and what they import,
  through a temporary `tsconfig` that extends the repo's. Use it while tasks run in parallel, so one
  task's half-written file does not fail another's check. Give it `src` files only: the repo has no
  `@types/node`, so a test file gives TS2591 on `node:test` and TS5097 on a `.ts` import. The whole
  repo is checked before every push.
- **While one file does not parse, type errors elsewhere go quiet.** Fix a syntax error first and
  run it again.
- Never run `tsc` by hand in a component workspace; this script is the check.

Tests run with `node --test` in the repo. In a test, `await import("../src/rules/x")` with no
extension, after `register("./stubs/loader.mjs")`, loads under `node --test` and avoids TS5097.

## Copies check

Two components can share code through `component.json`: `imports` names another published component
of the site and uses a module it exposes, and `libraries` names a general git repo of the site whose
source is compiled in (that build needs the **GIT_GENERAL** endorsement). Either way, a component
picks up a change to the shared code only when it is built and published again. Shared code follows
R-16 too, and the direct-call check of the component does not read it: run that check on the repo
that holds it (a library with no `src` folder cannot be checked this way: search it for `/gql`). `src/data/required.ts` stays a copy (*Required-fields check*). The type check knows
only the seven type files, so an import of shared code needs a declaration of its own in `src`
(name that file too when you use `--files`). This check is for
files copied by hand: a copy gets no fix from its source until someone carries it over. `node "${CLAUDE_PLUGIN_ROOT}/tools/copies.mjs" <repo>` reads the table under a
heading starting *Copied* in the repo's README and, for each copy, says whether the source changed
since the copy's commit. Exit 0 when every source is unchanged, 1 when one changed or could not be
checked, 2 when the README has no such table. Run it before every publish.

```
## Copied from other repos

| Copy | Source | Source commit |
| --- | --- | --- |
| `src/ui/Alert.tsx` | `<other repo>/src/ui/Alert.tsx` | `abc1234` |
```

## Required-fields check

Never count on the write to check the form's required fields: an entry stored with one of them
empty is refused by every later save in Manage until each is filled. A component that keeps its own
hand-typed list of required fields drifts from the form: a field marked required in Build saves
empty. So the required fields are read from the form definition (`host.forms.get`, each field's
`required`) on every load, never typed by hand.

`node "${CLAUDE_PLUGIN_ROOT}/tools/required.mjs" <repo>` looks in `src` for the host's write calls,
outside comments: `formEntries.create(`, `.submit(`, `.save(`, `.draftSession(` and
`useFormDraft(`. A write sent over `/gql` is not counted here: component code reaches data only
through its host (R-16 in `rules.md`). A repo with none passes. A repo with one passes when it
either:

- checks every write with `host.formEntries.validate(`, the host's own check against the
  definition: each file that writes calls it, or is imported by a file that does. The form kit's
  `useFormValidation(host.formEntries, …)` calls it too, so a file that calls the hook **and**
  `validateAll()` (the check before the save, as the built-in entry screen does) counts the same;
  the hook alone does not; or
- carries the shared module `src/data/required.ts` **unchanged** and imports a value from it in
  `src`, and has a **coverage test**: a test file (under `test/`, `tests/` or next to the code in
  `src/`) that imports the screen's policy
  (a module holding a `: RequiredPolicy =` value) and calls `uncovered(`, so a field newly marked
  required on the captured form fails the test until the policy decides it (`own`: the screen
  checks it; `exempt`: never asked, and why).

The module is a copy like any other: a row of the README's *Copied* table names its source and
commit. The check fails when the copy differs from the source at that commit, or the source changed
since (carry it over, as for any copy). Run the check from the folder that holds the component
repos: from inside a repo it cannot find the sources of the copies. The repo that holds the source has no row; run the check
there with `--source <that repo>/src/data/required.ts`. `--source` on a repo's own module counts
only when its README lists no row for the module and another repo of the workspace copies it from
there, so it is no way around a copy that drifted. Exit 0 passes, 1 names what is missing,
2 is a usage error or a repo with no `src`. It is gate 3b of `/bluestep-one:build`, and it has no
"named as not needed" way out: a form write that checks no required field is the defect.

## Direct-call check

Component code reaches data only through its host (R-16 in `rules.md`).
`node "${CLAUDE_PLUGIN_ROOT}/tools/direct-gql.mjs" <repo>` reads the source files under `src` with
comments removed (not test files, declaration files, `test/`, `tests/` or `fixtures/`) and names each direct
call by file, line, kind and call:

- `request`: a string that names the `/gql` path, any method, or is only that path (`new URL("gql",
  origin)`); the call is `HEAD /gql` (the method a `method:` after it names) or `/gql`. A message
  that only mentions `/gql` counts too: reword it.
- `helper`: a call to `gql(`, `gqlRead(`, `gqlWrite(`, `graphql(` or a `gql` tagged template.
- `document`: a string that opens with `query`, `mutation` or `subscription` and a brace (GraphQL
  `#` comment lines before it allowed), or that
  names `remoteObjects`, `formRows`, `createFormRow`, `updateFormRow`, `deleteFormRow`,
  `setFieldData` or `relateQuery`, so a document built from parts is found by any literal part.
- `helper-file`: a `gql.*` file under `src`, or a *Copied* row whose source is one.

A document's call is its first root field. `/api/v1/uploads` and the component's own `/b/` endpoint
are not hits. Exit 0 when every hit passes, 1 with the message below, 2 on a usage error or a repo
with no `src`; `--json` prints the result. It is gate 3c of `/bluestep-one:build`. It reads text,
so a call put together wholly at run time passes: it is a net, not a wall.

```
Stopped: <repo> sends its own GraphQL. A component reaches data through `host` only.
  src/data/entries.ts:41  document  formRows
  src/time/clock.ts:12    request   HEAD /gql
Look each one up in the BlueStep Docs, Building › BlueStep One components (host recipes).
No recipe fits: go through "Before you report a gap" there, then report the gap.
```

The fix is the host recipe. Only a call that waits on a reported gap gets a row in the README's
*Direct calls* table:

```
## Direct calls

| File | Call | Why | Ask | Date |
| --- | --- | --- | --- | --- |
| `src/time/clock.ts` | HEAD /gql | The host has no server clock | <link or id of the reported ask> | 2026-12-15 |
```

A row passes every hit with its file and call. A row with no ask or no real date passes nothing,
and a row that matches no hit is stale: both fail the run, so the table only shrinks. The check cannot
open the ask; it checks that one is written.

**The baseline**, for a repo that already held direct calls when the check arrived:
`--baseline` writes the hits no row passes to `.direct-gql-baseline.json` in the repo, with an
`until` date at most 60 days ahead (`--until <YYYY-MM-DD>` for an earlier one). Each line holds a
count, so it passes that many hits of its file, kind and call; a new one fails, even a second copy
of a call it holds. Run again, it only lowers counts and drops lines; once `until` is past, the
file passes nothing and no new one can be written. A file with dates that are not real days, a
`written` after today, or more than 60 days passes nothing. Once committed it can only shrink: a
file with other dates, a new line or a higher count than the last commit's passes nothing, and
`--baseline` will not write a fresh one while the last commit holds one. Write one only on the
user's yes in chat, saying how many calls it holds and until when.
