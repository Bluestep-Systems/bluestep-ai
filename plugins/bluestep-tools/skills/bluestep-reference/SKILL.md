---
name: bluestep-reference
description: Where and how to read the BlueStep Docs, the source for the BlueStep (B6P) platform, BSJS (formulas, endpoint scripts, merge reports, the B API), REST, GraphQL, b6p and the platform tools, plus the few files the Docs do not cover yet (the [PLATFORM] authoring procedure, the task close-out, the client-data rule, gotchas still to check). Consult it first when implementing, reviewing or documenting a BlueStep component.
---

# BlueStep reference

## 1. Read the Docs before acting

The public BlueStep Docs are the source for platform facts. Read the page before you write code, plan a platform change or answer a platform question; do not work from memory. Where a Docs page and a file below disagree, the Docs win: tell the user, so the file gets fixed or removed.

## 2. Where to read, in this order

1. **The local copy.** Open `~/.bluestep/docs-copy/files/README.md` with the file-reading tool; every page is under `~/.bluestep/docs-copy/files/`. On Claude Code a session-start hook keeps the copy fresh and says so at session start when it could not: with no such line, read the pages straight away. Elsewhere (Cursor, Codex, a subagent) check `~/.bluestep/docs-copy/state.json`: when the copy is missing or `refreshedAt` is more than 7 days old, run `node "${CLAUDE_PLUGIN_ROOT}/skills/bluestep-reference/scripts/docs-refresh.mjs"` once and read `state.json` again. The script prints nothing and exits 0 even when it wrote nothing. Still no fresh copy: give the user that command, with its full path, to run in their own terminal, and go on with the older copy (say it may be stale) or step 2.
2. **The exact text over the network.** The page's address plus `.md`: Bash `curl -fsS "https://gateway.bluestep.net/support/docs/README.md"`, PowerShell `curl.exe -fsS "…"` (plain `curl` is an alias there). Relative links resolve against that address; encode spaces as `%20`.
3. **Last resort.** A web-fetch tool that summarizes, because it does not return the exact text.

## 3. Start pages

Start at the top `README.md` and follow its links; each link says when to read the page. For script work (a formula, an endpoint script, a merge report) open `Building/BSJS/README.md` first and its "Read these first" list. The usual path is three reads: section README, sub-folder README, page.

## 4. No README link matches

Search the local copy for the exact symbol or error text, for example `grep -ril "<term>" ~/.bluestep/docs-copy/files/`, then this skill's folder.

## 5. No copy and no network

Say so in one line, and state no platform fact from memory.

## 6. What stays in this skill

Open a file when its words match the task:

- `conventions/mcp-platform-authoring.md` — the procedure for every `[PLATFORM]` authoring or wiring step through the gateway MCP (connection check, target org, tool, approval, read-back)
- `conventions/close-out.md` — a task's close-out when change propagation is on
- `conventions/client-data.md` — no real client data in anything committed; placeholders; the hook and the git checks
- `conventions/public-facing-api.md` — an API outside consumers call, and its consumer account
- `conventions/client-form-markup.md`, `conventions/ts-in-template-literal.md` — markup of platform-drawn fields; a backtick inside `B.out`
- `reference/server-side-compile.md` — saves through GraphQL or the editor, and other builds the Docs do not have yet
- `reference/gql-in-a-tab.md` — run a GraphQL query or mutation from a signed-in tab (the agent's own calls, never component code)
- `reference/api-patterns.md`, `reference/code-patterns.md` — `mergeTag()` codes, RelateScript `runFormula`, merge report skeletons
- `reference/fid-alternate-identifier.md` — `FID=` alternate ids, the Formula ID, the on-demand Identifier
- `reference/endpoint-urls.md`, `reference/internal-loopback-fetch.md`, `reference/session-cookie-forwarding.md` — `/b/` addresses, one endpoint calling another, the session cookie
- `reference/script-permission-checks.md` — a script checking its caller's permissions
- `reference/current-record-bindings.md`, `reference/multi-entry-in-multi-entry.md`, `reference/relate-consolidated-entry-reports.md`, `reference/mcp-read-multi-entry-forms.md` — multi-entry forms: bindings, sub-entries as JSON, one row per entry, reading over GraphQL
- `reference/units-records-form-rows.md`, `reference/option-list-export-values.md` — creating units, records and rows; option export values
- `reference/staff-query-permission-gating.md` — gating by a staff permission
- `reference/b-include-element.md`, `reference/merge-report-async-loading.md`, `reference/merge-report-memo-json.md`, `reference/merge-report-urls.md`, `reference/named-controls-submit.md` — merge reports: `<b-include>`, loading from RelateScript, a memo-JSON widget, RelateScript lookups, radios
- `reference/csv-parsing.md`, `reference/git-site-spa.md`, `reference/relatescript-relationship-fields.md` — an uploaded CSV; GitSites; an empty relationship field in RelateScript
- `gotchas/common-gotchas.md` — SweetAlert2 versions, npm packages, matching options across fields
- `gotchas/fetched-resource-code.md`, `gotchas/recordquery-session-unit.md`, `gotchas/single-entry-no-entry.md`, `gotchas/meetscriteria-formula-context.md` — `code()` is 0 on success; a query in the session's unit; a single-entry form with no entry; `meetsCriteria()` in a formula
- `gotchas/field-access-writability.md`, `gotchas/connected-relationship-fields-inspector.md`, `gotchas/field-ids-not-portable-across-propagation.md` — field access rows; the dependency inspector; field ids across orgs
- `gotchas/read-relatescript-source.md`, `gotchas/relate-query-over-mefr.md` — data markers in a legacy report; extending a RelateScript formula; a Relate query over a multi-entry form
- `gotchas/merge-report-primary-form-required.md`, `gotchas/merge-report-editability-is-component-level.md`, `gotchas/merge-report-console-logs.md`, `gotchas/viewurl-is-javascript-call.md` — merge reports: no Primary Form, editable fields, logs, a wrapped `submitForm` link
- `gotchas/build-sourcemap-embeds-source.md`, `gotchas/cross-org-push.md` — removed text left in built files; pushing to another org
- `gotchas/windows-powershell-utf8.md` — an agent's PowerShell read-replace-write that garbles accents and dashes on Windows

Older b6p (0.8.x, WebDAV, `draft/info/`, deploy-lib): `${CLAUDE_PLUGIN_ROOT}/skills/b6p-push/references/legacy-082.md` and `legacy-deploy-lib.md`.

## 7. A Docs page is wrong or missing

Tell the user, and send it upstream with `/bspecs-feedback`.
