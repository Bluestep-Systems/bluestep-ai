---
level: minor
section: Changed
---
- **`/b6p-propagate` works with any tracker, or with none.** `.bluestep/project.json` no longer
  needs a ClickUp list: `tracker.kind` is `"none"`, `"clickup"` or `"other"`, and a file with no
  `tracker` block reads as `"none"`. `/b6p-propagate enable` asks "How do you track this project's
  work?" and asks for a list id only on the ClickUp answer.
  - **`enable` asks four things, down from eight:** the source, the targets, how you track work,
    and one yes on a summary of what it writes, plus only the details an answer needs (ClickUp's
    list id, another tracker's name). It no longer asks a separate yes per file or what never
    moves (that list starts empty; edit the file to add names).
  - **No tracker:** a change's record (its propagation list and state) is a file,
    `.bluestep/propagation/<label>.md`, named by a short label you confirm at close-out (asked
    only when the change goes now or later) or when you move changes with no task.
    `/b6p-propagate <label>`, resume and `status` read it. It is shared as far as the workspace is.
  - **Another tracker:** the record goes in a fenced `propagation-list` block in the task's
    description, written through your connector for that tracker and read back to check it came
    through unchanged, or printed for you to paste.
  - **ClickUp:** nothing changes. An existing config, its task cards and the three routes work as
    before; the ClickUp details moved to `references/tracker-clickup.md`, and
    `references/task-card.md` is now `references/record.md`.
  - Everyone who works in a project set to `"none"` or `"other"` needs this release: an older
    plugin knows only the ClickUp setting.
- **`/b6p-setup` now offers `/b6p-propagate`, once per project.** Most teams build in a sandbox or
  config org and then update production, so setup says what the skill does and asks, as a card,
  whether to turn it on. A new project is asked at its first setup; a project set up earlier is
  asked the next time `/b6p-setup` runs there. The question waits when the gateway is not
  connected yet, and when setup runs only as the quick check before another skill such as
  `/b6p-push`. "Yes" (the recommended answer) runs
  `/b6p-propagate enable`. "Not now" is kept in `.bluestep/propagation-offer.json`, so nobody on
  the project is asked again; `/b6p-propagate enable` still turns it on any time.
