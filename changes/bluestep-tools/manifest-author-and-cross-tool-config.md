---
level: patch
section: Changed
---
- **The manifest now carries `author` and no longer carries the generator's `crossTool` flag.**
  The flag moved to the repo's generator config, `tools/gen-cross-tool/cross-tool.json`, so
  `plugin.json` holds only Claude Code's own fields and `claude plugin validate --strict` passes.
  No effect on installed behaviour; nothing to do but update.
