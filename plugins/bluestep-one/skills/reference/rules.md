# Rules

Prefix `R`.

A line that starts "Probe, run by the agent from a tab" is the agent's own check on an org; it is
never a pattern for component code, which reaches data only through its host.

---

### R-9 — Show only the last four digits of a Social Security Number or a similar id, and do not read it where it is not needed

Show only the last four digits, even when the page you are replacing shows all of it. Hiding digits on the screen is not enough: every value a component reads reaches the browser whole. So name the field in a read only on a screen whose viewers need it, and never load the values of many records to match on them in the browser.
**How to tell.** On a test org, open the screen and search the answers in the tab's network panel for the test record's full number: it is there only where the screen needs it, and the screen draws four digits.
**Applies to:** any BlueStep One component

### R-13 — Never put private entry data in a component's placement props, or a secret in a component repo: every signed-in user of the tenant can read both

Since server release 26.09.22.00, custom components, their placements and the placements' anchors
are readable by everyone signed in to the tenant, and the server refuses per-component grants. The
change made components render for staff users. So placement props, their history and the
component's git repo are open to every staff user. What to do: keep private data in form entries,
which keep their own rights, and keep keys in a Secret field or a server store, never in props or
source.
**How to tell.** Probe, run by the agent from a tab (never component code): on a test org, sign in as a plain staff user (not Super) and read a placement over `/gql` with `remoteObjects(ids: ["<placement id>"])`: the `CustomComponentPlacement` answers with its props. So anything put in props or in a component repo is open to every staff user.
**Applies to:** any BlueStep One component

### R-16 — Component code reaches data only through the host; a gap in the host is reported, never worked around with a request to `/gql`

A component never sends its own request to `/gql` and never carries a GraphQL document in its source. The host applies the viewer's rights, reads many fields in one request, tells a field the viewer may not read from an empty one, and brings the offline queue, `expectedVersion` and the conflict prompt; a request of the component's own gives up all of them. Find the call first: the BlueStep Docs section **Building → BlueStep One components** has one recipe per job (reading entries, special field values, finding forms and records, writes, history, alerts and errors), and the downloaded `component-host.d.ts` is what is true on the site. What used to send a screen to `/gql` has a host way: fields outside the summary fields are read by naming them in `fields`; a signature's signer comes with `signers: true`; an option arrives with its id, label and export value. Host keys (`ApiRecordId` and the entry keys) are opaque: a component never builds one by hand, and gets one from an id it holds as text with `host.records.keyFor(id)` or `host.formEntries.keyFor(id)`. When no call fits, run the checklist in the Docs page *Before you report a gap*, look the need up in *Known host gaps*, and report it; until it is closed the component does without the value (it hides the control, or shows the screen without that part). `/gql` from a signed-in tab stays for the agent's own probes and for the tooling that says so, never for a component's source.
**How to tell.** Run `node "${CLAUDE_PLUGIN_ROOT}/tools/direct-gql.mjs" <repo>` from the folder that holds the repos: it names each direct call by file and line, and passes only when each one is gone or waits on a reported gap in a *Direct calls* row (`build/typecheck.md`, *Direct-call check*). And read the host contract in the downloaded `component-host.d.ts`: host keys are opaque, the header says you never construct one, and `keyFor` is the only way in from an id.
**Applies to:** any BlueStep One component

### R-18 — Branch on a refusal's `code`, never on its text: server refusals carry no ids

No refusal names an id. A field is named by its label, an object by its kind ("this Relate Form Entry"), and a batch item by its position; the ids go only to the server log. On release 26.10.13.00, a `PRECONDITION` refusal named the field by its label and gave no id. The texts also change wording between releases. So a component catches the failed host call, asks `host.isRefused(e)`, and decides by `e.code` (`FORBIDDEN`, `NOT_FOUND`, `PRECONDITION`, `DUPLICATE`, `DEPENDENTS_EXIST` and the rest of `ApiErrorCode`; `null` when the server gave none, which is not a licence to match the text). It shows `e.reasons` to the user as they come. A failure that `isRefused` says no to was not decided by the server, and it is not always a request that never arrived: a write set aside for a version clash, and a write the person discarded from the pending-changes indicator, also reject with a plain error. So after a failed write, read the entry again before offering *Try again* (R-54), offer none while the app holds the write after a version clash (P-62), and never resend the same values blind. Two codes never reach a component as a refusal: a version clash (`CONCURRENT_MODIFICATION`) is set aside for the person to decide in the app, and a signed-out request is raised as a session that ended. Never parse a reason for an id or a field name; to know which field was refused, check the values before the write (`host.formEntries.validate`) or send fewer fields.
**How to tell.** Probe, run by the agent from a tab (never component code): on a test org, over `/gql`, send a write refused for each reason (a stale `expectedVersion`, an unknown field key, a form the user may not edit) and read each error: `extensions.code` is `CONCURRENT_MODIFICATION`, `PRECONDITION` or `FORBIDDEN`, and no `message` names an id. In a component, make the same refused writes through the host and read `e.code` after `host.isRefused(e)`.
**Applies to:** any BlueStep One component

