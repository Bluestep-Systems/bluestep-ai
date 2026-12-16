// PreToolUse on Bash and PowerShell. Component code reaches data only through its host (rule R-16), and
// gate 3c of /bluestep-one:build runs the direct-call scanner (tools/direct-gql.mjs) before the push. A
// push or a b6p build typed outside the skill skips that gate, so in a project this hook runs the same
// scanner on:
//   - a git push (`push`, `send-pack`, `http-push`, or an alias defined in the command with -c);
//   - `b6p component build` and `b6p component publish` (global flags anywhere; any other verb passes);
// aimed at a component repo: the session's folder, as moved by a `cd`, `Set-Location` or `pushd` earlier
// in the command, or git's `-C <path>`, inside a `components[].repo` folder; or a repo URL whose name
// (`.../component/<name>.git`) is a component's `name` or its repo folder's name. On a hit it denies with
// the scanner's message, the same as gate 3c. It scans the checkout, uncommitted edits included. A repo
// that is no component's (the workspace's own), a component with no local checkout, and a checkout with no
// `src` are left alone.
// The command is read as text, as one-tools' b6p-guard reads it: continued lines are joined, it is split on
// ; && || | & and new lines, git and b6p count only where they are the program run (after launchers such
// as npx, cmd /c, bash -c, pwsh -Command, Start-Process), and a quoted word with spaces is checked again as
// a command, so a wrapped command is seen while a commit message that only mentions the words is not. It is
// a net against mistakes, not a wall. Does nothing outside a project (lib/config.mjs finds it). Inside one
// it fails closed: a config that cannot be read, or a fault in this hook, refuses such a command and says
// why. Commands with neither `push` nor `component` leave at once.
import { existsSync } from "node:fs";
import { basename, isAbsolute, relative, resolve } from "node:path";
import { cwdOf, loadConfig, readInput } from "./lib/config.mjs";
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

