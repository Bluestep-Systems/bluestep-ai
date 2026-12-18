---
description: "What the BlueStep Docs do not have yet about the platform's own TypeScript compile: the other writes that reach it (b6p 0.8.x refused, a .build-only write, an editor save, GraphQL compileDraft and takeSnapshot), scripts that are never compiled (externallyBuilt), the other ways the save gate trips and how a trip is cleared, the other compile statuses, and the publish refusal reasons (BUILD_STALE, BUILD_MANIFEST_MISSING, BUILD_MANIFEST_INVALID, DRAFT_MOVED)"
---

# The platform's own TypeScript compile

> This page holds only what the BlueStep Docs do not have yet: writes other than a plain push or draft write, scripts that are never compiled, the save gate's other trips and how one is cleared, the other compile statuses, and the publish refusal reasons. What the platform builds on a `write_script_draft` or a `b6p script push`, the files under `.build/`, how to read the `compile` answer (read `errors`, not `status`; a type error is not in the answer), a held-back build (`GATE_TRIPPED`, `OUTPUT_DIFFERS`), the first draft write switching a script to git, and publishing are in the BlueStep Docs, Agent user manual → "Script builds" and "Scripts and endpoints", and BlueStep Git → b6p user manual, "Work on scripts". Where this page and the Docs disagree, the Docs win.

Since web release 26.11.09 the platform compiles a BsJs script's TypeScript on the server. Most of
what follows is as reported and was not re-run here; each point says so.

## Other writes, and what compiles

| Write | What compiles | Status |
|---|---|---|
| `b6p script push` on a server whose release predates 26.11.16.00 | b6p pushes without the build and cannot publish. | no source given; not re-run here |
| `b6p push` of any kind with b6p 0.8.x | Refused: the platform refuses every WebDAV write into `draft/` or `snapshot/`, so its WebDAV PUTs get HTTP 403 ("This script is edited through git; use the BSJS editor or the b6p CLI.") on every script. | as reported |
| MCP `write_script_draft` of a file under `.build/` only | Nothing: a write into the output folder is not a compile trigger, and the response has no `compile` block. | verified 2026-11 on 26.11.09, before the git switch; not re-run here |
| A save in the platform's BSJS editor | The git-only editor commits to `draft` through the platform's git proxy, under the user's own name and e-mail. | as reported |
| GraphQL `contents` or `applyCompileFix` (both discouraged) | Moves a WebDAV script to git first (one-way), then one commit to `draft`, compiled. | as reported |
| GraphQL `compileDraft: true` on the script update | The server builds the `draft` branch: a "Build draft" commit authored by the caller, with the manifest only when the build vouches for it. Optional `expectedDraftSha`; refusals `DRAFT_MOVED`, `BUILD_OUTCOME_UNKNOWN`, `DRAFT_TOO_LARGE`, `REPO_MISSING`, `DRAFT_BRANCH_MISSING` (the names are in the schema). | as reported |
| GraphQL `takeSnapshot: true` on the script update (publish) | Checks the draft commit's build manifest, then moves `master` to it (below). | the check as reported; a publish this way ran 2026-12-09 |

Exempt from the manifest check, and never compiled on save or publish (as reported): a script with
no `tsconfig.json`, a draft with no TypeScript source (a `.d.ts` does not count), and a script set
`externallyBuilt` (its output is built somewhere else). A Vite build in a merge report's `static/` does not need it:
published with b6p, the build left the Vite files alone and did not trip (BlueStep Docs, BSJS →
Off-platform apps, "Publish a Vite build"). That setting is the
script's own, on the platform (set over `/gql`); b6p 1.0 has no flag for it and refuses an
`externallyBuilt` key in a deploy config (no source given; not re-run here).

On a `b6p script push` the build's diagnostics are warnings: the build still gets a manifest and
publishes (not re-run here). A plain type error is not reported at all; an import the build cannot
find is (TS2307), and `--fail-on-type-errors` fails the push on it (BlueStep Docs, b6p user
manual, "Scripts"). An error in a `.d.ts` file never counts. b6p 1.0 reports the build's
diagnostics as `typeCheckDiagnostics` (ERROR + WARNING count) and `typeCheckErrors` (no source
given; not re-run here).

