// The Claude Code plugin step of bootstrap.sh (the Mac). bootstrap.sh downloads this file from its own
// tag, checks its SHA-256 and runs it with Node; nobody runs it by hand. It asks nothing: bootstrap.sh
// asks the questions and passes the answers.
//
//   node claude-plugins.mjs plan  --versions FILE [--claude PATH]
//   node claude-plugins.mjs apply --versions FILE [--claude PATH] [--dry-run] [--desktop]
//                                 --choice KEY=yes | KEY=no:REASON | KEY=needs:TEXT | KEY=skip:TEXT | KEY=omit
//
// KEY is phi-guard, one-tools or bluestep-one. "no" is an opt-in not chosen; "needs" is chosen, but
// something is missing first; "skip" is not offered, with the whole reason; "omit" says nothing.
//
// It prints one line per event, fields split by tabs: lacks KEY (plan) | result ITEM STATUS DETAIL |
// activity TEXT ETA | beat SECONDS | log TEXT | flag NAME | done. No "done" means it broke off.
//
// The rules are decisions 9 to 11 of docs/decisions/machine-bootstrap.md, the same ones
// bootstrap.ps1 follows: a change to one is a change to both.
import { spawn, execFileSync } from 'node:child_process';
import { existsSync, mkdirSync, readdirSync, readFileSync, rmSync, statSync, writeFileSync } from 'node:fs';
import { homedir } from 'node:os';
import { join } from 'node:path';

const REPO = 'Bluestep-Systems/bluestep-ai';
const OLD_REPO = 'Bluestep-Systems/bspecs'; // still works through GitHub's redirect
const MARKET = 'bluestep';
const MANAGED_DIR = process.env.BLUESTEP_BOOTSTRAP_MANAGED_DIR || '/Library/Application Support/ClaudeCode'; // replaced in tests

const mode = process.argv[2];
const opt = { choice: {} };
for (let i = 3; i < process.argv.length; i++) {
  const name = process.argv[i].replace(/^--/, '');
  if (name === 'dry-run' || name === 'desktop') opt[name] = true;
  else if (name === 'choice') {
    const [, key, answer, text] = /^([^=]+)=([a-z]+)(?::([\s\S]*))?$/.exec(process.argv[++i]);
    opt.choice[key] = { answer, text: text || '' };
  } else opt[name] = process.argv[++i];
}
const dry = Boolean(opt['dry-run']);
const claude = opt.claude || '';
const configDir = process.env.CLAUDE_CONFIG_DIR || join(homedir(), '.claude');
const settingsPath = join(configDir, 'settings.json');

// ---------------------------------------------------------------- output

const emit = (...fields) => process.stdout.write(fields.map((f) => String(f).replace(/\s+/g, ' ').trim() || '-').join('\t') + '\n');
const log = (text) => emit('log', text);
const result = (item, status, detail) => emit('result', item, status, detail);

// ---------------------------------------------------------------- files, versions, sources

const isObject = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const parseJson = (text) => JSON.parse(text.replace(/^\uFEFF/, ''));

function readJson(path) {
  if (!existsSync(path)) return null;
  try {
    return parseJson(readFileSync(path, 'utf8'));
  } catch (e) {
    log(`could not read ${path}: ${e.message}`);
    return null;
  }
}

const versionParts = (v) => {
  const m = /^\s*v?(\d+(?:\.\d+)*)/.exec(String(v ?? ''));
  return m ? m[1].split('.').map(Number) : null;
};

function isBelow(version, min) {
  const a = versionParts(version);
  const b = versionParts(min);
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    if ((a[i] || 0) !== (b[i] || 0)) return (a[i] || 0) < (b[i] || 0);
  }
  return /^\s*v?\d+(\.\d+)*-/.test(version); // a pre-release of the minimum is still below it
}

