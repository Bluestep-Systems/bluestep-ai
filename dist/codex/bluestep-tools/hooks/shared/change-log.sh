#!/bin/bash
# change-log: record platform writes for /b6p-propagate. PostToolUse, Claude Code only.
#
# Not a guardrail: it never blocks, never asks, and never prints (stdout or stderr). Every path
# ends in `exit 0`. It writes only in a workspace that turned the flow on: the first
# `.bluestep/project.json` found walking up from the session folder. Each logged write becomes
# one JSON line appended to `.bluestep/changes.jsonl` next to that file; the line format is in
# skills/b6p-propagate/references/change-log.md.
#
# What it logs (in an org listed in project.json):
#   - a gateway invoke_org_tool call whose inner tool is not a read (PostToolUse only: an MCP error
#     result goes to PostToolUseFailure and wrote nothing);
#   - a `b6p ... push` (`b6p script push`, the deprecated top-level `b6p push`, or `b6p-legacy push`,
#     b6p 0.8.2 for orgs without the git-only release) run through Bash or PowerShell whose --json
#     result says pushed:true. A b6p 0.8 result (no publishedSha and no error field) is a publish
#     when the command asked for one (--snapshot or --message). Otherwise it is a publish only when
#     the result names the published commit (publishedSha); a push whose build or publish was refused or failed
#     still committed the draft, so it is logged as a draft. Also on PostToolUseFailure: b6p 1.0
#     exits 1 when the draft was pushed but not built or not published, and Claude Code reports any
#     non-zero exit there, with the output inside `error` after an `Exit code N` line. A failed
#     command's {"error","errors"} document has no pushed key and is not logged. The `if` filter in
#     hooks.json is `*b6p*`, so b6p-legacy, a full path and a compound command all reach this script.
#     Each push in a command is paired with its own result; when that is not possible (a loop over
#     components, a result sent to a file), nothing is logged and the close-out names the push;
#   - a browser javascript_tool script holding a GraphQL mutation (org mapped later by host).
#
# Needs node (the machine setup installs it). Without node, or on any parse or write error, it
# logs nothing and lets the call through; /b6p-propagate's dependency walk is the net for missed
# writes. Unlike the guardrails it does not use lib/hook-input.sh, whose no-parser path blocks.

INPUT=$(cat 2>/dev/null) || exit 0

# Cheap filter before starting node: most Bash calls are not b6p pushes.
case "$INPUT" in
  *invoke_org_tool* | *b6p* | *mutation*) ;;
  *) exit 0 ;;
esac

command -v node >/dev/null 2>&1 || exit 0

printf '%s' "$INPUT" 2>/dev/null | node -e '
const fs = require("fs");
const path = require("path");
let raw = "";
process.stdin.on("data", (c) => (raw += c)).on("end", () => {
  try { run(JSON.parse(raw)); } catch (e) { /* fail open: never block, never print */ }
});

const READ_PREFIXES = ["list_", "get_", "describe_", "lookup_", "read_", "find_", "inspector", "run_", "trigger_", "available_", "graphql_query"];
// Write tools of both platform release lines: inner tool -> [type, op]. Anything else -> unknown.
const WRITE_TOOLS = {
  form: ["form", "change"], batch_fields: ["field", "change"], field: ["field", "change"],
  option_list: ["option_list", "change"], option_list_item: ["option_list", "change"],
  create_option_list: ["option_list", "create"], update_option_list: ["option_list", "change"],
  view: ["view", "change"], update_view_criterion: ["view", "change"], create_mefr: ["mefr", "create"],
  record_type: ["record_type", "change"], delete_record_type: ["record_type", "delete"],
  attach_category_forms: ["record_type", "wire"], folder: ["folder", "change"], document_folder: ["folder", "change"],
  create_script: ["script", "create"], update_script: ["script", "change"], write_script_draft: ["script", "change"],
  script_forms: ["script", "wire"], script_queries: ["script", "wire"], script_field_access: ["script", "wire"],
  script_record_types: ["script", "wire"], add_forms: ["script", "wire"], remove_forms: ["script", "wire"],
  add_queries: ["script", "wire"], remove_queries: ["script", "wire"], add_field_access: ["script", "wire"],
  remove_field_access: ["script", "wire"], add_record_types: ["script", "wire"], remove_record_types: ["script", "wire"],
  set_category_requirement: ["script", "wire"], set_permissions: ["permission", "change"],
  grant_permission: ["permission", "change"], revoke_permission: ["permission", "change"],
  form_permission: ["permission", "change"], reorder_form_fields: ["form", "change"], update_pagelet: ["form", "change"],
};

