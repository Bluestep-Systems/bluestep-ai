---
level: patch
section: Changed
---
- **The `crossTool` flag is removed from the manifest.** It moved to the repo's generator config,
  `tools/gen-cross-tool/cross-tool.json`, so `plugin.json` holds only Claude Code's own fields. No
  effect on installed behaviour; nothing to do but update.
