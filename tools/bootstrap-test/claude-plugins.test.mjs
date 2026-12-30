// Tests bootstrap/claude-plugins.mjs with a made-up claude CLI (mac/fake-claude) and a throwaway
// profile. Each name says which decision of docs/decisions/machine-bootstrap.md it checks.
// Linux, WSL or a Mac: node --test tools/bootstrap-test/claude-plugins.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { chmodSync, copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const script = join(here, '../../bootstrap/claude-plugins.mjs');
const versions = {
  plugins: {
    'bluestep-tools': { id: 'bluestep-tools@bluestep', min: '0.52.0' },
    'bluestep-one': { id: 'bluestep-one@bluestep', requires: ['bluestep-tools'] },
    'one-tools': {
      id: 'one-tools@bluestep-internal', min: '0.13.0', requires: ['bluestep-one'],
      marketplace: { name: 'bluestep-internal', source: 'https://github.com/Bluestep-Systems/bluestep-ai-internal.git' },
      accessRepo: 'Bluestep-Systems/bluestep-ai-internal',
    },
  },
};
const GITHUB = { source: 'github', repo: 'Bluestep-Systems/bluestep-ai' };
const NO = ['--choice', 'phi-guard=no:x', '--choice', 'one-tools=omit', '--choice', 'bluestep-one=no:x'];

function profile({ settings, known, installed, managed, spec = versions } = {}) {
  const dir = mkdtempSync(join(tmpdir(), 'claude-plugins-'));
  const p = { dir, config: join(dir, 'claude'), log: join(dir, 'log'), managed: join(dir, 'managed') };
  mkdirSync(join(p.config, 'plugins'), { recursive: true });
  mkdirSync(p.managed);
  writeFileSync(p.log, '');
  writeFileSync(join(dir, 'versions.json'), JSON.stringify(spec));
  copyFileSync(join(here, 'mac/fake-claude'), join(dir, 'fake-claude')); // outside this repo's package.json
  writeFileSync(join(dir, 'fake'), `#!/bin/sh\nexec "${process.execPath}" "${join(dir, 'fake-claude')}" "$@"\n`);
  chmodSync(join(dir, 'fake'), 0o755);
  if (settings !== undefined) writeFileSync(join(p.config, 'settings.json'), typeof settings === 'string' ? settings : JSON.stringify(settings));
  if (known) writeFileSync(join(p.config, 'plugins/known_marketplaces.json'), JSON.stringify(known));
  if (installed) {
    const plugins = Object.fromEntries(Object.entries(installed).map(([id, v]) => [id, [{ scope: 'user', ...(typeof v === 'string' ? { version: v } : v) }]]));
    writeFileSync(join(p.config, 'plugins/installed_plugins.json'), JSON.stringify({ plugins }));
  }
  if (managed) writeFileSync(join(p.managed, 'managed-settings.json'), JSON.stringify(managed));
  return p;
}

function run(p, mode, args = NO, vars = {}, cli = true) {
  const env = { PATH: process.env.PATH, HOME: p.dir, USER: 'x', CLAUDE_CONFIG_DIR: p.config, STUB_LOG: p.log, BLUESTEP_BOOTSTRAP_MANAGED_DIR: p.managed, ...vars };
  const r = spawnSync(process.execPath, [script, mode, '--versions', join(p.dir, 'versions.json'), ...(cli ? ['--claude', join(p.dir, 'fake')] : []), ...args], { env, encoding: 'utf8' });
  const lines = r.stdout.trim().split('\n').map((l) => l.split('\t'));
  assert.equal(lines.at(-1)[0], 'done', r.stdout + r.stderr);
  const out = { lines, results: {}, order: [], calls: readFileSync(p.log, 'utf8') };
  for (const [kind, item, status, detail] of lines) if (kind === 'result') { out.results[item.replace('claude-code: ', '')] = [status, detail]; out.order.push(item.replace('claude-code: ', '')); }
  return out;
}
const settingsOf = (p) => JSON.parse(readFileSync(join(p.config, 'settings.json'), 'utf8'));
const backups = (p) => readdirSync(p.config).filter((f) => f.endsWith('.bak'));