function findConfig(start) {
  let dir = path.resolve(start || process.cwd());
  for (;;) {
    const f = path.join(dir, ".bluestep", "project.json");
    if (fs.existsSync(f)) return f;
    const up = path.dirname(dir);
    if (up === dir) return null;
    dir = up;
  }
}

function normOrg(o) {
  const m = String(o || "").match(/^U?(\d+)$/i);
  return m ? "U" + m[1] : null;
}

function firstTopId(o, depth) {
  if (!o || typeof o !== "object" || depth > 6) return null;
  if (typeof o.topId === "string") return o.topId;
  for (const v of Object.values(o)) { const r = firstTopId(v, depth + 1); if (r) return r; }
  return null;
}

// Class part of a topId per type, to pick the created object out of a response that names others.
const CLASS_PREFIX = { form: "1000001_", field: "1000101_", view: "1000019_", option_list: "1000012_", record_type: "1000003_" };

function allTopIds(o, prefix, depth, out) {
  if (!o || typeof o !== "object" || depth > 6) return out;
  if (typeof o.topId === "string" && o.topId.startsWith(prefix) && out.indexOf(o.topId) < 0) out.push(o.topId);
  for (const v of Object.values(o)) allTopIds(v, prefix, depth + 1, out);
  return out;
}

function findTopId(o, prefix, depth) {
  if (!o || typeof o !== "object" || depth > 6) return null;
  if (typeof o.topId === "string" && o.topId.startsWith(prefix)) return o.topId;
  for (const v of Object.values(o)) { const r = findTopId(v, prefix, depth + 1); if (r) return r; }
  return null;
}

// A create-or-update tool: create when it says so, or names a parent and no own id.
function isCreate(inner, a) {
  if (typeof a.action === "string") return a.action.toUpperCase() === "CREATE";
  if (inner === "view") return !a.viewId && !!a.formId;
  if (inner === "option_list") return !a.listId && !!a.name;
  if (inner === "record_type") return !a.recordTypeId && !!a.parentId;
  return false;
}

function fidOf(id, args) {
  const m = String(id || "").match(/__FID_([A-Za-z0-9_]+)/);
  if (m) return m[1];
  const alt = (args && Array.isArray(args.altIds) ? args.altIds : []).find((a) => a && a.key === "FID");
  return alt ? String(alt.value) : null;
}

// Every b6p result document in the output, in order: a push result, a failed command, a cancelled one.
function b6pResults(s) {
  const text = String(s || "");
  const out = [];
  for (let i = text.indexOf("{"); i >= 0; i = text.indexOf("{", i)) {
    let depth = 0, str = false, end = -1;
    for (let k = i; k < text.length && end < 0; k++) {
      const c = text[k];
      if (str) { if (c === "\\") k++; else if (c === "\"") str = false; }
      else if (c === "\"") str = true;
      else if (c === "{") depth++;
      else if (c === "}" && --depth === 0) end = k + 1;
    }
    let o = null;
    if (end > 0) { try { o = JSON.parse(text.slice(i, end)); } catch (e) { o = null; } }
    if (o && ("pushed" in o || "cancelled" in o || ("error" in o && "errors" in o))) out.push(o);
    i = o ? end : i + 1;
  }
  return out;
}

