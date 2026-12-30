#!/usr/bin/env node
// Warns when a line that a pull request adds looks like something this public
// repo must not hold: an organization or record id, a customer's site, an email
// address, or a path on someone's machine.
//
// It is a hint for the author and the reviewer, so a match never fails the job.
// It exits 1 only when it could not do its work (bad arguments, git failed).
// It prints the file, the line and the kind of match, NEVER the matched text:
// the CI log is public. It cannot find the name of a customer or a person.
//
// Usage: node .github/scripts/check-content.mjs --base <ref> [--head <ref>]
// (head defaults to HEAD). dist/ is skipped: it is generated from plugins/.

import { spawnSync } from 'node:child_process';
import { pathToFileURL } from 'node:url';

// Made-up values that may appear. Add one here when it is clearly not real.
const TENANTS = new Set(['U123456', 'U654321', 'U000000']);
// Class 900 does not exist; the rest are the record numbers our examples use.
const RECORD = /^900___|___(?:\d|41|123|1234|12345|123456)$/;
// BlueStep's own shared sites, then the names our examples use for "some site".
const SITES = new Set([
  'gateway', 'files', 'bluehq', 'mail', 'www',
  'x', 'example', 'your-org', 'yourorg', 'my-org', 'myorg',
]);
// Reserved for examples (RFC 2606), plus the made-up domain the hook tests use.
const EMAIL_DOMAIN = /(?:^|\.)(?:example\.(?:com|org|net)|example|test|invalid|localhost)$|-invented\.org$/i;
const EMAILS = new Set(['noreply@anthropic.com']);
const IMAGE = /\.(?:png|svg|jpe?g|gif|webp)$/i; // logo@2x.png
const USERS = new Set([
  'user', 'username', 'you', 'your-name', 'yourname', 'name', 'me', 'someone', 'dev', 'u', 'f', 'x',
  'runner', 'node', 'public', 'default',
]);

// Each pattern starts with a lookbehind so that a long line is tried once per
// word, not once per character.
const NAME = String.raw`([\p{L}\p{N}_][^\\/\s"'\x60<>|:*?,;()\[\]{}]*)`;
const PATTERNS = [
  {
    kind: 'an organization id',
    re: /(?<![A-Za-z0-9])U\d{6}(?![A-Za-z0-9])/g,
    ok: (m) => TENANTS.has(m[0]),
  },
  {
    kind: 'a record id',
    re: /(?<!\d)\d+___\d+/g,
    ok: (m) => RECORD.test(m[0]),
  },
  {
    kind: 'a bluestep.net site that is not a shared one',
    re: /(?<![a-z0-9.-])([a-z0-9.-]+)\.bluestep\.net(?![a-z0-9-])/gi,
    ok: (m) => SITES.has(m[1].toLowerCase()),
  },
  {
    kind: 'an email address',
    re: /(?<![A-Za-z0-9._%+-])([A-Za-z0-9._%+-]+)@((?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,})(?![A-Za-z0-9-])/g,
    // git@host is a remote, not a person.
    ok: (m) => m[1] === 'git' || EMAILS.has(m[0].toLowerCase()) || EMAIL_DOMAIN.test(m[2]) || IMAGE.test(m[2]),
  },
  ...[
    // C:\Users\name, C:/Users/name, "C:\\Users\\name", /c/Users/name, /mnt/c/Users/name
    new RegExp(String.raw`(?<![\p{L}\p{N}])(?:[a-z]:[\\/]+|\/(?:mnt\/)?[a-z]\/)users[\\/]+${NAME}`, 'giu'),
    // /home/name and macOS's /Users/name, but not a web address that has them in its path
    new RegExp(String.raw`(?<![\p{L}\p{N}_.~)}\\/-])\/+(?:home|Users)\/+${NAME}`, 'gu'),
    // \\wsl.localhost\distro\home\name, \\wsl$\distro\home\name
    new RegExp(String.raw`(?<![\p{L}\p{N}])wsl(?:\.localhost|\$)[\\/]+[^\\/\s]+[\\/]+home[\\/]+${NAME}`, 'giu'),
  ].map((re) => ({
    kind: "a path on someone's machine",
    re,
    ok: (m) => USERS.has(m[1].toLowerCase()),
  })),
];

