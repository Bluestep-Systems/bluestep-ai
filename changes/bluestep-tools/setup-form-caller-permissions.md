---
level: patch
section: Changed
---
- **The agent knows why a setting quietly reads as off for regular users.** A script that runs as its caller reads a
  settings form as blank, with no error, when the caller has no right on the form; a grant on the field alone does not
  help. `reference/script-permission-checks.md` now has the agent check first whether the script checks its caller at all
  (`legacyPermissions`, and `runAsSuper` on an endpoint), and only then the form's permissions. It names `elevations` (the
  script setting that opens one field, for callers who can already read the form), and keeps the choice of fix with you:
  the agent does not open a settings form to all staff by default. The runs behind it are in the BlueStep Docs, "What a
  script's caller may see".
