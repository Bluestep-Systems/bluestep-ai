#!/usr/bin/env node
// Parses the frontmatter of every agent, skill and command with a strict YAML
// parser (js-yaml) and reports everything a strict parser refuses. For skills it
// also checks two rules of the plugin standard ("Write your own plugin" in the
// BlueStep Docs): "name" equals the skill's folder, and "description" is within
// the Agent Skills limit.
//
// This file and check-frontmatter.test.mjs are the same in bluestep-ai and
// bluestep-ai-internal: change both copies.
//
// Why this exists beside `claude plugin validate --strict`: Claude Code
// recovers from some frontmatter that is not YAML (an unquoted description
// holding ": "), and whether it recovers depends on the file's line endings.
// CI checks out LF; a Windows checkout has CRLF. So the validator can pass
// here while the same agent loads on Windows with only its name: no
// description, every tool allowed, the session's model.
//
// It also refuses "---" inside the frontmatter. Claude Code ends the block at
// the first "---" it meets, even in the middle of a line, and drops the fields
// after it (an agent then gets every tool), while YAML and the validator
// accept the file.
//
// Usage: npm ci --ignore-scripts --prefix .github/scripts
//        node .github/scripts/check-frontmatter.cjs [root]
// (root defaults to the current directory). Exit 0 = all parse, 1 = problems.

const fs = require('node:fs');
const path = require('node:path');
const yaml = require('js-yaml');

const root = path.resolve(process.argv[2] || '.');
const rel = (f) => path.relative(root, f).split(path.sep).join('/');
const problems = []; // { file, line, msg }
const problem = (file, line, msg) => problems.push({ file, line, msg });

// stat that follows symlinks; null when the path cannot be read (a dangling link).
const stat = (p) => {
  try { return fs.statSync(p); } catch { return null; }
};
const isDir = (p) => Boolean(stat(p)?.isDirectory());
const entries = (dir) => (isDir(dir) ? fs.readdirSync(dir) : []);
const subdirs = (dir) => entries(dir).filter((d) => isDir(path.join(dir, d)));
// Names are matched without regard to case: Claude Code loads b.MD and
// skill.md too, and on Linux those are different files from b.md and SKILL.md.
const isMarkdown = (name) => name.toLowerCase().endsWith('.md');
const skillFilesIn = (dir) => entries(dir).filter((n) => n.toLowerCase() === 'skill.md').map((n) => path.join(dir, n));

// Every .md under dir, at any depth. A link that cannot be read is kept, so
// it is reported instead of skipped; a folder is entered once (link loops).
function markdownUnder(dir, seen = new Set()) {
  if (!isDir(dir)) return [];
  const real = fs.realpathSync(dir);
  if (seen.has(real)) return [];
  seen.add(real);
  const out = [];
  for (const name of entries(dir)) {
    const p = path.join(dir, name);
    if (isDir(p)) out.push(...markdownUnder(p, seen));
    else if (isMarkdown(name)) out.push(p);
  }
  return out;
}

// A base is a plugin folder or the repo's own .claude folder: both hold
// agents/, skills/<name>/SKILL.md and commands/. A plugin may also be one
// skill, with SKILL.md at its root.
const pluginDirs = subdirs(path.join(root, 'plugins')).map((d) => path.join(root, 'plugins', d));
const files = []; // { file, kind }
for (const base of [...pluginDirs, path.join(root, '.claude')]) {
  for (const f of markdownUnder(path.join(base, 'agents'))) files.push({ file: f, kind: 'agent' });
  for (const s of subdirs(path.join(base, 'skills'))) {
    for (const f of skillFilesIn(path.join(base, 'skills', s))) files.push({ file: f, kind: 'skill' });
  }
  for (const f of markdownUnder(path.join(base, 'commands'))) files.push({ file: f, kind: 'command' });
}
for (const base of pluginDirs) {
  for (const f of skillFilesIn(base)) files.push({ file: f, kind: 'skill' });

  // A manifest can point agents, skills or commands at other paths. This
  // check reads only the default folders, so say so instead of passing.
  const manifest = path.join(base, '.claude-plugin', 'plugin.json');
  if (!stat(manifest)) continue;
  let m;
  try { m = JSON.parse(fs.readFileSync(manifest, 'utf8').replace(/^\uFEFF/, '')); } catch { continue; } // "Validate manifests" reports bad JSON
  for (const key of ['agents', 'skills', 'commands']) {
    if (m && Object.hasOwn(m, key)) {
      problem(manifest, 1, `"${key}" sets a custom path, and this check reads only the default agents/, skills/ and commands/ folders. Teach .github/scripts/check-frontmatter.cjs that path in the same change.`);
    }
  }
}

