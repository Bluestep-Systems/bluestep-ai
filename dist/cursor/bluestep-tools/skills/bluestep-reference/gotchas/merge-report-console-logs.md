---
description: "What the BlueStep Docs do not have yet about a merge report's logs: a report embedded as a pagelet has been reported to write no Out or Error lines, the Out Log and Error Log links carry an id that is not the plain script id, and whether read_log needs ORG_LOGS for one script's log is not settled; not run"
---

# A merge report's logs — what the Docs do not have yet

> This page holds only what the BlueStep Docs do not have yet about a merge report's logs. The rest is in the BlueStep Docs, Agent user manual, "Platform tools over MCP", section "Read logs": `read_log` with `scope: SCRIPT` and `ext` (`OUT` or `ERR`), a script's log is kept on the server that ran it and `read_log` looks on each server and names the one that had it, an empty answer does not prove the script did not run (confirm by its effect too), and for a merge report each draw writes its lines again (`console.log` to the Out log, `console.error` and `B.io.printStackTrace(e)` to the Error log). Where this page and the Docs disagree, the Docs win.

Everything below is as reported, not re-run here.

- **A pagelet.** A merge report embedded as a pagelet wrote no Out log and no new Error lines
  after a draw that ran `console.log` and `console.error` (as reported 2026-10). A report drawn
  through a pagelet was not run; `read_log` looks on each server, so one call would tell a
  per-server split from nothing written.
- **The log viewer's links.** The **Out Log** and **Error Log** links on the script's editor or
  setup page open a viewer that names the server it reads and lists the servers to switch between.
  The links' `id` is reported not to be the plain script id, so use the links rather than building
  the address.
- **`ORG_LOGS` for one script's log is not settled.** The Docs say two things: "Fix a script with
  your agent" (How-to guides) says every log read is refused without the `ORG_LOGS` endorsement;
  "Platform tools over MCP" names it for `scope: ORGANIZATION` only. Nobody has called `read_log`
  with `scope: SCRIPT` from an account without it.
