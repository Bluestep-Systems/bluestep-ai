---
level: patch
section: Fixed
---
- **The tab guard no longer holds a change for a card you cannot see.** When the session is also open
  on a phone or tablet through Remote Control (or in VS Code), the guard skips its card and asks
  through Claude Code's own prompt, which reaches every device. Before, a save waited 10 minutes for
  the desktop card and then was refused. At the desktop alone, the card shows as before.
