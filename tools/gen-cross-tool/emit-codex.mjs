// tools/gen-cross-tool/emit-codex.mjs — Codex emitter (content: task 10,
// hooks/MCP/agents wiring: task 11).
//
// Emits, for every crossTool: true plugin plugins/<name>/ (crossToolPlugins()
// in lib.mjs; crossTool: false plugins are skipped and left out of the
// marketplace):
//   dist/codex/GENERATED.md                          (do-not-edit note, once)
//   dist/codex/<name>/.codex-plugin/plugin.json      (name + version +
//       description mirrored from plugins/<name>/.claude-plugin/plugin.json —
//       and nothing else from it: crossTool is NOT copied (a Claude-side generator flag);
//       skills/hooks/mcpServers path fields, each only when that surface is
//       present — Codex path fields must be relative and ./-prefixed)
//   dist/codex/<name>/skills/**    (same two transforms as Cursor:
//       allowed-tools stripped from SKILL.md frontmatter, ${CLAUDE_PLUGIN_ROOT}
//       refs rewritten relative — both from lib.mjs, shared, never forked)
//   dist/codex/<name>/hooks/shared/*.sh   (byte-identical copies of
//       plugins/<name>/hooks/*.sh — the guardrail logic lives ONCE there,
//       never forked)
//   dist/codex/<name>/hooks/*-codex.sh    (generated POSIX-sh wrappers:
//       stdin passes through unchanged — Codex's hook stdin is Claude-identical
//       (LIVE, X3) — and the shared script's exit 2 + stderr becomes the pure
//       hookSpecificOutput deny JSON, the only live-proven block on Codex)
//   dist/codex/<name>/hooks/hooks.json    (Claude-compatible schema:
//       PreToolUse groups; commands resolve the wrapper via $PLUGIN_ROOT)
//   dist/codex/<name>/hooks/README.md     (wiring, derived from the plugin's
//       own hooks.json + the trust gate + the best-effort apply_patch mapping)
//   dist/codex/<name>/.mcp.json           (the plugin's servers in the shape
//       Codex authenticates with: http_headers_helper running the plugin's
//       b6p launcher by absolute path in the install cache for a server whose
//       source uses it, else the native bearer_token_env_var instead of an
//       Authorization header — proven live in X4)
//   dist/codex/<name>/mcp/*                (byte-identical copies of the
//       launchers that helper runs)
//   dist/codex/<name>/agents/*.toml       (the plugin's subagents as Codex
//       TOML — PAYLOAD, not a registered surface; see below)
//   dist/codex/<name>/agents/README.md    (how to install that payload)
//   .agents/plugins/marketplace.json       (root marketplace, Codex's
//       documented location; one local entry per emitted plugin, sorted, with
//       a nested ./dist path — the shape proven live in the task-1 prove-out,
//       X1 + G1)
//
// Optional surfaces (design §2 surface table): a plugin without
// skills/*/SKILL.md, agents/*.md, hooks/hooks.json or .mcp.json gets no
// output for that surface (no agents → no TOML and no agents README) and no
// manifest field for it, and the matching check() gates are skipped for it.
//
// Agents are PAYLOAD, never a manifest field: plugin-bundled subagents are not
// operational on Codex at all (prove-out X5 — the files land in the plugin
// cache but nothing registers), so the emitted TOML files ship as payload
// the /b6p-setup Codex enablement reference tells the user to copy into
// ~/.codex/agents/ (or the project's .codex/agents/). Two consequences the emitter honors:
// agent names lose their hyphens (Codex accepts lowercase letters, digits and
// underscores only — X5), and a ${CLAUDE_PLUGIN_ROOT} reference in an agent
// body cannot become a relative path (the installed file no longer sits inside
// the plugin), so those degrade to prose naming the plugin-relative path.
//
// Hook rules, all locked by the X3 failure ladder (see prove-out.md):
//   * hook commands run with the SESSION cwd → scripts are located via the
//     PLUGIN_ROOT env var Codex sets for plugin hooks (CLAUDE_PLUGIN_ROOT is
//     its compat alias), never a manifest-relative path;
//   * exit codes are NOT a reliable deny (the Windows harness collapses them to
//     0/1; a nonzero exit just makes Codex "fail open"), so the wrappers
//     translate the shared script's exit 2 into the pure hookSpecificOutput
//     deny JSON with exit 0 — and emit NOTHING else on stdout, because any
//     extra output marks the hook run as failed;
//   * the command is run by a POSIX shell on macOS/Linux and by PowerShell on
//     Windows, so it is one string for both and Windows goes through a
//     generated .cmd launcher that finds Git's sh.exe (codexHookCommand);
//   * Codex goes on with the call when a hook errors, so the wrappers turn
//     their own problems into a deny: the shell wrapper (token-guard) on every
//     call, an edit wrapper on a file edit (any other call passes untouched);
//   * hook definitions are trust-gated per release (hooks/README.md says so).
//
// Relative-path safety (prove-out X2/X1): Codex installs a plugin into a
// versioned cache (~/.codex/plugins/cache/<market>/<plugin>/<version>/) with
// the plugin structure preserved, and reads bundled skill resources on demand
// from there — so paths relative to the containing file hold at runtime.
//
// Description budget (design: "Codex description budget", prove-out X6): Codex
// spends a bounded slice of the context window on the skill catalog (~8k chars
// / ~2%). The catalog entry is plugin-prefixed ("<plugin>:<skill-name>", the
// one data point banked in X6) plus the skill's description, so this emitter
// sums that cost per plugin and across all emitted plugins (the catalog is
// shared by everything installed) and WARNS when the total climbs near the
// cap. It never fails the build: the real cap is the tool's, we only have an
// estimate, and a warning that blocks a release on an estimate would be worse
// than a truncated catalog we can see in the task-14 smoke test.

import { existsSync, readFileSync, statSync } from 'node:fs';
import { join } from 'node:path';
import {
  contentText,
  crossToolPlugins,
  expandBraces,
  parseFrontmatter,
  rewriteRefs,
  stripFrontmatter,
  transformFrontmatter,
  walkSorted,
} from './lib.mjs';

const LABEL = 'emit-codex';
const OUT_ROOT = 'dist/codex';
const outPluginDir = (plugin) => `${OUT_ROOT}/${plugin.name}`;
const MARKETPLACE = '.agents/plugins/marketplace.json';

// Which optional surfaces a plugin carries (design §2 surface table) —
// decided by presence, used by emit() and by every check() gate.
function surfacesOf(tree) {
  const has = (pred) => tree.files.some((f) => pred(f.rel));
  return {
    skills: has((rel) => /^skills\/[^/]+\/SKILL\.md$/.test(rel)),
    agents: has((rel) => /^agents\/[^/]+\.md$/.test(rel)),
    hooks: has((rel) => rel === 'hooks/hooks.json'),
    mcp: has((rel) => rel === '.mcp.json'),
  };
}

// Manifest path fields Codex reads (docs, re-confirmed in the prove-out's
// "Confirmed from docs" section), each with the surface that earns it and its
// one expected value. Used by emit() to build the manifest and by check() to
// assert a field is there exactly when its surface is, ./-prefixed, and
// pointing at emitted files.
const MANIFEST_PATH_FIELDS = [
  ['skills', 'skills', './skills/'],
  ['hooks', 'hooks', './hooks/hooks.json'],
  ['mcpServers', 'mcp', './.mcp.json'],
];

// Frontmatter keys this emitter understands. Unknown keys pass through (Codex
// tolerates unknown frontmatter — LIVE, prove-out X2) but get a warning, so a
// new Claude Code field receives a deliberate mapping decision.
// `compatibility` (Agent Skills spec, optional, advisory environment needs)
// passes through as-is.
const KNOWN_SKILL_FM = new Set(['name', 'description', 'allowed-tools', 'compatibility']);

// Agent frontmatter keys this emitter understands. `tools`/`model` are dropped
// (the Codex TOML carries name/description/developer_instructions only);
// anything else warns so a new field gets a deliberate mapping decision.
const KNOWN_AGENT_FM = new Set(['name', 'description', 'tools', 'model']);

// Soft budget: warn well under the ~8k-char catalog allowance so there is room
// to add a skill before anything truncates.
const BUDGET_CAP = 8000;
const BUDGET_WARN = 7000;

const GENERATED_MD = `# Generated tree — do not edit

Everything under \`dist/codex/\` is generated from \`plugins/**\` by
\`tools/gen-cross-tool\` (the Codex emitter). Never hand-edit these files:
the generator wipes and rewrites this whole tree on every run, so edits here
are lost — edit the source under \`plugins/<name>/\` instead and regenerate with:

    npm run gen
`;

// Map a plugin-root-relative target to its path inside the emitted Codex
// plugin dir. Throws on anything without a mapping (fail loudly). Targets are
// validated against the source tree by rewriteRefs, so a ref to a surface
// the plugin does not carry fails there.
function mapTarget(ref, where) {
  if (ref === '') return ''; // the plugin root itself
  if (ref === '.claude-plugin/plugin.json') return '.codex-plugin/plugin.json';
  if (ref === '.mcp.json') return '.mcp.json';
  if (ref === 'hooks/hooks.json') return 'hooks/hooks.json'; // the Codex-schema re-emit
  if (/^hooks\/[A-Za-z0-9_.-]+\.sh$/.test(ref)) return `hooks/shared/${ref.slice('hooks/'.length)}`;
  if (ref.startsWith('skills/')) return ref;
  throw new Error(`emit-codex: ${where}: no Codex mapping for \${CLAUDE_PLUGIN_ROOT}/${ref} — refusing to emit (agents are not bundleable on Codex, prove-out X5, so nothing may point at them as a plugin path)`);
}

// ---------- agents → TOML (task 11) ----------

// Codex agent names accept lowercase letters, digits and underscores only —
// hyphens are rejected outright (prove-out X5), so every name loses them.
function codexAgentName(sourceName, where) {
  const name = String(sourceName).replaceAll('-', '_');
  if (!/^[a-z0-9_]+$/.test(name)) {
    throw new Error(`emit-codex: ${where}: agent name "${sourceName}" has no Codex-legal form (lowercase letters, digits and underscores only — prove-out X5)`);
  }
  return name;
}

// TOML single-line basic string.
function tomlBasic(value) {
  const escaped = String(value)
    .replaceAll('\\', '\\\\')
    .replaceAll('"', '\\"')
    .replaceAll('\t', '\\t')
    .replaceAll('\r', '\\r')
    .replaceAll('\n', '\\n');
  return `"${escaped}"`;
}

// TOML multi-line string for a markdown body. Prefers the LITERAL form
// (''' … ''') so the markdown survives byte-for-byte with zero escaping —
// nothing mangles the backslashes and backticks in the code samples. Falls
// back to the BASIC form (""" … """) when the body itself contains the literal
// delimiter, escaping backslashes and the embedded triple quotes. Both forms
// force a trailing newline, so the body can never sit against the closing
// delimiter (which would make the quote run ambiguous).
function tomlMultiline(body) {
  const text = body.endsWith('\n') ? body : `${body}\n`;
  if (!text.includes("'''")) return `'''\n${text}'''`;
  const escaped = text.replaceAll('\\', '\\\\').replaceAll('"""', '\\"\\"\\"');
  return `"""\n${escaped}"""`;
}

