# The record — a change's propagation list and its state (read by `/b6p-propagate` and the close-out page whenever they read or write it)

The record is the shared account of one change: what it touched and which targets have it. A
machine that never had the change log can move the change from the record alone. It is one text,
in the format below, plus a state worked out from that text.

## Where it lives

`tracker.kind` in `.bluestep/project.json` (`project-config.md`) says where:

| `tracker.kind` | The record is | Read |
|---|---|---|
| `"clickup"` | on the change's task, in the project's ClickUp list | `tracker-clickup.md` |
| `"other"` | on the change's task in the project's tracker, in one text spot | "Another tracker" below |
| `"none"`, or no `tracker` block | a file in the workspace | "A workspace file" below |

A `kind` not in this table: say so, and use the paste route of "Another tracker". Never stop a
move for it.

A change is named by its task: the id or key the tracker shows for it, or the label of its file.
That name is the `<task>` in `/b6p-propagate <task>` and in the log's `task:<id>` claim
(`change-log.md`).

## The text format (v1)

```
Propagation list v1
Source: <source name> (U######)
To <target name> (U######) | last run <YYYY-MM-DD or ->
[x] field | <Form> > <Field> | FID <fid> | created
[ ] script | <name> | FID <fid> | code + schedule
    check by hand: <setting>, <setting>
To <target name> (U######) | last run -
[ ] field | <Form> > <Field> | FID <fid> | created
```

- Line 1 is the version. Line 2 is the source org. The org names and U-numbers are the ones in
  `.bluestep/project.json`.
- One section per target, in the config's rollout order. Each starts with a `To` line. `last run`
  is the date of that target's last run, or `-` if it never ran.
- One line per artifact, not per log entry. `[x]` means the artifact reached that target.
  - The type is the log's `type` (`script`, `form`, `field`, `option_list`, `view`,
    `record_type`, `mefr`, `folder`, `permission`, `unknown`).
  - The name is the artifact's name. For a field it is `<Form> > <Field>`.
  - The FID is the match key. Write `FID -` when the artifact has none; then the name is the key.
  - The last column says what was done, in plain words joined by ` + ` (`created`, `changed`,
    `wired`, `deleted`, `published`, `code + schedule`).
- `check by hand:` lines are indented four spaces. They belong to the artifact line above them and
  list, comma-separated, the settings a person must check in that target.
- Separators and fixed words are plain ASCII, so the text parses back the same wherever it is kept.
  Names are written as the platform shows them.
- A target's own `doNotMove` items get no line in its section.

### Parsing it back

One regex per line kind, tried in this order. Anything that matches none (a note a person
typed, a `State:` line, a blank line) is kept in place and ignored. Before matching, drop a
trailing `\r` from each line: a Windows checkout or a tracker may hand the text back with CRLF
endings, and every pattern ends in `$`. Write the text back with LF.

```
version        ^Propagation list v(\d+)$
source         ^Source: (.+) \((U\d+)\)$
target         ^To (.+) \((U\d+)\) \| last run (\d{4}-\d{2}-\d{2}|-)$
artifact       ^\[( |x)\] (\S+) \| (.+) \| FID (\S+) \| ([^|]+)$
check by hand  ^ {4}check by hand: (.+)$
```

- Split the check-by-hand group on `, `.
- The artifact name group is greedy, so a name that holds `|` still parses. The FID and the last
  column never hold one.
- A version above 1: stop, say the plugin is older than the record, and write nothing.
- A `Source` U-number that is not the config's source: stop and ask. Same for a `To` U-number that
  is not one of the config's targets.

### Changing the text

- **Tick a line:** in that target's section, find the line by type and FID (by type and name when
  the FID is `-`) and change its leading `[ ]` to `[x]`. Tick only after the read-back shows the
  artifact landed, or when it was already identical in the target.
- **Add check-by-hand lines:** right below the artifact line, one `    check by hand: …` line.
- **Record a run:** set that target's `last run` to the run's date.
- **Add a target section:** append a `To <name> (U######) | last run -` line, then one `[ ]` line
  for every artifact in the list except that target's `doNotMove` items. Keep sections in the
  config's target order.
- **Add a later change to an existing list:** add its artifacts to every section as `[ ]` lines.
  An artifact already in a section is not added twice: set its line back to `[ ]` and add the new
  words to its last column.

## The state

