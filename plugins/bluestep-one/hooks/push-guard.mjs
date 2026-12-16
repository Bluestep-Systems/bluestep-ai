// PreToolUse on Bash and PowerShell. Component code reaches data only through its host (rule R-16), and
// gate 3c of /bluestep-one:build runs the direct-call scanner (tools/direct-gql.mjs) before the push. A
// push or a b6p build typed outside the skill skips that gate, so in a project this hook runs the same
// scanner on:
//   - a git push (`push`, `send-pack`, `http-push`, or an alias defined in the command with -c);
//   - `b6p component build` and `b6p component publish` (global flags anywhere; any other verb passes);
// aimed at a component repo: the session's folder, as moved by a `cd`, `Set-Location` or `pushd` earlier
// in the command, or git's `-C <path>`, `--git-dir` or `--work-tree`, inside a `components[].repo` folder
// (the deepest one when components nest); or a repo URL whose name
// (`.../component/<name>.git`) is a component's `name` or its repo folder's name. On a hit it denies with
// the scanner's message, the same as gate 3c. It scans the checkout, uncommitted edits included. A repo
// that is no component's (the workspace's own), a component with no local checkout, and a checkout with no
// `src` are left alone.
// The command is read as text, as one-tools' b6p-guard reads it: continued lines are joined, it is split on
// ; && || | & $( and new lines outside quotes, git and b6p count only where they are the program run (after
// shell words such as if, then, do, and after launchers such as npx, sudo, timeout, cmd /c, bash -c,
// pwsh -Command, Start-Process), and a quoted word with spaces after a launcher is checked again as a
// command, so a wrapped command is seen while a commit message or a grep that only mentions the words is
// not. Paths are read as the shell writes them (`~`, `$HOME`, `$env:TEMP`, `%TEMP%`, Git Bash's `/c/...`).
// It is a net against mistakes, not a wall. Does nothing outside a project (lib/config.mjs finds it).
// Inside one it fails closed: a config that cannot be read, a `components` that is not a list of entries
// with a `repo`, or a fault in this hook, refuses such a command and says why. Commands with neither
// `push` nor `component` leave at once.
import { existsSync } from "node:fs";
import { basename, dirname, isAbsolute, relative, resolve, sep } from "node:path";
import { cwdOf, expandPath, loadConfig, readInput } from "./lib/config.mjs";
import { checkDirect, message } from "../tools/direct-gql.mjs";

function deny(reason) {
  process.stdout.write(
    JSON.stringify({
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: reason,
      },
    })
  );
}

const CANDIDATE = /push|send-pack|\bcomponent\b/i;