// Minimal structural TOML reader for check(): enough to prove the emitted agent
// files are well-formed at the level we emit them (top-level `key = value`
// only, values either a single-line string or a triple-quoted block). Returns
// { key: rawValue }, or throws on an unbalanced block / unexpected line. Not a
// general TOML parser and not meant to be one — it exists so a malformed agent
// file fails `npm run gen:check` instead of Codex.
function parseSimpleToml(text) {
  const data = {};
  const lines = text.split('\n');
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    if (line.trim() === '' || line.trimStart().startsWith('#')) continue;
    const m = line.match(/^([A-Za-z0-9_-]+)\s*=\s*(.*)$/);
    if (!m) throw new Error(`line ${i + 1}: not a "key = value" line: ${line.slice(0, 60)}`);
    const [, key, rest] = m;
    const fence = rest.startsWith("'''") ? "'''" : rest.startsWith('"""') ? '"""' : null;
    if (!fence) {
      if (!/^(".*"|'.*')$/.test(rest.trim())) throw new Error(`line ${i + 1}: value of "${key}" is not a quoted single-line string`);
      data[key] = rest.trim().slice(1, -1);
      continue;
    }
    if (rest.trim() !== fence) throw new Error(`line ${i + 1}: "${key}" must open its ${fence} block with nothing after the delimiter`);
    const collected = [];
    let closed = false;
    for (i += 1; i < lines.length; i++) {
      if (lines[i].startsWith(fence)) {
        if (lines[i].trim() !== fence) throw new Error(`line ${i + 1}: trailing content after the closing ${fence}`);
        closed = true;
        break;
      }
      collected.push(lines[i]);
    }
    if (!closed) throw new Error(`"${key}": unterminated ${fence} block`);
    data[key] = `${collected.join('\n')}\n`;
  }
  return data;
}

// Same reference shape lib.mjs scans for, plus the optional code-span
// backticks glued to either side — the whole span becomes prose, so both
// backticks have to be consumed.
const AGENT_REF = /(`?)\$\{CLAUDE_PLUGIN_ROOT\}(\\?")?((?:\/[A-Za-z0-9_.{},-]+)*\/?)(`?)/g;

