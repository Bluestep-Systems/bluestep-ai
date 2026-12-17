---
level: patch
section: Fixed
---
- **Windows: file paths are read correctly when jq is a native Windows program.** With a `jq.exe` from winget, scoop or choco first on PATH, Git Bash rewrote the `/` in the hook's jq filter into the Git install folder, so a path written with backslashes came out mangled. The hook now turns that rewriting off for every jq call.