### R-54 — A read or save refused for rights gets words saying what to do instead, never a generic *Try again*

A component's error state offers *Try again* for a read or a write that failed, but a `FORBIDDEN` (missing rights) or a signed-out answer (G-265) fails the same way every time, so *Try again* is a button that only fails again. On a rights refusal, show words that say what the viewer can do instead ("You can't add a new contact. Pick one already in the list."), keep only *Close* or *Cancel*, and keep *Try again* for timeouts and network failures. For a version conflict, offer it only when the save used `onConflict: "reject"`, and after reading the entry again; otherwise the app holds the write and asks the person (P-62). Test the error mapping: each refusal kind maps to its words and its buttons.
**Applies to:** any BlueStep One component

### R-55 — The design check lists every control that starts slow work and checks, live, what it shows while it waits and when it fails

The canvas draws still states, and the design check writes one row per thing the canvas draws (`build/design-check.md` step 5), so a pending or failure state is checked only where someone thought to list it. Step 4's fetch wrapper reaches loading and error states *of a screen*, not of each control. This lets a control ship with no sign that a click took. Two examples: a *Try again* with no running state (a click looked lost), and an icon in a table row that opened another entry after a few seconds of lookups with nothing drawn, while the other links in the same row had P-34's opening mark. The audit had a row for the icon's look, one for what the rows open (naming the links but not the icon), and one for pending states (buttons only).
The rule: before the design check's verdicts, list in `design-audit.md` every control that starts slow work: opens another screen (`openEntry`, `openNewEntry`, a lookup before it), reads (a tab, a dialog that loads, a *Try again*, a reread), saves or deletes. Give each one row with two checks, both live: (1) **while it waits**, with the operation held by the fetch wrapper: a visible sign on or beside the control itself (P-34's mark, a loader in the icon's place, the button's working words), clicks held without losing focus (P-70), and a polite status for a screen reader; (2) **when it fails**, with the operation failed: words near the control saying what failed and whether the work in hand is blocked (P-71), and no generic *Try again* on a refusal (R-54). Build the list from the code (every `onClick` that awaits or navigates), not from the canvas, since the canvas does not draw these states. A control with no sign in (1) is a **Fix**, never a **Keep**.
**Applies to:** any BlueStep One component

### R-56 — Put what a component lets an org change in its settings, so Build's AI can change it; write a tool of its own only for what no setting can hold

A BlueStep One component can be changed from Build in Edit mode in two ways. Its **settings** (the props an admin sets on a placed component) are picked up by Build's default AI tool with no code: an admin or the agent can change them in words. A **tool of its own**, registered by the component, covers behavior a setting cannot hold (for example, drag and drop of tiles in a grid). A component converted from Manage only has to reproduce Manage's behavior, so the build tends to give it neither, and then the org cannot change it except in code. So when building a component, put in settings what an org would sensibly change (labels, defaults, which parts show, thresholds, filters), and add a tool of its own only for what does not fit a setting. Aim for both, settings and tools, as the standard. It is a short ask in the build prompt, not a separate piece of work; on a converted component it does not hold up a release. Not yet tried live: Build's default tool changing a setting.
**Applies to:** any BlueStep One component

### A component that writes a Manage form reads the required fields from the form definition and decides each one in writing; it never keeps its own list

Never count on the write to check the form's required fields: an entry stored with one of them empty is refused by every later save in Manage until each is filled. The mechanical gate is in `build/typecheck.md` (*Required-fields check*: read each field's `required` from `host.forms.get` on every load, and check every write, either with the host's `validate` (or the form kit's `useFormValidation` with `validateAll()`) or with a policy with `own` and `exempt` and a coverage test); this is the rule behind it, for what the gate does not read.

