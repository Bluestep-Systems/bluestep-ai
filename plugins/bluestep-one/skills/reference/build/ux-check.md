# The UX check: the served screen, measured

Load after the served check (`served-check.md`), before the live check, and when the UX check
stops.

The gates before it check the code. The live check is a person looking at a loaded screen, and a
loaded screen hides how it got there: a screen that reads the server once per row, waits seconds
behind skeletons, moves its content when they turn into controls, logs errors, or draws two
buttons with the same words in one card. All of those passed every gate once and were found by
eye. This check measures them on the served build and stops on a number over its threshold.

## What it measures

Per step (a page opened, or the first click a user makes on it):

| key in `uxCheck` | default | what |
| --- | --- | --- |
| `firstContentMs` | 1000 | ms to the first text drawn inside `main` that is not a skeleton |
| `lastSkeletonMs` | 3000 | ms to the last skeleton gone; one still showing at idle stops |
| `gqlPosts` | 10 | `/gql` POSTs from the step's start until idle, with each operation's count: the host's requests for the screen, plus any the component sends itself. The host may batch several calls into one POST (an operation named `Batch_…`), so this counts requests, not host calls |
| `layoutShift` | 0.1 | cumulative layout shift, the browser's metric (0.1 is its "good" bound) |
| `consoleErrors` | 0 | `console.error` calls, uncaught errors and rejections |
| `failedRequests` | 0 | requests answered 400 or over, or not answered |

For the finished screen:

| key | default | what |
| --- | --- | --- |
| `duplicateNames` | 0 | two focusable controls with one accessible name inside one card, else one form section (`fieldset`, `section`, a group) |

And the waits: `idleMs` (1500, the quiet with no DOM change in `main` and no `/gql` call that ends a
step), `maxMs` (30000, a step not idle by then stops) and `skeleton` (the kit's
`.animate-pulse` and `[aria-busy="true"]`). Each key left out of the project's `uxCheck` takes the
default; `node "${CLAUDE_PLUGIN_ROOT}/tools/ux-check.mjs" --help` prints them.

## The run

In the desktop app's built-in browser pane, on a tab signed in to `one.host` (the build's
tab), with the pane showing:

1. **Full reload** of the app shell (`/`). That empties the app's query results and loaded
   components. A page cannot empty the browser's HTTP cache; the report says how many of the
   component's files came from it and which sha served them (`served`), so the served check's sha
   is confirmed here too.
2. **Paste the probe** (the agent's own tooling, never a pattern for component code): the text of
   `${CLAUDE_PLUGIN_ROOT}/tools/ux-probe.js` (or `ux-check.mjs --probe`) as one `javascript_tool` call. It holds no mutation, so the tab guard
   lets it run. It wraps `fetch` and `XMLHttpRequest`, watches the DOM, and observes
   `layout-shift` before the page under check is opened.
3. **Each page**: `uxc.open("#/page/<id>")`, then `await uxc.stop()`. The route is a hash, so the
   document and the probe stay. Open the page from another one; a hash the tab already shows
   opens nothing.
4. **The first click**: `uxc.start("<label>")`, then the click (`computer` on a `find` ref), then
   `await uxc.stop()`. The step starts at the click. Only opens and selections: never a save, a
   sign or a confirm, and only on the user's own test record. In a check that does save (the live
   check), read the boxes back before *Save* (G-225): in Claude in Chrome, a click made by script right
   after a select closes has been lost. It has not been seen in the app's pane.
5. `uxc.names()` on the finished screen, then `uxc.report()`: write its answer to
   `.scratch/ux-check.json` in the component repo. The report is compact (lists cut at five);
   `uxc.full()` has them whole. When that is longer than the browser tool returns, save it to disk
   through the probe server (below).
6. `node "${CLAUDE_PLUGIN_ROOT}/tools/ux-check.mjs" .scratch/ux-check.json` from the project
   folder (it reads `.claude/bluestep-one.json`; `--config` for another). Exit 0 passes the gate.