function repoSlug(text) {
  // "owner/repo" in lower case from any way of writing a GitHub source; null for anything else.
  const t = String(text || '').trim();
  const m =
    /^(?:https?:\/\/(?:[^@/]+@)?(?:www\.)?github\.com\/|ssh:\/\/git@github\.com\/|git@github\.com:)([\w.-]+)\/([\w.-]+?)(?:\.git)?\/*$/i.exec(t) ||
    /^([\w-][\w.-]*)\/([\w.-]+?)(?:\.git)?$/.exec(t);
  return m ? `${m[1]}/${m[2]}`.toLowerCase() : null;
}

function sourceInfo(src) {
  // A marketplace source as Claude Code stores it: { source: 'github', repo }, { source: 'git', url }...
  if (typeof src === 'string') return { kind: '', value: src, slug: repoSlug(src), text: src };
  const kind = String(src?.source ?? '');
  const value = String(src?.repo || src?.url || src?.path || '');
  return { kind, value, slug: kind === 'directory' || kind === 'file' ? null : repoSlug(value), text: `${kind} ${value}`.trim() };
}

// ---------------------------------------------------------------- the claude CLI

async function run(args, { activity, eta = 'up to a minute', timeout = 600 } = {}) {
  // Runs claude with its keyboard closed, and says it is still there every 10 seconds.
  if (activity) emit('activity', activity, eta);
  log(`running: claude ${args.join(' ')}`);
  const child = spawn(claude, args, { stdio: ['ignore', 'pipe', 'pipe'] });
  let out = '';
  let err = '';
  let seconds = 0;
  child.stdout.on('data', (d) => (out += d));
  child.stderr.on('data', (d) => (err += d));
  const beat = setInterval(() => {
    emit('beat', (seconds += 10));
    if (seconds >= timeout) child.kill();
  }, 10000);
  const code = await new Promise((done) => {
    child.on('error', (e) => { err += e.message; done(-1); });
    child.on('close', (c) => done(c ?? -1));
  });
  clearInterval(beat);
  log(`claude exit ${code}: ${`${out} ${err}`.slice(0, 2000)}`);
  const tail = `${out}\n${err}`.split('\n').filter((l) => l.trim()).slice(-2).join(' / ').trim().slice(0, 300);
  return { ok: code === 0, out, why: `exit ${code}: ${tail}` };
}

async function readState() {
  // Registered marketplaces (name -> source) and plugins at user or managed scope (id -> entry): from
  // the CLI, or from the files it keeps when it is not installed yet (a dry run).
  const state = { markets: {}, installed: {} };
  const keep = (id, e) => { if (e.scope === 'user' || e.scope === 'managed') state.installed[id] = e; };
  if (claude) {
    const list = async (what, args) => {
      const r = await run([...args, '--json'], { activity: `Reading the Claude Code ${what}`, eta: 'a few seconds', timeout: 120 });
      if (!r.ok) throw new Error(`claude ${args.join(' ')} ${r.why}`);
      const start = r.out.search(/[[{]/); // something may be printed before the JSON
      if (start < 0) throw new Error(`claude ${args.join(' ')} gave no JSON`);
      return JSON.parse(r.out.slice(start));
    };
    for (const m of await list('plugin marketplaces', ['plugin', 'marketplace', 'list'])) if (m.name) state.markets[m.name] = m;
    for (const p of await list('plugins', ['plugin', 'list'])) if (p.id) keep(p.id, p);
    return state;
  }
  for (const [name, m] of Object.entries(readJson(join(configDir, 'plugins/known_marketplaces.json')) || {})) state.markets[name] = m.source;
  for (const [id, entries] of Object.entries(readJson(join(configDir, 'plugins/installed_plugins.json'))?.plugins || {})) for (const e of [].concat(entries)) keep(id, e);
  return state;
}

// ---------------------------------------------------------------- managed (organization) settings

let managedCache;
function managedSettings() {
  // Read only: the system files, and the profile an MDM installs.
  if (managedCache) return managedCache;
  managedCache = [];
  const files = [join(MANAGED_DIR, 'managed-settings.json')];
  const dropIns = join(MANAGED_DIR, 'managed-settings.d');
  if (existsSync(dropIns)) files.push(...readdirSync(dropIns).filter((f) => f.endsWith('.json')).sort().map((f) => join(dropIns, f)));
  for (const f of files) {
    const json = readJson(f);
    if (json) managedCache.push({ where: f, json });
  }
  for (const f of [`/Library/Managed Preferences/${process.env.USER}/com.anthropic.claudecode.plist`, '/Library/Managed Preferences/com.anthropic.claudecode.plist']) {
    if (!existsSync(f)) continue;
    try {
      managedCache.push({ where: f, json: JSON.parse(execFileSync('plutil', ['-convert', 'json', '-o', '-', f], { encoding: 'utf8' })) });
    } catch (e) {
      log(`could not read ${f}: ${e.message}`);
    }
  }
  return managedCache;
}

// ---------------------------------------------------------------- marketplaces and plugins

let state;
let settingsBefore = null; // settings.json before any claude command of this run touched it
let settingsBackup = '';
const pluginOk = {}; // id -> installed (or it would be) at or above its minimum

async function confirmMarket(name, source) {
  // Read first, add only when absent, never remove: a removal uninstalls its plugins and deletes their
  // saved data. True when plugins can be installed from it.
  const item = `claude-code: marketplace ${name}`;
  const managed = managedSettings().find((s) => s.json.extraKnownMarketplaces?.[name]);
  if (state.markets[name]) {
    const info = sourceInfo(state.markets[name]);
    const from = managed ? `from managed settings (${managed.where}), ` : '';
    const wanted = repoSlug(source);
    if (info.slug && info.slug === wanted) result(item, 'ok', `registered, ${from}${info.text}`);
    else if (info.slug === repoSlug(OLD_REPO) && wanted === repoSlug(REPO)) result(item, 'ok', `registered under the old name, ${from}${info.text}; it keeps working through GitHub's redirect, so it is left as is`);
    else result(item, 'ok', `registered, ${from}from another source (${info.text}); left as is, plugins install from it`);
    return true;
  }
  if (managed) {
    result(item, 'ok', `defined by managed settings (${managed.where}) and not registered here yet; left to your organization; the installs below try it`);
    return true;
  }
  // While the user's settings name another source for it, Claude Code refuses any other: use that one.
  let from = source;
  let why = 'not registered';
  const own = sourceInfo(readJson(settingsPath)?.extraKnownMarketplaces?.[name]?.source);
  if (own.value && ['github', 'git', 'url', 'directory'].includes(own.kind)) {
    from = own.value;
    why = `not registered; your settings.json lists it from ${own.text}, so it is added from there`;
  }
  if (dry) {
    result(item, 'would install', `${why}; would run: claude plugin marketplace add ${from} --scope user`);
    return true;
  }
  const r = await run(['plugin', 'marketplace', 'add', from, '--scope', 'user'], { activity: `Adding the ${name} plugin marketplace to Claude Code` });
  result(item, r.ok ? 'installed' : 'failed', r.ok ? `added from ${from} (user scope)` : `claude plugin marketplace add ${from} ${r.why}`);
  return r.ok;
}

async function installPlugin(id, ready, min, why) {
  // User scope. An installed plugin is left alone, unless it is below its minimum.
  const name = id.split('@')[0];
  const item = `claude-code: ${name}`;
  const because = why ? `; ${why}` : '';
  const have = state.installed[id];
  pluginOk[id] = false;
  if (have) {
    const off = have.enabled === false;
    const version = String(have.version ?? '');
    let note = off ? ', disabled (left as is)' : '';
    if (min && !versionParts(version)) note += `; its version '${version}' could not be compared with the ${min} this setup needs`;
    if (!min || !versionParts(version) || !isBelow(version, min)) {
      result(item, 'ok', `installed (${have.scope} scope${version ? `, ${version}` : ''}${note}${because})`);
      pluginOk[id] = true;
    } else if (have.scope !== 'user') {
      result(item, 'needs IT', `${version} is installed at ${have.scope} scope, below the ${min} this setup needs; ask IT to update it`);
    } else pluginOk[id] = await updatePlugin(id, version, min, because, off);
    return;
  }
  if (!ready) return result(item, 'skipped', 'its marketplace is not registered (see the marketplace item)');
  if (dry) {
    result(item, 'would install', `would run: claude plugin install ${id} --scope user${because}`);
    pluginOk[id] = true;
    return;
  }
  // No -y: it would also accept an install command nobody saw.
  const r = await run(['plugin', 'install', id, '--scope', 'user'], { activity: `Installing ${name} for Claude Code` });
  result(item, r.ok ? 'installed' : 'failed', r.ok ? `${id} (user scope${because})` : `claude plugin install ${id} ${r.why}`);
  pluginOk[id] = r.ok;
}

async function updatePlugin(id, from, min, because, wasOff) {
  // "update", then "install" again: an update does not install a dependency the new version adds, and
  // an install does. The install also turns a disabled plugin on, so that is put back.
  const name = id.split('@')[0];
  const item = `claude-code: ${name}`;
  if (dry) {
    const again = wasOff ? `, then claude plugin disable ${id} --scope user (it is disabled now)` : '';
    result(item, 'would update', `${from} is below ${min}; would run: claude plugin update ${id} --scope user, then claude plugin install ${id} --scope user${again}${because}`);
    return true;
  }
  let r = await run(['plugin', 'update', id, '--scope', 'user'], { activity: `Updating ${name} for Claude Code (${from} is below ${min})` });
  if (!r.ok) {
    result(item, 'failed', `${from} is below ${min}, and claude plugin update ${id} ${r.why}`);
    return false;
  }
  r = await run(['plugin', 'install', id, '--scope', 'user'], { activity: `Installing what the new ${name} needs` });
  const deps = r.ok ? '' : `; then claude plugin install ${id} (for what the new version needs) ${r.why}`;
  let stillOn = '';
  if (wasOff) {
    r = await run(['plugin', 'disable', id, '--scope', 'user'], { activity: `Turning ${name} off again, as it was`, eta: 'a few seconds' });
    if (!r.ok) stillOn = `; it was disabled, the update turned it on, and claude plugin disable ${id} ${r.why}`;
  }
  let now = '';
  try {
    state.installed = { ...state.installed, ...(await readState()).installed };
    now = String(state.installed[id]?.version ?? '');
  } catch (e) {
    log(`could not read the plugins back after updating ${id}: ${e.message}`);
  }
  if (!versionParts(now)) result(item, 'failed', `updated from ${from}, but its new version could not be read back${deps}${stillOn}`);
  else if (isBelow(now, min)) result(item, 'failed', `claude plugin update left it at ${now}, still below ${min} (its marketplace may not serve ${min} yet)${deps}${stillOn}`);
  else {
    if (deps) result(item, 'failed', `updated ${from} -> ${now}${deps}${stillOn}`);
    else if (stillOn) result(item, 'needs you', `updated ${from} -> ${now}${stillOn}; turn it off again in /plugin if you want it off`);
    else result(item, 'updated', `${from} -> ${now} (user scope${wasOff ? ', kept disabled' : ''}${because})`);
    return true;
  }
  return false;
}

// ---------------------------------------------------------------- auto-update

function autoUpdateBlockers(settings) {
  // Values that turn every plugin auto-update off, unless FORCE_AUTOUPDATE_PLUGINS is set too.
  const on = (v) => ['1', 'true'].includes(String(v ?? '').trim().toLowerCase());
  const env = isObject(settings?.env) ? settings.env : {};
  if (on(process.env.FORCE_AUTOUPDATE_PLUGINS) || on(env.FORCE_AUTOUPDATE_PLUGINS)) return [];
  return ['DISABLE_UPDATES', 'DISABLE_AUTOUPDATER', 'CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC'].flatMap((n) =>
    on(process.env[n]) ? [`${n} (your shell)`] : on(env[n]) ? [`${n} (settings.json env)`] : []);
}

function turnOnAutoUpdate(name) {
  // "autoUpdate": true on the marketplace's entry in the user's settings.json, the one key this setup
  // writes there. A value already set, by the organization or the user, is left as it is.
  const item = `claude-code: auto-update ${name}`;
  const click = `in Claude Code: /plugin -> Marketplaces -> ${name} -> Enable auto-update`;
  const known = readJson(join(configDir, 'plugins/known_marketplaces.json'))?.[name];
  let text = null;
  let settings = {};
  if (existsSync(settingsPath)) {
    try {
      text = readFileSync(settingsPath, 'utf8');
      settings = parseJson(text);
      if (!isObject(settings)) throw new Error('it is not an object');
    } catch (e) {
      return result(item, 'needs you', `${settingsPath} could not be read as JSON (${e.message}), so it was not changed; ${click}`);
    }
  }
  const blockers = autoUpdateBlockers(settings);
  const off = blockers.length ? `; note: ${blockers.join(', ')} turns all plugin auto-updates off (unless FORCE_AUTOUPDATE_PLUGINS=1 is set too)` : '';
  const desk = opt.desktop ? "; in the Claude desktop app it does not run (the app starts its sessions with Claude Code's auto-updater off), so run this script again from time to time" : '';
  for (const s of managedSettings()) {
    const v = s.json.extraKnownMarketplaces?.[name]?.autoUpdate;
    if (v !== undefined && v !== null) return result(item, 'ok', `${v === true ? 'on' : v === false ? 'off' : `set to ${JSON.stringify(v)}`}, by managed settings (${s.where}); left to your organization${off}${desk}`);
  }
  const all = settings.extraKnownMarketplaces;
  const entry = isObject(all) ? all[name] : undefined;
  const own = entry?.autoUpdate;
  if (own === true) return result(item, 'ok', `on (your settings.json)${off}${desk}`);
  if (own === false) return result(item, 'ok', `off, as your settings.json says (left as is); to turn it on: ${click}${off}`);
  if (own !== undefined && own !== null) return result(item, 'needs you', `autoUpdate is ${JSON.stringify(own)} in your settings.json, not true or false; left as is; ${click}`);
  if (known?.autoUpdate === true) return result(item, 'ok', `on${off}${desk}`);
  if (known?.autoUpdate === false) return result(item, 'ok', `off, turned off in Claude Code (left as is); to turn it on: ${click}${off}`);
  if (dry) return result(item, 'would install', `would set "autoUpdate": true on extraKnownMarketplaces.${name} in ${settingsPath} (after a backup copy)${off}${desk}`);
  if (all !== undefined && all !== null && !isObject(all) && !(Array.isArray(all) && !all.length)) return result(item, 'needs you', `extraKnownMarketplaces in your settings.json is not an object; left as is; ${click}`);
  if (entry !== undefined && entry !== null && !isObject(entry)) return result(item, 'needs you', `extraKnownMarketplaces.${name} in your settings.json is not an object; left as is; ${click}`);
  if (!entry && !known?.source) return result(item, 'needs you', `its registration could not be read, so auto-update was not turned on; ${click}`);
  // With no entry yet, it gets the source the marketplace is registered from, so the two agree.
  settings.extraKnownMarketplaces = { ...(isObject(all) ? all : {}), [name]: { ...(entry || { source: known.source }), autoUpdate: true } };
  let wrote = false;
  try {
    if (settingsBefore !== null && !settingsBackup) {
      const d = new Date();
      const two = (n) => String(n).padStart(2, '0');
      const path = `${settingsPath}.bootstrap-${d.getFullYear()}${two(d.getMonth() + 1)}${two(d.getDate())}-${two(d.getHours())}${two(d.getMinutes())}${two(d.getSeconds())}.bak`;
      writeFileSync(path, settingsBefore, { mode: statSync(settingsPath).mode & 0o777 });
      settingsBackup = path;
    }
    mkdirSync(configDir, { recursive: true });
    if (text !== null && !(statSync(settingsPath).mode & 0o200)) return result(item, 'needs you', `${settingsPath} is read-only, so it was not changed; ${click}`);
    wrote = true;
    writeFileSync(settingsPath, JSON.stringify(settings, null, 2) + '\n');
    if (parseJson(readFileSync(settingsPath, 'utf8')).extraKnownMarketplaces?.[name]?.autoUpdate !== true) throw new Error('the new value did not read back');
  } catch (e) {
    let why = e.message;
    if (wrote) {
      try {
        if (text !== null) writeFileSync(settingsPath, text);
        else rmSync(settingsPath, { force: true });
        why += '; the file was put back as it was';
      } catch (e2) {
        why += `; putting it back failed too (${e2.message})${settingsBackup ? `, the copy from before this run is at ${settingsBackup}` : ''}`;
      }
    }
    return result(item, 'failed', `could not turn auto-update on in ${settingsPath}: ${why}; ${click}`);
  }
  const backup = settingsBackup ? ` (backup from before this run: ${settingsBackup})` : ' (there was no settings.json before this run)';
  result(item, 'installed', `turned on: "autoUpdate": true in ${settingsPath}${backup}; Claude Code updates these plugins in the background, a few minutes into a session${off}${desk}`);
}

// ---------------------------------------------------------------- plan and apply

const spec = Object.fromEntries(Object.entries(parseJson(readFileSync(opt.versions, 'utf8')).plugins || {}).filter(([, p]) => p?.id));
const copiesElsewhere = (id) => Object.keys(state.installed).filter((k) => k !== id && k.split('@')[0] === id.split('@')[0]);

async function plan() {
  // Which opt-ins this Claude still lacks, so bootstrap.sh knows what to ask.
  state = await readState();
  if (!state.installed[`phi-guard@${MARKET}`]) emit('lacks', 'phi-guard');
  for (const key of ['one-tools', 'bluestep-one']) if (spec[key] && !state.installed[spec[key].id] && !(key === 'one-tools' && copiesElsewhere(spec[key].id).length)) emit('lacks', key);
}

async function apply() {
  if (existsSync(settingsPath)) settingsBefore = readFileSync(settingsPath);
  state = await readState();
  const done = {};
  const autoUpdate = new Set();
  const ready = await confirmMarket(MARKET, REPO);
  if (ready) autoUpdate.add(MARKET);

  const markets = { [MARKET]: ready };
  const marketReady = async (key) => {
    const m = spec[key].marketplace;
    if (!m?.name) return ready;
    markets[m.name] ??= await confirmMarket(m.name, m.source);
    if (markets[m.name]) autoUpdate.add(m.name);
    return markets[m.name];
  };
  const installSpec = async (key, why) => {
    // A plugin goes in only once what it requires is at its minimum.
    const { id, min, requires = [] } = spec[key];
    done[key] = true;
    const unmet = requires.filter((r) => spec[r] && !pluginOk[spec[r].id]);
    if (unmet.length) {
      const need = `needs ${unmet.join(' and ')} at the version this setup needs first (see that item); run this script again once it is`;
      result(`claude-code: ${id.split('@')[0]}`, state.installed[id] ? 'needs you' : 'skipped', state.installed[id] ? `installed, but it ${need}` : `not installed: it ${need}`);
      return;
    }
    await installPlugin(id, state.installed[id] ? true : await marketReady(key), min, why);
  };
  const installRequires = async (key) => {
    for (const r of spec[key].requires || []) {
      if (done[r]) continue;
      done[r] = true;
      if (!spec[r]) { result(`claude-code: ${r}`, 'failed', `tool-versions.json has no plugins.${r} entry, which ${key} requires`); continue; }
      await installRequires(r);
      await installSpec(r, `needed by ${spec[key].id.split('@')[0]}`);
    }
  };
  // What bootstrap.sh passed for an opt-in that is not installed. True when it is to be installed.
  const chosen = (key, name) => {
    const c = opt.choice[key] || { answer: 'omit' };
    if (c.answer === 'no') result(`claude-code: ${name}`, 'skipped', `opt-in, not chosen (${c.text})`);
    if (c.answer === 'skip') result(`claude-code: ${name}`, 'skipped', c.text);
    if (c.answer === 'needs') result(`claude-code: ${name}`, 'needs you', c.text);
    return c.answer === 'yes';
  };

  for (const key of ['bluestep-tools', 'core-tools']) {
    if (spec[key]) { await installRequires(key); await installSpec(key, ''); }
    else await installPlugin(`${key}@${MARKET}`, ready, '', '');
    done[key] = true;
  }

  const guard = `phi-guard@${MARKET}`;
  if (state.installed[guard] || chosen('phi-guard', 'phi-guard')) await installPlugin(guard, ready, '', '');

  // one-tools is decided here and installed last, after what it requires.
  const one = spec['one-tools'];
  let oneInstall = false;
  let oneWanted = false;
  if (one) {
    const name = one.id.split('@')[0];
    const elsewhere = copiesElsewhere(one.id);
    if (state.installed[one.id]) {
      oneInstall = oneWanted = true;
      if (one.marketplace?.name && state.markets[one.marketplace.name]) autoUpdate.add(one.marketplace.name);
    } else if (elsewhere.length) {
      // A session loads only one of two copies, so never install the second.
      result(`claude-code: ${name}`, 'needs you', `${elsewhere.join(', ')} is installed from another marketplace; switch to ${one.id} as its README says (do not keep both)`);
      emit('flag', 'one-tools');
      oneWanted = true;
    } else {
      oneInstall = chosen('one-tools', name);
      oneWanted = oneInstall || opt.choice['one-tools']?.answer === 'needs';
    }
    if (oneWanted) await installRequires('one-tools');
  }

  const builder = spec['bluestep-one'];
  if (builder && !done['bluestep-one'] && (state.installed[builder.id] || chosen('bluestep-one', builder.id.split('@')[0]))) {
    await installRequires('bluestep-one');
    await installSpec('bluestep-one', '');
  }
  if (builder && pluginOk[builder.id]) emit('flag', 'bluestep-one');

  if (oneInstall) {
    await installSpec('one-tools', '');
    if (pluginOk[one.id]) emit('flag', 'one-tools');
  }
  for (const name of autoUpdate) turnOnAutoUpdate(name);
}

try {
  await (mode === 'plan' ? plan() : apply());
} catch (e) {
  result('claude-code: plugins', 'failed', e.message);
}
emit('done');
