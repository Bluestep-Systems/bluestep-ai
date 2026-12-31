---
name: reference
description: "On-demand reference for building BlueStep One custom components — where the host recipes are and how to report a host gap, the type files, creating a component and setting up its repo, the type, copies, required-fields and direct-call checks, build and publish with b6p component, the served and UX checks, the design check, and the rules, patterns and gotchas of the host, the kit, rights, pages and tooling. This file is the manifest, one line per file with a \"Load when\" trigger; read it first, then only the file you need. Use when building, reviewing or planning a BlueStep One component."
---

# BlueStep One reference

Read only the file the task needs. Entries carry ids (`G-`, `R-`, `P-`) in their headings, and
other entries cite them by id; an id is the same in every file. In the `build/` files, the
build skill and the templates, an id in brackets marks the line it belongs to. Some entries carry no id; cite one by its heading.

## Host recipes

Component code reaches data only through its host (R-16 in `rules.md`). How to do each job through
the host is in the BlueStep Docs, section **Building › BlueStep One components**: start at its
README, then the recipe page (read it through `/bluestep-tools:bluestep-reference`). The downloaded
`component-host.d.ts` (`build/types.md`) is what is true on the site.

**When no recipe fits**, this is the one way to report it:

1. Go through the Docs page *Before you report a gap*, and look the need up in *Known host gaps*.
2. With the `one-tools` plugin: `/one-tools:log ask`, then `/one-tools:send-asks`, one ask per
   cause. Without it: `/bluestep-tools:bspecs-feedback`, kind `request capability`, with the
   checklist's answers in the text.

Until it is closed, the component does without the value. The same path takes a platform fault the
tooling cannot get past (a build that never succeeds, a server read a screen needs).

A line that starts "Probe, run by the agent from a tab" is the agent's own check on an org; it is
never a pattern for component code. The agent's GraphQL from a signed-in tab is in the
bluestep-tools reference (`/bluestep-tools:bluestep-reference` › `reference/gql-in-a-tab.md`).

## Building and publishing

- [build/types.md](build/types.md) — the seven BlueStep One type files, how to tell whether the contract a site serves changed, and a new component: the lookup, the create from a signed-in tab with its catalog fields and seed files, the repo-name rules, clone then register, and the set-up of a new or existing repo. Load when a component is not in `components[]` yet, when setting up a repo, when a type error says the host lost a member, or before any publish.
- [build/typecheck.md](build/typecheck.md) — the type check, the copies check, the required-fields check and the direct-call check (gate 3c, its *Direct calls* table and baseline), and where to run them from. Load before a push to `draft`, and when a check fails.
- [build/publish.md](build/publish.md) — build and publish with `b6p component build | status | publish`, its known failures, and the row's catalog fields a publish does not copy (set by an update). Load before building or publishing, when a build fails, and when setting a component's summary, description or use cases.
- [build/served-check.md](build/served-check.md) — whether the published commit is the one served. Load after every publish, before any live check.
- [build/ux-check.md](build/ux-check.md) — the measured UX check of the served screen: timings, `/gql` calls, layout shift, errors and duplicate control names against the project's thresholds; also the local probe server, and what to watch for in a hidden pane, a background tab, and scripted typing or clicks. Load after the served check, before the live check, and when the UX check stops.
- [build/design-check.md](build/design-check.md) — a canvas export beside the live screen: sizes, loaded font weights, and widths narrower than the canvas. Load after a UI publish has passed the served check, and when writing a change's `design-audit.md`.

## Rules and patterns

- [rules.md](rules.md) — rules for any component: data only through the host, no private data in placement props or repos, where the Social Security Number rule is and how to check a screen for it, one data path per piece of data, branching on a refusal's code, rights-refusal wording, slow-work states in the design check, settings an org can change, required fields read from the form definition, one control per Manage field type. Load when designing a component, and before deciding what a screen may show or do.
- [patterns.md](patterns.md) — patterns for a component's data, saves, states, opening times and tests (rights read through the host, one write engine per component, rows changed by someone else during a save, two-form saves, fields a create needs, writes that land after a navigation, fields read by `formulaId` through the host, links to an entry by `formEntries.keyFor`, links to a page hidden from the menu, one component bound to many forms, group-keyed rules, the built-in entry screen plus something as a fork, failed reads and refused writes inside the page, proof of what a save stored, session caches and hooks under `node --test`), plus kit and layout idioms (tables as CSS grids, kit tabs, links and dialogs, focus rings, focus moves, buttons held while waiting) and checking a page at 1440 px. Load when designing a component's data, saves, states, layout or tests, and before forking a form's built-in entry screen.

## Gotchas

- [gotchas/host-components-kit.md](gotchas/host-components-kit.md) — the host contract, custom components and the `@bluestep/ui` and `@bluestep/form-kit` kits: host saves and versions, cached `formEntries.get` reads, links a save can clear, deletes and their formulas, radio groups and arrow keys, focus in dialogs and popovers, icon sizes, missing CSS variants and colour variables, `PageContent` padding, sub-unit searches, `openNewEntry` and `openEntry`, `components.list` names, nav reads, `shownWhen` in blocks, the save footer's truncated error, classes on a canvas `x-import`, link colours on a canvas export, print mode and hand-drawn print copies, month inputs, `B6pCheckbox`'s missing props, merge-report fields on the built-in screen, the 100-alert cap and `auto` alerts. Load when a component reads through the host, places itself, or draws kit parts.
- [gotchas/forms-fields-options-time.md](gotchas/forms-fields-options-time.md) — windowed reads by date, one-to-one relationships, option colors and option order, checkbox layouts. Load when a screen reads or writes a form, a relationship, a select or a date.
- [gotchas/manage-walks-and-method.md](gotchas/manage-walks-and-method.md) — copied code, live-region announcements, builds that sit *Queued* and fail, multi-unit pages, an endpoint's unit behind a BlueStep One page, reloads between builds, a console line on the first load after a publish, unload guards, a block's read after a save. Load when a build or a reload behaves oddly, or when a screen spans several units.
- [gotchas/permissions-users-staff.md](gotchas/permissions-users-staff.md) — rights, one refused part of a load, testing as a staff user, a refused start-up read, *Temporary login* and signed-out sessions. Load when deciding who may see or do what, or when a save is refused.
- [gotchas/reports-pages-search-nav.md](gotchas/reports-pages-search-nav.md) — placing a component on a page, page contexts, filters, lists built from the day's entries, nav bars, list sorting, drafts across reloads and unit changes, and the agent's own moves in a site's page tree (`moveChildren`, G-326: setup work from a tab, never component code). Load when a component is a page, a list or a nav piece, or before moving pages in a site.
- [gotchas/live-checks-probes-testing.md](gotchas/live-checks-probes-testing.md) — a component repo's `.scratch/` folder, and fixtures made from a form's definition. Load before a probe, a live check or a fixture capture.
- [gotchas/tooling-windows-b6p.md](gotchas/tooling-windows-b6p.md) — the type check (`--files` on tests, a syntax error hiding type errors), `node --test` and `.tsx`, Node warnings, time zones in tests and reserved file names on Windows. Load when the type check or a component's tests misbehave, or when `git add` cannot find a file that is there.