// The simple commands inside a command line that are a b6p push. Quoted text is hidden while looking,
// so a commit message that says "b6p push" does not count; a quoted path to the binary does.
function pushParts(cmd, esc) {
  const parts = [];
  let raw = "", bare = "", quoted = "", q = "";
  const flush = () => {
    if (/(?:^|[\s\/\\({=`])b6p(?:-legacy)?(?:\.exe)?\s(?:[\s\S]*\s)?push(?:[\s)`]|$)/i.test(bare)) parts.push(raw);
    raw = bare = "";
  };
  for (let i = 0; i < cmd.length; i++) {
    const c = cmd[i];
    if (c === esc && q !== "\x27") {
      const pair = c + (cmd[++i] || "");
      raw += pair;
      if (q) quoted += pair; else bare += " ";
    } else if (q) {
      raw += c;
      if (c !== q) { quoted += c; continue; }
      bare += /(?:^|[\\\/])b6p(?:-legacy)?(?:\.exe)?$/i.test(quoted) ? " b6p " : " _ ";
      q = "";
    } else if (c === "\"" || c === "\x27") {
      raw += c; q = c; quoted = "";
    } else if (c === ";" || c === "|" || c === "\n" || (c === "&" && cmd[i - 1] !== ">" && cmd[i + 1] !== ">")) {
      flush();
    } else { raw += c; bare += c; }
  }
  flush();
  return parts;
}

// [org, component] when the text names exactly one component folder in --file or --root, else null.
function pushedFolder(text, cwd) {
  const found = {};
  for (const p of text.matchAll(/--(?:file|root)(?:\s+|=)(?:"([^"]+)"|\x27([^\x27]+)\x27|(\S+))/g)) {
    const given = String(p[1] || p[2] || p[3] || "");
    // A path relative to a component folder names no U######: read it against the session folder.
    const full = /(?:^|[\\/])U\d+[\\/]/.test(given) || !cwd ? given : path.resolve(String(cwd), given);
    const m = full.split("\\").join("/").match(/(?:^|\/)(U\d+)\/([^/]+)/);
    // A shell variable is not a component name (a loop over components).
    if (m) found[m[1] + "/" + m[2]] = /[$`]/.test(m[2]) ? null : [m[1], m[2]];
  }
  const all = Object.values(found);
  return all.length === 1 ? all[0] : null;
}

function run(d) {
  const cfgFile = findConfig(d.cwd);
  if (!cfgFile) return;
  const cfg = JSON.parse(fs.readFileSync(cfgFile, "utf8"));
  const roles = {};
  if (cfg.source && cfg.source.org) roles[normOrg(cfg.source.org)] = ["source", cfg.source.name || null];
  for (const t of cfg.targets || []) if (t && t.org) roles[normOrg(t.org)] = ["target", t.name || null];

  const tool = String(d.tool_name || "");
  const input = d.tool_input || {};
  // A failed call wrote nothing, except a b6p script push that exited 1 after going live.
  if (d.hook_event_name === "PostToolUseFailure" && tool !== "Bash" && tool !== "PowerShell") return;
  let e = null;
  let more = [];

  if (/__invoke_org_tool$/.test(tool) && /bluestep-gateway/.test(tool)) {
    const inner = String(input.tool || "");
    if (!inner || READ_PREFIXES.some((p) => inner.startsWith(p))) return;
    const org = normOrg(input.org);
    if (!org || !roles[org]) return;
    const resp = Array.isArray(d.tool_response) ? d.tool_response : [];
    let body = null;
    try { body = JSON.parse((resp[0] && resp[0].text) || "null"); } catch (err) { body = null; }
    // A refused call wrote nothing; a batch that also returns data applied its other items.
    if (body && (body.error || (body.errors && !body.data))) return;
    // Some tools nest their arguments under their own name ({ form: {...} }, { view: {...} }).
    const raw = input.arguments || {};
    const args = raw[inner] && typeof raw[inner] === "object" && !Array.isArray(raw[inner])
      ? Object.assign({}, raw, raw[inner]) : raw;
    let [type, op] = WRITE_TOOLS[inner] || ["unknown", "unknown"];
    if (op === "change" && isCreate(inner, args)) op = "create";
    // The id of the object itself: never the parent id a create names (the formId of a new view or field).
    const own = { script: args.scriptId, form: args.formId, field: args.fieldId, option_list: args.listId,
      view: args.viewId, record_type: args.recordTypeId, permission: args.objectId }[type];
    const created = CLASS_PREFIX[type] ? findTopId(body && body.data, CLASS_PREFIX[type], 0) : null;
    // A create of a typed class takes only an id of that class: null beats the id of another object.
    const fallback = CLASS_PREFIX[type] ? null : firstTopId(body && body.data, 0);
    const objId = (op === "create" ? created || fallback : own || args.scriptId ||
      args.objectId || firstTopId(body && body.data, 0)) || null;
    e = { org, source: "gateway", tool: inner, op, type, objId,
      name: args.name || args.displayName || args.mefrName || null, fid: fidOf(objId, args) };
    // A field create can add several fields: one entry each, named when the counts match.
    if (type === "field" && op === "create") {
      const ids = allTopIds(body && body.data, CLASS_PREFIX.field, 0, []);
      const items = Array.isArray(args.fields) ? args.fields : [args];
      const names = items.map((f) => (f && (f.name || f.label)) || null);
      if (ids.length) {
        const all = ids.map((id, i) => Object.assign({}, e, { objId: id, name: ids.length === names.length ? names[i] : null,
          fid: ids.length === names.length && items[i] && items[i].formulaId ? String(items[i].formulaId) : fidOf(id, {}) }));
        e = all[0]; more = all.slice(1);
      }
    }
  } else if (tool === "Bash" || tool === "PowerShell") {
    const cmd = String(input.command || "");
    if (!/\bb6p\b[\s\S]*\bpush\b/.test(cmd)) return;
    const text = (d.tool_response && d.tool_response.stdout) || (typeof d.error === "string" ? d.error : "");
    const results = b6pResults(text);
    const parts = pushParts(cmd, tool === "PowerShell" ? "`" : "\\");
    let pairs = [];
    if (parts.length > 1) {
      // Several pushes: only when each one printed its result, so a failed one never takes the next result.
      if (results.length === parts.length) pairs = parts.map((p, i) => [pushedFolder(p, d.cwd), p, results[i]]);
    } else {
      // One push, or one inside a quoted script (bash -c): it must have printed exactly one push result.
      const own = results.filter((r) => "pushed" in r);
      const part = parts[0] || cmd;
      if (own.length === 1) pairs = [[pushedFolder(part, d.cwd) || pushedFolder(cmd, d.cwd), part, own[0]]];
    }
    // b6p 0.9+: only a non-null publishedSha means something went live (a refused publish still
    // reports pushed:true, and --message alone implies a snapshot).
    const sha = (v) => (typeof v === "string" && v ? v : null);
    const all = [];
    for (const [folder, part, out] of pairs) {
      if (!folder || !roles[folder[0]] || out.pushed !== true) continue;
      // b6p 0.8 (b6p-legacy) prints historyRecorded and none of the git fields.
      const legacy = !("publishedSha" in out) && !("error" in out);
      const published = legacy ? /--(snapshot|message)\b/.test(part) : !!sha(out.publishedSha);
      all.push({ org: folder[0], source: "b6p", tool: "b6p push", op: published ? "publish" : "draft",
        type: "script", objId: null, name: folder[1], fid: null,
        commitSha: sha(out.commitSha), buildCommitSha: sha(out.buildCommitSha), publishedSha: sha(out.publishedSha) });
    }
    if (!all.length) return;
    e = all[0]; more = all.slice(1);
  } else if (/__(javascript_tool|browser_batch)$/.test(tool)) {
    const js = String(input.text || "") + (Array.isArray(input.actions) ? input.actions
      .filter((a) => a && a.name === "javascript_tool").map((a) => String((a.input && a.input.text) || "")).join("\n") : "");
    const mm = js.match(/\bmutation\b[^{]*\{\s*([A-Za-z_]\w*)/);
    if (!mm) return;
    const resp = Array.isArray(d.tool_response) ? d.tool_response.map((r) => (r && r.text) || "").join("\n") : "";
    const host = (resp.match(/captured at origin (https?:\/\/[^\s)]+)/) || [])[1] || null;
    e = { org: null, host, source: "gql", tool: mm[1], op: "unknown", type: "unknown", objId: null, name: null, fid: null };
  } else {
    return;
  }

  const at = new Date().toISOString();
  const lines = [e].concat(more).map((x) => {
    const role = x.org ? roles[x.org] : null;
    return JSON.stringify(Object.assign({ v: 1, kind: "entry",
      id: at + "-" + require("crypto").randomBytes(2).toString("hex"), at, session: d.session_id || null }, x, {
      role: role ? role[0] : null, target: role && role[0] === "target" ? role[1] : null, surface: "claude-code" })) + "\n";
  });
  fs.appendFileSync(path.join(path.dirname(cfgFile), "changes.jsonl"), lines.join(""));
}
' 2>/dev/null
exit 0