// Rewrite ${CLAUDE_PLUGIN_ROOT} references in an AGENT BODY. Unlike skills,
// agents do not stay inside the plugin on Codex: the user copies them into
// ~/.codex/agents/ or the project's .codex/agents/ (prove-out X5), so a path relative to
// the emitted file would point nowhere at runtime. Documented degradation: the
// reference becomes prose that names the plugin-relative path and the plugin
// it is bundled with. Anything unmappable still fails the run loudly — the
// no-silent-passthrough rule holds for prose too.
// `lineOffset` is how many source lines were dropped ahead of `text` (the
// frontmatter block), so an error points at the line the author has to fix.
function rewriteAgentRefs(text, sourceRel, treeRoot, pluginName, lineOffset = 0) {
  const lines = text.split('\n');
  for (let i = 0; i < lines.length; i++) {
    const where = `${sourceRel}:${lineOffset + i + 1}`;
    let result = '';
    let last = 0;
    for (const m of lines[i].matchAll(AGENT_REF)) {
      if (m[2]) {
        throw new Error(`emit-codex: ${where}: quoted hooks.json-style \${CLAUDE_PLUGIN_ROOT} ref in an agent body — no prose mapping (hooks.json is re-emitted per tool)`);
      }
      if ((m[1] === '`') !== (m[4] === '`')) {
        throw new Error(`emit-codex: ${where}: unbalanced code span around a \${CLAUDE_PLUGIN_ROOT} reference — refusing to guess where the prose replacement ends`);
      }
      const punct = m[3].match(/[.,;:]+$/)?.[0] ?? '';
      const shown = m[3].slice(0, m[3].length - punct.length).replace(/^\//, '');
      const ref = shown.replace(/\/$/, '');
      if (ref === '') {
        throw new Error(`emit-codex: ${where}: \${CLAUDE_PLUGIN_ROOT} used as the plugin root itself in an agent body — no prose mapping (name a concrete file or folder)`);
      }
      const alternatives = expandBraces(ref);
      let dirs = 0;
      for (const expanded of alternatives) {
        if (expanded.split('/').includes('..')) {
          throw new Error(`emit-codex: ${where}: \${CLAUDE_PLUGIN_ROOT} reference escapes the plugin tree: ${expanded}`);
        }
        const abs = join(treeRoot, ...expanded.split('/'));
        if (!existsSync(abs)) {
          throw new Error(`emit-codex: ${where}: \${CLAUDE_PLUGIN_ROOT}/${expanded} does not exist — refusing to emit (no silent passthrough)`);
        }
        if (statSync(abs).isDirectory()) dirs++;
      }
      if (dirs !== 0 && dirs !== alternatives.length) {
        throw new Error(`emit-codex: ${where}: \${CLAUDE_PLUGIN_ROOT}/${ref} mixes files and directories — refusing to pick a noun for the prose replacement`);
      }
      const plural = alternatives.length > 1;
      const noun = dirs ? (plural ? 'directories' : 'directory') : (plural ? 'files' : 'file');
      result += `${lines[i].slice(last, m.index)}the \`${shown}\` ${noun} bundled with the ${pluginName} plugin${punct}`;
      last = m.index + m[0].length;
    }
    if (last === 0) continue;
    lines[i] = result + lines[i].slice(last);
  }
  return lines.join('\n');
}

// Convert one plugins/<name>/agents/*.md into a Codex agent TOML file.
// `renames` maps every source agent name to its Codex name, so prose that
// addresses another agent uses the name Codex actually answers to (prove-out
// X5: per-tool prose must use the per-tool name).
function agentToml(plugin, f, renames) {
  const label = `${plugin.dir}/${f.rel}`;
  const fm = parseFrontmatter(f.text);
  if (!fm) throw new Error(`emit-codex: ${label}: missing YAML frontmatter — cannot build the agent TOML`);
  for (const key of Object.keys(fm.data)) {
    if (!KNOWN_AGENT_FM.has(key)) {
      console.warn(`emit-codex: ${label}: unknown agent frontmatter key "${key}" dropped from the Codex TOML — give it a deliberate mapping`);
    }
  }
  const sourceName = fm.data.name;
  if (!sourceName) throw new Error(`emit-codex: ${label}: frontmatter has no "name"`);
  if (!fm.data.description) throw new Error(`emit-codex: ${label}: frontmatter has no "description"`);
  const name = codexAgentName(sourceName, label);

  let description = fm.data.description;
  const stripped = stripFrontmatter(f.text);
  const blankLines = stripped.match(/^\n*/)[0].length;
  let body = rewriteAgentRefs(stripped.slice(blankLines), label, plugin.tree.root, plugin.name, fm.endLine + blankLines);
  if (!body.trim()) throw new Error(`emit-codex: ${label}: empty body — nothing to put in developer_instructions`);
  for (const [from, to] of renames) {
    const re = new RegExp(`(?<![\\w/-])${from}(?![\\w-])`, 'g');
    description = description.replace(re, to);
    body = body.replace(re, to);
  }

  return `# Generated by tools/gen-cross-tool (emit-codex) — do not edit; see
# ../../GENERATED.md. Source: ${plugin.dir}/agents/${f.rel.slice('agents/'.length)}
#
# PAYLOAD, not a plugin surface: Codex does not load agents from plugins
# (prove-out X5 — bundled agent files are cached but never registered), so this
# file has to be copied into .codex/agents/. See README.md next to it.
name = ${tomlBasic(name)}
description = ${tomlBasic(description)}
developer_instructions = ${tomlMultiline(body)}
`;
}

const agentsReadme = (plugin) => `# Codex subagents — generated payload, do not edit

Generated by \`tools/gen-cross-tool\` from \`${plugin.dir}/agents/*.md\` (see
\`../../GENERATED.md\`); regenerate with \`npm run gen\`.

## Codex does not load agents from plugins

Installing this plugin does **not** give you these subagents. The task-1
prove-out (X5) confirmed it live: bundled agent files are copied into the
plugin cache and then **nothing registers** — no agent, no tool, no slash
entry, and nothing lands in \`~/.codex/agents/\` or the workspace
\`.codex/agents/\`. The plugin manifest has no \`agents\` field for the same
reason.

So these \`.toml\` files are **payload**: to use them, copy them into

- the project's \`.codex/agents/\` (per project), or
- \`~/.codex/agents/\` (all your projects).

Copy them yourself — \`/b6p-setup\` step 1 (its Codex enablement reference)
gives you the exact command when it runs on Codex. The skill hands the copy
over rather than running it: \`~/.codex/agents/\` is outside the project.

## What the generator changed

- **Names lost their hyphens.** Codex accepts lowercase letters, digits and
  underscores only, so \`b6p-task-implementer\` becomes
  \`b6p_task_implementer\` (and so on). Prose inside the instructions was
  updated to match, since that is the name Codex answers to.
- **The markdown body became \`developer_instructions\`**; the Claude Code
  \`tools:\`/\`model:\` frontmatter was dropped (Codex has no equivalent
  fields here).
- **Plugin-path references became prose.** An instruction that pointed at a
  path inside the plugin now reads "the \`skills/…\` file bundled with the
  ${plugin.name} plugin", because once the agent file sits in
  \`.codex/agents/\` it is no longer inside the plugin and no relative path
  would resolve. The agent has to find that file inside the installed plugin
  (\`~/.codex/plugins/cache/<marketplace>/${plugin.name}/<version>/\`) — the
  same bundled reference tree the skills read.
`;

// Per-skill catalog cost for one plugin: the plugin-prefixed name Codex shows
// plus the description text. Reads the frontmatter of the EMITTED SKILL.md so
// the numbers describe what Codex actually ingests.
function budgetEntries(plugin, files) {
  const prefix = `${outPluginDir(plugin)}/skills/`;
  const entries = [];
  for (const [rel, content] of Object.entries(files)) {
    if (!rel.startsWith(prefix)) continue;
    const parts = rel.slice(prefix.length).split('/');
    if (parts.length !== 2 || parts[1] !== 'SKILL.md') continue;
    const fm = parseFrontmatter(contentText(content));
    const name = fm?.data.name || parts[0];
    const description = fm?.data.description ?? '';
    entries.push({
      plugin: plugin.name,
      skill: parts[0],
      description,
      cost: `${plugin.name}:${name}`.length + description.length,
    });
  }
  return entries.sort((a, b) => (a.skill < b.skill ? -1 : a.skill > b.skill ? 1 : 0));
}

// Report the catalog cost: one info line per plugin and one for the total
// (the catalog is shared by every installed plugin), plus a WARNING (never a
// failure) with the worst offenders when the total nears the cap.
function reportBudget(perPlugin) {
  const sum = (entries) => entries.reduce((n, e) => n + e.cost, 0);
  for (const { plugin, entries } of perPlugin) {
    console.log(`emit-codex: skill description budget: ${plugin.name}: ${sum(entries)} chars across ${entries.length} skills.`);
  }
  const all = perPlugin.flatMap((p) => p.entries);
  const total = sum(all);
  console.log(`emit-codex: skill description budget: total ${total} chars across ${all.length} skills in ${perPlugin.length} plugin(s) (soft warn at ${BUDGET_WARN}, Codex catalog allowance ~${BUDGET_CAP}).`);
  if (total <= BUDGET_WARN) return;
  console.warn(`emit-codex: WARNING: the skill catalog costs ${total} chars, past the ${BUDGET_WARN}-char soft limit under Codex's ~${BUDGET_CAP}-char allowance — descriptions may get truncated or skills dropped from discovery. Shorten the longest ones (source: plugins/<name>/skills/<skill>/SKILL.md frontmatter):`);
  const longest = [...all].sort((a, b) => b.description.length - a.description.length).slice(0, 3);
  for (const e of longest) {
    console.warn(`emit-codex:   ${e.plugin}:${e.skill}: ${e.description.length} chars — ${e.description.slice(0, 80)}…`);
  }
}

// ---------- MCP (task 11) ----------

// Translate plugins/<name>/.mcp.json into the shape Codex actually
// authenticates with. Two source forms are understood; anything else fails the
// run, because a silently unauthenticated server is worse than no server.
//
// 1. `headersHelper` naming the plugin's b6p launcher (mcp/b6p-mcp-headers):
//    the token comes from b6p's own store. Codex runs `http_headers_helper`
//    as a shell command (`sh -c` on macOS/Linux, `%COMSPEC% /D /Q /C` on
//    Windows) from the session's folder, with no plugin root in its
//    environment and no ${…} substitution in a plugin's .mcp.json (codex-rs
//    codex-mcp plugin_config.rs: "relative helper commands therefore use the
//    session's local process cwd"). A bare `b6p` there would let a repository
//    that ships its own b6p.cmd answer instead (cmd.exe looks in the current
//    folder first), so the helper runs the launcher by ABSOLUTE path in the
//    install cache, <CODEX_HOME>/plugins/cache/<marketplace>/<plugin>/<version>/
//    (codex-rs core-plugins store.rs; <version> is the manifest's). Codex gives
//    the helper HOME (USERPROFILE on Windows) but not CODEX_HOME, so the
//    default ~/.codex is assumed: a custom CODEX_HOME is not supported. One
//    string must work in both shells (see codexHelperCommand). The server's URL
//    goes along with --url so b6p still refuses any host but its gateway. The
//    static `headers` the source keeps as Claude Code's fallback is dropped:
//    Codex does not interpolate ${VAR} there (prove-out X4), and an explicit
//    bearer_token_env_var would win over the helper's header, keeping
//    environment-variable users on the variable.
// 2. An `Authorization: Bearer ${VAR}` header and no helper: Codex's native
//    `bearer_token_env_var` (prove-out X4: ${VAR} in headers reached the
//    gateway as an empty bearer). The env var name is read out of the header.
const B6P_LAUNCHER = /^"?\$\{CLAUDE_PLUGIN_ROOT\}\/mcp\/b6p-mcp-headers"?$/;

const CODEX_MARKETPLACE = 'bluestep';

// The helper command for the b6p launcher, one string for both shells:
//
//   /bin/sh "/$HOME/.codex/…/mcp/b6p-mcp-headers" --url U; exit $? # & "%USERPROFILE%\.codex\…\mcp\b6p-mcp-headers.cmd" --url U
//
// sh: runs the POSIX launcher by absolute path (/bin/sh, so neither the exec
// bit nor PATH matters), exits with its status, and treats the rest as a
// comment. cmd.exe: `;` and `#` are not special, so the first command is
// "/bin/sh" with arguments; a path starting with / is the drive's root, never
// the current folder, so it fails, and `&` then runs the .cmd launcher by
// absolute path (%USERPROFILE% expands). Nothing in either half is looked up
// in the current folder or on PATH. The Windows half is untested on a live
// seat.
function codexHelperCommand(plugin, url) {
  const rel = ['.codex', 'plugins', 'cache', CODEX_MARKETPLACE, plugin.name, plugin.manifest.version, 'mcp'];
  return `/bin/sh "/$HOME/${rel.join('/')}/b6p-mcp-headers" --url ${url}; exit $? # & "%USERPROFILE%\\${rel.join('\\')}\\b6p-mcp-headers.cmd" --url ${url}`;
}

function mcpConfig(plugin) {
  const mcpRel = `${plugin.dir}/.mcp.json`;
  const src = plugin.tree.files.find((f) => f.rel === '.mcp.json');
  if (!src) throw new Error(`emit-codex: ${mcpRel} missing`);
  const servers = JSON.parse(src.text).mcpServers ?? {};
  const out = {};
  for (const [name, config] of Object.entries(servers)) {
    const { headers, headersHelper, ...rest } = config;
    for (const key of Object.keys(headers ?? {})) {
      if (!/^authorization$/i.test(key)) {
        throw new Error(`emit-codex: ${mcpRel}: server "${name}" sets header "${key}", which cannot be carried over — Codex does not interpolate \${VAR} in headers (prove-out X4); give it a mapping or set crossTool false`);
      }
    }
    if (headersHelper !== undefined) {
      if (!B6P_LAUNCHER.test(String(headersHelper))) {
        throw new Error(`emit-codex: ${mcpRel}: server "${name}" has headersHelper ${JSON.stringify(headersHelper)}, which has no Codex mapping (only the plugin's mcp/b6p-mcp-headers launcher has one) — give it a mapping or set crossTool false`);
      }
      if (typeof rest.url !== 'string' || !/^https:\/\/[^\s"']+$/.test(rest.url)) {
        throw new Error(`emit-codex: ${mcpRel}: server "${name}" has no plain https url for b6p's --url check — refusing to emit`);
      }
      if (!plugin.tree.files.some((f) => f.rel === 'mcp/b6p-mcp-headers') || !plugin.tree.files.some((f) => f.rel === 'mcp/b6p-mcp-headers.cmd')) {
        throw new Error(`emit-codex: ${plugin.dir}/mcp/b6p-mcp-headers(.cmd) missing — the Codex helper runs them from the install cache`);
      }
      out[name] = { ...rest, http_headers_helper: codexHelperCommand(plugin, rest.url) };
      continue;
    }
    const auth = String(headers?.Authorization ?? headers?.authorization ?? '');
    const m = auth.match(/^Bearer \$\{([A-Za-z_][A-Za-z0-9_]*)\}$/);
    if (!m) {
      throw new Error(`emit-codex: ${mcpRel}: server "${name}" carries neither the b6p headersHelper nor an "Authorization: Bearer \${VAR}" header — the Codex auth rewrite has nothing to translate, refusing to emit; give it a mapping or set crossTool false`);
    }
    out[name] = { ...rest, bearer_token_env_var: m[1] };
  }
  if (!Object.keys(out).length) {
    throw new Error(`emit-codex: ${mcpRel} declares no mcpServers — refusing to emit (drop the file or add a server)`);
  }
  return `${JSON.stringify({ mcpServers: out }, null, 2)}\n`;
}

// ---------- hooks (task 11) ----------

// Map a source (Claude-schema) PreToolUse matcher to its Codex matcher and the
// wrapper flavor it needs. `Bash` is the tool name Codex really sends (LIVE,
// prove-out X3 stdin capture), so that one keeps its matcher. The edit hooks go
// out MATCHER-LESS: Codex intercepts file edits through `apply_patch`
// (documented) but that tool_input shape is unverified, so the wrapper filters
// on stdin instead of a matcher we would be guessing at.
function codexMatcherFor(matcher, hooksRel) {
  const parts = String(matcher ?? '').split('|').map((s) => s.trim()).filter(Boolean);
  if (parts.length && parts.every((p) => p === 'Bash')) return { matcher: 'Bash', kind: 'shell' };
  if (parts.length && parts.every((p) => ['Edit', 'Write', 'MultiEdit', 'NotebookEdit'].includes(p))) {
    return { matcher: null, kind: 'edit' };
  }
  throw new Error(`emit-codex: ${hooksRel}: no Codex wiring for matcher "${matcher}" — give it a mapping or set crossTool false`);
}

const CLAUDE_BROWSER_MATCHER = /^mcp__\(?(?:Claude_Browser|claude-in-chrome)\b/;

// Read plugins/<name>/hooks/hooks.json and derive the groups to re-emit —
// discovered, not hardcoded, so a new hook wired at the source is picked up
// here with zero emitter changes. Called only when the plugin carries a
// hooks/hooks.json (surfacesOf().hooks).
function readHookWiring(plugin) {
  const { tree } = plugin;
  const hooksRel = `${plugin.dir}/hooks/hooks.json`;
  const src = tree.files.find((f) => f.rel === 'hooks/hooks.json');
  if (!src) throw new Error(`emit-codex: ${hooksRel} missing`);
  const config = JSON.parse(src.text);
  const groups = [];
  for (const [event, sourceGroups] of Object.entries(config.hooks ?? {})) {
    // SessionStart carries hooks/canary.sh, a Claude Code-only environment check (it reports a
    // missing JSON parser once per session), and hooks/compact-reminder.sh (matcher "compact",
    // after a Claude Code compaction), and hooks/docs-refresh.sh (matcher "startup", refreshes the
    // local Docs copy). Not wired here on purpose: Codex hooks are a different surface, and all
    // three are Claude Code SessionStart hooks.
    if (event === 'SessionStart') continue;
    // PostToolUse and PostToolUseFailure carry only hooks/change-log.sh, which records platform writes for
    // /b6p-propagate and never blocks. Claude Code only for now: on Codex the skill has the
    // agent append the entry itself, until Codex's after-tool events are proven live.
    // Skipped only while change-log.sh is all they carry: any other hook on these events falls
    // through to the unmapped-event error below instead of being dropped silently.
    if ((event === 'PostToolUse' || event === 'PostToolUseFailure') &&
        (sourceGroups ?? []).every((grp) => (grp.hooks ?? []).every((h) => /\/hooks\/change-log\.sh\b/.test(String(h.command ?? ''))))) continue;
    if (event !== 'PreToolUse') {
      throw new Error(`emit-codex: ${hooksRel}: unmapped source hook event "${event}" — give it a Codex wiring or set crossTool false`);
    }
    for (const group of sourceGroups) {
      // hooks/tab-guard.sh guards Claude Code's own browser tools (the desktop app's pane and
      // Claude in Chrome). Codex has neither, so it is not wired here; its script still ships
      // in shared/ like every hooks/*.sh.
      if (CLAUDE_BROWSER_MATCHER.test(String(group.matcher ?? ''))) continue;
      // A group for Claude Code's own PowerShell tool (Windows) is Claude Code only: Codex runs
      // commands through its shell tool, which the same script's Bash group covers.
      if (String(group.matcher ?? '').trim() === 'PowerShell') continue;
      const { matcher, kind } = codexMatcherFor(group.matcher, hooksRel);
      const scripts = [];
      for (const h of group.hooks ?? []) {
        const m = String(h.command ?? '').match(/\/hooks\/([A-Za-z0-9_.-]+\.sh)$/);
        if (!m) {
          throw new Error(`emit-codex: ${hooksRel}: cannot extract a hooks/*.sh script from command "${h.command}" — give this a mapping or set crossTool false`);
        }
        if (!tree.files.some((f) => f.rel === `hooks/${m[1]}`)) {
          throw new Error(`emit-codex: ${hooksRel} references hooks/${m[1]}, which does not exist`);
        }
        scripts.push(m[1]);
      }
      if (!scripts.length) throw new Error(`emit-codex: ${hooksRel}: group with matcher "${group.matcher}" wires no scripts`);
      groups.push({ matcher, kind, scripts });
    }
  }
  if (!groups.length) throw new Error(`emit-codex: ${hooksRel} wires no hooks Codex can run — set crossTool false or drop the hooks surface`);
  return groups;
}


// The hook command, one string for both shells Codex starts a hook with:
//
//   exec sh "$PLUGIN_ROOT/hooks/<name>-codex.sh"; cmd /d /c "$env:PLUGIN_ROOT\hooks\<name>-codex.cmd"
//
// macOS/Linux (a POSIX shell): `exec` replaces the shell with the wrapper, so
// the second statement is parsed and never run.
// Windows: Codex runs the string as `powershell.exe -NoProfile -Command "<command>"`
// (measured on Codex CLI 0.167.0-alpha.4.1, 2026-12-08, from the hook's own
// process chain). PowerShell has no `exec` and no `sh` on PATH, so the first
// statement only writes an error to stderr; the second runs the generated .cmd
// launcher, which finds Git for Windows' sh.exe and runs the same wrapper.
// PowerShell exits with the last statement's status, and stdin and stdout pass
// through untouched. `$PLUGIN_ROOT` is empty in PowerShell (it is an
// environment variable there, `$env:PLUGIN_ROOT`), which is why the old
// `sh -c '"$PLUGIN_ROOT"/hooks/…'` could never work on Windows: every hook
// ended "'sh' is not recognized", exit 1, and Codex went on with the call.
function codexHookCommand(wrapper) {
  return `exec sh "$PLUGIN_ROOT/hooks/${wrapper}"; cmd /d /c "$env:PLUGIN_ROOT\\hooks\\${wrapper.replace(/\.sh$/, '.cmd')}"`;
}
const HOOK_COMMAND = /^exec sh "\$PLUGIN_ROOT\/hooks\/([A-Za-z0-9_.-]+)\.sh"; cmd \/d \/c "\$env:PLUGIN_ROOT\\hooks\\([A-Za-z0-9_.-]+)\.cmd"$/;

// What a wrapper or launcher says when it cannot do its job. `what` is the
// thing left unchecked ("command" or "edit").
const blockedText = (plugin, script, what, why, fix = `Reinstall or update the ${plugin.name} plugin.`) =>
  `BLOCKED: the BlueStep guardrail hook (${script}) ${why}, so it cannot tell whether this ${what} is safe. ${fix}`;

// Generated Windows launcher for one wrapper (see codexHookCommand). It takes
// sh.exe only from a Git for Windows install: the per-user folder the machine
// bootstrap uses, Program Files, then the Git whose cmd folder an absolute
// PATH entry names. Without one it cannot run the guardrail, so the shell
// launcher denies (fail closed) and the edit launcher denies a file edit and
// lets every other call through.
function hookLauncherCmd(plugin, script, kind, wrapper) {
  // No %, !, &, |, < or > in this text: cmd.exe echoes it as it is.
  const denyLine = (what) =>
    `echo {"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"BLOCKED: the BlueStep guardrail hook (${script}) cannot find Git for Windows to run in, so it cannot tell whether this ${what} is safe. Install Git for Windows (the machine bootstrap does it), then retry."}}`;
  const noSh = kind === 'shell'
    ? `${denyLine('command')}
exit /b 0`
    : `rem No way to parse the call here. A file edit on Codex is an apply_patch call: deny that,
rem let anything else through.
findstr /l /c:"apply_patch" >nul 2>&1
if errorlevel 1 exit /b 0
${denyLine('edit')}
exit /b 0`;
  return `@echo off
rem Generated by tools/gen-cross-tool (emit-codex) - do not edit; see dist/codex/GENERATED.md.
rem Codex on Windows starts a hook command with PowerShell, where no "sh" is on PATH. This
rem launcher finds Git for Windows' sh.exe and runs ${wrapper} beside it; the hook's stdin and
rem stdout pass through untouched. bin\\sh.exe, not usr\\bin\\sh.exe: it puts Git's own tools
rem (tr, sed, awk, bash) on PATH. Never "where" and never a relative PATH entry: both would let
rem the current folder answer.
setlocal DisableDelayedExpansion
set "SH="
if exist "%LOCALAPPDATA%\\Programs\\Git\\bin\\sh.exe" set "SH=%LOCALAPPDATA%\\Programs\\Git\\bin\\sh.exe"
if not defined SH if exist "%ProgramFiles%\\Git\\bin\\sh.exe" set "SH=%ProgramFiles%\\Git\\bin\\sh.exe"
if not defined SH if exist "%ProgramW6432%\\Git\\bin\\sh.exe" set "SH=%ProgramW6432%\\Git\\bin\\sh.exe"
if not defined SH for %%D in ("%PATH:;=" "%") do (
  set "ENTRY=%%~D"
  call :entry
)
if not defined SH goto :nosh
"%SH%" "%~dp0${wrapper}"
exit /b %ERRORLEVEL%

:nosh
${noSh}

:entry
rem One PATH entry, in ENTRY: absolute only, and it must hold git.exe with bin\\sh.exe beside it.
if defined SH exit /b 0
if not defined ENTRY exit /b 0
set "HEAD=%ENTRY:~0,2%"
set "DRIVE=%ENTRY:~1,2%"
if not "%DRIVE%"==":\\" if not "%HEAD%"=="\\\\" exit /b 0
if exist "%ENTRY%\\git.exe" if exist "%ENTRY%\\..\\bin\\sh.exe" set "SH=%ENTRY%\\..\\bin\\sh.exe"
exit /b 0
`;
}

// The wrapper file for one script in one group. A script wired for edits AND for Bash (phi-guard:
// Edit|Write plus Bash) gets two wrappers of different kinds, so the Bash one is named apart:
// <name>-bash-codex.sh beside <name>-codex.sh.
function wrapperName(script, kind, groups) {
  const twice = groups.some((g) => g.kind !== kind && g.scripts.includes(script));
  return script.replace(/\.sh$/, twice && kind === 'shell' ? '-bash-codex.sh' : '-codex.sh');
}

// Generated POSIX-sh wrapper around one shared guardrail script. `kind` is
// 'shell' (Bash matcher — stdin passes straight through) or 'edit'
// (matcher-less — the wrapper decides whether this tool call is an edit).
//
// Both kinds fail CLOSED on a call they are there to check. The shell wrapper
// sees only Bash calls, so no input, no shared script or a crash is a deny. The
// edit wrapper sees EVERY tool call, so it first finds out whether the call is a
// file edit: a call that is not one passes untouched (a wrapper problem must
// never block every tool), and an edit it cannot check is a deny. Neither needs
// jq: the tool name and the patch are read with jq, python3, python or node,
// whichever runs (the machine bootstrap installs Node, not jq), and the deny
// JSON is built with tr + sed.
function hookWrapper(plugin, script, kind) {
  const closed = kind === 'shell';
  const what = closed ? 'command' : 'edit';
  const blocked = (why, fix) => `deny "${blockedText(plugin, script, what, why, fix)}"`;

  const policy = closed
    ? `# This wrapper FAILS CLOSED (a shell guardrail): no input, no shared script,
# or a shared script that crashes is a deny, not an allow. It needs no jq: the
# shared script brings its own parser fallback, and deny() below needs only tr
# and sed.`
    : `# This wrapper has no matcher, so it runs on EVERY tool call and decides here
# whether the call is a file edit. A call that is not an edit passes untouched,
# whatever else is wrong: a wrapper problem must never block every tool. A file
# edit it cannot check (no parser, no shared script, a patch it cannot read, a
# shared script that crashes) is a deny: it FAILS CLOSED. It needs no jq: the
# tool name and the patch are read with jq, python3, python or node, whichever
# runs.`;

  const head = `#!/bin/sh
# Generated by tools/gen-cross-tool (emit-codex) — do not edit; see
# dist/codex/GENERATED.md. Codex PreToolUse wrapper around
# shared/${script}, a byte-identical copy of ${plugin.dir}/hooks/${script} —
# the guardrail logic lives ONCE there, never forked.
#
# Why a wrapper when Codex's hook contract is Claude Code-shaped (prove-out X3,
# .claude/specs/cross-tool-plugin-output/prove-out.md): the INPUT needs no
# mapping, but the OUTPUT does. Exit codes are not a reliable deny on Codex —
# its Windows harness collapses them to 0/1, and a nonzero exit only makes Codex
# report a failed hook and CONTINUE (fail open). The one live-proven block is
# the pure hookSpecificOutput JSON on stdout with exit 0, and any other stdout
# gets rejected as invalid pre-tool-use JSON. So: run the shared script,
# translate exit 2 + stderr into that JSON, and otherwise exit 0 with NOTHING
# on stdout.
#
# Script location: hook commands run with the SESSION cwd, never the plugin dir
# (X3, second root cause), so shared/ is found through PLUGIN_ROOT — the env var
# Codex sets for plugin hooks; CLAUDE_PLUGIN_ROOT is its documented compat alias
# and held the identical value live. A $0-based guess is the last resort.
#
${policy}

# The deny JSON, message escaped with tr + sed (no parser needed), exit 0.
deny() {
  MSG=$(printf '%s' "$1" | tr '\\n\\r\\t' '   ' | tr -d '\\000-\\010\\013\\014\\016-\\037' | sed 's/\\\\/\\\\\\\\/g; s/"/\\\\"/g')
  [ -n "$MSG" ] || MSG='BLOCKED by the BlueStep guardrail hook.'
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}\\n' "$MSG"
  exit 0
}
`;

  const locate = `ROOT="\${PLUGIN_ROOT:-}"
[ -n "$ROOT" ] || ROOT="\${CLAUDE_PLUGIN_ROOT:-}"
if [ -z "$ROOT" ]; then
  ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." 2>/dev/null && pwd) || ${blocked('cannot find its plugin folder')}
fi
SHARED="$ROOT/hooks/shared/${script}"
[ -f "$SHARED" ] || ${blocked('cannot find its script')}
`;

  if (closed) {
    return `${head}
INPUT=$(cat 2>/dev/null) || ${blocked('could not read its input')}
[ -n "$INPUT" ] || ${blocked('received no input')}

${locate}
# Codex's hook stdin is Claude Code-identical (LIVE — the X3 stdin capture
# showed session_id / tool_name / tool_input.command verbatim), so it is passed
# through UNCHANGED: no field mapping, and the shared script stays the single
# source of truth for what counts as a violation.
PAYLOAD="$INPUT"

MSG=$(printf '%s' "$PAYLOAD" | bash "$SHARED" 2>&1 >/dev/null)
STATUS=$?
case "$STATUS" in
  0) exit 0 ;;
  2) deny "$MSG" ;;
  *) ${blocked('failed to run (exit $STATUS)')} ;;
esac
`;
  }

  // The edit wrapper. Everything from here to the end of the template is shell,
  // awk, python and node text with no JS interpolation except the three marked
  // ${…} spots, so it is written with String.raw: what you read is what ships.
  return `${head}
INPUT=$(cat 2>/dev/null) || exit 0
[ -n "$INPUT" ] || exit 0
${String.raw`
# rd <parser> <exe> <name|patch> -> the call's tool_name, or the patch text of
# an apply_patch call, read by running <exe> as <parser>. Codex sends the patch
# as ONE string in tool_input.command (LIVE, Codex CLI 0.167, 2026-12-08:
# {"tool_name":"apply_patch","tool_input":{"command":"*** Begin Patch\n*** Add File: a/b.ts\n+…"}});
# input and patch are read too, in case a later Codex renames it.
rd() {
  case "$1" in
    jq)
      if [ "$3" = name ]; then
        printf '%s' "$INPUT" | "$2" -r '.tool_name | strings' 2>/dev/null
      else
        printf '%s' "$INPUT" | "$2" -r '.tool_input | (.command // .input // .patch // empty) | strings' 2>/dev/null
      fi
      ;;
    python3 | python)
      printf '%s' "$INPUT" | "$2" -I -c '
import json, sys
d = json.load(sys.stdin.buffer)
t = d.get("tool_input") or {}
v = d.get("tool_name") if sys.argv[1] == "name" else (t.get("command") or t.get("input") or t.get("patch"))
if isinstance(v, str):
    sys.stdout.buffer.write(v.encode("utf-8"))
' "$3" 2>/dev/null
      ;;
    node)
      printf '%s' "$INPUT" | "$2" -e '
let s = "";
process.stdin.on("data", (d) => (s += d)).on("end", () => {
  let d;
  try { d = JSON.parse(s); } catch (e) { process.exit(1); }
  const t = (d && d.tool_input) || {};
  const v = process.argv[1] === "name" ? d && d.tool_name : t.command || t.input || t.patch;
  if (typeof v === "string") process.stdout.write(v);
});
' "$3" 2>/dev/null
      ;;
  esac
}

# runs <parser> <exe> -> 0 if <exe> starts at all. Only asked once <exe> could
# not read the call, to tell "does not run" from "ran but could not read it" in
# the deny below. stdin is closed so nothing launched here waits on a prompt.
runs() {
  case "$1" in
    jq)               "$2" -n 1 ;;
    python3 | python) "$2" -I -c 'import json' ;;
    node)             "$2" -e 0 ;;
  esac </dev/null >/dev/null 2>&1
}

