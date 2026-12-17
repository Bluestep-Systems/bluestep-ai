---
level: patch
section: Changed
---
- **`/b6p-setup` lists every `b6p` on the machine before it judges the version.** The npm global folder, a Node version manager's folder and a standalone binary can each hold one, and the agent's shell may find a different copy than the user's terminal; the setup now names each copy's path and version and judges the one first on the user's `PATH`, so it no longer tells a user to update when they already have the current release. Its Claude Code page also says that the desktop app takes plugins and marketplaces from the claude.ai account: change them there, since `claude plugin …` reaches only the terminal Claude Code. New gotcha `windows-powershell-utf8.md`: in Windows PowerShell 5.1, a read-replace-write with `Get-Content` garbles accents and dashes in a UTF-8 file; use the agent's edit tool or an explicit UTF-8 read.
