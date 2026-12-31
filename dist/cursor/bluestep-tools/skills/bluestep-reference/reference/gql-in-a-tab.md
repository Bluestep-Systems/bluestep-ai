---
description: "The plugin's rules for running a GraphQL query or mutation from a browser tab signed in to the org: Claude picks the route and opens the sign-in page, checks who is signed in before every write, asks for a yes before a mutation (the tab-guard hook asks again), keeps prompts few, and with no route tells the user in plain words what was not done; plus what only GraphQL or git reads"
---

# GraphQL on an org: from a signed-in tab

This page is the agent's own tooling on an org, run from a signed-in tab. It is never a pattern for
the code of a BlueStep One component: a component reaches data only through its host.

> This page holds only what the BlueStep Docs do not have yet: how the plugin's agent runs GraphQL from a signed-in tab (what to say, when to ask, what to report), and a few reads no tool covers. The platform side is in the BlueStep Docs, Agent user manual: "Platform tools over MCP" (which tool reads what; `graphql_query`, `graphql_mutation` and the record tools are not served to outside agents) and "GraphQL" (the CSRF token from a `HEAD /gql`, which stays the same for the session; check the HTTP status before you parse the body; a 403 `Invalid or missing CSRF token` is not a GraphQL answer; a 400 with an empty body means `/gql` was opened as a page; reads and writes of record data). Where this page and the Docs disagree, the Docs win.

Claude picks the route; the user never has to, and never hears about it. Do not tell the user which
tool an org serves, why a route is missing, or how `/gql` works. The only thing the user may be
asked to do is sign in, on a page Claude opened for them.

## The route

GraphQL runs from a signed-in tab. The gateway does not serve `graphql_query`, `graphql_mutation`,
`get_record`, `query_records`, `run_saved_query` or `find_tagged` (they went with BlueStep release
26.10.21.02; no source is given for the release number), so a `TOOL_NOT_FOUND` for one of them
means: use a tab. A query written for `graphql_query`, or a note that says a read was made "over the
gateway", runs unchanged as a `/gql` POST from a tab.

Before reaching for GraphQL, use the gateway's own tool when one covers the read (the table is in
the Docs page "Platform tools over MCP"). With no browser tool in the session (no tool that can
open a page and run JavaScript in it), or when the user did not sign in, there is no route: see
*When nothing can run it*.

## What only GraphQL or git reads

No gateway tool reads these:

- **published** BsJs code: the `master` branch in a b6p pull's `draft/.git` (a pull clones the
  `draft` branch and every other branch; seen in a local clone 2026-12-09). Reading
  `contents` over `/gql` is discouraged: a `contents` *write* moves a script to git (one-way; as
  reported);
- a field's `listOptions`, a form's `formLayout`, an alias resolved to its `topId`, or a
  component's `publishedSha` (under the script's `config`), all through `remoteObjects`;
- a site's pages and menus (its `children` tree): `get_site` answers the site's type, names and
  home page, and `page` creates or updates a page; neither reads the tree (tool descriptions read
  2026-12-09).

A legacy RelateScript formula's source is one more: the gateway's script tools do not read it, and
`remoteObject(id) { xml }` over `/gql` returns it (BlueStep Docs, BlueStep.js (BSJS) → Formulas,
"Read and review legacy RelateScript").

## The call from a tab

Open the org's site in the browser tool: `https://<defaultHost>`, with the `defaultHost` that
`available_tenants` returns for the org. In the Claude desktop app use its own browser pane, not
Chrome. Stay on an app page, not on `/gql` itself (opened as a page it answers a 400). Run:

