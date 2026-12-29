# The project config file (read by `/b6p-propagate enable`, and by every step that needs the orgs or where the project tracks its work)

`.bluestep/project.json` turns the propagation flow on for one workspace. It names the source org,
the target orgs in rollout order, how the project tracks its work, and what never moves. It holds
project values only; nothing in it is personal, so anyone who opens the workspace uses the same file.

## Where it lives

At the workspace root, next to the `U######/` component folders. The change-log hook and the skill
find it from any subfolder: they start at the session's folder and walk up the parents to the first
`.bluestep/project.json`. The log (`changes.jsonl`, see `references/change-log.md`) sits next to it.

## Shape (v1)

```json
{
  "v": 1,
  "source": { "org": "U######", "name": "<source org name>" },
  "targets": [
    { "org": "U######", "name": "<first target name>", "doNotMove": [] },
    { "org": "U######", "name": "<second target name>", "doNotMove": ["<component>"] }
  ],
  "tracker": { "kind": "none" },
  "doNotMove": ["<component>"]
}
```

`tracker` says how the project tracks its work, and so where a change's record is kept
(`references/record.md`). It has one of three shapes:

```json
"tracker": { "kind": "none" }
"tracker": { "kind": "clickup", "listId": "<list id>", "listField": "Propagation list", "statusField": "Propagation" }
"tracker": { "kind": "other", "name": "<tracker name>", "where": "<where the tasks live>", "spot": "description" }
```

| Key | Required | What it holds |
|---|---|---|
| `v` | yes | Format version. `1` today. |
| `source.org` | yes | The org changes start in, as `U` plus digits. |
| `source.name` | yes | Its name as the user confirmed it at `enable`. |
| `targets` | yes | One entry per target org, **in rollout order**. A move goes to the first, then the next. One entry is the usual sandbox-to-production case. |
| `targets[].org`, `targets[].name` | yes | Same as `source`. |
| `targets[].doNotMove` | no | Names never moved to that target only. Empty or missing means none. |
| `tracker.kind` | no | `"none"` (the record is a file in the workspace), `"clickup"` or `"other"`. No `tracker` block reads as `"none"`. |
| `tracker.listId` | for `clickup` | The ClickUp list the project's tasks live in. |
| `tracker.listField` | no | `clickup` only. The long-text field that holds the propagation list. Default `"Propagation list"`. |
| `tracker.statusField` | no | `clickup` only. The dropdown that mirrors the state. Default `"Propagation"`. |
| `tracker.name` | for `other` | The tracker's name as the user says it. Used in questions and in the text to paste, and to pick a connector. |
| `tracker.where` | no | `other` only. Where the project's tasks live there, in the user's words. |
| `tracker.spot` | no | `other` only. Where on a task the text goes: `"description"` (the default) or the name of a text field. |
| `doNotMove` | no | Names never moved to any target. |

A `tracker.kind` that is none of the three: say so and use the paste route of
`references/record.md` › "Another tracker". It never stops a move. A file written before `"none"`
and `"other"` existed has `"clickup"` and is read the same as before.

A `doNotMove` name is a component folder name (the `<ComponentName>` in `U######/<ComponentName>/`)
or the exact name of another artifact (a form, a query, an option list). A move leaves those out
unless the user names one for that move. The record and its text are in `references/record.md`;
the ClickUp fields are in `references/tracker-clickup.md`.

## On and off

- **On:** the file exists. Nothing else is installed per project.
- **Off:** delete the file. The hook then exits at its first check, the task skills skip their
  close-out line, and `/b6p-propagate` says the flow is off and offers `enable`. The log can stay as
  history; nothing reads it while the flow is off.
- **Asked once:** `/b6p-setup` asks each project one time whether to turn the flow on. A "Not
  now" is kept in `.bluestep/propagation-offer.json`, which turns nothing on or off: it only stops
  the question from coming back. `enable` works with or without it.
- To add, remove or reorder targets, or to change how work is tracked, edit the file, or run
  `enable` again (it shows the current values and asks what to change).
- Changing `tracker` moves no record. Records written before the change stay where they are, and
  `status` reads only the current setting; say so in one line when the setting changes.

## `enable`

Run by `/b6p-propagate enable`. **Four questions:** the source, the targets, how work is tracked,
and one yes on a summary of everything that will be written. Beyond those, ask only the details an
answer needs: ClickUp's list id, another tracker's name, and the name of an org the gateway does
not list (step 2). Never write `kind: "clickup"` without a `listId`. Ask one thing per question,
with the agent tool's question tool where it has one, and offer the likely answers as choices
(orgs from `available_tenants`, the three tracking answers below). Never ask a separate yes per
file, and never ask what has one right answer.

1. **Ask for the source org, then for the targets** in rollout order (two questions). The user may
   give a name or a U-number.
