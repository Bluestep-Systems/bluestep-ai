# Gotchas — host, components, kit

Prefix `G`.

A line that starts "Probe, run by the agent from a tab" is the agent's own check on an org; it is
never a pattern for component code, which reaches data only through its host.

---

### G-91 — A host save without `expectedVersion` is last-writer-wins, a refused save rejects the call, and a write waits while offline

What looks right: `host.formEntries.save(entryId, values)` either lands or fails at once, so a
resolved or a failed call tells the screen all it needs. What the host contract says:

- **Without `expectedVersion` the save is last-writer-wins**, with no warning to either person.
  With it (the `rowVersion` of the entry as read with `{ fresh: true }`, G-177), a save on an
  entry someone else wrote since is not applied: the app offers the person the clash, and the
  call rejects with a plain error, not a refusal. With `onConflict: "reject"` as well, the write is
  dropped instead, and `host.writeFailureOf(e)` reads the error as `"conflict"` (P-62).
- **A refused save rejects the call**: `host.isRefused(e)` is true, with `e.code` (`PRECONDITION`,
  `FORBIDDEN` and the rest) and the server's words in `e.reasons`. Classify a refusal by its
  code, never by its text (R-18).
- **A failure that is not a refusal is not always a request that never arrived**: a save set
  aside for a version clash, and one the person discarded from the pending-changes indicator,
  also reject with a plain error. Read the entry again before offering the save again, and do not
  offer it while the app holds the write after a version clash (P-62).
- **An awaited write does not fail for being offline**: it waits and goes out when the connection
  is back. To be told at once instead, pass `whenOffline: "reject"`: when the app knows it is
  offline, the call rejects with an error `host.writeFailureOf(e)` reads as `"offline"`, and nothing
  is sent later. The app checks once, when you call, so a connection it has not noticed dropping
  still waits. An older host ignores both options: check `typeof host.writeFailureOf === "function"`
  before you rely on them.
- **A link goes out with the save**: a relationship field's value is a list of the items
  `host.formEntries.relationshipChoices` answered (always a list, even for a field that takes one
  link), and an empty list clears the field.
- **A save that found nothing to change hands back an entry with no `rowVersion`**. Passed on as
  `expectedVersion`, an absent version makes the next save unconditional.

**How to tell.** Read the comments on `save`, `get`, `rowVersion` and `whenOffline` in the downloaded
`component-host.d.ts`, and the Docs pages *Write, attach and delete* and *History, alerts and
errors* (Building → BlueStep One components). On a test org, through the host, make a save the
server refuses (a field the user may not change): the call rejects and `host.isRefused(e)` is
true.

What to do: read the entry with `{ fresh: true }` before a save, always pass `expectedVersion`,
branch on `e.code`, and do not show a write as done before its call resolves.

**Applies to:** any BlueStep One component

### G-150 — The kit's radio group selects whatever an arrow key lands on, so a type picker with side effects runs them for every option passed

What looks right: swapping a select for the kit's radio group (`B6pRadioGroup`), same
`onValueChange`. What happens: Radix `RadioGroup` moves the selection with the arrow keys and fires
`onValueChange` on each item reached. An option with side effects runs them whenever the keyboard
passes over it on the way to another option. Take a picker whose second option clears other
values the user set: going from the first option to the third by keyboard clears them on the way. A select changes only on the pick. Driven by a browser automation tool, an arrow sometimes
moves the focus without picking, so a scripted check can miss it.

**How to tell.** On a test component, put the option with side effects in the middle of a radio
group, focus the option before it and press the arrow key twice: the side effect has run.

What to do: keep an option with side effects at an end of the group, or make its change undoable
until the user confirms: a move onto the option keeps what it changed, and the move off puts it
back.

**Applies to:** any BlueStep One component

### G-153 — The kit's popover is non-modal by default, so Tab past the last box inside drops the focus at the end of the page

What looks right: `B6pPopover` around a list of checkboxes as an inline picker (the kit also has a
multi-select field, G-159). What happens: a non-modal Radix popover closes when focus leaves it and
does not hand the focus back to its trigger. A keyboard user who Tabs past the last box lands at
the end of the document, and the next field is no longer the next stop.

**How to tell.** Open the picker with the keyboard, Tab past the last box, and see where the focus
is.

What to do: pass `modal` (it is in `PopoverProps`, `types/ui.d.ts`). Tab then cycles inside, and
Escape or closing returns the focus to the trigger.

