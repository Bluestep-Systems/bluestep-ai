#!/usr/bin/env node
/**
 * Says whether a component repo sends its own GraphQL (`node direct-gql.mjs my-component`). Gate 3c
 * of `/bluestep-one:build`, and the check the push hook runs.
 *
 * Why: component code reaches data only through its host (rule R-16). A request of the
 * component's own to `/gql` gives up the viewer's rights, the offline queue and the conflict
 * prompt. A gap in the host is reported, never worked around.
 *
 * It reads the source files under `src` with comments removed, and leaves out test files
 * (`*.test.*`) and the folders `test/`, `tests/`, `fixtures/`, `types/` and dot folders. Each hit
 * is `{ file, line, kind, call }`:
 *   - request: a string that names the `/gql` path (any method). Call: `HEAD /gql` (the method a
 *     `method:` after it names), or `/gql`.
 *   - helper: a call to `gql(`, `gqlRead(`, `gqlWrite(`, `graphql(`, or a `gql` tagged template.
 *     Call: the first root field of the document it is given, or the helper's name.
 *   - document: a string that opens with `query`, `mutation` or `subscription` and a brace, or that
 *     names a root field a component has no reason to name (ROOT_FIELDS). Catches a document built
 *     from parts when one part is a literal. Call: its first root field (`document` when the
 *     literal is only the opening part).
 *   - helper-file: a `gql.*` file under `src`, or a row of the README's *Copied* table whose source
 *     is one. Call: `helper file`.
 * `/api/v1/uploads` and a component's own `/b/` endpoint are not hits.
 *
 * A hit passes when a row of the README's `## Direct calls` table (`| File | Call | Why | Ask |
 * Date |`) names its file and call and has an ask and a date. A row with no ask or no date passes
 * nothing; a row that matches no hit is stale. Both fail the run, so the table only shrinks.
 *
 * The baseline, for a repo that already holds direct calls: `--baseline` writes the hits no row
 * passes to `.direct-gql-baseline.json` (`{ written, until, hits: [{ file, kind, call }] }`), with
 * `until` at most 60 days after `written` (`--until <date>` picks an earlier one). Until that date a
 * hit in the file passes; after it the file is ignored and `--baseline` refuses to write a new one.
 * Run again on a live baseline, it only drops the hits that are gone.
 *
 * Exit 0 when every hit passes, 1 when one does not (the message names each), 2 on a usage error
 * or a repo with no `src`. `--json` prints the result as JSON. `--root <dir>` checks another
 * workspace (the tests).
 */