# copies <name> -> every executable <name> (or <name>.exe) on PATH, one per
# line, in PATH order.
copies() {
  _ifs=$IFS
  IFS=:
  set -f
  for _d in $PATH; do
    [ -n "$_d" ] || continue
    if [ -f "$_d/$1" ] && [ -x "$_d/$1" ]; then
      printf '%s\n' "$_d/$1"
    elif [ -f "$_d/$1.exe" ] && [ -x "$_d/$1.exe" ]; then
      printf '%s\n' "$_d/$1.exe"
    fi
  done
  set +f
  IFS=$_ifs
}

# Pick the parser by running it on the real input, not with command -v alone:
# on Windows python3.exe and python.exe can be Store aliases that only print
# "Python was not found" (the #243 case). Every copy on PATH is tried, not just
# the first, so an alias in WindowsApps ahead of a real Python does not hide it.
# Each failure goes into WHY, so a deny names the parser that failed and how.
note() { if [ -n "$WHY" ]; then WHY="$WHY; $1"; else WHY=$1; fi; }
TOOL=""
PARSER=""
PEXE=""
WHY=""
HIDDEN=""
for c in jq python3 python node; do
  LIST=$(copies "$c")
  if [ -z "$LIST" ]; then
    note "$c is not on PATH"
    continue
  fi
  HIDDEN=""
  while IFS= read -r exe; do
    TOOL=$(rd "$c" "$exe" name) && [ -n "$TOOL" ] && { PARSER=$c; PEXE=$exe; break; }
    TOOL=""
    HIDDEN=1
    if runs "$c" "$exe"; then
      note "$exe ran but could not read the call"
    else
      note "$exe does not run"
    fi
  done <<EOF
