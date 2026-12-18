# Changelog

## 0.1.8 — 2026-12-18

> **Hooks changed:** Codex users must re-trust the plugin's hook after updating.

### Changed

- **The manifest now carries `author` and no longer carries the generator's `crossTool` flag.**
  The flag moved to the repo's generator config, `tools/gen-cross-tool/cross-tool.json`, so
  `plugin.json` holds only Claude Code's own fields. No effect on installed behaviour; nothing to
  do but update.

### Fixed

- **Codex on Windows: a broken python ahead of a working one no longer blocks every edit.** The Codex guardrail hook now tries every copy of jq, python3, python and node on PATH, not just the first, so a Microsoft Store alias no longer hides a real Python. When none of them can read the call, the message now names each one and says whether it is missing, does not run, or ran but could not read the call.
- **Windows: file paths are read correctly when jq is a native Windows program.** With a `jq.exe` from winget, scoop or choco first on PATH, Git Bash rewrote the `/` in the hook's jq filter into the Git install folder, so a path written with backslashes came out mangled. The hook now turns that rewriting off for every jq call.

## 0.1.7 — 2026-12-10

**No change to phi-guard itself.** The shared generator that builds the Cursor and Codex copies of
every plugin changed for bluestep-tools 0.61.0 (its check of the b6p version the docs name moves
to 1.8.1), and every cross-tool plugin is released with it. phi-guard's hook and its Cursor and
Codex output are the same as in 0.1.6. Nothing to do but update.

## 0.1.6 — 2026-12-08

**No change to phi-guard itself.** The shared generator that builds the Cursor and Codex copies of
every plugin changed for bluestep-tools 0.53.0 (it names a new Claude Code-only hook in the hook
notes it writes), and every cross-tool plugin is released with it. phi-guard's hook and its
Cursor and Codex output are the same as in 0.1.5. Nothing to do but update.

## 0.1.5 — 2026-12-08

> **Hooks changed:** Codex users must re-trust the plugin's hook after updating.

**The hook now runs on Codex for Windows, and it reads Codex's file edits.** Codex starts a hook
command there with PowerShell, which has no `sh` on PATH, so the hook failed with exit 1 on every
tool call and Codex went on without it. The command is now one string for both shells, with a
generated launcher (`hooks/phi-guard-codex.cmd`) that finds Git for Windows' `sh.exe`. Codex sends
an edit as `apply_patch` with the whole patch in one string; the wrapper now splits it per file and
checks each file's added lines, and it no longer needs `jq`. A file edit the wrapper cannot read is
blocked; any other call passes untouched. Nothing changes on Claude Code or Cursor. The detector
is the same. Checked live on Codex only through bluestep-tools' two hooks (same wrapper); this
hook's own block on Codex is covered by the hook tests, not by a live run.

## 0.1.4 — 2026-12-07

**No change to phi-guard itself.** The shared generator that builds the Cursor and Codex copies of
every plugin changed for bluestep-tools 0.52.0 (the gateway MCP's token now comes from `b6p`, and
a new hook is wired on Codex only), and every cross-tool plugin is released with it. phi-guard's
hook and its Cursor and Codex output are the same as in 0.1.3. Nothing to do but update.

## 0.1.3 — 2026-11-17

**No change to phi-guard itself.** The shared generator that builds the Cursor and Codex copies of
every plugin changed for bluestep-tools 0.51.0 (its b6p CLI minimum check moved to 1.0.0), and
every cross-tool plugin is released with it. phi-guard's hook and its Cursor and Codex output are
the same as in 0.1.2. Nothing to do but update.

## 0.1.2 — 2026-11-10

**No change to phi-guard itself.** The shared generator that builds the Cursor and Codex copies of
every plugin changed for bluestep-tools 0.48.0 (it now skips Claude Code's after-tool hook events),
and every cross-tool plugin is released with it. phi-guard's hook and its Cursor and Codex output
are the same as in 0.1.1. Nothing to do but update.

## 0.1.1 — 2026-11-09

**No change to phi-guard itself.** The shared generator that builds the Cursor and Codex copies of
every plugin changed for bluestep-tools 0.46.11, and every cross-tool plugin is released with it.
phi-guard's hook and its Cursor and Codex output are the same as in 0.1.0. Nothing to do but
update.

## 0.1.0 — 2026-11-03

First release. See [README.md](README.md).