**A commit made somewhere else is one you do not have locally.** After a `write_script_draft` or an
editor save, run `b6p script pull` before the next `b6p script push`, or the push stops at its
overwrite question (not re-run here). After your own push no pull is needed: b6p moves the local
draft forward by itself (the Docs pages above).

## The save gate: what else trips it

The Docs page "Script builds" has the gate and the `OUTPUT_DIFFERS` trip. Also, as reported and not
re-run here:

- Outputs that are the same program keep their old bytes.
- **An existing output cannot be parsed**, so it cannot be compared.
- **The build would delete the output of a source still in the script.**
- **A configuration the server's compiler no longer honours** (for example `target` ES5 or `module`
  AMD). Accepting never overrides this one.
- **New output would replace a file the script runs today** (`OUTPUT_SHADOWS`), such as an empty
  `scripts/app.ts` compiling in front of a hand-written `scripts/app.js`. Here only that output is
  withheld — the project's other outputs are written — and accepting never overrides it. Removing or
  renaming the hand-written file releases it.

Clearing a trip is the author's decision, not a retry: **accept the new output** (GraphQL
`acceptNewOutput: true` on the script update, or the editor's accept action), set the script
`externallyBuilt` when its output really is built elsewhere, or fix the configuration. Ask the user
before any of them: accepting changes what an untouched source runs. Tell the user which file and
why (`gate.problems`); do not loop on the write: rewriting the same source again trips again. From
web 26.11.09.01 a trip over output that looks bundled carries a warning that suggests
`externallyBuilt` (as reported).

## Other compile statuses

- `NOTHING_TO_COMPILE` — the script has no `tsconfig.json` (as reported).
- `BUSY`, `COMPILER_UNAVAILABLE`, `INPUT_INCOMPLETE`, `WRITE_FAILED`, `NOT_PERMITTED` — the compile
  did not run through; the source is saved, the old build kept (as reported).

## Publish refusals

A publish that is refused fails with the GraphQL error code `PUBLISH_REFUSED`, its reason in
`extensions.reason`, and changes nothing: `master` and the live version stay as they
were. b6p shows the reason in `publishRefusal` and `error` (the `b6p-push` skill, step 5). All of
this section is as reported; no refused publish was run here.

**A git script** publishes the draft commit it is given:

| Reason | Meaning | What to do |
|---|---|---|
| `BUILD_STALE` | a source changed after the build in the manifest; `extensions.publish.withheld` lists the stale files | push again: the platform rebuilds on every push |
| `BUILD_MANIFEST_MISSING` | the draft has TypeScript sources but no `.b6p-build.json`, or the build was not clean enough to get one | fix the build's ERROR diagnostics and publish again; a script built outside b6p needs its platform `externallyBuilt` setting |
| `BUILD_MANIFEST_INVALID` | the manifest cannot be read | push again: the platform writes a fresh one; never edit it by hand |
| `DRAFT_MOVED` | someone pushed to `draft` between the commit and the publish (`expectedDraftSha`) | pull, look at what came in, then publish again (the `b6p-push` skill, "Draft moved") |

**A WebDAV script** (only on a server without the git-only release) compiles first, against the
published copies of the scripts it imports, and publishes only when that compile is clean. The
reasons are the org's `PublishRefusalReason` enum (read on an org 2026-11; when each one fires is as
reported):

| Reason | Meaning |
|---|---|
| `GATE_TRIPPED` | the save gate holds back output of a project (see above) |
| `EMIT_WITHHELD` | `noEmitOnError` and errors in the project's own sources withheld its whole output (`compileDraft` reports the same status) |
| `ENTRYPOINT_MISSING` | the main entrypoint runs a compiled file today and the publish would leave none |
| `OUTPUT_SHADOWS` | new output would replace a file the script runs today (see the save gate) |
| `COMPILER_UNAVAILABLE`, `BUSY`, `INPUT_INCOMPLETE`, `WRITE_FAILED`, `NOT_PERMITTED` | the compile could not run through, or the user may not edit the script |
