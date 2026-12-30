# Build and publish a custom component

Load before building or publishing, when a build fails, and when setting a component's summary,
description or use cases.

A line that starts "Probe, run by the agent from a tab" is the agent's own check on an org; it is
never a pattern for component code, which reaches data only through its host.

A push to `draft` serves nobody. A commit is served only once it is **built** and **published**;
publishing fast-forwards the protected `master` to the built commit, and that is what the tenant
serves.

## With the b6p CLI

Three commands build, read and publish a component (in b6p since 1.9.0): `b6p component build`,
`b6p component status` and `b6p component publish`. Run them inside a clone of the component's
repo, or pass the repo URL as the last argument. Outside a clone and with no URL, b6p prints this
and exits 1:

```text
No component repo URL. Run this inside a clone of the component's repo, or pass the URL: b6p component <verb> https://<host>/git/component/<name>.git
```

Build and publish only a component listed in the project's `components[]`. The agent never builds
or publishes from a browser tab. The first b6p call after a while may print
`Session expired/etc, attempting to re-authenticate...` and then carry on.

### Build

`b6p component build` builds the component's source at a ref (default: the `draft` branch) and
waits for the result. A simple build took about 5 seconds from queued to finished.

- **A good build** prints two lines and exits 0. Its sha must be the pushed one.

  ```text
  Build <build id> (draft@<first 12 of the sha>): SUCCEEDED
  Artifact: /component/<name>/<full sha>/remoteEntry.js
  ```

- **A failed build** prints `Build <id> (draft@<sha12>): FAILED`, then the builder's lines (each
  problem as `[ERROR] <file>:<line>:<col> …`), then
  `ERROR: The build failed. The lines above are the builder's own.`, and exits 1.
- **`--ref <ref>`** builds another branch (the platform defaults it to `draft`).
- **`--no-wait`** returns right after the build is queued. It prints
  `Build <id> (draft@<sha12>): QUEUED` and
  `To read its state: b6p component status --sha <full sha>`, and exits 0.
- **The platform build does not type check.** A commit that used an undeclared name built
  `SUCCEEDED`; a commit with an import that does not resolve failed. So the local type check
  (`typecheck.md`) is the only type check.

### Status

`b6p component status` reports the component's newest build; with `--sha <sha>`, its newest build
of that exact commit. It says what was built, not what is published.

- It prints the same `Build …` line, with the `Artifact:` line for a good build or the builder's
  lines for a failed one.
- **It exits 0 even when that build `FAILED`**, and for a commit with no build it prints
  `No build of <sha>.` and exits 0 too. So read the state word, not the exit code.
- `b6p --json component status` gives an object with `buildId`, `ref`, `sha`, `state`,
  `diagnostics`, `log`, `entryUrl`, `queuedAt`, `finishedAt` and `componentRowVersion`.

### Publish

`b6p component publish` publishes the component's current draft. It needs a `SUCCEEDED` build of
exactly that commit, and it never builds one.

- **A good publish** prints the `Build … SUCCEEDED` line, the `Artifact:` line and `Published.`,
  and exits 0.
- **With no `SUCCEEDED` build of the draft's current commit** it publishes nothing and exits 1.
  The first line ends with ` (the last build of this commit FAILED)` before the final period when
  that is the case. To build, run what its second line says, `b6p component build`, then publish
  again.

  ```text
  ERROR: No successful build of the draft branch's current commit — run buildCustomComponent for this component and re-run publish once it reports SUCCEEDED.
  Nothing was published. If the refusal is about the build: a publish needs a finished (SUCCEEDED) build of the draft's current commit and never builds one. To build it: b6p component build
  ```

- **It publishes again without complaint.** Run on a commit that is already published, it prints
  the same three lines and exits 0, and b6p has no command that reads the published sha. So
  whether a commit is already published is read another way (see *When*). Publishing it again
  changes nothing people see, but it still raises the component's version, so a *Build* editor left
  open refuses its next save with a version conflict (G-105).

## When

- Tasks that change only rules or data stop at the type check and tests.
- **A screen gets one publish** when its tasks are all in, one live check of every artboard it
  draws, then one fix-up publish. A fix a reviewer is waiting on is published alone, at once.
- Every publish request names the commit (`draft@<sha>`).
- **Publish only a sha that built green**, and only when it differs from the served one. The
  served sha is in the network line `/component/<name>/<sha>` of a freshly reloaded screen
  (`served-check.md`).

  Probe, run by the agent from a tab (never component code): `remoteObjects(ids: ["<id>"]) { ... on CustomComponent { publishedSha draftSha } }` over `/gql` reads the published sha and the commit `draft` points at now. When the two are equal there is nothing to publish.
- Publishing stays the user's choice for each push, unless the project's `AGENTS.md` says
  otherwise. A publish reaches every user of the tenant, and every publish breaks tabs left open.

## The row's catalog fields

This part is the agent's own tooling, run from a tab signed in to `one.host`; it is never a
pattern for component code, which reaches data only through its host.

The catalog and the Build assistant read `summary`, `description` and `useCases` from the
component's row, not from `component.json`. A publish copies `component.json`'s `slots` to the row
and sets `publishedSha`. It does not copy the summary, and it leaves `summary`, `description` and
`useCases` as they were.

To change them, read the row's version first
(`remoteObjects(ids: ["<id>"]) { ... on CustomComponent { rowVersion summary description useCases } }`),
then send one
`updateCustomComponent(inputs: [{ topId: "<id>", expectedVersion: <rowVersion>, summary, description, useCases }])`
with its own `X-Request-Id`. How to make the call, and the check of who is signed in before it,
are in the bluestep-tools reference (`/bluestep-tools:bluestep-reference` ›
`reference/gql-in-a-tab.md` › *The call from a tab*). It is a write, so it needs the user's yes in
chat first, and the tab guard asks again (same file › *Writes*). The answer carries the new values
and the next `rowVersion`; `publishedSha` and `slots` stay as they were.

## Known failures

- **`QUEUED` for over a minute, then `FAILED` with "source fetch answered 404"** (G-229). Nothing
  is wrong with the commit: run `b6p component build` on it again. A later try builds, sometimes
  only after several. The second line can also be "not found" at `postResult`; it is the same
  failure. After four failed tries, stop: as a last resort ask the user to press *Build* and
  *Publish* in the component's *Build* tab of the app, and report it by the gap path in `reference/SKILL.md` › *Host recipes*.
- **Three builds at once per org.** A fourth is refused, so build a batch two or three at a time.
- **A push the Build tab does not show.** The tab cannot tell whether a push is waiting; run
  `b6p component status --sha <sha>` for the pushed sha instead.
- **A publish refused for want of a build.** Publish never builds: run `b6p component build`,
  then publish again.
