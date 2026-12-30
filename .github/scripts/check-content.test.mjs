// The values that must warn are put together at run time, so this file does not
// warn on itself. None of them is real.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { addedLines, binaryFiles, kindsIn, maskName } from './check-content.mjs';

const SCRIPT = fileURLToPath(new URL('./check-content.mjs', import.meta.url));
const ORG = 'an organization id';
const RECORD = 'a record id';
const SITE = 'a bluestep.net site that is not a shared one';
const EMAIL = 'an email address';
const PATH = "a path on someone's machine";

const tenant = 'U' + '987' + '012';
const record = ['530024', '98701'].join('___');
const site = ['acmeclinic', 'bluestep', 'net'].join('.');
const email = ['jo.roe', 'acmeclinic.com'].join('@');
const person = 'jo' + 'roe';

const cases = [
  [ORG, [tenant, `/x/${tenant}/Comp/draft`, `${tenant}_backup`, `"${tenant}"`, `%2F${tenant}%2F`, `"\\n${tenant}"`]],
  [RECORD, [record, `script ${record},`, `id_${record}`, `900___1 and ${record}`]],
  [SITE, [site, `https://${site}/b/x`, site.toUpperCase(), `https://task.${site}`, `gateway.bluestep.net and ${site}`, `${site}-hosted`, `-${site}`, `<stage>-x.${site}`]],
  [EMAIL, [email, `<${email}>`, `mailto:${email}.`, ['jo', 'bluestep.net'].join('@'), ['git', 'acmeclinic.com'].join('@'), `${email}.png`]],
  [PATH, [
    `C:\\Users\\${person}\\code`, `C:\\\\Users\\\\${person}`, `c:/users/${person}`, `/c/Users/${person}/x`,
    `/mnt/c/Users/${person}`, `/c/users/${person}`, `/d/Users/${person}`, `/mnt/c/users/${person}`, `/cygdrive/c/Users/${person}`, `~/.claude/projects/C--Users-${person}-code`, `/home/${person}`, `"/home/${person}/x"`, `file:///home/${person}`,
    `/Users/${person}/x`, `\\\\wsl.localhost\\ubuntu\\home\\${person}`, `\\\\wsl$\\ubuntu\\home\\${person}`,
  ]],
];
for (const [kind, texts] of cases) {
  test(`warns: ${kind}`, () => {
    for (const text of texts) assert.deepEqual(kindsIn(text), [kind], text);
  });
}

const clean = {
  [ORG]: ['U123456', 'U######', '/x/U123456/Comp', 'aU' + '9870123', 'U' + '9870123'],
  [RECORD]: ['530024___41', '900___77', '530024___123', '<class>___<number>', '1000001__FID_probe'],
  [SITE]: ['https://gateway.bluestep.net/support', 'files.bluestep.net', '<org>.bluestep.net', '*.bluestep.net', '${org}.bluestep.net', '<org>-dev.bluestep.net', 'U123456.bluestep.net', 'bluestep.net'],
  [EMAIL]: ['name@example.com', 'a@mail.example.org', 'dev@site.test', 'alpha@someclinic-invented.org', 'git@github.com:o/r.git', 'ssh://git@git.site.io/o/r', 'a git@github.com remote', 'logo@2x.png', 'noreply@anthropic.com', 'actions/checkout@v4', 'pkg@1.2.3', 'bluestep-tools@bluestep'],
  [PATH]: ['C:\\Users\\…', 'C:\\Users\\...', 'C:\\Users\\<you>\\x', 'C:\\Users\\%USERNAME%', '/home/$USER', '/home/runner/work', 'C:\\Users\\dev\\proj', 'https://site.example/home/page', '$DT/home/docs-copy', '~/home/x', 'api.github.com/users/x', 'GET /b/users/list', '/b/Users/list', 'https://api.site.io/v/Users/list', 'C--Users-dev-proj', 'under /home/user.', 'C:\\Users\\dev.', '/home/you…', '/home/ubuntu'],
};
for (const [kind, texts] of Object.entries(clean)) {
  test(`passes: not ${kind}`, () => {
    for (const text of texts) assert.deepEqual(kindsIn(text), [], text);
  });
}

test('one line can hold several kinds, each named once', () => {
  assert.deepEqual(kindsIn(`${tenant} ${tenant} ${email}`), [ORG, EMAIL]);
});

test('a very long line does not hang it', () => {
  const start = Date.now();
  for (const c of ['a', '.', '/', '1', 'a.', 'a@', 'U1', '\\']) kindsIn(c.repeat(1_000_000 / c.length));
  for (const head of ['/home/a', 'C:\\Users\\a', 'C--Users-a']) kindsIn(`${head}${'.'.repeat(1_000_000)}b`);
  assert.ok(Date.now() - start < 5000);
});

test('maskName hides what looks private in a file name, and nothing else', () => {
  assert.equal(maskName(`docs/${tenant}/U123456/a.md`), 'docs/***/U123456/a.md');
  assert.equal(maskName('docs/a.md'), 'docs/a.md');
  assert.equal(maskName(`${['jo.roe', site].join('@')}/x`), '***/x');
  assert.equal(maskName('a/C--Users-' + 'jo-roe-code/x'), 'a/***/x');
  assert.equal(maskName(`${tenant}-${tenant}`), '***-***');
});

