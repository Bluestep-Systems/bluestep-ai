---
level: patch
section: Fixed
---
- **How to give a merge report the current entry of its Primary Form.** `current-record-bindings.md` now says what to do
  after the Primary Form is set: add the form by its own id with `script_forms`, once the report has the record type (and
  the category, when the form belongs only to one), and without `writable: true`, which a merge report refuses with a
  plain server error. It also says how to check the result, that adding the form on the setup page is the way out
  when it is still missing, and to ask before changing the record types or categories of a report already in use: that can
  hide the report on some records and drop forms it already has.
