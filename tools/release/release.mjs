#!/usr/bin/env node
// Release mechanics: changelog fragments and the release PR (design §6 of
// .claude/specs/dependency-release-mechanics).
//
//   node tools/release/release.mjs check --base <sha> --head <sha> [--tags-file <path>]
//   node tools/release/release.mjs prepare <plugin>... [--date YYYY-MM-DD]
//
// `check` is CI's replacement for the per-PR version-bump check: a PR that
// changes a plugin must add a fragment under changes/<plugin>/, or be a
// well-formed release of that plugin (version up, fragments deleted, a new
// CHANGELOG.md heading for the version with every deleted fragment's entry
// under it). `prepare` turns the fragments of a
// plugin into a version bump and a CHANGELOG.md block. Plain Node, no
// dependencies. This file is copied into the internal repo: change both.

import { execFileSync } from 'node:child_process';
import { existsSync, readFileSync, readdirSync, realpathSync, rmSync, writeFileSync, appendFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const LEVELS = ['patch', 'minor', 'major'];
const SECTIONS = ['Added', 'Changed', 'Fixed', 'Removed'];
const VERSION_RE = /^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$/;
const CROSS_CONFIG = 'tools/gen-cross-tool/cross-tool.json';
// A version heading of a plugin's CHANGELOG.md: "## 0.1.8", "## [0.5.2]" or
// "## [plugin 0.66.0]". Group 3 is the version.
const HEADING_RE = /^##[ \t]+(\[?)(plugin )?([0-9]+\.[0-9]+\.[0-9]+[^\]\s]*)(\]?)/;
const FRAGMENT_HELP =
  'Fragment format: a file changes/<plugin>/<slug>.md that starts with a front-matter block '
  + '"---", "level: patch|minor|major", "section: Added|Changed|Fixed|Removed", "---", '
  + 'followed by the changelog entry, e.g. "- **Bold lead sentence.** The entry."';

// ---------------------------------------------------------------- git helpers

// core.quotePath=false: by default git prints a path with non-ASCII bytes
// quoted and escaped ("changes/x/a\303\261o.md"), which no rule here would
// recognise as a fragment or a plugin file.
function git(cwd, args, { allowFail = false } = {}) {
  try {
    return execFileSync('git', ['-c', 'core.quotePath=false', ...args],
      { cwd, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'], maxBuffer: 1 << 26 });
  } catch (e) {
    if (allowFail) return null;
    throw new Error(`git ${args.join(' ')} failed: ${(e.stderr || e.message).toString().trim()}`);
  }
}

const hasFile = (cwd, ref, path) => git(cwd, ['cat-file', '-e', `${ref}:${path}`], { allowFail: true }) !== null;
const showFile = (cwd, ref, path) => git(cwd, ['show', `${ref}:${path}`]);
const lines = (s) => s.split('\n').filter(Boolean);

// All file paths under `prefix` at `ref` ([] when the folder is missing).
function listFiles(cwd, ref, prefix) {
  const out = git(cwd, ['ls-tree', '-r', '--name-only', ref, '--', prefix], { allowFail: true });
  return out ? lines(out) : [];
}

// ------------------------------------------------------------------ fragments

// Parses a fragment's text. Returns { level, section, body } or { error }.
export function parseFragment(text) {
  const t = text.replace(/^\uFEFF/, '').replace(/\r\n/g, '\n');
  const m = /^---\n([\s\S]*?)\n---[ \t]*(?:\n([\s\S]*))?$/.exec(t);
  if (!m) return { error: 'it does not start with a "---" front-matter block' };
  const meta = {};
  for (const l of m[1].split('\n')) {
    if (!l.trim() || l.trim().startsWith('#')) continue;
    const kv = /^([A-Za-z_]+)\s*:\s*(.*?)\s*$/.exec(l);
    if (!kv) return { error: `front-matter line "${l}" is not "key: value"` };
    meta[kv[1]] = kv[2].replace(/\s+#.*$/, '').trim();
  }
  if (!LEVELS.includes(meta.level)) return { error: `"level" must be one of ${LEVELS.join(' | ')} (got "${meta.level ?? ''}")` };
  if (!SECTIONS.includes(meta.section)) return { error: `"section" must be one of ${SECTIONS.join(' | ')} (got "${meta.section ?? ''}")` };
  const body = (m[2] ?? '').trim();
  if (!body) return { error: 'the entry text after the front-matter block is empty' };
  return { level: meta.level, section: meta.section, body };
}

// changes/<plugin>/<file>.md paths; no README.md (changes/README.md or changes/<plugin>/README.md) is a fragment.
function fragmentPaths(paths) {
  return paths.filter((p) => /^changes\/[^/]+\/(?!README\.md$)[^/]+\.md$/.test(p));
}

// ------------------------------------------------------------------ changelog

// A CHANGELOG.md's lines, each with whether it is inside a fenced code block
// (``` or ~~~). A heading shown there, as a format example, is not a heading.
function changelogLines(text) {
  let fence = null; // the marker that opened the block we are in
  return text.replace(/\r\n/g, '\n').split('\n').map((line) => {
    const m = /^ {0,3}(`{3,}|~{3,})(.*)$/.exec(line);
    if (fence) {
      if (m && m[1][0] === fence[0] && m[1].length >= fence.length && !m[2].trim()) fence = null;
      return { line, fenced: true };
    }
    if (m) fence = m[1];
    return { line, fenced: Boolean(m) };
  });
}
const versionHeading = (l) => (l.fenced ? null : HEADING_RE.exec(l.line));

// The text under the heading of `version`, up to the next heading of level 1
// or 2, without trailing spaces. null when the file has no such heading.
function versionSection(text, version) {
  const cl = changelogLines(text);
  const start = cl.findIndex((l) => versionHeading(l)?.[3] === version);
  if (start < 0) return null;
  let end = cl.findIndex((l, i) => i > start && !l.fenced && /^##?[ \t]/.test(l.line));
  if (end < 0) end = cl.length;
  return cl.slice(start + 1, end).map((l) => l.line.replace(/[ \t]+$/, '')).join('\n');
}

// ---------------------------------------------------------------------- check

function readJsonAt(cwd, ref, path) {
  try { return { value: JSON.parse(showFile(cwd, ref, path)) }; } catch { return { error: true }; }
}

export function check({ cwd, base, head, tags }) {
  const errors = []; // { file, message }
  const warnings = []; // { file, message }: shown to the reviewer, never fail the check
  const summary = [];
  const fail = (file, message) => errors.push({ file, message });
  const warn = (file, message) => warnings.push({ file, message });

  const mb = git(cwd, ['merge-base', base, head]).trim();
  // --no-renames: with rename detection a moved file lists only its
  // destination, so a move out of a plugin would not ask that plugin for a
  // fragment. Both sides of every move must count.
  const changed = lines(git(cwd, ['diff', '--name-only', '--no-renames', mb, head]));
  const changedSet = new Set(changed);
  const emitterChanged = changed.some((p) => p.startsWith('tools/gen-cross-tool/'));
  const tagSet = new Set(tags);

  const plugins = lines(git(cwd, ['ls-tree', '-d', '--name-only', head, 'plugins/'])).map((d) => d.replace(/^plugins\//, ''));

  let cross = {};
  const crossRes = readJsonAt(cwd, head, CROSS_CONFIG);
  if (crossRes.error) fail(CROSS_CONFIG, `${CROSS_CONFIG} is missing or not valid JSON.`);
  else cross = crossRes.value;

  // Fragments at the head and at the merge-base.
  const headFrags = fragmentPaths(listFiles(cwd, head, 'changes'));
  const headFragSet = new Set(headFrags);
  const baseFrags = new Set(fragmentPaths(listFiles(cwd, mb, 'changes')));
  const fragsOf = (list, name) => list.filter((p) => p.startsWith(`changes/${name}/`));
  const pluginOf = (f) => f.split('/')[1];
  // Fragments this PR adds, in any plugin's folder.
  const addedFrags = headFrags.filter((f) => !baseFrags.has(f));
  // What a fragment says, without its line endings and blank lines, so a
  // move that only changes those still compares equal.
  const entryOf = (ref, f) => {
    const text = showFile(cwd, ref, f);
    const r = parseFragment(text);
    if (r.error) return `raw\n${text.replace(/\r\n/g, '\n').trim()}`;
    return `${r.level}\n${r.section}\n${r.body.replace(/[ \t]+$/gm, '')}`;
  };

  // Every fragment must be well-formed and name a plugin that exists.
  for (const f of headFrags) {
    const name = f.split('/')[1];
    if (!plugins.includes(name)) {
      fail(f, `${f}: there is no plugins/${name}/ — a fragment goes under changes/<plugin>/ for a plugin that exists. ${FRAGMENT_HELP}`);
      continue;
    }
    const r = parseFragment(showFile(cwd, head, f));
    if (r.error) fail(f, `${f}: malformed fragment, ${r.error}. ${FRAGMENT_HELP}`);
  }

  // First pass: versions, and which plugins are touched by a version change.
  const info = {};
  for (const name of plugins) {
    const dir = `plugins/${name}`;
    const manifest = `${dir}/.claude-plugin/plugin.json`;
    const rec = { name, dir, manifest, ok: false };
    info[name] = rec;
    if (!hasFile(cwd, head, manifest)) {
      fail(manifest, `${name}: no manifest at ${manifest} — every folder under plugins/ must be a plugin.`);
      summary.push(`${name}: FAIL no manifest`);
      continue;
    }
    const hm = readJsonAt(cwd, head, manifest);
    if (hm.error) {
      fail(manifest, `${name}: ${manifest} is not valid JSON.`);
      summary.push(`${name}: FAIL manifest is not valid JSON`);
      continue;
    }
    rec.headVer = hm.value.version == null ? '' : String(hm.value.version);
    if (!VERSION_RE.test(rec.headVer)) {
      fail(manifest, `${name}: version '${rec.headVer || '<none>'}' does not look like X.Y.Z — this repo uses explicit plugin versions.`);
      summary.push(`${name}: FAIL version '${rec.headVer || '<none>'}' is not X.Y.Z`);
      continue;
    }
    // Base version: the manifest at the merge-base; for bluestep-tools, the
    // pre-plugins/ path when the new one is absent there; otherwise the
    // plugin is new and its first version needs no fragment.
    let baseFrom = manifest;
    if (!hasFile(cwd, mb, manifest) && name === 'bluestep-tools') baseFrom = 'plugin/.claude-plugin/plugin.json';
    if (hasFile(cwd, mb, baseFrom)) {
      const bm = readJsonAt(cwd, mb, baseFrom);
      if (bm.error) {
        fail(manifest, `${name}: ${baseFrom} at the merge-base is not valid JSON — cannot tell whether the version changed.`);
        summary.push(`${name}: FAIL base manifest is not valid JSON`);
        continue;
      }
      rec.baseVer = bm.value.version == null ? '' : String(bm.value.version);
      rec.baseLabel = rec.baseVer || '<none>';
      if (baseFrom !== manifest) rec.baseLabel += ` (from ${baseFrom})`;
      rec.isNew = false;
    } else {
      rec.baseLabel = '<new>';
      rec.isNew = true;
    }
    rec.ok = true;
    rec.versionChanged = !rec.isNew && rec.headVer !== rec.baseVer;
  }

  // Compares the X.Y.Z cores (a pre-release suffix is ignored): -1, 0 or 1.
  const compareCore = (x, y) => {
    const px = x.split(/[-+]/)[0].split('.').map(Number), py = y.split(/[-+]/)[0].split('.').map(Number);
    for (let i = 0; i < 3; i++) if (px[i] !== py[i]) return px[i] < py[i] ? -1 : 1;
    return 0;
  };
  const tagsFor = (rec) => {
    const t = [`${rec.name}-v${rec.headVer}`];
    if (rec.name === 'bluestep-tools') t.push(`plugin-v${rec.headVer}`);
    return t;
  };
  // What is under the heading of `version` in `path` at `ref`; null when the
  // file or the heading is missing.
  const sectionAt = (ref, path, version) => (hasFile(cwd, ref, path) ? versionSection(showFile(cwd, ref, path), version) : null);

  // Releases: every plugin whose version changed.
  const releases = plugins.map((n) => info[n]).filter((r) => r.ok && r.versionChanged);
  const releaseOk = new Set();
  for (const rec of releases) {
    const probs = [];
    const had = fragsOf([...baseFrags], rec.name);
    const left = fragsOf(headFrags, rec.name);
    if (had.length === 0) probs.push(`no fragment under changes/${rec.name}/ existed at the merge-base, so there is nothing to release`);
    const kept = left.filter((f) => baseFrags.has(f));
    const changelog = `${rec.dir}/CHANGELOG.md`;
    if (kept.length) {
      probs.push(`these fragments are still pending and the release must take them too: ${kept.join(', ')} `
        + `(make the release again on a new branch from an up-to-date main; or put each one's entry under the ${rec.headVer} heading of ${changelog} `
        + 'and then delete the file. Running prepare again on this branch would bump the version a second time)');
    }
    const added = left.filter((f) => !baseFrags.has(f));
    if (added.length) probs.push(`a release PR must not add fragments (found ${added.join(', ')})`);
    for (const t of tagsFor(rec)) if (tagSet.has(t)) probs.push(`tag ${t} already exists on origin — ${rec.headVer} was released before`);
    if (VERSION_RE.test(rec.baseVer) && compareCore(rec.headVer, rec.baseVer) <= 0) probs.push(`the new version ${rec.headVer} is not higher than ${rec.baseVer}`);
    // The deleted fragments must land in the changelog: a heading for the new
    // version that this PR adds, with the entry of every fragment the release
    // deletes under it, as the fragment has it. The whole file is not enough:
    // a stock text ("internal tidy-up") can be there from an older release.
    const section = sectionAt(head, changelog, rec.headVer);
    if (section === null) {
      probs.push(`${changelog} has no "## ${rec.headVer}" heading, so the entries of the deleted fragments would be lost`);
    } else {
      if (sectionAt(mb, changelog, rec.headVer) !== null) {
        probs.push(`the ${rec.headVer} heading in ${changelog} was already there at the merge-base, so this PR adds no changelog entry for it`);
      }
      const missing = had.filter((f) => !headFragSet.has(f)).filter((f) => {
        const r = parseFragment(showFile(cwd, mb, f));
        // A fragment that does not parse has no entry to look for: prepare refuses it too.
        return r.error || !`\n${section}\n`.includes(`\n${r.body.replace(/[ \t]+$/gm, '')}\n`);
      });
      if (missing.length) {
        probs.push(`${changelog} does not have, under its ${rec.headVer} heading, the entry of ${missing.join(', ')} `
          + '— the text of every fragment a release deletes must be there as the fragment has it, or the entry is lost');
      }
    }
    if (probs.length) {
      fail(rec.manifest, `${rec.name}: the version changed ${rec.baseVer} -> ${rec.headVer} but this is not a well-formed release: ${probs.join('; ')}. `
        + `Run "node tools/release/release.mjs prepare ${rec.name}" on a clean branch to make a release, or revert the version change and add a fragment instead. ${FRAGMENT_HELP}`);
    } else {
      releaseOk.add(rec.name);
    }
  }

  // A release PR touches only release files. Allowed files are the union over
  // the plugins it releases.
  if (releases.length) {
    const shared = new Set(['.claude-plugin/marketplace.json', '.cursor-plugin/marketplace.json', '.agents/plugins/marketplace.json']);
    const allowed = (p) => {
      if (shared.has(p)) return true;
      return releases.some((r) => p === `${r.dir}/.claude-plugin/plugin.json` || p === `${r.dir}/CHANGELOG.md`
        || p.startsWith(`changes/${r.name}/`) || p.startsWith(`dist/cursor/${r.name}/`) || p.startsWith(`dist/codex/${r.name}/`));
    };
    const extra = changed.filter((p) => !allowed(p));
    if (extra.length) {
      const names = releases.map((r) => r.name).join(', ');
      for (const p of extra) {
        fail(p, `${p}: this PR changes the version of ${names}, which makes it a release PR, and a release PR may only touch the plugin's `
          + 'plugin.json and CHANGELOG.md, changes/<plugin>/, dist/cursor|codex/<plugin>/ and the marketplace files. Move this change to its own PR.');
      }
      for (const r of releases) releaseOk.delete(r.name);
    }
  }

  // Pending fragments this PR removes (a release consumes its own, so those
  // do not count), and which of them were moved: the same entry is a newly
  // added fragment. Text is all there is to go by, so each new file covers
  // one removal only, and a new file in the same plugin is matched before
  // one in another plugin.
  const removedFrags = [...baseFrags]
    .filter((f) => !headFragSet.has(f) && !(info[pluginOf(f)]?.ok && info[pluginOf(f)].versionChanged)).sort();
  const addedEntry = new Map(addedFrags.map((f) => [f, entryOf(head, f)]));
  const removedEntry = new Map(removedFrags.map((f) => [f, entryOf(mb, f)]));
  const movedTo = new Map(); // removed path -> added path
  const moveTargets = new Set();
  for (const samePlugin of [true, false]) {
    for (const f of removedFrags) {
      if (movedTo.has(f)) continue;
      const to = addedFrags.find((a) => !moveTargets.has(a) && (pluginOf(a) === pluginOf(f)) === samePlugin
        && addedEntry.get(a) === removedEntry.get(f));
      if (to) { movedTo.set(f, to); moveTargets.add(to); }
    }
  }

  // Second pass: the fragment rule for every plugin that is not being released.
  for (const name of plugins) {
    const rec = info[name];
    if (!rec.ok) continue;
    // The PR's own entries for this plugin: the fragments it adds, minus the
    // ones that are only a pending fragment under a new path.
    const added = fragsOf(addedFrags, name).filter((f) => !moveTargets.has(f));
    let status = 'OK';
    let note;
    if (rec.versionChanged) {
      status = releaseOk.has(name) ? 'OK' : 'FAIL not a well-formed release';
      note = 'release';
    } else {
      const reasons = [];
      // A plugin's own CHANGELOG.md alone needs nothing.
      if (changed.some((p) => p.startsWith(`${rec.dir}/`) && p !== `${rec.dir}/CHANGELOG.md`)) reasons.push(`${rec.dir}/**`);
      if (emitterChanged && cross[name] === true) reasons.push('tools/gen-cross-tool/** (crossTool true)');
      if (reasons.length && !rec.isNew && added.length === 0) {
        fail(`changes/${name}/`, `${name}: ${reasons.join(', ')} changed but no fragment was added. `
          + `Add changes/${name}/<slug>.md. ${FRAGMENT_HELP}`);
        status = 'FAIL fragment required';
      }
      // Only a release removes a pending fragment outright. One that was at
      // the merge-base and is gone at the head, with no version change, is a
      // changelog entry that would be lost without anyone noticing. Two cases
      // are not a loss and pass, with a warning that names the file so the
      // reviewer looks at it:
      // - moved: the same entry is a new fragment somewhere (a rename, or a
      //   move to the right plugin's folder). A move to another plugin looks
      //   the same as a PR that drops this entry and adds one with the same
      //   text elsewhere, so that warning says which plugin lost it;
      // - replaced: the PR adds an entry of its own for this plugin (a rename
      //   with an edit, or the revert of an unreleased change).
      const lost = [];
      const kept = [];
      for (const f of fragsOf(removedFrags, name)) {
        const to = movedTo.get(f);
        if (to && pluginOf(to) === name) {
          warn(to, `${name}: pending fragment ${f} was moved to ${to}.`);
          kept.push(`${f.split('/').pop()} moved`);
        } else if (to) {
          warn(to, `${name} no longer has this entry: pending fragment ${f} was moved to ${to}. `
            + `Reviewer: check that it was filed under the wrong plugin, and that ${name} does not lose a changelog entry.`);
          kept.push(`${f.split('/').pop()} moved`);
        } else if (added.length) {
          warn(`changes/${name}/`, `${name}: this PR deletes the pending fragment ${f} and adds ${added.join(', ')} for ${name}. `
            + 'Reviewer: check that the new fragment replaces the deleted entry and that no changelog entry is lost.');
          kept.push(`${f.split('/').pop()} replaced`);
        } else {
          lost.push(f);
        }
      }
      if (lost.length) {
        fail(`changes/${name}/`, `${name}: this PR deletes ${lost.join(', ')}, adds no fragment for ${name} in its place, and does not release ${name}. `
          + 'Only a release PR removes a pending fragment outright. Restore the file; to reword an entry, edit it in place; '
          + `if the entry no longer applies (a reverted change), add the fragment that replaces it under changes/${name}/.`);
        status = 'FAIL pending fragment deleted';
      }
      // A pending fragment changed in place keeps its file, so nothing above sees it.
      for (const f of fragsOf(headFrags, name)) {
        if (baseFrags.has(f) && changedSet.has(f)) {
          warn(f, `${name}: this PR changes the pending fragment ${f}. Reviewer: check that the entry it held is not lost.`);
        }
      }
      note = reasons.length ? `fragment needed: ${reasons.join(', ')}` : 'no fragment needed';
      if (reasons.length && added.length) note += ` (found ${added.map((f) => f.split('/').pop()).join(', ')})`;
      if (kept.length) note += `; pending fragment ${kept.join(', ')}`;
      // A new plugin's first version must not have been released before.
      if (rec.isNew) {
        for (const t of tagsFor(rec)) {
          if (tagSet.has(t)) {
            fail(rec.manifest, `${name}: tag ${t} already exists on origin — ${rec.headVer} was released before. Pick a new version.`);
            status = `FAIL (tag ${t} exists)`;
          }
        }
      }
    }
    summary.push(`${name}: ${rec.baseLabel} -> ${rec.headVer}; ${note}; ${status}`);
  }

  // Fragments of a plugin whose folder is gone at the head: no rule above
  // runs for it, so say what happened to them.
  for (const f of removedFrags) {
    const name = pluginOf(f);
    if (plugins.includes(name)) continue;
    const to = movedTo.get(f);
    if (to) warn(to, `plugins/${name}/ is gone and its pending fragment ${f} was moved to ${to}.`);
    else warn(`changes/${name}/`, `plugins/${name}/ is gone and its pending fragment ${f} was deleted with it. Reviewer: check that no other plugin needs the entry.`);
  }

  return { errors, warnings, summary, mergeBase: mb };
}

// -------------------------------------------------------------------- prepare

export function bumpVersion(version, level) {
  const m = /^([0-9]+)\.([0-9]+)\.([0-9]+)$/.exec(version);
  if (!m) throw new Error(`version '${version}' is not a plain X.Y.Z, so it cannot be bumped automatically`);
  let [maj, min, pat] = [Number(m[1]), Number(m[2]), Number(m[3])];
  // While the version is 0.x, a major fragment moves the minor.
  if (level === 'major' && maj === 0) level = 'minor';
  if (level === 'major') { maj += 1; min = 0; pat = 0; }
  else if (level === 'minor') { min += 1; pat = 0; }
  else pat += 1;
  return `${maj}.${min}.${pat}`;
}

// Puts `block` (a heading plus sections) just above the newest version heading.
export function insertChangelog(text, version, date, sections) {
  const eol = text.includes('\r\n') ? '\r\n' : '\n';
  const cl = changelogLines(text);
  const ls = cl.map((l) => l.line);
  const idx = cl.findIndex((l) => versionHeading(l));
  let open = '', plugin = '', close = '';
  if (idx >= 0) {
    const m = versionHeading(cl[idx]);
    [, open, plugin, , close] = m.map((x) => x ?? '');
  }
  const out = [`## ${open}${plugin}${version}${close} — ${date}`, ''];
  for (const s of SECTIONS) {
    if (!sections[s]?.length) continue;
    out.push(`### ${s}`, '', ...sections[s].join('\n').split('\n'), '');
  }
  const block = out;
  let next;
  if (idx >= 0) next = [...ls.slice(0, idx), ...block, ...ls.slice(idx)];
  else next = [...ls.filter((_, i, a) => !(i === a.length - 1 && a[i] === '')), '', ...block.slice(0, -1), ''];
  return next.join('\n').replace(/\n/g, eol);
}

export function prepare({ root, plugins, date }) {
  // Phase 1: read and validate every plugin; nothing is written if any fails.
  const plans = [];
  for (const name of plugins) {
    const manifestPath = join(root, 'plugins', name, '.claude-plugin', 'plugin.json');
    if (!existsSync(manifestPath)) throw new Error(`no plugin "${name}": ${manifestPath} does not exist`);
    const dir = join(root, 'changes', name);
    const files = existsSync(dir)
      ? readdirSync(dir).filter((f) => f.endsWith('.md') && f !== 'README.md').sort() : [];
    if (!files.length) throw new Error(`${name}: no fragments under changes/${name}/ — nothing to release`);

    const sections = {};
    let top = 0;
    for (const f of files) {
      const r = parseFragment(readFileSync(join(dir, f), 'utf8'));
      if (r.error) throw new Error(`changes/${name}/${f}: malformed fragment, ${r.error}. ${FRAGMENT_HELP}`);
      top = Math.max(top, LEVELS.indexOf(r.level));
      (sections[r.section] ||= []).push(r.body);
    }

    const manifest = readFileSync(manifestPath, 'utf8');
    const vm = /("version"\s*:\s*")([^"]*)(")/.exec(manifest);
    if (!vm) throw new Error(`${name}: no "version" in ${manifestPath}`);
    const oldVer = vm[2];
    const newVer = bumpVersion(oldVer, LEVELS[top]);

    const clPath = join(root, 'plugins', name, 'CHANGELOG.md');
    const clText = existsSync(clPath) ? readFileSync(clPath, 'utf8') : '# Changelog\n';
    const newCl = insertChangelog(clText, newVer, date, sections);
    plans.push({ name, dir, files, manifestPath, manifestNew: manifest.replace(vm[0], `${vm[1]}${newVer}${vm[3]}`), clPath, newCl, oldVer, newVer });
  }

  // Phase 2: write.
  const results = [];
  for (const p of plans) {
    writeFileSync(p.manifestPath, p.manifestNew);
    writeFileSync(p.clPath, p.newCl);
    for (const f of p.files) rmSync(join(p.dir, f));
    results.push({ name: p.name, oldVer: p.oldVer, newVer: p.newVer });
  }
  return results;
}

// ------------------------------------------------------------------------ CLI

// GitHub workflow commands: a file name or a git message can carry the
// characters that end a command's message (%, CR, LF) or a property (: and ,).
const escData = (s) => String(s).replace(/%/g, '%25').replace(/\r/g, '%0D').replace(/\n/g, '%0A');
const escProp = (s) => escData(s).replace(/:/g, '%3A').replace(/,/g, '%2C');

function parseArgs(argv) {
  const flags = {};
  const rest = [];
  for (let i = 0; i < argv.length; i++) {
    if (argv[i].startsWith('--')) flags[argv[i].slice(2)] = argv[++i];
    else rest.push(argv[i]);
  }
  return { flags, rest };
}

function main(argv) {
  const [cmd, ...more] = argv;
  const { flags, rest } = parseArgs(more);
  if (cmd === 'check') {
    if (!flags.base || !flags.head) {
      console.error('usage: release.mjs check --base <sha> --head <sha> [--tags-file <path>]');
      return 2;
    }
    let tags;
    try {
      if (flags['tags-file']) {
        tags = readFileSync(flags['tags-file'], 'utf8').split('\n').map((l) => l.trim().replace(/^.*refs\/tags\//, '')).filter(Boolean);
      } else {
        tags = git(process.cwd(), ['ls-remote', '--tags', '--refs', 'origin']).split('\n')
          .map((l) => l.split('\t')[1]).filter(Boolean).map((r) => r.replace(/^refs\/tags\//, ''));
      }
    } catch (e) {
      console.log(`::error::Cannot list the tags on origin — the released-version check needs them. ${escData(e.message)}`);
      return 1;
    }
    let res;
    try { res = check({ cwd: process.cwd(), base: flags.base, head: flags.head, tags }); }
    catch (e) { console.log(`::error::${escData(e.message)}`); return 1; }
    for (const e of res.errors) console.log(`::error file=${escProp(e.file)}::${escData(e.message)}`);
    for (const w of res.warnings) console.log(`::warning file=${escProp(w.file)}::${escData(w.message)}`);
    console.log(`merge-base: ${res.mergeBase}`);
    for (const l of res.summary) console.log(l);
    if (process.env.GITHUB_STEP_SUMMARY) {
      appendFileSync(process.env.GITHUB_STEP_SUMMARY, `### Plugin change notes\n\n${res.summary.map((l) => `- ${l}`).join('\n')}\n`);
    }
    return res.errors.length ? 1 : 0;
  }
  if (cmd === 'prepare') {
    if (!rest.length) { console.error('usage: release.mjs prepare <plugin>... [--date YYYY-MM-DD]'); return 2; }
    const date = flags.date || new Date().toISOString().slice(0, 10);
    try {
      for (const r of prepare({ root: process.cwd(), plugins: rest, date })) console.log(`${r.name} ${r.oldVer} -> ${r.newVer}`);
    } catch (e) {
      console.error(`error: ${e.message}`);
      return 1;
    }
    if (existsSync(join(process.cwd(), 'tools', 'gen-cross-tool'))) {
      console.log('Reminder: run "npm run gen" now. A version bump changes the generated dist/ output and marketplace files.');
    }
    return 0;
  }
  console.error('usage: release.mjs check|prepare ...');
  return 2;
}

// True when this file is the script node was started with, also through a
// symlink or junction (compare real paths, not URLs).
function runAsCli() {
  if (!process.argv[1]) return false;
  try { return realpathSync(fileURLToPath(import.meta.url)) === realpathSync(process.argv[1]); }
  catch { return false; }
}

if (runAsCli()) {
  process.exitCode = main(process.argv.slice(2));
}