// The Agent Skills specification's limit (https://agentskills.io/specification).
// It is for skills only; subagents have no such limit.
const MAX_SKILL_DESCRIPTION = 1024;

const nonEmptyString = (v) => typeof v === 'string' && v.trim() !== '';
const OPENING = /^---[ \t]*\r?\n/;
const BLOCK = /^---[ \t]*\r?\n(?:([\s\S]*?)\r?\n)?---[ \t]*(?:\r?\n|$)/;

for (const { file, kind } of files) {
  let text;
  try {
    text = fs.readFileSync(file, 'utf8').replace(/^\uFEFF/, '');
  } catch (e) {
    problem(file, 1, `cannot be read (${e.code || e.message}); a link that points nowhere?`);
    continue;
  }
  const m = text.match(BLOCK);
  if (!m) {
    // A command may have no frontmatter; an agent or a skill is nothing without it.
    if (kind !== 'command' || OPENING.test(text)) {
      problem(file, 1, 'no frontmatter block (a line "---", the fields, a line "---")');
    }
    continue;
  }
  const block = m[1] || '';
  const dashes = block.indexOf('---');
  if (dashes !== -1) {
    // The block starts on line 2 of the file.
    const line = block.slice(0, dashes).split('\n').length + 1;
    problem(file, line, 'frontmatter holds "---" before its closing line. Claude Code ends the frontmatter at the first "---", even in the middle of a line, and drops the fields after it. Reword it (an em dash, "--", or three hyphens split up).');
    continue;
  }
  let data;
  try {
    data = yaml.load(block) ?? {};
  } catch (e) {
    const line = e.mark ? e.mark.line + 2 : 1; // js-yaml counts from 0
    const col = e.mark ? `, column ${e.mark.column + 1}` : '';
    problem(file, line, `frontmatter is not valid YAML: ${e.reason || e.message}${col}. Quote the value, or write it as a block scalar (">-" or "|-").`);
    continue;
  }
  if (typeof data !== 'object' || Array.isArray(data)) {
    problem(file, 1, 'frontmatter is not a list of "key: value" fields');
    continue;
  }
  if (kind !== 'command' && !nonEmptyString(data.description)) {
    problem(file, 1, `${kind} frontmatter has no "description" text`);
  }
  if (kind === 'agent' && !nonEmptyString(data.name)) {
    problem(file, 1, 'agent frontmatter has no "name"');
  }
  if (kind === 'skill') {
    // A plugin that is one skill has SKILL.md at its root, so its folder is the plugin's.
    const folder = path.basename(path.dirname(file));
    if (!nonEmptyString(data.name)) {
      problem(file, 1, 'skill frontmatter has no "name" text (put a number or a date in quotes)');
    } else if (data.name !== folder) {
      problem(file, 1, `skill "name" is ${JSON.stringify(data.name)}, but its folder is ${JSON.stringify(folder)}. Make them equal.`);
    }
    // Characters, not UTF-16 units: an emoji counts as one.
    const length = typeof data.description === 'string' ? [...data.description].length : 0;
    if (length > MAX_SKILL_DESCRIPTION) {
      problem(file, 1, `skill "description" is ${length} characters; the limit is ${MAX_SKILL_DESCRIPTION}. Shorten it, and move detail into the instructions.`);
    }
  }
}

// A name or a message can hold text from the file, so no line of it may start
// a workflow command of its own.
const escapeData = (s) => s.replace(/%/g, '%25').replace(/\r/g, '%0D').replace(/\n/g, '%0A');
const escapeProperty = (s) => escapeData(s).replace(/:/g, '%3A').replace(/,/g, '%2C');

if (files.length === 0) {
  console.log(`::error::no agent, skill or command files found under ${root}`);
  process.exit(1);
}
if (problems.length) {
  for (const p of problems) console.log(`::error file=${escapeProperty(rel(p.file))},line=${p.line}::${escapeData(`${rel(p.file)}: ${p.msg}`)}`);
  const bad = new Set(problems.map((p) => p.file)).size;
  console.log(`${problems.length} problem(s) in ${bad} file(s); ${files.length} agent, skill and command file(s) checked.`);
  process.exit(1);
}
console.log(`${files.length} file(s) OK: strict YAML; skill names and description lengths fit.`);