$LIST
EOF
  [ -z "$PARSER" ] || break
done
`}
if [ -z "$PARSER" ]; then
  # Nothing could read the call. If the raw text names a file-edit tool, block;
  # otherwise it is not ours to judge.
  case "$INPUT" in
    *'"apply_patch"'* | *'"Edit"'* | *'"Write"'* | *'"MultiEdit"'* | *'"NotebookEdit"'*)
      ${blocked('cannot read its input with jq, python3, python or node ($WHY)', 'If one of them is installed, restart Codex so it sees the current PATH; on Windows a python that does not run is usually a Store alias, turned off under Settings, Apps, Advanced app settings, App execution aliases. If one ran but could not read the call, report this. Otherwise install Node, Python or jq.')}
      ;;
  esac
  exit 0
fi

#   * Edit / Write / MultiEdit / NotebookEdit — the Claude Code-compatible tool
#     names, whose stdin the shared script already understands: passed through
#     UNCHANGED.
#   * apply_patch — how Codex edits files. The patch is split per file below.
#   * anything else — not an edit, nothing to check.
case "$TOOL" in
  Edit | Write | MultiEdit | NotebookEdit | apply_patch) ;;
  *) exit 0 ;;
esac

${locate}
# check <payload> -> returns when the shared script allows this one Claude
# Code-shaped payload; denies (and exits) when it blocks or does not run. The
# shared script looks its parser up by name. When the copy that read the call
# sits behind a broken copy of the same name (a Store alias), its folder goes
# first on the shared script's PATH; otherwise the shared script would pick the
# broken copy and block a call this wrapper could read. PATH is left alone when
# the first copy works. bash is found BEFORE that change: the folder can hold
# another bash (WindowsApps has bash.exe, the WSL launcher, next to a Store
# Python), and running that one fails every edit with exit 127.
BASH_EXE=$(command -v bash 2>/dev/null) || BASH_EXE=bash
SPATH=$PATH
[ -z "$HIDDEN" ] || SPATH="\${PEXE%/*}:$PATH"
check() {
  MSG=$(printf '%s' "$1" | PATH="$SPATH" "$BASH_EXE" "$SHARED" 2>&1 >/dev/null)
  STATUS=$?
  case "$STATUS" in
    0) return 0 ;;
    2) deny "$MSG" ;;
    *) ${blocked('failed to run (exit $STATUS)')} ;;
  esac
}

if [ "$TOOL" != apply_patch ]; then
  check "$INPUT"
  exit 0
fi
${String.raw`
# One Write-shaped payload per file the patch touches, one per line: the path
# from its "*** Add File: / Update File: / Delete File:" header (and the target
# of a "*** Move to:"), the content its added ("+") lines. Removed and context
# lines are left out: a patch that takes text out must not be blocked for it.
# tr and sed do the JSON escaping before awk sees the text (tabs become spaces,
# other control characters go), so awk only joins lines.
PATCH=$(rd "$PARSER" "$PEXE" patch)
PAYLOADS=$(printf '%s\n' "$PATCH" | tr '\t' ' ' | tr -d '\000-\010\013-\037' | sed 's/\\/\\\\/g; s/"/\\"/g' | awk '
function out(p, b) { printf "{\"tool_name\":\"Write\",\"tool_input\":{\"file_path\":\"%s\",\"content\":\"%s\"}}\n", p, b }
function flush() { if (path != "") out(path, body); path = ""; body = "" }
/^\*\*\* (Add|Update|Delete) File: / { flush(); path = $0; sub(/^\*\*\* [A-Za-z]+ File: /, "", path); next }
/^\*\*\* Move to: / { dest = $0; sub(/^\*\*\* Move to: /, "", dest); if (dest != "") out(dest, ""); next }
/^\*\*\* / { next }
/^\+/ { if (path != "") body = body substr($0, 2) "\\n" }
END { flush() }
' 2>/dev/null)
`}
[ -n "$PAYLOADS" ] || ${blocked('could not read the files this patch touches')}

while IFS= read -r ONE; do
  [ -z "$ONE" ] || check "$ONE"
done <<EOF
$PAYLOADS
EOF
exit 0
`;
}

// What each source hook script does on Codex, keyed by script name — the
// hooks README's "Status" column. A wired script's note follows the wrapper
// shape text (WRAPPER_SHAPE); an unwired script's note stands alone. A script
// the plugin ships with no entry here fails the run: a new guardrail needs its
// Codex story written down.
const GUARDRAIL_NOTES = {
  'block-generated-files.sh':
    '(The `Bash`-matcher `block-tsc` hook that proved this path live was removed in 0.37.0.)',
  'phi-guard.sh':
    'blocks a write that looks like real client data in a B6P project. A file\'s project is the first B6P ' +
    'project at or above the file\'s own folder; the session\'s is the first at or above the hook\'s working ' +
    'directory (no `CLAUDE_PROJECT_DIR` on Codex), unproven on a live seat; the git `pre-commit` check is the ' +
    'gate either way',
  'phi-guard.sh:shell':
    'checks the shell file writes whose text the command spells out (echo, printf, a heredoc or here-string, ' +
    'into a redirect, `tee` or a redirected group) the same way, in its own wrapper (`phi-guard-bash-codex.sh`); ' +
    'every other shell write is left to the git `pre-commit` check. Like every shell wrapper it fails closed, ' +
    'so a broken install blocks all shell use: a missing or damaged plugin, or no Git for Windows, denies every ' +
    '`Bash` call in every project, and no working jq, python or node denies every one in a B6P project, until ' +
    'it is repaired or the plugin is turned off. Outside a B6P project the shared script lets a call that ' +
    'writes nothing through unread',
  'canary.sh': "Claude Code-only SessionStart check; `shared/canary.sh` ships but nothing runs it on Codex",
  'docs-refresh.sh':
    'Claude Code-only `SessionStart` refresh of the local Docs copy; `shared/docs-refresh.sh` ships but nothing ' +
    "runs it on Codex: the reference skill has the agent read a copy a Claude Code session made on the same " +
    "machine when it is under 7 days old, and the page's `.md` address otherwise",
  'compact-reminder.sh':
    'Claude Code-only reminder after a compaction; `shared/compact-reminder.sh` ships but nothing runs it on ' +
    "Codex (the Compaction section of the project's `AGENTS.md` carries the same advice)",
  'change-log.sh':
    'Claude Code-only `PostToolUse` log of platform writes for `/b6p-propagate`; never blocks. ' +
    '`shared/change-log.sh` ships but nothing runs it on Codex: the skill has the agent append the entry itself',
  'tab-guard.sh':
    "Guards Claude Code's own browser tools, which Codex does not have; `shared/tab-guard.sh` ships but " +
    'nothing runs it on Codex',
  'token-guard.sh':
    'blocks the ordinary spellings of a shell command that would print a credential into the conversation ' +
    '(`b6p auth mcp-headers` / `git-credential` / `token create` / `rotate`, the plugin\'s launcher, `git credential ' +
    'fill`, printing the environment). Accident prevention, not a security boundary. This wrapper fails closed ' +
    'and needs no jq. Codex itself runs the launcher as the gateway\'s `http_headers_helper`, outside any hook',
};

