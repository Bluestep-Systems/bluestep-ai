// node --test tools/  (from the plugin root)
import { test } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { BASELINE, checkDirect, message, scanText, writeBaseline } from "../direct-gql.mjs";

const script = fileURLToPath(new URL("../direct-gql.mjs", import.meta.url));
const TODAY = "2026-12-16";

function write(root, file, text) {
  mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
  writeFileSync(path.join(root, file), text);
}

/** A workspace with one repo `app` and an empty `src`. */
function workspace(t) {
  const root = mkdtempSync(path.join(tmpdir(), "direct-gql-"));
  t.after(() => rmSync(root, { recursive: true, force: true }));
  mkdirSync(path.join(root, "app", "src"), { recursive: true });
  return { root, app: path.join(root, "app") };
}

const CLOCK = 'export async function serverNow() {\n  const r = await fetch("/gql", { method: "HEAD", credentials: "same-origin" });\n  return r.headers.get("Date");\n}\n';
const table = (...rows) => `# app\n\n## Direct calls\n\n| File | Call | Why | Ask | Date |\n| --- | --- | --- | --- | --- |\n${rows.map((r) => `| ${r.join(" | ")} |`).join("\n")}\n`;
const cli = (root, ...args) => spawnSync(process.execPath, [script, ...args, "--root", root, "--today", TODAY], { encoding: "utf8" });
const brief = (hits) => hits.map((h) => `${h.file}:${h.line} ${h.kind} ${h.call}`);

test("a request to /gql is a hit, with the method it sends; user-facing text naming /gql is one too", () => {
  assert.deepEqual(brief(scanText("src/time/clock.ts", CLOCK)), ["src/time/clock.ts:2 request HEAD /gql"]);
  assert.deepEqual(brief(scanText("src/a.ts", "const url = base + `/gql`;\n")), ["src/a.ts:1 request /gql"]);
  assert.deepEqual(brief(scanText("src/a.ts", 'setError("could not reach /gql");\n')), ["src/a.ts:1 request /gql"]);
});

test("uploads and the component's own /b/ endpoint are not hits", () => {
  const text = 'await fetch("/api/v1/uploads", { method: "POST", body });\nawait fetch(`/b/my-endpoint?id=${id}`);\nconst g = "/gqlish";\n';
  assert.deepEqual(scanText("src/a.ts", text), []);
});

test("a document inside a comment is not a hit", () => {
  const text = '// query { formRows(id: "x") { id } }\n/* mutation { createFormRow(input: $i) { id } } */\n/**\n * fetch("/gql")\n */\nexport const x = 1;\n';
  assert.deepEqual(scanText("src/a.ts", text), []);
});

test("a document in a string is a hit, by its first root field; a named operation and an alias too", () => {
  assert.deepEqual(brief(scanText("src/a.ts", 'const q = `query Entries($id: ID!) {\n  formRows(id: $id) { id }\n}`;\n')), ["src/a.ts:1 document formRows"]);
  assert.deepEqual(brief(scanText("src/a.ts", 'const q = "mutation { saved: saveThing(x: 1) { id } }";\n')), ["src/a.ts:1 document saveThing"]);
});

test("a document built from parts is a hit when one part names a root field", () => {
  const text = 'const field = "formRows";\nconst q = "query { " + field + "(id: " + id + ") { id } }";\nconst w = op + "(input: $x) { id }"; const op = "createFormRow";\n';
  assert.deepEqual(brief(scanText("src/a.ts", text)), ["src/a.ts:1 document formRows", "src/a.ts:2 document document", "src/a.ts:3 document createFormRow"]);
});

test("a helper call is a hit named by the document it is given, or by the helper", () => {
  const text = 'await gql(`query { remoteObjects(ids: $ids) { id } }`, { ids });\nawait gqlWrite(DOC, vars);\nconst r = gql`mutation { updateFormRow(id: 1) { id } }`;\n';
  assert.deepEqual(brief(scanText("src/a.ts", text)), [
    "src/a.ts:1 document remoteObjects",
    "src/a.ts:3 document updateFormRow",
    "src/a.ts:1 helper remoteObjects",
    "src/a.ts:2 helper gqlWrite",
    "src/a.ts:3 helper updateFormRow",
  ]);
});

test("a hit's line is the file's line, after a block comment of several lines", () => {
  const text = "/**\n * one\n * two\n */\nimport x from './x';\n\nawait fetch(\"/gql\", { method: \"POST\" });\n";
  assert.deepEqual(brief(scanText("src/a.ts", text)), ["src/a.ts:7 request POST /gql"]);
});

