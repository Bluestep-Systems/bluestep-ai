---
description: "The single shared procedure for a [PLATFORM] authoring/wiring op via the bundled platform-gateway MCP — connection check, org resolution, tool mapping, approval echo, execute, declaration read-back, idempotency, safety — plus the tool facts and quirks the BlueStep Docs do not have yet (the older tool set, field settings, record types, merge report settings, a view's categories and run unit). Load when about to add an import (query/form/field/MEFR) to a script, create a form/field/option-list/view/record-type/MEFR/script object, change a script's settings, or read a script/org log via the gateway MCP."
---

# MCP `[PLATFORM]` authoring / wiring procedure

> What the platform tools do is in the BlueStep Docs, Agent user manual: "Platform tools over MCP" (the gateway's four tools, the tool list, how to read an answer, `set_permissions`, `read_log`), "Build a data model" (forms, fields, option lists, record types, units), "Scripts and endpoints", "Wire a script" (`create_script`, record types, query groups, forms, field access, declarations), "Views and queries" (finding, making, changing and running a view), "Script builds", "GraphQL" and "Lessons learned". Read the page for the op before you run it. This page holds the plugin's own procedure, and only those tool facts the Docs do not have yet. Where this page and the Docs disagree, the Docs win.

This page **is** the flow. Every entry point points here and none restate it (no-duplication invariant).
It covers **authoring / wiring only** — adding an import (query / form / field) to a script, or creating
a form / field / option-list / view / record-type / MEFR / script object (`create_script`), and changing a script's settings. Units, records and form rows are in [../reference/units-records-form-rows.md](../reference/units-records-form-rows.md). It **never**
pushes or publishes: component **sync (pull / push / audit) stays on
the `b6p` CLI**, permanently. See
[docs/decisions/platform-mcp-integration.md](https://github.com/Bluestep-Systems/bluestep-ai/blob/main/docs/decisions/platform-mcp-integration.md).

Connection is the **bundled gateway MCP** (`bluestep-gateway`, shipped in the plugin's `.mcp.json`,
authed by the platform token it gets from `b6p` when it connects). In a session its four tools are
`mcp__plugin_bluestep-tools_bluestep-gateway__available_tenants`, `…__list_org_tools`,
`…__describe_tool` and `…__invoke_org_tool`. Every per-org tool (`script_queries`, `list_forms`,
`get_script_declarations`, …) is reached **through** `invoke_org_tool(org, tool, arguments)`, where
`org` is a **U-number** orgKey (`U` plus digits).

**Dates on this page.** A `(verified YYYY-MM)` marker records when a behavior was last seen live; "as
reported" and "not re-run here" mean nobody confirmed it since. The workarounds are harmless when the
underlying behavior has changed (an extra read-back, an explicit param), so follow them anyway. Only
drop a UI hand-back when a **read-only** probe on the target org shows the behavior changed — never
re-verify with a mutation.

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
  (`b6p auth login` or `b6p auth set`, b6p 1.8.1 or newer), then reconnect the gateway** (`/mcp` in Claude Code, or a new session; a new session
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
- **Connected, but an org's op is refused with a `404`, a `403` or a `401`** → what each one means is
  in the BlueStep Docs, Agent user manual → "Set up your agent" ("If the connection is refused"). What
  to do next:
  - **`404` from one org** (its site does not serve the tools) → not a connection problem, so do
    **not** retry. Request MCP enablement for that org from BlueStep; until then fall back to the
    human hand-back (author in the BlueStep UI, then `b6p script pull`).
  - **`403` "AI tools are disabled for this organization"** → an org setting. It surfaces as a gateway
    `DOWNSTREAM_ERROR`: `The org at <host> answered HTTP 403: {"error":"AI tools are disabled for this organization"}`
    (verified live 2026-08). The platform token is global across every org, so **never rotate or
    re-issue it over this error**. Ask BlueStep to enable AI tools for that org; until then the
    human hand-back, same as the `404` case.
  - **`401` from every org** → the token or its account, never one org. Do **not** request org
    enablement and do **not** try more orgs. The user checks the token (its Expires and Scopes, on
    the screen it was created on: BlueStep Docs, Authentication and tokens → "Create a platform
    token") or runs `b6p auth status --check`; if they can no longer reach that screen, the access
    the token depends on is gone. The fix is restoring the account's access or a token under an
    authorized account — not MCP enablement.
- **One token, one place.** The gateway and the b6p CLI use the same platform access token (`b6p_g_`, `b6p_t_` or the older `b6pt_`):
  `b6p auth login` or `b6p auth set` stores it encrypted in `~/.b6p/`, and the gateway gets it from `b6p` each time it
  connects. A `b6p` call that fails with a `401` means the same as here. To replace the token, the user runs one of these in their own terminal (each prints or stores a credential, so never run them yourself): `b6p auth login` again for a browser sign-in, or
  `b6p auth token rotate` (a refreshable token) or a new token with `b6p auth set`; the gateway picks it
  up at its next connect or after its next refused call, with no restart (Cursor: update the
  `B6PT_TOKEN` variable too).

### 3 — Resolve the target org (to a U-number)

The `org` param is a **U-number** orgKey (`U` plus digits) or a bare number. Resolve in this order:

1. **Task/user supplies a U-number** (or bare number) → use it directly.
2. **Else call `available_tenants`** and map the named subdomain / display name to its `orgKey`.
3. **`available_tenants` is a directory, not a limit** (the Docs, "Platform tools over MCP"): an org
   your token can reach works by U-number even when unlisted. So if the org is **not** listed, do
   **not** conclude it's unreachable — **ask the user for its U-number** (or derive it, e.g. from
   the `schema=U…` line of `read_log` with `scope: ORGANIZATION`, which needs the `ORG_LOGS`
   endorsement), then relay. Only a `defaultHost: null` on a **listed**
   tenant means unreachable (the tool's own description; the case was not seen) — don't
   `invoke_org_tool`; request MCP enablement for that org from
   BlueStep, and until then fall back to the human hand-back (author in the BlueStep UI, then `b6p script pull`),
   same as the 404 case in step 2.

If ambiguous or multiple candidates → **ask**; never guess which org to mutate.

### 4 — Map the op to an inner tool

Every op runs as an **inner tool** through the facade:
`invoke_org_tool(org, tool, arguments)`. Determine the inner `tool` + `arguments` from:

- an optional inline **`op:` hint** — e.g. `op: script_queries(action=ADD, scriptId=…, queries=[{queryId: …, groupId: allStaff}])` — if the task
  supplies one, or
- the free-text description otherwise.

Inner-tool **schemas are not surfaced natively** (the harness sees only the 4 meta-tools). When you
need an inner tool's input schema, call **`list_org_tools(org)`** and read it from there; the set
differs by org, so always list for the resolved org rather than assume a fixed catalogue. When you
already know the tool's name, `describe_tool(org, tool)` returns just that schema, or
`TOOL_NOT_FOUND` when the org does not serve it.

Use **read-only discovery** to fill/validate args before mutating — each via `invoke_org_tool`, e.g.
`invoke_org_tool(org, tool:"list_applicable_forms", arguments:{…})`. Read-only inner tools:
`list_applicable_forms`, `list_applicable_fields`, `list_field_access`, `describe_form`, `list_forms`,
`list_option_lists`, `list_views`, `list_record_types`, `lookup_script_by_name`, `list_script_scope`, and
the `get_*` readers. Ids are per org: resolve every `formId` and `fieldId` **by name** in the org you
are working on, never carry one over from another org
([gotchas/field-ids-not-portable-across-propagation.md](../gotchas/field-ids-not-portable-across-propagation.md)).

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
- **Flag what create time decides.** For a view, the columns, sort and criteria are part of the
  create (see [Create-time rules](#create-time-rules-and-completeness-read-back-queries-and-views)); for an
  option-list criterion say that it is unproven until the query has run, since the user may prefer
  to add it in the UI.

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
  the declarations are usable, and neither is a count such as `formsAdded` (the Docs, "Wire a script").
- **Confirm the expected accessor names appear** in the read-back — the specific property keys /
  const names the dependent `[CODE]` task will reference, not just "declarations changed."
- **A field that is missing from the declarations** may have no `formulaId`: such a field is left out
  of the types and of `list_applicable_fields` (the Docs, "Wire a script"). Repair per the
  `formulaId` bullet in [Known authoring quirks](#known-authoring-quirks), then re-run the read-back.
- Prove-out bar for the read-back is **"declarations sufficient to code against," not byte-parity** with
  `/b6p-pull` — the pull is still what the build verifies against, so it happens before the first push either way.
- **If the op created a query or view**, the same "success ≠ done" rule applies to the object itself:
  run the
  [create-time rules and completeness read-back](#create-time-rules-and-completeness-read-back-queries-and-views)
  before reporting the task complete.
- **If the op created a script** (`create_script`), pass `permissions` in the create (the Docs,
  "Wire a script") and read them back with `list_permissions`: it is not a testable component until
  the read-back shows the intended subjects.
- **`get_script_declarations` may be absent from a given org's toolset** (confirm via `list_org_tools`;
  no org is known to lack it).
  When it is, the declaration read-back step is impossible — fall back to a `b6p script pull` to refresh the
  script's `declarations/`.

### 7 — Bookkeeping (per entry point)

Spec-driven only: **mark `[x]`** in `tasks.md`, noting the tool(s) run, and **STOP** for review before the
next task. Conversationally there is no checkbox — just report what ran.

## Idempotency

**Object already exists** (re-run, or added manually) → detect via the `list_*` / `get_*` readers and
**skip with a report**. Do not error and do not duplicate. To check for a view, call `list_views` with
the form's id, or with `search` for its exact name (the Docs, "Views and queries": with no `formId`
it returns at most 100 views and has no next page). On a searched list read the `items` that came
back, not the total beside them. When you have the id, read it with `get_form` / `get_view` before
concluding it is absent.

## Safety / destructive-tool discipline

- **Approval before every mutation** — no exceptions, no batch-approving destructive ops.
- The platform token is **global-super**: every mutation runs as global admin. The approval echo is the
  guardrail. One exception: endpoint ops are additionally gated by the **ENGINEER ENDPOINT** custom
  privilege, so "global-super" does **not** guarantee END_POINT authoring — see
  [Known authoring quirks](#known-authoring-quirks).
- **Destructive tools** (the `script_*` wiring tools with `action: REMOVE` — `script_queries` REMOVE also drops
  the form dependencies attached to that group (no date; not re-run here) — `revoke_permission`, `set_permissions` with
  `mode: REMOVE` or `mode: REPLACE`, and the GraphQL `deleteUnit` without `dryRun`) run **only** when the task
  explicitly requires them, with **extra** confirmation. Out of default scope. To add or change a permission on
  an existing object use `set_permissions` with `mode: MERGE` (or `ADD`) — only on an org whose
  `set_permissions` takes a `mode`: see [The older tool set](#the-older-tool-set).
- **Schema creation is not MCP-reversible.** The wiring tools (`script_*`) undo with
  `action: REMOVE`, but schema ops (`form` / `batch_fields` / `option_list` / `view` /
  `record_type` / `create_mefr`) do not (the Docs, "Platform tools over MCP": almost no deletes). Treat
  every schema-authoring op as **effectively irreversible via MCP** — removal is a manual step in the
  platform UI. This raises the bar on the approval echo for schema creation; **never** guess a GraphQL
  delete to clean up (see [GraphQL reads and writes](#graphql-reads-and-writes)).
- **Never write to a script of an org this task only reads.** A `write_script_draft` switches a
  script to git, one way, and commits (the Docs, "Script builds").
- **The user's choices stay the user's.** Never widen a form's permissions so a script can read it,
  and never change `legacyPermissions` as a side effect
  ([reference/script-permission-checks.md](../reference/script-permission-checks.md)). Ask before
  accepting a held-back build ([reference/server-side-compile.md](../reference/server-side-compile.md)).
- **Test users are the owner's step.** The tools make no users (the Docs, "Platform tools over MCP",
  "What the tools don't do"), and an agent does not type a password, a test one included. So the
  owner creates each test user and sets its password; the agent can make the groups, grants and test
  records around it. When a task's done-when has a check as a user who is not a super user, **ask for
  those users when the task starts**, not at the testing step.
- **Approval denied / partial failure** → leave the task `[ ]`; report exactly what did and didn't apply;
  **never** mark done on partial success.

## Supported tool set

The **gateway** exposes only **4 meta-tools** in-session. The per-org tools are reached _through_
`invoke_org_tool` and listed live by `list_org_tools(org)`; the table of what they cover is in the
BlueStep Docs, Agent user manual → "Platform tools over MCP" ("Find the right tool"). What the
plugin adds:

- **Wiring an import** (`script_record_types`, `script_queries`, `script_forms`,
  `script_field_access`): follow the order and the answers in the Docs page "Wire a script". A form
  with many entries per record is passed to `script_forms` by its multi-entry view (MEFR), under a
  query group that is a saved query of records on an endpoint, or with no `groupId` on a merge
  report; the MEFR itself is not a query group. Changing a field's access level:
  [gotchas/field-access-writability.md](../gotchas/field-access-writability.md).
- **`create_mefr` only when the design needs a custom MEFR** that `list_views` does not already
  show (a new multi-entry form came with a built-in one). It is a **schema op with no MCP
  inverse** (cleanup is UI-only), so it gets the raised approval-echo bar from Safety above.
- **Permissions**: `set_permissions` with `mode: MERGE` or `ADD`, the built-in entries that cannot
  be taken off, and the aliases are in the Docs page "Platform tools over MCP" ("Permissions").
  With `REMOVE`, `type` is required but not read (no date; not re-run here). Read the result back
  with `list_permissions`.
- **Answers carry no `null`s** (as seen on the tools' answers; not re-run for this sentence): a
  missing key means "no value". An untouched boolean is a missing key, not `false`.

### The older tool set

Whether any org still serves the older names was not checked (one `list_org_tools` on an org of the
lowest build would settle it), so this section stays. **Before the first call to an org, run
`list_org_tools(org)`** and use the names it lists; never send a newer-set argument to an older-set
tool. This page and the Docs write the newer names.

| Newer set | Older set | What differs |
| --- | --- | --- |
| `script_queries`, `script_forms`, `script_field_access`, `script_record_types` with `action: ADD \| REMOVE` | `add_queries` / `remove_queries`, `add_forms` / `remove_forms`, `add_field_access` / `remove_field_access`, `add_record_types` / `remove_record_types` | Same other arguments; the older pair has no `action` |
| `batch_fields` (`fields`: a list) | `field` (`field`: one field, plus `fieldId` on UPDATE) | One field per call on the older tool |
| `option_list` (`name` creates a list, `listId` updates one) | `create_option_list`, `update_option_list` | |
| `set_permissions` with a required `mode` | `grant_permission` (one subject, keeps the rest); `form_permission` (forms only, has its own `mode`) | **The older `set_permissions` has no `mode` and replaces the whole local list** |
| `list_forms` with `includeFields: true` | `list_forms_with_fields` | The older `list_forms` has only `search` and `limit` |
| `read_log` with `scope: SCRIPT \| ORGANIZATION` (and `query` to search) | `read_script_log`, `read_organization_log`, `search_script_log`, `search_organization_log` | |

A call that answers `TOOL_NOT_FOUND` named a tool from the other set: check `list_org_tools(org)` again
and use that set's name.

**Check for `mode` before every `set_permissions` call.** On an org on the older set,
`set_permissions` takes only `objectId` and `permissions` and **replaces the entire local list** with
what you send — a call meant to add one subject removes every other one that can be removed. Read its
schema with `describe_tool(org, "set_permissions")`: no `mode` property means the older tool. There, add
or change one subject with `grant_permission` (it leaves the others as they are), take one off with
`revoke_permission`, and keep `set_permissions` for a deliberate full replace with the current list from
`list_permissions`.

The older set's `form_permission` (forms only) has its own `mode`, and there **omitting it
means `MERGE`**. `REPLACE` makes the list exactly what you pass and must name every
`deletableState: NO` entry, or the whole call is refused. Before the `mode` was added the tool
replaced the whole list, so if an org's `form_permission` schema has no `mode`, treat it as a full
replace. (verified 2026-11 in the older set's schema)

### GraphQL reads and writes

Some steps on this page read or write through GraphQL (`relateQuery`, `remoteObject`,
`updateRelateQuery`, `updateScriptMergeReport`, …). GraphQL runs from a browser tab signed in to
that org: follow [../reference/gql-in-a-tab.md](../reference/gql-in-a-tab.md). A mutation needs the
user's yes first (step 5; a tab write is put as one plain sentence). When no tab can run it, the
user hears in plain words what was not done, never a query to run, and a read-back that could not
run is reported as **not done**.

### Known authoring quirks

What the Docs pages above do not have yet. Each bullet says when it was last seen.

**Forms & fields**

- **Reading a field's `width`, `height` and `defaultValue`.** `get_form` leaves out a field's width
  and default (the Docs, "Build a data model"); it does return each field's `formatType`, the value
  to send when creating a field like it (seen 2026-12-09), as `list_forms` with `includeFields` is
  said to. Read the rest over GraphQL (ran as written 2026-12-09):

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
  you have not used, introspect it with `__type(name: "<type>") { fields { name } }`, one `__type`
  per query. For one field, read
  `remoteObject(id: <fieldId>) { ... on RelateFieldWrapper { defaultValue } }`.
- **A read-back counts only if the reader can see the property and the value has the right shape.**
  A reader that does not return the property proves nothing, and neither does *a* value: check it
  is the kind of value the property holds. An option-list field's default reads back over GraphQL as
  a key object, never as a name string; a string there means the default points at no option and
  does nothing in the UI. (verified 2026-11; the key object seen again 2026-12-09)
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
- **A base record type**: `record_type` with the Relate app's ID as `parentId` and `baseType: true`
  creates the base type together with its base form. Read the created type back (`get_record_type`)
  and confirm `baseType: true` and a `baseForm` exist before building on it (no date; not re-run
  here: a base type cannot be deleted).
- **Set a new base record type's Summary and Display fields before anyone creates records.**
  `record_type` takes neither. Set the summary fields with `form` UPDATE
  `summaryFields` on the base form (this also gives the form its default view), and the Display field
  with the GraphQL mutation `updateRelateRecordType(inputs: [{topId, displayField: {topId: <fieldId>}}])`
  or in the record type's admin page.
  Records of a type left without them have been reported not to open in the UI. (verified 2026-11:
  both writes and their read-back)
- **Option lists.** Do not renumber items one by one over MCP, since one change shifts every item
  after it: set the first item's Sort to 1 in the UI and let it renumber the rest. `option_list`
  CREATE takes item names only: set each item's `value`, `cssClass` and `cssStyle` with
  `option_list_item` afterwards. A list's `description` is accepted and not stored, and an item has
  no alternate ids to set. (verified 2026-11; on 2026-12-09 a create's answer had no `description`
  key, and no later read was made)
- **A `batch_fields` UPDATE of `formulaId` overwrites an existing identifier without a
  warning and without the field-formula update the UI Rename runs** — confirm the field has none
  first; see [reference/fid-alternate-identifier.md](../reference/fid-alternate-identifier.md).
  (verified 2026-10) To repair a field that has no `formulaId` (it is left out of the declarations;
  an `altIds` `FID` entry does not replace it): a `batch_fields` **UPDATE** setting `formulaId`.
- **`altIds` is not a general field-setter.** It writes key/value alternate-id entries and nothing
  else: a plausible-looking key (e.g. `uniqueId`) "succeeds" by appending an alt-id entry while the
  platform field it resembles stays unset — a success response proves no specific platform field
  was set. Concrete case: an altIds entry keyed `uniqueId` does not set an ON_DEMAND formula's
  required **Identifier** — `onDemandIdentifier` on `create_script` / `update_script` does.
  (verified 2026-11)
- **Signatures.** A SIGNATURE field with `signatureFormatType: SIMPLE` renders BLANK unless its
  Right Label is set (verified 2026-07; on 2026-12-09 the tool made one without `rightLabel`, and
  how it renders was not looked at). So **always pass `rightLabel`**, set to the signer's role
  (Employee, Nurse, Administrator), and create signatures as SIMPLE (the tool's default). SECURE
  is a separate digital-signature workflow, not a stricter SIMPLE: use it only when asked for it by
  name, never because a document says "notarized". `displayCredential: true` adds the signer's
  credential to the signature: a signer with an entry on the Credentials form (`FID credentials`)
  showed as "name, credential, date and time", and without the member as "name, date and time". A
  signer with no Credentials entry looks the same either way. Pass it when the organization has
  that form, and read it back over GraphQL: `displayCredential` on the field, inside a fragment on
  `RelateSignatureSimpleField` (`relateForm(id) { fields { … } }`).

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
  - **The fix is a grant, not a permanent UI hand-back.** Surface the missing privilege to the user
    as a one-time setup step; if it will not be granted, hand **all** endpoint work (create + wire)
    to the platform UI for that session.
- **Which script types need a permission grant** (as reported 2026-09, not re-run here):
  - **MergeReport** — yes, on the report. Reader is enough.
  - **EndPoint** — yes, on the endpoint; with "Run as Super User" off, also on the forms it uses.
    Reader is enough with "Run as Super User" on; with it off the right level is not established, so
    read back and test before settling on one.
  - **Formulas** (pre-save, post-save, pre-edit, pre-delete, scheduled, on-demand) — no grant on the
    formula. What a formula's caller may read:
    [reference/script-permission-checks.md](../reference/script-permission-checks.md).

  On an org whose `set_permissions` has no `mode`, add with `grant_permission`
  ([The older tool set](#the-older-tool-set)).
- **A `lookup_script_by_name` miss.** The lookup matches the exact name (the Docs, "Platform tools
  over MCP"). A script whose creation half-failed can appear as a
  **folder child** in the folder readers (`get_folder` / `list_folders`) while matching nothing by
  name. Rule: on a miss, **list the folder and compare exact display names**
  before concluding the script does not exist; only then create. (verified 2026-08, one case)
- **`create_script` refuses a `primaryFormId` the formula reaches only through a record category**
  ("must be a form this formula can reach …") and creates nothing (verified 2026-11). Create the
  formula without it, add the category with `set_category_requirement`, then set `primaryFormId`
  with `update_script` (order as reported 2026-09, not re-run here). Never stand in for a Primary
  Form with a form-id check in code: a save formula with no primary form never runs (BlueStep Docs,
  BlueStep.js (BSJS) → Formulas, "Write a formula").
- **`update_script` with `name` does not rename a formula** (run 2026-12-09): the version goes up and
  the name stays. The same call renamed an endpoint and a merge report. Read the name back after a
  rename; for a formula, hand the rename to the user.
- **Merge Report settings the gateway tools can't set.** `create_script` / `update_script` take
  `primaryFormId` for a FORMULA only. For a MERGE_REPORT, set these with the GraphQL mutation
  `updateScriptMergeReport(inputs: [{ topId, … }])` (route and approval as in "GraphQL reads and
  writes" above), and read them back with `remoteObject(id:)` on `ScriptMergeReport`. All three were
  set this way and read back (verified 2026-11); `primaryForm` and `availableFromQuery` were also
  seen in the setup wizard, and `useForEditing` is the name of the wizard's checkbox for it.
  - `primaryForm: { topId: "<form id>" }` — the wizard's Primary Form. Set it **before** adding a
    multi-entry form to the report when the code needs the current entry; with no Primary Form, add
    the form's MEFR and the binding is all the record's entries (the two bindings: BlueStep Docs,
    BlueStep.js (BSJS) → Forms and queries, "Pick all entries or the current entry");
  - `useForEditing: true` — "Allow this merge report to be used to edit data" (what it does:
    BlueStep Docs, BlueStep.js (BSJS) → Merge reports, "Edit entries from a merge report");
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
- **A schedule.** `schedule` takes a `kind` and its fields plus an optional `timeZoneId`;
  read it back with `lookup_script_by_name`. Set `timeZoneId` to the zone the code computes "today"
  in: a zone with the same offset and no daylight saving is one hour off half the year, and
  date-window logic then runs against yesterday. (reported 2026-09 from production, not re-run here)

### Create-time rules and completeness read-back (queries and views)

How a view is made and changed is in the BlueStep Docs, Agent user manual → "Views and queries": the
`view` tool refuses a create with no `displayColumns`, `create_mefr` starts with one column (the
form's first field), `update_view_criterion` changes one criterion, and `maxRows: 0` means no rows.
What the plugin adds:

**Create time is the only cheap moment.** Pass columns, sort and criteria in the create, on every
path that takes them (the `view` tool, a raw GraphQL `createRelateQuery`). For a MEFR, when its
column matters, create the intended first field before the MEFR — or plan the UI edit up front.

Updating an **existing** view's `displayColumns` / `filterColumns` / sort configuration has failed
with `SecurityException: AI tools are not permitted to perform DELETE operations` (no date; not
re-run here, and part of it may be out of date now that `update_view_criterion` is served). What
**does** still work on an existing view: **scalar property** updates. So **route column/filter/sort
edits on existing views to the platform UI** (hand back, then continue), and assume any update that
replaces **child components or collections** on an existing object fails the same way.

Option-list criteria carry an extra trap: the `view` CREATE tool accepted and persisted a
SINGLE_OPTION_LIST search criterion given as an option-item topId, reported success, and `get_view`
read it back — but query **execution** then failed with an opaque `INTERNAL` server error
(verified 2026-08; on 2026-12-09 a criterion sent as the option's label was stored as its id, and
that view ran). Treat an option-list criterion as **unproven until the query has been executed**:
after creating an option-filtered query, run it (a `relateQuery` with a small count, by the route in
[GraphQL reads and writes](#graphql-reads-and-writes)) — a read-back of the definition is not enough.
Repairing a broken criterion is a UI hand-back (remove and re-add the criterion there).

For a permission/security query the column set is fixed and one column wide:
[reference/staff-query-permission-gating.md](../reference/staff-query-permission-gating.md).

The declaration read-back of step 6 has a twin for **query / view creation**, and it is **equally
mandatory**: a create call's success response is not proof the object is complete. After creating a
query or view — on any path (`view`, `create_mefr`, `createRelateQuery`) — **read the object back**
and check each row below. `get_view` does not return a query's categories or the unit it runs in.
Read the categories with `inspector`, and the unit with a GraphQL read of the query's `remoteObject`,
by the route in [GraphQL reads and writes](#graphql-reads-and-writes). GraphQL is also the fallback for
the categories, on an org that does not serve `inspector`. If a row's read cannot run, report that row
as **not checked** — never as passed.

| Check | Expect | Read with | Why it can go wrong silently |
| --- | --- | --- | --- |
| `displayFields` | non-empty — and for a MEFR, that the **seeded column is the intended field** | `get_view` | `create_mefr` always seeds one column, so its check is *which* field got seeded |
| `recordTypes` | expected type(s) | `get_view` | categories are categories **of** a base record type; without it the filter has nothing to hang on |
| `searchComponents` | non-empty, **unless** the query is meant to filter by category only | `get_view` | empty criteria and no category filter **fails open** — the query matches **every** record of its record type. A category-only query (record type + must-have category, no criteria) is correct with none |
| `mustHaveCategories` / `mustNotHaveCategories` / `oneOfCategories` | expected sets | `inspector` with the query's id as `graphableId`: each category is a `uses` entry whose `description` is "Must have category", "Must not have category" or "Requires any of categories" (the one-of kind). `counts.withheld` never counts a category, so it does not explain a missing one. `inspector` also drops, uncounted, a link it cannot load, so confirm a missing category over GraphQL, which is the fallback too: `remoteObject(id) { ... on RelateQuery { mustHaveCategories { displayName } mustNotHaveCategories { displayName } oneOfCategories { displayName } } }` | the first two were accepted on create and **stored neither** (verified 2026-10); `get_view` shows no category, stored or dropped |
| run unit | for a lookup, a fixed unit that holds every record the code must find | GraphQL: `unitKey` on the same `RelateQuery` | a view with a unit pinned runs there whatever unit is passed; with none it runs in the unit you pass (the Docs, "Views and queries"). Symptom: a record silently missing from a builder or endpoint |

Repairing dropped categories: a follow-up `updateRelateQuery` **also** drops them **unless
`recordTypes` is sent in the same mutation** — the repair call must carry the record types alongside
the categories, not the categories alone. Confirm the repair with the category read above.
(verified 2026-10)

To pin a view's run unit, pass the `unit` argument of the gateway `view` tool, and send `recordTypes`
and `mustHaveCategories` again in the same call, or the categories can drop (reported 2026-09 from
production, not re-run here). Then repeat the `unitKey` and category reads above.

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
