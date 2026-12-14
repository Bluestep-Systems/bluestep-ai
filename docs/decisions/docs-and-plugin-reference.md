# ADR: The BlueStep Docs are the one source of platform knowledge; the plugin reference moves into them

**Status:** Accepted (2026-12-07). The first release adds a section to the `bluestep-reference`
skill, the `docs-refresh` hook (Claude Code only) and one read rule in the project settings; it
removes nothing from the reference. The reference pages then move in batches (see **The move**);
the measured result is written here when the last batch is done.

**Date:** 2026-12-07

**Relates to:** [`plugin-context-delivery-model.md`](plugin-context-delivery-model.md) (the
on-demand reference this moves),
[`instruction-tree-and-claude-only.md`](instruction-tree-and-claude-only.md) (skills point at a
source, they do not restate it), [`change-propagation.md`](change-propagation.md) (the fail-open
hook contract reused here), [`cross-tool-plugin-output.md`](cross-tool-plugin-output.md) (a hook
event Cursor and Codex do not get), [`per-project-migrations.md`](per-project-migrations.md) (how
a project already set up gets the new read rule),
[`content-sanitization-for-public-tooling.md`](content-sanitization-for-public-tooling.md)
(nothing project-specific is added, here or in the Docs).

## Context

BlueStep now has public Docs with a track for developers and their AI tools. They are a
knowledge base served by the gateway, and every page has a raw Markdown form at its address plus
`.md`, readable signed out. Two public routes need no token: one gives the knowledge base's id
and its latest commit, the other gives every text file of a commit as JSON. The Docs are small
(93 text files, 397 KB) and are indexed by READMEs: one at the top, one per section, then the
page.

The plugin has its own reference, the `bluestep-reference` skill: a manifest with one "load
when" line per file, plus reference, convention and gotcha pages. Each page was checked live
before it went in, and each change passes a pull request and CI. Other skills, the three
subagents and the rules file of projects already set up name it.

The reference lived in the plugin because there was nowhere else to put it. Today the Docs
cover the platform's REST endpoints, endpoint scripts, GraphQL, tokens, BlueStep Git and
knowledge bases. The two overlap on a few subjects (endpoint scripts, platform tools over MCP,
GitSites), where the Docs hold the guide and the reference holds gotchas. Most of the reference
is component work the Docs do not cover: a few Docs pages mention BsJs, and a search of the
Docs for `mergeTag`, `formRecord`, `[PLATFORM]` and `b6p push` found none of them.

Two options were weighed. One: each source keeps its own subjects for good, because a rule in
the reference passes a pull request, CI and a live check, while a push to the Docs is live at
once. Two: everything moves to the Docs. The second was chosen, with the Docs' owner.

## Decisions

1. **The Docs are the one source of truth for platform knowledge, component work included.**
   The plugin's reference pages move into the Docs. The plugin ends up with a skill that sends
   the agent to the Docs, hooks, and the workflow skills.
2. **Why one source.**
   - Two copies drift, and the Docs win when they disagree, so a plugin copy is a note waiting
     to go stale.
   - The Docs reach everyone who builds on BlueStep, not only people who installed the plugin.
   - The knowledge base is plain Markdown, built to be read by agents as well as people.
   - At this team's size there is no dedicated docs owner. One copy that everyone fixes when
     they hit a problem beats two copies with different owners.
   - Where a fact depends on a version, the Docs page says so.
3. **Move, then delete.** A plugin page is deleted only once the Docs hold what it says. Until
   then it stays, with its manifest line. Where a plugin page and a Docs page disagree, the
   Docs win and the difference is fixed in the Docs.
4. **What is given up, stated plainly.** A push to the Docs is live at once, with no review
   step. Once a rule has moved, a change to it no longer passes this repo's pull request and CI.
   The practice of checking a platform claim live before writing it down is a habit of the
   people who write, not a gate; it has to carry over to the Docs.
5. **One skill, not two.** `bluestep-reference` keeps its name and its trigger. It gains a short
   section that sends the agent to the Docs: start at the top README and follow its links. The
   section names subjects, not pages, so a page renamed in the Docs does not break the skill. It
   holds no platform fact. During the move the skill has both the section and a manifest that
   gets shorter as pages go. For a subject both still hold, the agent reads the Docs first and
   then every manifest entry whose trigger matches; the Docs win where they disagree.
