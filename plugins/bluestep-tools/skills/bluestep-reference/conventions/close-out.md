---
description: "The close-out of a task in a project with change propagation turned on: when it runs, naming the task, proposing the open change-log entries that belong to it, the one question (now / later / not needed) and what each answer writes, and the one line for changes made straight in a target org. Load at the end of a task in a workspace with .bluestep/project.json, or when the user says platform work in the source org is done."
---

# Close-out: does this change go to the target orgs?

Every task skill points here; none restates it. The config file, the log and the change's record
are described in the `/b6p-propagate` references, linked below.

## When it runs

- At a task skill's last step: `/quick-task`, `/spec-execute` after a spec's last task,
  `/task-comment`. Or when the user says the work is done.
- Only when both hold:
  - a `.bluestep/project.json` exists in the session's folder or one of its parents
    ([project-config.md](../../b6p-propagate/references/project-config.md));
  - the `.bluestep/changes.jsonl` next to it has open source entries
    ([change-log.md](../../b6p-propagate/references/change-log.md)), **or** this session changed
    something in the source that the log lacks: a change made in the platform UI, a push or write
    the hook did not record, any write on a machine without node. Append those entries by hand
    first (step 2), then go on.
- Otherwise do nothing and say nothing.
- On Cursor and Codex no hook writes the log: the agent appended an entry after each platform write
  itself ([change-log.md](../../b6p-propagate/references/change-log.md)). Those entries count the same.

## 1. Name the task

How a change is named depends on how the project tracks its work: `tracker.kind` in the config
([project-config.md](../../b6p-propagate/references/project-config.md)).

- **The project has a tracker** (`"clickup"` or `"other"`):
  - Take the task from the conversation, or from a `Tracking:` line in the spec or the quick-task
    doc.
  - Say which task you found. The user confirms it, names another, or picks "no task".
  - With no task, offer to create one only where it can be done: in a ClickUp project, in the
    project's list ([tracker-clickup.md](../../b6p-propagate/references/tracker-clickup.md)); with
    another tracker, only when its connector has a plain call for it. Create it only on a yes.
    Otherwise ask the user for the task's id or link, or go on with "no task".
- **The project has no tracker** (`"none"`, or no `tracker` block): ask nothing yet. The label
  that names the change is asked after §3, and only on "Now" or "Later" ("The label" below):
  "Not needed" needs none.

## 2. Propose the entries

- A change made in the platform UI during the task (the user did it, or was asked to) has no
  entry unless one was written by hand. Append it first, as
  [change-log.md](../../b6p-propagate/references/change-log.md) › "Writing an entry by hand" says.
- Propose this session's open source entries, plus earlier open source entries on the same
  components.
- List them in plain words: type, name or FID, what was done.
- The user confirms the list, or drops or adds entries. Claim only what the user confirmed; the rest
  stays open.

## 3. Ask once

"Does this change go to the target orgs?" Name the targets from the config.

- **Now** — with no tracker, ask for the label first. Claim the entries for the task, then hand
  to `/b6p-propagate <task>` ([SKILL.md](../../b6p-propagate/SKILL.md)). With no task, hand the
  confirmed entries to `/b6p-propagate`.
- **Later** — with no tracker, ask for the label first. Claim the entries for the task. Build the
  change's record ([record.md](../../b6p-propagate/references/record.md)), show it, and write it
  on a yes where the project keeps it: on the task, or in a workspace file. Its state is Pending.
  With no task, the entries stay open; say so in one line.
- **Not needed** — claim the entries as `not-needed`. No record is written. On a ClickUp task with
  the "Propagation" field, set it to Not needed. On another tracker, leave the task's status as it
  is unless the user asks.

Claim shapes are in [change-log.md](../../b6p-propagate/references/change-log.md); the id in a
`task:` claim is the task's id in the tracker, or the label. A task with nowhere to show the state
is skipped silently.

**The label** (no tracker, after "Now" or "Later"). Propose a short label for the change from the
work done, as [record.md](../../b6p-propagate/references/record.md) › "A workspace file" says. Ask
it as a question with the proposed label as its first option ("Use `<label>`"), then "Another
label", and on "Later" also "No task". "Now" has no "No task": a move with no task asks for a label
anyway ([plan.md](../../b6p-propagate/references/plan.md) section 1). A label only named in passing
is not confirmed. The label stands in for the task from here on. A label that already names a
record file: show that file and ask whether this is the same change (its artifacts are added to
that record) or a new one (another label).

## Changes made straight in a target org

Target-role entries that no claim lists get no question (a move claims its own writes as `move`,
so these are changes made straight in a target). One line per target: the source is behind in
`<target name>`, with the components. `/b6p-propagate refresh` brings them back when the user wants.

## Never block or nag

- Ask once. A "no", or no answer, is final for the session: do not ask again or remind later.
- Never hold back a push, a publish or the task skill's own finish for this.
- When `/task-comment` already asked its "other orgs?" question in this session, that was this
  question. Do not ask it twice.
