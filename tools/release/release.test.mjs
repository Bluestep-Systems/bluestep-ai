import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, existsSync, rmSync, symlinkSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const RELEASE = join(dirname(fileURLToPath(import.meta.url)), 'release.mjs');

const git = (cwd, ...a) => execFileSync('git', a, { cwd, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();

function put(cwd, path, text) {
  mkdirSync(dirname(join(cwd, path)), { recursive: true });
  writeFileSync(join(cwd, path), text);
}
const manifest = (name, version) => `{\n  "name": "${name}",\n  "version": "${version}",\n  "author": { "name": "X" }\n}\n`;
const ENTRY = '- **A change.** It happened.';
const frag = (level = 'patch', section = 'Changed', body = ENTRY) =>
  `---\nlevel: ${level}\nsection: ${section}\n---\n${body}\n`;
const CROSS = { 'bluestep-tools': true, 'phi-guard': true, 'core-tools': false };
const VERSIONS = { 'bluestep-tools': '0.62.0', 'phi-guard': '0.1.7', 'core-tools': '0.5.1' };
const CHANGELOG = {
  'bluestep-tools': '# Changelog — bluestep-tools\n\nIntro text.\n\n## [plugin 0.62.0] — 2026-12-11\n\n### Changed\n\n- old\n',
  'phi-guard': '# Changelog\n\n## 0.1.7 — 2026-12-10\n\nold\n',
  'core-tools': '# Changelog\n\n## [0.5.1] — 2026-11-03\n\nold\n',
};

// A repo with three plugins on branch main, one commit. Returns its path.
function makeRepo() {
  const dir = mkdtempSync(join(tmpdir(), 'release-test-'));
  git(dir, 'init', '-q', '-b', 'main');
  git(dir, 'config', 'user.email', 't@example.com');
  git(dir, 'config', 'user.name', 'T');
  git(dir, 'config', 'commit.gpgsign', 'false');
  for (const [n, v] of Object.entries(VERSIONS)) {
    put(dir, `plugins/${n}/.claude-plugin/plugin.json`, manifest(n, v));
    put(dir, `plugins/${n}/CHANGELOG.md`, CHANGELOG[n]);
    put(dir, `plugins/${n}/skills/a.md`, 'a\n');
    put(dir, `dist/cursor/${n}/a.md`, 'a\n');
  }
  put(dir, 'plugins/bluestep-tools/skills/b6p-setup/assets/tool-versions.json', '{}\n');
  put(dir, 'tools/gen-cross-tool/cross-tool.json', JSON.stringify(CROSS));
  put(dir, 'tools/gen-cross-tool/lib.mjs', '// a\n');
  put(dir, '.claude-plugin/marketplace.json', '{}\n');
  put(dir, 'changes/README.md', '# not a fragment\n');
  put(dir, 'changes/phi-guard/old-one.md', frag('patch', 'Fixed', '- **Old fix.** Done.'));
  git(dir, 'add', '-A');
  git(dir, 'commit', '-q', '-m', 'base');
  git(dir, 'checkout', '-q', '-b', 'pr');
  return dir;
}

// Adds files to the base: commits them on main, then restarts the PR branch from there.
function addToBase(dir, files) {
  git(dir, 'checkout', '-q', 'main');
  for (const [path, text] of Object.entries(files)) put(dir, path, text);
  git(dir, 'add', '-A');
  git(dir, 'commit', '-q', '-m', 'base, more');
  git(dir, 'checkout', '-q', '-B', 'pr');
}

// Commits the working tree on the PR branch, runs check, returns { code, out }.
function run(dir, { tags = [] } = {}) {
  git(dir, 'add', '-A');
  try { git(dir, 'commit', '-q', '-m', 'pr'); } catch { /* nothing to commit */ }
  const tf = join(dir, '..', `tags-${Math.random().toString(36).slice(2)}.txt`);
  writeFileSync(tf, tags.join('\n'));
  const r = spawnSync('node', [RELEASE, 'check', '--base', 'main', '--head', 'HEAD', '--tags-file', tf], { cwd: dir, encoding: 'utf8' });
  rmSync(tf, { force: true });
  return { code: r.status, out: r.stdout + r.stderr };
}
const errors = (out) => out.split('\n').filter((l) => l.startsWith('::error'));
const warnings = (out) => out.split('\n').filter((l) => l.startsWith('::warning'));

test('a fragment alongside a plugin change passes', () => {
  const d = makeRepo();
  put(d, 'plugins/core-tools/skills/a.md', 'changed\n');
  put(d, 'changes/core-tools/x.md', frag());
  const r = run(d);
  assert.equal(r.code, 0, r.out);
  assert.match(r.out, /core-tools: 0\.5\.1 -> 0\.5\.1; fragment needed: plugins\/core-tools\/\*\*.*OK/);
});

test('a plugin change without a fragment fails and says what to add', () => {
  const d = makeRepo();
  put(d, 'plugins/core-tools/skills/a.md', 'changed\n');
  const r = run(d);
  assert.equal(r.code, 1);
  const e = errors(r.out);
  assert.equal(e.length, 1);
  assert.match(e[0], /::error file=changes\/core-tools\/::core-tools: .*changes\/core-tools\/<slug>\.md.*level: patch\|minor\|major/);
});

test("a plugin's own CHANGELOG.md alone needs nothing", () => {
  const d = makeRepo();
  put(d, 'plugins/core-tools/CHANGELOG.md', CHANGELOG['core-tools'] + 'more\n');
  const r = run(d);
  assert.equal(r.code, 0, r.out);
});

test('a gen-cross-tool change needs a fragment for every crossTool plugin', () => {
  const d = makeRepo();
  put(d, 'tools/gen-cross-tool/lib.mjs', '// b\n');
  let r = run(d);
  assert.equal(r.code, 1);
  const e = errors(r.out);
  assert.equal(e.length, 2);
  assert.ok(e.some((l) => l.includes('bluestep-tools:')) && e.some((l) => l.includes('phi-guard:')));
  assert.ok(!e.some((l) => l.includes('core-tools')), 'core-tools is not crossTool');
  put(d, 'changes/bluestep-tools/e.md', frag());
  put(d, 'changes/phi-guard/e.md', frag());
  r = run(d);
  assert.equal(r.code, 0, r.out);
});

test('deleting a pending fragment without releasing its plugin fails', () => {
  const d = makeRepo();
  rmSync(join(d, 'changes/phi-guard/old-one.md'));
  let r = run(d);
  assert.equal(r.code, 1);
  let e = errors(r.out);
  assert.equal(e.length, 1);
  assert.match(e[0], /phi-guard: this PR deletes changes\/phi-guard\/old-one\.md, adds no fragment for phi-guard in its place/);
  assert.match(r.out, /phi-guard: .*FAIL pending fragment deleted/);
  // A fragment added for another plugin does not stand in for it.
  put(d, 'plugins/core-tools/skills/a.md', 'changed\n');
  put(d, 'changes/core-tools/mine.md', frag());
  r = run(d);
  assert.equal(r.code, 1);
  e = errors(r.out);
  assert.equal(e.length, 1);
  assert.match(e[0], /phi-guard: this PR deletes changes\/phi-guard\/old-one\.md/);
});

test('reverting an unreleased change: its fragment deleted, a new one added, passes with a warning', () => {
  const d = makeRepo();
  put(d, 'plugins/phi-guard/skills/a.md', 'reverted\n');
  rmSync(join(d, 'changes/phi-guard/old-one.md'));
  put(d, 'changes/phi-guard/revert.md', frag('patch', 'Changed', '- **Internal tidy-up.** Nothing changes for users.'));
  const r = run(d);
  assert.equal(r.code, 0, r.out);
  const w = warnings(r.out);
  assert.equal(w.length, 1);
  assert.match(w[0], /deletes the pending fragment changes\/phi-guard\/old-one\.md and adds changes\/phi-guard\/revert\.md/);
  assert.match(r.out, /phi-guard: .*pending fragment old-one\.md replaced; OK/);
});

test('renaming a pending fragment, or moving it to another plugin, passes with a warning', () => {
  let d = makeRepo();
  git(d, 'mv', 'changes/phi-guard/old-one.md', 'changes/phi-guard/better-name.md');
  let r = run(d);
  assert.equal(r.code, 0, r.out);
  let w = warnings(r.out);
  assert.equal(w.length, 1);
  assert.match(w[0], /changes\/phi-guard\/old-one\.md was moved to changes\/phi-guard\/better-name\.md/);

  d = makeRepo();
  mkdirSync(join(d, 'changes/core-tools'), { recursive: true });
  git(d, 'mv', 'changes/phi-guard/old-one.md', 'changes/core-tools/old-one.md');
  r = run(d);
  assert.equal(r.code, 0, r.out);
  w = warnings(r.out);
  assert.equal(w.length, 1);
  assert.match(w[0], /was moved to changes\/core-tools\/old-one\.md/);
  assert.match(r.out, /phi-guard: .*pending fragment old-one\.md moved; OK/);
});

test('rewording a pending fragment in place passes, with a warning', () => {
  const d = makeRepo();
  put(d, 'changes/phi-guard/old-one.md', frag('patch', 'Fixed', '- **Old fix, reworded.** Done.'));
  const r = run(d);
  assert.equal(r.code, 0, r.out);
  const w = warnings(r.out);
  assert.equal(w.length, 1);
  assert.match(w[0], /phi-guard: this PR changes the pending fragment changes\/phi-guard\/old-one\.md/);
});

test("a renamed or moved-in fragment is not the PR's own entry", () => {
  // Renamed inside the plugin the PR changes.
  let d = makeRepo();
  put(d, 'plugins/phi-guard/skills/a.md', 'changed\n');
  git(d, 'mv', 'changes/phi-guard/old-one.md', 'changes/phi-guard/mine.md');
  let r = run(d);
  assert.equal(r.code, 1, r.out);
  let e = errors(r.out);
  assert.equal(e.length, 1);
  assert.match(e[0], /phi-guard: .*changed but no fragment was added/);

  // Another plugin's fragment moved into the folder of the plugin the PR changes.
  d = makeRepo();
  put(d, 'plugins/core-tools/skills/a.md', 'changed\n');
  mkdirSync(join(d, 'changes/core-tools'), { recursive: true });
  git(d, 'mv', 'changes/phi-guard/old-one.md', 'changes/core-tools/old-one.md');
  r = run(d);
  assert.equal(r.code, 1, r.out);
  e = errors(r.out);
  assert.equal(e.length, 1);
  assert.match(e[0], /core-tools: .*changed but no fragment was added/);
  // With an entry of its own it passes.
  put(d, 'changes/core-tools/mine.md', frag());
  r = run(d);
  assert.equal(r.code, 0, r.out);
});

test('a new fragment with the text of a deleted one covers one deletion only', () => {
  const same = frag('patch', 'Fixed', '- **Old fix.** Done.'); // the text of changes/phi-guard/old-one.md
  // The same text under another plugin reads as a move: the warning says which plugin lost the entry.
  let d = makeRepo();
  rmSync(join(d, 'changes/phi-guard/old-one.md'));
  put(d, 'changes/core-tools/mine.md', same);
  let r = run(d);
  assert.equal(r.code, 0, r.out);
  const w = warnings(r.out);
  assert.equal(w.length, 1);
  assert.match(w[0], /phi-guard no longer has this entry: .*old-one\.md was moved to changes\/core-tools\/mine\.md/);
  // ... and it is not core-tools' own entry.
  put(d, 'plugins/core-tools/skills/a.md', 'changed\n');
  r = run(d);
  assert.equal(r.code, 1, r.out);
  assert.match(errors(r.out)[0], /core-tools: .*changed but no fragment was added/);

  // Two deleted fragments with equal text and one new file: one moved, the other lost.
  d = makeRepo();
  addToBase(d, { 'changes/phi-guard/old-two.md': same });
  rmSync(join(d, 'changes/phi-guard/old-one.md'));
  rmSync(join(d, 'changes/phi-guard/old-two.md'));
  put(d, 'changes/core-tools/both.md', same);
  r = run(d);
  assert.equal(r.code, 1, r.out);
  let e = errors(r.out);
  assert.equal(e.length, 1);
  assert.match(e[0], /phi-guard: this PR deletes changes\/phi-guard\/old-two\.md,/);

  // A new file in the same plugin is matched before one in another plugin.
  d = makeRepo();
  addToBase(d, { 'changes/bluestep-tools/x.md': same });
  rmSync(join(d, 'changes/bluestep-tools/x.md'));
  rmSync(join(d, 'changes/phi-guard/old-one.md'));
  put(d, 'changes/phi-guard/new.md', same);
  r = run(d);
  assert.equal(r.code, 1, r.out);
  e = errors(r.out);
  assert.equal(e.length, 1);
  assert.match(e[0], /bluestep-tools: this PR deletes changes\/bluestep-tools\/x\.md,/);
});

test('a move that only changes line endings or blank lines is still a move', () => {
  const d = makeRepo();
  rmSync(join(d, 'changes/phi-guard/old-one.md'));
  put(d, 'changes/core-tools/old-one.md', '---\r\nlevel: patch\r\nsection: Fixed\r\n---\r\n\r\n- **Old fix.** Done.\r\n\r\n');
  const r = run(d);
  assert.equal(r.code, 0, r.out);
  assert.match(warnings(r.out)[0], /old-one\.md was moved to changes\/core-tools\/old-one\.md/);
});

test('fragments and plugin files with non-ASCII names are seen', () => {
  let d = makeRepo();
  addToBase(d, { 'changes/phi-guard/añadido.md': frag() });
  rmSync(join(d, 'changes/phi-guard/añadido.md'));
  let r = run(d);
  assert.equal(r.code, 1, r.out);
  assert.match(errors(r.out)[0], /phi-guard: this PR deletes changes\/phi-guard\/añadido\.md,/);

  d = makeRepo();
  put(d, 'plugins/core-tools/skills/guía.md', 'x\n');
  r = run(d);
  assert.equal(r.code, 1, r.out);
  assert.match(errors(r.out)[0], /core-tools: .*changed but no fragment was added/);
  put(d, 'changes/core-tools/cambió.md', frag());
  r = run(d);
  assert.equal(r.code, 0, r.out);
  assert.match(r.out, /core-tools: .*found cambió\.md/);
});

test('removing a plugin folder with its pending fragments is mentioned', () => {
  const d = makeRepo();
  rmSync(join(d, 'plugins/phi-guard'), { recursive: true });
  rmSync(join(d, 'changes/phi-guard'), { recursive: true });
  const r = run(d);
  assert.equal(r.code, 0, r.out);
  const w = warnings(r.out);
  assert.equal(w.length, 1);
  assert.match(w[0], /plugins\/phi-guard\/ is gone and its pending fragment changes\/phi-guard\/old-one\.md was deleted with it/);
});

test('annotation text is escaped', () => {
  const d = makeRepo();
  git(d, 'mv', 'changes/phi-guard/old-one.md', 'changes/phi-guard/50%,done.md');
  const r = run(d);
  assert.equal(r.code, 0, r.out);
  const w = warnings(r.out);
  assert.equal(w.length, 1);
  assert.match(w[0], /^::warning file=changes\/phi-guard\/50%25%2Cdone\.md::/);
  assert.match(w[0], /was moved to changes\/phi-guard\/50%25,done\.md/);
});

// tool-versions.json sits under plugins/bluestep-tools/, so the plugin rule covers it.
test('tool-versions.json needs a bluestep-tools fragment', () => {
  const d = makeRepo();
  put(d, 'plugins/bluestep-tools/skills/b6p-setup/assets/tool-versions.json', '{"a":1}\n');
  let r = run(d);
  assert.equal(r.code, 1);
  assert.match(errors(r.out)[0], /bluestep-tools:/);
  put(d, 'changes/bluestep-tools/tv.md', frag());
  r = run(d);
  assert.equal(r.code, 0, r.out);
});

test("a new plugin's first version needs no fragment, but its tag must not exist", () => {
  const d = makeRepo();
  put(d, 'plugins/fresh/.claude-plugin/plugin.json', manifest('fresh', '0.1.0'));
  put(d, 'plugins/fresh/skills/a.md', 'a\n');
  put(d, 'tools/gen-cross-tool/cross-tool.json', JSON.stringify({ ...CROSS, fresh: false }));
  put(d, 'changes/bluestep-tools/e.md', frag()); // the config is under gen-cross-tool/**
  put(d, 'changes/phi-guard/e.md', frag());
  let r = run(d);
  assert.equal(r.code, 0, r.out);
  assert.match(r.out, /fresh: <new> -> 0\.1\.0/);
  r = run(d, { tags: ['fresh-v0.1.0'] });
  assert.equal(r.code, 1);
  assert.match(errors(r.out)[0], /tag fresh-v0\.1\.0 already exists/);
});

test('a file moved out of a plugin counts for both sides', () => {
  const d = makeRepo();
  git(d, 'mv', 'plugins/core-tools/skills/a.md', 'plugins/phi-guard/skills/moved.md');
  const r = run(d);
  assert.equal(r.code, 1);
  const e = errors(r.out);
  assert.equal(e.length, 2, r.out);
  assert.ok(e.some((l) => l.includes('core-tools:')) && e.some((l) => l.includes('phi-guard:')));
});

// A well-formed release of core-tools (and optionally phi-guard) by hand,
// the way prepare would leave it.
function releaseCore(d) {
  put(d, 'changes/core-tools/x.md', frag());
  git(d, 'add', '-A');
  git(d, 'commit', '-q', '-m', 'fragment on main');
  git(d, 'checkout', '-q', 'main');
  git(d, 'merge', '-q', '--ff-only', 'pr');
  git(d, 'checkout', '-q', '-b', 'rel');
  rmSync(join(d, 'changes/core-tools/x.md'));
  put(d, 'plugins/core-tools/.claude-plugin/plugin.json', manifest('core-tools', '0.5.2'));
  put(d, 'plugins/core-tools/CHANGELOG.md', `# Changelog\n\n## [0.5.2] — 2026-12-11\n\n### Changed\n\n${ENTRY}\n`);
}

test('a well-formed release passes, with dist and generated marketplace changes', () => {
  const d = makeRepo();
  releaseCore(d);
  put(d, 'dist/cursor/core-tools/a.md', 'regen\n');
  put(d, 'dist/codex/core-tools/a.md', 'regen\n');
  put(d, '.cursor-plugin/marketplace.json', '{}\n');
  put(d, '.agents/plugins/marketplace.json', '{}\n');
  put(d, '.claude-plugin/marketplace.json', '{"a":1}\n');
  const r = run(d, { tags: ['core-tools-v0.5.1'] });
  assert.equal(r.code, 0, r.out);
  assert.match(r.out, /core-tools: 0\.5\.1 -> 0\.5\.2; release; OK/);
});

test('a release with an extra unrelated file fails', () => {
  const d = makeRepo();
  releaseCore(d);
  put(d, 'docs/other.md', 'x\n');
  const r = run(d);
  assert.equal(r.code, 1);
  assert.match(errors(r.out)[0], /file=docs\/other\.md::.*release PR may only touch/);
});

test('a release that also changes another plugin fails', () => {
  const d = makeRepo();
  releaseCore(d);
  put(d, 'plugins/phi-guard/skills/a.md', 'changed\n');
  const r = run(d);
  assert.equal(r.code, 1);
  assert.match(errors(r.out)[0], /file=plugins\/phi-guard\/skills\/a\.md::/);
});

test('a version change that does not consume the fragments fails', () => {
  const d = makeRepo();
  put(d, 'plugins/phi-guard/.claude-plugin/plugin.json', manifest('phi-guard', '0.1.8'));
  const r = run(d); // changes/phi-guard/old-one.md still exists
  assert.equal(r.code, 1);
  assert.match(errors(r.out)[0], /still pending and the release must take them too: changes\/phi-guard\/old-one\.md/);
});

test('a version change with no fragments at the merge-base fails', () => {
  const d = makeRepo();
  put(d, 'plugins/core-tools/.claude-plugin/plugin.json', manifest('core-tools', '0.5.2'));
  const r = run(d);
  assert.equal(r.code, 1);
  assert.match(errors(r.out)[0], /nothing to release/);
});

test('a release whose tag already exists fails', () => {
  const d = makeRepo();
  releaseCore(d);
  const r = run(d, { tags: ['core-tools-v0.5.2'] });
  assert.equal(r.code, 1);
  assert.match(errors(r.out)[0], /tag core-tools-v0\.5\.2 already exists/);
});

test('a release whose version does not go up fails', () => {
  const d = makeRepo();
  releaseCore(d);
  put(d, 'plugins/core-tools/.claude-plugin/plugin.json', manifest('core-tools', '0.5.0'));
  const r = run(d);
  assert.equal(r.code, 1);
  assert.match(errors(r.out)[0], /0\.5\.0 is not higher than 0\.5\.1/);
});

test('a release PR may release several plugins', () => {
  const d = makeRepo();
  // phi-guard already has one fragment at the base.
  put(d, 'changes/core-tools/x.md', frag());
  git(d, 'add', '-A');
  git(d, 'commit', '-q', '-m', 'frag');
  git(d, 'checkout', '-q', 'main');
  git(d, 'merge', '-q', '--ff-only', 'pr');
  git(d, 'checkout', '-q', '-b', 'rel');
  rmSync(join(d, 'changes/core-tools/x.md'));
  rmSync(join(d, 'changes/phi-guard/old-one.md'));
  put(d, 'plugins/core-tools/.claude-plugin/plugin.json', manifest('core-tools', '0.5.2'));
  put(d, 'plugins/phi-guard/.claude-plugin/plugin.json', manifest('phi-guard', '0.1.8'));
  put(d, 'plugins/core-tools/CHANGELOG.md', CHANGELOG['core-tools'].replace('## [0.5.1]', `## [0.5.2] — 2026-12-11\n\n### Changed\n\n${ENTRY}\n\n## [0.5.1]`));
  put(d, 'plugins/phi-guard/CHANGELOG.md', CHANGELOG['phi-guard'].replace('## 0.1.7', '## 0.1.8 — 2026-12-11\n\n### Fixed\n\n- **Old fix.** Done.\n\n## 0.1.7'));
  let r = run(d);
  assert.equal(r.code, 0, r.out);
  // One of the two without its changelog entry: one error, for that plugin.
  put(d, 'plugins/phi-guard/CHANGELOG.md', CHANGELOG['phi-guard']);
  r = run(d);
  assert.equal(r.code, 1);
  const e = errors(r.out);
  assert.equal(e.length, 1, r.out);
  assert.match(e[0], /phi-guard: .*plugins\/phi-guard\/CHANGELOG\.md has no "## 0\.1\.8" heading/);
  assert.match(r.out, /core-tools: 0\.5\.1 -> 0\.5\.2; release; OK/);
});

// The gap: a hand-made release that bumps the version and deletes the
// fragments, with no changelog entry, loses the deleted entries.
test('a release that does not touch CHANGELOG.md fails', () => {
  const d = makeRepo();
  releaseCore(d);
  put(d, 'plugins/core-tools/CHANGELOG.md', CHANGELOG['core-tools']); // as at the merge-base
  const r = run(d);
  assert.equal(r.code, 1, r.out);
  const e = errors(r.out);
  assert.equal(e.length, 1, r.out);
  assert.match(e[0], /::error file=plugins\/core-tools\/\.claude-plugin\/plugin\.json::core-tools: the version changed 0\.5\.1 -> 0\.5\.2 but this is not a well-formed release: plugins\/core-tools\/CHANGELOG\.md has no "## 0\.5\.2" heading/);
  assert.match(r.out, /core-tools: .*FAIL not a well-formed release/);
});

test('a release whose CHANGELOG.md change has no heading for the new version fails', () => {
  // Text added, no new heading.
  let d = makeRepo();
  releaseCore(d);
  put(d, 'plugins/core-tools/CHANGELOG.md', CHANGELOG['core-tools'] + '\n- one more line\n');
  let r = run(d);
  assert.equal(r.code, 1, r.out);
  assert.equal(errors(r.out).length, 1, r.out);
  assert.match(errors(r.out)[0], /CHANGELOG\.md has no "## 0\.5\.2" heading/);

  // A heading for another version, and the new version only in the text.
  d = makeRepo();
  releaseCore(d);
  put(d, 'plugins/core-tools/CHANGELOG.md', '# Changelog\n\n## [0.5.3] — 2026-12-11\n\nThis is 0.5.2.\n\n## [0.5.1] — 2026-11-03\n\nold\n');
  r = run(d);
  assert.equal(r.code, 1, r.out);
  assert.match(errors(r.out)[0], /CHANGELOG\.md has no "## 0\.5\.2" heading/);

  // The file deleted.
  d = makeRepo();
  releaseCore(d);
  rmSync(join(d, 'plugins/core-tools/CHANGELOG.md'));
  r = run(d);
  assert.equal(r.code, 1, r.out);
  assert.match(errors(r.out)[0], /CHANGELOG\.md has no "## 0\.5\.2" heading/);
});

test('a release whose version heading was already in CHANGELOG.md at the merge-base fails', () => {
  const d = makeRepo();
  const early = `# Changelog\n\n## [0.5.2] — 2026-12-01\n\n${ENTRY}\n\n## [0.5.1] — 2026-11-03\n\nold\n`;
  put(d, 'plugins/core-tools/CHANGELOG.md', early); // lands on main with the fragment
  releaseCore(d);
  put(d, 'plugins/core-tools/CHANGELOG.md', early + '\nmore\n');
  const r = run(d);
  assert.equal(r.code, 1, r.out);
  assert.equal(errors(r.out).length, 1, r.out);
  assert.match(errors(r.out)[0], /the 0\.5\.2 heading in plugins\/core-tools\/CHANGELOG\.md was already there at the merge-base/);
});

// A release PR for core-tools made by prepare, then a plugin PR with a
// fragment merges to main and the release branch is updated. Returns the repo
// on branch rel; check fails there because late.md is still pending.
function releaseThenLateFragment() {
  const d = makeRepo();
  addToBase(d, { 'changes/core-tools/x.md': frag('patch', 'Fixed', '- **First.** One.') });
  git(d, 'checkout', '-q', '-b', 'rel');
  assert.equal(prep(d, ['core-tools']).code, 0);
  assert.equal(run(d).code, 0);
  git(d, 'checkout', '-q', 'main');
  put(d, 'plugins/core-tools/skills/a.md', 'changed\n');
  put(d, 'changes/core-tools/late.md', frag('patch', 'Fixed', '- **Late.** Two.'));
  git(d, 'add', '-A');
  git(d, 'commit', '-q', '-m', 'a plugin PR merges');
  git(d, 'checkout', '-q', 'rel');
  git(d, 'merge', '-q', '--no-edit', 'main');
  return d;
}

test('a fragment that lands on main after the release was prepared cannot just be deleted', () => {
  let d = releaseThenLateFragment();
  let r = run(d);
  assert.equal(r.code, 1, r.out);
  assert.match(errors(r.out)[0], /these fragments are still pending and the release must take them too: changes\/core-tools\/late\.md/);

  // Deleting the file is not enough: its entry would be lost.
  rmSync(join(d, 'changes/core-tools/late.md'));
  r = run(d);
  assert.equal(r.code, 1, r.out);
  let e = errors(r.out);
  assert.equal(e.length, 1, r.out);
  assert.match(e[0], /plugins\/core-tools\/CHANGELOG\.md does not have, under its 0\.5\.2 heading, the entry of changes\/core-tools\/late\.md/);
  assert.doesNotMatch(e[0], /x\.md/, 'the fragment prepare consumed is in the changelog');
  // With its entry put under the new version's heading by hand, it passes.
  const cl = readFileSync(join(d, 'plugins/core-tools/CHANGELOG.md'), 'utf8');
  put(d, 'plugins/core-tools/CHANGELOG.md', cl.replace('- **First.** One.\n', '- **First.** One.\n- **Late.** Two.\n'));
  r = run(d);
  assert.equal(r.code, 0, r.out);

  // Running prepare again on the updated branch bumps a second time and
  // leaves the first batch under a version that was never released.
  d = releaseThenLateFragment();
  assert.match(prep(d, ['core-tools']).out, /^core-tools 0\.5\.2 -> 0\.5\.3$/m);
  r = run(d);
  assert.equal(r.code, 1, r.out);
  e = errors(r.out);
  assert.equal(e.length, 1, r.out);
  assert.match(e[0], /does not have, under its 0\.5\.3 heading, the entry of changes\/core-tools\/x\.md/);

  // Making the release again from the up-to-date main works.
  git(d, 'checkout', '-q', '-b', 'rel2', 'main');
  assert.match(prep(d, ['core-tools']).out, /^core-tools 0\.5\.1 -> 0\.5\.2$/m);
  r = run(d);
  assert.equal(r.code, 0, r.out);
  assert.match(readFileSync(join(d, 'plugins/core-tools/CHANGELOG.md'), 'utf8'), /## \[0\.5\.2\][^#]*### Fixed\n\n- \*\*Late\.\*\* Two\.\n- \*\*First\.\*\* One\.\n/);
});

test("a release needs each deleted fragment's entry under the new version's heading", () => {
  const cases = {
    'a heading with nothing under it': `# Changelog\n\n## [0.5.2] — 2026-12-11\n\n## [0.5.1] — 2026-11-03\n\nold\n`,
    'the entry only under an older version': `# Changelog\n\n## [0.5.2] — 2026-12-11\n\n### Changed\n\n- other\n\n## [0.5.1] — 2026-11-03\n\n${ENTRY}\n`,
    'the entry only in the intro': `# Changelog\n\n${ENTRY}\n\n## [0.5.2] — 2026-12-11\n\n### Changed\n\n- other\n\n## [0.5.1] — 2026-11-03\n\nold\n`,
    'the entry reworded in the release PR': `# Changelog\n\n## [0.5.2] — 2026-12-11\n\n### Changed\n\n- **A change, reworded.** It happened.\n\n## [0.5.1] — 2026-11-03\n\nold\n`,
    'the entry as part of a longer line': `# Changelog\n\n## [0.5.2] — 2026-12-11\n\n### Changed\n\n${ENTRY} And more.\n\n## [0.5.1] — 2026-11-03\n\nold\n`,
  };
  for (const [what, changelog] of Object.entries(cases)) {
    const d = makeRepo();
    releaseCore(d);
    put(d, 'plugins/core-tools/CHANGELOG.md', changelog);
    const r = run(d);
    assert.equal(r.code, 1, `${what}\n${r.out}`);
    const e = errors(r.out);
    assert.equal(e.length, 1, `${what}\n${r.out}`);
    assert.match(e[0], /core-tools: .*CHANGELOG\.md does not have, under its 0\.5\.2 heading, the entry of changes\/core-tools\/x\.md/, what);
  }
});

test('a release names every deleted fragment whose entry is missing, and only those', () => {
  const d = makeRepo();
  addToBase(d, {
    'changes/core-tools/a.md': frag('patch', 'Fixed', '- **Kept.** In the changelog.'),
    'changes/core-tools/b.md': frag('patch', 'Fixed', '- **Dropped.** Line one\n  and line two.'),
    'changes/core-tools/c.md': frag('minor', 'Added', '- **Dropped too.** Gone.'),
  });
  git(d, 'checkout', '-q', '-b', 'rel');
  for (const f of ['a', 'b', 'c']) rmSync(join(d, `changes/core-tools/${f}.md`));
  put(d, 'plugins/core-tools/.claude-plugin/plugin.json', manifest('core-tools', '0.6.0'));
  put(d, 'plugins/core-tools/CHANGELOG.md', CHANGELOG['core-tools'].replace('## [0.5.1]', '## [0.6.0] — 2026-12-11\n\n### Fixed\n\n- **Kept.** In the changelog.\n- **Dropped.** Line one\n\n## [0.5.1]'));
  const r = run(d);
  assert.equal(r.code, 1, r.out);
  const e = errors(r.out);
  assert.equal(e.length, 1, r.out);
  assert.match(e[0], /the entry of changes\/core-tools\/b\.md, changes\/core-tools\/c\.md /);
});

test('entries are found whatever the line endings of the fragment and of CHANGELOG.md', () => {
  const d = makeRepo();
  addToBase(d, {
    'plugins/core-tools/CHANGELOG.md': CHANGELOG['core-tools'].replace(/\n/g, '\r\n'),
    'changes/core-tools/a.md': frag('patch', 'Fixed', '- **Two lines.** One\n  and two.').replace(/\n/g, '\r\n'),
    'changes/core-tools/b.md': frag('patch', 'Fixed', '- **Plain.** One.'),
  });
  git(d, 'checkout', '-q', '-b', 'rel');
  assert.equal(prep(d, ['core-tools']).code, 0);
  assert.match(readFileSync(join(d, 'plugins/core-tools/CHANGELOG.md'), 'utf8'), /- \*\*Two lines\.\*\* One\r\n  and two\.\r\n/);
  const r = run(d);
  assert.equal(r.code, 0, r.out);
});

test('a heading inside a code fence is not a heading', () => {
  // The new version's heading and entry only in a fenced block: no release entry.
  let d = makeRepo();
  releaseCore(d);
  put(d, 'plugins/core-tools/CHANGELOG.md', `# Changelog\n\n\`\`\`md\n## [0.5.2] — 2026-12-11\n\n### Changed\n\n${ENTRY}\n\`\`\`\n\n## [0.5.1] — 2026-11-03\n\nold\n`);
  let r = run(d);
  assert.equal(r.code, 1, r.out);
  assert.match(errors(r.out)[0], /CHANGELOG\.md has no "## 0\.5\.2" heading/);

  // A format example that already shows the next version does not block its
  // release, and prepare writes the block above the real newest heading.
  for (const fence of ['```', '~~~~']) {
    d = makeRepo();
    const example = `# Changelog\n\nFormat:\n\n${fence}md\n## [0.5.2] — YYYY-MM-DD\n\n### Fixed\n\n- **Lead.** Entry.\n${fence}\n\n`;
    addToBase(d, {
      'plugins/core-tools/CHANGELOG.md': `${example}## [0.5.1] — 2026-11-03\n\nold\n`,
      'changes/core-tools/x.md': frag('patch', 'Fixed', '- **Real.** Entry.'),
    });
    git(d, 'checkout', '-q', '-b', 'rel');
    assert.equal(prep(d, ['core-tools']).code, 0);
    assert.equal(readFileSync(join(d, 'plugins/core-tools/CHANGELOG.md'), 'utf8'),
      `${example}## [0.5.2] — 2026-12-31\n\n### Fixed\n\n- **Real.** Entry.\n\n## [0.5.1] — 2026-11-03\n\nold\n`);
    r = run(d);
    assert.equal(r.code, 0, r.out);
  }
});

test('malformed fragments fail', () => {
  for (const bad of ['no front matter\n', '---\nlevel: huge\nsection: Added\n---\nx\n', '---\nlevel: patch\nsection: Misc\n---\nx\n', '---\nlevel: patch\nsection: Added\n---\n']) {
    const d = makeRepo();
    put(d, 'changes/core-tools/bad.md', bad);
    const r = run(d);
    assert.equal(r.code, 1, bad);
    assert.match(errors(r.out)[0], /file=changes\/core-tools\/bad\.md::.*malformed fragment/);
  }
});

test('a fragment for a plugin that does not exist fails; changes/README.md is not a fragment', () => {
  const d = makeRepo();
  put(d, 'changes/ghost/x.md', frag());
  put(d, 'changes/README.md', 'no front matter, fine\n');
  const r = run(d);
  assert.equal(r.code, 1);
  const e = errors(r.out);
  assert.equal(e.length, 1);
  assert.match(e[0], /file=changes\/ghost\/x\.md::.*no plugins\/ghost\//);
});

// ------------------------------------------------------------------- prepare

function prep(d, plugins, extra = []) {
  const r = spawnSync('node', [RELEASE, 'prepare', ...plugins, '--date', '2026-12-31', ...extra], { cwd: d, encoding: 'utf8' });
  return { code: r.status, out: r.stdout + r.stderr };
}

test('prepare writes the block in each heading shape and bumps the version', () => {
  const d = makeRepo();
  put(d, 'changes/bluestep-tools/a.md', frag('minor', 'Changed', '- **T.** tools.'));
  put(d, 'changes/core-tools/a.md', frag('patch', 'Fixed', '- **C.** core.'));
  put(d, 'changes/phi-guard/b.md', frag('patch', 'Added', '- **P.** phi.'));
  const r = prep(d, ['bluestep-tools', 'core-tools', 'phi-guard']);
  assert.equal(r.code, 0, r.out);
  assert.match(r.out, /^bluestep-tools 0\.62\.0 -> 0\.63\.0$/m);
  assert.match(r.out, /^core-tools 0\.5\.1 -> 0\.5\.2$/m);
  assert.match(r.out, /^phi-guard 0\.1\.7 -> 0\.1\.8$/m);
  assert.match(r.out, /npm run gen/);
  const bt = readFileSync(join(d, 'plugins/bluestep-tools/CHANGELOG.md'), 'utf8');
  assert.match(bt, /Intro text\.\n\n## \[plugin 0\.63\.0\] — 2026-12-31\n\n### Changed\n\n- \*\*T\.\*\* tools\.\n\n## \[plugin 0\.62\.0\]/);
  const ct = readFileSync(join(d, 'plugins/core-tools/CHANGELOG.md'), 'utf8');
  assert.match(ct, /^# Changelog\n\n## \[0\.5\.2\] — 2026-12-31\n\n### Fixed\n\n- \*\*C\.\*\* core\.\n\n## \[0\.5\.1\]/);
  const pg = readFileSync(join(d, 'plugins/phi-guard/CHANGELOG.md'), 'utf8');
  assert.match(pg, /^# Changelog\n\n## 0\.1\.8 — 2026-12-31\n\n### Added\n\n- \*\*P\.\*\* phi\.\n\n### Fixed\n\n- \*\*Old fix\.\*\* Done\.\n\n## 0\.1\.7/);
  // The manifest keeps its formatting.
  assert.equal(readFileSync(join(d, 'plugins/core-tools/.claude-plugin/plugin.json'), 'utf8'), manifest('core-tools', '0.5.2'));
  assert.ok(!existsSync(join(d, 'changes/core-tools/a.md')));
  assert.ok(!existsSync(join(d, 'changes/phi-guard/b.md')));
  assert.ok(!existsSync(join(d, 'changes/phi-guard/old-one.md')), 'every fragment of the plugin is consumed');
  assert.ok(existsSync(join(d, 'changes/README.md')));
});

test('prepare: the highest level wins, and a major moves the minor while 0.x', () => {
  const d = makeRepo();
  put(d, 'changes/core-tools/a.md', frag('patch'));
  put(d, 'changes/core-tools/b.md', frag('major'));
  let r = prep(d, ['core-tools']);
  assert.match(r.out, /^core-tools 0\.5\.1 -> 0\.6\.0$/m);

  const d2 = makeRepo();
  put(d2, 'changes/core-tools/a.md', frag('minor'));
  put(d2, 'changes/core-tools/b.md', frag('patch'));
  r = prep(d2, ['core-tools']);
  assert.match(r.out, /^core-tools 0\.5\.1 -> 0\.6\.0$/m);

  const d3 = makeRepo();
  put(d3, 'plugins/core-tools/.claude-plugin/plugin.json', manifest('core-tools', '1.4.2'));
  put(d3, 'changes/core-tools/a.md', frag('major'));
  r = prep(d3, ['core-tools']);
  assert.match(r.out, /^core-tools 1\.4\.2 -> 2\.0\.0$/m);
});

test('prepare: sections are in the fixed order and entries are verbatim', () => {
  const d = makeRepo();
  put(d, 'changes/core-tools/a.md', frag('patch', 'Removed', '- **Gone.** Bye.'));
  put(d, 'changes/core-tools/b.md', frag('patch', 'Fixed', '- **Fix one.** Line one\n  continues here.'));
  put(d, 'changes/core-tools/c.md', frag('patch', 'Added', '- **New.** Hello.'));
  put(d, 'changes/core-tools/d.md', frag('patch', 'Fixed', '- **Fix two.** Second.'));
  put(d, 'changes/core-tools/e.md', frag('patch', 'Changed', '- **Chg.** Changed.'));
  assert.equal(prep(d, ['core-tools']).code, 0);
  const ct = readFileSync(join(d, 'plugins/core-tools/CHANGELOG.md'), 'utf8');
  const order = ['### Added', '### Changed', '### Fixed', '### Removed'].map((h) => ct.indexOf(h));
  assert.deepEqual([...order].sort((a, b) => a - b), order);
  assert.ok(order.every((i) => i > 0));
  assert.ok(ct.includes('- **Fix one.** Line one\n  continues here.\n- **Fix two.** Second.\n'));
});

test('prepare refuses a plugin with no fragments and writes nothing', () => {
  const d = makeRepo();
  const before = readFileSync(join(d, 'plugins/core-tools/CHANGELOG.md'), 'utf8');
  const r = prep(d, ['core-tools']);
  assert.equal(r.code, 1);
  assert.match(r.out, /no fragments under changes\/core-tools\//);
  assert.equal(readFileSync(join(d, 'plugins/core-tools/CHANGELOG.md'), 'utf8'), before);
});

test('prepare output passes check as a release', () => {
  const d = makeRepo();
  put(d, 'changes/core-tools/x.md', frag());
  git(d, 'add', '-A');
  git(d, 'commit', '-q', '-m', 'frag');
  git(d, 'checkout', '-q', 'main');
  git(d, 'merge', '-q', '--ff-only', 'pr');
  git(d, 'checkout', '-q', '-b', 'rel');
  assert.equal(prep(d, ['core-tools']).code, 0);
  const r = run(d);
  assert.equal(r.code, 0, r.out);
});

test('check accepts every heading shape prepare writes, and a CHANGELOG.md prepare creates', () => {
  const d = makeRepo();
  put(d, 'plugins/fresh/.claude-plugin/plugin.json', manifest('fresh', '0.1.0')); // no CHANGELOG.md yet
  put(d, 'changes/bluestep-tools/a.md', frag('minor'));
  put(d, 'changes/core-tools/a.md', frag());
  put(d, 'changes/fresh/a.md', frag());
  git(d, 'add', '-A');
  git(d, 'commit', '-q', '-m', 'frags');
  git(d, 'checkout', '-q', 'main');
  git(d, 'merge', '-q', '--ff-only', 'pr');
  git(d, 'checkout', '-q', '-b', 'rel');
  assert.equal(prep(d, ['bluestep-tools', 'core-tools', 'phi-guard', 'fresh']).code, 0);
  assert.match(readFileSync(join(d, 'plugins/bluestep-tools/CHANGELOG.md'), 'utf8'), /^## \[plugin 0\.63\.0\] — /m);
  assert.match(readFileSync(join(d, 'plugins/core-tools/CHANGELOG.md'), 'utf8'), /^## \[0\.5\.2\] — /m);
  assert.match(readFileSync(join(d, 'plugins/phi-guard/CHANGELOG.md'), 'utf8'), /^## 0\.1\.8 — /m);
  assert.match(readFileSync(join(d, 'plugins/fresh/CHANGELOG.md'), 'utf8'), /^## 0\.1\.1 — /m);
  const r = run(d);
  assert.equal(r.code, 0, r.out);
});

// -------------------------------------------------- fixes from code review

test('the CLI runs through a symlinked directory', (t) => {
  const d = makeRepo();
  const link = join(mkdtempSync(join(tmpdir(), 'release-link-')), 'linked');
  try { symlinkSync(join(RELEASE, '..'), link, 'junction'); } catch { t.skip('cannot create symlinks here'); return; }
  const r = spawnSync('node', [join(link, 'release.mjs'), 'prepare', 'core-tools', '--date', '2026-12-31'], { cwd: d, encoding: 'utf8' });
  assert.equal(r.status, 1);
  assert.match(r.stdout + r.stderr, /no fragments under changes\/core-tools\//, 'the CLI ran');
  rmSync(dirname(link), { recursive: true, force: true });
});

test('a fragment with a leading BOM parses', () => {
  const d = makeRepo();
  put(d, 'changes/core-tools/bom.md', '\uFEFF' + frag('patch', 'Fixed', '- **Bom.** Fine.'));
  assert.equal(run(d).code, 0);
  assert.equal(prep(d, ['core-tools']).code, 0);
  assert.match(readFileSync(join(d, 'plugins/core-tools/CHANGELOG.md'), 'utf8'), /Bom\./);
});

test('changes/<plugin>/README.md is ignored by check and prepare', () => {
  const d = makeRepo();
  put(d, 'changes/core-tools/README.md', 'no front matter, fine\n');
  put(d, 'changes/core-tools/a.md', frag());
  const r = run(d);
  assert.equal(r.code, 0, r.out);
  assert.equal(prep(d, ['core-tools']).code, 0);
  assert.ok(existsSync(join(d, 'changes/core-tools/README.md')), 'README.md is kept');
  assert.ok(!existsSync(join(d, 'changes/core-tools/a.md')));
});

test('prepare with several plugins writes nothing when one has a bad fragment', () => {
  const d = makeRepo();
  put(d, 'changes/core-tools/a.md', frag());
  put(d, 'changes/phi-guard/bad.md', 'no front matter\n');
  const paths = ['core-tools', 'phi-guard'].flatMap((n) => [`plugins/${n}/.claude-plugin/plugin.json`, `plugins/${n}/CHANGELOG.md`, `changes/core-tools/a.md`]);
  const before = paths.map((p) => readFileSync(join(d, p), 'utf8'));
  const r = prep(d, ['core-tools', 'phi-guard']);
  assert.equal(r.code, 1);
  assert.match(r.out, /malformed fragment/);
  assert.deepEqual(paths.map((p) => readFileSync(join(d, p), 'utf8')), before);
});