test('9: a new profile gets the marketplace and the two base plugins, and a second run changes nothing', () => {
  const p = profile();
  const r = run(p, 'apply');
  for (const i of ['marketplace bluestep', 'bluestep-tools', 'core-tools', 'auto-update bluestep']) assert.equal(r.results[i][0], 'installed', i);
  assert.equal(r.results['phi-guard'][0], 'skipped');
  assert.equal(r.results['one-tools'], undefined);
  const before = readFileSync(join(p.config, 'settings.json'), 'utf8');
  const again = run(p, 'apply');
  assert.ok(Object.values(again.results).every(([s]) => s === 'ok' || s === 'skipped'), JSON.stringify(again.results));
  assert.equal(readFileSync(join(p.config, 'settings.json'), 'utf8'), before);
});

test('9: a dry run runs nothing that changes, with and without the CLI', () => {
  for (const cli of [true, false]) {
    const p = profile();
    const r = run(p, 'apply', [...NO, '--dry-run'], {}, cli);
    assert.equal(r.results['bluestep-tools'][0], 'would install');
    assert.doesNotMatch(r.calls, /add|install|update|disable/);
    assert.ok(!existsSync(join(p.config, 'settings.json')));
  }
});

test('9: a marketplace under the old repo name, or from another source, is left as is', () => {
  for (const [source, says] of [[{ source: 'github', repo: 'Bluestep-Systems/bspecs' }, /old name/], [{ source: 'directory', path: '/x/bluestep-ai' }, /another source/], [{ source: 'git', url: 'git@github.com:bluestep-systems/bluestep-ai.git' }, /^registered, git/]]) {
    const r = run(profile({ known: { bluestep: { source } } }), 'apply');
    assert.equal(r.results['marketplace bluestep'][0], 'ok');
    assert.match(r.results['marketplace bluestep'][1], says);
    assert.doesNotMatch(r.calls, /marketplace (add|remove)/);
  }
});

test('9: a source the user settings name is the one that is added', () => {
  const r = run(profile({ settings: { extraKnownMarketplaces: { bluestep: { source: { source: 'directory', path: '/x/repo' } } } } }), 'apply');
  assert.match(r.calls, /marketplace add \/x\/repo --scope user/);
});

test('9: a marketplace from managed settings is left to the organization', () => {
  const p = profile({ managed: { extraKnownMarketplaces: { bluestep: { source: GITHUB, autoUpdate: false } } } });
  const r = run(p, 'apply');
  assert.match(r.results['marketplace bluestep'][1], /managed settings/);
  assert.doesNotMatch(r.calls, /marketplace add/);
  assert.match(r.results['auto-update bluestep'][1], /^off, by managed settings/);
});

test('9: a marketplace that cannot be added stops only what needs it', () => {
  const r = run(profile(), 'apply', NO, { FAKE_FAIL: 'marketplace add' });
  assert.equal(r.results['marketplace bluestep'][0], 'failed');
  assert.equal(r.results['bluestep-tools'][0], 'skipped');
  assert.equal(r.results['auto-update bluestep'], undefined);
});

test('10: a plugin below its minimum is updated, then installed again for what the new version needs', () => {
  const r = run(profile({ known: { bluestep: { source: GITHUB } }, installed: { 'bluestep-tools@bluestep': '0.40.0' } }), 'apply');
  assert.deepEqual(r.results['bluestep-tools'][0], 'updated');
  assert.match(r.results['bluestep-tools'][1], /0\.40\.0 -> 0\.66\.0/);
  assert.match(r.calls, /plugin update bluestep-tools@bluestep --scope user\n[\s\S]*plugin install bluestep-tools@bluestep --scope user/);
});

