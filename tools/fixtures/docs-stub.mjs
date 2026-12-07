// docs-stub.mjs: a local stand-in for the two public Docs routes, for tools/test-hooks.sh.
//
//   node tools/fixtures/docs-stub.mjs <control folder> [lifetime in seconds, default 120]
//
// It listens on 127.0.0.1, on a port the system picks, and serves what docs-refresh.mjs asks for:
//
//   GET /api/v1/public/knowledge-bases/docs            -> {knowledgeBase: {id, ...}, commit}
//   GET /api/v1/knowledge-bases/{id}/snapshot/{commit} -> {commit, files: [{path, kind, content}]}
//
// A bash test drives it through files in the control folder, so it needs no curl:
//
//   port           written once at start: the port this server listens on
//   closed-port    written once at start: a loopback port nothing listens on (the "gateway is
//                  down" case; a made-up low port would be refused by fetch itself, not the network)
//   mode           read again on every request; missing or empty means "ok":
//                    ok       commit A, a small set of files (a path with spaces, a meta.yaml,
//                             an image entry with no content)
//                    ok2      commit B: one file changed, one removed, one added
//                    cut      commit C; the snapshot sends its headers and half a body, then the
//                             socket is destroyed
//                    hostile  commit D; the snapshot has paths that must not be written, and one
//                             good file
//   requests.log   one line per request, written before the answer: "lookup", "snapshot" or
//                  "other". The test counts the lines, and empties the file to start a new count.
//   stop           create it and the server exits
//
// It never outlives a test run: it exits on SIGTERM or SIGINT, when the `stop` file appears, when
// the control folder is removed, and in any case after its lifetime. The port is also printed on
// the first line of stdout.

import fs from 'node:fs';
import http from 'node:http';
import path from 'node:path';

const controlDir = process.argv[2];
if (!controlDir) {
  process.stderr.write('usage: node docs-stub.mjs <control folder> [lifetime in seconds]\n');
  process.exit(64);
}
const lifetimeSeconds = Number(process.argv[3]) > 0 ? Number(process.argv[3]) : 120;

const KB_ID = '0f8fad5b-d9cb-469f-a165-70867728950e';
const LOOKUP_PATH = '/api/v1/public/knowledge-bases/docs';
const SNAPSHOT_PREFIX = `/api/v1/knowledge-bases/${KB_ID}/snapshot/`;

const text = (docPath, content) => ({ path: docPath, kind: 'text', content });
const image = (docPath) => ({ path: docPath, kind: 'image' });
// Every refused entry carries this word, so a test can tell a file this stub caused from one that
// was already on the machine.
const HOSTILE = 'HOSTILE: this file must never be written\n';

const MODES = {
  ok: {
    commit: 'a'.repeat(40),
    files: [
      text('README.md', '# Docs\n\nTop page, commit A.\n'),
      text('meta.yaml', 'title: Docs\n'),
      text('Building/README.md', '# Building\n'),
      text('Building/AI Dev Kit/README.md', '# AI Dev Kit\n\nA path with spaces.\n'),
      text('Building/changing.md', 'changing page, commit A\n'),
      text('Building/old-page.md', 'this page is removed in commit B\n'),
      image('images/logo.png'),
    ],
  },
  ok2: {
    commit: 'b'.repeat(40),
    files: [
      text('README.md', '# Docs\n\nTop page, commit A.\n'),
      text('meta.yaml', 'title: Docs\n'),
      text('Building/README.md', '# Building\n'),
      text('Building/AI Dev Kit/README.md', '# AI Dev Kit\n\nA path with spaces.\n'),
      text('Building/changing.md', 'changing page, commit B\n'),
      text('Building/new-page.md', 'this page is new in commit B\n'),
      image('images/logo.png'),
    ],
  },
  cut: {
    commit: 'c'.repeat(40),
    cut: true,
    files: [
      text('README.md', '# Docs\n\nTop page, commit C. The download never finishes.\n'),
      text('Building/changing.md', 'changing page, commit C\n' + 'filler line\n'.repeat(400)),
    ],
  },
  hostile: {
    commit: 'd'.repeat(40),
    files: [
      text('../escape.md', HOSTILE),
      text('Building/../../escape.md', HOSTILE),
      text('/abs.md', HOSTILE),
      text('C:/x.md', HOSTILE),
      text('a\\b.md', HOSTILE),
      text('.hidden/x.md', HOSTILE),
      text('x.exe', HOSTILE),
      text('README.md', '# Docs\n\nThe one good file, commit D.\n'),
    ],
  },
};