/** The kinds of private detail a line seems to hold, each once. */
export function kindsIn(line) {
  const kinds = new Set();
  for (const { kind, re, ok } of PATTERNS) {
    for (const m of line.matchAll(re)) {
      if (!ok(m)) { kinds.add(kind); break; }
    }
  }
  return [...kinds];
}

/**
 * The added lines of a `git diff --unified=0`: { file, line, text }. It counts
 * the lines each hunk header announces, so an added line that itself looks like
 * a diff header is still read as text.
 */
export function addedLines(diff) {
  const out = [];
  let file = null;
  let line = 0;
  let removed = 0;
  let added = 0;
  for (const raw of diff.split('\n')) {
    if (removed > 0 && raw.startsWith('-')) { removed--; continue; }
    if (added > 0 && raw.startsWith('+')) {
      out.push({ file, line: line++, text: raw.slice(1) });
      added--;
      continue;
    }
    const hunk = /^@@ -\d+(?:,(\d+))? \+(\d+)(?:,(\d+))? @@/.exec(raw);
    if (hunk) {
      removed = Number(hunk[1] ?? 1);
      line = Number(hunk[2]);
      added = Number(hunk[3] ?? 1);
    } else if (raw.startsWith('+++ ')) {
      // git ends a name that has a space with a tab, and quotes one that has
      // a control character or a quote; the quoted form is good enough here.
      file = raw.slice(4).replace(/\t$/, '').replace(/^"?b\//, '').replace(/"$/, '');
    }
  }
  return out;
}

const escapeData = (s) => s.replace(/%/g, '%25').replace(/\r/g, '%0D').replace(/\n/g, '%0A');
const escapeProperty = (s) => escapeData(s).replace(/:/g, '%3A').replace(/,/g, '%2C');

function parseArgs(argv) {
  const args = { head: 'HEAD' };
  for (let i = 0; i < argv.length; i += 2) {
    const key = { '--base': 'base', '--head': 'head' }[argv[i]];
    const value = argv[i + 1];
    if (!key || !value || value.startsWith('-')) return null;
    args[key] = value;
  }
  return args.base ? args : null;
}

function main(argv) {
  const args = parseArgs(argv);
  if (!args) {
    console.log('::error::usage: check-content.mjs --base <ref> [--head <ref>]');
    return 1;
  }
  // Three dots: from the merge base, so only what the PR itself adds. The
  // options undo any diff setting of the machine that would change the format.
  const git = spawnSync('git', [
    '-c', 'core.quotePath=false', 'diff', '--unified=0', '--inter-hunk-context=0', '--find-renames',
    '--no-color', '--no-ext-diff', '--no-textconv', '--src-prefix=a/', '--dst-prefix=b/',
    `${args.base}...${args.head}`, '--', ':(top)', ':(top,exclude)dist',
  ], { encoding: 'utf8', maxBuffer: 1024 ** 3 });
  if (git.error || git.status !== 0) {
    console.log(`::error::git diff failed: ${escapeData(git.error?.message ?? git.stderr.trim())}`);
    return 1;
  }

  const lines = addedLines(git.stdout);
  let hits = 0;
  for (const { file, line, text } of lines) {
    for (const kind of kindsIn(text)) {
      hits++;
      console.log(`::warning file=${escapeProperty(file)},line=${line}::${escapeData(file)}:${line} looks like it holds ${kind}. If it is real, replace it with a made-up one.`);
    }
  }
  console.log(hits
    ? `${hits} possible private detail(s) in ${lines.length} added line(s). This is a warning: the reviewer decides.`
    : `${lines.length} added line(s) OK.`);
  return 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  process.exitCode = main(process.argv.slice(2));
}