test("test files, fixtures and type folders are not read; a gql.* file and a copied one are helper files", (t) => {
  const { root, app } = workspace(t);
  write(app, "src/data/entries.test.ts", 'gql(`query { formRows { id } }`);\n');
  write(app, "src/fixtures/rows.ts", 'export const q = "query { formRows { id } }";\n');
  write(app, "src/test/helpers.ts", 'fetch("/gql");\n');
  write(app, "src/types/host.d.ts", 'declare const q: "mutation { createFormRow }";\n');
  write(app, "src/data/gql.ts", "export const ok = 1;\n");
  write(app, "src/data/api.ts", "export const ok = 2;\n");
  write(app, "README.md", "# app\n\n## Copied from other repos\n\n| Copy | Source | Source commit |\n| --- | --- | --- |\n| `src/data/api.ts` | `lib/src/data/gql.ts` | `abc1234` |\n");
  const result = checkDirect(root, "app", { today: TODAY });
  assert.deepEqual(brief(result.hits), ["src/data/gql.ts:1 helper-file helper file", "src/data/api.ts:1 helper-file helper file"]);
});

test("an excepted call passes, with a row naming its file and call, an ask and a date", (t) => {
  const { root, app } = workspace(t);
  write(app, "src/time/clock.ts", CLOCK);
  write(app, "README.md", table(["`src/time/clock.ts`", "HEAD /gql", "The host has no server clock", "https://example.test/ask/1", "2026-12-15"]));
  const result = checkDirect(root, "app", { today: TODAY });
  assert.equal(result.ok, true);
  assert.equal(result.excepted.length, 1);
  const run = cli(root, "app");
  assert.equal(run.status, 0, run.stdout + run.stderr);
  assert.match(run.stdout, /^ok\s+app: 1 direct call\(s\), each passed/m);
});

test("a row with no ask passes nothing and is named", (t) => {
  const { root, app } = workspace(t);
  write(app, "src/time/clock.ts", CLOCK);
  write(app, "README.md", table(["src/time/clock.ts", "HEAD /gql", "The host has no server clock", "", "2026-12-15"]));
  const result = checkDirect(root, "app", { today: TODAY });
  assert.equal(result.ok, false);
  assert.equal(result.open.length, 1);
  assert.match(message(result).join("\n"), /README\.md:7 Direct calls row src\/time\/clock\.ts \| HEAD \/gql: no ask/);
  assert.equal(cli(root, "app").status, 1);
});

