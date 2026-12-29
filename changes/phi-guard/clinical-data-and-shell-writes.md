---
level: minor
section: Added
---
- **The check finds more kinds of client data, reads shell file writes, and guards every
  project a write lands in.** New kinds: SSNs written `NNN-NN-NNNN`, E.164 phone numbers, phone
  numbers written with single spaces right after a word like "phone" or "call", and, only next to
  their label, a date of birth, a medical record number, a prescription number, a policy id, a
  member or subscriber id near a clinical word, 9 SSN digits and an NPI (check digit verified). A
  label may end a camelCase field name (`patientDob`) or sit in the table cell next to its value.
  A bare date or id never counts, and plain placeholders (`123456`, `0000`) do not either. On
  Claude Code and Codex the hook now also runs on Bash calls and checks the text an `echo`,
  `printf`, heredoc or here-string sends into a file (`>`, `>>`, `&>`, `tee`, a redirected
  `{ }` group, ...), counting a relative target from the folder the command runs in; other shell
  writes (`sed -i`, `cp`, scripts) are left to the git `pre-commit` check, and Cursor checks no
  shell commands. A file's project is now the first B6P project at or above the file's own
  folder, never `$HOME`, so a session started in a subfolder, one started above several projects
  and a write into a sibling project are all guarded. The README lists exactly what is detected
  and what is not, and describes the optional pre-push model review. It is still a pattern check:
  names and addresses in prose are not found.
- **Codex: re-trust the plugin's hooks after updating, and know that the new shell hook fails
  closed.** A second hook is wired (on `Bash`), so Codex asks to trust the hooks again. Like
  every guardrail shell hook it denies a command it cannot check rather than let it through: if
  the plugin's files are missing or damaged, or on Windows Git for Windows is not installed,
  every shell command is denied in every project, and in a B6P project so is every one on a
  machine with no working jq, python or node, until the plugin is repaired (reinstall it) or
  turned off.
