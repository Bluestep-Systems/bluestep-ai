import { test } from "node:test";
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, dirname } from "node:path";
import { fileURLToPath } from "node:url";

const HOOK = join(dirname(fileURLToPath(import.meta.url)), "..", "push-guard.mjs");

const CONFIG = { components: [{ id: "900___1", name: "Task Board", repo: "task-board" }, { id: "900___2", name: "clean-one", repo: "repos/clean-one" }] };
const HIT = 'export const q = "query { formRows { id } }";\n';
const CLEAN = "export const x = 1;\n";

function write(root, file, text) {
  mkdirSync(dirname(join(root, file)), { recursive: true });
  writeFileSync(join(root, file), text);
}

// A project: task-board holds a direct call, repos/clean-one does not, and the workspace's own repo
// (site/) holds one but is no component.
function withProject(fn, { config = CONFIG, raw } = {}) {
  const dir = mkdtempSync(join(tmpdir(), "push-guard-"));
  try {
    mkdirSync(join(dir, ".claude"));
    writeFileSync(join(dir, ".claude", "bluestep-one.json"), raw ?? JSON.stringify(config));
    write(dir, "task-board/src/data/entries.ts", HIT);
    write(dir, "repos/clean-one/src/Component.tsx", CLEAN);
    write(dir, "site/src/legacy.ts", HIT);
    fn(dir);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

function run(cwd, command, tool = "Bash") {
  const r = spawnSync(process.execPath, [HOOK], {
    input: JSON.stringify({ cwd, tool_name: tool, tool_input: { command } }),
    encoding: "utf8",
    env: { ...process.env, CLAUDE_PROJECT_DIR: "" },
  });
  assert.equal(r.status, 0, r.stderr);
  return r.stdout ? JSON.parse(r.stdout).hookSpecificOutput : null;
}

const denied = (out) => out?.permissionDecision === "deny";

test("a push or a b6p build or publish from a component repo with a direct call is denied with the scanner's message", () => {
  withProject((dir) => {
    const cwd = join(dir, "task-board");
    const out = run(cwd, "git push origin draft");
    assert.equal(out.permissionDecision, "deny");
    assert.match(out.permissionDecisionReason, /^Stopped: task-board sends its own GraphQL\./);
    assert.match(out.permissionDecisionReason, /src\/data\/entries\.ts:1\s+document\s+formRows/);
    assert.doesNotMatch(out.permissionDecisionReason, /use \/gql/i);
    assert.ok(denied(run(cwd, "b6p component build")));
    assert.ok(denied(run(cwd, "b6p --json component publish --yes", "PowerShell")));
    // From a subfolder of the repo too.
    assert.ok(denied(run(join(cwd, "src"), "git push")));
  });
});

test("a clean component repo, another b6p verb and a non-component repo pass", () => {
  withProject((dir) => {
    assert.equal(run(join(dir, "repos", "clean-one"), "git push origin draft"), null);
    assert.equal(run(join(dir, "task-board"), "b6p component status"), null);
    assert.equal(run(join(dir, "task-board"), "git status"), null);
    assert.equal(run(join(dir, "site"), "git push"), null);
    assert.equal(run(dir, "git push"), null);
  });
});

test("a command that only mentions the words passes", () => {
  withProject((dir) => {
    const cwd = join(dir, "task-board");
    assert.equal(run(cwd, 'git commit -m "push the component build after the fix"'), null);
    assert.equal(run(cwd, 'gh pr create --body "run b6p component publish, then git push"'), null);
    assert.equal(run(cwd, "echo component build"), null);
  });
});

test("wrappers are seen through", () => {
  withProject((dir) => {
    assert.ok(denied(run(dir, 'cmd /c "cd task-board && git push"')));
    assert.ok(denied(run(dir, "bash -c 'git -C task-board push'")));
    assert.ok(denied(run(dir, 'pwsh -Command "Set-Location task-board; b6p component publish"', "PowerShell")));
    assert.ok(denied(run(join(dir, "task-board"), "npx @bluestep-systems/b6p-cli component build")));
    assert.ok(denied(run(join(dir, "task-board"), "Start-Process b6p -ArgumentList 'component','build'", "PowerShell")));
    assert.ok(denied(run(join(dir, "task-board"), "git -c alias.up=push up")));
  });
});

test("-C and cd paths pick the repo, wherever the session is", () => {
  withProject((dir) => {
    assert.ok(denied(run(dir, "git -C task-board push origin draft")));
    assert.ok(denied(run(dir, `git -C "${join(dir, "task-board")}" push`)));
    assert.ok(denied(run(dir, "cd task-board && git push")));
    assert.ok(denied(run(join(dir, "site"), "Set-Location ../task-board; b6p component build", "PowerShell")));
    assert.equal(run(join(dir, "task-board"), "cd ../repos/clean-one && git push"), null);
    assert.equal(run(dir, "git -C site push"), null);
  });
});

test("a repo URL names the component, by its name or its repo folder", () => {
  withProject((dir) => {
    assert.ok(denied(run(dir, "git push https://git.example.test/git/component/task-board.git draft")));
    assert.ok(denied(run(dir, "b6p component build https://one.example.test/git/component/Task-Board.git")));
    assert.equal(run(dir, "git push https://git.example.test/git/component/clean-one.git draft"), null);
    // A component with no local checkout, or one the project does not list: nothing to scan.
    assert.equal(run(dir, "b6p component build https://one.example.test/git/component/elsewhere.git"), null);
  });
  withProject(
    (dir) => {
      assert.equal(run(dir, "git push https://git.example.test/git/component/gone.git draft"), null);
    },
    { config: { components: [{ id: "900___3", name: "gone", repo: "gone" }] } }
  );
});

test("a call with a Direct calls row passes", () => {
  withProject((dir) => {
    write(
      dir,
      "task-board/README.md",
      "# task-board\n\n## Direct calls\n\n| File | Call | Why | Ask | Date |\n| --- | --- | --- | --- | --- |\n| src/data/entries.ts | formRows | waits on a host gap | ASK-1 | 2026-12-15 |\n"
    );
    assert.equal(run(join(dir, "task-board"), "git push"), null);
  });
});

test("outside a project the hook does nothing", () => {
  const dir = mkdtempSync(join(tmpdir(), "push-guard-none-"));
  try {
    write(dir, "task-board/src/a.ts", HIT);
    assert.equal(run(join(dir, "task-board"), "git push"), null);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});

test("a config that cannot be read refuses a push or a build, and lets other commands pass", () => {
  withProject(
    (dir) => {
      const out = run(join(dir, "task-board"), "git push");
      assert.equal(out.permissionDecision, "deny");
      assert.match(out.permissionDecisionReason, /cannot be read/);
      assert.equal(run(join(dir, "task-board"), "git status"), null);
      assert.equal(run(join(dir, "task-board"), "b6p component status"), null);
    },
    { raw: "{ not json" }
  );
});

// Git Bash writes C:\Users\... as /c/Users/...
const bashPath = (p) => p.replace(/^([A-Za-z]):[\\/]/, (_, d) => `/${d.toLowerCase()}/`).replace(/\\/g, "/");

test("Git Bash /c/... paths pick the repo", { skip: process.platform !== "win32" && "Git Bash paths are Windows only" }, () => {
  withProject((dir) => {
    assert.ok(denied(run(dir, `cd ${bashPath(join(dir, "task-board"))} && git push`)));
    assert.ok(denied(run(dir, `git -C ${bashPath(join(dir, "task-board"))} push`)));
    assert.ok(denied(run(bashPath(join(dir, "task-board")), "git push")));
  });
});

function runWith(vars, cwd, command, tool = "Bash") {
  const r = spawnSync(process.execPath, [HOOK], {
    input: JSON.stringify({ cwd, tool_name: tool, tool_input: { command } }),
    encoding: "utf8",
    env: { ...process.env, CLAUDE_PROJECT_DIR: "", ...vars },
  });
  return r.stdout ? JSON.parse(r.stdout).hookSpecificOutput : null;
}

test("variables in a path are expanded", () => {
  withProject((dir) => {
    assert.ok(denied(runWith({ PG_WS: dir }, dir, "cd $PG_WS/task-board && git push")));
    assert.ok(denied(runWith({ PG_WS: dir }, dir, "Set-Location $env:PG_WS\\task-board; git push", "PowerShell")));
    // cmd's %X% and its \ separator are Windows only.
    if (process.platform === "win32") assert.ok(denied(runWith({ PG_WS: dir }, dir, "cd %PG_WS%\\task-board && git push")));
  });
});

test("--git-dir and --work-tree pick the repo", () => {
  withProject((dir) => {
    assert.ok(denied(run(dir, "git --git-dir=task-board/.git push")));
    assert.ok(denied(run(dir, "git --git-dir task-board/.git --work-tree task-board push")));
    assert.equal(run(dir, "git --git-dir=repos/clean-one/.git push"), null);
  });
});

test("shell words, launchers with options and command substitution are seen through", () => {
  withProject((dir) => {
    assert.ok(denied(run(dir, "cd task-board && if true; then git push; fi")));
    assert.ok(denied(run(dir, "cd task-board; for r in origin; do git push $r; done")));
    assert.ok(denied(run(dir, "cd task-board && timeout 60 git push")));
    assert.ok(denied(run(dir, "sudo -u me git -C task-board push")));
    assert.ok(denied(run(dir, "echo $(cd task-board && git push)")));
    assert.ok(denied(run(dir, "git -C task-board subtree push --prefix src origin draft")));
  });
});

test("an apostrophe that opens no quote hides nothing", () => {
  withProject((dir) => {
    assert.ok(denied(run(dir, "echo it's done; git -C task-board push")));
  });
});

test("text inside quotes, a grep and --help are not commands", () => {
  withProject((dir) => {
    const cwd = join(dir, "task-board");
    assert.equal(run(cwd, 'grep -rn "git push" .'), null);
    assert.equal(run(cwd, "git commit -m 'wip && git push later'"), null);
    assert.equal(run(cwd, "b6p component build --help"), null);
  });
});

test("when components nest, the deepest repo is the one checked", () => {
  withProject(
    (dir) => {
      write(dir, "outer/src/a.ts", CLEAN);
      write(dir, "outer/inner/src/a.ts", HIT);
      assert.ok(denied(run(dir, "cd outer/inner && git push")));
      assert.equal(run(dir, "cd outer && git push"), null);
    },
    { config: { components: [{ id: "900___4", name: "outer", repo: "outer" }, { id: "900___5", name: "inner", repo: "outer/inner" }] } }
  );
});

test("a config of the wrong shape refuses a push like an unreadable one", () => {
  for (const config of [{}, { component: CONFIG.components }, { components: [{ id: "900___1", name: "Task Board" }] }]) {
    withProject(
      (dir) => {
        const out = run(join(dir, "task-board"), "git push");
        assert.equal(out?.permissionDecision, "deny", JSON.stringify(config));
        assert.match(out.permissionDecisionReason, /cannot be read/);
        assert.equal(run(join(dir, "task-board"), "git status"), null);
      },
      { config }
    );
  }
});