**Applies to:** any BlueStep One component

### G-156 — The kit's buttons force every icon inside them to 16 px, so a size class on the icon loses

What looks right: `<Loader2 className="h-3.5 w-3.5" />` inside a `B6pButton` (or an `asChild` link
drawn as one). What happens: the button's classes carry `[&_svg]:size-4`, a descendant selector
that beats the icon's own size classes, so the icon draws at 16 px. The host's own "Restoring…"
loader is 16 px for this reason. A canvas drawn with the kit has the same rule, so a 14 px icon
written inside a kit button in the canvas source reads 16 px in the export too: a design check
reads it against 16.

What to do: set the size inline, `width` and `height` in `style`.

**How to tell.** 1. On a test org, place a component that puts a `Loader2` with `h-3.5 w-3.5`
inside a `B6pButton`, and read the icon's computed width: 16 px. 2. Search the host's served
`/one/assets/primitives-*.js` for `[&_svg]:size-4`. 3. An inline `width` and `height` on the icon
win.

**Applies to:** any BlueStep One component

### G-157 — The host's stylesheet has no `motion-reduce:` variant, so a component's reduced-motion classes do nothing

What looks right: `className="animate-spin motion-reduce:animate-none"`. What happens: the host's
Tailwind build (v4.3.3) ships only the classes its own code uses, as with the palette variables. It
has `animate-spin` and `sr-only` but no `motion-reduce:` variant, so the reduced-motion class does
nothing. Its only motion rule is the host's own mark, one
`@media (prefers-reduced-motion:no-preference){.motion-safe\:animate-[bs-mark-bloom_2.4s_ease-in-out_infinite]...}`.

The kit's own parts animate too, with classes a caller cannot switch off by class.
`PopoverContent` carries `data-[state=open]:animate-in … zoom-in-95` and the matching
`animate-out` classes, and `B6pSkeleton` carries `animate-pulse`.

What to do: read `matchMedia("(prefers-reduced-motion: reduce)")` once in the component and leave
the animation class off. For a kit part, pass `style={{ animation: still ? "none" : undefined }}`;
an inline `animation` beats the classes.

**How to tell.** 1. On a test org, fetch the host stylesheet `/one/assets/index-*.css` and search
it for `motion-reduce`, `motion-safe` and `prefers-reduced-motion`: `motion-reduce` is not there,
`animate-spin` is, and the other two appear only in the host's mark rule. 2. Turn on reduced motion
in the OS and open a kit popover: it is expected to still zoom in (not tried).

**Applies to:** any BlueStep One component

### G-152 — A colour variable copied from a canvas can be empty on the live page, and the style is dropped with no error

What looks right: copy `var(--color-blue-50)` from the canvas's source into the component. What
happens: the host's stylesheet has only the palette variables its own code uses, so a shade it does
not use is not defined there, and neither is a variable the canvas defines for itself. The browser
drops the style and reports nothing.

**How to tell.** On the live page, `getComputedStyle(document.documentElement).getPropertyValue("--color-blue-50")`
is empty when the host does not have the variable.

What to do: give every palette variable, and every variable the canvas defines for itself, a fallback
with its value: `var(--color-blue-50, oklch(97% 0.014 254.604))`. The theme's own variables
(`--primary`, `--muted`, `--border`, `--destructive`) are safe without one. G-157 is the same limit
for classes.

**Applies to:** any BlueStep One component

### G-159 — A field type missing from `@bluestep/ui` may be in `@bluestep/form-kit`, which the host serves to components too

What looks right: read `@bluestep/ui`'s export list, find no multi-select, build one from
`B6pPopover` and checkboxes, and ask for the kit to export it. What happens: the host shares a
second package, `@bluestep/form-kit`, whose exports include `MultiSelectField`, `SelectField`,
`LookupBox`, `FieldWrapper` and `FormRenderer` (`types/form-kit.d.ts`). Its fields take the form's
own field definition (`MultiSelectField({ field, value, onChange, error })`, `field` an `ApiField`
of type `multi-select`, from `host.forms.get`), so they draw like the built-in forms.

Finding the kit's field is not the same as being able to use it. `MultiSelectField` draws by the
field's legacy *Display as* (`format`): `checkboxes` (legacy's default for this kind) lays every
option out inline, `listbox` draws a sized list box, `lookup` a type-to-find box. Only a field with
no format gets the chip popover. And every kit field comes inside `FieldWrapper`, with its own
label, required mark and help, in a cell three grid rows tall. So a checkbox multi-select
(`RelateMultiSelectCheckBoxesField`, which the host maps to `multi-select` with format
`checkboxes`) draws every option inline, not a closed select, and a screen that draws its own
labels shows two.