// The opening of a wired row's "Status" text, by wrapper kind. The first row
// of a kind says how that wrapper fires; a later row of the same kind says
// "Same wrapper shape;" and goes straight to its own note.
const WRAPPER_SHAPE = {
  edit: 'Fires on every PreToolUse; the wrapper filters.',
  shell: 'Fires on `Bash` calls only; stdin passes through unchanged.',
};

// The guardrail table, derived from the plugin's own wiring: one row per
// top-level hooks/*.sh it ships — the scripts wired on Codex first, in
// hooks.json order, then the unwired ones sorted by name.
function guardrailRows(plugin, groups) {
  const scripts = plugin.tree.files
    .map((f) => f.rel.match(/^hooks\/([A-Za-z0-9_.-]+\.sh)$/)?.[1])
    .filter(Boolean);
  const wired = [];
  for (const group of groups) {
    for (const script of group.scripts) {
      if (!wired.some((w) => w.script === script && w.kind === group.kind)) wired.push({ script, matcher: group.matcher, kind: group.kind });
    }
  }
  const unwired = scripts
    .filter((s) => !wired.some((w) => w.script === s))
    .sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));
  // A script wired twice (edit and shell) has a second note under "<script>:shell".
  const note = (script, kind) => {
    const text = (kind && GUARDRAIL_NOTES[`${script}:${kind}`]) ?? GUARDRAIL_NOTES[script];
    if (text === undefined) {
      throw new Error(`emit-codex: ${plugin.dir}/hooks/${script}: no GUARDRAIL_NOTES entry — say what it does on Codex`);
    }
    return text;
  };
  const rows = [];
  let lastKind;
  for (const { script, matcher, kind } of wired) {
    const text = note(script, kind);
    const status = kind === lastKind
      ? `Same wrapper shape; ${text}`
      : `${WRAPPER_SHAPE[kind]}${text ? ` ${text[0].toUpperCase()}${text.slice(1)}` : ''}`;
    lastKind = kind;
    const twice = wired.filter((w) => w.script === script).length > 1;
    const label = `${script.replace(/\.sh$/, '')}${twice && kind === 'shell' ? ' (Bash)' : ''}`;
    rows.push(`| ${label} | ${matcher ? `\`${matcher}\`` : '*(none)*'} | ${status} |`);
  }
  for (const script of unwired) {
    rows.push(`| ${script.replace(/\.sh$/, '')} | *(not wired)* | ${note(script)} |`);
  }
  return rows.join('\n');
}

// The apply_patch paragraph, only when the plugin wires an edit guardrail;
// worded for one or for several.
function editGuardrailNotes(groups) {
  const count = new Set(groups.filter((g) => g.kind === 'edit').flatMap((g) => g.scripts)).size;
  if (!count) return '';
  const words = { 2: 'two', 3: 'three', 4: 'four' };
  const lead = count === 1
    ? 'The edit guardrail is matcher-less on purpose.'
    : `The ${words[count] ?? count} edit guardrails are matcher-less on purpose.`;
  return `
${lead} Codex edits files
through **\`apply_patch\`**, and the ${count === 1 ? 'wrapper accepts' : 'wrappers accept'} two forms:

- \`Edit\`/\`Write\`/\`MultiEdit\`/\`NotebookEdit\` (Claude Code-compatible) —
  passed through unchanged;
- \`apply_patch\` — the whole patch arrives as one string in
  \`tool_input.command\` (measured on Codex CLI 0.167 on Windows:
  \`*** Begin Patch\`, then \`*** Add File: <path>\` / \`*** Update File: <path>\` /
  \`*** Delete File: <path>\` sections, paths relative to the session folder).
  The wrapper splits it per file and runs the shared script once for each, with
  that file's path and its added (\`+\`) lines as the content; the target of a
  \`*** Move to:\` is checked as a path too. Removed and context lines are not
  checked. A patch with no file header it can read is a deny.
`;
}

const hooksReadme = (plugin, groups) => `# Codex hook wiring — generated, do not edit

Generated by \`tools/gen-cross-tool\` from \`${plugin.dir}/hooks/\` (see
\`../../GENERATED.md\`); regenerate with \`npm run gen\`. Layout:

- \`shared/\` — byte-identical copies of \`${plugin.dir}/hooks/*.sh\`. The guardrail
  logic lives ONCE, in those sources; never fork or edit the copies.
- \`*-codex.sh\` — generated thin wrappers. Codex's hook **stdin** is Claude
  Code-identical, so nothing is remapped on the way in; what the wrappers do is
  translate the shared script's exit 2 into the deny shape Codex honors (below).
- \`*-codex.cmd\` — generated Windows launchers, one per wrapper: find Git for
  Windows' \`sh.exe\` and run the wrapper (below, step 3).
- \`hooks.json\` — the hook config the plugin manifest points at, in the
  Claude-compatible schema (\`PreToolUse\` groups).

## ⚠ Hooks do nothing until you trust them

Codex **silently skips** plugin hooks that have not been reviewed. On the
plugin's page the Hooks section shows "needs review before it can run" with
**Review / Trust all** buttons (in the CLI: \`/hooks\`). Until you do that, the
guardrails are simply off — there is no log, no warning, no difference from a
broken hook. Trust is per hook *definition*, so **every release that changes a
hook needs re-trusting.**

## How a block actually happens

The task-1 prove-out walked the whole failure ladder here
(\`.claude/specs/cross-tool-plugin-output/prove-out.md\`, X3):

1. **Untrusted** hooks never run (above).
2. Hook commands run with the **session cwd**, not the plugin dir, so a
   plugin-relative command path just fails to resolve. Every command here
   reaches its wrapper through \`PLUGIN_ROOT\`, and each wrapper finds \`shared/\`
   the same way (\`CLAUDE_PLUGIN_ROOT\` is the compat alias).
3. **The shell that runs the command differs by system.** macOS and Linux use a
   POSIX shell. Windows uses PowerShell (\`powershell.exe -NoProfile -Command
   "<command>"\`, measured on Codex CLI 0.167), where there is no \`sh\` on PATH
   and \`$PLUGIN_ROOT\` is empty. So every command is one string for both:
   \`exec sh "$PLUGIN_ROOT/hooks/<name>-codex.sh"; cmd /d /c "$env:PLUGIN_ROOT\\hooks\\<name>-codex.cmd"\`.
   A POSIX shell stops at \`exec\`. PowerShell fails the first statement (one
   error on stderr, harmless) and runs the \`.cmd\` launcher, which finds Git
   for Windows' \`sh.exe\` and runs the same wrapper. Up to 0.52.0 the command
   was \`sh -c '…'\` alone: on Windows every hook ended "'sh' is not recognized",
   exit 1, and the guardrails were off.
4. **Exit codes are not a reliable deny.** Codex's Windows harness collapses
   hook exit codes to 0/1, and a nonzero exit means "hook failed" — Codex
   reports it and **continues** the tool call. The documented exit-2 block is
   therefore unreachable there; the POSIX path is still to be confirmed.
5. The one deny that works is the **pure \`hookSpecificOutput\` JSON** on stdout
   with **exit 0**. Extra top-level keys get rejected ("invalid pre-tool-use
   JSON output"), which marks the hook run failed — i.e. fails open. So the
   wrappers print exactly that object and nothing else, ever.

Because Codex goes on with the call when a hook fails, the wrappers turn their
own problems into a deny where they can. An edit wrapper has no matcher and
runs on every tool call: a call that is not a file edit passes untouched, and a
file edit it cannot check (no parser, missing shared script, a patch it cannot
read) is a deny. It needs no jq: it reads the call with jq, python3, python or
node, whichever runs. On Windows without Git for Windows the launcher cannot
run the wrapper at all: it denies an \`apply_patch\` call and lets the rest
through.${groups.some((g) => g.kind === 'shell') ? `
A shell wrapper sees only \`Bash\` calls and **fails closed** on all of them: a
missing shared script, no input, a crash, or no Git for Windows is a deny, not
an allow. It needs no jq either (the shared script parses with jq, python3,
python or node and blocks when none runs; the deny JSON is built with tr and
sed).` : ''}

## What is wired, and what is still provisional