// Strips the quotes, brackets and call operators a shell wraps around a word; a `$` that starts a
// variable stays.
const clean = (w) => w.replace(/^(?:\$\(|[("'{[&@])+|[)"'}\];,]+$/g, "");

// The command's segments, each as its words. Separators inside quotes are text, not separators; when a
// quote never closes (an apostrophe in a word), every separator counts, so nothing hides behind it.
function segments(text, quotes = true) {
  const joined = String(text).replace(/[`\\]\r?\n/g, " ");
  const out = [];
  const push = (part) => {
    // Quoted text stays one word.
    const words = (part.match(/"[^"]*"|'[^']*'|\S+/g) ?? []).map(clean).filter(Boolean);
    if (words.length) out.push(words);
  };
  let last = 0;
  let quote = null;
  for (let i = 0; i < joined.length; i++) {
    const ch = joined[i];
    if (quote) {
      if (ch === quote) quote = null;
      continue;
    }
    if (quotes && (ch === '"' || ch === "'")) {
      quote = ch;
      continue;
    }
    const two = joined.slice(i, i + 2);
    let size = 0;
    if (two === "&&" || two === "||" || two === "$(" || two === "\r\n") size = 2;
    else if (ch === "\n" || ch === ";" || ch === "|") size = 1;
    // A lone & with nothing before it in its segment is PowerShell's call operator, not a separator.
    else if (ch === "&" && joined.slice(last, i).trim() !== "") size = 1;
    if (!size) continue;
    push(joined.slice(last, i));
    last = i + size;
    i += size - 1;
  }
  if (quote) return segments(text, false);
  push(joined.slice(last));
  return out;
}

const isB6p = (w) => /(^|[\\/])b6p(-[\w-]+)?(\.exe|\.cmd|\.ps1)?$/i.test(w) || /b6p-cli/i.test(w);
const isGit = (w) => /(^|[\\/])git(\.exe)?$/i.test(w);
const PUSH_WORD = /^(push|send-pack|http-push)$/i;
const CD = /^(cd|pushd|push-location|set-location|sl|chdir)$/i;
const LAUNCHER = /^(npx|node|cmd|cmd\.exe|bash|sh|zsh|pwsh|powershell|iex|invoke-expression|start-process|call|exec|env|sudo|nohup|time|command|nice|timeout|xargs|stdbuf|ionice|watch)$/i;
const KEYWORD = /^(if|then|else|elif|do|while|until|!|\{|\(|time)$/i;
const isFlag = (w) => /^-/.test(w) || /^\/[a-z?]$/i.test(w);
const isUrl = (w) => /^(https?|ssh|git):\/\//i.test(w) || /^[\w.-]+@[\w.-]+:/.test(w);

// The index of the program the segment runs: the first word that is not a shell word, a launcher, a flag
// or an assignment. After a launcher, its own options and values (sudo -u me, timeout 60) are passed
// over up to the first git, b6p or cd. -1 when none.
function firstWord(words) {
  let launched = false;
  for (let i = 0; i < words.length; i++) {
    const w = words[i];
    if (isB6p(w) || isGit(w)) return i;
    if (launched && CD.test(w)) return i;
    if (LAUNCHER.test(w)) {
      launched = true;
      continue;
    }
    if (KEYWORD.test(w) || /^\w+=/.test(w) || /^env:\w+=/i.test(w) || isFlag(w) || launched) continue;
    return i;
  }
  return -1;
}

// PowerShell takes `\` as a folder separator on every system, Linux and macOS included.
let backslashIsSeparator = false;
const at = (dir, path) => {
  const expanded = expandPath(path);
  return resolve(dir, backslashIsSeparator && sep === "/" ? expanded.replace(/\\/g, "/") : expanded);
};

// What a command pushes or builds: `{ tool: "git" | "b6p", dir, url }`, read from `cwd`.
function targets(cwd, text, depth = 0) {
  const found = [];
  let dir = cwd;
  for (const words of segments(text)) {
    // A quoted word with spaces after a launcher may be the command it runs (cmd /c "...", bash -c '...').
    if (depth < 3) {
      for (let j = 1; j < words.length; j++) {
        if (/\s/.test(words[j]) && words.slice(0, j).some((w) => LAUNCHER.test(w))) found.push(...targets(dir, words[j], depth + 1));
      }
    }
    const start = firstWord(words);
    if (start < 0) continue;
    const program = words[start];
    if (CD.test(program)) {
      const path = words.slice(start + 1).find((w) => !isFlag(w));
      if (path) dir = at(dir, path);
      continue;
    }
    if (isGit(program)) {
      let gitDir = dir;
      let repoDir = null;
      let workTree = null;
      const aliases = new Map();
      let i = start + 1;
      while (i < words.length && words[i].startsWith("-")) {
        const w = words[i];
        const pair = /^--(git-dir|work-tree)=(.+)$/.exec(w);
        if (w === "-C" && i + 1 < words.length) {
          gitDir = at(gitDir, words[i + 1]);
          i += 2;
        } else if (pair || (/^--(git-dir|work-tree)$/.test(w) && i + 1 < words.length)) {
          const [key, value] = pair ? [pair[1], pair[2]] : [w.slice(2), words[i + 1]];
          if (key === "work-tree") workTree = at(gitDir, value);
          else repoDir = at(gitDir, value);
          i += pair ? 1 : 2;
        } else if ((w === "-c" || /^--(namespace|exec-path|config-env)$/.test(w)) && i + 1 < words.length) {
          const m = w === "-c" ? /^alias\.([^=]+)=(.*)$/i.exec(words[i + 1]) : null;
          if (m) aliases.set(m[1].toLowerCase(), m[2]);
          i += 2;
        } else i++;
      }
      // The work tree wins; else the folder holding --git-dir's .git; else -C's folder.
      if (workTree) gitDir = workTree;
      else if (repoDir) gitDir = basename(repoDir).toLowerCase() === ".git" ? dirname(repoDir) : repoDir;
      const sub = (words[i] ?? "").toLowerCase();
      const alias = aliases.get(sub);
      const isPush =
        PUSH_WORD.test(sub) ||
        (sub === "subtree" && PUSH_WORD.test(words[i + 1] ?? "")) ||
        (alias !== undefined && /\b(push|send-pack|http-push)\b/i.test(alias));
      if (isPush) found.push({ tool: "git", dir: gitDir, url: words.slice(i + 1).find(isUrl) });
    } else if (isB6p(program)) {
      // Start-Process -ArgumentList 'component','build' arrives as one word: split on commas and quotes too.
      const args = words.slice(start + 1).flatMap((w) => w.split(/[,'"\s]+/)).filter(Boolean);
      const c = args.findIndex((w) => /^component$/i.test(w));
      const verb = c < 0 ? undefined : args.slice(c + 1).find((w) => !isFlag(w));
      const help = args.some((w) => /^(-h|--help)$/i.test(w));
      if (verb && /^(build|publish)$/i.test(verb) && !help) found.push({ tool: "b6p", dir, url: args.find(isUrl) });
    }
  }
  return found;
}

const nameOfUrl = (url) => url.replace(/[\\/]+$/, "").replace(/\.git$/i, "").split(/[/:]/).pop().toLowerCase();
const inside = (parent, child) => {
  const rel = relative(parent, child);
  return rel === "" || (!rel.startsWith("..") && !isAbsolute(rel));
};

// The component a target is aimed at, or undefined. When components nest, the deepest folder wins.
function componentOf(root, components, target) {
  const byDir = components
    .filter((c) => inside(resolve(root, c.repo), target.dir))
    .sort((a, b) => resolve(root, b.repo).length - resolve(root, a.repo).length)[0];
  if (byDir) return byDir;
  if (!target.url) return undefined;
  const name = nameOfUrl(target.url);
  return components.find(
    (c) => String(c.name ?? "").toLowerCase() === name || basename(c.repo).toLowerCase() === name
  );
}

let root = null;
let text = "";
try {
  const input = readInput();
  text = String(input?.tool_input?.command ?? "");
  backslashIsSeparator = /powershell/i.test(String(input?.tool_name ?? ""));
  if (CANDIDATE.test(text)) {
    const cwd = resolve(cwdOf(input));
    const loaded = loadConfig(cwd);
    if (loaded.status !== "none") {
      root = loaded.root;
      const found = targets(cwd, text);
      const components = loaded.status === "ok" ? loaded.config.components : null;
      const shapeError =
        loaded.status === "error"
          ? loaded.error
          : !Array.isArray(components)
            ? "`components` is not a list"
            : components.some((c) => typeof c?.repo !== "string" || !c.repo)
              ? "a `components` entry has no `repo`"
              : null;
      if (found.length > 0 && shapeError) {
        deny(
          `.claude/bluestep-one.json cannot be read (${shapeError}), so this push or b6p component build/publish is refused: ` +
            "the hook cannot tell which repos are components. Fix the file first."
        );
      } else if (found.length > 0) {
        for (const target of found) {
          const component = componentOf(root, components, target);
          if (!component || !existsSync(resolve(root, component.repo))) continue;
          const result = checkDirect(root, component.repo);
          if (result.error || result.ok) continue;
          deny(message(result).join("\n"));
          break;
        }
      }
    }
  }
} catch (error) {
  if (root) deny(`push-guard.mjs failed (${error?.message ?? error}), so this command is refused. Fix the hook first.`);
}
process.exit(0);