What to do: before hand-building a field or deciding "the kit has no …", grep both
`types/ui*.d.ts` and `types/form-kit.d.ts`. Before swapping to a kit field, read the field's
`format` and check whether the screen draws its own labels.

**How to tell.** 1. On a test org, in a signed-in tab, read `window.__FEDERATION__.__SHARE__`:
`@bluestep/form-kit` is shared beside `@bluestep/ui`. 2. Grep `types/form-kit.d.ts` for
`MultiSelectField`. 3. Read the field's `format` from `host.forms.get`: `checkboxes` means the kit
draws it inline.

**Applies to:** any BlueStep One component

### G-177 — `formEntries.get` without `{ fresh: true }` may answer from what the tab already loaded, and a fresh read fails rather than answer stale

What looks right: `host.formEntries.get(entryId)` reads the entry from the server, so its values
and its `rowVersion` are the last save's. What happens: the host's declarations say a plain `get`
may be answered from what the tab already loaded. That is right for showing the entry and wrong
for a save: if someone saved it since, the `rowVersion` is the one before their save, and a save
stamped with it as `expectedVersion` is not applied. With `{ fresh: true }` the entry is read from
the server, its values and its version together. A fresh read fails rather than answer stale: when
a value does not arrive, or goes unanswered for 30 s, the call fails instead of handing back that
field empty or as it was earlier. So a fresh `get` inside a screen's load can hold the load that
long.

**How to tell.** Read the comment on `get` in the downloaded `component-host.d.ts`, and "One entry
before a save" in the Docs page *Read entries* (Building → BlueStep One components).

What to do: pass `{ fresh: true }` (`host.formEntries.get(entryId, undefined, { fresh: true })`)
whenever the read feeds a save, and treat its failure as "do not save". Keep a fresh read off the
critical path when it only decorates the screen (treat a failed read as "no line"). For an entry
that stays on screen, `host.formEntries.watch(entryId)` reads again when a save lands on the entry
from anywhere in the tab.

**Applies to:** any BlueStep One component

### G-188 — A composed page is already wrapped in `PageContent`: a page component that draws its own doubles the padding

What looks right: the canvas draws each screen as `B.PageContent` holding `B.PageContentTitle` and
the body, so the component returns the same. What happens: the host's composed page returns
`<PageContent><RouteBreadcrumb /><div className="space-y-6">…the page's title row and its placements…</div></PageContent>`.
A tile placed on a page already sits in the 7xl column with 24 × 32 px inside, 24 px between
children and the breadcrumb above. A `PageContent` of the component's own adds a second padding and
a second centred column inside the first.

**How to tell.** On the live page, measure the tile's left edge against the breadcrumb's: they line
up when the component draws no `PageContent`.

What to do: draw only `PageContentTitle` and the body, in a column with gap 24 (as `PageContent`
spaces its children). In a design check, the canvas's `PageContent` row is then a **Keep**: the
host draws it.

**Applies to:** any BlueStep One component

### G-244 — A host entry search on the session's unit with `includeSubUnits: false` misses the entries of records in the units under it

What looks right: a page finds an entry's host key with
`formEntries.listAcrossUnit(form, { unit: { unitId: <session's unit>, includeSubUnits: false } })`,
since a unit's entries are on its own unit. What happens: a page on a unit above several units
lists the entries of records that live in the units under it, and the search reads only entries
on records of the top unit itself. The entry is not among the rows, so the screen says it could not
be opened, with no read failing. With `includeSubUnits: true` the same read answers several times
as many rows, the entry among them.

**How to tell.** Probe, run by the agent from a tab (never component code): on a test org with a
top unit over sub-units, as a user on the top unit, read over `/gql`:
`formEntries(formId: "<form id>", unitId: "<top unit id>", includeSubUnits: false, start: 0, count: 50) { totalSize rows { formEntry { id } } }`,
then the same with `true`. An entry on a record of a sub-unit is only in the second answer.

What to do: search with `includeSubUnits: true`. The list stays newest first, so a recent entry is
still near the top. See also G-230.

**Applies to:** any BlueStep One component

