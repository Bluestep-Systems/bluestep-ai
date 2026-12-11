---
name: quick-task
description: Short workflow for small tasks and bug fixes that don't warrant a full 3-phase spec. Keeps one living markdown doc for review during implementation. Use for clearly-scoped changes and bugs in a BlueStep component.
---

# /quick-task — Short workflow for small changes and bug fixes

The lightweight counterpart to `/spec-create`. Instead of three files (requirements / design / tasks), a quick task keeps **one** living markdown document you can review while it's being implemented. Use it for a clearly-scoped change or bug that doesn't need real design. If the work turns out to be larger than expected (touches many components, needs design decisions), **STOP and suggest `/spec-create` instead.**

**Setup preflight.** Look at the working directory's rules file. Any of these means the folder is not ready: no `AGENTS.md` at all; an `AGENTS.md` with **no** `<!-- bluestep-tools rules-template N -->` marker (a file from before the marker — version 1); a marker **below** the one in `${CLAUDE_PLUGIN_ROOT}/skills/b6p-setup/templates/AGENTS.md.template`; or a `CLAUDE.md` holding real rules with no `AGENTS.md` beside it. In that case **invoke the `/b6p-setup` skill** (through the Skill tool, so its own tool allowances apply — never re-implement it from memory; its file is `${CLAUDE_PLUGIN_ROOT}/skills/b6p-setup/SKILL.md`) for its step 2, then continue with this request. It performs what has one correct answer and asks only what a file with the user's own lines raises — an old rules file with project rules, a populated `CLAUDE.md`, a folder with no BlueStep signal — and those questions are asked before this request goes on. If `b6p` is missing or signed out, or the gateway MCP is not connected when a `[PLATFORM]` op needs it, run its step 1 first and hand over the commands only a person can run. Never drop the request: if the user would rather go on without setup, continue and say in the report that `/b6p-setup` is there when they want it. The one exception is the user answering "Not a BlueStep repo" or opting the plugin out — then this request ends with that answer, and say so.

## Steps

1. **Gather context.** Ask for (or extract from `$ARGUMENTS`):
   - What needs to change, or the bug description.
   - Affected component.
   - For a bug: expected vs actual behavior, and steps to reproduce if known.

2. **Read context — scoped, not whole-file:**
   - First `grep` the component's `draft/scripts/` for the symbols, error strings, or behavior named in the request. Use the hits to find the function(s) involved.
   - Read **only** the relevant functions, using `offset`/`limit` to target the lines around each hit. Do **not** load entire files in full — component source can run to thousands of lines, and a small change rarely needs more than a few functions. As a rule of thumb, never read more than ~400 lines of a file at once; if you think you need more, narrow the grep instead.
   - For broad "where does X happen across this component" questions, delegate to the Explore agent so the file bulk never enters this conversation's context.
   - Read the component's `draft/README.md` if it isn't already in context.
   - Read the platform docs the change depends on: the `bluestep-reference` skill's `SKILL.md` (pick the topic files whose "Load when" matches) and `bsjs-development.md` (`${CLAUDE_PLUGIN_ROOT}/skills/bluestep-reference/bsjs-development.md`). For each platform method the change relies on, read its doc comment in the component's `declarations/B.d.ts` — a method's limits are often only there. When a reference file records a live test of the method that disagrees with its doc, the test wins. A pattern file alone is not enough when the change uses a platform method in a new way.

3. **Draft the quick-task doc.** Copy `${CLAUDE_PLUGIN_ROOT}/skills/quick-task/quick-task.template.md` to `.claude/quick-tasks/<slug>.md` (create the folder if it doesn't exist; `<slug>` is a short kebab-case name for the task). Fill in:
   - **Summary** — one line.
   - **Tracking** — the task link if the user gave one or the conversation names it, else `none`.
   - **Root cause** (bugs only) — one or two sentences; delete the section for a non-bug change.
   - **Approach** — a short checklist of the changes to make, each tagged `[PLATFORM]` (a platform authoring/wiring op — agent-executable via the shared procedure when the gateway MCP is live, else handled on the platform) or `[CODE]` (local source edit). For a `[PLATFORM]` **import** item (query/form/field), **state its scope** — "current record" (valid **only** if the component has a primary form / record type attached) or the exact named query/queries it is imported on — never a bare "add the X import," and have the paired `[CODE]` item **name which query/record it reads the field through** so the scope is verifiable against `declarations/`. See the `bluestep-reference` skill's `import-scope.md` (`${CLAUDE_PLUGIN_ROOT}/skills/bluestep-reference/reference/import-scope.md`) for current-record-vs-named-query scoping and the every-reachable-query rule. This is the whole plan — keep it minimal.
   - **Sources** — the reference files and `B.d.ts` docs read in step 2, so the reviewer sees what was checked before approving.
   - **Verification** — how the change will be checked on the platform. If it gates by user, group or permission, fill the template's second paragraph: at least one non-super user who should pass and one who shouldn't (a super skips most user gates, so a super test proves nothing there), and, if you can't sign in as them, who runs that check — the developer or the client — named before the publish. Otherwise delete that paragraph.

4. **STOP. Tell the user the doc path and ask them to approve the approach before you edit any code.**

5. **Implement the `[CODE]` items.** Touch only the files in the approved approach. **Keep the doc current as you go** — tick each checklist item (`[x]`) when it's done so the doc stays an accurate record during implementation, and if reality diverges from the plan, update the doc rather than silently drifting. For each **`[PLATFORM]`** item (a platform authoring/wiring op), follow the shared procedure at `${CLAUDE_PLUGIN_ROOT}/skills/bluestep-reference/conventions/mcp-platform-authoring.md`: when the gateway MCP tools are live it's agent-executable (connection-check → approval echo → execute → declaration read-back), so tick it `[x]` when done; when the tools are not live, the fix is to enable the `bluestep-tools` plugin and sign `b6p` in (`b6p auth login`, or `b6p auth set` with a pasted token; b6p 1.8.1 or newer), then reconnect the gateway from `/mcp` or start a new session — `b6p auth status --check` says which is missing (the gateway is bundled with the plugin and gets its token from `b6p` — there is no `/bluestep-mcp-connect`); otherwise hand back to the user on the BlueStep platform. Do **not** restate its steps here; its approval echo and detect-and-skip preserve the never-fabricate-imports rule.

6. **Wrap up / remind the user:**
   - Push via `/b6p-push <component>` — it asks how the change goes out, with **Publish (make it live) recommended by default** (still your explicit choice, never automatic). Both are built by the platform; only publishing updates the live version.
   - Verify behavior on the platform (no local compile to fall back on), as the doc's **Verification** section says. A non-super check someone else runs is not done until they report back: until then, set the doc's **Status** to `published, not verified` and report it that way; set `done` once every check in Verification has passed.
   - If the change alters documented behavior, update the component's `draft/README.md` in the same change so the platform doc stays in sync.
   - In a workspace with `.bluestep/project.json` (in this folder or a parent), run the close-out in `${CLAUDE_PLUGIN_ROOT}/skills/bluestep-reference/conventions/close-out.md` — it asks at most once whether the change goes to other orgs, and does nothing when there is nothing to move.
   - The `.claude/quick-tasks/<slug>.md` doc stays in the repo as the record of the change. Propose a commit message (title + body) based on the diff — do not run `git commit` unless the user says so.
