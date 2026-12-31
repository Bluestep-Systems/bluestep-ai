---
level: minor
section: Changed
---
- **The BlueStep One reference corrects what was wrong or out of date, and adds checks for a build.**
  Corrected: a version conflict is not proof that a save landed, even when the entry carries the
  viewer's own signature (P-62); a cell the viewer has rights to can still be held by the form's own
  lock or by a filled signature, and `createAccess` says which fields a new entry may have (P-76); a rule
  keyed on a security group goes in a save-time formula, never on `isAdmin`, which is `false` for an organization's own administrators (P-14); a Manage
  report skips the viewer's rights only with `legacyPermissions` on or when it runs as a super user (G-239); components can share code through
  `imports` and `libraries` in `component.json`; a write can fail at once while offline with
  `whenOffline: "reject"`, and a screen can decide a version conflict itself with
  `onConflict: "reject"` (G-91); `openEntry` also takes `returnTo`; a select field names its option
  list and its options carry `sortOrder` (G-259, G-328); going back to the built-in entry screen
  keeps the settings the form owns; `save`, `create` and `submit` return the formulas' messages with
  `warnings: true` (P-76); and the merge-report field check reads all of a form's fields, not the
  first 25. New: how to prove what a save stored (P-30), testing as a staff user (G-193), complete
  form fixtures (G-179), reserved file names on Windows (G-232), running a probe from the open page
  through the local probe server (P-45), what to watch for in a hidden pane, a background tab, and
  scripted typing or clicks (G-202, G-227, G-297, G-225), and more steps in the type, publish, live and design
  checks. If a component follows the old P-62 and shows a conflict as saved, change it: it can hide a
  lost edit. If one decides an action from `isAdmin`, as the old P-14 said, change it too.
