---
description: "In Windows PowerShell 5.1, Get-Content (also -Raw) reads a UTF-8 file with no BOM as ANSI; writing that text back turns every accent and dash into mojibake, silently. Change files with the agent's edit tool, or read with [System.IO.File]::ReadAllText and UTF-8"
---

# Get-Content breaks UTF-8 files in Windows PowerShell 5.1

## Symptom

An agent on Windows changes a file through PowerShell: it reads it, replaces a line and writes it
back. Afterwards every `—`, `é` or `ñ` in the file reads as `â€”`, `Ã©` or `Ã±`. Nothing failed,
and a gitignored file (a spec, local notes) cannot be restored from git.

## Cause

Windows PowerShell 5.1, the one Windows ships, reads a UTF-8 file that has no byte-order mark as
the system's ANSI code page, with `Get-Content` and with `Get-Content -Raw`. Writing that text back
as UTF-8 encodes the misread characters a second time. PowerShell 7 reads UTF-8 by default and does
not do this.

Console output alone is not damage: `Get-Content` showing `â€”` on screen only means the read was
wrong; the file is intact until something writes it back.

## What to do

- Change files with the agent's own edit or write tool, not a PowerShell read-replace-write.
- When it must be PowerShell, read and write with an explicit encoding:
  `$utf8 = New-Object System.Text.UTF8Encoding($false)`,
  `[System.IO.File]::ReadAllText($path, $utf8)` and `[System.IO.File]::WriteAllText($path, $text, $utf8)`.
- To undo one round of damage: `$utf8.GetString([System.Text.Encoding]::Default.GetBytes($text))`,
  then check that no `Ã` or `â€` is left before writing.
