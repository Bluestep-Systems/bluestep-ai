---
level: minor
section: Added
---
- **The check finds more kinds of client data, reads plain shell file writes, and guards a
  session started in a subfolder.** Codex users must re-trust the plugin's hooks after updating
  (a second hook is wired). New kinds: phone numbers written with single spaces, SSNs written
  `NNN-NN-NNNN`, and, only next to their label, a date of birth, a medical record number, a
  prescription number, a member / subscriber / policy id, 9 SSN digits and an NPI (check digit
  verified). A bare date or id never counts, and plain placeholders (`123456`, `0000`) do not
  either. On Claude Code and Codex the hook now also runs on Bash calls and checks the text a
  heredoc, `echo` or `printf` sends into a file with `>`, `>>` or `tee`; other shell writes
  (`sed -i`, `cp`, scripts) are left to the git `pre-commit` check, and Cursor checks no shell
  commands. A file's project is now the first B6P project at or above the file's own folder,
  never `$HOME`, so a session started in a subfolder, one started above several projects and a
  write into a sibling project are all guarded. The README lists exactly what is detected and
  what is not, and describes the optional pre-push model review. It is still a pattern check:
  names and addresses in prose are not found.
