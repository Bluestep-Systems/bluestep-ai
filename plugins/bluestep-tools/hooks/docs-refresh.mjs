// docs-refresh.mjs: refreshes the local copy of the public BlueStep Docs.
//
// What it is: docs-refresh.sh (SessionStart) starts this script and exits. The
// script asks the gateway for the live commit of the Docs, and when it differs
// from the copy on disk it downloads the snapshot and replaces the copy:
//
//   ~/.bluestep/docs-copy/files/<path as in the Docs>
//   ~/.bluestep/docs-copy/state.json   {commit, refreshedAt, lastCheckAt, lastError}
//
// Why it is detached: the download takes seconds, and a session must not wait
// for it. The script runs with stdin, stdout and stderr closed, so it never
// prints. What went wrong is written to state.json, and the next session's
// docs-refresh.sh reads it there.
//
// It fails open: whatever happens it exits 0, and a failed refresh leaves the
// old copy as it was. It is not a guardrail.
//
// What it sends: two GET requests to public routes. No token, no cookie,
// nothing about the user or the project.
//
// Why: docs/decisions/docs-and-plugin-reference.md

import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

const DEFAULT_BASE = 'https://gateway.bluestep.net';
const LOOPBACK_HOSTS = new Set(['127.0.0.1', 'localhost', '[::1]']);

const CHECK_WINDOW_MS = 10 * 60 * 1000; // one check per 10 minutes, across sessions
const LOCK_MAX_AGE_MS = 5 * 60 * 1000; // an older lock is from a run that died
// Generous limits: the run is detached, so nobody waits on it. Node's TLS
// handshake alone was measured at about 3 s on Windows, and the lookup at 3.6
// to 5.2 s, so a 5 s limit would fail often.
const LOOKUP_TIMEOUT_MS = 15 * 1000;
const SNAPSHOT_TIMEOUT_MS = 60 * 1000;
const LOOKUP_MAX_BYTES = 64 * 1024;
const SNAPSHOT_MAX_BYTES = 20 * 1024 * 1024;
const MAX_FILES = 5000;
const MAX_REDIRECTS = 3;
const MAX_ERROR_LENGTH = 200;

const ALLOWED_EXTENSIONS = ['.md', '.yaml', '.csv', '.tsv', '.json'];
// Names an agent tool may load as standing instructions from a folder it reads in. The Docs have
// no page with such a name, and a copy of them must never bring one.
const INSTRUCTION_FILES = new Set(['claude.md', 'agents.md', 'gemini.md']);
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const COMMIT_RE = /^[0-9a-f]{40}$/i;
const CONTROL_CHARS_RE = /[\u0000-\u001f\u007f]/;
// Not allowed in a Windows file name. The copy is the same on every system,
// so these are skipped everywhere. ':' also covers a drive letter.
const WINDOWS_UNSAFE_RE = /[<>:"|?*]/;

// ---------------------------------------------------------------------------
// Where things are
// ---------------------------------------------------------------------------

/** The copy folder. BLUESTEP_DOCS_COPY_DIR is for the tests. */
function copyDir() {
  const override = process.env.BLUESTEP_DOCS_COPY_DIR;
  if (override) return path.resolve(override);
  return path.join(os.homedir(), '.bluestep', 'docs-copy');
}

/**
 * The gateway address. BLUESTEP_DOCS_BASE is honored only for a loopback
 * address over http (the test stub), so an environment variable can never
 * point the refresh at another server.
 */
function baseAddress() {
  const override = process.env.BLUESTEP_DOCS_BASE;
  if (!override) return DEFAULT_BASE;
  try {
    const url = new URL(override);
    if (url.protocol === 'http:' && LOOPBACK_HOSTS.has(url.hostname)) return url.origin;
  } catch {
    // not an address: ignored
  }
  return DEFAULT_BASE;
}

// ---------------------------------------------------------------------------
// state.json
// ---------------------------------------------------------------------------

function emptyState() {
  return { commit: null, refreshedAt: null, lastCheckAt: null, lastError: null };
}

/** Reads state.json. A missing or broken file is an empty state. */
function readState(dir) {
  try {
    const parsed = JSON.parse(fs.readFileSync(path.join(dir, 'state.json'), 'utf8'));
    if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) return emptyState();
    const text = (value) => (typeof value === 'string' ? value : null);
    return {
      commit: text(parsed.commit),
      refreshedAt: text(parsed.refreshedAt),
      lastCheckAt: text(parsed.lastCheckAt),
      lastError: text(parsed.lastError),
    };
  } catch {
    return emptyState();
  }
}