```js
const query = `{ user { id super } }`;
const variables = {};
const head = await fetch("/gql", { method: "HEAD", credentials: "same-origin" });
const res = await fetch("/gql", {
  method: "POST",
  credentials: "same-origin",
  headers: { "Content-Type": "application/json", "B6P-CSRF-TOKEN": head.headers.get("B6P-CSRF-TOKEN") },
  body: JSON.stringify({ query, variables }),
});
const body = res.ok ? await res.json() : { errors: `HTTP ${res.status}: ${await res.text()}` };
JSON.stringify(body.errors ?? body.data); // the last expression is what the tool returns
```

- **Check who is signed in first** with the `{ user { id super } }` query above, and note the id.
  `user: null` means no session (seen signed out, 2026-12-09): the page you opened is the sign-in
  page, so ask in one line, naming
  the org by its display name and nothing more technical: "Please sign in to <org name> on the page
  I opened in the browser." Then run the check again. A sign-in lasts on that machine; when it has
  expired, open the page again and ask the same way.
- **Check again before every write, and after the user signs in again.** A *Temporary Login*
  switches every tab of that site to another user (not re-run here). If the id changed, stop and
  tell the user who the tab is now signed in as; go on only once it is back to the user who started.
- **An empty answer is not proof.** The tab runs with the signed-in user's rights. When the user is
  not `super` and an answer
  is empty or `null` where you expected something, report the check as **not done** ("I couldn't
  see the query's categories, so I couldn't check them"), never as passed and never as "the
  platform dropped it".
- **Return only what the task needs.** Browser tools cut a result at about 1,500 characters, so map
  the answer to the ids and fields you need inside the script before returning it. Save a long
  answer to disk rather than copying it out of the chat.

## Writes

A mutation through a tab is still a platform write, and it needs the user's yes first, as an
`invoke_org_tool` call does (`conventions/mcp-platform-authoring.md`, step 5). Say it in one plain
sentence: what changes, on which org by its display name, and why ("I'll add the two missing
categories to the staff lookup query on <org name>, so it stops matching everyone."). Show the
mutation itself when the user asks for it. Start the script with the same sentence as a comment: on
Claude Code the plugin's `tab-guard` hook stops any script that holds a mutation and asks again,
showing the script, so the comment is what the user reads there.

**A save made by pressing the page's own button is a write too**, and it needs the same yes in chat
first: the page sends the mutation, so the script shows none. Start that script with the same kind
of comment ("// Saves: …"). The `tab-guard` hook asks when a script opens with a comment that says it
saves, submits, signs or deletes, or clicks a control named Save, Submit, Sign or Delete. It does
not see a click or key press made with the browser's `computer` tool, a control with another name, or
a page function the script calls itself: there the yes in chat is the only check, so never tell the user that a card or a prompt will come.

Write the mutation out in full in the script; never build it from pieces at run time, and never
pass it through a page that runs code from its address, so what the user approved is what runs.

Every prompt is a stop for the user, so ask as few times as the work allows:

- **One script per change, not one per save.** Put all the saves of one check in one script.
- **Write each id in the text, one object per call.** A loop over ids builds the mutation at run
  time, which the guard cannot read, so it asks again.
- **With the `bluestep-one` plugin** (Claude Code only), its own tab guard shows a fuller card
  first: the script's opening comment, the site the tab is on and, behind *Show details*, the
  mutation. A script that changes data and does not open with that comment goes back to Claude
  with no card, and nothing runs.

## Build and publish a BlueStep One component

Not from a tab: use the b6p CLI, `b6p component build | status | publish`, in the component's repo.

## When nothing can run it

Tell the user what was not done and what it means for their work, in plain words. Never ask them to
run a query, and never explain the cause in platform or tool terms.

- **A check or read-back** → report it as **not done**, never as passed: "I couldn't confirm the
  query's categories were saved, so I can't say yet that it only matches the right people." When
  you know where the platform UI shows the same thing, say where to look; do not guess a path.
- **A write** → say what still has to change and where to make it in the platform UI. The task
  stays open.
- **No browser tool** → add one line on how to let Claude do it next time, in the words of the tool
  the user is in (for example, the browser pane of the Claude desktop app).
