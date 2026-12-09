---
description: "The single shared procedure for a [PLATFORM] authoring/wiring op via the bundled platform-gateway MCP — connection check, org resolution, tool mapping, approval echo, execute, declaration read-back — plus the supported tool set, create-time rules for queries/views, and the verified quirks list (option lists, record types, script type/schedule/identifier/categories, read_log needing ORG_LOGS). Load when about to add an import (query/form/field/MEFR) to a script, create a form/field/option-list/view/record-type/MEFR/script object, change a script's settings, or read a script/org log via the gateway MCP. Units, records and form rows: reference/units-records-form-rows.md."
---

# MCP `[PLATFORM]` authoring / wiring procedure

This page **is** the flow. Every entry point points here and none restate it (no-duplication invariant).
It covers **authoring / wiring only** — adding an import (query / form / field) to a script, or creating
a form / field / option-list / view / record-type / MEFR / script object (`create_script`), and changing a script's settings. Units, records and form rows are in [../reference/units-records-form-rows.md](../reference/units-records-form-rows.md). It **never**
writes script source and **never** pushes or publishes: component **sync (pull / push / audit) stays on
the `b6p` CLI**, permanently. See
[docs/decisions/platform-mcp-integration.md](https://github.com/Bluestep-Systems/bluestep-ai/blob/main/docs/decisions/platform-mcp-integration.md).

Connection is the **bundled gateway MCP** — a single global HTTP server (`bluestep-gateway`, shipped in the
plugin's `.mcp.json`, authed by the platform token it gets from `b6p` when it connects) that **relays** to every org the token is authorized for. It
is a **relay facade** exposing four meta-tools, not a flat aggregation of each org's native tools:

- `mcp__plugin_bluestep-tools_bluestep-gateway__available_tenants` — a curated directory of AI-enabled orgs
  (`orgKey` / `name` / `defaultHost`).
- `mcp__plugin_bluestep-tools_bluestep-gateway__list_org_tools` — the inner tool set (with schemas) for a
  given org.
- `mcp__plugin_bluestep-tools_bluestep-gateway__describe_tool` — one inner tool's schema, when you know its
  name.
- `mcp__plugin_bluestep-tools_bluestep-gateway__invoke_org_tool` — run one inner tool against one org:
  `invoke_org_tool(org, tool, arguments)`, where `org` is a **U-number** orgKey (`U` plus digits).

Every per-org authoring/discovery tool (`script_queries`, `list_forms`, `get_script_declarations`, …) is
reached **through** `invoke_org_tool` — the native `mcp__bluestep-<subdomain>__<tool>` per-org namespaces no
longer exist.

**How to read the dates in this page.** A `(verified YYYY-MM)` marker records when a behavior was last
confirmed live. Fixes ride platform versions, so an org on an older version may still show a behavior
marked fixed here — and vice versa. **An old date never licenses skipping a bullet**: the workarounds are
harmless when the underlying bug is fixed (an extra read-back, an explicit param, a solo UPDATE), so
follow them regardless. Only drop a UI hand-back when a **read-only** probe on the target org shows the
behavior changed — never re-verify with a mutation.

## One procedure, five entry points

Steps 2–6 are identical everywhere. Only the ends differ:

| Entry point | Step 1 (trigger) | Step 7 (bookkeeping) |
| --- | --- | --- |
| `/spec-execute` | a `[PLATFORM]`-prefixed task | mark `[x]` in `tasks.md`, STOP |
| `/quick-task` | a small change needs a platform op | none (no checkbox) |
| `/b6p-propagate` | a step of a propagation or refresh plan (create, wire, config) in one target org | tick that target's lines on the task card |
| Close-out (`conventions/close-out.md`) | a task card update or a new task, reached from a task skill's last step | none |
| Free conversation (no skill) | a plain request ("add the `allStaff` query to this component") | none |

**Mark `[x]` only when spec-driven.** Conversationally there is no checkbox — do not invent one.

## The steps

### 1 — Trigger (per entry point)

You are about to do a platform authoring/wiring op — from a `[PLATFORM]` task, a `/quick-task`, or a plain
request. That is what brings you here.

### 2 — Connection check

Ask: **are the gateway tools live in this session?** Key off *actual* tool availability now —
specifically `mcp__plugin_bluestep-tools_bluestep-gateway__available_tenants` and
`mcp__plugin_bluestep-tools_bluestep-gateway__invoke_org_tool`.

- **Not connected** → run `b6p --json auth status --check` (it asks the gateway whether it takes `b6p`'s
  token, never prints it). The fix is: **enable the `bluestep-tools` plugin, store the token in `b6p`
  (`b6p auth login` or `b6p auth set`, b6p 1.8.0 or newer), then reconnect the gateway** (`/mcp` in Claude Code, or a new session; a new session
  in Codex). The gateway gets its token from `b6p` when it connects, so a `b6p` that is missing, too old or
  signed out is the most likely cause (the bundled server can't authenticate); the check's `reason` and
  `/b6p-setup`'s `references/platform-token.md` say which. On Cursor the gateway still reads the
  `B6PT_TOKEN` environment variable. Never run `b6p auth mcp-headers` yourself: it prints the token.
  **Fresh-session caveat:** a just-enabled plugin's MCP tools register only after a
  **restart** (`/reload-plugins` in Claude Code; in Cursor/Codex, start a fresh session after enabling) — enabling now will **not** load the tools into *this* session, so the
  op cannot continue until the user restarts and re-asks. If the user wants to proceed immediately, fall
  back to the **human hand-back** (they add it in the BlueStep UI, then `/b6p-pull`). **Never** fail
  silently or half-apply.
- **Connected** → continue to step 3.
- **Connected, but a specific org's op fails with a `404` from its `/mcp` endpoint** → that org does
  **not** expose the platform MCP (commonly the case for customer / non-BlueStep-internal orgs). This is a
  per-org exposure gap, **not** a gateway-connection problem — do **not** retry. Request MCP enablement for
  that org from BlueStep; until then fall back to the human hand-back (author in the BlueStep UI, then
  `b6p script pull`).
- **Connected, but an org's op fails with a `403` whose body says `AI tools are disabled for this organization`** →
  an **org-level setting**, not a credential fault (surfaces as a gateway `DOWNSTREAM_ERROR`: `The org at
  <host> answered HTTP 403: {"error":"AI tools are disabled for this organization"}`; verified live
  2026-08). The platform token is global across every org, so **never rotate or re-issue it over this
  error** — a "fresh token" fixes nothing here and breaks every session using the old one. Ask BlueStep to
  enable AI tools for that org; until then fall back to the human hand-back, same as the `404` case.
- **Connected, but every org answers `401` ("AI authentication failed")** → the problem is the
  token/account, not the orgs. The gateway only checks that the token is valid, so `available_tenants`
  still works — but each org checks whether the **account behind the token** is still authorized, and
  it no longer is (typical cause: the account's global super access was removed). Do **not** request
  org enablement and do **not** try more orgs — a `401` from every org is never a per-org problem (a
  `404` from one org is; see above). To confirm: open the screen the token was created on (Tools →
  Organization Admin → Super tab → Global Users → your account → Access Tokens) and check the token's
  Expires and Scopes. **If you can no longer reach that screen, that is itself the confirmation** —
  the access the token depends on is gone. The fix is restoring the account's access or issuing a
  token under an authorized account — not MCP enablement.
- **One token, one place.** The gateway and the b6p CLI use the same platform access token (`b6p_g_`, `b6p_t_` or the older `b6pt_`):
  `b6p auth login` or `b6p auth set` stores it encrypted in `~/.b6p/`, and the gateway gets it from `b6p` each time it
  connects. A `b6p` call that fails with a `401` means the same as here — the stored token expired or its
  account lost access — so check the token screen above, or `b6p auth status --check`. To replace it, the user runs one of these in their own terminal (each prints or stores a credential, so never run them yourself): `b6p auth login` again for a browser sign-in, or
  `b6p auth token rotate` (a refreshable token) or a new token with `b6p auth set`; the gateway picks it
  up at its next connect or after its next refused call, with no restart (Cursor: update the
  `B6PT_TOKEN` variable too).

### 3 — Resolve the target org (to a U-number)

The `org` param is a **U-number** orgKey (`U` plus digits) or a bare number. Resolve in this order:

1. **Task/user supplies a U-number** (or bare number) → use it directly.
2. **Else call `available_tenants`** and map the named subdomain / display name to its `orgKey`.
3. **`available_tenants` is a curated directory, NOT the reachable set** — whether an org is reachable
   is decided per-token by that org itself, and orgs your token is authorized for stay reachable by
   U-number even when unlisted. So if the org is **not** listed, do
   **not** conclude it's unreachable — **ask the user for its U-number** (or derive it, e.g. from
   the `schema=U…` line of `read_log` with `scope: ORGANIZATION`, which needs the `ORG_LOGS`
   endorsement — see Read-only discovery below), then relay. Only a `defaultHost: null` on a **listed**
   tenant means genuinely unreachable — don't `invoke_org_tool`; request MCP enablement for that org from
   BlueStep, and until then fall back to the human hand-back (author in the BlueStep UI, then `b6p script pull`),
   same as the 404 case in step 2.

If ambiguous or multiple candidates → **ask**; never guess which org to mutate.

### 4 — Map the op to an inner tool

Every op runs as an **inner tool** through the facade:
`invoke_org_tool(org, tool, arguments)`. Determine the inner `tool` + `arguments` from:

- an optional inline **`op:` hint** — e.g. `op: script_queries(action=ADD, scriptId=…, queries=[{queryId: …, groupId: allStaff}])` — if the task
  supplies one, or
- the free-text description otherwise.

Inner-tool **schemas are no longer surfaced natively** (the harness sees only the 4 meta-tools). When you
need an inner tool's input schema, call **`list_org_tools(org)`** and read it from there. **Per-org tool
sets vary** (two orgs checked side by side served 76 and 80 tools) — always `list_org_tools` for the
resolved org rather than assume a fixed catalogue. When you already know the tool's name, `describe_tool(org,
tool)` returns just that schema, or `TOOL_NOT_FOUND` when the org does not serve it.

Use **read-only discovery** to fill/validate args before mutating — each via `invoke_org_tool`, e.g.
`invoke_org_tool(org, tool:"list_applicable_forms", arguments:{…})`. Read-only inner tools:
`list_applicable_forms`, `list_applicable_fields`, `list_field_access`, `describe_form`, `list_forms`,
`list_option_lists`, `list_views`, `list_record_types`, `lookup_script_by_name`, `list_script_scope`, and
the `get_*` readers.

**If the mapping is ambiguous** (unsure which inner tool or which args) → **STOP and ask**. Never guess a
mutation.

### 5 — Approval echo (mandatory)

Ask in plain words and **wait for an explicit yes** in the main session. Most people who approve
cannot read the call's JSON, so the summary is what they decide on, and the call itself is shown
only when they ask for it:

1. **What changes**, in the words of the person's own work — "add the staff lookup to the Provider
   Dashboard report", not the tool name or ids.
2. **Which org**, by its display name.
3. **What can't be undone** through the tools, if anything (a delete, or a schema change with no MCP
   inverse), or that it can be undone.
4. **The choices that matter** that were made for them: field types, who gets access, what is left
   out on purpose.

Keep it to two or three short lines; a batch gets one line per change — e.g.:

> Add the staff lookup query to the Provider Dashboard report on <org name>, as `allStaff`, so the
> report can find each user's staff record. This can be undone (remove the query again).

**The summary is complete.** Everything the call creates, changes or removes is in it, in words:
each field by its label and kind ("a yes/no box", "a number with two decimals"), access by who
("nobody but org admins can open it"), never by ids, tool names or JSON. A change the summary does
not say is a change the user did not approve, so the call that runs holds nothing more than the
summary says.

**The exact call on request.** Do not print the `invoke_org_tool` call, its arguments or any JSON
in the question. When the user asks for it ("show me the call", "what exactly runs?"), print it in
a code block — org as U-number and display name, tool, arguments — and ask again:

```
invoke_org_tool → org=U<number> (<org name>), tool=script_queries, arguments={ scriptId: "…", action: "ADD", queries: [{ queryId: "…", groupId: "allStaff" }] }
```

Two cases always show the call under the summary, since the approval there covers a list of calls
someone will check line by line: a `/b6p-propagate` plan (below), and a user who has asked in this
session to see the calls.

This is the **key mitigation** for losing the native per-tool approval surface: behind `invoke_org_tool`
the harness sees one generic tool, so the echo is the only place the human hears what will change in
which org. Required at **every** entry point, conversational included.

- Denial → leave the task `[ ]`, report, stop.
- A multi-op task may take **one** approval covering the batch — except destructive ops and
  no-MCP-inverse schema ops (`create_mefr`, `record_type`, …), which get individual echoes; report each
  result.
- **A plan is an echo.** A propagation plan (`/b6p-propagate`) may take **one** approval for one
  target org when it lists, in order, every concrete inner call that will run there (org, tool,
  arguments, `expectedVersion`), and marks each no-MCP-inverse create as having no undo through the
  gateway. The approval covers exactly the listed calls: a call that is not in the plan, a changed
  argument, or a second org needs its own yes. The one exception is the rollout's later targets:
  once the first target has landed, targets whose plans have the same shape may be approved together
  in one yes that names every target and shows each one's ids and versions (`/b6p-propagate`'s
  `references/plan.md`, section 7). Destructive ops (deletes, a `REPLACE` of
  permissions) still get an individual echo.

### 6 — Execute + declaration read-back

Run the op via `invoke_org_tool(org, tool, arguments)`; the org authorizes on its own authority. Then, **if
the op wired an import**, call **`invoke_org_tool(org, tool:"get_script_declarations", …)`** and read the
result. The read-back proves the **platform** is wired — the dependency exists on the script and the generated
declarations name the accessors a `[CODE]` task will use — so that task can be written against them right away.
It does **not** refresh the local `declarations/` tree, and `b6p script push` type-checks against that local tree: the
sequence grant → read-back → code → push publishes with stale-declaration diagnostics (`Property 'x' does not
exist on type …`, "Published WITHOUT a passing type-check") that look exactly like a real type error. So
**`b6p script pull` the affected components before their first push** — a normal step after any wiring op a `[CODE]`
task builds on, not a fallback. Commit or back up unpushed local edits first: b6p-cli 0.6+ keeps a locally
edited, previously synced file and lists it at the end of the pull; older CLIs overwrite it.

- The read-back is **mandatory after any schema or wiring op a `[CODE]` task will build on** — not
  optional polish. A successful `script_field_access` ADD (or any wiring success response) is **not** proof
  the declarations are usable.
- **Confirm the expected accessor names appear** in the read-back — the specific property keys /
  const names the dependent `[CODE]` task will reference, not just "declarations changed."
- A **`null` or blank property key** in the generated declarations means the field has **no
  `formulaId`** — typically a pre-existing field. Repair per the `formulaId` bullet in
  [Known authoring quirks](#known-authoring-quirks), then re-run the read-back.
- Prove-out bar for the read-back is **"declarations sufficient to code against," not byte-parity** with
  `/b6p-pull` — the pull is still what the build verifies against, so it happens before the first push either way.
- **If the op created a query or view**, the same "success ≠ done" rule applies to the object itself:
  run the
  [create-time rules and completeness read-back](#create-time-rules-and-completeness-read-back-queries-and-views)
  before reporting the task complete.
- **If the op created a script** (`create_script`), read its permissions back with `list_permissions`. A script
  created without the `permissions` argument lands with **none**, so it is not a testable component until
  the read-back shows the intended subjects. See the `create_script` bullet under [Known authoring quirks](#known-authoring-quirks).
- **`get_script_declarations` may be absent from a given org's toolset** (confirm via `list_org_tools`).
  When it is, the declaration read-back step is impossible — fall back to a `b6p script pull` to refresh the
  script's `declarations/`. Treat `b6p script pull` as the **norm** for declaration refresh wherever this tool is
  missing.

### 7 — Bookkeeping (per entry point)

Spec-driven only: **mark `[x]`** in `tasks.md`, noting the tool(s) run, and **STOP** for review before the
next task. Conversationally there is no checkbox — just report what ran.

## Idempotency

**Object already exists** (re-run, or added manually) → detect via the `list_*` / `get_*` readers and
**skip with a report**. Do not error and do not duplicate. **To check for a view, call
`list_views(formId:)`**: it returns every view over the form, the built-in all-entries view and
custom MEFRs included (verified 2026-11 on both releases). **Caution — the `list_views` name
`search` and the listing with no `formId` give false negatives**: both miss `List` queries that
exist (verified 2026-11), a search answer's `total` and `hasMore` describe all views and not the
matches, and the tool returns at most 100 items with no offset (details:
`gotchas/relate-query-over-mefr.md`). The `list_forms` name search can also miss a form by its own
name (reported 2026-09 from production, not re-run here). When you have the id, read it with
`get_form` / `get_view` before concluding it is absent.

## Safety / destructive-tool discipline

- **Approval before every mutation** — no exceptions, no batch-approving destructive ops.
- The platform token is **global-super**: every mutation runs as global admin. The approval echo is the
  guardrail. One exception: endpoint ops are additionally gated by the **ENGINEER ENDPOINT** custom
  privilege, so "global-super" does **not** guarantee END_POINT authoring — see
  [Known authoring quirks](#known-authoring-quirks).
- **Destructive tools** (the `script_*` wiring tools with `action: REMOVE` — `script_queries` REMOVE also drops
  the form dependencies attached to that group — `revoke_permission`, `set_permissions` with
  `mode: REMOVE` or `mode: REPLACE` — REPLACE **replaces the entire** permission set of an object,
  dropping anything not in the list — and the GraphQL `deleteUnit` without `dryRun`, which moves the
  unit's records, sub-units and users to its parent) run **only** when the task
  explicitly requires them, with **extra** confirmation. Out of default scope. To add or change a permission on
  an existing object use `set_permissions` with `mode: MERGE` (or `ADD`, which leaves an existing grant as it
  is) — only on an org whose `set_permissions` takes a `mode`. On an older-release org `set_permissions`
  has no `mode` and **replaces the entire** list, so use `grant_permission` there (see Permissions below).
- **Schema creation is not (currently) MCP-reversible.** The wiring tools (`script_*`) undo cleanly with
  `action: REMOVE`, but **schema-authoring** ops (`form` / `batch_fields` / `option_list` / `view` /
  `record_type`) do **not** — an option list created via `option_list` has no delete,
  `delete_record_type` removes a category only (never a base type), and
  `discard_pending_change` only rolls back the data-entry staging queue (it errors "requires a chat
  session"), **not** schema objects (verified 2026-07). Treat every schema-authoring op as
  **effectively irreversible via MCP** — removal is a manual step in the platform UI. This raises the bar
  on the approval echo for schema creation; **never** guess a GraphQL delete to clean up, on either
  route (see [GraphQL reads and writes](#graphql-reads-and-writes)).
- **Approval denied / partial failure** → leave the task `[ ]`; report exactly what did and didn't apply;
  **never** mark done on partial success.

## Supported tool set

The **gateway** exposes only **4 meta-tools** in-session:
`mcp__plugin_bluestep-tools_bluestep-gateway__available_tenants`,
`…__list_org_tools`, `…__describe_tool` and `…__invoke_org_tool`. The **~70 per-org tools below are reached _through_
`invoke_org_tool`** (`invoke_org_tool(org, tool:"<base name>", arguments:{…})`) and enumerated live via
`list_org_tools(org)` — the exact set **varies per org**, so treat this as a reference catalogue of inner
tools, not a fixed inventory.

**Two tool sets are live, one per platform release.** The newer platform release merged overlapping
tools; an org on the older release still serves the older names and none of the newer ones. Which set an
org serves depends on its release, not on whether it is a test or a production org, and it changes when
the org is upgraded. **Before the first call to an org, run `list_org_tools(org)`** and use the names it
lists; never send a newer-set argument to an older-set tool. This page writes the newer names; the table
gives the older one for each.

| Newer release | Older release | What differs |
| --- | --- | --- |
| `script_queries`, `script_forms`, `script_field_access`, `script_record_types` with `action: ADD \| REMOVE` | `add_queries` / `remove_queries`, `add_forms` / `remove_forms`, `add_field_access` / `remove_field_access`, `add_record_types` / `remove_record_types` | Same other arguments; the older pair has no `action` |
| `batch_fields` (`fields`: a list) | `field` (`field`: one field, plus `fieldId` on UPDATE) | One field per call on the older tool |
| `option_list` (`name` creates a list, `listId` updates one) | `create_option_list`, `update_option_list` | |
| `set_permissions` with a required `mode` | `grant_permission` (one subject, keeps the rest); `form_permission` (forms only, has its own `mode`) | **The older `set_permissions` has no `mode` and replaces the whole local list** — see Permissions below |
| `list_forms` with `includeFields: true` | `list_forms_with_fields` | The older `list_forms` has only `search` and `limit` |
| `read_log` with `scope: SCRIPT \| ORGANIZATION` (and `query` to search) | `read_script_log`, `read_organization_log`, `search_script_log`, `search_organization_log` | |

A call that answers `TOOL_NOT_FOUND` named a tool from the other set: check `list_org_tools(org)` again
and use that set's name. When an argument matters (a `mode`, an `action`), read the tool's schema with
`describe_tool(org, tool)` first.

**Wiring / imports**
- `script_queries`, `script_forms`, `script_field_access`, `script_record_types` — each takes
  `action: ADD` or `action: REMOVE`; REMOVE is destructive
- **Field access is independent grant rows** — read and write are separate rows on the same field
  (`script_field_access` ADD with `writable: true` grants write only; a read+write field needs both), on
  top of the form-level `writable` on `script_forms`. Change a level by adding the new row **before** removing the old
  one, and verify with `list_field_access`, never the UI checkboxes:
  [gotchas/field-access-writability.md](../gotchas/field-access-writability.md).
- **Against a BSJS endpoint these are privilege-gated, not unsupported.** `script_field_access` (and the
  `script_queries` / `script_forms` siblings) on an END_POINT script requires the **ENGINEER ENDPOINT** custom
  privilege on the token's subject; without it the call fails cleanly and applies nothing. That privilege
  is a **grantable one-time prerequisite** (a global account can grant it), not a permanent dead end —
  see [Known authoring quirks](#known-authoring-quirks).

> **MEFR imports — wire the MEFR as a query group** (verified 2026-07). A multi-entry form
> report (MEFR) **is** a CustomDBView, so it is imported as the query group itself.
>
> Before step 1, decide: will the script **loop records**? If yes, the query group must be a
> record-holding `List` view, not the MEFR — see the Limitation below. `create_mefr` is irreversible;
> don't create one the design can't use.
>
> The working recipe:
>
> 1. **Find the MEFR to wire.** Call `list_views(formId:)` with the base form's topId. Every
>    multi-entry form has a built-in all-entries view (`queryType: EntityList`, no `displayName`):
>    wire that one, or a custom MEFR the listing already shows
>    (a custom one is warranted for another sort order, a second handle on the entries, or search:
>    BlueStep Docs, BlueStep.js (BSJS) → Forms and queries, "Pick all entries or the current
>    entry"). Call **`create_mefr`** (`formId` = the base form's topId, plus `folderId` /
>    `mefrName`) only when the design needs a custom MEFR that does not exist yet. `create_mefr` is
>    a **schema op with no MCP inverse** (cleanup is UI-only), so it gets the raised approval-echo
>    bar from Safety above.
> 2. **`script_queries`** ADD with the **MEFR's topId** as `queryId` plus a `groupId` variable name — the MEFR
>    is the query group.
> 3. **`script_forms`** ADD with the **MEFR's topId** as `formOrReportId`, a `formulaId`, and the **same
>    `groupId`**.
> 4. **`script_field_access`** ADD for each field the script reads — the MEFR import alone yields an **empty
>    `Fields` interface**.
> 5. Declaration read-back (step 6). The resulting binding is a **bare global const named after the
>    `groupId`**, not `B.queries.X`.
>
> Failure modes to recognize:
>
> - `script_forms` ADD with the MEFR topId but **no `groupId`**, when the form is meant to come through
>   this query group → **silent no-op**: `formsAdded: 0`, no error, declarations unchanged. (A MEFR
>   added as a **current-record** form, with no `groupId`, on a Merge Report is added — see the next
>   two cases.)
> - a **current-record** form outside the script's record scope → **silent no-op**: `formsAdded: 0`,
>   no error, and the script's version still moves on (verified 2026-11 on a report with no record
>   type yet; a record type that doesn't reach the form is as reported 2026-10, not re-run here).
>   Before the ADD, call `list_applicable_forms`; with no record type in scope it says so in a
>   `hint`. When the form is missing, widen the scope first with `script_record_types` ADD (verified
>   2026-11), or with `set_category_requirement` when a category is what's missing.
> - on a **Merge Report with no Primary Form**, a **multi-entry** current-record form passed by its
>   form topId → **dropped**: `formsAdded` counts only the other forms in the call, no error
>   (verified 2026-11). Two fixes, and they declare different things (verified 2026-11; the
>   two bindings are in the BlueStep Docs, BlueStep.js (BSJS) → Forms and queries, "Pick all
>   entries or the current entry"):
>   - add its **MEFR** instead (no `groupId`, no Primary Form needed) → the binding is the list of
>     **all** the record's entries (`[all entries]`);
>   - set the report's **Primary Form** to that form first (see "Merge Report settings" under Known
>     authoring quirks), then add the form → the binding is the **current entry** (`[current entry]`).
>
>   Either way `Fields` stays empty until field access is granted (`script_field_access`).
> - After **any** `script_forms` ADD, a `formsAdded` lower than the number of forms sent is a failure:
>   confirm with `list_form_dependencies`.
> - a plain "List" query view's topId → **loud rejection**, verbatim:
>   `Formula Id MUST be for a form or a multi-entry form report.`
> - the base form's own topId passed directly → **excluded from the script's typedoc** unless it is the
>   query's primary form (the original silent failure).
>
> **Limitation:** the read-back above verifies declaration wiring and field access — it does **not**
> make the group iterable. A MEFR wired this way was observed to yield a query group the script
> cannot loop over the way a List-view-backed group can: the import "succeeds" and declarations
> generate, but record iteration does not work. When the script must **loop records**, import a real
> record-holding query (a `List` view) as the query group instead, keeping the MEFR wiring for field
> access / declarations; reading MEFR entry data through a proper `List` view:
> [gotchas/relate-query-over-mefr.md](../gotchas/relate-query-over-mefr.md). (verified 2026-08)
>
> Design pointer: import config is **per-org** — it does not travel with `b6p script push` — so a code-only
> design often beats import expansion.

**Schema authoring**
- `form`, `batch_fields` (one field or many), `option_list`, `view`, `record_type`
- **`batch_fields` is not all-or-nothing.** A refused item is reported in `errors` and the other items
  still apply — read `errors` after every call and fix or report each refused item.
- siblings: `option_list_item`, `option_group`, `create_mefr`
- **Ask for a field type's settings before sending them.** `batch_fields` and `form` CREATE no longer
  list every type's settings; `describe_field_type(type, action: CREATE | UPDATE)` returns the exact
  schema for one type. The server refuses a setting the type does not accept, and the error names the
  setting and the `describe_field_type` call to make. `get_form` and `list_forms` (with
  `includeFields`) report each field's `formatType`, the value to send when creating a field like it.
- **CREATE takes no `fieldId` and needs a `name`; UPDATE refuses `null`.** To clear a setting on UPDATE,
  send `"clear": ["<setting>"]`; a cleared setting is then missing from the readback.
- **A field's `name` is what end users read**: the tool schema calls it the default reporting column
  heading and record-summary label. Write it as short Title Case words ("Deposit Type"), never
  camelCase, and never copy the `formulaId` into it; camelCase belongs in `formulaId` only. This is
  for new fields: do not propose renaming existing ones.
- **`frozen` is not a read-only switch.** Per the tool schema it marks the field as built in: only a
  super user can edit the field's definition and no one can delete it, super users included. It does
  not stop users entering a value. To make a value read only, use `fieldControlType`
  (`READONLY_DEFAULT`, or `READONLY_WHEN_COMPLETED`); set `frozen` only when asked to lock the
  definition. (read from the tool schema 2026-11)
- **A `CUSTOM` field control reads back over GraphQL, not over `get_form`.** `get_form` shows only
  `fieldControlType: CUSTOM`. The rule is on the field over GraphQL:
  `remoteObjects(ids: ["<field topId>"]) { ... on RelateFieldWrapper { field { ... on RelateFieldInterface { fieldControlType fieldControlValue fieldControlView fieldControlField { __typename } } } } }`,
  for example `"true"` and `HIDDEN` for a rule set in the UI (verified 2026-11). `batch_fields` sets
  one with `fieldControlFieldTopId` (the watched checkbox, radio, signature or single-select on the
  same form), `fieldControlValue` (`true`/`false`, `signed`/`unsigned`, or an option id) and
  `fieldControlView` (`READONLY` or `HIDDEN`), as its schema documents. `customLock` is a different
  thing: the endorsements a user needs to see or edit the field.
- Base-record-type creation works on current platform versions: `record_type` with the Relate app's ID
  as `parentId` and `baseType: true` creates the base type together with its base form. On orgs behind
  that fix it instead produces an **orphaned category** with UI-only cleanup — so read the created type
  back (`get_record_type`) and confirm `baseType: true` and a `baseForm` exist before building on it.
- **A new base record type has no Display field and no Summary fields — set both before anyone
  creates records.** `record_type` takes neither. Set the summary fields with `form` UPDATE
  `summaryFields` on the base form (this also gives the form its default view), and the Display field
  with the GraphQL mutation `updateRelateRecordType(inputs: [{topId, displayField: {topId: <fieldId>}}])`
  (see [GraphQL reads and writes](#graphql-reads-and-writes)) or in the record type's admin page.
  Records of a type left without them have been reported not to open in the UI. (verified 2026-11
  on the newer release: both writes and their read-back)

> **Queries/views have create-time-only properties** (display columns, filters, sort, search criteria —
> the DELETE guard blocks fixing them later): see
> [Create-time rules and completeness read-back](#create-time-rules-and-completeness-read-back-queries-and-views).

**Read-only discovery / validation**
- `list_applicable_forms`, `list_applicable_fields`, `list_field_access`, `describe_form`, `list_forms`,
  `list_available_forms`, `list_option_lists`, `list_views`, `list_record_types`, `list_folders`,
  `get_form`, `get_view`, `get_option_list`, `get_record_type`, `lookup_script_by_name`,
  `list_script_scope`, `describe_field_type`, `read_log`
- **`read_log` needs the `ORG_LOGS` endorsement** on the account behind the platform token. Without it
  every call, either `scope`, answers `Reading logs through the AI tools requires the ORG_LOGS
  endorsement.` Like ENGINEER ENDPOINT, it is granted to that account from a global account: tell the
  user it is a one-time setup step. (verified 2026-11 on the newer release)
- `get_form` and `describe_form` take `compact: true` — only `fieldId`, `label` and `fieldType` per
  field, half the size or less. Use it when you only need to find a field.
- `get_form` and `describe_form` do not return a field's `width`, `height`, format type or
  `defaultValue`. Read them over GraphQL (route: GraphQL reads and writes, below):

  ```graphql
  { relateForm(id: "<formId>") { form { fields { topId __typename
      ... on RelateFieldHasWidth { width }
      ... on RelateFieldHasHeight { height }
      ... on RelatePlainTextField { formulaId textFormatType defaultValue }
      ... on RelatePlainTextMemoField { formulaId memoFormatType }
      ... on RelateSingleSelectDropDownField { defaultValue } } } } }
  ```

  `width` and `height` sit on the `RelateFieldHasWidth` / `RelateFieldHasHeight` interfaces; every
  other property needs the field's **concrete** type, which `__typename` names (a TEXT field is
  `RelatePlainTextField`, a MEMO is `RelatePlainTextMemoField`). Before adding a fragment for a type
  you have not used, introspect it with `__type(name: "<type>") { fields { name } }` — one `__type`
  per query; two in one query are refused as `BadFaithIntrospection`. For one field, read
  `remoteObject(id: <fieldId>) { ... on RelateFieldWrapper { defaultValue } }`. (verified 2026-11 on
  the newer release)
- Results the server builds carry no `null`s: a missing key means "no value".

**Permissions**
- `list_permissions`, `set_permissions`, `revoke_permission`, `list_security_subjects` (finds a group's
  subject key); on the older release also `grant_permission`. On the newer release `set_permissions`
  works on any securable object and **requires** `mode`:
  - `MERGE` — adds each named subject or changes its level; everyone else keeps theirs.
  - `ADD` — adds each named subject that has no local permission; an existing one is left as it is.
  - `REMOVE` — takes the named subjects off (`type` is required but not read). Naming an entry
    `list_permissions` reports with `deletableState: NO` refuses the whole call.
  - `REPLACE` — the local list becomes exactly these entries. Read the current list with
    `list_permissions` first: an entry it reports with `deletableState: NO` (the built-in groups a new
    form is seeded with, and its "Relate Users" grant) must be named, or the whole call is refused.

  `form` CREATE takes the same `permissions` list, and a `NO_ACCESS` entry for a built-in group
  applies. Unit Admins takes the alias `UNIT_ADMINS`; name Relate Licensees by the key
  `list_security_subjects` reports for it. Read the result back with `list_permissions`.

  `revoke_permission` takes one subject off and leaves the rest; it cannot take off an inherited entry
  or a `deletableState: NO` one (change that one's level with `mode: MERGE`). The "Relate Users" grant
  has no alias: name it by the `securitySubjectId` that `list_permissions` reports.

  **Check for `mode` before every `set_permissions` call.** On an org on the older release,
  `set_permissions` takes only `objectId` and `permissions` and **replaces the entire local list** with
  what you send — a call meant to add one subject removes every other one that can be removed. Read its
  schema with `describe_tool(org, "set_permissions")`: no `mode` property means the older tool. There, add
  or change one subject with `grant_permission` (it leaves the others as they are), take one off with
  `revoke_permission`, and keep `set_permissions` for a deliberate full replace with the current list from
  `list_permissions`.

  The older release's `form_permission` (forms only) has its own `mode`, and there **omitting it
  means `MERGE`**: named subjects are added or changed, everyone else keeps theirs. `REPLACE` makes the
  list exactly what you pass and must name every `deletableState: NO` entry — the built-in groups a
  new form is seeded with — or the whole call is refused. Before the `mode` was added the tool
  replaced the whole list, so if an org's `form_permission` schema has no `mode`, treat it as a full
  replace. (verified 2026-11 in the older release's schema)

  A script's permission set is separate
  from its wiring: for a **new** script pass `permissions` to `create_script`, then the
  `list_permissions` read-back (step 6).

**Declaration read-back**
- `get_script_declarations`

### GraphQL reads and writes

Some steps on this page read or write through GraphQL (`relateQuery`, `remoteObject`,
`createRelateQuery`, `updateRelateQuery`, …). Not every org serves `graphql_query` /
`graphql_mutation` to MCP clients, so never assume them: follow
[../reference/gql-in-a-tab.md](../reference/gql-in-a-tab.md). It probes the org with `describe_tool`,
uses the gateway tool when the org serves it, and otherwise runs the same query from a browser tab
signed in to that org. A mutation by either route needs the user's yes first (step 5; a tab write
is put as one plain sentence). When neither route is available, the user hears in plain words what
was not done, never a query to run, and a read-back that could not run is reported as **not done**.

### Known authoring quirks

Observed live-platform behaviors with their workarounds; each bullet carries the month it was last
verified — the dating key at the top of this page says how to read the markers.

**Forms & fields**

- **`form` UPDATE can silently drop a `singleEntry` change when other properties ride in the same
  call** — the flag is not applied **and** the response echo reports the intended value as if it
  were set; a solo UPDATE carrying only the flag applies cleanly. Rule: send flag-bearing `form`
  UPDATEs **one property per call**, and verify via **`list_available_forms`** — the authoritative
  entry-mode reader (`get_form` does not reliably return it). On orgs still on a platform version
  predating the CREATE-time flag fix, a multi-entry form that was created single-entry and flipped
  by UPDATE may have a broken data-entry path (a stuck `..._0_` entry key) — data
  entry into such a form is a UI hand-back. (verified 2026-08)
- **Trust but verify every boolean you set — CREATE or UPDATE.** A response echo — create or
  update — is the tool's account of what it *was asked* to do, not a read of what was stored, so a
  boolean in that echo is **never authoritative** (the `singleEntry` bullet above is an UPDATE echo
  doing exactly this). Whenever a boolean flag is load-bearing (entry mode, updateability,
  visibility), **re-read it with an authoritative reader** after the call and **correct it with a
  solo UPDATE** if it disagrees — the same detect-and-correct shape as the declaration read-back in
  step 6. When *reading* booleans, remember an untouched one is a missing key over MCP (results
  carry no `null`s), not `false`; in BsJs code a checkbox nobody ticked reads `false`, so the value alone cannot tell
  "never ticked" from "unticked" (BlueStep Docs, BlueStep.js (BSJS) → The B API, "Read a field's
  value").
- **A read-back counts only if the reader can see the property and the value has the right shape.**
  A reader that does not return the property (see the `get_form` bullet above for the ones that do
  not) proves nothing, and neither does *a* value: check it is the kind of value the property holds.
  An option-list field's default reads back as a key object
  (`{"class":"myassn.dao.sql.SQLKey","classId":…,"u":"U…","id":"…"}`), never as a name string; a string
  there means the default points at no option and does nothing in the UI. (verified 2026-11)
- **An option-list field's `defaultValue` is the option's id**, not its display name. A value that
  names no item of the list is refused. (verified 2026-11)
- **Option lists: `sortOrder` starts at 0, and CREATE takes names only.** `option_list` CREATE numbers
  its items 0, 1, 2…, and `option_list_item` CREATE with no `sortOrder` stores 0. The platform UI reads
  0 as "not set", so the first item can jump to the end the next time someone saves it there. Set the
  first item's Sort to 1 in the UI and let it renumber the rest; do not renumber item by item over
  MCP, since one change shifts every item after it. `option_list` CREATE takes item names only: set
  each item's `value`, `cssClass` and `cssStyle` with `option_list_item` afterwards. A list's
  `description` is accepted and not stored, and an item has no alternate ids to set. (verified
  2026-11 on the newer release)
- **Set `formulaId` at field CREATE** — it is what makes the field appear in the generated BSJS
  declarations. An `altIds FID=` entry is **not** `formulaId`: a field created with only altIds gets
  no `formulaId`, does not appear in declarations, and the tool warns about it. Repair: a `batch_fields`
  **UPDATE** setting `formulaId`, only after confirming the field has none. (verified 2026-08)
- **A `batch_fields` UPDATE of `formulaId` overwrites an existing identifier without a
  warning and without the field-formula update the UI Rename runs** — confirm the field has none
  first; see [reference/fid-alternate-identifier.md](../reference/fid-alternate-identifier.md).
  (verified 2026-10)
- **`altIds` is not a general field-setter.** It writes key/value alternate-id entries and nothing
  else: a plausible-looking key (e.g. `uniqueId`) "succeeds" by appending an alt-id entry while the
  platform field it resembles stays unset — a success response proves no specific platform field
  was set. Concrete case: an altIds entry keyed `uniqueId` does not set an ON_DEMAND formula's
  required **Identifier** — `onDemandIdentifier` on `create_script` / `update_script` does.
  (For the FID-specific case see the `formulaId` bullet above.) (verified 2026-11)
- **A SIGNATURE field with `signatureFormatType: SIMPLE` renders BLANK unless its Right Label is
  set** — and the `batch_fields`/`form` tools do not require it, so an MCP-created signature silently
  doesn't render until a Right Label is added in the UI. Workaround: **always pass `rightLabel`**
  when creating SIMPLE signature fields via MCP. (verified 2026-07) A signature's
  `signatureFormatType` (SIMPLE or SECURE) is fixed at CREATE: an UPDATE that changes it is refused,
  so pick it then, or create a new field. (verified 2026-11) Create signatures as SIMPLE (the
  tool's default) with `rightLabel` set to the signer's role (Employee, Nurse, Administrator). SECURE
  is a separate digital-signature workflow, not a stricter SIMPLE: use it only when asked for it by
  name, never because a document says "notarized".

**Scripts**

- **END_POINT authoring is privilege-gated — a grantable prerequisite, not a dead end.** **Both**
  creating an END_POINT script (`create_script` with scriptType END_POINT) **and** wiring an existing
  endpoint's dependencies (`script_queries` / `script_forms` / `script_field_access` against an END_POINT script)
  fail with a `RemoteSecurityException` naming the **ENGINEER ENDPOINT** custom privilege when the
  platform token's subject lacks it — verbatim on create:
  `You do not have Custom ENGINEER ENDPOINT privileges`. FORMULA and MERGE_REPORT authoring/wiring on
  the same token are unaffected (verified 2026-07). Read that message as a **missing endorsement on
  the calling user**, and treat these two facts as invariants:
  - **Nothing was created.** The privilege check fires **before** persistence and the tool's
    transaction rolls back, so the failure leaves no partial script behind. **Retrying the identical
    call without a grant fails identically** — do not retry, and do not go hunting for a duplicate you
    "might have" created.
  - **The fix is a grant, not a permanent UI hand-back.** The ENDPOINT endorsement is grantable on the
    token's subject via a global account. Route: surface the missing privilege to the user as a
    one-time setup step; if it will not be granted, hand **all** endpoint work (create + wire) to the
    platform UI for that session.

  (A pre-flight error is being added server-side as of 2026-07; the invariants hold either way.)
- **Pass `permissions` to `create_script`.** It takes the same permissions list as `set_permissions`.
  A script created without it lands with no permission set: the response warns that nobody else can run
  it yet, and the failure otherwise shows up later as a code bug — a MergeReport embedded in a form
  renders nothing, an EndPoint answers with errors. On an existing script add with `set_permissions`
  `mode: MERGE`, or with `grant_permission` on an org whose `set_permissions` has no `mode`. Either
  way, run the `list_permissions` read-back in step 6 **before** anyone tests the component.
  (verified 2026-11: `permissions` is in the live schema) Which script types need a grant (as
  reported 2026-09, not re-run here):
  - **MergeReport** — yes, on the report. Reader is enough.
  - **EndPoint** — yes, on the endpoint; with "Run as Super User" off, also on the forms it uses.
    Reader is enough with "Run as Super User" on; with it off the right level is not established, so
    read back and test before settling on one. A script created since web 26.11.09 also checks its
    caller's View on every field a query it runs depends on: see
    [reference/script-permission-checks.md](../reference/script-permission-checks.md).
  - **Formulas** (pre-save, post-save, pre-edit, pre-delete, scheduled, on-demand) — no grant on the
    formula. A formula with `legacyPermissions: true` reads its forms as before, with no grant on
    them either; one created since web 26.11.09 checks the permissions of whoever runs it (as
    reported), so it may be refused what that user may not view — see
    [reference/script-permission-checks.md](../reference/script-permission-checks.md). Never widen a
    form's permissions so a formula can read it: that gives people access nobody asked for, and it
    is the user's call.
- **`lookup_script_by_name` misses are name mismatches far more often than missing scripts.** The
  exact-name lane is **case-sensitive** and matches the script's **display name literally** — trailing
  spaces, casing, and punctuation all count — and BSJS endpoints *are* searched, so a miss is not
  evidence the script type is unsupported. A script whose creation half-failed can appear as a
  **folder child** in the folder readers (`get_folder` / `list_folders`) while matching nothing by
  name (this is the non-privilege failure mode; a `RemoteSecurityException` create rolls back clean —
  see the END_POINT bullet). Rule: on a miss, **list the folder and compare exact display names**
  before concluding the script does not exist; only then create. (verified 2026-08)
- **`create_script` refuses a `primaryFormId` the formula reaches only through a record category**
  ("must be a form this formula can reach …") and creates nothing (verified 2026-11). Create the
  formula without it, add the category with `set_category_requirement`, then set `primaryFormId`
  with `update_script` (order as reported 2026-09, not re-run here). Never stand in for a Primary
  Form with a form-id check in code — see [formula-patterns.md](formula-patterns.md).
- **A relationship field created with `batch_fields` gets no formula id** (the tool refuses
  `formulaId` on one), so it is not in `declarations/index.d.ts` and `entry.fields.<name>` does not
  exist until the id is set on the field's Advanced Options tab ("Field Identifier"; seen on a
  field that links forms of one record). Without it, as reported 2026-11 from a live endpoint on a
  Cross-Record field and not re-run here: reach the field through `FormEntry.allFields`, pick it by
  `metaData().id()` and cast it to `Bluestep.Relate.RelationshipField`; `selected()` reads it and
  `set(<target FormEntry>, true | false)` ticks or unticks a target (returns `true`, also on a
  `newEntry()` before `B.commit()`, and unticking works for a target that has left the lookup);
  the script still needs read and write field-access rows on the field.
- **Merge Report settings the gateway tools can't set.** `create_script` / `update_script` take
  `primaryFormId` for a FORMULA only. For a MERGE_REPORT, set these with the GraphQL mutation
  `updateScriptMergeReport(inputs: [{ topId, … }])` (route and approval as in "GraphQL reads and
  writes" above), and read them back with `remoteObject(id:)` on `ScriptMergeReport`. All three were
  set this way and read back (verified 2026-11); `primaryForm` and `availableFromQuery` were also
  seen in the setup wizard, and `useForEditing` is the name of the wizard's checkbox for it.
  - `primaryForm: { topId: "<form id>" }` — the wizard's Primary Form;
  - `useForEditing: true` — "Allow this merge report to be used to edit data" (see
    [merge-report-editability-is-component-level.md](../gotchas/merge-report-editability-is-component-level.md));
  - `availableFromQuery: true` — "Make this report available to Connect/HQ site designers for display
    in a pagelet" (the In Connect column of step 3). A new report starts with it off. A report meant
    for a page or pagelet needs it; without it the report can't be placed there (as reported 2026-10,
    not re-run here).
  - `availableRelateRecordNav: true` — shows the report in the record's navigation. It is the input;
    `useForRelateRecNav` is the same setting on the output type, and cannot be sent.
  - The Relate folder: `create_script` files a new MERGE_REPORT in the folder `new`, and the record
    navigation groups reports by folder, so the report shows only under a "new" dropdown of the
    record menu. Move it next to its siblings with `parents: [{ topId: "<folder id>" }]` in the same
    mutation. (Both reported 2026-11 from a live report.)
- **Send a `formulaType` change together with what the new type needs.** Moving a formula to
  `SCHEDULED_QUERY` needs `schedule` in the same `update_script` call (it is refused without one, unless
  the formula already has one); moving it to `ON_DEMAND` needs `onDemandIdentifier`, unique across the
  org. A formula moved off `ON_DEMAND` keeps its identifier, which stays taken; clear it with
  `onDemandIdentifier: ""`. `schedule` takes a `kind` and its fields plus an optional `timeZoneId`;
  read it back with `lookup_script_by_name`. (verified 2026-11 on the newer release) Set
  `timeZoneId` to the zone the code computes "today" in. For US Mountain time pick the Mountain
  zone, never Phoenix: same offset, but no daylight saving, so it is one hour off half the year.
  The symptom when it is wrong: date-window logic runs against yesterday. (reported 2026-09 from
  production, not re-run here)
- **`update_script` with `name` does not rename**, although its schema says it does. The version goes
  up, but `get_script` and `lookup_script_by_name` keep the old name. Rename the script in the platform
  UI. (verified 2026-11 on the newer release)
- **Must-have categories go through `set_category_requirement`**, not `update_script` (it has no
  category argument): `MUST_HAVE` adds a category, `NONE` takes it off, and `get_script` reads them
  back as `mustHaveCategories`. Read its schema first: it has conditions of its own on the formula's
  record-type scope and primary form. (verified 2026-11 on the newer release)
- **`write_script_draft` moves the script to git, one-way, and commits** (since the web release that
  makes scripts git-only; as reported, web #1994). On a script still on WebDAV it first moves the script to
  git, as every write path on an org with the release does. Never write to a script of an org this
  task only reads. Each write is one commit to the `draft` branch, and the response carries
  `draftCommit`. Anyone with a local copy must `b6p script pull` before their next `b6p script push`, or the push
  stops at its overwrite question.
- **`write_script_draft` compiles the draft on the server** (since web 26.11.09): read the
  `compile` block of its response. `COMPILED` means the draft's `.build/` was rebuilt;
  `GATE_TRIPPED` means the source was saved but output was held back and the old build still runs —
  report it, do not rewrite in a loop. A write into `.build/` alone compiles nothing. The draft is
  still not live. Detail: [reference/server-side-compile.md](../reference/server-side-compile.md).
  (verified 2026-11)
- **`legacyPermissions`** on `get_script`, `lookup_script_by_name`, `create_script` and
  `update_script` says whether runs of the script skip the caller-permission checks scripts gained in
  web 26.11.09. A new script reads `false`; turning it on with `update_script` needs a super
  administrator. A **new endpoint or report must be tested as a non-super caller.** Detail:
  [reference/script-permission-checks.md](../reference/script-permission-checks.md). (verified
  2026-11)
- **No gateway tool or GraphQL mutation starts an OnDemand formula.** `run_formulas` recalculates
  formula fields only. Start the run from the platform UI, or by saving a form whose formula starts
  it. (reported 2026-09 from production, not re-run here)

**Units & records**

- **No gateway tool writes units, records or form rows.** On the newer platform release they go
  through GraphQL (`createUnit`, `createRecord`, `createFormRow`); on the older release units and
  records are a UI hand-back. The mutations, the release check and the `deleteUnit` rules are in
  [reference/units-records-form-rows.md](../reference/units-records-form-rows.md). (verified 2026-11
  on the newer release)

### Create-time rules and completeness read-back (queries and views)

**Display columns are part of CREATE, on every query/view creation path that accepts them.** A query
or view created without display columns is **incomplete**: it matches records but renders **blank**
for a human — rows with no columns to show. Always pass `displayColumns` on **every** path that takes
the parameter — the `view` inner tool and a raw GraphQL `createRelateQuery` alike. There
is no cheap second chance: **create time is the only cheap moment.**

**Exception — `create_mefr` has no `displayColumns` parameter** (its schema takes only `formId` /
`folderId` / `mefrName` / `description`; verified 2026-08). It seeds **one** display column itself,
from the base form's **first field** — so the order fields were created in silently decides the
MEFR's display column. Changing that column afterwards is a **UI hand-back** (the DELETE guard below
blocks column edits via MCP), so when the column matters, create the intended first field before the
MEFR — or plan the UI edit up front.

The reason is the DELETE guard. Updating an **existing** view's `displayColumns` / `filterColumns` /
sort configuration internally deletes and re-adds display components, so the call dies, verbatim:
`SecurityException: AI tools are not permitted to perform DELETE operations`. Nothing in the MCP tool
set can repair it — the **only** recovery is manual work in the platform UI.

`searchCriteria` is under the same guard. Passing `searchCriteria` to an update (e.g.
`updateRelateQuery`) on a query that **already has** a search component resets — deletes and re-adds —
its child components, so the call dies on the same
`SecurityException: AI tools are not permitted to perform DELETE operations`. Replacing or normalizing
an existing criterion via MCP is impossible — UI hand-back. Adding criteria to a query that has
**none** is safe to attempt (no delete occurs); if it still fails, hand back. So set `searchCriteria`
at CREATE too — create time is the only cheap moment, same as columns. (verified 2026-08)

Option-list criteria carry an extra trap: the `view` CREATE tool accepts and persists a
SINGLE_OPTION_LIST search criterion given as an option-item topId, reports success, and `get_view`
reads it back — but query **execution** then fails with an opaque `INTERNAL` server error, and MCP
cannot repair the criterion (the DELETE guard above). Until the accepted stored value format is
documented, treat an option-list criterion as **unproven until the query has been executed**: after
creating an option-filtered query, run it (a `relateQuery` with a small count, by the route in
[GraphQL reads and writes](#graphql-reads-and-writes)) — a read-back of the definition is not enough. Flag this risk in the approval echo — the
user may prefer to add the criterion in the UI. Repairing a broken criterion is a UI hand-back (remove
and re-add the criterion there). (verified 2026-08)

What **does** still work on an existing view: **scalar property** updates. So set columns / filters /
sort at CREATE, and **route column/filter/sort edits on existing views to the platform UI** (hand
back, then continue). General rule: any update that replaces **child components or collections** on an
existing object triggers the internal delete-and-re-add and dies on the guard — assume that for any
non-scalar property not listed here; only scalar updates are safe to attempt.

The shape, copy-pasteable:

```
displayColumns: [{ formId: "<form topId>", fieldId: "<field topId>", sortOrder: 1 }]
```

Full `DisplayColumnInput` field list: `formId`, `fieldId`, `sortOrder`, `width`, `wordWrap`,
`sortDirection`, `detailReportId`. Resolve `formId` / `fieldId` **by name** through the read-only
discovery tools — topIds are **per-org** and never portable between orgs. For a permission/security
query the column set is fixed and one column wide:
[reference/staff-query-permission-gating.md](../reference/staff-query-permission-gating.md).

The declaration read-back of step 6 has a twin for **query / view creation**, and it is **equally
mandatory**: a create call's **success response is not proof the object is complete**. Several inputs are
accepted, reported as success, and then **silently stored as empty**. After creating a query or view —
on any path (`view`, `create_mefr`, `createRelateQuery`) — **read the object back**
and check each row below. `get_view` does not return a query's categories or the unit it runs in,
so those two rows are checked with a GraphQL read of the query's `remoteObject` instead, by the route
in [GraphQL reads and writes](#graphql-reads-and-writes). If that read cannot run, report those two
rows as **not checked** — never as passed. (verified
2026-10)

| Check | Expect | Read with | Why it can go wrong silently |
| --- | --- | --- | --- |
| `displayFields` | non-empty — and for a MEFR, that the **seeded column is the intended field** | `get_view` | display columns are dropped unless passed at CREATE (above); a query with none renders **blank**. `create_mefr` always seeds one column (never empty), so its check is *which* field got seeded — the base form's first field, per the exemption above |
| `recordTypes` | expected type(s) | `get_view` | categories are categories **of** a base record type; without it the filter has nothing to hang on |
| `searchComponents` | non-empty, **unless** the query is meant to filter by category only | `get_view` | empty criteria and no category filter **fails open** — the query matches **every** record of its record type. A category-only query (record type + must-have category, no criteria) is correct with none |
| `mustHaveCategories` / `mustNotHaveCategories` | expected sets | GraphQL: `remoteObject(id) { ... on RelateQuery { mustHaveCategories { displayName } mustNotHaveCategories { displayName } } }` | accepted on create, **stored neither**; `get_view` shows neither a stored filter nor a dropped one |
| run unit | for a lookup, a fixed unit that holds every record the code must find | GraphQL: `unitKey` on the same `RelateQuery` | `unitKey` set = the query runs there, whatever unit it is called from. `unitKey` null = it runs in the caller's unit, so records outside that unit are silently not found. The `unit` field is the unit that **owns** the query, not where it runs (verified 2026-10). Symptom: a record silently missing from a builder or endpoint. To prove and fix a pin, see below the table |

Repairing dropped categories: a follow-up `updateRelateQuery` **also** drops them **unless
`recordTypes` is sent in the same mutation** — the repair call must carry the record types alongside
the categories, not the categories alone. Confirm the repair with the `mustHaveCategories` read above.

Proving and fixing the run unit (reported 2026-09 from production, not re-run here): run
`relateQuery(id, unit: <other unit>)` with two different units. A pinned query returns the same rows
whatever unit is passed; different sizes mean it is not pinned. To pin it, pass the `unit` argument of
the gateway `view` tool, and send `recordTypes` and `mustHaveCategories` again in the same call, or
the categories can drop. Then repeat the `unitKey` and `mustHaveCategories` reads above.

A criterion **with a blank value** is not the same as an empty criteria set: it is applied. `<>` blank
means "is not empty" and `=` blank means "is empty", so a leftover blank criterion silently hides every
record that does (or does not) have a value in that field. It does not fail open, and it is not a
half-made criterion to ignore. (verified 2026-10)

The `searchComponents` one is a **security** failure, not a cosmetic one: a permission query with no
criteria and no category filter does not deny, it **admits everyone** of its record type. Never conclude
a permission query works because the create returned success — check the read-back, exactly as step 6
requires for declarations, including the categories `get_view` cannot show.

## See also

- **Connection** — the `bluestep-gateway` server is **bundled** in the plugin's `.mcp.json` and
  auto-registers once the `bluestep-tools` plugin is enabled and `b6p` holds the global platform token,
  which the gateway gets from `b6p` when it connects. There is no per-org connect step. Signing in (`b6p auth login`), token creation and
  `b6p auth set` are covered by
  [/b6p-setup](../../b6p-setup/SKILL.md) step 1 and its `references/platform-token.md`; the fresh-session caveat is in step 2 above.
- [docs/decisions/platform-mcp-integration.md](https://github.com/Bluestep-Systems/bluestep-ai/blob/main/docs/decisions/platform-mcp-integration.md) —
  the governing ADR: coexistence (CLI owns sync, MCP owns authoring) and the Manual→MCP mapping.
