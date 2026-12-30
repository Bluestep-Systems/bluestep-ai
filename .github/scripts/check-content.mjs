#!/usr/bin/env node
// Warns when a line that a pull request adds looks like something this public
// repo must not hold: an organization or record id, a customer's site, an email
// address, or a path on someone's machine. It checks the names of added files
// too, and names each file, images aside, that git cannot read as text.
//
// It is a hint for the author and the reviewer, so a match never fails the job.
// It exits 1 only when it could not do its work (bad arguments, git failed).
// It prints the file, the line and the kind of match, NEVER the matched text:
// the CI log is public (a match in a file's own name shows as ***). It cannot find the name of a customer or a person.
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
const RETINA = /^\dx\.(?:png|svg|jpe?g|gif|webp)$/i; // logo@2x.png
const IMAGE = /\.(?:png|jpe?g|gif|webp|ico)$/i; // not svg: that is text
const USERS = new Set([
  'user', 'username', 'you', 'your-name', 'yourname', 'name', 'me', 'someone', 'dev', 'u', 'f', 'x',
  'runner', 'runneradmin', 'node', 'ubuntu', 'vscode', 'public', 'default', 'administrator', 'your-user',
]);

// Each pattern starts with a lookbehind so that a long line is tried once per
// word, not once per character.
const NAME = String.raw`([\p{L}\p{N}_][^\\/\s"'\x60<>|:*?,;()\[\]{}]*)`;
const PATTERNS = [
  {
    kind: 'an organization id',
    // Also right after an encoded slash (%2F) or an escape such as \n.
    re: /(?:(?<![A-Za-z0-9])|(?<=%[0-9A-Fa-f]{2}|\\[nrt]))U\d{6}(?![A-Za-z0-9])/g,
    ok: (m) => TENANTS.has(m[0]),
  },
  {
    kind: 'a record id',
    re: /(?<!\d)\d+___\d+/g,
    ok: (m) => RECORD.test(m[0]),
  },
  {
    kind: 'a bluestep.net site that is not a shared one',
    re: /(?<![a-z0-9.-])([a-z0-9.-]+)\.bluestep\.net(?![a-z0-9])/gi,
    // <org>-dev and ${org}-dev are placeholders too.
    ok: (m) => (/^-[^.]*$/.test(m[1]) && /[>}]/.test(m.input[m.index - 1] ?? '')) || SITES.has(m[1].toLowerCase()) || TENANTS.has(m[1].toUpperCase()),
  },
  {
    kind: 'an email address',
    re: /(?<![A-Za-z0-9._%+-])([A-Za-z0-9._%+-]+)@((?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,})(?![A-Za-z0-9-])/g,
    // git@host:repo and git@host/repo are remotes, not people.
    ok: (m) => (m[1] === 'git' && (/^git(hub|lab)\.com$/i.test(m[2]) || /[:/]/.test(m.input[m.index + m[0].length] ?? ''))) || EMAILS.has(m[0].toLowerCase()) || EMAIL_DOMAIN.test(m[2]) || RETINA.test(m[2]),
  },
  ...[
    // C:\Users\name, C:/users/name, "C:\\Users\\name"
    new RegExp(String.raw`(?<![\p{L}\p{N}])[a-z]:[\\/]+users[\\/]+${NAME}`, 'giu'),
    // /c/Users/name, /mnt/c/Users/name, /cygdrive/c/Users/name; not /b/users/…, a BlueStep route
    new RegExp(String.raw`(?:(?<![\p{L}\p{N}_.~)}-])|(?<=\/(?:mnt|cygdrive)))\/(?!b\/)[a-z]\/users\/+${NAME}`, 'giu'),
    // C--Users-name-…, the folder Claude Code keeps for a project
    new RegExp(String.raw`(?<![\p{L}\p{N}])[a-z]--Users-${NAME}`, 'giu'),
    // /home/name and macOS's /Users/name, but not a web address that has them in its path
    new RegExp(String.raw`(?<![\p{L}\p{N}_.~)}\\/-])\/+(?:home|Users)\/+${NAME}`, 'gu'),
    // \\wsl.localhost\distro\home\name, \\wsl$\distro\home\name
    new RegExp(String.raw`(?<![\p{L}\p{N}])wsl(?:\.localhost|\$)[\\/]+[^\\/\s]+[\\/]+home[\\/]+${NAME}`, 'giu'),
  ].map((re) => ({
    kind: "a path on someone's machine",
    re,
    ok: (m) => {
      const name = m[1].toLowerCase().replace(/(?<![.!…])[.!…]+$/, ''); // the end of a sentence
      return USERS.has(name) || (/^[a-z]--/i.test(m[0]) && USERS.has(name.split('-')[0]));
    },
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

/** A file's name as the log may show it: what looks private becomes ***. */
export function maskName(name) {
  const ranges = [];
  for (const { re, ok } of PATTERNS) {
    for (const m of name.matchAll(re)) if (!ok(m)) ranges.push([m.index, m.index + m[0].length]);
  }
  ranges.sort((a, b) => a[0] - b[0]);
  let out = '';
  let end = 0;
  for (const [from, to] of ranges) {
    if (from >= end) out += `${name.slice(end, from)}***`; // else it overlaps the one before
    end = Math.max(end, to);
  }
  return out + name.slice(end);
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

function gitDiff({ base, head }, ...format) {
  // Three dots: from the merge base, so only what the PR itself adds. The
  // options undo any diff setting of the machine that would change the format.
  const git = spawnSync('git', [
    '-c', 'core.quotePath=false', 'diff', ...format, '--find-renames',
    '--no-color', '--no-ext-diff', '--no-textconv', '--src-prefix=a/', '--dst-prefix=b/',
    `${base}...${head}`, '--', ':(top)', ':(top,exclude)dist',
  ], { encoding: 'utf8', maxBuffer: 1024 ** 3 });
  if (git.error || git.status !== 0) throw new Error(git.error?.message ?? git.stderr.trim());
  return git.stdout;
}

/** The files git reads as binary, from `git diff --numstat -z`: "-\t-\tname", or "-\t-\t", old, new for a rename. */
export function binaryFiles(numstat) {
  const parts = numstat.split('\0');
  const out = [];
  for (let i = 0; i < parts.length; i++) {
    const m = /^([\d-]+)\t[\d-]+\t([\s\S]*)$/.exec(parts[i]);
    if (!m) continue;
    let name = m[2];
    if (!name) { name = parts[i + 2]; i += 2; }
    if (m[1] === '-') out.push(name);
  }
  return out;
}

function main(argv) {
  const args = parseArgs(argv);
  if (!args) {
    console.log('::error::usage: check-content.mjs --base <ref> [--head <ref>]');
    return 1;
  }
  let diff, added, numstat;
  try {
    diff = gitDiff(args, '--unified=0', '--inter-hunk-context=0');
    added = gitDiff(args, '--name-only', '-z', '--diff-filter=ACR').split('\0').filter(Boolean);
    numstat = gitDiff(args, '--numstat', '-z', '--diff-filter=d');
  } catch (e) {
    console.log(`::error::git diff failed: ${escapeData(e.message)}`);
    return 1;
  }

  const warn = (file, line, msg) => {
    const name = maskName(file);
    console.log(`::warning file=${escapeProperty(name)},line=${line}::${escapeData(name)}${msg}`);
  };
  const REPLACE = 'If it is real, replace it with a made-up one.';
  let hits = 0;
  for (const file of added) {
    for (const kind of kindsIn(file)) {
      hits++;
      warn(file, 1, `: the file's name looks like it holds ${kind}. ${REPLACE}`);
    }
  }
  const lines = addedLines(diff);
  for (const { file, line, text } of lines) {
    for (const kind of kindsIn(text)) {
      hits++;
      warn(file, line, `:${line} looks like it holds ${kind}. ${REPLACE}`);
    }
  }
  // UTF-16 text, or a -diff attribute: say so instead of passing it as clean.
  const unread = binaryFiles(numstat).filter((f) => !IMAGE.test(f));
  for (const file of unread) warn(file, 1, ': git reads this file as binary, so its lines were not checked. If it is text, save it as UTF-8; otherwise look at it by hand.');

  console.log(`${lines.length} added line(s) and ${added.length} added file name(s) checked: ${hits} possible private detail(s)${unread.length ? `; ${unread.length} file(s) not read` : ''}.${hits ? ' This is a warning: the reviewer decides.' : ''}`);
  return 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  process.exitCode = main(process.argv.slice(2));
}
