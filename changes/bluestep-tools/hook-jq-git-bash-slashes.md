---
level: patch
section: Fixed
---
- **Windows: the edit guardrail blocks `declarations\` and `draft\.git\` again when jq is a native Windows program.** With a `jq.exe` from winget, scoop or choco first on PATH, Git Bash rewrote the `/` in the hook's jq filter into the Git install folder, so a path written with backslashes never matched and the edit went through. Edits to `B.d.ts`, `scriptlibrary.d.ts`, `Globals.d.ts` and `.b6p-build.json` were still blocked. The hooks now turn that rewriting off for every jq call. Machines without jq, or with the jq that ships in MSYS2, were not affected.
