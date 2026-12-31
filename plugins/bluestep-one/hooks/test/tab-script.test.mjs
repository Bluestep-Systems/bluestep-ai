import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { classify, fetchOrigins, mutationTexts } from "../lib/tab-script.mjs";

// The same cases run against bluestep-tools' tab-guard.sh in tools/test-hooks.sh: keep them alike.
const CLICK_SAVES = [
  "[...document.querySelectorAll('button')].find(b=>b.innerText.trim()==='Save').click();",
  'document.querySelector("[data-testid=save-button]")?.click()',
  "const saveButton = document.querySelector('.primary');\nsaveButton.click();",
  "[...document.querySelectorAll('button')].find(b => /^sign$/i.test(b.innerText)).click()",
  "btn('Delete').dispatchEvent(new MouseEvent('click', { bubbles: true }))",
  "document.querySelector('form').requestSubmit(document.querySelector('#submit'))",
  "// Saves: a new entry on the test record\npressIt()",
  "/* Deletes the test row */ go()",
  "const s=document.querySelector('#save');\nfor (const type of ['mousedown','mouseup','click']) s.dispatchEvent(new MouseEvent(type,{bubbles:true}))",
  "[...document.querySelectorAll('button')].find(b=>/\\bsave\\b/i.test(b.textContent)).click()",
  "[...document.querySelectorAll('button')].find(b=>/^delete row/i.test(b.textContent)).click()",
  "$('#save').trigger('click')",
  "document.querySelector('#save').onclick()",
  "HTMLElement.prototype.click.call(document.querySelector('#save'))",
  "/**\n * Saves the open entry\n */\ngo()",
  "// SAVES the row\ngo()",
];
const CLICK_READS = [
  "document.querySelector('#row-1').click()",
  "[...document.querySelectorAll('button')].find(b => b.innerText === 'Sign in').click()",
  "seen.delete(id); delete window.uxc; tab.click()",
  "document.body.innerText.includes('Saved') && next.click()",
  "field('Signature').click()",
  "[...document.querySelectorAll('button')].map(b => b.innerText === 'Save')",
  "// Reads the open entry\ndocument.title",
  "// Save button: is it enabled?\ndocument.querySelector('button').disabled",
  "document.querySelector('#signIn').click()",
  "[...document.querySelectorAll('a')].find(a=>/sign\\s*in/i.test(a.textContent)).click()",
  "cache.delete?.(k); row.click()",
];

test("classify: a script that saves by pressing the page's own control is a click", () => {
  for (const script of CLICK_SAVES) assert.equal(classify(script), "click", script);
  for (const script of CLICK_READS) assert.equal(classify(script), "none", script);
  assert.equal(classify("save.click(); q('mutation { a }')"), "other");
});

test("clickText keeps the click of a long script, wherever it is", async () => {
  const { clickText } = await import("../lib/tab-script.mjs");
  const long = "// Saves the form\n" + "setField('a', 'b');\n".repeat(200) + "document.querySelector('#save').click();\n";
  const text = clickText(long);
  assert.ok(text.length < 1500, String(text.length));
  assert.match(text, /^\/\/ Saves the form/);
  assert.match(text, /'#save'\)\.click\(\)/);
  assert.equal(clickText("save.click()"), "save.click()");
});

test("a very long line does not slow the check down", () => {
  const started = Date.now();
  classify("// a" + " ".repeat(200000) + "b\nx()");
  assert.ok(Date.now() - started < 1000);
});

test("the UX probe is a read", () => {
  const probe = readFileSync(new URL("../../tools/ux-probe.js", import.meta.url), "utf8");
  assert.equal(classify(probe), "none");
});

test("mutationTexts gives each mutation to its closing brace, quotes put back", () => {
  const script = 'const query = "mutation { saveRow(input: { name: \\"ZZ Test\\" }) { id } }"; fetch("/gql")';
  assert.deepEqual(mutationTexts(script), ['mutation { saveRow(input: { name: "ZZ Test" }) { id } }']);
  assert.equal(classify(script), "other");
});

test("mutationTexts cuts a mutation that never closes", () => {
  const [text] = mutationTexts("mutation { " + "a ".repeat(400), 50);
  assert.ok(text.endsWith(" …"));
  assert.ok(text.length <= 52);
});

test("fetchOrigins lists only absolute fetch targets", () => {
  assert.deepEqual(fetchOrigins('fetch("/gql"); fetch(`https://Other.Example.test/gql`, {})'), ["https://other.example.test"]);
});