test('10: a pre-release of the minimum is below it, and a plugin at the minimum is left alone', () => {
  const at = (v) => run(profile({ known: { bluestep: { source: GITHUB } }, installed: { 'bluestep-tools@bluestep': v } }), 'apply').results['bluestep-tools'][0];
  assert.equal(at('0.52.0-beta'), 'updated');
  assert.equal(at('0.52.0'), 'ok');
  assert.equal(at('0.100.0'), 'ok');
});

test('10: a plugin the user turned off stays off, also through an update', () => {
  const p = profile({ settings: { enabledPlugins: { 'bluestep-tools@bluestep': false } }, known: { bluestep: { source: GITHUB } }, installed: { 'bluestep-tools@bluestep': '0.40.0' } });
  const r = run(p, 'apply');
  assert.match(r.results['bluestep-tools'][1], /kept disabled/);
  assert.equal(settingsOf(p).enabledPlugins['bluestep-tools@bluestep'], false);
});

test('10: an update that does not reach the minimum fails, and what requires it waits', () => {
  const p = profile({ known: { bluestep: { source: GITHUB } }, installed: { 'bluestep-tools@bluestep': '0.40.0' } });
  const r = run(p, 'apply', ['--choice', 'bluestep-one=yes'], { FAKE_SERVES: '{"bluestep-tools@bluestep":"0.45.0"}' });
  assert.equal(r.results['bluestep-tools'][0], 'failed');
  assert.match(r.results['bluestep-tools'][1], /left it at 0\.45\.0, still below 0\.52\.0/);
  assert.equal(r.results['bluestep-one'][0], 'skipped');
  assert.doesNotMatch(r.calls, /install bluestep-one/);
});

test('10: an old plugin at managed scope is for IT', () => {
  const r = run(profile({ known: { bluestep: { source: GITHUB } }, installed: { 'bluestep-tools@bluestep': { version: '0.40.0', scope: 'managed' } } }), 'apply');
  assert.equal(r.results['bluestep-tools'][0], 'needs IT');
});

test('10: one-tools brings bluestep-one, and goes in after it', () => {
  const r = run(profile(), 'apply', ['--choice', 'phi-guard=no:x', '--choice', 'one-tools=yes', '--choice', 'bluestep-one=omit']);
  assert.equal(r.results['bluestep-one'][0], 'installed');
  assert.match(r.results['bluestep-one'][1], /needed by one-tools/);
  assert.equal(r.results['one-tools'][0], 'installed');
  assert.ok(r.order.indexOf('bluestep-one') < r.order.indexOf('one-tools'));
  assert.equal(r.results['auto-update bluestep-internal'][0], 'installed');
  assert.ok(r.lines.some(([k, v]) => k === 'flag' && v === 'one-tools'));
});

test('10: one-tools chosen with no access yet still brings what it requires', () => {
  const r = run(profile(), 'apply', ['--choice', 'one-tools=needs:ask for access']);
  assert.deepEqual(r.results['one-tools'], ['needs you', 'ask for access']);
  assert.equal(r.results['bluestep-one'][0], 'installed');
  assert.doesNotMatch(r.calls, /internal/);
});

test('10: an installed one-tools is brought up to date with nobody asked, staff option or not', () => {
  const internal = { source: { source: 'git', url: versions.plugins['one-tools'].marketplace.source } };
  const p = profile({ known: { bluestep: { source: GITHUB }, 'bluestep-internal': internal }, installed: { 'one-tools@bluestep-internal': '0.12.0' } });
  const r = run(p, 'apply', NO);
  assert.equal(r.results['one-tools'][0], 'updated');
  assert.equal(r.results['bluestep-one'][0], 'installed');
});

test('10: a one-tools from another marketplace is never doubled, nor asked about', () => {
  const p = profile({ known: { bluestep: { source: GITHUB } }, installed: { 'one-tools@bluestep': '0.10.0' } });
  assert.deepEqual(run(p, 'plan', []).lines.filter(([k]) => k === 'lacks').map(([, v]) => v), ['phi-guard', 'bluestep-one']);
  const r = run(p, 'apply', ['--choice', 'one-tools=yes']);
  assert.match(r.results['one-tools'][1], /do not keep both/);
  assert.doesNotMatch(r.calls, /install one-tools/);
});