### G-317 — A save built from the fields that show can clear a link the other side filled after the last read

What looks right: the save sends what each showing field holds, and "only a change is sent" keeps
the rest. What happens: take a parent form where one choice hides a relationship field, and the
save sends that hidden field as an empty list to let go of any link (an empty list clears the
field). The link can be filled from the other side after the screen read the parent: a
relationship's partner field follows the link, so a child entry saved with the link fills the
parent's side. The next save of the parent, for any small edit, still sends the empty list for the
hidden field and unlinks the child. If the screen opens a new child whenever the link is empty, it
now opens a second one.

**How to tell.** Read the save's values for any field sent empty when hidden, and ask whether
another save can fill that field after the read that hid it.

What to do: send the clearing value only when the user made that change in this visit (compare
against the value as read, not against "hidden means empty"), and start each save from a fresh
read (`{ fresh: true }`, G-177).

**Applies to:** any BlueStep One component

### G-318 — A dialog that swaps its fields for a notice after an async read leaves focus on the dialog box, not on a control

What looks right: the kit's dialog (Radix) puts focus on its first control when it opens, so a
dialog is keyboard-ready. What happens: the dialog opens while its read is still loading and
focuses the first field it has. When the read comes back refused and the fields are replaced by a
notice, the focused control is unmounted and Radix's focus scope moves focus to the content box
itself. A keyboard or screen-reader user is left on no control, and *Cancel*, the one thing left to
do, is not reached first. The same happens when a footer swaps its buttons with no read at all:
while it works every button is held, and the focused button goes.

**How to tell.** On a test org, as a user refused the dialog's read, open the dialog and check
`document.activeElement` after the notice shows: without a focus move it is expected on the
dialog's content box.

What to do: when a dialog's controls go away, move focus yourself to the action that is still
there (a ref on *Cancel* and an effect on the state, or the first action still offered). With that
move, focus lands on *Cancel*.

**Applies to:** any BlueStep One component

### G-319 — `formEntries.openNewEntry` returns nothing: the component cannot tell the entry opened, and may be gone the moment it returns

What looks right: asking the host to open a form's new entry answers whether it opened, so the
caller can say so or fall back. What happens: `openNewEntry(formDefId, recordId): void` answers
nothing and carries nothing to the entry it opens. The host navigates, and the calling component
may be unmounted before its next line runs.

**How to tell.** Read the declaration (`types/component-host.d.ts`, `openNewEntry`), then in a
component call it and log after it: the log may run or not, and no value says the entry opened.

What to do: put everything the next screen needs where it can find it before the call
(`sessionStorage`, keyed by something both screens know before the entry exists, such as the
record id and the form; the new entry has no key yet); make the call the last thing the handler does; check
what can be checked first (the form is in `forms.listAll()`); and say "asked" rather than "opened".

**Applies to:** any BlueStep One component

### G-320 — A kit dialog opened without a `DialogTrigger` drops focus to the page when it closes

What looks right: the kit's dialog (Radix) gives focus back to whatever opened it, so a confirm
opened from a button returns to that button. What happens: Radix returns focus only to its own
`DialogTrigger`. A dialog driven by `open` state from a plain button has none; its
`onCloseAutoFocus` prevents the default and focuses a null trigger, so focus lands on `body` after
Escape, the cancel button or the action.

**How to tell.** On a test component, open a `B6pDialog` from `open` state with a plain button,
press Escape, and read `document.activeElement`: `BODY`. With the fix below, it is the button.

What to do: give `B6pDialogContent` an `onCloseAutoFocus` that calls `preventDefault()` and moves
focus itself (to the opener, or to what the action opened). It runs after the dialog is gone and
the page is no longer hidden, so the move holds. Read the opener (`document.activeElement`) in a
`useLayoutEffect` when the dialog opens, not in a `useEffect`: the dialog's focus scope moves focus
into the dialog in its own effect, which runs before the screen's, so a `useEffect` reads an
element inside the dialog. When the action removes the opener (a dismissed row, a cleared
request), move focus to the page's next control (a filter, the section's heading) instead.

**Applies to:** any BlueStep One component

### G-322 — `records.navConfig` and `records.navContainers` answer empty without a record id

What looks right: the host's docs say to pass a `recordId` "when the structure varies by record",
so a call with the type alone should give the type's navigation. What actually happens: for a type
whose navigation is built per record, both answer nothing (`navConfig`: `items: []`, `groups: []`;
`navContainers`: no containers), with no error. With any record of the type they give the full
tree. A component that reads "the module is missing" from the empty answer offers its set-up on a
false reading, and one that looks for a folder finds none and hides it.