| Guardrail | Matcher | Status |
|---|---|---|
${guardrailRows(plugin, groups)}
${editGuardrailNotes(groups)}`;

const byName = (a, b) => (a.name < b.name ? -1 : a.name > b.name ? 1 : 0);

// One plugin's Codex tree, as repo-root-relative path → content. Optional
// surfaces (surfacesOf) produce nothing — no files, no manifest field — when
// the plugin does not carry them.
function emitPlugin(plugin) {
  const { tree, manifest } = plugin;
  const out = outPluginDir(plugin);
  const surfaces = surfacesOf(tree);
  const files = {};

  // Skills: verbatim except the two shared transforms. Everything else in the
  // source tree (agents, hooks, .mcp.json, the Claude manifest) is re-emitted
  // in its own Codex shape below.
  for (const f of tree.files) {
    if (!f.rel.startsWith('skills/')) continue;
    let text = f.text;
    if (f.rel.endsWith('/SKILL.md')) {
      text = transformFrontmatter(text, ['allowed-tools'], KNOWN_SKILL_FM, f.rel, LABEL);
    }
    text = rewriteRefs(text, f.rel, tree.root, mapTarget, LABEL);
    // A skill asset that is a script (shebang: e.g. the git hooks /b6p-setup copies into a
    // project) keeps its exec bit, like the hook scripts below.
    files[`${out}/${f.rel}`] = text.startsWith('#!') ? { text, mode: 0o755 } : text;
  }

  // Agents (task 11): TOML payload, NOT a plugin surface — prove-out X5. The
  // rename map is built first so prose in any body can address another agent by
  // the name Codex actually answers to. No agents → no TOML, no README.
  for (const f of tree.files) {
    if (f.rel.startsWith('agents/') && !/^agents\/[^/]+\.md$/.test(f.rel)) {
      throw new Error(`emit-codex: ${plugin.dir}/${f.rel}: unexpected file under agents/ — only top-level *.md agent definitions convert to Codex TOML, give this one a deliberate mapping`);
    }
  }
  if (surfaces.agents) {
    const agentFiles = tree.files.filter((f) => /^agents\/[^/]+\.md$/.test(f.rel));
    const renames = agentFiles.map((f) => {
      const label = `${plugin.dir}/${f.rel}`;
      const sourceName = parseFrontmatter(f.text)?.data.name;
      if (!sourceName) throw new Error(`emit-codex: ${label}: frontmatter has no "name"`);
      return [sourceName, codexAgentName(sourceName, label)];
    });
    for (const f of agentFiles) {
      const name = codexAgentName(parseFrontmatter(f.text).data.name, `${plugin.dir}/${f.rel}`);
      files[`${out}/agents/${name}.toml`] = agentToml(plugin, f, renames);
    }
    files[`${out}/agents/README.md`] = agentsReadme(plugin);
  }

  // Hooks (task 11): shared scripts verbatim + generated wrappers + the
  // Claude-compatible hooks.json + the trust-gate/degradation README. Shared
  // copies and wrappers are executable POSIX sh. Only when the plugin carries
  // hooks/hooks.json.
  if (surfaces.hooks) {
    for (const f of tree.files) {
      if (f.rel.startsWith('hooks/') && f.rel.endsWith('.sh')) {
        files[`${out}/hooks/shared/${f.rel.slice('hooks/'.length)}`] = { text: f.text, mode: 0o755 };
      }
    }
    const groups = readHookWiring(plugin);
    const hooksConfig = { hooks: { PreToolUse: [] } };
    for (const group of groups) {
      const entry = {};
      if (group.matcher) entry.matcher = group.matcher;
      entry.hooks = group.scripts.map((script) => {
        const wrapper = wrapperName(script, group.kind, groups);
        files[`${out}/hooks/${wrapper}`] = { text: hookWrapper(plugin, script, group.kind), mode: 0o755 };
        // The Windows launcher beside it (codexHookCommand says why).
        files[`${out}/hooks/${wrapper.replace(/\.sh$/, '.cmd')}`] = hookLauncherCmd(plugin, script, group.kind, wrapper);
        // One string for a POSIX shell and for PowerShell, both through
        // PLUGIN_ROOT (X3: commands run from the session cwd, so a
        // plugin-relative path never resolves).
        return { type: 'command', command: codexHookCommand(wrapper) };
      });
      hooksConfig.hooks.PreToolUse.push(entry);
    }
    files[`${out}/hooks/hooks.json`] = `${JSON.stringify(hooksConfig, null, 2)}\n`;
    files[`${out}/hooks/README.md`] = hooksReadme(plugin, groups);
  }

  // MCP (task 11): same servers, authenticated the way Codex honors
  // (mcpConfig: http_headers_helper for the b6p launcher, else the native
  // bearer_token_env_var — a ${VAR} in headers is never interpolated, prove-out
  // X4). Only when the plugin carries .mcp.json.
  if (surfaces.mcp) {
    files[`${out}/.mcp.json`] = mcpConfig(plugin);
    // The header-helper launchers the Codex helper runs by absolute path from
    // the install cache (mcpConfig): byte-identical copies, the POSIX one
    // executable. Claude Code runs the same files from the plugin's own mcp/.
    for (const f of tree.files) {
      if (f.rel.startsWith('mcp/')) {
        files[`${out}/${f.rel}`] = f.text.startsWith('#!') ? { text: f.text, mode: 0o755 } : f.text;
      }
    }
  }

  // Belt and suspenders: nothing emitted may still carry the variable.
  for (const [rel, content] of Object.entries(files)) {
    if (contentText(content).includes('${CLAUDE_PLUGIN_ROOT}')) {
      throw new Error(`emit-codex: ${rel}: unrewritten \${CLAUDE_PLUGIN_ROOT} survived the transform — refusing to emit`);
    }
  }

  // Codex plugin manifest. Fields are picked one by one: nothing else from
  // the Claude manifest is copied (crossTool in particular — a Claude-side generator flag).
  // Path fields must be relative and ./-prefixed, one per surface present. No
  // "agents" field on purpose: plugin-bundled subagents do not register on
  // Codex (prove-out X5), so agents/ is payload the enablement step installs.
  const codexManifest = { name: plugin.name, version: manifest.version, description: manifest.description };
  for (const [field, surface, value] of MANIFEST_PATH_FIELDS) {
    if (surfaces[surface]) codexManifest[field] = value;
  }
  files[`${out}/.codex-plugin/plugin.json`] = `${JSON.stringify(codexManifest, null, 2)}\n`;

  return files;
}

function emit(plugins) {
  const emitted = [...crossToolPlugins(plugins)].sort(byName);
  const files = {};
  for (const plugin of emitted) Object.assign(files, emitPlugin(plugin));

  files[`${OUT_ROOT}/GENERATED.md`] = GENERATED_MD;

  // Root Codex marketplace, at Codex's documented location, one local entry
  // per emitted plugin, sorted. The local source with a nested ./dist path is
  // what the prove-out installed from (X1), and G1 confirmed the same shape
  // resolves when the repo is added remotely with
  // `codex plugin marketplace add <owner>/<repo>`. No version here on purpose:
  // Codex reads it from the plugin's own manifest (that is what keys the
  // versioned install cache), so duplicating it would just be a second place
  // to drift.
  files[MARKETPLACE] = `${JSON.stringify({
    name: 'bluestep',
    interface: { displayName: 'BlueStep Tools' },
    plugins: emitted.map((plugin) => ({
      name: plugin.name,
      source: { source: 'local', path: `./${outPluginDir(plugin)}` },
      policy: { installation: 'AVAILABLE' },
    })),
  }, null, 2)}\n`;

  reportBudget(emitted.map((plugin) => ({ plugin, entries: budgetEntries(plugin, files) })));

  return files;
}

// Per-plugin contract assertions on the emitted set, each gated on the
// surfaces the plugin carries (design §2 surface table).
function checkPlugin(plugin, files, diskRels, executableOnDisk, canCheckMode) {
  const problems = [];
  const { tree } = plugin;
  const out = outPluginDir(plugin);
  const surfaces = surfacesOf(tree);

  // Every source skill reaches the output tree (an empty loop for a plugin
  // without skills).
  const skillDirs = [...new Set(
    tree.files.filter((f) => f.rel.startsWith('skills/')).map((f) => f.rel.split('/')[1])
  )].sort();
  for (const dir of skillDirs) {
    if (!(`${out}/skills/${dir}/SKILL.md` in files)) {
      problems.push(`codex: source skill ${plugin.dir}/skills/${dir} missing from the output tree`);
    }
  }

  // Plugin manifest: parses, mirrors the Claude name and version, carries no
  // crossTool key, has a path field for exactly the surfaces present, and
  // every path field is ./-prefixed (Codex requires it) and points at emitted
  // files.
  const manifestRel = `${out}/.codex-plugin/plugin.json`;
  try {
    const parsed = JSON.parse(contentText(files[manifestRel] ?? ''));
    if (parsed.name !== plugin.name) {
      problems.push(`codex: ${manifestRel}: name "${parsed.name}" does not match the plugin folder "${plugin.name}"`);
    }
    if (parsed.version !== plugin.manifest.version) {
      problems.push(`codex: ${manifestRel}: version "${parsed.version}" does not mirror the Claude manifest ("${plugin.manifest.version}")`);
    }
    if (!parsed.description) problems.push(`codex: ${manifestRel}: no description`);
    if ('crossTool' in parsed) {
      problems.push(`codex: ${manifestRel}: carries "crossTool" — the Codex manifest must not copy it`);
    }
    if (parsed.agents !== undefined) {
      problems.push(`codex: ${manifestRel}: "agents" field present — plugin-bundled subagents do not register on Codex (prove-out X5); they ship via the enablement step`);
    }
    for (const [field, surface, expected] of MANIFEST_PATH_FIELDS) {
      const value = parsed[field];
      if (!surfaces[surface]) {
        if (value !== undefined) problems.push(`codex: ${manifestRel}: "${field}" field present, but ${plugin.dir} carries no such surface`);
        continue;
      }
      if (value !== expected) {
        problems.push(`codex: ${manifestRel}: "${field}" field missing or wrong (expected "${expected}")`);
        if (value === undefined) continue;
      }
      if (!String(value).startsWith('./')) {
        problems.push(`codex: ${manifestRel}: "${field}" path "${value}" is not ./-prefixed (Codex requires relative ./ paths)`);
        continue;
      }
      const target = `${out}/${String(value).slice(2).replace(/\/$/, '')}`;
      if (!Object.keys(files).some((rel) => rel === target || rel.startsWith(`${target}/`))) {
        problems.push(`codex: ${manifestRel}: "${field}" points at ${value}, which the emitter produced nothing for`);
      }
    }
  } catch (err) {
    problems.push(`codex: ${manifestRel}: invalid JSON — ${err.message}`);
  }

  // An absent surface leaves no output behind.
  const absentOutputs = [
    [surfaces.agents, `${out}/agents/`, 'agents/*.md'],
    [surfaces.hooks, `${out}/hooks/`, 'hooks/hooks.json'],
    [surfaces.mcp, `${out}/.mcp.json`, '.mcp.json'],
  ];
  for (const [present, prefix, source] of absentOutputs) {
    if (present) continue;
    for (const rel of Object.keys(files)) {
      if (rel.startsWith(prefix)) problems.push(`codex: ${rel}: emitted, but ${plugin.dir} has no ${source}`);
    }
  }

  // ---- task-11 wiring assertions ----

  // hooks.json: parses, wires PreToolUse, and every command resolves its
  // wrapper through $PLUGIN_ROOT (never a session-cwd-relative path — the X3
  // failure that silently disabled the guardrails). Each wrapper exists and is
  // executable. Shared scripts are byte-identical to their
  // plugins/<name>/hooks/*.sh sources.
  if (surfaces.hooks) {
    const hooksRel = `${out}/hooks/hooks.json`;
    try {
      const cfg = JSON.parse(contentText(files[hooksRel] ?? ''));
      const groups = cfg.hooks?.PreToolUse;
      if (!Array.isArray(groups) || !groups.length) {
        problems.push(`codex: ${hooksRel}: no PreToolUse groups — the guardrails would be unwired`);
      }
      for (const group of groups ?? []) {
        for (const entry of group.hooks ?? []) {
          const cmd = String(entry.command ?? '');
          const m = cmd.match(HOOK_COMMAND);
          if (!m || m[1] !== m[2] || cmd !== codexHookCommand(`${m[1]}.sh`)) {
            problems.push(`codex: ${hooksRel}: command ${JSON.stringify(cmd)} is not the two-shell hook command (codexHookCommand): a POSIX shell and PowerShell must both reach the wrapper through PLUGIN_ROOT (hook commands run with the session cwd — prove-out X3; Codex on Windows runs them with PowerShell)`);
            continue;
          }
          const wrapperRel = `${out}/hooks/${m[1]}.sh`;
          const launcherRel = `${out}/hooks/${m[1]}.cmd`;
          if (!(wrapperRel in files)) {
            problems.push(`codex: ${hooksRel}: command references hooks/${m[1]}.sh, which the emitter produced nothing for`);
          } else if (canCheckMode && !executableOnDisk(wrapperRel)) {
            problems.push(`codex: ${wrapperRel}: referenced by hooks.json but not executable on disk — run npm run gen`);
          }
          const launcher = contentText(files[launcherRel] ?? '');
          if (!launcher) {
            problems.push(`codex: ${hooksRel}: command references hooks/${m[1]}.cmd, which the emitter produced nothing for — the guardrail would be off on Windows`);
          } else if (!launcher.includes(`"%~dp0${m[1]}.sh"`)) {
            problems.push(`codex: ${launcherRel}: does not run ${m[1]}.sh beside it`);
          }
        }
      }
    } catch (err) {
      problems.push(`codex: ${hooksRel}: invalid JSON — ${err.message}`);
    }

    for (const f of tree.files) {
      if (!f.rel.startsWith('hooks/') || !f.rel.endsWith('.sh')) continue;
      const outRel = `${out}/hooks/shared/${f.rel.slice('hooks/'.length)}`;
      const emitted = files[outRel];
      if (!emitted) {
        problems.push(`codex: ${outRel}: shared copy of ${plugin.dir}/${f.rel} missing from the output`);
      } else if (contentText(emitted) !== f.text) {
        problems.push(`codex: ${outRel}: not byte-identical to ${plugin.dir}/${f.rel} — shared scripts must never be forked`);
      }
    }
  }

  // MCP: parses, authenticates a way Codex honors (http_headers_helper or
  // bearer_token_env_var, never both: the env-var bearer would win), and carries
  // no header-based auth — Codex never interpolates ${VAR} in headers (prove-out
  // X4), so a header here would ship an unauthenticated server.
  if (surfaces.mcp) {
    const mcpRel = `${out}/.mcp.json`;
    try {
      const parsed = JSON.parse(contentText(files[mcpRel] ?? ''));
      const servers = Object.entries(parsed.mcpServers ?? {});
      if (!servers.length) problems.push(`codex: ${mcpRel}: no mcpServers`);
      for (const [name, config] of servers) {
        const helper = config.http_headers_helper;
        if (!helper && !config.bearer_token_env_var) {
          problems.push(`codex: ${mcpRel}: server "${name}" has neither http_headers_helper nor bearer_token_env_var (the auth forms Codex honors — prove-out X4)`);
        }
        if (helper && config.bearer_token_env_var) {
          problems.push(`codex: ${mcpRel}: server "${name}" has both http_headers_helper and bearer_token_env_var — the env-var bearer wins in Codex, so the helper would never be used`);
        }
        if (helper !== undefined && (typeof helper !== 'string' || helper !== codexHelperCommand(plugin, String(config.url)))) {
          problems.push(`codex: ${mcpRel}: server "${name}" http_headers_helper ${JSON.stringify(helper)} is not the absolute-path launcher command (codexHelperCommand)`);
        }
        if (helper !== undefined) {
          for (const launcher of ['mcp/b6p-mcp-headers', 'mcp/b6p-mcp-headers.cmd']) {
            const src = plugin.tree.files.find((f) => f.rel === launcher);
            if (!src || contentText(files[`${out}/${launcher}`] ?? '') !== src.text) {
              problems.push(`codex: ${out}/${launcher}: missing or not byte-identical to ${plugin.dir}/${launcher} — the helper runs it`);
            }
          }
        }
        if (config.headersHelper !== undefined) {
          problems.push(`codex: ${mcpRel}: server "${name}" carries Claude Code's headersHelper — Codex reads http_headers_helper`);
        }
        if (config.headers !== undefined) {
          problems.push(`codex: ${mcpRel}: server "${name}" carries a "headers" block — Codex does not interpolate \${VAR} there (prove-out X4)`);
        }
      }
    } catch (err) {
      problems.push(`codex: ${mcpRel}: invalid JSON — ${err.message}`);
    }
  }

  // Agents: one TOML per source agent, Codex-legal names, structurally parsable,
  // and no hyphenated agent name left in the payload (Codex answers to the
  // underscored one — prove-out X5). Plus the install README, since the files
  // are useless without it. An empty loop and no README for a plugin without
  // agents.
  const agentFiles = tree.files.filter((f) => /^agents\/[^/]+\.md$/.test(f.rel));
  const sourceNames = agentFiles.map((f) => parseFrontmatter(f.text)?.data.name).filter(Boolean);
  for (const f of agentFiles) {
    const sourceName = parseFrontmatter(f.text)?.data.name;
    if (!sourceName) continue; // emit() already reported it
    let name;
    try {
      name = codexAgentName(sourceName, `${plugin.dir}/${f.rel}`);
    } catch (err) {
      problems.push(`codex: ${err.message}`);
      continue;
    }
    const rel = `${out}/agents/${name}.toml`;
    const text = contentText(files[rel] ?? '');
    if (!text) {
      problems.push(`codex: ${rel}: no TOML emitted for ${plugin.dir}/${f.rel}`);
      continue;
    }
    let parsed;
    try {
      parsed = parseSimpleToml(text);
    } catch (err) {
      problems.push(`codex: ${rel}: malformed TOML — ${err.message}`);
      continue;
    }
    if (parsed.name !== name) problems.push(`codex: ${rel}: name "${parsed.name}" is not the Codex-legal "${name}"`);
    if (!/^[a-z0-9_]+$/.test(String(parsed.name))) {
      problems.push(`codex: ${rel}: name "${parsed.name}" is not lowercase_underscore (Codex rejects anything else — prove-out X5)`);
    }
    if (!parsed.description) problems.push(`codex: ${rel}: no description`);
    if (!String(parsed.developer_instructions ?? '').trim()) {
      problems.push(`codex: ${rel}: developer_instructions is empty — the agent body did not survive`);
    }
    // Prose the model reads (description + instructions) must address agents by
    // the name Codex answers to. The generated comment header is exempt — it
    // cites the real source filename on purpose.
    for (const other of sourceNames) {
      for (const field of ['description', 'developer_instructions']) {
        if (String(parsed[field] ?? '').includes(other)) {
          problems.push(`codex: ${rel}: ${field} still says "${other}" — Codex only answers to "${other.replaceAll('-', '_')}" (prove-out X5)`);
        }
      }
    }
  }
  if (surfaces.agents && !(`${out}/agents/README.md` in files)) {
    problems.push(`codex: ${out}/agents/README.md missing — the TOML payload needs its install note (Codex does not register plugin agents)`);
  }

  return problems;
}

