// Needs js-yaml: npm ci --ignore-scripts --prefix .github/scripts
// This file is the same in bluestep-ai and bluestep-ai-internal: change both copies.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const SCRIPT = fileURLToPath(new URL('./check-frontmatter.cjs', import.meta.url));

/** Runs the check over a scratch repo that holds these files. */
function check(files) {
  const root = mkdtempSync(path.join(tmpdir(), 'check-frontmatter-'));
  try {
    for (const [name, text] of Object.entries(files)) {
      const file = path.join(root, name);
      mkdirSync(path.dirname(file), { recursive: true });
      writeFileSync(file, text);
    }
    const run = spawnSync(process.execPath, [SCRIPT, root], { encoding: 'utf8' });
    return { status: run.status, out: run.stdout + run.stderr };
  } finally {
    rmSync(root, { recursive: true, force: true });
  }
}

const SKILL = 'plugins/p/skills/my-skill/SKILL.md';
const AGENT = 'plugins/p/agents/a.md';
const md = (...fields) => `---\n${fields.join('\n')}\n---\n\n# Body\n`;
const skill = (description, name = 'my-skill') => md(`name: ${name}`, `description: ${description}`);

const passes = {
  'a valid skill, agent and command': { [SKILL]: skill('Does x.'), [AGENT]: md('name: a', 'description: Does y.'), 'plugins/p/commands/c.md': '# No settings\n' },
  'a description of 1,024 characters': { [SKILL]: skill('a'.repeat(1024)) },
  'characters, not UTF-16 units': { [SKILL]: skill('😀'.repeat(1024)) },
  'a long agent description: the limit is for skills': { [AGENT]: md('name: a', `description: ${'a'.repeat(3000)}`) },
  'an agent named unlike its file': { [AGENT]: md('name: other', 'description: Does y.') },
  'a plugin that is one skill': { 'plugins/p/SKILL.md': skill('Does x.', 'p') },
  'CRLF line endings': { [SKILL]: skill('Does x.').replaceAll('\n', '\r\n') },
};
for (const [name, files] of Object.entries(passes)) {
  test(`passes: ${name}`, () => {
    const { status, out } = check(files);
    assert.equal(status, 0, out);
  });
}

const fails = {
  'YAML that does not parse': [{ [SKILL]: skill('Does x: and y') }, /not valid YAML/],
  'a name that is not the folder': [{ [SKILL]: skill('Does x.', 'other') }, /"name" is "other", but its folder is "my-skill"/],
  'a name that differs in case': [{ [SKILL]: skill('Does x.', 'My-Skill') }, /but its folder is/],
  'no name in a skill': [{ [SKILL]: md('description: Does x.') }, /has no "name"/],
  'a name that is a number': [{ [SKILL]: skill('Does x.', '123') }, /has no "name" text/],
  'a description of 1,025 characters': [{ [SKILL]: skill('a'.repeat(1025)) }, /is 1025 characters; the limit is 1024/],
  'a repo skill under .claude': [{ '.claude/skills/s/SKILL.md': skill('Does x.', 'other') }, /its folder is "s"/],
  'no description': [{ [SKILL]: md('name: my-skill') }, /has no "description"/],
  'an agent with no name': [{ [AGENT]: md('description: Does y.') }, /agent frontmatter has no "name"/],
  'three hyphens inside the block': [{ [SKILL]: skill('Does x --- and y.') }, /holds "---"/],
  'no frontmatter': [{ [SKILL]: '# Body\n' }, /no frontmatter block/],
  'nothing to check': [{ 'README.md': 'x' }, /no agent, skill or command files/],
};
for (const [name, [files, message]] of Object.entries(fails)) {
  test(`fails: ${name}`, () => {
    const { status, out } = check(files);
    assert.equal(status, 1, out);
    assert.match(out, message);
  });
}

test('text from a file cannot start a workflow command', () => {
  const { status, out } = check({ [SKILL]: skill('!a%0A::warning::INJECTED%0Ax hi') });
  assert.equal(status, 1, out);
  assert.match(out, /INJECTED/);
  assert.doesNotMatch(out, /^::warning/m);
});
