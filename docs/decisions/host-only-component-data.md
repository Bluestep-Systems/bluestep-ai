# ADR: A BlueStep One component reaches data only through its host

**Status:** Accepted (2026-12-16).

**Date:** 2026-12-16

**Relates to:** [`docs-and-plugin-reference.md`](docs-and-plugin-reference.md) (the Docs are the
one source of platform knowledge, so the host recipes go there),
[`platform-mcp-integration.md`](platform-mcp-integration.md) (the agent's own GraphQL from a
signed-in tab), [`change-propagation.md`](change-propagation.md) (`/b6p-propagate` and its change
log).

## Context

A BlueStep One custom component gets a `host` object (`ComponentHost`) that reads and writes for
it. The host applies the viewer's rights, batches many reads into one request, tells a field the
viewer may not read from an empty one, and brings the offline queue, `expectedVersion` and the
conflict prompt. While BlueStep One was being migrated, a component could also send its own
GraphQL to `/gql`, and the `bluestep-one` reference taught both: rule R-16 said to pick one path
per piece of data, two whole gotcha files covered `/gql` reads and writes, and gate 3b looked for
direct GraphQL writes.

That is no longer allowed, and the tools kept pulling the other way:

- Agents called something a "host gap" when a host way existed, because nothing said, per job,
  what the host way is. In one measured workspace most of the direct calls left had a host way
  already; the real gaps came down to a handful of causes.
- The public plugin said "report it to the platform team" in four places and named no channel.
- Nothing stopped a direct call from reaching a published build.

## Decisions

1. **R-16 is host only.** Component code never sends its own request to `/gql` and never carries
   a GraphQL document. A host that falls short is fixed in the host, never worked around. The
   `/gql` gotcha files are gone; what still held is rewritten as host recipes or as labelled
   probes.
2. **The recipes live in the BlueStep Docs**, section *Building › BlueStep One components*: one
   recipe per job (call, what it gives, traps), *Known host gaps*, and *Before you report a gap*.
   The plugin reference points there from one place, *Host recipes* in its `SKILL.md`.
3. **One gap path, named once.** The checklist in *Before you report a gap*; then the internal
   plugin's ask flow where it is installed, else `/bluestep-tools:bspecs-feedback` with kind
   `request capability`. Every other mention points to that one place, so a new feedback flow
   changes one paragraph.
4. **A build gate and a shell hook guard it** (a guard, not a wall, until the platform refuses
   such a bundle; *Consequences* lists what they do not reach). Gate 3c (`tools/direct-gql.mjs`) scans a
   component's `src` for a request to `/gql` (any method), a GraphQL helper call, or a GraphQL
   document, and stops the build with each hit's file and line. The push guard
   (`hooks/push-guard.mjs`, `PreToolUse` on `Bash|PowerShell`) runs the same check on a `git push`
   or a `b6p component build | publish` aimed at a repo in the project config, and refuses it on a
   hit. It fails closed when the config cannot be read. The gate catches a build run by the skill;
   the hook catches the same push typed by hand in the session.
5. **Two ways through, both dated.** A call that waits on a reported gap passes with a row in the
   component README's *Direct calls* table (file, call, why, the ask, the date); a row with no ask
   or date fails, and a row for a call no longer there fails too. A repo that already held direct
   calls can write a baseline that lasts at most 60 days and only shrinks; an expired one passes
   nothing. A baseline line counts its calls, and once committed the file is checked against the
   last commit, so deleting it and writing a fresh one, or moving its dates, does not buy time.
6. **The agent's own GraphQL stays, scoped.** Creating or registering a component from a tab (until
   `b6p` has a command for it), probes on a test org, `/b6p-propagate` and the GraphQL reference
   in `bluestep-tools` all stay. Each says once that it is the agent's own tooling, never a pattern
   for component code; a probe line starts "Probe, run by the agent from a tab". The scanner reads
   only a component's `src`, never plugin tools.
7. **Build and publish go through `b6p component build | status | publish`** (b6p 1.9.0 or later),
   not GraphQL from a tab. The tab guard therefore lost its free pass for a lone build or publish:
   every mutation from a tab is put to the user.
8. **Gate 3b counts host writes only** (`formEntries.create | submit | save`, `draftSession`,
   `useFormDraft`), since there are no others to count.
9. **The UX check measures what it did.** Checked live: the host's requests go through the page's
   `fetch`, so the probe counts them, under the host's operation names, a batch of host calls
   counting once. Its wording now says so.

## Consequences

- **What the block does not reach.** Cursor and Codex (`bluestep-one` is Claude Code only), a
  push from a plain terminal, and a call built at run time that the source text does not show.
  The only block that reaches all of them is the platform's build refusing such a bundle; that is
  asked of the server's owner and not built here.
- **Not blocked on purpose:** `POST /api/v1/uploads` and a component's own `/b/` endpoint. The
  upload recipe is in the Docs; nothing enforces it. A `HEAD /gql` used as a server clock is a
  direct call and needs a *Direct calls* row tied to the clock gap's ask.
- **The change log does not record components.** `change-log.sh` logs nothing for a component's
  `git push` or `b6p component build | publish` (checked by feeding it those calls): a component
  is built and published on its own host, and `/b6p-propagate` does not move it.
- **The push guard reads the working tree, not the commits being pushed.** A call removed from
  the files but still in a commit passes; a call added to the files but not committed is refused.
  Reading each pushed commit would mean resolving the remote's refs on every push; the build's
  gate 3c, on the platform's copy, is the check that counts.
- **The push guard runs inside the hook timeout.** It scans the whole `src` on each push; a file
  of several MB (a bundled vendor file) takes a fraction of a second, but a very large tree can
  reach the timeout, and a hook that times out lets the command run.
- **What the push guard's matcher does not see.** It hooks `Bash` and `PowerShell` only: a push
  run through the desktop app's `run_in_terminal`, or from a remote device's browser, is not
  checked.
- **A URL built from pieces passes.** `"/g" + "ql"`, or a path read from config, names no `/gql`
  in any one string; only the platform-side refusal would catch it.
- **Existing repos with direct calls** stop at gate 3c until each call has a row or the repo has a
  baseline; the baseline's 60 days is the time to move them.

## Still open

- A `b6p` command to create and register a component; until it ships, the create runs from a tab.
- The platform-side refusal of a bundle that sends its own GraphQL.
- The internal plugin's own reference and tools, changed by that repo's own path.