// --check structural self-test: re-emit in memory (any unmappable ref surfaces
// here as a finding, not a crash), then assert the on-disk output matches and
// honors the task-10 + task-11 contracts for every emitted plugin.
function check(plugins, ctx) {
  const problems = [];
  let files;
  try {
    files = emit(plugins, ctx);
  } catch (err) {
    problems.push(`codex: emit failed — ${err.message}`);
    return problems;
  }

  // Disk must match a fresh emit exactly (stale output = finding).
  const diskRels = new Set();
  for (const dir of [OUT_ROOT, '.agents/plugins']) {
    const abs = join(ctx.repoRoot, ...dir.split('/'));
    if (!existsSync(abs)) {
      problems.push(`codex: ${dir}/ missing — run npm run gen`);
      continue;
    }
    for (const rel of walkSorted(abs)) diskRels.add(`${dir}/${rel}`);
  }
  for (const [rel, content] of Object.entries(files)) {
    if (!diskRels.has(rel)) {
      problems.push(`codex: ${rel} missing on disk — run npm run gen`);
    } else if (readFileSync(join(ctx.repoRoot, ...rel.split('/')), 'utf8').replace(/\r\n/g, '\n') !== contentText(content).replace(/\r\n/g, '\n')) {
      problems.push(`codex: ${rel} is stale — run npm run gen`);
    }
  }
  for (const rel of diskRels) {
    if (!(rel in files)) problems.push(`codex: ${rel} on disk but not emitted — run npm run gen`);
  }

  // Exec-bit checks only make sense on POSIX (Windows has no mode bits; the
  // committed bits come from POSIX runs and are re-verified by the Linux CI).
  const canCheckMode = process.platform !== 'win32';
  const executableOnDisk = (rel) => {
    try {
      return (statSync(join(ctx.repoRoot, ...rel.split('/'))).mode & 0o111) !== 0;
    } catch {
      return false;
    }
  };

  const emitted = [...crossToolPlugins(plugins)].sort(byName);
  for (const plugin of emitted) {
    problems.push(...checkPlugin(plugin, files, diskRels, executableOnDisk, canCheckMode));
  }

  // No unrewritten variable anywhere; no allowed-tools in emitted frontmatter.
  for (const [rel, content] of Object.entries(files)) {
    const text = contentText(content);
    if (text.includes('${CLAUDE_PLUGIN_ROOT}')) {
      problems.push(`codex: ${rel}: \${CLAUDE_PLUGIN_ROOT} occurrence in output`);
    }
    if (rel.endsWith('/SKILL.md')) {
      const fm = parseFrontmatter(text);
      if (fm && 'allowed-tools' in fm.data) problems.push(`codex: ${rel}: allowed-tools survived in frontmatter`);
    }
  }

  // Every emitted .sh (wrappers + shared copies) carries the exec bit.
  if (canCheckMode) {
    for (const rel of Object.keys(files)) {
      if (rel.endsWith('.sh') && diskRels.has(rel) && !executableOnDisk(rel)) {
        problems.push(`codex: ${rel}: not executable on disk — run npm run gen`);
      }
    }
  }

  // The token itself is never interpolated by Codex, so the literal ${…} form
  // must not appear anywhere in the output (it would look wired and silently
  // authenticate with an empty bearer).
  for (const [rel, content] of Object.entries(files)) {
    if (/\$\{B6PT_TOKEN\}/.test(contentText(content))) {
      problems.push(`codex: ${rel}: \${B6PT_TOKEN} occurrence — Codex does not interpolate it (prove-out X4); the token comes from http_headers_helper or bearer_token_env_var`);
    }
  }

  // Marketplace: parses, lists exactly the emitted plugins, and each entry's
  // ./-prefixed local source path resolves to an emitted plugin dir (the
  // manifest lives right there) whose manifest name is the entry name.
  try {
    const parsed = JSON.parse(contentText(files[MARKETPLACE] ?? ''));
    const entries = Array.isArray(parsed.plugins) ? parsed.plugins : [];
    if (!Array.isArray(parsed.plugins)) problems.push(`codex: ${MARKETPLACE}: "plugins" must be an array`);
    const want = emitted.map((p) => p.name);
    const got = entries.map((e) => e?.name).sort();
    if (JSON.stringify(got) !== JSON.stringify(want)) {
      problems.push(`codex: ${MARKETPLACE}: entries [${got.join(', ')}] must equal the crossTool plugins [${want.join(', ')}]`);
    }
    for (const entry of entries) {
      const label = `entry "${entry?.name}"`;
      const path = entry?.source?.path;
      if (entry?.source?.source !== 'local' || !String(path ?? '').startsWith('./')) {
        problems.push(`codex: ${MARKETPLACE}: ${label} source must be {source:"local", path:"./…"} (the prove-out-proven shape), got ${JSON.stringify(entry?.source)}`);
        continue;
      }
      const resolved = `${String(path).slice(2)}/.codex-plugin/plugin.json`;
      if (!(resolved in files)) {
        problems.push(`codex: ${MARKETPLACE}: ${label} source path "${path}" does not hold an emitted .codex-plugin/plugin.json`);
        continue;
      }
      let manifestName;
      try {
        manifestName = JSON.parse(contentText(files[resolved])).name;
      } catch {
        continue; // Already reported as invalid JSON by checkPlugin.
      }
      if (entry.name !== manifestName) {
        problems.push(`codex: ${MARKETPLACE}: ${label} must match the plugin manifest name "${manifestName}"`);
      }
    }
  } catch (err) {
    problems.push(`codex: ${MARKETPLACE}: invalid JSON — ${err.message}`);
  }

  return problems;
}

export default {
  name: 'codex',
  outputDirs: [OUT_ROOT, '.agents/plugins'],
  emit,
  check,
};