test('10: a requirement missing from tool-versions.json is a failure, not a guess', () => {
  const spec = structuredClone(versions);
  spec.plugins['bluestep-one'].requires = ['nothing-here'];
  const r = run(profile({ spec }), 'apply', ['--choice', 'bluestep-one=yes']);
  assert.equal(r.results['nothing-here'][0], 'failed');
});

test('11: auto-update keeps the other settings, and the backup is the file before the run', () => {
  const settings = '{"hooks":{"x":"a && b < c"},"n":1,"extraKnownMarketplaces":{"mine":{"source":{"source":"github","repo":"a/b"}}}}';
  const p = profile({ settings });
  const r = run(p, 'apply');
  assert.equal(r.results['auto-update bluestep'][0], 'installed');
  const now = settingsOf(p);
  assert.equal(now.hooks.x, 'a && b < c');
  assert.equal(now.extraKnownMarketplaces.mine.source.repo, 'a/b');
  assert.equal(now.extraKnownMarketplaces.bluestep.autoUpdate, true);
  assert.equal(backups(p).length, 1);
  assert.equal(readFileSync(join(p.config, backups(p)[0]), 'utf8'), settings);
});

test('11: a value the user set, on or off, is left as it is', () => {
  for (const autoUpdate of [true, false]) {
    const p = profile({ settings: { extraKnownMarketplaces: { bluestep: { source: GITHUB, autoUpdate } } }, known: { bluestep: { source: GITHUB } } });
    const r = run(p, 'apply');
    assert.equal(r.results['auto-update bluestep'][0], 'ok');
    assert.equal(settingsOf(p).extraKnownMarketplaces.bluestep.autoUpdate, autoUpdate);
    assert.equal(backups(p).length, 0);
  }
  const off = run(profile({ known: { bluestep: { source: GITHUB, autoUpdate: false } } }), 'apply');
  assert.match(off.results['auto-update bluestep'][1], /turned off in Claude Code/);
});

test('11: a settings.json that is not valid JSON is never written', () => {
  const p = profile({ settings: '{ "a": 1, // mine\n}', known: { bluestep: { source: GITHUB } }, installed: { 'bluestep-tools@bluestep': '0.66.0', 'core-tools@bluestep': '0.1.0' } });
  const r = run(p, 'apply');
  assert.equal(r.results['auto-update bluestep'][0], 'needs you');
  assert.equal(readFileSync(join(p.config, 'settings.json'), 'utf8'), '{ "a": 1, // mine\n}');
});

test('11: what turns every auto-update off is named, and the desktop app has its note', () => {
  const p = profile({ settings: { env: { DISABLE_AUTOUPDATER: '1' } } });
  const r = run(p, 'apply', [...NO, '--desktop']);
  assert.match(r.results['auto-update bluestep'][1], /DISABLE_AUTOUPDATER \(settings\.json env\)/);
  assert.match(r.results['auto-update bluestep'][1], /desktop app it does not run/);
});

test('plan: says what is lacking', () => {
  const lacks = (p, cli) => run(p, 'plan', [], {}, cli).lines.filter(([k]) => k === 'lacks').map(([, v]) => v);
  assert.deepEqual(lacks(profile(), true), ['phi-guard', 'one-tools', 'bluestep-one']);
  assert.deepEqual(lacks(profile({ installed: { 'phi-guard@bluestep': '1.0.0', 'bluestep-one@bluestep': '1.0.0' } }), false), ['one-tools']);
});

test('a claude that cannot answer is one failed item, not a crash', () => {
  const r = run(profile(), 'apply', NO, { FAKE_FAIL: 'list' });
  assert.equal(r.results.plugins[0], 'failed');
});