/** Writes state.json through a temp file, so a reader never sees half of it. */
function writeState(dir, state) {
  const target = path.join(dir, 'state.json');
  const temp = path.join(dir, `state.json.tmp-${process.pid}`);
  try {
    fs.writeFileSync(temp, JSON.stringify(state, null, 2) + '\n', 'utf8');
    fs.renameSync(temp, target);
  } catch (error) {
    removeQuietly(temp);
    throw error;
  }
}

/**
 * An error whose message this script wrote itself, from fixed words, numbers
 * and error codes. Only such a message may go into state.json.
 */
class Problem extends Error {}

/**
 * One short line for lastError. state.json is read by the next session's hook
 * and may be read by an agent, so it never holds text that came from the server
 * or from the system: a file-system message carries the path, and the path
 * comes from the snapshot. A Problem gives its own message; anything else gives
 * its error code, or nothing more than "unexpected error".
 */
function shortError(error) {
  if (error instanceof Problem) {
    const oneLine = error.message.replace(/\s+/g, ' ').trim() || 'unknown error';
    return oneLine.slice(0, MAX_ERROR_LENGTH);
  }
  const code = error && typeof error.code === 'string' && /^[A-Z0-9_]{1,40}$/.test(error.code) ? error.code : null;
  return code ? `unexpected error (${code})` : 'unexpected error';
}

// ---------------------------------------------------------------------------
// Small file helpers
// ---------------------------------------------------------------------------

function removeQuietly(target) {
  try {
    fs.rmSync(target, { recursive: true, force: true });
  } catch {
    // best effort
  }
}

function isDirectory(target) {
  try {
    return fs.statSync(target).isDirectory();
  } catch {
    return false;
  }
}

/** True when the time is in the past and less than maxAgeMs ago. */
function isRecent(timeMs, maxAgeMs) {
  if (!Number.isFinite(timeMs)) return false;
  const age = Date.now() - timeMs;
  return age >= 0 && age < maxAgeMs;
}

// ---------------------------------------------------------------------------
// Lock: one refresh at a time
// ---------------------------------------------------------------------------

/** Takes the lock. False when another run holds a fresh one. */
function takeLock(lockPath) {
  try {
    // A time in the future (clock skew on a network home) counts as fresh.
    if (Date.now() - fs.statSync(lockPath).mtimeMs < LOCK_MAX_AGE_MS) return false;
    removeQuietly(lockPath); // left by a run that died
  } catch {
    // no lock file
  }
  try {
    fs.writeFileSync(lockPath, String(process.pid), { flag: 'wx' });
    return true;
  } catch {
    return false; // another run created it first
  }
}

// ---------------------------------------------------------------------------
// Network
// ---------------------------------------------------------------------------

/**
 * GET a JSON body with a time limit and a size cap. The time limit covers the
 * body too. A redirect is followed only to the same origin.
 */
async function getJson(address, { timeoutMs, maxBytes, label }) {
  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), timeoutMs);
  try {
    const response = await fetchSameOrigin(address, controller.signal, label);
    if (response.status !== 200) throw new Problem(`${label}: HTTP ${response.status}`);
    const body = await readCapped(response, maxBytes, label);
    try {
      return JSON.parse(body);
    } catch {
      throw new Problem(`${label}: the answer is not JSON`);
    }
  } catch (error) {
    if (controller.signal.aborted) throw new Problem(`${label}: timed out after ${timeoutMs / 1000} s`);
    if (error instanceof Problem) throw error;
    throw new Problem(`${label}: ${describeNetworkError(error)}`);
  } finally {
    clearTimeout(timer);
  }
}

/** fetch that follows redirects by hand and refuses one to another origin. */
async function fetchSameOrigin(address, signal, label) {
  const origin = new URL(address).origin;
  let current = address;
  for (let hop = 0; hop <= MAX_REDIRECTS; hop++) {
    const response = await fetch(current, {
      method: 'GET',
      redirect: 'manual',
      credentials: 'omit',
      headers: { accept: 'application/json' },
      signal,
    });
    if (response.status < 300 || response.status >= 400) return response;
    const location = response.headers.get('location');
    await response.body?.cancel().catch(() => {});
    if (!location) throw new Problem(`${label}: redirect with no address`);
    const next = new URL(location, current);
    if (next.origin !== origin) throw new Problem(`${label}: redirect to another host refused`);
    current = next.href;
  }
  throw new Problem(`${label}: too many redirects`);
}

