---
description: Deep technical reference for BsJs (BlueStep TypeScript). Read when writing or modifying component code.
applyTo: "**/draft/scripts/**/*.ts"
---

# BsJs Development Reference

Deep reference for BlueStep TypeScript development. Critical rules live in `AGENTS.md`; this file covers patterns, APIs, and conventions that apply when actually writing code.

## Contents

- [Module structure](#module-structure)
- [The `B` object — core namespaces](#the-b-object--core-namespaces)
- [Reading and writing fields](#reading-and-writing-fields)
- [Patterns by script type](#patterns-by-script-type)
- [`info/` configuration](#info-configuration)
- [TypeScript configuration & Graal compatibility](#typescript-configuration--graal-compatibility)
- [Imports — never fabricate](#imports--never-fabricate)
- [TS narrowing pitfalls (Graal/Java types)](#ts-narrowing-pitfalls-graaljava-types)
- [Error handling](#error-handling)

## Module structure

```
<project-root>/
└── U######/                       ← Unit folder, created by `b6p script pull`
    └── ComponentName/
        ├── declarations/          ← platform-generated, DO NOT EDIT
        │   ├── B.d.ts
        │   ├── scriptlibrary.d.ts
        │   ├── Globals.d.ts
        │   └── index.d.ts         ← platform-generated field/query/form declarations
        └── draft/
            ├── scripts/           ← TypeScript source
            │   ├── app.ts         ← entry point
            │   └── <feature>.ts   ← split modules
            ├── objects/
            │   └── imports.ts     ← legacy artifact in older modules; not updated on pull
            ├── static/            ← MergeReport only: HTML, CSS, client JS
            └── info/
                ├── config.json
                ├── metadata.json  ← LEGACY: identifies component type, when present
                └── permissions.json
```

A project may contain multiple Unit folders, each with multiple components of varying types. **Module split convention:** split complex logic into focused files under `scripts/`. `app.ts` is the entry point.

**Multi-file components with ES imports are supported — and the import is the whole condition** (verified on a MergeReport, and again 2026-09 on an endpoint). A sibling file `export`s a symbol and `app.ts` pulls it in with a standard relative ES import (no file extension); the platform's build compiles each file to its own `.build/scripts/*.js` on every push and resolves the import at runtime. What does **not** work is a sibling that only declares top-level functions or consts and is never imported: TypeScript treats it as a script sharing globals with `app.ts`, so the code compiles and pushes clean, but the platform never loads that file and the first call fails at runtime with `… is not defined` — no earlier signal. Every runtime sibling must be reached through an `import` (type-only files are said to be safe either way, not re-run; the import rule is in the BlueStep Docs, REST (script) → "Endpoint scripts", and for a merge report's client files in BSJS → Merge reports, "File layout"). Use imports to split a large `app.ts` into focused modules:

```typescript
// scripts/cleanupDuplicates.ts
export function cleanupDuplicates(): void { /* ... */ }

// scripts/app.ts
import { cleanupDuplicates } from "./cleanupDuplicates";
```

## The `B` object — core namespaces

`B` exposes 25 members; the ones below are the most used. For anything else — `B.db`, `B.io`,
`B.util`, `B.crypto`, `B.mail`, `B.find`, `B.org` among them — read the component's own
`declarations/B.d.ts`.

### `B.net` — outbound HTTP

```typescript
const response = B.net.fetch("https://api.example.com/data", {
  method: "POST",
  headers: { "Content-Type": "application/json" },
  body: JSON.stringify({ key: "value" }),
  timeout: 30000,
});

if (response.ok) {
  const data = JSON.parse(response.body);
}
```

### `B.ai` — model access

Model access runs inside the platform and bills to the tenant: a call needs only a prompt, with
provider, model, and credentials coming from tenant configuration. Synchronous, like the rest of the
surface.

```typescript
const res = B.ai.call({
  flag: "my-component-purpose",
  systemPrompt: "You write a one-line summary. Output only the summary.",
  message: text,
});
```

Test `res.outcome` before you use `res.text`: a call over its spend limit does not throw, it
returns `outcome: "DENIED"` and an empty `text`. Agents, typed tools that fill Relate form entries,
spend limits by `flag`, audio input, and AI write provenance: BlueStep Docs, BlueStep.js (BSJS) →
The B API, "Call a model with B.ai".

### `B.time` — date/time

Use `B.time` for any date/time work. Native `Date` is not supported. `B.time` carries the Java
time classes (`ZonedDateTime`, `LocalDate`, `DateTimeFormatter`, …) plus a few helpers of its own
(`formatDate`, `calc`, `set`, …), but no `now()`, `format()` or `parse()` (`B.time.now()` throws
"Unknown identifier: now"; verified 2026-11).

```typescript
const fmt = B.time.DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm:ss");
const now = B.time.ZonedDateTime.now();
const formatted = now.format(fmt);
const parsed = B.time.LocalDate.parse("2026-05-15");   // ISO date
```

Format with `DateTimeFormatter.ofPattern(...)` and the value's own `.format(fmt)`. The declared
`B.time.formatDate(temporal, pattern)` works on an org on the newer platform release (verified
2026-11), but one org threw "Unknown identifier: formatDate" for it in 2026-10 (as reported, not
re-run here) — the publish type-check passes either way — so prefer the formatter. When a formula
seems to do nothing, read the script's error log first: a call on a name the object does not have
at run time throws a `TypeError` with "Unknown identifier: <name>", which stops the script unless it is caught. More such calls, and how to find
the error: BlueStep Docs, BlueStep.js (BSJS) → The B API, "Mistakes that fail without an error"
("Unknown identifier" when the script runs).

#### Dates: reading, writing, and shipping to a browser

Three silent-failure facts — wrong output, not an error:

- **Writing a date-time field BY STRING goes through `.dateTimeVal(string)` and takes
  `M/D/YYYY h:mmAM`; an ISO 8601 string fails with a `FieldValidationException`.** The ISO
  `parse("2026-05-15")` example above primes exactly the wrong instinct — parse formats and
  string-write formats are different things. The accepted form has slashes, a four-digit year
  and an optional 12-hour time with no seconds and no space before the meridiem (e.g.
  `7/30/2026 2:05PM`); the pattern makes a leading zero optional. `.val(string)` is not a way
  in: `.val()` takes a `ZonedDateTime` and throws a `ClassCastException` on any string.
  `addSearch` query values follow their own rules. (All of it: BlueStep Docs, BlueStep.js
  (BSJS) → Dates, times and ids.)
- **Raw serialized date values use a 0-indexed month** — `6` = July in stored/serialized form
  (e.g. the XMLEncoder `xml` blobs `formRows` returns; see
  `reference/mcp-read-multi-entry-forms.md`). This does **not** apply to `B.time`/`java.time`
  values — `getMonthValue()` is 1-indexed (BlueStep Docs, BlueStep.js (BSJS) → Dates, times and
  ids). A one-month misread
  survives review; know which surface you're reading.
- **`ZonedDateTime.toString()` is NOT valid ISO 8601** — it appends the zone id in brackets
  (`2026-07-30T12:00:00-06:00[US/Mountain]`), and a browser `new Date(...)` on that returns
  `Invalid Date`. Rule: **emit `.toInstant().toString()` for any browser consumer.** The
  server-side value looks correct in a log; the failure only surfaces in the browser. (Zone
  handling: BlueStep Docs, BlueStep.js (BSJS) → Dates, times and ids.)

### `B.queries` — query objects

Queries are defined on the platform and exposed in `declarations/index.d.ts` (platform-generated). Reference them only after pulling.

A query wired into the script — e.g. via the MCP `script_queries` ADD with a `groupId`, or the UI's
query-group import — is a **bare global const named after the group variable**, typed as a
`RecordQuery`. Iterate it directly; there is no `execute()`:

```typescript
// declarations/index.d.ts shows: declare const projectTracker: RecordQuery_projectTracker
projectTracker.forEach(record => {
  // record.forms.<form FID> ...
});
```

`B.queries` itself holds the queries' **metadata**, not their records. To run a query that is not
in the import config, look it up by FID and call `query()`. `byFID` is read with brackets, not
called as a function (BlueStep Docs, BlueStep.js (BSJS) → Forms and queries, "Read a query and
its records": a query run by hand):

```typescript
B.queries.byFID['<query FID>'].query().forEach(record => { /* ... */ });
```

Check `declarations/index.d.ts` for the bindings your script actually has — identifiers come from
declarations, never guessed. (`reference/import-scope.md` covers import *scoping* — current-record
vs named-query; this section covers the resulting *binding shape*.)

**Unit scoping:** queries run in the current unit by default. `query()` takes a unit to run
elsewhere, and `clearSearchAndSort()` resets a query's filters before you reuse it:

```typescript
B.queries.byFID['<query FID>'].query(otherUnit).forEach(record => { /* ... */ });
projectTracker.clearSearchAndSort();
```

### `B.exports` — cross-formula data

Used to pass data between formulas in the same execution context.

```typescript
B.exports.totalScore = computeScore();
B.clearExports();            // when starting fresh
```

### `B.user` — current user

`B.user` is `null` when nobody is signed in. A scheduled or on-demand run is not that case: there `B.user` is a user named `System User` with no record (BlueStep Docs, BlueStep.js (BSJS) → The B API, "Read the signed-in user"). Guard for both:

```typescript
if (B.user) {
  const userId = B.user.id;
}
```

### `B.commit()` — manual transaction commit

The platform calls `B.commit()` automatically when the script finishes. Only call it manually when:

- You need a newly created entry's ID before the script ends.
- You need post-saves to fire before subsequent reads.

`commit()` is declared only on the commitable `B` types (endpoints, on-demand and scheduled
formulas). A post-save's `B` is a `CurrentRecordB`, which has none.

```typescript
// someForm: a multi-entry form bound by its FID (a top-level variable in declarations/index.d.ts)
const newEntry = someForm.newEntry();
newEntry.fields.name.val("test");
B.commit();
const id = newEntry.id().shortId();   // the real id only after commit; "0" before (BlueStep Docs, BlueStep.js (BSJS) → Dates, times and ids)
```

`B.commit(messagesConsumer)` returns an Optional that held `true` when something was saved and was
empty when nothing was (BlueStep Docs, BlueStep.js (BSJS) → The B API, "Commit your writes"). It
called the consumer with `null` when there was no message, so a consumer that loops its rows threw inside `commit()` after the data was
already saved. Guard the consumer for `null`, and treat only an explicit `false` or reported rows as
a failure. A later `B.net.sendMessage(msg, true)` cannot undo a commit that already ran.

How a formula refuses a save or a delete with `B.net.sendMessage(message, true)`, and what the
person sees, is in the BlueStep Docs, Best practices → "When formulas run during a save". Not on
that page yet: a refusal with no `throw` left nothing in the script's error log (pre-save, post-save
and pre-delete formulas, run 2026-12-09), so do not look there for it.

## Reading and writing fields

### Read

Fields hang off the entry's `.fields` object (`entry` here is a form entry: a bound single-entry
form, or one entry of a multi-entry form).

```typescript
const value = entry.fields.fieldName.val();                    // current value, or null
const exportValue = entry.fields.statusField.optSelected()     // single-select export value
  .map(o => o.exportValue()).orElse("");
const all = entry.fields.tagsField.selectedExportValues();      // multi-select: list of export values
```

`.val()` on an empty field gives `null` for a number, a date or a single-select, `""` for text, an empty list for a multi-select and `false` for a checkbox nobody ticked. When a field may be empty, prefer the Java-optional accessor with a default instead of null-checking the raw value:

```typescript
const name = entry.fields.nameField.opt().orElse("");   // string, never null
const score = entry.fields.scoreField.opt().orElse(0);
```

Projects compile with `strictNullChecks` on, but not the full `strict` flag (see "TypeScript configuration & Graal compatibility"), and a value typed `any` slips past null checks anyway — so `.opt().orElse()` plus explicit annotations are the main defense against silent `null`/`undefined` bugs.

### Write

Do not call `.writable()`. Field writability is configured on the platform — if the field is not configured as writable for this script type, the write will throw at runtime. Write directly:

```typescript
entry.fields.nameField.val("new value");                    // scalar fields: val(newValue)
entry.fields.statusField.setByExportValue("active");        // select fields: pick by export value
entry.fields.tagsField.setByExportValue("priority");        // multi-select: check an option
entry.fields.tagsField.setByExportValue("legacy", false);   // multi-select: uncheck an option
```

### Multi-entry forms

```typescript
// someForm: a multi-entry form bound by its FID — a top-level MultiFormRecord (a list of the
// record's entries) in declarations/index.d.ts
someForm.forEach(entry => {
  entry.fields.field.val("value");
});

const newEntry = someForm.newEntry();
newEntry.fields.name.val("new");

oldEntry.entry().delete();   // oldEntry: an existing entry; not oldEntry.delete(), which fails with
                             // "Unknown identifier: delete" (BlueStep Docs, BlueStep.js (BSJS) → Forms and
                             // queries, "Create, find and delete an entry")
```

## Patterns by script type

Formulas (post-save, OnDemand / field, scheduled) run as bare top-level statements. No wrapper
function is needed (nothing calls a `main()`), and a bare `return` is not valid: the formula
publishes, then fails when it runs (seen on a pre-save formula; BlueStep Docs, BlueStep.js (BSJS) →
Formulas, "Write a formula").

### Post-Save

Runs after a record is saved. Use `justCreated()` to distinguish new vs. updated records. There is
no `curEntry` global: reach the saved entry through its form, bound by its FID, and call
`justCreated()` on the underlying `Entry`.

```typescript
// myForm: the saved form, bound by its FID (a top-level variable in declarations/index.d.ts)
if (myForm.entry().justCreated()) {
  sendWelcomeEmail();
} else {
  syncToExternal();
}
```

### Endpoint

Receives an HTTP request, returns a response. Everything hangs off **`B.net.request`** and
**`B.net.response`** — there is no bare `request`/`response` global; the HTTP objects hang off
`B.net`. (Wired imports can bind other globals — e.g. a query group's bare const, see `B.queries`
above — but the HTTP surface is only ever reached through `B.net`.)
Every member is a **method**: there are no settable properties, and the setters are **fluent**
(`status(400).contentType("text/plain")`). **Set `contentType` before writing the body. Use exactly
one output method per request** (`out`, `stream`, or `redirect`). The output-channel rules — `B.out`
vs `response.out()`, and why `status()`/`contentType()` belong in try/catch (they throw
`IllegalStateException` once the response is committed) — are in the BlueStep Docs, REST
(script) (writing the response); `request.method()` is a call, not a property (the same
section, reading the request).

`scripts/app.ts` runs top-down when the request comes in: no `run()` wrapper, and keep every
`const`/`let` above the code that uses it (BlueStep Docs, REST (script): constants above the
code that runs).

Pin every query's unit on each request (`gotchas/recordquery-session-unit.md`): a query runs in the
caller's session unit, so a "This Unit Only" query called from a session in another unit returns
another unit's record (and its `optById` comes back empty). Pick the record by id after pinning,
never by `[0]`.

```typescript
const action = B.net.request.optParameter("action").orElse("");
switch (action) {
  case "list": listAll(); break;
  case "get":  getOne();  break;
  default:     badRequest();
}

function listAll(): void {
  B.net.response.contentType("application/json; charset=UTF-8");
  B.net.response.out(JSON.stringify({ items: getItems() }));
}

function badRequest(): void {
  // fluent — methods, not properties. Safe here (nothing written yet); once output may have
  // started, wrap status()/contentType() in try/catch (BlueStep Docs, REST (script)).
  B.net.response.status(400).contentType("text/plain");
  B.net.response.out("Unknown action");
}
```

#### Streaming (large responses)

NDJSON pattern for streaming large datasets. `stream()` **takes a callback and returns void** — it
never returns a writable (`binaryStream(...)` has the same callback shape):

```typescript
// largeQuery: a query, named as it was wired (a top-level variable in declarations/index.d.ts)
B.net.response.contentType("application/x-ndjson");
B.net.response.stream(out => {
  largeQuery.forEach(record => {
    out.write(JSON.stringify({
      id: record.id().shortId(),
      name: record.forms.someForm.fields.name.val(),
    }) + "\n");
  });
});
```

A record has no field properties of its own: its id is the method `record.id()`, and a
single-entry form's fields are `record.forms.<form FID>.fields`. A multi-entry form is a list of
entries: `record.forms.<form FID>.forEach(entry => entry.fields...)`.

#### Redirect

```typescript
B.net.response.sendRedirect("/some/path");
```

Use `sendRedirect()` in endpoints — `redirect()` also exists but the platform's own docs say it
"may or may not work consistently" in an endpoint and point at `sendRedirect()` instead.

### MergeReport

Backend logic in `scripts/`; **frontend in `static/`** (R3). `scripts/app.ts` runs top-down (no
`run()` wrapper). It renders by assigning the HTML string to `B.out`, and adds extra content to the
page through `B.net.pageContent(key)`:

```typescript
B.net.pageContent("myReportScripts")       // key: content under a key already used is not added twice
  .HEADER_SCRIPTS_BOTTOM()                  // where in the page it goes
  .addContent(`<script>/* ... */</script>`)
  .insert();
B.out = renderMain();                       // renderMain: your own function returning the HTML
```

### OnDemand / Field Formula

OnDemand formulas run on the **task pod** — well-suited for heavy or long-running work because they keep load off production pods. Trigger them asynchronously and let the result land in a record the caller can poll or react to.

**Critical latency caveat:** OnDemand has a ~5 second scheduler-queue delay before it starts, by design. This is fine for background / async work. It is the wrong tool for anything on a user's synchronous wait path — if a user is waiting for a response, an OnDemand hop adds ~5 s of irreducible latency before the work even begins. Prefer a synchronous task-pod **Endpoint** for user-facing create or update paths.

**Its log is on the task server.** `read_log` looks on each server and says which one had the
log: on 2026-12-09 it returned the lines of a run on the task server. A log is kept on the server
that ran the script and is lost when that server is replaced, so "No out log found" for a run
that happened can mean the log is gone, not that the script did not run. Then read the run's
output in the platform's log viewer (the Out Log / Error Log links on the script's page), or ask
the user to paste it. See the BlueStep Docs, Agent user manual → "Platform tools over MCP", and
[gotchas/merge-report-console-logs.md](gotchas/merge-report-console-logs.md).

**How an OnDemand is triggered:** in RelateScript, `runFormula("name")` / `System.runFormula("name")` — the **named** form — IS the trigger: calling it dispatches the named OnDemand formula to the task pod, detached from the current save transaction (and subject to the ~5 s queue delay above). Confirmed by the platform team. The call never executes the target inline/synchronously within the save, so there is nothing to "make async" on the caller's side — do not caution users about it.

The generated BsJs declarations have no global no-arg `runFormula()`: the only `runFormula` is the
`FormEntry` method below, and it takes a formula id. Do not write a bare `runFormula()` in BsJs.

**Invoke ANOTHER on-demand formula with a payload** — from a `FormEntry`, `runFormula(fid)`
  returns a **`FormulaScheduler`** builder:

  ```typescript
  // myForm: a form bound by its FID (a top-level variable in declarations/index.d.ts)
  try {
    const refusal = myForm.runFormula("<formula-fid>")
      .message(JSON.stringify({ recordId: myForm.id().shortId(), action: "recalc" }))
      .start();
    if (refusal) console.warn(`On-demand not scheduled: ${refusal}`);
  } catch (e) {
    B.io.printStackTrace(e);   // target formula does not apply to this record
  }
  ```

  **Handle both ways it can fail.** `runFormula(fid)` checks that the target OnDemand formula
  applies to the current record (working unit, record types, must-have categories), and on a
  mismatch it has been reported to throw (`IllegalStateException` from the `FormulaScheduler`
  constructor) before `.start()` runs. `.start()` can also refuse without throwing: its
  declaration says it returns `null` when the formula is scheduled and an error message when it
  is not — for a time in the past, a unit or category mismatch, or another configuration rule.
  So wrap the whole chain in try/catch (in a post-save formula an unguarded throw fails the
  user's save) and check the returned string.

  What the applicability check means for the target formula:
  - Its record types must cover **every** record type it is started from, even when it never
    reads the calling record.
  - Check its **Working Unit** (`baseUnit`), not `unit` — the two can differ, and the check has
    been reported to use `baseUnit` (as reported 2026-09, not re-run here). Read both over GraphQL:
    `remoteObject(id: "<formula id>") { ... on ScriptFormula { unit { id } baseUnit { id } includeSubUnits } }`.
  - `FormulaScheduler` has no dedup key: every `.start()` is a separate run in its own transaction,
    after the caller commits. Several saves close together can start several runs, so a
    read-then-write upsert in the target can create duplicates — make it collapse duplicates it
    finds rather than throw on them.

  `.message(str)` attaches the payload; the invoked formula reads it on its side as `B.message`
  (its `B` is an `OnDemandB`). `.start()` enqueues it on the task pod (subject to the ~5 s scheduler delay above).
  The builder also has `.schedule()` and `.expireBy()` (see `FormulaScheduler` in
  `declarations/B.d.ts`). This is the core mechanic of a trigger → async-builder multi-formula
  pipeline. How the target formula acquires the name that resolves it:
  [reference/fid-alternate-identifier.md](reference/fid-alternate-identifier.md).

### Scheduled / cron

`B.user` is null. Use stored credentials or hardcoded service identities, and guard accordingly.

```typescript
if (B.user) {
  console.warn("Scheduled script should not have a user context");
} else {
  doScheduledWork();
}
```

### WebSocket push

```typescript
B.io.sendMessage({
  channels: [channelId],
  data: JSON.stringify({ type: "update", payload: data }),
});
```

`sendMessage` takes one settings object: `channels` and `data` (a string) are required;
`permissions` (user or group keys) and `crossOrganization` are optional. The page listens with
`bsmsg.listen({ channels: [...], onMessage: msg => ... })`.

## `info/` configuration (legacy)

> **`draft/info/` is deprecated platform behavior and is absent from most components.** Newly-created
> formulas never get one — that configuration now lives on the component's **setup page**, readable
> through the gateway MCP `inspector` tool (BlueStep Docs, Agent user manual → "Platform tools over
> MCP"; how to reach a tool: `conventions/mcp-platform-authoring.md`). Components created
> years ago still serve it. So read this section as *how to interpret an `info/` folder you were
> given*, never as a folder you should expect, require, or create locally. The canonical rule is in
> [b6p-platform.md](b6p-platform.md).

### `config.json` (on a component that ships `info/`)

```json
{
  "language": "BsJs",
  "entryPoint": "scripts/app.ts"
}
```

### `metadata.json`

Identifies the component type. Examples:

- `"triggerType": "POST_SAVE"` — post-save
- `"triggerType": "ENDPOINT"` — endpoint
- `"triggerType": "ON_DEMAND"` — on-demand
- `"triggerType": "SCHEDULED"` — scheduled

### `permissions.json`

Defines who can execute / view this component. Managed on the platform; usually pulled, rarely hand-edited.

## TypeScript configuration & Graal compatibility

### tsconfig and strict mode

Each component has a `draft/tsconfig.json`. It turns on **`strictNullChecks`** and `alwaysStrict`
but sets no `strict` key, so the other strict checks (`noImplicitAny` among them) are off and the
compiler will *not* catch every type error — compensate with `.opt().orElse()` and explicit type
annotations. The main settings of a pulled one:

```json
{
  "include": ["../declarations/index.d.ts", "scripts/**/*.ts"],
  "compilerOptions": {
    "lib": ["ESNext"],
    "target": "ES2020",
    "module": "ESNext",
    "moduleResolution": "Classic",
    "alwaysStrict": true,
    "strictNullChecks": true,
    "outDir": ".build"
  }
}
```

Do not run `tsc` locally. With b6p 1.0 the **platform** builds every push, plain or publish, and b6p moves the local `draft/` to the build commit; only a publish (`b6p script push --snapshot`) makes that build live. Diagnostics are warnings (exit `0`) unless `--fail-on-type-errors`. A save through the gateway MCP (`write_script_draft`), GraphQL or the platform editor is compiled by the platform since web 26.11.09, behind a save gate that can hold the new output back: BlueStep Docs, Agent user manual → "Script builds", and `reference/server-side-compile.md` for what the Docs do not have yet.

### Graal compatibility (server-side)

Server-side BsJs runs on **GraalVM**, not Node. Avoid relying on the newest language features there:

- Stage-3 / very new ECMAScript proposals
- Newer `Intl` APIs
- `WeakRef` and `FinalizationRegistry` (limited support)

Server-side `B.net.fetch` is **synchronous** — no `await`/Promise round-trip (see "`B.net` — outbound HTTP"). The `async`/`await` and browser `fetch().json()` patterns apply only to client JS shipped in a MergeReport's `static/`, which runs in the browser under normal compatibility rules.

## Imports — never fabricate

Query, form, and field references must exist in **the component you are editing**'s `declarations/index.d.ts` **before** you reference them in code. Form-field imports are per-component — another component's declarations file tells you nothing about this one. If a name is missing:

1. Add it to **this component's** form-import config on the platform.
2. Run `b6p script pull "<DAV URL>"` to update this component's declarations.
3. Then reference it in TypeScript.

Hallucinating an import name is **not** caught at publish either: the build's `Cannot find name` diagnostics are warnings, so the fabricated name just joins the benign noise and the broken code ships. Verify every name against `declarations/index.d.ts` before using it — that check is the only gate.

## TS narrowing pitfalls (Graal/Java types)

Some TypeScript patterns fail silently with the Java types exposed by `B` (especially `Java.Time.Instant`, `Java.Time.ZonedDateTime`, and any `Optional`-like interface). Avoiding them upfront saves edit → diagnostic → fix cycles.

### Narrowing broken in closures

**Anti-pattern:**

```typescript
let latest: Java.Time.Instant | null = null;
collection.forEach((item) => {
  const inst = item.getInstant();
  if (!latest || inst.isAfter(latest)) {  // ❌ TS narrowing collapses to `never`
    latest = inst;
  }
});
```

TypeScript cannot guarantee that the captured variable is still non-null when the next line of the callback executes, so it collapses the type to `never` and `.isAfter()` stops existing.

**Solutions, in order of preference:**

1. **Compare primitive values** (best): avoid the nullable union entirely by using epoch millis, ISO strings, or a sentinel value.

   ```typescript
   let latestMs = -1;
   collection.forEach((item) => {
     const ms = item.getInstant().toEpochMilli();
     if (ms > latestMs) latestMs = ms;
   });
   ```

2. **Local alias with explicit type** (when the Java type must be kept): capture the variable in a `const` with the declared type before the comparison, forcing TS to re-narrow within the local scope.

   ```typescript
   let latest: Java.Time.Instant | null = null;
   collection.forEach((item) => {
     const inst = item.getInstant();
     const prev: Java.Time.Instant | null = latest;  // explicit alias
     if (prev === null || inst.isAfter(prev)) {
       latest = inst;
     }
   });
   ```

3. **Accumulate then reduce**: when the above feels forced, `forEach` into an array and sort/reduce outside the loop.

### Symptoms to recognize

- `Property '<x>' does not exist on type 'never'.` inside a callback that captures a nullable `let`: 99% of the time this is this pitfall.
- "Works the first time but breaks after refactoring to multi-step": suspect broken narrowing.

## Porting from RelateScript

Some RelateScript names do not exist in BsJs, and the publish build does not catch them — they
fail only at runtime:
- `log` → `console` (see Error handling below).
- `isGlobalUser()` → `isGlobalSuper()` for a global super user, or `isGlobal()` for any global
  account (`isGlobalReseller()` / `isGlobalNonReseller()` narrow it). All are `User` methods.

## Error handling

The platform surfaces uncaught exceptions in the script log. Log with `console` (declared in
`declarations/console.graal.d.ts`); `log` is a RelateScript global and does not exist in BsJs.
A MergeReport's `console.log` lines go to its Out log and `console.error` lines to its Error log,
read with `read_log` (BlueStep Docs, Agent user manual → "Platform tools over MCP"); a pagelet
embed has been reported to write none — see [gotchas/merge-report-console-logs.md](gotchas/merge-report-console-logs.md).
Patterns:

```typescript
try {
  const response = B.net.fetch(url, { connectionTimeout: 5000, readTimeout: 5000 });
  // code() can read 0 on success; only >= 400 means failure (gotchas/fetched-resource-code.md)
  if (response.code() >= 400) {
    console.error(`Upstream returned ${response.code()}: ${response.message()}`);
  } else {
    handleBody(B.io.fromInputStream(response));   // handleBody: your own function
  }
} catch (err) {
  console.error("Fetch failed");
  B.io.printStackTrace(err);   // stack trace when err is a Java throwable
}
```

For endpoints, prefer explicit status codes over throwing:

```typescript
if (!validInput) {
  B.net.response.status(400).contentType("application/json; charset=UTF-8");
  B.net.response.out(JSON.stringify({ error: "invalid input" }));
} else {
  handleRequest();   // your own function
}
```

An endpoint body is top-level code, so there is no `return` to stop early (tsc refuses it): use
`else`, or put the work in a function and `return` from that.
