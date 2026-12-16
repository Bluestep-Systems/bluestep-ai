---
level: patch
section: Fixed
---
- **Codex on Windows: a broken python ahead of a working one no longer blocks every edit.** The Codex guardrail hook now tries every copy of jq, python3, python and node on PATH, not just the first, so a Microsoft Store alias no longer hides a real Python. When none of them can read the call, the message now names each one and says whether it is missing, does not run, or ran but could not read the call.
