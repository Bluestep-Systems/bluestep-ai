// A stand-in for the two GitHub addresses bootstrap/install.ps1 and install.sh ask, for
// launcher-test.ps1 and launcher-test.sh.
// It serves a fixed set of bootstrap tags and Releases, a stub bootstrap.ps1 per tag (it only
// prints what it was given, so the test never touches the machine), and the real launcher at
// /raw/main/bootstrap/install.ps1 (or install.sh) for the "irm | iex" and "curl | bash" forms.
//
//   node fake-github.mjs <path to install.ps1 or install.sh>   -> prints "PORT <n>" once it listens
//
// API base: http://127.0.0.1:<n>/api   raw base: http://127.0.0.1:<n>/raw
import { createServer } from 'node:http';
import { readFileSync } from 'node:fs';

const launcher = process.argv[2];

// tag -> release state. 'none' = the tag has no Release (404).
const TAGS = {
  '1.0.0': 'published',
  '1.9.0': 'published',
  '1.10.0': 'published', // the one the launcher must pick: 1.10 sorts above 1.9
  '1.11.0': 'prerelease', // pulled back
  '1.12.0': 'none',
  '1.13.0': 'draft',
  '1.14.0': 'offmain', // a published Release on a tag pushed by hand: its commit is not on main
};
// A version whose script names another version: the launcher must refuse it.
const MISMATCH = process.env.FAKE_MISMATCH === '1';

const stub = (v) =>
  [
    'param([switch]$DryRun, [switch]$SkipGitHub, [string]$VersionsFile)',
    `    $ScriptVersion = '${MISMATCH ? '9.9.9' : v}'`,
    'Write-Host "STUB bootstrap $ScriptVersion DryRun=$DryRun SkipGitHub=$SkipGitHub VersionsFile=$VersionsFile"',
    // What bootstrap.ps1 does at its end when the launcher asked for the code.
    `if (Test-Path -LiteralPath variable:global:BlueStepBootstrapExitCode) { $global:BlueStepBootstrapExitCode = ${Number(process.env.FAKE_EXIT || 0)} }`,
    '',
  ].join('\n');

// The same for the Mac. FAKE_NO_SH: the published version is from before bootstrap.sh existed.
const stubSh = (v) =>
  [
    '#!/bin/bash',
    `SCRIPT_VERSION='${MISMATCH ? '9.9.9' : v}'`,
    'printf "STUB bootstrap %s args=%s" "$SCRIPT_VERSION" "$#"',
    'for a in "$@"; do printf " [%s]" "$a"; done; echo',
    `exit ${Number(process.env.FAKE_EXIT || 0)}`,
    '',
  ].join('\n');

const server = createServer((req, res) => {
  const url = new URL(req.url, 'http://x');
  const send = (code, body, type = 'application/json') => {
    res.writeHead(code, { 'Content-Type': type });
    res.end(body);
  };
  if (process.env.FAKE_LIMIT === '1' && url.pathname.startsWith('/api/')) return send(403, JSON.stringify({ message: 'API rate limit exceeded' }));
  if (url.pathname === '/api/git/matching-refs/tags/bootstrap-v') {
    const refs = Object.keys(TAGS).map((v) => ({ ref: `refs/tags/bootstrap-v${v}` }));
    // Noise the launcher must ignore.
    refs.push({ ref: 'refs/tags/bootstrap-v2.0.0-rc1' }, { ref: 'refs/tags/bootstrap-vnext' });
    return send(200, JSON.stringify(refs));
  }
  let m = /^\/api\/releases\/tags\/bootstrap-v(\d+\.\d+\.\d+)$/.exec(url.pathname);
  if (m) {
    const state = TAGS[m[1]];
    if (!state || state === 'none') return send(404, JSON.stringify({ message: 'Not Found' }));
    // The nulls and the notes that quote the field names are there because GitHub's answers have them.
    return send(200, JSON.stringify({ name: null, body: 'notes: "draft": true, "prerelease": true', tag_name: `bootstrap-v${m[1]}`, draft: state === 'draft', prerelease: state === 'prerelease' }));
  }
  m = /^\/api\/compare\/main\.\.\.bootstrap-v(\d+\.\d+\.\d+)$/.exec(url.pathname);
  if (m && TAGS[m[1]]) {
    const off = TAGS[m[1]] === 'offmain';
    return send(200, JSON.stringify({ status: off ? 'diverged' : 'behind', ahead_by: off ? 2 : 0, behind_by: 4 }));
  }
  m = /^\/raw\/bootstrap-v(\d+\.\d+\.\d+)\/bootstrap\/bootstrap\.ps1$/.exec(url.pathname);
  if (m && TAGS[m[1]]) return send(200, stub(m[1]), 'text/plain');
  m = /^\/raw\/bootstrap-v(\d+\.\d+\.\d+)\/bootstrap\/bootstrap\.sh$/.exec(url.pathname);
  if (m && TAGS[m[1]] && process.env.FAKE_NO_SH !== '1') return send(200, stubSh(m[1]), 'text/plain');
  if (url.pathname === '/raw/main/bootstrap/install.ps1' || url.pathname === '/raw/main/bootstrap/install.sh') return send(200, readFileSync(launcher, 'utf8'), 'text/plain');
  return send(404, JSON.stringify({ message: 'Not Found' }));
});

server.listen(0, '127.0.0.1', () => console.log(`PORT ${server.address().port}`));