6. **A local copy of the Docs at `~/.bluestep/docs-copy/`.** The path is the same on every tool.
   It holds `files/` (the pages, at the same paths as in the Docs) and `state.json` (the commit,
   the time of the last refresh, the time of the last check and the last error). It is the
   plugin's own folder. `b6p` has its own fallback at `~/.bluestep/docs`, which it uses only
   when that folder is a git clone of the knowledge base; an unpacked snapshot is not one, so
   the two are kept apart.
7. **The copy comes from the two public routes, with no token and nothing about the project.**
   No token, no cookie, no project data. The gateway sees what any web request shows: the
   address it came from, the time, and `user-agent: node`. `BLUESTEP_DOCS_REFRESH=off` in the
   environment turns the hook off. The host is fixed
   (`https://gateway.bluestep.net`) and a redirect to another host is not followed. A path from
   the server is written only when it is relative, has no `..` segment, no hidden name, no
   backslash, no drive letter and no leading `/`, and ends in `.md`, `.yaml`, `.csv`, `.tsv` or
   `.json`. Images are not downloaded. A download over 20 MB is dropped. The new copy is written
   to a temp folder and swapped in, so a refresh that fails leaves the old copy whole.
   - A file that cannot be written is skipped; a snapshot with no top `README.md` is refused
     whole, so a changed path format cannot replace a good copy with an empty one.
   - A file named `CLAUDE.md`, `AGENTS.md` or `GEMINI.md` is never written: a tool could
     load it as standing instructions.
   - `state.json` holds only this script's own words and error codes, never text from the
     server or a file-system message (which carries the path, and the path is the server's).
8. **Agents read the copy with their file tools, not with a web fetch.** Claude Code's web fetch
   returns a small model's summary of a page, not the page. A file read gives the exact text and
   can be searched. With no local copy, the agent fetches the page's `.md` address with `curl`,
   which also returns the exact text. A fetch tool that summarizes is the last resort.
9. **A `SessionStart` hook keeps the copy fresh, and the session never waits for it.** The hook
   reads `state.json`, prints at most one line, starts the refresh detached and exits 0. The
   refresh asks for the live commit and downloads the snapshot only when the commit changed. It
   skips the check when the last one is under 10 minutes old, so several sessions do not each
   ask; that also holds after a failed check.
   - **Silent unless there is something to say**, as `canary.sh` is: no copy yet (being
     fetched, or the last fetch failed), the last check failed and the copy is older than 7 days
     or has no refresh date, or node is missing.
   - **Fails open.** The same contract as `change-log.sh`: it never blocks and never fails the
     session, and an error is written to `state.json`. It needs node 18 or newer; without it the
     copy is not refreshed and the `curl` fallback still works.
   - **The stale notice describes the previous refresh**, one session late. That is the price
     of not waiting. A copy read mid-session is still the newest one on disk.
   - **The detached start was measured on Windows** (Git Bash, Claude Code 2.1.322) with a
     throwaway hook of the same shape: it took 0.08 s inside Claude Code, the session did not
     wait for the child, and the child outlived both the hook and the `claude` process. **Not
     run on macOS or Linux.**
10. **`/b6p-setup` allows the read.** In Claude Code a read outside the project asks the user,
    and a shell `cat` asks too. `/b6p-setup` writes `Read(~/.bluestep/docs-copy/**)` into the
    project's allow list, and the existing `project-settings` migration adds it to projects set
    up earlier. Without the rule the feature still works; the user answers one question the
    first time a session reads the copy. The rule was checked passed on the command line, not
    from a project settings file. Reading a file of the plugin's own reference asked too, for a
    plugin loaded from a folder; a plugin installed from the marketplace was not checked. The
    `curl` fallback has no such rule: where a shell command asks, it still asks.

## The move

How the reference pages get into the Docs. Decisions 1 to 10 stand; these carry out decision 3.

11. **What stays in the plugin.** Three files are steps of the plugin's own skills and hooks, not
    platform knowledge, and keep their paths: `conventions/close-out.md`,
    `conventions/client-data.md`, and the procedure part of
    `conventions/mcp-platform-authoring.md` (its platform facts move). Text for the older `b6p`
    (0.8.x, WebDAV, deploy-lib) stays too, beside `skills/b6p-push/references/legacy-082.md`,
    until no org needs it; it does not go to the Docs. Notes about the older gateway tool set are
    dropped. The rules text `/b6p-setup` writes stays; only its pointers change.
12. **Batches, each behind a measured gate.** A batch is: write the Docs pages, check them, push,
    measure, delete from the plugin, release. A few typical tasks run three times each on Claude
    Code, before and after. Each run records whether the right page was opened, the reads until
    it was open, and the tokens loaded for reference (estimated as characters ÷ 4, the same on
    both sides). A batch's pages are deleted from the plugin only when all three hold:
    - **Found.** Every task that found its page before finds it in all three runs.
    - **Reads.** The middle value is at most two more than before.
    - **Tokens.** The middle value is at most 3,000 more than before. The margin is there
      because, during the move, the agent loads both the manifest and the Docs READMEs; going to
      the Docs costs about 2,000 by itself.

    The fourth rule is for the end: with the manifest gone, tokens are lower than before the move
    on every task. If they are not, this record says so. A batch that fails stays in both places,
    and the Docs page is the one that gets edited.
13. **A stub at four old paths.** The rules file of a project already set up names four reference
    files that move: `reference/import-scope.md`, `conventions/separate-files.md`,
    `bsjs-development.md` and `b6p-platform.md`. Each leaves a stub: a few lines that say the
    page moved to the Docs and that the skill says where to read. A stub holds no platform fact.
    The four go last, in the same release as a new rules template whose pointers name the Docs,
    so `/b6p-setup` updates a project already set up
    ([`per-project-migrations.md`](per-project-migrations.md)). A project that never runs it
    again lands on a stub. The stubs come out in a later release.
14. **Who pushes.** Only BlueStep staff can push to the Docs, and there is still no review step
    there (decision 4). So one maintainer of this plugin reads each batch's diff and the results
    of its checks (links, page metadata, a scan for content that is not category-level, and a
    list of each page's facts ticked against the new text), then pushes. An agent writes the
    pages in a local clone; it never pushes and never runs a command that prints a token. After a
    push the live pages are read back, and a short update lists the pages added and the existing
    pages changed. A mistake that is already live is fixed with a new commit. The plugin half of
    a batch (deletions and pointers) goes through a pull request and CI here, as always.
15. **One page is named.** Decision 5 says the skill section names subjects, not pages. There is
    one exception: it names `Building/BSJS/README.md`, the start page of the section the moved
    script pages go to. From there any page is three reads away: that README, a sub-folder's
    README, the page. Without it the agent would look for the section again on every script
    task. A check before each push confirms the path still exists, so a rename is caught there.
16. **The refresh script lives in the skill folder**, at
    `skills/bluestep-reference/scripts/docs-refresh.mjs`, in one copy. A skill's files are
    emitted to Cursor and Codex as they are; the script was not when it sat beside the hook, so
    those tools had nothing to run. The `SessionStart` hook (still Claude Code only) finds the
    script from its own folder and stays silent when it is not there. Cursor and Codex have no
    such hook, so for them: `/b6p-setup` runs the script once, on every tool, and the skill tells
    the agent to run it before reading when `state.json` shows no copy or one older than 7 days.
    On Windows a Cursor agent ran the script and got the copy. A Codex agent in its default
    sandbox (no network, writing only in the project) ran it too, got exit 0 and no copy: the
    script is silent by design, and `curl` is blocked the same way. So neither text trusts the
    exit code: the agent reads `state.json` again, and with still no fresh copy it gives the user
    the command to run in their own terminal. Reading a copy that is already there works on
    both.
17. **No copy of the Docs is packaged in the plugin.** A packaged copy would be a second source
    that goes stale between releases, which is what decision 2 removes. What that costs is in the
    consequences.

## The result

Nine batches, 0 to 8, from 2026-12-07 to 2026-12-14, each behind the gate of decision 12. Every
batch passed in the end. Five did not pass the first time: three passed after a fix to the pages
(2, 3 and 8), and two after a change to the gate itself (0, the token margin; 1, what counts as
found). Three fixed tasks (F1 an endpoint script,
F2 reading fields, F3 a gateway-tool change) ran in every batch, three runs each on Claude Code
with `claude-opus-5-5`; each batch added two tasks of its own.

| Batch | Subject | Gate | F1 / F2 / F3, middle tokens |
|---|---|---|---|
| Before | the plugin as on 0.52.0 | | 13,291 / 18,610 / 28,898 |
| 0 | dates, times, ids | pass, after the margin went from 2,000 to 3,000 | 14,402 / 19,142 / 29,178 |
| 1 | endpoints | pass, after a content `Grep` that shows the right page counted as found | 14,074 / 18,168 / 29,079 |
| 2 | the B API, forms, queries | pass, after two index lines gained search words (F2 had found 2 of 3) | 13,842 / 13,892 / 28,827 |
| 3 | the gateway tools | pass, after a cut-down page that still held a Docs recipe pointed to it | 14,642 / 16,126 / 26,033 |
| 4 to 7 | formulas, merge reports, Vite apps and GitSites | pass | 13,985 / 15,095 / 25,350 (batch 7) |
| 8 | the overviews; the manifest goes | pass, after *Push messages* gained "real-time" (B8-2 took 7 reads) | **6,159 / 8,492 / 15,116** |

- **Tokens ended lower on every fixed task**, by 54% (F1), 54% (F2) and 48% (F3). While the
  manifest was there, going to the Docs cost about as much as the pages it replaced; the saving
  came when the manifest left in batch 8.
- **Reads went up by about one.** A Docs page is two or three reads away (the skill, a README,
  the page); a plugin page was one, through the manifest.
- **Found stayed 3 of 3** on every fixed task in every final set.
- **What stayed:** the three files of decision 11, the four stubs of decision 13, the older
  `b6p` text beside `legacy-082.md`, and 43 more files that were held (a claim not run yet),
  cut down to what the Docs lack, or in no batch. `SKILL.md` names each in one short line, so it
  is about 6.5 KB, not the 4 KB the design aimed at. Each goes to the Docs once its claim is run,
  or stays and says why.
- Not measured: Cursor and Codex in every batch, a second model, a second set on another day.

## Consequences

- A fix in the Docs reaches every agent without a plugin release.
- **A Docs push changes agent behavior with no review in this repo** (decision 4). The commit an
  agent read from is in `state.json`.
- **The hook runs in every session, also in projects with no BlueStep work**, because the
  plugin is installed per user. The cost is at most one small request per 10 minutes, plus the
  download of the Docs (about 400 KB) when they changed.
- Two new patterns ship: a hook that makes a network request and writes outside the project,
  and platform knowledge that is read from outside the plugin.
- **With no local copy and no network, an agent has no platform reference** (decision 17). It
  says so in one line and states no platform fact from memory. Before the move the plugin's pages
  could be read offline; after it, only what decision 11 keeps is on disk. This is accepted.
- **Cursor and Codex get the skill section but no hook.** They have the copy when a Claude Code
  session on the same machine made one, or through decision 16; otherwise they fetch the `.md`
  address, which needs the network their sandbox may block. On Windows both read the copy under
  the home folder in the first batch's runs.
- **Reaching a Docs page takes two or three reads; a reference page took one through the
  manifest.** The manifest was about 46 KB every time the skill fired; with it gone, the fixed
  tasks cost about half (the result, above).

## Still open

- **The 46 files still in the skill** (the result, above), and removing the four stubs in a later
  release.
- **The new skill and setup text on Cursor and Codex** (decision 16) has not been run by an agent
  yet; only the script was. A Codex session with a wider sandbox was not run either.
- **The rules text `/b6p-setup` writes.** It stays in the plugin for now, as a separate task:
  the per-project migrations key on its marker and setup works offline today.
- **macOS, Linux, Cursor and Codex** are not run yet (decisions 9 and 10, and the consequences
  above).
