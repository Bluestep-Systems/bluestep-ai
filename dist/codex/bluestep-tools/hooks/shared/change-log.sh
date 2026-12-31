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
#     The command is read as its shell reads it, and each push is paired with its own result. A
#     false publish is worse than a lost one, so in doubt nothing is logged: a loop, a push in the
#     background, a result sent to a file, a command that may print an old result (cat). The
#     close-out names the pushes the log lacks;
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
// null when the output is too big, or too full of broken JSON, to read safely.
function b6pResults(s) {
  const text = String(s || "");
  if (text.length > 200000) return null;
  const out = [];
  let broken = 0;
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
    if (!o && ++broken > 200) return null;
    if (o && ("pushed" in o || "cancelled" in o || ("error" in o && "errors" in o))) out.push(o);
    i = o ? end : i + 1;
  }
  return out;
}

// Reads a command line as its shell does: { cmds, amp }, or null when it does not parse. A cmd is
// { w: words, piped }; a word is { v: value, q: starts with a quote }. In a value, "$" stands for
// anything the shell fills in. Commands inside (...) and $(...) come out as commands of their own;
// comments, heredoc bodies and redirect targets are dropped ("<" stays as a word). amp: something runs in the background.
function readCommand(text, ps) {
  const s = ps ? text.replace(/@(["\x27])[ \t]*\r?\n[\s\S]*?\n\1@/g, "\x27_\x27")
    : text.replace(/<<-?[ \t]*(["\x27\\]?)(\w+)\1([^\n]*)\n(?:[\s\S]*?\n)??[ \t]*\2(?=\r?\n|[)]|$)/g, " $3");
  const esc = ps ? "`" : "\\";
  const cmds = [];
  let i = 0, amp = false;
  const list = (close) => {
    let w = [], cur = null, piped = false, target = false;
    const add = (v, q) => { if (!cur) cur = { v: "", q: !!q }; cur.v += v; };
    const word = () => { if (cur && !target) w.push(cur); if (cur) target = false; cur = null; };
    const end = (sep) => { word(); if (w.length) cmds.push({ w, piped }); w = []; target = false; piped = sep === "|"; };
    while (i < s.length) {
      const c = s[i], n = s[i + 1];
      if (c === close) { end(""); i++; return; }
      if (c === esc) { i += 2; if (n === "\r") i++; else if (n !== "\n") add(n || ""); }
      else if (c === "\x27") {
        const e = s.indexOf(c, i + 1);
        if (e < 0) throw 0;
        add(s.slice(i + 1, e), true); i = e + 1;
      } else if (c === "\"") {
        add("", true);
        for (i++; s[i] !== "\""; ) {
          if (i >= s.length) throw 0;
          if (s[i] === esc && (ps || /["\\$`\n]/.test(s[i + 1] || ""))) { add(s[i + 1] || ""); i += 2; }
          else if (s[i] === "$" && s[i + 1] === "(") { add("$"); i += 2; list(")"); }
          else if (s[i] === "`") { add("$"); i++; list("`"); }
          else add(s[i++]);
        }
        i++;
      } else if (c === "$" && n === "(") { add("$"); i += 2; list(")"); }
      else if (c === "$" && n === "{") { const e = s.indexOf("}", i); if (e < 0) throw 0; add("$"); i = e + 1; }
      else if (c === "`") { add("$"); i++; list("`"); }
      else if (c === "(") { end(""); i++; list(")"); }
      else if (c === ")") throw 0;
      else if (ps && c === "<" && n === "#") { const e = s.indexOf("#>", i); if (e < 0) throw 0; i = e + 2; }
      else if (c === "#" && !cur) { while (i < s.length && s[i] !== "\n") i++; }
      else if (c === ">" || c === "<" || (c === "&" && n === ">")) {
        if (cur && /^[\d*]$/.test(cur.v)) cur = null;
        word();
        const at = i;
        while (/[<>&|]/.test(s[i] || "")) i++;
        // A file fed in: leave a mark, so a command that reads it does not look like one that reads a pipe.
        if (s.slice(at, i) === "<") w.push({ v: "<", q: false });
        target = true;
      } else if (c === ";" || c === "\n" || (ps && (c === "{" || c === "}"))) { end(";"); i++; }
      else if (c === "|") { i += n === "|" || n === "&" ? 2 : 1; end(n === "|" ? ";" : "|"); }
      else if (c === "&") {
        if (n === "&") i++;
        else if (!ps || cur || w.length) amp = true;
        i++;
        end(";");
      } else if (/\s/.test(c)) { word(); i++; }
      else { add(c); i++; }
    }
    if (close) throw 0;
    end("");
  };
  try { list(""); } catch (e) { return null; }
  return { cmds, amp };
}

const LOOPS = /^(for|while|until|foreach|foreach-object|%|do)$/i;
const CD = /^(cd|chdir|sl|pushd|popd|(set|push|pop)-location)$/i;
// Commands that never print a push result by themselves. Any other one may (cat, node, a script).
const QUIET = /^(echo|printf|yes|write-(output|host)|export|set|unset|true|false|exit|return|test|\[|wait|sleep|start-sleep|date|mkdir|new-item|ls|dir|pwd|for|foreach|in|done|fi|\})$/i;
const GIT = /^(add|commit|status|push|pull|fetch|checkout|switch|rev-parse|tag)$/;

function isQuiet(c, ps) {
  const v = c.w.map((x) => x.v);
  const name = v[0].toLowerCase();
  const args = v.slice(1);
  const operands = args.filter((a) => !/^-/.test(a));
  if (args.some((a) => /\{[\s\S]*pushed/.test(a))) return false;
  if (QUIET.test(name) || CD.test(name)) return true;
  if (ps && (c.w[0].q || /^\$[\w:.?]*$/.test(name))) return !/\{[\s\S]*pushed/.test(v[0]);
  if (name === "git") return GIT.test((args[0] === "-C" ? args[2] : args[0]) || "");
  if (name === "npm") return /^(ci|install|test|run (build|test|lint))$/.test(operands.slice(0, 2).join(" "));
  if (name === "cat") return !args.length;
  if (!c.piped) return false;
  // Fed by a pipe: fine while it reads the pipe and not a file.
  if (/^(head|tail)$/.test(name)) return operands.every((a) => /^\d+$/.test(a));
  if (/^(grep|sed|jq)$/.test(name)) return operands.length < 2;
  return /^(tee|tee-object|select-object|select-string|out-string|convertfrom-json|convertto-json|foreach-object)$/.test(name);
}

// The b6p pushes of a command line, each as its words, and what else the line does. null: in doubt.
function readPushes(text, ps, depth) {
  const r = readCommand(text, ps);
  if (!r || depth > 3) return null;
  const all = { pushes: [], amp: r.amp, loop: false, cd: false, other: false };
  for (const c of r.cmds) {
    let w = c.w;
    // Skip what stands before the command: assignments, keywords, wrappers.
    for (;;) {
      const v = w.length ? w[0].v : "";
      if (w.length && !w[0].q && LOOPS.test(v)) all.loop = true;
      if (ps && /^\$[\w:]+$/.test(v) && w[1] && /^\+?=$/.test(w[1].v)) w = w.slice(2);
      else if (ps && /^\$[\w:]+\+?=./.test(v)) w = [{ v: v.replace(/^[^=]*=/, ""), q: false }].concat(w.slice(1));
      else if (w.length && !w[0].q && (/^(do|then|else|elif|if|while|until|try|catch|finally|time|!|\{|exec|command|env|nohup)$/.test(v) ||
        (!ps && /^\w+\+?=/.test(v)))) w = w.slice(1);
      else if (v === "timeout" && w[1] && /^\d+[smh]?$/.test(w[1].v)) w = w.slice(2);
      else break;
    }
    if (!w.length) continue;
    const exe = w[0].v.split(/[\\/]/).pop().toLowerCase().replace(/\.exe$/, "");
    if (exe === "b6p" || exe === "b6p-legacy") {
      const verbs = w.slice(1).map((x) => x.v).filter((v) => !/^-/.test(v));
      if (verbs[verbs[0] === "script" ? 1 : 0] === "push") all.pushes.push(w);
      else if (verbs.slice(0, 2).some((v) => /push|publish|deploy/.test(v))) return null;
      else all.other = true;
    } else if (/^(bash|sh|zsh|wsl|pwsh|powershell)$/.test(exe)) {
      // A script in quotes after -c (bash -lc, wsl.exe -e bash -lc, pwsh -Command): read it the same way.
      const k = w.findIndex((x) => /^-(\w*c|command)$/i.test(x.v));
      const inner = k > 0 && w.length === k + 2 ? readPushes(w[k + 1].v, /^(pwsh|powershell)$/.test(exe), depth + 1) : null;
      if (!inner) return null;
      all.pushes.push(...inner.pushes);
      for (const f of ["amp", "loop", "cd", "other"]) all[f] = all[f] || inner[f];
      if (w.some((x) => x.v === "--cd")) all.cd = true;
    } else {
      if (!isQuiet({ w, piped: c.piped }, ps)) return null;
      if (CD.test(w[0].v)) all.cd = true;
    }
  }
  return all;
}

// [org, component] when --file or --root names exactly one component folder, else null. cwd: the
// session folder, for a path that names no U###### of its own; null when it cannot be trusted.
function pushedFolder(w, cwd) {
  const found = {};
  w.forEach((x, i) => {
    const m = x.v.match(/^--(?:file|root)(?:=([\s\S]*))?$/);
    if (!m) return;
    const given = m[1] !== undefined ? m[1] : (w[i + 1] || { v: "" }).v;
    const own = /(?:^|[\\/])U\d+[\\/]/.test(given);
    const full = own ? given : cwd && !/^~|[$`]/.test(given) ? path.resolve(String(cwd), given) : "";
    const p = full.split("\\").join("/").match(/(?:^|\/)(U\d+)\/([^/]+)/);
    // A variable or a pattern is not a component name, and ".." may lead to another one.
    found[p ? p[1] + "/" + p[2] : ""] = p && !/[$`*?{%]/.test(p[2]) && !/(^|\/)\.\.?(\/|$)/.test(full.split("\\").join("/")) ? [p[1], p[2]] : null;
  });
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
    const line = readPushes(cmd, tool === "PowerShell", 0);
    if (!results || !line || !line.pushes.length) return;
    let pairs = [];
    if (line.pushes.length > 1) {
      // Results pair with pushes by position, so each push must have run once, in order, printed its
      // result, and named its own folder. Nothing else in the line may print a result.
      if (line.amp || line.loop || line.other || results.length !== line.pushes.length) return;
      pairs = line.pushes.map((w, i) => [pushedFolder(w, null), w, results[i]]);
      if (pairs.some((p) => !p[0])) return;
    } else {
      const own = results.filter((r) => "pushed" in r);
      if (own.length === 1) pairs = [[pushedFolder(line.pushes[0], line.cd ? null : d.cwd), line.pushes[0], own[0]]];
    }
    // b6p 0.9+: only a non-null publishedSha means something went live (a refused publish still
    // reports pushed:true, and --message alone implies a snapshot).
    const sha = (v) => (typeof v === "string" && v ? v : null);
    const all = [];
    for (const [folder, w, out] of pairs) {
      if (!folder || !roles[folder[0]] || out.pushed !== true) continue;
      // b6p 0.8 (b6p-legacy) prints historyRecorded and none of the git fields. A result with neither
      // was cut on the way (jq): it does not say whether the push went live.
      const legacy = !("publishedSha" in out);
      if (legacy && !("historyRecorded" in out)) continue;
      const published = legacy ? w.some((x) => /^--(snapshot|message)(=|$)/.test(x.v)) : !!sha(out.publishedSha);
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