**How to tell.** 1. On a test org, from a placed component's host, call `records.listTypes()` and
take a type whose navigation is built per record. 2. Call `navConfig(type.id)` and
`navContainers(type.id)`: empty. 3. Take a record from `records.list(type.id, { count: 1 })` and
pass its id as the second argument: the groups and the containers come.

**Applies to:** any BlueStep One component

### G-323 — `components.list()`'s `name` is the display name, not `component.json`'s name

What looks right: find your own component in `components.list()` by the `name` your
`component.json` declares (`my-widget`). What actually happens: `name` is the library's display
name (`My Widget`), so the match finds nothing. The federation name is on `remote.name`
(`my-widget`), which built-ins do not have. Match on `remote.name`.

**How to tell.** On a test org, call `host.components.list()` and find your component: `name` is
the display name, `source` is "tenant-local", and `remote` is
`{ name: "my-widget", entry: "/component/my-widget/<sha>/remoteEntry.js" }`.

**Applies to:** any BlueStep One component

### G-332 — a delete through the host runs the form's delete formulas, and with `deleteWithWarnings` what they say is the component's to show

What looks right: `host.formEntries.delete(entryId)` only takes the entry away, so a form with
delete formulas (say one that deletes the entry's child entries) needs another way to delete, and
a formula's message shows by itself. What the host contract says: both host deletes run the form's
delete formulas. A formula that refuses rejects the call as a refusal (`host.isRefused(e)`), with
the formula's own words in `e.reasons`, and nothing is deleted. What the formulas say without
refusing depends on the call: after `delete` the app shows it once the entry is gone;
`deleteWithWarnings(entryId)` answers it as `{ warnings: [{ message }] }`, in order, and the app
does not show it, so a component that drops `warnings` loses those words. A delete takes no
version: it is decided from the id alone, so the last writer wins. Both calls are marked
Experimental in the contract, so how they behave may still change.

**How to tell.** Read the comments on `delete` and `deleteWithWarnings` in the downloaded
`component-host.d.ts`, and "Delete an entry, and show what the form's formulas say" in the Docs
page *Write, attach and delete* (Building → BlueStep One components). On a test record, make an
entry whose form has a delete formula that leaves a message, and delete it from a component with
`host.formEntries.deleteWithWarnings`: `warnings` holds the message and the app shows nothing.

What to do: delete through the host and no other way. Use `deleteWithWarnings` and show each
`message` as it comes, where the result already shows (P-76); use `delete` when the app should
show them. Read both calls' comments again after each new download of the types.

**Applies to:** any BlueStep One component

### G-333 — another form's fields drawn in a block keep their `shownWhen`, and the kit hides them all

What looks right: a component picks a few fields out of another form's definition
(`host.forms.get`) and hands them to `FormRenderer` as a small form of their own, the way a Manage
merge report shows another form's fields on an entry. Unit tests built from a hand-made field list
pass. What happens: on the source form those fields sit inside grouping sections (say *Detail*
under the boolean *Show details?*), so the host's definition gives each one a `shownWhen` naming
the grouping field. The grouping field is not in the block, its value is never true, and
`FormRenderer` hides every picked field. The block draws its heading over an empty grid, with no
error and nothing in the console.

**How to tell.** Open an entry with the block on a test record and check the block's DOM (the
block's `section` → `.grid` with no children). Then read the picked fields in the form's
definition (`host.forms.get`): each one that carries a `shownWhen` (and a `groupDepth`) sits in a
grouping section, and that is the cause.

What to do: drop `shownWhen` and `groupDepth` from the fields you pick, so they draw flat as the
merge report draws them, and test with a field that carries a `shownWhen`.

**Applies to:** any BlueStep One component

### `B6pSaveFooter`'s error line is one truncated line, so a server refusal is cut off

What looks right: pass the server's refusal to `B6pSaveFooter`'s `error` prop, since the footer
has a place for it. What happens: the error line carries `truncate`, so a refusal such as
"<Label>: you do not have Edit Value privileges." is cut to an ellipsis in a 672 px dialog, and
the user never reads why the save failed. A string error keeps its whole text only in the line's
`title` tooltip. Seen once, on a canvas; the class is in the kit's current source.

**How to tell.** A long refusal in a dialog footer ends in "…".

What to do: show a refusal in full in a destructive `Alert` at the top of the dialog body, and
keep the footer's `error` for short words; never un-truncate it with page CSS.

**Applies to:** any BlueStep One component

### G-72 — `RecordListPlaceholder` throws on a date given as a number when the page has no `Temporal`

What looks right: mock rows for a test or a preview page with dates as numbers (milliseconds). What
happens: the kit's `RecordListPlaceholder` turns a number into a date with `Temporal`, and where the
page has none it throws, so the whole list fails to draw. Inside BlueStep One `Temporal` is always
there, so this shows only in tests and in preview pages.

**How to tell.** `typeof Temporal` is `"undefined"` in the test runner or the preview page, and the
error names `Temporal`.

What to do: in mock data, give dates as text (`"2026-10-01"`), never as numbers.

**Applies to:** any BlueStep One component

### On a Design artifact canvas, a `class` on an `x-import` of a kit part can replace the part's own classes

What looks right: to widen a dialog or restyle a button on a canvas drawn as a Design artifact in
Claude, put `class="sm:max-w-3xl"` (or `className`, or `style`) on its `<x-import
component-from-global-scope="BluestepUi.B6pDialogContent">`, as P-33 does with `className` in a
built component. What happens: seen once, the attribute replaced the part's class list instead of
adding to it, so `B6pDialogContent` lost its centring, padding, border and shadow, and header
`B6pButton`s lost their hover and focus ring. Design then patched it with page CSS
(`[role="dialog"] { width: … !important }`), which draws a look the built component never has.
On another canvas a card's content and footer stayed flush even after their `class` was removed,
so the cause is not fully known.

**How to tell.** Open the frame's `.dc.html` from the canvas export and grep the `x-import` lines
for `class=` or `style=`; on screen, a dialog pinned to the top-left or a kit part with no padding.

What to do: when asking Design for a canvas, forbid `class`, `className` and `style` on kit
`x-import`s and `!important` in the canvas CSS; put extra classes on an inner element instead,
and ask Design to list every attribute left on a kit part. In the build, trust the kit part's own
padding over the canvas when the two differ.

### A canvas export draws every link in the primary colour, and the host draws a plain `<a>` in the text colour

What looks right: the canvas shows a component's links in the primary colour, and the component
draws a plain `<a href>` as the canvas's markup does, so the build matches. What happens: the
export's own page CSS (in each artboard file) sets `a{color:var(--primary)}a:hover{color:var(--foreground)}`.
The BlueStep One host sets no colour or underline on a plain `<a>`, so it takes the text colour
around it: the body text colour in a table, the warning colour inside a warning alert. The links
read as plain words, and a still picture of the build is easy to pass by eye.

**How to tell.** On the live screen and on the artboard, read `getComputedStyle(link).color` for
the same link: the live one equals its parent's colour, the canvas one is the primary colour. Grep
the artboard's `.html` for `a{color:var(--primary)}`.

What to do: give the component's links a class with `color:var(--primary)` and
`:hover{color:var(--foreground)}` in the component's own style tag (or draw them as P-33 (2)
does), and read the computed colour in the design check rather than by eye.