test("variableTexts shows the values a script sends, however it names them", async () => {
  const { variableTexts } = await import("../lib/tab-script.mjs");
  const inline = 'body: JSON.stringify({ query, variables: { id: "900___2", fv: { "900___3": "12" }, v: 21 } })';
  assert.deepEqual(variableTexts(inline), ['{ id: "900___2", fv: { "900___3": "12" }, v: 21 }']);
  const declared = 'const variables = { name: "a } b" };\nfetch("/gql", { body: JSON.stringify({ query, variables }) })';
  assert.deepEqual(variableTexts(declared), ['{ name: "a } b" }']);
  const named = 'const vars = { v: 2 };\nconst body = JSON.stringify({ query, variables: vars })';
  assert.deepEqual(variableTexts(named), ["{ v: 2 }"]);
  assert.deepEqual(variableTexts("const variables = {};"), []);
  assert.ok(variableTexts("variables: { a: " + "1, ".repeat(400), 40)[0].endsWith(" …"));
});

test("summaryOf reads the comment a script opens with, and nothing else", async () => {
  const { summaryOf } = await import("../lib/tab-script.mjs");
  assert.equal(summaryOf("\n  // Saves Item A's quantity as 12 on the test record\nconst q = 1;"), "Saves Item A's quantity as 12 on the test record");
  assert.equal(summaryOf("/* Saves one test row */\nfetch()"), "Saves one test row");
  assert.equal(summaryOf("const q = 1; // too late"), undefined);
  assert.equal(summaryOf(""), undefined);
  assert.ok(summaryOf("// " + "x".repeat(300), 50).endsWith(" …"));
});

test("classify: a component's build or publish is a mutation like any other; a read is none", () => {
  assert.equal(classify('q("mutation { buildCustomComponent(id: \\"900___1\\") { sha } }")'), "other");
  assert.equal(classify('q(`mutation P { publishCustomComponent(id: "900___1") }`)'), "other");
  assert.equal(classify('q("{ remoteObjects(ids: [\\"1\\"]) { id } }")'), "none");
  assert.equal(classify("document.title"), "none");
  // The pattern is global: a second call must not start where the first left off.
  assert.equal(classify('mutation { a }'), "other");
  assert.equal(classify('mutation { a }'), "other");
});

test("classify: a mutation whose space is written escaped (\\n, \\t) is still one", () => {
  assert.equal(classify('q = "mutation\\n{ save }"'), "other");
  assert.equal(classify('q = "mutation\\tSave\\n{ save }"'), "other");
  assert.equal(classify('q = "mutation Save\\r\\n(\\$id: ID!) { save }"'), "other");
  assert.equal(classify('const word = "mutationally"; f({})'), "none");
});

test("NOTIFIER builds the system notification from stdin, the text escaped, and takes it back by its tag", async () => {
  const { NOTIFIER } = await import("../lib/tab-script.mjs");
  const { spawnSync } = await import("node:child_process");
  const run = (input) => {
    const r = spawnSync(process.execPath, ["-e", NOTIFIER], { input: JSON.stringify(input), env: { ...process.env, BLUESTEP_ONE_NOTIFY_DRY: "1" }, encoding: "utf8" });
    assert.equal(r.status, 0, r.stderr);
    return JSON.parse(r.stdout);
  };
  const link = "claude://code/continue?session=local_fe91e789-efbf";
  const shown = run({ title: "BlueStep One · Tab guard", text: "Saves <Item A> & 'B' on the test record", tag: "toolu_01AB/x", link });
  const unlinked = run({ title: "t", text: "x", tag: "a", link: "https://elsewhere.example.test" });
  const removed = run({ tag: "toolu_01AB/x", remove: true });
  if (process.platform === "win32") {
    const decode = (argv) => Buffer.from(argv.at(-1), "base64").toString("utf16le");
    const script = decode(shown);
    assert.equal(shown[0], "powershell");
    assert.match(script, /Saves &lt;Item A&gt; &amp; &apos;B&apos; on the test record/);
    assert.match(script, /\$t\.Tag = 'toolu_01ABx'/);
    // A click opens the session; a link that is not one is dropped.
    assert.match(script, /<toast scenario="reminder" activationType="protocol" launch="claude:\/\/code\/continue\?session=local_fe91e789-efbf">/);
    assert.match(script, /content="Open session" activationType="protocol"/);
    assert.doesNotMatch(decode(unlinked), /elsewhere|activationType="protocol"/);
    assert.match(decode(removed), /History\.Remove\('toolu_01ABx', 'tab-guard', \$app\)/);
  } else {
    assert.deepEqual(shown.slice(-2), ["BlueStep One · Tab guard", "Saves <Item A> & 'B' on the test record"]);
    assert.deepEqual(removed, []);
  }
});