## The probe server

`node "${CLAUDE_PLUGIN_ROOT}/tools/probe-server.mjs" <script.js> <out-dir>` serves a probe script on
`127.0.0.1` (port 4199 unless `--port` says otherwise) and saves what the tab sends back, for a long
script or a long answer. Start it in the background from the project folder (it reads `one.host` from
`.claude/bluestep-one.json`; elsewhere pass `--origin https://<one.host>`); it stops by itself after
30 minutes, or `--minutes`. `<script.js>` is always required: to only save a report, pass
`${CLAUDE_PLUGIN_ROOT}/tools/ux-probe.js`. Run the probe from the open BlueStep One page (P-45); it works in a
Temporary Login too:

- `fetch("http://127.0.0.1:<port>/script.js")` reads the script; run its text in the page.
- `fetch("http://127.0.0.1:<port>/save?name=<n>", { method: "POST", body: <text> })` keeps the answer
  as `<out-dir>/<n>.json`.

Reads only, never a write: the tab guard reads the text of the browser call, so it does not see a
mutation inside a fetched script.

## What stops, and what then

Exit 1 prints one line per number with its threshold, `OVER` on each one over, and what the probe
saw beside it: the operations behind a `/gql` count, the elements of the largest shifts, the
duplicate names and their card. A step with no content, a skeleton still showing at idle, a step
never idle, or a screen not scanned for names stops too.

- **Fix it and publish again** (gates 2 to 7, then this one). Many reads of one operation
  (the same operation counted once per row, `<operation> ×20`) is one read per row: batch it, or read it when the row opens. A shift
  when skeletons resolve: give the skeleton the size of what replaces it. Two controls with one
  name: name each by what it does.
- **A number the screen cannot meet yet**, for a cause outside the component (a server read with
  no batch form): raise that one key in the project's `uxCheck`, write the reason where the
  project keeps its design decisions, and report the missing server read by the gap path in `reference/SKILL.md` › *Host recipes*.
  Lower it again once the server serves it. Never raise a
  key to pass a run without that reason.
- **Only a "[Federation Runtime] … shared singleton … does not satisfy" console error** on the
  first load after a publish, with the screen complete: reload once and run the check again; do
  not publish again for it (`gotchas/manage-walks-and-method.md`, the entry beside G-231).

## Known limits

- **A hidden pane can paint no frame**, and the browser then sends no `layout-shift` entries
  (`frames: false` in the report). The probe samples the position of every leaf box after each DOM
  change instead and computes the shift the same way, marked `sampled`. It misses a shift that
  comes and goes between two samples. A sampled number near the threshold is no pass: show the
  pane (Ctrl+Shift+B in the app) and run again. Times from a hidden pane can be slower than a
  user's, never faster.
- **With the pane hidden, a smooth scroll does not move** (G-202): `scrollIntoView({ behavior: "smooth" })`
  leaves the page where it was. Use `"auto"`. `document.hidden` can read `false` there, so do not
  test for it.
- **In a tab that is not in front, transitions do not advance** (G-227), and computed styles read the
  old values. The sign: `document.timeline.currentTime` does not move (`visibilityState` can still say
  `"visible"`). Turn transitions off with a style tag before you measure
  (`* { transition: none !important }`).
- **In the pane, `type` does not fill an `<input type="datetime-local">`** (G-297). Use `form_input`
  with `2026-11-24T09:15`, or `key` with one key per character, in the order the box shows its parts and with `Tab` between the
  year and the time (`1 1 2 4 2 0 2 6 Tab 0 9 1 5 A` where it shows month, day, year and AM/PM).
- **Accessible names are computed by the probe**, from `aria-labelledby`, `aria-label`, labels,
  text and `title`, which covers the kit's controls. A control with no name at all is counted in
  `unnamed` as a note, not a stop.
- **One run, one network.** Timings vary between runs; the gate takes one run. A time a few
  percent over its threshold is run once more before it is fixed.