import { existsSync, readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { parseCopies } from "./copies.mjs";
import { literals, stripComments, walk } from "./lib/source-scan.mjs";

export const BASELINE = ".direct-gql-baseline.json";
export const BASELINE_MAX_DAYS = 60;
export const ROOT_FIELDS = ["remoteObjects", "formRows", "createFormRow", "updateFormRow", "deleteFormRow", "setFieldData", "relateQuery"];

const ROOT_FIELD = new RegExp(`\\b(${ROOT_FIELDS.join("|")})\\b`);
const OPERATION = /^\s*(?:query|mutation|subscription)\b[^{}]*\{\s*(?:[A-Za-z_]\w*\s*:\s*)?([A-Za-z_]\w*)?/;
const GQL_PATH = /\/gql(?![\w-])/;
const HELPER = /\b(gql|gqlRead|gqlWrite|graphql)\s*(\(|`)/g;
const NOT_READ = /(^|\/)(test|tests|fixtures|types)\//;
const HELPER_FILE = /(^|\/)gql\.[^/]+$/;

const rel = (repo, file) => path.relative(repo, file).split(path.sep).join("/");
const norm = (text) => String(text ?? "").trim().replace(/^\.\//, "").replace(/\s+/g, " ").toLowerCase();
const keyOf = (hit) => `${norm(hit.file)}\u0000${norm(hit.call)}`;
const DATE = /^\d{4}-\d{2}-\d{2}$/;
const dayNumber = (date) => Date.parse(`${date}T00:00:00Z`) / 86400000;

/** The call a document string names: its first root field, or a ROOT_FIELDS name it holds. null when it is no document. */
export function documentCall(body) {
  const op = OPERATION.exec(body);
  if (op) return op[1] ?? "document";
  const field = ROOT_FIELD.exec(body);
  return field ? field[1] : null;
}

/** The hits in one file's text, its path given repo-relative. */
export function scanText(file, text) {
  const code = stripComments(text);
  const strings = literals(code);
  const hits = [];
  const add = (line, kind, call) => {
    if (!hits.some((h) => h.line === line && h.kind === kind && h.call === call)) hits.push({ file, line, kind, call });
  };
  // The code with each literal's body blanked (quotes and line breaks kept), for the helper calls.
  let bare = code;
  for (const s of strings) {
    const inner = code.slice(s.start + 1, s.end - 1).replace(/[^\n]/g, " ");
    bare = bare.slice(0, s.start + 1) + inner + bare.slice(s.end - 1);
  }
  const lineAt = (index) => code.slice(0, index).split("\n").length;

  for (const s of strings) {
    if (GQL_PATH.test(s.body)) {
      const after = code.slice(s.end, s.end + 300);
      const stop = after.search(/\/gql(?![\w-])|\bfetch\s*\(/);
      const method = /\bmethod\s*:\s*["'`](\w+)["'`]/.exec(stop < 0 ? after : after.slice(0, stop));
      add(s.line, "request", method ? `${method[1].toUpperCase()} /gql` : "/gql");
    }
    const call = documentCall(s.body);
    if (call) add(s.line, "document", call);
  }
  for (const m of bare.matchAll(HELPER)) {
    const argAt = m.index + m[0].length - (m[2] === "`" ? 1 : 0);
    const first = m[2] === "`"
      ? strings.find((s) => s.start === argAt)
      : strings.find((s) => s.start >= argAt && /^\s*$/.test(code.slice(argAt, s.start)));
    add(lineAt(m.index), "helper", (first && documentCall(first.body)) || m[1]);
  }
  return hits;
}

/** The rows of the README's "Direct calls" table: `{ file, call, why, ask, date, line }`, in order. null with no such heading. */
export function parseDirectCalls(readme) {
  const lines = readme.split(/\r?\n/);
  const start = lines.findIndex((line) => /^#{1,6}\s+Direct calls\b/i.test(line));
  if (start < 0) return null;
  const rows = [];
  for (let i = start + 1; i < lines.length; i++) {
    const line = lines[i];
    if (/^#{1,6}\s/.test(line)) break;
    if (!line.trim().startsWith("|")) continue;
    const cells = line.trim().replace(/^\|/, "").replace(/\|$/, "").split("|").map((c) => c.trim().replace(/^`(.*)`$/, "$1").trim());
    if (cells.length < 2 || /^:?-+:?$/.test(cells[0]) || /^file$/i.test(cells[0])) continue;
    rows.push({ file: cells[0], call: cells[1] ?? "", why: cells[2] ?? "", ask: cells[3] ?? "", date: cells[4] ?? "", line: i + 1 });
  }
  return rows;
}

/** Every hit in a repo's `src`, plus the helper files its README's Copied table names. */
export function findHits(repo) {
  const hits = [];
  for (const file of walk(path.join(repo, "src"))) {
    const name = rel(repo, file);
    if (NOT_READ.test(name) || /\.test\.[^/]+$/.test(name)) continue;
    if (HELPER_FILE.test(name)) hits.push({ file: name, line: 1, kind: "helper-file", call: "helper file" });
    hits.push(...scanText(name, readFileSync(file, "utf8")));
  }
  const readme = path.join(repo, "README.md");
  if (existsSync(readme)) {
    for (const row of parseCopies(readFileSync(readme, "utf8")) ?? []) {
      const copy = row.copy.replace(/^\.\//, "");
      if (HELPER_FILE.test(row.source) && !hits.some((h) => h.kind === "helper-file" && h.file === copy)) {
        hits.push({ file: copy, line: 1, kind: "helper-file", call: "helper file" });
      }
    }
  }
  return hits;
}

/** The repo's baseline: `{ state: "none" | "live" | "expired" | "invalid", written, until, hits, detail }`. */
export function readBaseline(repo, today) {
  const file = path.join(repo, BASELINE);
  if (!existsSync(file)) return { state: "none", hits: [] };
  let value;
  try {
    value = JSON.parse(readFileSync(file, "utf8"));
  } catch {
    return { state: "invalid", hits: [], detail: `${BASELINE} is not JSON` };
  }
  const { written, until } = value ?? {};
  const hits = Array.isArray(value?.hits) ? value.hits : [];
  if (!DATE.test(String(written)) || !DATE.test(String(until))) return { state: "invalid", hits: [], detail: `${BASELINE} needs "written" and "until" dates (YYYY-MM-DD)` };
  if (dayNumber(until) - dayNumber(written) > BASELINE_MAX_DAYS) return { state: "invalid", written, until, hits: [], detail: `${BASELINE} runs past ${BASELINE_MAX_DAYS} days after it was written` };
  if (dayNumber(today) > dayNumber(until)) return { state: "expired", written, until, hits: [], detail: `${BASELINE} expired on ${until}` };
  return { state: "live", written, until, hits };
}

const inBaseline = (baseline, hit) => baseline.hits.some((b) => norm(b.file) === norm(hit.file) && norm(b.kind) === norm(hit.kind) && norm(b.call) === norm(hit.call));

/**
 * The verdict for one repo: `{ error }` on a usage error, else `{ repo, hits, open, excepted,
 * baselined, badRows, staleRows, baseline, droppable, ok }`.
 */
export function checkDirect(workspace, repoDir, { today = new Date().toISOString().slice(0, 10) } = {}) {
  const repo = path.resolve(workspace, repoDir);
  if (!existsSync(path.join(repo, "src"))) return { error: `no src folder in ${repo}` };
  const hits = findHits(repo);
  const readme = path.join(repo, "README.md");
  const rows = (existsSync(readme) ? parseDirectCalls(readFileSync(readme, "utf8")) : null) ?? [];
  const badRows = [];
  for (const row of rows) {
    if (!row.ask) badRows.push({ row, problem: "no ask: a row passes a call only with the ask it waits on" });
    else if (!DATE.test(row.date)) badRows.push({ row, problem: "no date (YYYY-MM-DD)" });
  }
  const good = rows.filter((row) => !badRows.some((b) => b.row === row));
  const staleRows = good.filter((row) => !hits.some((hit) => keyOf(hit) === keyOf(row)));
  const baseline = readBaseline(repo, today);
  const excepted = [];
  const baselined = [];
  const open = [];
  for (const hit of hits) {
    if (good.some((row) => keyOf(row) === keyOf(hit))) excepted.push(hit);
    else if (inBaseline(baseline, hit)) baselined.push(hit);
    else open.push(hit);
  }
  const droppable = baseline.hits.filter((b) => !hits.some((hit) => inBaseline({ hits: [b] }, hit)));
  const ok = open.length === 0 && badRows.length === 0 && staleRows.length === 0;
  return { repo: repoDir, hits, open, excepted, baselined, badRows, staleRows, baseline, droppable, ok };
}

/**
 * Writes the baseline: a new one holds every hit no row passes, with `until` (at most 60 days
 * ahead); a live one only loses the hits that are gone. `{ error }` or `{ written, until, hits, left }`
 * (`left`: hits not taken in, which still fail).
 */
export function writeBaseline(workspace, repoDir, { today = new Date().toISOString().slice(0, 10), until } = {}) {
  const result = checkDirect(workspace, repoDir, { today });
  if (result.error) return result;
  const repo = path.resolve(workspace, repoDir);
  const { baseline } = result;
  if (baseline.state === "expired") return { error: `${baseline.detail}: no new baseline; give each call a Direct calls row or remove it` };
  if (baseline.state === "invalid") return { error: `${baseline.detail}: fix or remove it first` };
  let entry;
  let left = [];
  if (baseline.state === "live") {
    const kept = baseline.hits.filter((b) => !result.droppable.includes(b));
    entry = { written: baseline.written, until: baseline.until, hits: kept };
    left = result.open;
  } else {
    const last = until ?? new Date((dayNumber(today) + BASELINE_MAX_DAYS) * 86400000).toISOString().slice(0, 10);
    if (!DATE.test(last) || dayNumber(last) < dayNumber(today)) return { error: `--until must be a date (YYYY-MM-DD) from ${today} on` };
    if (dayNumber(last) - dayNumber(today) > BASELINE_MAX_DAYS) return { error: `--until may be at most ${BASELINE_MAX_DAYS} days ahead` };
    const seen = new Set();
    const taken = result.open
      .map(({ file, kind, call }) => ({ file, kind, call }))
      .filter((h) => !seen.has(JSON.stringify(h)) && seen.add(JSON.stringify(h)));
    entry = { written: today, until: last, hits: taken };
  }
  writeFileSync(path.join(repo, BASELINE), JSON.stringify(entry, null, 2) + "\n");
  return { ...entry, left };
}

/** The lines the run prints. */
export function message(result) {
  const out = [];
  if (result.ok) {
    out.push(`ok      ${result.repo}: ${result.hits.length === 0 ? "no direct GraphQL call" : `${result.hits.length} direct call(s), each passed`}`);
    if (result.excepted.length) out.push(`  - ${result.excepted.length} by a Direct calls row`);
    if (result.baselined.length) out.push(`  - ${result.baselined.length} by the baseline, until ${result.baseline.until}: after it each needs a row or must go`);
  } else {
    out.push(
      result.open.length > 0
        ? `Stopped: ${result.repo} sends its own GraphQL. A component reaches data through \`host\` only.`
        : `Stopped: ${result.repo}'s Direct calls table needs fixing.`,
    );
    const where = result.open.map((h) => `${h.file}:${h.line}`);
    const wide = Math.max(0, ...where.map((w) => w.length));
    const kindWide = Math.max(0, ...result.open.map((h) => h.kind.length));
    result.open.forEach((h, i) => out.push(`  ${where[i].padEnd(wide)}  ${h.kind.padEnd(kindWide)}  ${h.call}`));
    for (const { row, problem } of result.badRows) out.push(`  README.md:${row.line} Direct calls row ${row.file} | ${row.call}: ${problem}`);
    for (const row of result.staleRows) out.push(`  README.md:${row.line} Direct calls row ${row.file} | ${row.call}: matches no call, remove it`);
    if (result.open.length > 0) {
      out.push("Look each one up in the BlueStep Docs, Building › BlueStep One components (host recipes).");
      out.push('No recipe fits: go through "Before you report a gap" there, then report the gap.');
    }
  }
  if (result.baseline.state === "expired" || result.baseline.state === "invalid") out.push(`  baseline: ${result.baseline.detail}, so it passes nothing`);
  if (result.droppable.length) out.push(`  baseline: ${result.droppable.length} line(s) match no call now; --baseline drops them`);
  return out;
}

function main(argv) {
  const args = [...argv];
  const take = (flag) => {
    const at = args.indexOf(flag);
    if (at < 0) return undefined;
    const value = args[at + 1];
    args.splice(at, 2);
    return value;
  };
  const flag = (name) => {
    const at = args.indexOf(name);
    if (at >= 0) args.splice(at, 1);
    return at >= 0;
  };
  const root = take("--root");
  const until = take("--until");
  const today = take("--today");
  const json = flag("--json");
  const baseline = flag("--baseline");
  const repoDir = args[0];
  const missing = ["--root", "--until", "--today"].some((f, i) => [root, until, today][i] === undefined && argv.includes(f));
  if (!repoDir || args.length > 1 || missing || (today !== undefined && !DATE.test(today))) {
    console.error("usage: node direct-gql.mjs <component-repo-dir> [--json] [--baseline [--until <YYYY-MM-DD>]] [--root <workspace>]");
    return 2;
  }
  const workspace = path.resolve(root ?? ".");
  const options = today ? { today } : {};
  if (baseline) {
    const written = writeBaseline(workspace, repoDir, { ...options, until });
    if (written.error) {
      console.error(written.error);
      return 2;
    }
    console.log(`wrote ${BASELINE} in ${repoDir}: ${written.hits.length} call(s), until ${written.until}`);
    if (written.left.length) console.log(`  ${written.left.length} call(s) not taken in: a live baseline only shrinks`);
    return written.left.length ? 1 : 0;
  }
  const result = checkDirect(workspace, repoDir, options);
  if (result.error) {
    console.error(result.error);
    return 2;
  }
  if (json) console.log(JSON.stringify(result, null, 2));
  else for (const line of message(result)) console.log(line);
  return result.ok ? 0 : 1;
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  process.exit(main(process.argv.slice(2)));
}