test("a row that matches no call is stale and fails the run", (t) => {
  const { root, app } = workspace(t);
  write(app, "src/Component.tsx", "export const x = 1;\n");
  write(app, "README.md", table(["src/time/clock.ts", "HEAD /gql", "The host has no server clock", "ASK-1", "2026-12-15"]));
  const result = checkDirect(root, "app", { today: TODAY });
  assert.equal(result.ok, false);
  assert.equal(result.staleRows.length, 1);
  const run = cli(root, "app");
  assert.equal(run.status, 1);
  assert.match(run.stdout, /^Stopped: app's Direct calls table needs fixing\./m);
  assert.match(run.stdout, /matches no call, remove it/);
});

test("the message names each hit by file and line and points to the recipes, never to /gql", (t) => {
  const { root, app } = workspace(t);
  write(app, "src/data/entries.ts", 'export const q = "query { formRows { id } }";\n');
  write(app, "src/time/clock.ts", CLOCK);
  const run = cli(root, "app");
  assert.equal(run.status, 1);
  assert.equal(
    run.stdout,
    [
      "Stopped: app sends its own GraphQL. A component reaches data through `host` only.",
      "  src/data/entries.ts:1  document  formRows",
      "  src/time/clock.ts:2    request   HEAD /gql",
      "Look each one up in the BlueStep Docs, Building › BlueStep One components (host recipes).",
      'No recipe fits: go through "Before you report a gap" there, then report the gap.',
      "",
    ].join("\n"),
  );
});

test("the baseline passes today's hits until its date, and only shrinks", (t) => {
  const { root, app } = workspace(t);
  write(app, "src/time/clock.ts", CLOCK);
  write(app, "src/data/entries.ts", 'export const q = "query { formRows { id } }";\n');
  const written = writeBaseline(root, "app", { today: TODAY });
  assert.equal(written.until, "2027-02-14");
  assert.equal(written.hits.length, 2);
  assert.equal(checkDirect(root, "app", { today: TODAY }).ok, true);
  // A new hit is not taken in by a second run; a hit that is gone is dropped.
  write(app, "src/data/save.ts", 'export const w = "mutation { updateFormRow(id: 1) { id } }";\n');
  rmSync(path.join(app, "src/data/entries.ts"));
  const again = writeBaseline(root, "app", { today: "2026-12-20" });
  assert.equal(again.until, "2027-02-14");
  assert.deepEqual(again.hits.map((h) => h.call), ["HEAD /gql"]);
  assert.deepEqual(brief(again.left), ["src/data/save.ts:1 document updateFormRow"]);
  assert.deepEqual(JSON.parse(readFileSync(path.join(app, BASELINE), "utf8")).hits.length, 1);
  assert.equal(checkDirect(root, "app", { today: "2026-12-20" }).ok, false);
});

test("a baseline past its date passes nothing, and no new one can be written", (t) => {
  const { root, app } = workspace(t);
  write(app, "src/time/clock.ts", CLOCK);
  write(app, BASELINE, JSON.stringify({ written: "2026-10-01", until: "2026-11-30", hits: [{ file: "src/time/clock.ts", kind: "request", call: "HEAD /gql" }] }));
  const result = checkDirect(root, "app", { today: TODAY });
  assert.equal(result.ok, false);
  assert.equal(result.baseline.state, "expired");
  assert.match(message(result).join("\n"), /baseline: \.direct-gql-baseline\.json expired on 2026-11-30, so it passes nothing/);
  assert.match(writeBaseline(root, "app", { today: TODAY }).error, /expired on 2026-11-30: no new baseline/);
  assert.equal(cli(root, "app", "--baseline").status, 2);
});

test("a baseline may not run past 60 days", (t) => {
  const { root, app } = workspace(t);
  write(app, "src/time/clock.ts", CLOCK);
  assert.match(writeBaseline(root, "app", { today: TODAY, until: "2027-03-01" }).error, /at most 60 days/);
  assert.equal(existsSync(path.join(app, BASELINE)), false);
  write(app, BASELINE, JSON.stringify({ written: TODAY, until: "2027-06-01", hits: [{ file: "src/time/clock.ts", kind: "request", call: "HEAD /gql" }] }));
  const result = checkDirect(root, "app", { today: TODAY });
  assert.equal(result.baseline.state, "invalid");
  assert.equal(result.ok, false);
});

test("a baseline whose dates are not real days, or written after today, passes nothing", (t) => {
  const { root, app } = workspace(t);
  write(app, "src/time/clock.ts", CLOCK);
  assert.match(writeBaseline(root, "app", { today: TODAY, until: "2026-12-99" }).error, /real date/);
  const line = { file: "src/time/clock.ts", kind: "request", call: "HEAD /gql" };
  for (const [written, until] of [[TODAY, "2026-99-99"], ["0000-00-00", "2999-01-01"], ["2099-01-01", "2099-03-01"], [TODAY, "2026-12-01"]]) {
    write(app, BASELINE, JSON.stringify({ written, until, hits: [line] }));
    const result = checkDirect(root, "app", { today: TODAY });
    assert.equal(result.baseline.state, "invalid", `${written} to ${until}`);
    assert.equal(result.ok, false);
  }
  assert.equal(cli(root, "app", "--today", "2026-02-30").status, 2);
});

test("a baseline line passes only as many calls as it counts", (t) => {
  const { root, app } = workspace(t);
  write(app, "src/time/clock.ts", CLOCK);
  const written = writeBaseline(root, "app", { today: TODAY });
  assert.deepEqual(written.hits, [{ file: "src/time/clock.ts", kind: "request", call: "HEAD /gql", count: 1 }]);
  write(app, "src/time/clock.ts", CLOCK + CLOCK);
  const result = checkDirect(root, "app", { today: TODAY });
  assert.equal(result.baselined.length, 1);
  assert.deepEqual(brief(result.open), ["src/time/clock.ts:6 request HEAD /gql"]);
});

test("a committed baseline may only shrink: no new line, no new dates, no fresh one after deleting it", (t) => {
  const { root, app } = workspace(t);
  const git = (...args) => spawnSync("git", ["-C", app, "-c", "user.name=t", "-c", "user.email=t@t.test", ...args], { encoding: "utf8" });
  git("init", "-q");
  write(app, "src/time/clock.ts", CLOCK);
  writeBaseline(root, "app", { today: TODAY });
  git("add", "-A");
  git("commit", "-qm", "baseline");
  const committed = JSON.parse(readFileSync(path.join(app, BASELINE), "utf8"));
  // A line added by hand.
  write(app, BASELINE, JSON.stringify({ ...committed, hits: [...committed.hits, { file: "src/b.ts", kind: "request", call: "/gql", count: 1 }] }));
  assert.match(checkDirect(root, "app", { today: TODAY }).baseline.detail, /passes more than the committed one/);
  // Another written date.
  write(app, BASELINE, JSON.stringify({ ...committed, written: "2026-12-20" }));
  assert.match(checkDirect(root, "app", { today: "2026-12-25" }).baseline.detail, /other dates than the committed one/);
  // Deleted, then written again.
  rmSync(path.join(app, BASELINE));
  assert.match(writeBaseline(root, "app", { today: "2027-01-10" }).error, /last commit holds/);
  // The committed one, unchanged, still passes.
  write(app, BASELINE, JSON.stringify(committed));
  assert.equal(checkDirect(root, "app", { today: TODAY }).ok, true);
});

test("a template with nested templates and strings in its ${} parts does not hide what follows", () => {
  const text = [
    "const html = `<ul>",
    '${items.map((i) => `<li class="${i.on ? "on" : "off"}">${i.name}</li>`).join("")}',
    "</ul>`;",
    "gql(`query { users { id } }`);",
    'fetch("/gql", { method: "POST", body: "mutation { addUser { id } }" });',
    "",
  ].join("\n");
  assert.deepEqual(brief(scanText("src/a.ts", text)), [
    "src/a.ts:4 document users",
    "src/a.ts:5 request POST /gql",
    "src/a.ts:5 document addUser",
    "src/a.ts:4 helper users",
  ]);
});

test("a slash that divides or closes a JSX tag, and a lone backtick in JSX text, hide nothing", () => {
  for (const line of [
    '<Btn onClick={go} />; fetch("/gql");',
    'const n = i++ / 2; fetch("/gql");',
    'const r = a[0] / b; fetch("/gql");',
    'return /\\/\\//.test(u) && fetch("/gql");',
  ]) {
    assert.deepEqual(brief(scanText("src/a.tsx", line + "\n")), ["src/a.tsx:1 request /gql"], line);
  }
  assert.deepEqual(brief(scanText("src/a.tsx", 'const t = (s) => /`/.test(s);\nfetch("/gql");\n')), ["src/a.tsx:2 request /gql"]);
  assert.deepEqual(brief(scanText("src/a.tsx", '<p>Use <code>`</code> here</p>;\nfetch("/gql");\n')), ["src/a.tsx:2 request /gql"]);
});

test("a document after GraphQL comments, and a URL that is only the path, are hits", () => {
  assert.deepEqual(brief(scanText("src/a.ts", 'const q = `# the list\n  query { users { id } }`;\n')), ["src/a.ts:1 document users"]);
  assert.deepEqual(brief(scanText("src/a.ts", 'fetch(new URL("gql", location.origin));\n')), ["src/a.ts:1 request /gql"]);
});

test("a template's ${} after query or subscription is no document", () => {
  assert.deepEqual(scanText("src/a.ts", "const a = `subscription ${plan.name} renews soon`;\nconst b = `query ${term}`;\n"), []);
});

test("types/ and dot folders are read; declaration files are not", (t) => {
  const { root, app } = workspace(t);
  write(app, "src/types/client.ts", 'export const q = fetch("/gql");\n');
  write(app, "src/.hidden/x.ts", 'export const q = fetch("/gql");\n');
  write(app, "src/types/host.d.ts", 'declare const q: "mutation { createFormRow }";\n');
  assert.deepEqual(brief(checkDirect(root, "app", { today: TODAY }).hits).sort(), ["src/.hidden/x.ts:1 request /gql", "src/types/client.ts:1 request /gql"]);
});

test("a src that is a file is a usage error", (t) => {
  const { root, app } = workspace(t);
  rmSync(path.join(app, "src"), { recursive: true });
  write(app, "src", "not a folder\n");
  assert.match(checkDirect(root, "app", { today: TODAY }).error, /no src folder/);
  assert.equal(cli(root, "app").status, 2);
});

test("a row needs a real ask and a real date", (t) => {
  const { root, app } = workspace(t);
  write(app, "src/time/clock.ts", CLOCK);
  write(app, "README.md", table(["src/time/clock.ts", "HEAD /gql", "no clock", "-", "2026-12-15"]));
  assert.match(message(checkDirect(root, "app", { today: TODAY })).join("\n"), /no ask/);
  write(app, "README.md", table(["src/time/clock.ts", "HEAD /gql", "no clock", "ASK-1", "0000-00-00"]));
  assert.match(message(checkDirect(root, "app", { today: TODAY })).join("\n"), /no date/);
});

test("--json prints the result; usage errors and a repo with no src exit 2", (t) => {
  const { root, app } = workspace(t);
  write(app, "src/time/clock.ts", CLOCK);
  const run = cli(root, "app", "--json");
  assert.equal(run.status, 1);
  assert.equal(JSON.parse(run.stdout).open[0].call, "HEAD /gql");
  assert.equal(spawnSync(process.execPath, [script], { encoding: "utf8" }).status, 2);
  assert.equal(cli(root, "nope").status, 2);
});