- A load that cannot read `required` fails with *Try again*; a save never guesses.
- A required field with no rule that the screen does not draw still refuses the save, and the footer names it ("This form also requires: ..."), so it never slips through.
- `required: true` alone does not say what Manage refuses: fields hidden by default and conditional ones are not asked, and rows made in Manage can hold a required field empty. So each exception is written in the screen's policy and not inferred from the flag or from a walk on one record. A list made from one record where Manage let a field go empty (because the page had nothing to pick there) lets that field, and others marked required, be saved empty on every record.
- The test for each field: does the Manage page that saves this form draw it, visible and editable, in this state? `own` carries that page's condition (read from its grouping and its required rules, not from another org's copy of the page); `exempt` says why the page never asks it (not drawn, read only, filled by a formula or the server).
- A required Yes/No is answered by No: port it as "not null", never as "must be Yes".
- A screen drawn with the form kit gets the plain check from `host.formEntries.validate(def, values, { hidden })`, or from the form kit's `useFormValidation(host.formEntries, …)` with `validateAll()` before the save (`FormRenderer` checks nothing by itself); its policy is the `hidden` list and its own rules.

**How to tell.** Run `node "${CLAUDE_PLUGIN_ROOT}/tools/required.mjs" <repo>` from the folder that holds the repos (from inside a repo it cannot find the sources of the copies): a repo that writes forms and checks no required field fails. Probe, run by the agent from a tab (never component code): on a test org, save an entry from a component with a required field left empty: the screen refuses it and names the field; then create one over `/gql` with the field empty (it saves) and try to save it in Manage (refused).
**Applies to:** any BlueStep One component that writes a Manage form

### Each Manage field type is drawn by one control, with Manage's own words; keep a map of them and give a new type a row before it is built

What looks wrong: the same field type drawn several ways across the components of one workspace (a signature as a checkbox in one, a *Sign* button in another, a bordered button in a third), and one hand-built control copied into several repos. A look change to a control then never reaches every screen at once.
The rule:

- One control per Manage field type: the kit's where the kit has one; a shared file where it has none yet, copied unchanged to every repo (the copies check) and swapped for the kit's when it arrives. Never a second hand-drawn version of a type.
- The words are Manage's own control's, never a screen's invention and never the field's label. For a signature they are the field's `rightLabel`, which Manage prints inside its bordered button: read it from the form definition (`host.forms.get`, `rightLabel` on a signature field), and fall back to a plain default only when the field names none. Where two controls of one type meet with the same words, the field's label goes beside the control.
- Before a screen draws a field type that is not in the map, add its row to the map and build from it. A type the kit does not draw yet is a finding for the kit's owner, sent with the row.

A starting map (change it to what the workspace uses):

| Manage field type | BlueStep One control | words |
|---|---|---|
| Signature, simple | a toggle button (`B6pButton` outline, a box inside; signs on save) | the field's `rightLabel` |
| Signature, secure | no button: the signed text, or "Not signed" (a row write cannot sign it; it needs the signer's passphrase) | none |
| Checkbox | `B6pCheckbox` (whole box and words clickable) | the field's label |
| Multi-select | one checkbox per option, written as an array of ids | the options' labels |
| Single-select, radio | `B6pRadioGroup` | the options' labels |
| Single-select, dropdown | `B6pSelect` | the options' labels |
| Text, number | `B6pInput` | none |
| Memo | `B6pTextarea` | none |
| Date, date and time | `B6pInput type="date"` / `type="datetime-local"`, as the form kit's own date field does: no text box typed as a date, no hidden picker, no calendar button of its own | none |

`B6pCheckbox` draws no refused state and cuts a long label: see "`B6pCheckbox` takes no invalid, required or id, and its label is one truncated line" in `gotchas/host-components-kit.md`. A request for Manage's look on a control is a change to the kit's component, for every form at once, not a hand-built field in one component.
**How to tell.** Probe, run by the agent from a tab (never component code): on a test org, list a form's field types over `/gql` (`__typename`, and `rightLabel` on signature fields), then open two components that draw the same type and compare the control and its words with that read and with Manage's input.
**Applies to:** any BlueStep One component