| Value | When |
|---|---|
| Not needed | Close-out answer "not needed" |
| Pending | The list is written and no target section is fully ticked |
| Partial | At least one target section is fully ticked, not all |
| Done | Every target section is fully ticked |

Work the state out from the text at every write. Where the record's place also shows the state
(ClickUp's "Propagation" field, `tracker-clickup.md`; the `State:` line of a file), write it in
the same write as the text. That copy mirrors the text and is never read in its place. On another
tracker the task's own status belongs to the team's workflow: set it only when the user asks
("Another tracker" below).

## When the record changes

Only at these points, never on each platform write:

- **Close-out, "later":** write the list, every target unticked. State: Pending.
- **Close-out, "now":** write the list before the first target starts, so a stop leaves a record.
- **Close-out, "not needed":** no list is written. The log's `not-needed` claim is the record;
  on a ClickUp task with the "Propagation" field, set it to Not needed.
- **After each target's run:** ticks, check-by-hand lines, `last run`, the state.
- **When the user asks.**

Every write is shown first and made on the user's yes. Show the state and the text that changes:
the whole list when it is new, the changed target sections otherwise. Read the record again right
before writing. If someone changed it since your read, merge your change into the fresh text and
show it again.

## A workspace file (`tracker.kind` `"none"`)

- **Path:** `.bluestep/propagation/<label>.md`, next to the config and the log. Create the folder
  with the first record.
- **Content:** a `State: <value>` line, a blank line, then the text. UTF-8 without a BOM, lines
  ending in LF:

  ```
  State: Pending

  Propagation list v1
  Source: <source name> (U######)
  To <target name> (U######) | last run -
  [ ] script | <name> | FID <fid> | code + schedule
  ```

- **The label** names the change: lowercase letters, digits and `-`, at most 40 characters.
  Propose one from the work as the first option of a question, with "Another label" next, so the
  user confirms it or gives another before anything is written. It is the file name, the `<task>`
  in `/b6p-propagate <task>`, and the id in the log's `task:<label>` claim.
- **A label that already names a file:** show that file and ask whether this is the same change.
  Yes → this change's artifacts are added to that record ("Add a later change" above). No → ask for
  another label. Never write over a record the user has not confirmed as this change's.
- **A move with no task** gets a file too: ask for the label before the first target, so a stop
  can be resumed from the file, and claim its entries as `task:<label>` in the same step
  (`plan.md` section 1).
- **`status`** lists the files there with each one's state and, per target, how many lines are
  ticked. It makes no network call.
- **How far it is shared:** as far as the workspace is. In a shared repo or folder, teammates see
  the record; otherwise it stays on this machine. Committing it is the user's call, like the
  config and the log.

## Another tracker (`tracker.kind` `"other"`)

`tracker.name` is the tracker as the user calls it; use that name in every question and in the
text to paste. `tracker.where` says where the project's tasks live, when the user gave it.

### The text spot

`tracker.spot` says where on the task the text goes.

- **`"description"`** (the default): a fenced code block tagged `propagation-list` in the task's
  description:

  ````
  ```propagation-list
  Propagation list v1
  ...
  ```
  ````

  The block starts at a line that is exactly ```` ```propagation-list ```` and ends at the next
  line that is exactly ```` ``` ````. Rewrite only the lines inside it. Everything above and below
  is the user's text and goes back unchanged. With no block yet, add one at the end of the
  description, after a blank line.
- **A field's name:** the whole text is that field's value, with no fence.

### Two routes, in order

Each acts as the user, so the user needs access to the task. A user without it can still use
paste and hand the text to someone who has.

1. **A connector for that tracker**, when the user has one connected in their agent tool.
   - Read the task, and its text spot whole.
   - Write the text spot whole: for the description, the full description changed only inside the
     fence.
   - **Read it back after every write** and parse it. Compare the parsed list with the one you
     wrote: sections, lines, ticks, check-by-hand lines, dates. If they differ, the tracker changed
     the text on the way in. Say so, write nothing more through the connector, print the text for
     the user to paste, and use paste for the rest of the session.
   - Set a state on the task, or create a task, only when the user asks for it and the connector
     has a plain call for it.
   - A connector that cannot read or write the text spot: use paste.
2. **Paste.** Always available.
   - To write: print the whole fenced block (or the whole field text) in one code block, with
     "Open the task in `<tracker name>` and replace the `propagation-list` block in its
     description with this" (or "replace all the text in the `<field>` field with this").
   - To read: ask the user to paste the block, or the field's text.