function currentMode() {
  let name = '';
  try {
    name = fs.readFileSync(path.join(controlDir, 'mode'), 'utf8').trim();
  } catch {
    // no mode file
  }
  return MODES[name || 'ok'] ?? null;
}

/** One line per request, on disk before the answer goes out. */
function count(route) {
  try {
    fs.appendFileSync(path.join(controlDir, 'requests.log'), route + '\n');
  } catch {
    // the control folder is gone: the watcher below ends the server
  }
}

function sendJson(response, status, value) {
  const body = Buffer.from(JSON.stringify(value), 'utf8');
  response.writeHead(status, { 'content-type': 'application/json', 'content-length': body.length });
  response.end(body);
}

const server = http.createServer((request, response) => {
  const route = (request.url || '').split('?')[0];
  const mode = currentMode();

  if (request.method === 'GET' && route === LOOKUP_PATH) {
    count('lookup');
    if (!mode) return sendJson(response, 500, { error: 'docs-stub: unknown mode' });
    return sendJson(response, 200, {
      knowledgeBase: { id: KB_ID, name: 'docs', title: 'Docs', liveBranch: 'main' },
      commit: mode.commit,
    });
  }

  if (request.method === 'GET' && route.startsWith(SNAPSHOT_PREFIX)) {
    count('snapshot');
    if (!mode) return sendJson(response, 500, { error: 'docs-stub: unknown mode' });
    if (route.slice(SNAPSHOT_PREFIX.length) !== mode.commit) {
      return sendJson(response, 404, { error: 'docs-stub: not the commit of this mode' });
    }
    const body = Buffer.from(JSON.stringify({ commit: mode.commit, files: mode.files }), 'utf8');
    if (!mode.cut) {
      response.writeHead(200, { 'content-type': 'application/json', 'content-length': body.length });
      return response.end(body);
    }
    // Headers that promise the whole body, half of it, then the connection dies.
    response.writeHead(200, { 'content-type': 'application/json', 'content-length': body.length });
    response.write(body.subarray(0, Math.floor(body.length / 2)), () => request.socket.destroy());
    return undefined;
  }

  count('other');
  return sendJson(response, 404, { error: 'docs-stub: no such route' });
});

function stop() {
  process.exit(0);
}

/** A loopback port nothing listens on: open one, note its number, close it. */
function findClosedPort(done) {
  const probe = http.createServer();
  probe.listen(0, '127.0.0.1', () => {
    const { port } = probe.address();
    probe.close(() => done(port));
  });
}

/** Through a temp file, so the test never reads half a number. */
function writeControl(name, value) {
  const target = path.join(controlDir, name);
  fs.writeFileSync(target + '.tmp', String(value) + '\n');
  fs.renameSync(target + '.tmp', target);
}

process.on('SIGTERM', stop);
process.on('SIGINT', stop);
server.on('error', (error) => {
  process.stderr.write(`docs-stub: ${error.message}\n`);
  process.exit(1);
});

setTimeout(stop, lifetimeSeconds * 1000);
setInterval(() => {
  if (fs.existsSync(path.join(controlDir, 'stop')) || !fs.existsSync(controlDir)) stop();
}, 250);

fs.mkdirSync(controlDir, { recursive: true });
findClosedPort((closedPort) => {
  server.listen(0, '127.0.0.1', () => {
    const { port } = server.address();
    writeControl('closed-port', closedPort);
    writeControl('port', port);
    process.stdout.write(`${port}\n`);
  });
});
