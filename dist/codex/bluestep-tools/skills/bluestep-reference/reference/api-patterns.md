# API Patterns

> This page holds only what the BlueStep Docs do not have yet: the `mergeTag()` option codes beyond what the Docs ran (BlueStep.js (BSJS) → Merge reports, "Edit entries from a merge report", section "The letter codes"), how a wired query's variable is named and the legacy `objects/imports.ts` registration, starting an on-demand formula by name, the browser side of a merge report form, and a few smaller points. Everything else about the `B` API is in the BlueStep Docs: BlueStep.js (BSJS) → The B API ("Read a field's value", "Read, match and copy a choice field", "Commit your writes", "Escape text and encode bytes", "Read the signed-in user") and BlueStep.js (BSJS) → Forms and queries ("Read a query and its records", "Create, find and delete an entry"). An endpoint's request and response are in REST (script). Where this page and the Docs disagree, the Docs win.

## Contents

- [mergeTag() Method](#mergetag-method)
- [Query variables and the legacy registration](#query-variables-and-the-legacy-registration)
- [Starting an on-demand formula by name](#starting-an-on-demand-formula-by-name)
- [Merge Report Client-Side Integration](#merge-report-client-side-integration)
- [Smaller points](#smaller-points)

## mergeTag() Method

`mergeTag()` is available on all Field objects and generates the HTML for form-field components. It is used with the `fieldF` and `bsHorizFieldCol2F` components to produce properly formatted fields with labels, validation images, and inputs.

```typescript
field.mergeTag(options?: string): string
```

### Option codes

| Option Code | Description |
|------------|-------------|
| `""` (empty) | View-only field (read-only display) |
| `"L"` | Label only |
| `"H"` | Hint/tooltip |
| `"F"` | Editable field (input element) |
| `"I"` | Validation image (only when the same field's `"F"` is on the page) |

Codes can be combined in one string to generate multiple tags at once (e.g. `"FI"`, `"LF"`,
`"LFI"`). `"I"` is the field's validation image: combine it (`"FI"`, `"IF"`, `"LFI"`) or take it in a
separate call and place it elsewhere, for example beside a hard-coded label for that field; it still
applies to that field. The one rule: never add a field's `"I"` unless that field's `"F"` is also
somewhere on the page. (As reported 2026-10, not re-run here.)

What `"F"`, `"L"`, `"I"`, `"H"`, `""` and `"LFI"` drew for a text field on a report's own page was
run: BlueStep Docs, BlueStep.js (BSJS) → Merge reports, "Edit entries from a merge report", section
"The letter codes". There `"H"` drew nothing, and a field drew its input only once per page: a
second `"F"` of the same field drew text. Where this page and the Docs disagree, the Docs win.

⚠️ **Option fields render their own table.** Checkbox lists, radio lists and single boolean
checkboxes draw their options inside a `<table>` (one `tr.cOptions` per option). A table is a block,
so the image can't sit beside it: `"FI"` puts it on its own line below the options, `"IF"` on its
own line above, leaving a gap in a compact layout. Select and signature fields draw no table, so the
image sits inline as on text, memo and date fields. On checkbox, radio and boolean fields in a
compact layout, use `"F"`, and when the image is wanted, take `"I"` separately and place it beside
the field's heading or label. (As reported 2026-10, not re-run here.)

```typescript
const input    = field.mergeTag("F");   // editable field
const label    = field.mergeTag("L");   // label
const hint     = field.mergeTag("H");   // hint
const viewOnly = field.mergeTag("");    // view-only
const complete = field.mergeTag("LFI"); // label + field + validation image
```

### Using with `fieldF` / `bsHorizFieldCol2F`

```typescript
// Import the library by its full address, not by the short name: BlueStep Docs, Merge reports,
// "Use the component library", section "Import it by its full address".
import { fieldF, bsHorizFormCol2F, bsHorizFieldCol2F } from 'https://files.bluestep.net/script/<library id>/static/genericComponents.js';

const firstNameField = record.forms.userInfo.fields.firstName;

// Separate calls
const fieldHtml = fieldF({
  label: firstNameField.mergeTag("L"),
  validationImg: firstNameField.mergeTag("I"),
  field: firstNameField.mergeTag("F")
});

// More efficient: generate field + validation together with "FI".
// Pick one of the two: a field draws its input once per page, a second "F" draws text.
const fieldHtml2 = fieldF({
  label: firstNameField.mergeTag("L"),
  validationImg: '',
  field: firstNameField.mergeTag("FI")
});
```

Best practices: always use `mergeTag()` with `fieldF`/`bsHorizFieldCol2F` (they integrate with BlueStep's validation system); combine codes (`"FI"`/`"IF"`) unless the image belongs somewhere else (option fields, above); never use a field's `"I"` without that field's `"F"` on the page.

## Query variables and the legacy registration

A query in the script's import settings is a **bare top-level variable** in `app.ts`, named with the name given when the query was wired, not the query's Fixed Id, and walked directly, with no `.query()` call (how to read it, write through it and run a query by hand: BlueStep Docs, BlueStep.js (BSJS) → Forms and queries, "Read a query and its records"):

```typescript
// app.ts — the query is a top-level variable (configured on the platform, generated into declarations)
const unit = topLevelUnit[0];
const unitName = unit.forms.unitInformation.fields.unitName.opt().orElse('');
topLevelUnit.forEach((record: Record_topLevelUnit) => { /* ... */ });
```

How a component gets its FID name in the first place: [fid-alternate-identifier](fid-alternate-identifier.md).

<details>
<summary>Legacy: <code>objects/imports.ts</code> registration (older modules only)</summary>

Older modules registered queries by hand in `objects/imports.ts` with `.require()`, which produced the same bare top-level variable and selected fields / writable context in code. **This file is not updated on pull and is not hand-written in current modules** — the platform form-import config replaces it. You may still encounter it:

```typescript
// objects/imports.ts (legacy)
{
  const forms = B.queries.byFID['topLevelUnit'].require().forms;
  forms.byFID['unitInformation'].require({fields: ['unitName']});
  // writable was an option INSIDE require(), never a chained .writable():
  forms.byFID['tasks'].mefReports.allEntries.require({fields: ['title','status'], writable: true});
}
```

</details>

Cross-record writes need the target form set writable in the import settings on the platform; legacy modules declared `writable: true` in `objects/imports.ts`. In current code `byFID['...']` is for a query run by hand, never for reading a form or a field.

## Starting an on-demand formula by name

**The named `runFormula("name")` is the OnDemand trigger.** In RelateScript, `runFormula("name")` / `System.runFormula("name")` dispatches the named OnDemand formula to the task pod, detached from the current save transaction — it does not run the target inline within the save, so the caller needs no async handling. (Distinct from RelateScript's **no-arg** `runFormula()`, which synchronously computes a field formula's own value and dispatches nothing; BsJs declares no no-arg form.) Execution characteristics (task pod, ~5 s scheduler-queue delay) and the BsJs payload-carrying `FormulaScheduler` builder (`<formEntry>.runFormula(fid).message(…).start()`, inside try/catch, checking the string `start()` returns) are in [bsjs-development.md](../bsjs-development.md) → "OnDemand / Field Formula". How the target formula acquires the name that resolves it: [fid-alternate-identifier](fid-alternate-identifier.md).

## Merge Report Client-Side Integration

### Intercepting the save — wrap `window.submitForm`

BlueStep's save button is `<a href="javascript:submitForm('Relate','commit')">`, which calls `submitForm()` → `form.submit()`. **`form.submit()` does NOT fire `addEventListener('submit', ...)`.** Wrap `window.submitForm` to intercept the save:

```javascript
var _orig = window.submitForm;
window.submitForm = function() {
  // your logic here
  if (_orig) return _orig.apply(this, arguments);
};
```

### Disable widget inputs before the POST

If a merge report renders inputs with `name` attributes, BlueStep tries to save them as form fields and any unknown `name` causes "There was a problem storing the data." Disable widget inputs inside the override before calling through:

```javascript
var _orig = window.submitForm;
window.submitForm = function() {
  document.querySelectorAll('input[name^="tt-"], input[data-target-id], textarea[data-target-id]')
    .forEach(function(el) { el.disabled = true; });
  if (_orig) return _orig.apply(this, arguments);
};
```

The BlueStep Docs give the other fix for the same cause, and the one to prefer: give your own controls no `name` (BlueStep.js (BSJS) → Merge reports, "Merge reports in a form", which also has the `submitForm` wrapper that writes a widget's JSON into a memo field).

### Script timing — native fields below the widget

A merge report's `<script>` is injected mid-page. Native BlueStep fields that render **after** the widget are not yet in the DOM when the script runs — defer those with `DOMContentLoaded`. Fields rendered **before** the script (inside the widget's own HTML) are accessible immediately.

```javascript
document.addEventListener('DOMContentLoaded', function() {
  // Set a CSS class on the field first (here "widgetStateJson"; it can differ from the
  // formula id). The platform puts "widgetStateJsonLabel" on its label, which is drawn even
  // when the field is read-only for the viewer; the input is not. See the BlueStep Docs, BlueStep.js
  // (BSJS) → Client code on forms, "Fields the platform draws".
  var label = document.querySelector('.widgetStateJsonLabel');
  if (label) label.closest('tr').style.display = 'none';
});
```

(For passing per-row server data without a `DOMContentLoaded` race, see the queue/lazy-init pattern in [code-patterns](code-patterns.md).)

## Smaller points

- **`dateVal` on a date field.** The declarations give `DateField.dateVal(value, zoneId?)`, which takes a `B.time.LocalDate`, a `B.time.Instant` or millis (not run here):

  ```typescript
  entry.fields.dueDate.dateVal(B.time.LocalDate.parse('2025-04-01'));
  ```

  The other ways to write a date or a date-time field are in the BlueStep Docs, BlueStep.js (BSJS) → Dates, times and ids.
- **There is no `B.request` or `B.response`.** An endpoint reads `B.net.request` and answers through `B.net.response` (BlueStep Docs, REST (script)).
- **`user.credential()` is not the login.** The login is `user.userName()`. `user.credential()` is the professional suffix, usually empty, so an allowlist checked against it refuses everyone (reported 2026-09 from production, not re-run here; see [conventions/public-facing-api.md](../conventions/public-facing-api.md)).
- For broader TypeScript guidance, see the [BsJs development overview](../bsjs-development.md).