/** Reads the body as text, and stops as soon as it is over the cap. */
async function readCapped(response, maxBytes, label) {
  const tooBig = () => new Problem(`${label}: the answer is over ${Math.round(maxBytes / 1024)} KB`);
  const declared = Number(response.headers.get('content-length'));
  if (Number.isFinite(declared) && declared > maxBytes) {
    await response.body?.cancel().catch(() => {});
    throw tooBig();
  }
  if (!response.body) return '';
  const reader = response.body.getReader();
  const chunks = [];
  let total = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    total += value.byteLength;
    if (total > maxBytes) {
      await reader.cancel().catch(() => {});
      throw tooBig();
    }
    chunks.push(value);
  }
  return Buffer.concat(chunks).toString('utf8');
}

/** fetch hides the reason in error.cause; a code like ECONNREFUSED says more. */
function describeNetworkError(error) {
  const cause = error && error.cause;
  if (cause && typeof cause.code === 'string') return cause.code;
  // Several addresses tried (IPv4 and IPv6): the first failure is enough.
  const first = cause && Array.isArray(cause.errors) ? cause.errors[0] : null;
  if (first && typeof first.code === 'string') return first.code;
  return 'fetch failed';
}

/** Step 2: the id of the Docs knowledge base and its live commit. */
async function lookUp(base) {
  const label = 'lookup';
  const answer = await getJson(`${base}/api/v1/public/knowledge-bases/docs`, {
    timeoutMs: LOOKUP_TIMEOUT_MS,
    maxBytes: LOOKUP_MAX_BYTES,
    label,
  });
  const id = answer && answer.knowledgeBase && answer.knowledgeBase.id;
  const commit = answer && answer.commit;
  // Both go into the next address, so they are checked before use.
  if (typeof id !== 'string' || !UUID_RE.test(id)) throw new Problem(`${label}: no valid id`);
  if (typeof commit !== 'string' || !COMMIT_RE.test(commit)) throw new Problem(`${label}: no valid commit`);
  return { id, commit };
}

/** Step 4: every file of the Docs at that commit. */
async function fetchSnapshot(base, id, commit) {
  const label = 'snapshot';
  const answer = await getJson(`${base}/api/v1/knowledge-bases/${id}/snapshot/${commit}`, {
    timeoutMs: SNAPSHOT_TIMEOUT_MS,
    maxBytes: SNAPSHOT_MAX_BYTES,
    label,
  });
  const files = answer && answer.files;
  if (!Array.isArray(files)) throw new Problem(`${label}: no file list`);
  if (files.length > MAX_FILES) throw new Problem(`${label}: more than ${MAX_FILES} files`);
  return files;
}

// ---------------------------------------------------------------------------
// Paths from the snapshot are data from a server: check each one
// ---------------------------------------------------------------------------

/**
 * Where a snapshot path goes under root, or null when the path is refused.
 * Accepted: a relative path of plain segments that ends in an allowed
 * extension and stays inside root.
 */
function safeTarget(root, docPath) {
  if (typeof docPath !== 'string' || docPath === '') return null;
  if (docPath.startsWith('/') || docPath.includes('\\')) return null;
  if (CONTROL_CHARS_RE.test(docPath) || WINDOWS_UNSAFE_RE.test(docPath)) return null;

  const segments = docPath.split('/');
  for (const segment of segments) {
    if (segment === '') return null; // "a//b", or a trailing "/"
    if (segment.startsWith('.')) return null; // ".", ".." and hidden names
    if (/[. ]$/.test(segment)) return null; // Windows drops a trailing dot or space
  }

  if (INSTRUCTION_FILES.has(segments[segments.length - 1].toLowerCase())) return null;

  const lower = docPath.toLowerCase();
  if (!ALLOWED_EXTENSIONS.some((extension) => lower.endsWith(extension))) return null;

  const target = path.resolve(root, ...segments);
  if (!target.startsWith(root + path.sep)) return null;
  return target;
}

/** Step 5, first half: writes the accepted files under tempDir. */
function writeFiles(tempDir, files) {
  fs.mkdirSync(tempDir, { recursive: true });
  let written = 0;
  let skipped = 0;
  for (const file of files) {
    const target = file && typeof file.content === 'string' ? safeTarget(tempDir, file.path) : null;
    if (!target) {
      skipped++; // an image (no content) or a refused path
      continue;
    }
    // One file that cannot be written (a name that is both a file and a folder, a path too
    // long for this system) must not stop the others.
    try {
      fs.mkdirSync(path.dirname(target), { recursive: true });
      fs.writeFileSync(target, file.content, 'utf8');
      written++;
    } catch {
      skipped++;
    }
  }
  if (written === 0) throw new Problem(`snapshot: no usable file (${skipped} skipped)`);
  // The top README is where every reader starts. Without it the snapshot is not the Docs as
  // we know them (a changed path format, say), and the copy on disk is the better one.
  if (!fs.existsSync(path.join(tempDir, 'README.md'))) {
    throw new Problem(`snapshot: no top README.md (${written} written, ${skipped} skipped)`);
  }
  return written;
}