**Applies to:** any BlueStep One component

**Applies to:** any BlueStep One component

### On print, the host gives every table `table-layout: auto` and its own cell padding, which outranks a component's plain class rules

What looks right: a component's grid with `.my-grid { table-layout: fixed }` and a hidden width
row prints well from a plain page, and its `@media print` rules look right when applied on screen.
What happens: on `beforeprint` the host sets `html[data-print-mode="print"]` (with
`--print-zoom`, an `@page` from the viewer's print options, and a header and footer), and its
stylesheet has `html[data-print-mode] table { table-layout: auto; width: 100% }` and
`html[data-print-mode] :is(th, td) { padding-left: .375rem; padding-right: .375rem }`. Their
specificity (0,1,2) beats `.my-grid` (0,1,0) and `.my-grid td` (0,1,1), so the table lays out by
its content: a column with `overflow-wrap: anywhere` shrinks to one letter, its rows grow taller
than a page, and with `break-inside: avoid` the table starts on page 2. Seen on release
26.11.02.01, printing from the component's own *Print* button (`window.print()`).

**How to tell.** Without printing: on a test org, on the screen, run
`window.dispatchEvent(new Event('beforeprint'))`, then read
`document.documentElement.dataset.printMode` ("print") and the table's computed `tableLayout` and
column widths; `window.dispatchEvent(new Event('afterprint'))` undoes it. On paper: *Print*, then
*Save as PDF*.

What to do: start the table's and cells' rules with `:root` (0,2,x), or keep widths in inline
styles; give the paper its own column widths.

**Applies to:** any BlueStep One component

### A hand-drawn print copy must apply `fieldControl` itself: a Smart Hide field arrives as `calculated`

What looks right: a component that draws its own paper copy from the host's form def
(`ApiFormDef.fields`, not `FormRenderer`) leaves out section headers, spacers and what
`apiFieldsHiddenByGrouping` hides, so the screen and the paper seem to hold the same fields. What
happens: Manage's *Smart Hide* lock comes through
the host as `fieldControl: "calculated"`, "view-only once it has a value, hidden while it is
empty". `FormRenderer` hides such a field while it is empty; the hand-made copy printed its label
with a blank value, a field the screen never draws. A field locked Hidden (`"hidden"`) needs the
same care.

**How to tell.** 1. On a test org, from a component, read the form's definition
(`host.forms.get`) and pick a field whose `fieldControl` is `"calculated"` and that is empty on a
test entry. 2. Open that entry in BlueStep One:
the field is not drawn. 3. Look at the print copy (the browser's print preview): without the fix,
its label is there with a blank value.

What to do: put the paper's choice of fields in one pure function (`onPaper(field, value)`, say)
that skips `section-header`, `spacer`, `"hidden"`, and `"calculated"` while blank, and test it.

**Applies to:** any BlueStep One component

### A canvas's 150 px text box drawn for a month picker clips the browser's month input

What looks right: the canvas draws the month picker as a text box 150 px wide, and the build gives
the kit's input `type="month"` that width. What happens: the browser's month input adds its own
calendar button and needs about 172 px at 14 px type ("September 2026"), so at 150 px the calendar
icon is cut off on the right. The width is the component's, not the kit's.

**How to tell.** Open a page with the picker at 1440 px, pick the longest month name, and compare
the input's `scrollWidth` with its `clientWidth` in the console; the icon shows half drawn.

What to do: give the input `width: max-content`, with the canvas width as `minWidth`.

**Applies to:** any BlueStep One component

### `B6pCheckbox` takes no invalid, required or id, and its label is one truncated line

What looks right: a form checkbox that can be marked required and refused like `B6pInput`
(`aria-invalid`, a red edge), with an `id` a `B6pLabel htmlFor` can point at. What happens:
`B6pCheckbox` (`@bluestep/ui` 1.12.0) takes `checked`, `onChange`, `disabled`, `describedBy`,
`wrap`, `meta`, `className` and `children` only. There is no `invalid`, `aria-required`, `id`,
`name` or `value`, so a wrapper that keeps those props for its callers drops them, and a required
box refused by the save draws no red edge (the field's message still names it). The markup is a
`<label>` with an `sr-only` input, a 16 px box and the words in `min-w-0 truncate`: a long label is
cut with an ellipsis, not wrapped.

**How to tell.** Read `B6pCheckbox`'s props in the component's `types/ui.d.ts`. On a test org,
refuse a save on a required box drawn with it: no red edge; a long label ends in "…".

What to do: where the refused state must show, draw the control as a kit toggle button
(`B6pButton` with `aria-pressed`, and the destructive edge when invalid). Ask the kit's owners for
the missing props.

**Applies to:** any BlueStep One component

### The built-in entry screen draws no merge-report or static-content field, so a form Manage draws through one needs a component

What looks right: a legacy form that is on for BlueStep One opens on the built-in entry screen,
its fields draw, and a new entry saves. What happens: the host maps a merge-report field
(`RelateMergeReportField`) and a static-content field (`RelateStaticContentField`) to nothing, so
the field and everything it did on the legacy page are gone. Three shapes:

- a document form, whose text fields place other fields by token: the built-in screen shows the
  tokens as literal text and lists every field of the form as editable, where the legacy page
  showed only the placed ones;
- a form whose fields are all *Hidden with default* except one merge-report field: the entry is
  empty;
- a merge-report field that only carries page script (scores, totals, required rules): the
  built-in save leaves those values empty and skips those rules.

**How to tell.** Probe, run by the agent from a tab (never component code): read the form's fields
over `/gql`, `relateForm(id: "<form id>", fieldCount: 500) { hasMoreFields fields { __typename id label fieldControlType } }`
(without `fieldCount` it answers only the first 25 fields; G-179 has the next pages; or with the
gateway's `describe_form`). Any
`RelateMergeReportField` or `RelateStaticContentField` that is not hidden is one to open: open the
same test entry on the legacy page and in BlueStep One side by side, and compare what each shows
and lets you edit. Related: G-333 (a component that draws another form's fields, as a merge
report did).

What to do: give the form a component on its entry surface, drawn from the host's form definition,
that rebuilds what the merge report did (its document, list, button, rule or total), and put any
rule or total the page computed where the save happens. Do not ship the form on the built-in
screen with that work missing.

**Applies to:** any BlueStep One component

### `formEntries.openEntry` carries no data: a new-entry screen cannot hand the entry screen what it knows about the row it made

What looks right: the new-entry screen creates the row, then tells the entry screen "this session
made it, at this version", so *Cancel* can remove a row nobody touched. What happens:
`openEntry(entryId, opts?: { replace?: boolean; returnTo?: string })` takes only how to navigate
(`returnTo` is where *Cancel* and *Save* go back to) and has no way to pass data, and the move to the
new row remounts the surface, so props and component state are gone. `openNewEntry` carries
nothing either (G-319).

**How to tell.** Read the declaration (`types/component-host.d.ts`, `openEntry`). Then, on the
published build of a component that keeps the row's origin as below, press *New entry* and
*Cancel* with nothing changed: the list has the same row count as before.

What to do: keep it in a module-level `Map` keyed by the entry and form ids, written before
`openEntry`, read once when the entry screen mounts and dropped on unmount. The host keeps one copy
of the federated module across that remount, so the entry screen finds it (seen with both screens
drawn by one component; two components sharing it was not checked). Its limits: a full reload
loses it, and the row is then kept, which is the safe side; a second tab never has it; an entry
the entry screen never reads stays in the `Map` until a reload.

Use the `Map` here and not `sessionStorage` (G-319's answer for `openNewEntry`): `sessionStorage`
outlives a reload, and a mark left from before would let *Cancel* delete a row. G-319's hand-off
deletes nothing, so it can outlive one.

On *Cancel*, delete only when the row's version still equals the one stored, and delete through
the host, which runs the form's delete formulas (G-332). Like any module-level state, the
`Map` needs an exported reset that the tests call in `afterEach` (as P-59 does for caches).

**Applies to:** any BlueStep One component that creates a row on its new-entry surface

### `host.activity.alerts()` answers at most 100 alerts, and the count past 100 is unknown

What looks right: `host.activity.alerts()` is the viewer's alert inbox, so its length is the
number of alerts the viewer has. What happens: the host contract says the answer is the viewer's
current alerts (started, not expired, not answered), at most 100, and it is a plain list with no
total. A user who receives many alerts can pass 100, and a page or badge built on the list's
length then stops at 100 with no sign.

**How to tell.** Read the comment on `alerts` in the downloaded `component-host.d.ts`, and "The
viewer's alerts" in the Docs page *History, alerts and errors* (Building → BlueStep One
components).

What to do: when the answer has exactly 100 alerts, show the count as "100+" and say the list may
be cut. Nothing pushes new alerts and every call reads fresh, so call it again to follow them.

**Applies to:** any BlueStep One component

### An alert of type `auto` cannot be answered by the user who receives it

What looks right: a page that lists the viewer's alerts (`host.activity.alerts()`) can clear any
of them with `host.activity.acknowledgeAlert(id)`. What happens: an alert's `type` sets what the
viewer may do. A `signature` alert takes only status 0 or 100, a `percent` alert moves in tens
from 0 to 100, and an `auto` alert is settled by the system: the viewer cannot answer it, and the
server refuses what the type does not allow. An alert's status is shared by everyone who received
it, so 100 answers it for all of them. `type` is absent when the server does not say it.

**How to tell.** Read the comments on `ApiAlertType` and `acknowledgeAlert` in the downloaded
`component-host.d.ts`, and "The viewer's alerts" in the Docs page *History, alerts and errors*.
On a test org, from a component, read `type` on each alert of `host.activity.alerts()`.

What to do: read each alert's `type` before offering a clear, and offer it only on `signature` and
`percent` alerts. `acknowledgeAlert` resolves to the status the alert holds afterwards, so compare
it with the one asked for before saying it worked.

**Applies to:** any BlueStep One component