2. **Resolve each org's name**, without a question. Call the gateway's `available_tenants` and
   match each org to its `orgKey` and `name`; the names go in the summary of step 4, where the user
   confirms them.
   - An org **not in that list** is not unreachable: the list shows only AI-enabled orgs for this
     token. Make one read on its U-number through `invoke_org_tool`; a read that answers confirms
     it. Only then ask the user for its name, since nothing else gives it. How orgs are resolved is
     in the `bluestep-reference` skill's `conventions/mcp-platform-authoring.md`.
3. **Ask "How do you track this project's work?"** with three choices:
   - **ClickUp** → ask for the list's id. Leave the field names at their defaults unless the list
     uses other names. Writes `kind: "clickup"`.
   - **Another tracker** → ask for its name and, if the user wants to give it, where the project's
     tasks live there. Writes `kind: "other"` with `name` (and `where`); `spot` is left out unless
     the user names a field for the text.
   - **None (a file in this workspace)** → nothing more to ask. Writes `kind: "none"`.

   Do not ask what never moves: `doNotMove` starts empty, for the project and for each target.
   The summary says so and that the file can be edited, or `enable` run again, to add names.
4. **Show one summary and take one yes.** In plain words, in one message:
   - the source and the targets in rollout order, each with its name and U-number;
   - how work is tracked;
   - nothing is marked as never to move;
   - what will be written: `.bluestep/project.json`; one line in `AGENTS.md` that tells agents in
     every tool to log their changes and offer to move them when work is done (without it, Cursor
     and Codex agents do not log here); and, in a git repo, `.bluestep/backups/` in `.gitignore`.

   One question: write it all, or change something. A user who wants the config without the rules
   line says so here; then leave the line out and say in the report what that costs. A "no" writes
   nothing.
5. **Write `.bluestep/project.json`.** If `.bluestep/propagation-offer.json` is there (the project
   once answered "Not now" to `/b6p-setup`'s question), delete it in the same step and say so: the
   flow is on now.
6. **Add one line to the project's own rules** in `AGENTS.md`, under its `## Project rules` heading.
   The line names no org; the values stay in the config file:

   ```markdown
   - This workspace propagates platform changes (`.bluestep/project.json`). Where no hook logs them, append each platform write to `.bluestep/changes.jsonl` as `/b6p-propagate`'s `references/change-log.md` says; when work is done, run the close-out (`bluestep-reference` › `conventions/close-out.md`).
   ```

   Do not touch the rest of `AGENTS.md`. No `## Project rules` heading → add it at the end of the
   file, with the line under it. **No `AGENTS.md` at all** → never write one holding only this line:
   the other skills read a rules file without the template's marker as a project not set up, and
   offer `/b6p-setup` at every push. Offer `/b6p-setup` first (it writes the project files), then
   add the line. If the user says no to that, write no rules line and say that it is missing, so
   Cursor and Codex agents will not log their writes here.
7. **Git, only if the workspace is a git repo** (a `.git` in the workspace root): add
   `.bluestep/backups/` to the workspace's `.gitignore` if it is not there, without a question:
   backups are per machine, so the line has one right answer. When the repo root is a parent
   folder, write it to a `.gitignore` in the workspace root, never to the parent's, and say which
   folder the repo starts in. The config,
   the log and the record files under `.bluestep/propagation/` are meant to be shared; committing them is the user's call. In a plain folder there
   is nothing to do: never run `git init`, never commit, never assume a remote.
8. **Report** the file written, the rules line, and the `.gitignore` line if any.

Running `enable` again in a project that has the config shows the current values and asks only
what the user wants to change, then the same one yes.

## What the flow needs on a machine

Only what the plugin's machine setup installs (versions in `/b6p-setup`'s
`assets/tool-versions.json`), plus two things that belong to each user:

| Needed | Why |
|---|---|
| `b6p` | Pulls and pushes code. |
| Node | The change-log hook runs its logic in node. Without it the hook logs nothing, silently. |
| Git with its bash | Hooks run in bash (Git Bash on Windows). Git itself is not needed by the flow. |
| The user's own `b6p` login | Every pull and push runs as that user. |
| The user's own platform token, kept by `b6p` (`b6p auth login` or `b6p auth set`); the gateway gets it from `b6p` | Every gateway read and write. Setup: `/b6p-setup`'s `references/platform-token.md`. |

Optional. Each is an extra route when present, never the only one:

- **A connector for the project's tracker** in the user's agent tool (for ClickUp, the connector
  **or the user's own ClickUp token**). Without one, the skill prints the record's text for the
  user to paste. A project with `tracker.kind` `"none"` needs none of this: its record is a file.
  The routes are in `references/record.md` and `references/tracker-clickup.md`.
- **A browser the agent drives**, signed in to the org. It reads and writes the settings only
  `/gql` reaches (`bluestep-reference` › `reference/gql-in-a-tab.md`). Without it, those settings
  become "check by hand" lines in the plan.

No personal environment variable, repo-local skill or desktop-only tool is ever required. The hook
runs on Claude Code only; on Cursor and Codex the agent writes the log entries itself
(`references/change-log.md`).