// ---------------------------------------------------------------------------
// Swap
// ---------------------------------------------------------------------------

/**
 * Step 5, second half: the temp folder becomes files/. When the second rename
 * fails (a file open in an editor on Windows, say) the old copy goes back.
 */
function swapIn(dir, tempDir) {
  const filesDir = path.join(dir, 'files');
  const oldDir = path.join(dir, `files.old-${process.pid}`);
  const hadOld = isDirectory(filesDir);
  if (hadOld) fs.renameSync(filesDir, oldDir);
  try {
    fs.renameSync(tempDir, filesDir);
  } catch (error) {
    if (hadOld) fs.renameSync(oldDir, filesDir);
    throw error;
  }
  removeQuietly(oldDir);
}

/**
 * Tidies what a run that died left behind. Called with the lock held. When
 * that run died in the middle of a swap, files/ is gone and the old copy is in
 * files.old-<pid>: it is put back, so an offline session still has the Docs.
 */
function cleanLeftovers(dir) {
  let names;
  try {
    names = fs.readdirSync(dir);
  } catch {
    return;
  }
  const filesDir = path.join(dir, 'files');
  for (const name of names) {
    const full = path.join(dir, name);
    // Only names this script makes: the folder may hold something else.
    const isOld = /^files\.old-\d+$/.test(name);
    const isTemp = /^files\.tmp-\d+$/.test(name) || /^state\.json\.tmp-\d+$/.test(name);
    if (isOld && !isDirectory(filesDir)) {
      try {
        fs.renameSync(full, filesDir);
        continue;
      } catch {
        // falls through to removal
      }
    }
    if (isOld || isTemp) removeQuietly(full);
  }
}

// ---------------------------------------------------------------------------
// The run
// ---------------------------------------------------------------------------

/** Steps 2 to 5. Throws on any failure; the old copy is then untouched. */
async function refresh(dir, state) {
  const base = baseAddress();
  const { id, commit } = await lookUp(base);
  const now = () => new Date().toISOString();

  if (commit === state.commit && isDirectory(path.join(dir, 'files'))) {
    writeState(dir, { ...state, lastCheckAt: now(), lastError: null });
    return;
  }

  const files = await fetchSnapshot(base, id, commit);
  const tempDir = path.join(dir, `files.tmp-${process.pid}`);
  try {
    removeQuietly(tempDir);
    writeFiles(tempDir, files);
    swapIn(dir, tempDir);
  } catch (error) {
    removeQuietly(tempDir);
    throw error;
  }
  const time = now();
  writeState(dir, { commit, refreshedAt: time, lastCheckAt: time, lastError: null });
}

async function main() {
  // The hook starts this script in the project folder. On Windows a process that sits in a
  // folder keeps it from being renamed or removed, so move out before anything slow.
  const dir = copyDir(); // before the move: a relative override is relative to where we started
  try {
    process.chdir(os.homedir());
  } catch {
    // stays where it is
  }
  fs.mkdirSync(dir, { recursive: true });

  // Step 1: several sessions may start together; only one of them refreshes.
  const state = readState(dir);
  if (isRecent(Date.parse(state.lastCheckAt ?? ''), CHECK_WINDOW_MS)) return;
  const lockPath = path.join(dir, 'refresh.lock');
  if (!takeLock(lockPath)) return;
  lockToRemove = lockPath;

  try {
    cleanLeftovers(dir);
    await refresh(dir, state);
  } catch (error) {
    // Step 6: keep the commit and the refresh time of the copy that is still there.
    try {
      writeState(dir, { ...readState(dir), lastCheckAt: new Date().toISOString(), lastError: shortError(error) });
    } catch {
      // nothing more to do
    }
  } finally {
    releaseLock();
  }
}

let lockToRemove = null;

/** Removes the lock only while it is still ours: a later run may have taken it over. */
function releaseLock() {
  if (!lockToRemove) return;
  try {
    if (fs.readFileSync(lockToRemove, 'utf8') === String(process.pid)) removeQuietly(lockToRemove);
  } catch {
    // already gone
  }
  lockToRemove = null;
}

/** Always 0: this script must never fail a session. */
function exitQuietly() {
  releaseLock();
  process.exit(0);
}

process.on('uncaughtException', exitQuietly);
process.on('unhandledRejection', exitQuietly);

main().catch(() => {}).finally(exitQuietly);
