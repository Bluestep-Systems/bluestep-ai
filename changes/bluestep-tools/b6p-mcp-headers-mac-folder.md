---
level: patch
section: Fixed
---
- **The gateway finds `b6p` where the Mac setup installs it.** An app opened from the Dock does not read the shell
  profile, so the gateway's header helper now also looks in `~/.bluestep/bin`.