// Strips the quotes, brackets and call operators a shell wraps around a word.
const clean = (w) => w.replace(/^[("'{[&@$]+|[)"'}\];,]+$/g, "");

// The command's segments, each as its words.
function segments(text) {
  const joined = String(text).replace(/[`\\]\r?\n/g, " ");
  const out = [];
  const re = /(\r?\n|;|&&|\|\||\||&)/g;
  let last = 0;
  const push = (part) => {
    // Quoted text stays one word when its quotes are both in this segment.
    const words = (part.match(/"[^"]*"|'[^']*'|\S+/g) ?? []).map(clean).filter(Boolean);
    if (words.length) out.push(words);
  };
  for (let m; (m = re.exec(joined)); ) {
    // A lone & with nothing before it in its segment is PowerShell's call operator, not a separator.
    if (m[0] === "&" && joined.slice(last, m.index).trim() === "") continue;
    push(joined.slice(last, m.index));
    last = m.index + m[0].length;
  }
  push(joined.slice(last));
  return out;
}

const isB6p = (w) => /(^|[\\/])b6p(-[\w-]+)?(\.exe|\.cmd|\.ps1)?$/i.test(w) || /b6p-cli/i.test(w);
const isGit = (w) => /(^|[\\/])git(\.exe)?$/i.test(w);
const PUSH_WORD = /^(push|send-pack|http-push)$/i;
const CD = /^(cd|pushd|push-location|set-location|sl|chdir)$/i;
const LAUNCHER = /^(npx|node|cmd|cmd\.exe|bash|sh|zsh|pwsh|powershell|iex|invoke-expression|start-process|call|exec|env|sudo|nohup|time|command)$/i;
const isFlag = (w) => /^-/.test(w) || /^\/[a-z?]$/i.test(w);
const isUrl = (w) => /^(https?|ssh|git):\/\//i.test(w) || /^[\w.-]+@[\w.-]+:/.test(w);

// The index of the first word that is not a launcher, a flag or an assignment; -1 when none.
function firstWord(words) {
  for (let i = 0; i < words.length; i++) {
    const w = words[i];
    if (isB6p(w) || isGit(w)) return i;
    if (LAUNCHER.test(w) || /^\w+=/.test(w) || /^env:\w+=/i.test(w) || isFlag(w)) continue;
    return i;
  }
  return -1;
}

// What a command pushes or builds: `{ tool: "git" | "b6p", dir, url }`, read from `cwd`.
function targets(cwd, text, depth = 0) {
  const found = [];
  let dir = cwd;
  for (const words of segments(text)) {
    // A quoted word with spaces may be a command a wrapper runs (cmd /c "...", bash -c '...').
    if (depth < 3) for (const w of words) if (/\s/.test(w)) found.push(...targets(dir, w, depth + 1));
    const at = firstWord(words);
    if (at < 0) continue;
    const program = words[at];
    if (CD.test(program)) {
      const path = words.slice(at + 1).find((w) => !isFlag(w));
      if (path) dir = resolve(dir, path);
      continue;
    }
    if (isGit(program)) {
      let gitDir = dir;
      const aliases = new Map();
      let i = at + 1;
      while (i < words.length && words[i].startsWith("-")) {
        const w = words[i];
        if (w === "-C" && i + 1 < words.length) {
          gitDir = resolve(gitDir, words[i + 1]);
          i += 2;
        } else if ((w === "-c" || /^--(git-dir|work-tree|namespace|exec-path|config-env)$/.test(w)) && i + 1 < words.length) {
          const m = w === "-c" ? /^alias\.([^=]+)=(.*)$/i.exec(words[i + 1]) : null;
          if (m) aliases.set(m[1].toLowerCase(), m[2]);
          i += 2;
        } else i++;
      }
      const sub = (words[i] ?? "").toLowerCase();
      const alias = aliases.get(sub);
      const isPush = PUSH_WORD.test(sub) || (alias !== undefined && /\b(push|send-pack|http-push)\b/i.test(alias));
      if (isPush) found.push({ tool: "git", dir: gitDir, url: words.slice(i + 1).find(isUrl) });
    } else if (isB6p(program)) {
      // Start-Process -ArgumentList 'component','build' arrives as one word: split on commas and quotes too.
      const args = words.slice(at + 1).flatMap((w) => w.split(/[,'"\s]+/)).filter(Boolean);
      const c = args.findIndex((w) => /^component$/i.test(w));
      const verb = c < 0 ? undefined : args.slice(c + 1).find((w) => !isFlag(w));
      if (verb && /^(build|publish)$/i.test(verb)) found.push({ tool: "b6p", dir, url: args.find(isUrl) });
    }
  }
  return found;
}

const nameOfUrl = (url) => url.replace(/[\\/]+$/, "").replace(/\.git$/i, "").split(/[/:]/).pop().toLowerCase();
const inside = (parent, child) => {
  const rel = relative(parent, child);
  return rel === "" || (!rel.startsWith("..") && !isAbsolute(rel));
};

// The component a target is aimed at, or undefined.
function componentOf(root, components, target) {
  const byDir = components.find((c) => typeof c?.repo === "string" && c.repo && inside(resolve(root, c.repo), target.dir));
  if (byDir) return byDir;
  if (!target.url) return undefined;
  const name = nameOfUrl(target.url);
  return components.find(
    (c) => typeof c?.repo === "string" && c.repo && (String(c?.name ?? "").toLowerCase() === name || basename(c.repo).toLowerCase() === name)
  );
}

let root = null;
let text = "";
try {
  const input = readInput();
  text = String(input?.tool_input?.command ?? "");
  if (CANDIDATE.test(text)) {
    const cwd = resolve(cwdOf(input));
    const loaded = loadConfig(cwd);
    if (loaded.status !== "none") {
      root = loaded.root;
      const found = targets(cwd, text);
      if (found.length > 0 && loaded.status === "error") {
        deny(
          `.claude/bluestep-one.json cannot be read (${loaded.error}), so this push or b6p component build/publish is refused: ` +
            "the hook cannot tell which repos are components. Fix the file first."
        );
      } else if (found.length > 0) {
        const components = Array.isArray(loaded.config.components) ? loaded.config.components : [];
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