test('binaryFiles reads plain and renamed entries', () => {
  assert.deepEqual(binaryFiles('1\t2\ta.md\0-\t-\tb.bin\0' + '0\t0\t\0old\0new\0-\t-\t\0o.bin\0n.bin\0'), ['b.bin', 'n.bin']);
});

test('addedLines counts lines, and reads header lookalikes as text', () => {
  const diff = [
    'diff --git a/a b.md b/a b.md', '--- a/a b.md\t', '+++ b/a b.md\t',
    '@@ -3,2 +3,3 @@ ctx', '--- old', '-old', '+one', '+++ b/fake.md', '+@@ -1 +1 @@',
    '@@ -9 +10 @@', '-x', '\\ No newline at end of file', '+four',
    'diff --git a/gone.md b/gone.md', '--- a/gone.md', '+++ /dev/null', '@@ -1 +0,0 @@', '-bye', '',
  ].join('\n');
  assert.deepEqual(addedLines(diff), [
    { file: 'a b.md', line: 3, text: 'one' },
    { file: 'a b.md', line: 4, text: '++ b/fake.md' },
    { file: 'a b.md', line: 5, text: '@@ -1 +1 @@' },
    { file: 'a b.md', line: 10, text: 'four' },
  ]);
});

test('on a real diff: warns on added lines only, exits 0, never prints the text', () => {
  const dir = mkdtempSync(path.join(tmpdir(), 'check-content-'));
  try {
    const git = (...args) => {
      const run = spawnSync('git', ['-c', 'user.name=t', '-c', 'user.email=t@example.com', '-c', 'commit.gpgsign=false', '-c', 'core.autocrlf=false', ...args], { cwd: dir, encoding: 'utf8' });
      assert.equal(run.status, 0, run.stderr);
      return run.stdout.trim();
    };
    const write = (f, s) => { mkdirSync(path.dirname(path.join(dir, f)), { recursive: true }); writeFileSync(path.join(dir, f), s); };
    const commit = () => { git('add', '.'); git('commit', '-qm', 'x'); return git('rev-parse', 'HEAD'); };
    const check = (...args) => spawnSync(process.execPath, [SCRIPT, ...args], { cwd: dir, encoding: 'utf8' });

    git('init', '-q');
    const old = 'U' + '555' + '012';
    write('old.md', `was here ${old}\nb\nc\nd\n`);
    const base = commit();

    write('ok.md', 'U123456\n');
    const good = commit();
    const quiet = check('--base', base, '--head', good);
    assert.equal(quiet.status, 0);
    assert.doesNotMatch(quiet.stdout, /::warning/);

    git('mv', 'old.md', 'moved.md');
    write('moved.md', `was here ${old}\nb\nc\nd\nnew ${tenant}\n`);
    write('dist/gen.md', `${tenant}\n`);
    write('sub dir/a,b%é.md', `x\n${email}\n`);
    write(`docs/${tenant}/a.md`, `${email}\n`);
    write('utf16.md', Buffer.from(`${tenant}\n`, 'utf16le'));
    write('logo.png', Buffer.from([0, 1, 2]));
    commit();
    const run = check('--base', base);
    assert.equal(run.status, 0, run.stderr);
    const warnings = run.stdout.split('\n').filter((l) => l.startsWith('::warning'));
    assert.equal(warnings.length, 5, run.stdout);
    assert.match(run.stdout, /^::warning file=moved\.md,line=5::.*an organization id/m);
    assert.match(run.stdout, /^::warning file=sub dir\/a%2Cb%25é\.md,line=2::.*an email address/m);
    assert.match(run.stdout, /^::warning file=docs\/\*\*\*\/a\.md,line=1::.*the file's name looks like it holds an organization id/m);
    assert.match(run.stdout, /^::warning file=docs\/\*\*\*\/a\.md,line=1::.*an email address/m);
    assert.match(run.stdout, /^::warning file=utf16\.md,line=1::.*not checked/m);
    for (const secret of [tenant, email, old]) assert.ok(!(run.stdout + run.stderr).includes(secret));

    assert.match(run.stdout, /1 file\(s\) not read/);

    // A rename is a new name; a deleted file is nothing to check.
    git('mv', 'ok.md', `${tenant}.md`);
    git('rm', '-q', 'utf16.md');
    commit();
    const renamed = check('--base', 'HEAD~1').stdout;
    assert.match(renamed, /^::warning file=\*\*\*\.md,line=1::.*the file's name/m);
    assert.doesNotMatch(renamed, /utf16/);
    git('checkout', '-q', '--detach', 'HEAD~1');

    // main moves on and drops a line the branch still has: not the PR's doing.
    const branch = git('rev-parse', 'HEAD');
    git('checkout', '-q', '--detach', base);
    write('old.md', 'b\nc\nd\n');
    const moved = commit();
    git('checkout', '-q', '--detach', good);
    assert.doesNotMatch(check('--base', moved).stdout, /::warning/);
    assert.equal(check('--base', moved, '--head', branch).stdout, run.stdout);

    assert.equal(check('--base', 'no-such-ref').status, 1);
    assert.equal(check().status, 1);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
