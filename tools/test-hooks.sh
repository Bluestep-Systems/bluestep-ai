#!/bin/bash
# Test the guardrail hooks of every plugin under plugins/ (bluestep-tools and phi-guard), the
# phi-guard git hooks /b6p-setup copies into projects, and the generated Cursor wrappers.
# Uses python to build the JSON so backslash payloads survive the shell.
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
H="$ROOT/plugins/bluestep-tools/hooks"   # block-generated-files, tab-guard, token-guard, canary
PG="$ROOT/plugins/phi-guard/hooks"       # phi-guard and its detector
PCA="$ROOT/plugins/bluestep-tools/skills/b6p-setup/assets/phi-guard"   # the project copy
pass=0; fail=0

# python3 on Linux/WSL, python on Windows Git Bash — the harness must run in both.
PY=$(command -v python3 || command -v python) || { echo "test-hooks: need python3 or python to build test payloads" >&2; exit 1; }
j() { "$PY" -c 'import json,sys; print(json.dumps({"tool_input":{sys.argv[1]:sys.argv[2]}}))' "$1" "$2"; }

t() { # name script key value expected_exit
  local out rc
  out=$(j "$3" "$4" | bash "$H/$2" 2>&1); rc=$?
  if [ "$rc" = "$5" ]; then
    echo "  PASS  $1"; pass=$((pass+1))
  else
    echo "  FAIL  $1 — expected exit $5, got $rc"; echo "        ${out:0:100}"; fail=$((fail+1))
  fi
}

echo "=== block-generated-files.sh ==="
t "blocks declarations/ (forward slashes)" block-generated-files.sh file_path '/x/U129161/Comp/declarations/index.d.ts' 2
t "blocks declarations\\ (BACKSLASHES - 97% of real input)" block-generated-files.sh file_path 'C:\Users\f\code\news-and-ads\U141260\Get News\declarations\index.d.ts' 2
t "blocks UNC wsl path with backslashes" block-generated-files.sh file_path '\\wsl.localhost\ubuntu\home\f\Proj\U129161\C\declarations\index.d.ts' 2
t "blocks B.d.ts" block-generated-files.sh file_path 'C:\x\B.d.ts' 2
t "blocks scriptlibrary.d.ts" block-generated-files.sh file_path '/x/scriptlibrary.d.ts' 2
t "blocks Globals.d.ts" block-generated-files.sh file_path '/x/Globals.d.ts' 2
t "blocks declarations/ relative to the workspace root" block-generated-files.sh file_path 'declarations/index.d.ts' 2
t "blocks declarations/ via target_file (Cursor key)" block-generated-files.sh target_file 'src/declarations/Foo.d.ts' 2
t "blocks declarations/ via relative_workspace_path (Cursor key)" block-generated-files.sh relative_workspace_path 'declarations/Foo.d.ts' 2
t "allows app.ts (backslashes)" block-generated-files.sh file_path 'C:\x\U129161\Comp\draft\scripts\app.ts' 0
t "allows README" block-generated-files.sh file_path '/x/draft/README.md' 0
t "allows a path with 'declarations' as a filename part" block-generated-files.sh file_path '/x/draft/scripts/declarations-helper.ts' 0
t "blocks the build manifest .b6p-build.json (backslashes)" block-generated-files.sh file_path 'C:\x\U129161\Comp\draft\.build\.b6p-build.json' 2
t "blocks a file inside draft/.git (backslashes)" block-generated-files.sh file_path 'C:\x\U129161\Comp\draft\.git\config' 2
t "blocks draft/.git relative to the component folder" block-generated-files.sh file_path 'draft/.git/info/exclude' 2
t "allows the project's own .git (hooks)" block-generated-files.sh file_path 'C:\x\proj\.git\hooks\pre-commit' 0
t "allows a .gitignore in draft/" block-generated-files.sh file_path '/x/U129161/Comp/draft/.gitignore' 0

echo "=== fail closed ==="
out=$(printf '%s' 'not json at all' | bash "$H/block-generated-files.sh" 2>&1); rc=$?
if [ "$rc" = 2 ]; then echo "  PASS  unparseable input blocks"; pass=$((pass+1));
else echo "  FAIL  unparseable input gave exit $rc"; fail=$((fail+1)); fi
out=$(printf '%s' '{"tool_name":"Write","tool_input":{"file_path":"src/app.ts"' | bash "$H/block-generated-files.sh" 2>&1); rc=$?
if [ "$rc" = 2 ]; then echo "  PASS  truncated JSON that still contains \"tool_input\" blocks"; pass=$((pass+1));
else echo "  FAIL  truncated JSON gave exit $rc"; fail=$((fail+1)); fi
out=$(printf '%s' '{"tool_name":"Write","tool_input":"not an object"}' | bash "$H/block-generated-files.sh" 2>&1); rc=$?
if [ "$rc" = 2 ]; then echo "  PASS  tool_input that is not an object blocks"; pass=$((pass+1));
else echo "  FAIL  non-object tool_input gave exit $rc"; fail=$((fail+1)); fi

# no parser on PATH: keep bash reachable by absolute path, empty the rest
BASH_BIN=$(command -v bash)
TMPD=$(mktemp -d)
out=$(j file_path '/x/U1/C/declarations/index.d.ts' | env -i PATH="$TMPD" "$BASH_BIN" "$H/block-generated-files.sh" 2>&1); rc=$?
if [ "$rc" = 2 ]; then
  echo "  PASS  no parser on PATH blocks (exit 2)"; pass=$((pass+1))
  echo "        ${out:0:95}..."
else
  echo "  FAIL  no parser gave exit $rc (want 2)"; echo "        ${out:0:120}"; fail=$((fail+1))
fi
rmdir "$TMPD" 2>/dev/null

# Windows Store aliases (#243): python3/python are on PATH but only print "Python was not found"
# and exit non-zero. Detection must skip them and land on the working node, not pick a dead one.
# The stubs go in front of the real tool folder rather than into an `env -i` PATH of symlinks:
# Git Bash copies on `ln -s`, and a copied cat.exe cannot find msys-2.0.dll.
TOOLD=$(dirname "$BASH_BIN")
NODE_BIN=$(command -v node)
STUBD=$(mktemp -d)
for s in jq python3 python; do printf '#!/bin/sh\necho "Python was not found" >&2\nexit 9\n' > "$STUBD/$s"; chmod +x "$STUBD/$s"; done
# The no-node cases need a tool folder without node. Git Bash's /usr/bin has none; on Linux,
# where /usr/bin may hold node, a folder with a symlinked cat (the one tool the hook needs) does.
NONODE="$TOOLD"
if [ -x "$TOOLD/node" ] || [ -x "$TOOLD/node.exe" ]; then
  NONODE=$(mktemp -d); ln -s "$(command -v cat)" "$NONODE/cat"
fi
if [ -x "$NONODE/node" ] || [ -x "$NONODE/node.exe" ]; then
  echo "  SKIP  only dead aliases, no node (could not build a folder without node)"
else
  out=$(printf '{"hook_event_name":"SessionStart","source":"startup"}' | PATH="$STUBD:$NONODE" "$BASH_BIN" "$H/canary.sh" 2>&1); rc=$?
  if [ "$rc" = 1 ]; then echo "  PASS  only dead aliases, no node: canary reports no working parser (exit 1)"; pass=$((pass+1));
  else echo "  FAIL  only dead aliases, no node: canary gave exit $rc (want 1): ${out:0:100}"; fail=$((fail+1)); fi
  out=$(j file_path 'C:\x\draft\app.ts' | PATH="$STUBD:$NONODE" "$BASH_BIN" "$H/block-generated-files.sh" 2>&1); rc=$?
  if [ "$rc" = 2 ] && [[ "$out" == *"App execution aliases"* ]]; then echo "  PASS  only dead aliases, no node: blocks and names the alias workaround"; pass=$((pass+1));
  else echo "  FAIL  only dead aliases, no node: expected the no-parser block, got $rc: ${out:0:100}"; fail=$((fail+1)); fi
fi
if [ -n "$NODE_BIN" ]; then
  SP="$STUBD:$TOOLD:$(dirname "$NODE_BIN")"
  out=$(j file_path 'C:\x\U1\C\declarations\index.d.ts' | PATH="$SP" "$BASH_BIN" "$H/block-generated-files.sh" 2>&1); rc=$?
  if [ "$rc" = 2 ] && [[ "$out" == *declarations* ]]; then echo "  PASS  dead aliases + node: falls through to node, still blocks declarations"; pass=$((pass+1));
  else echo "  FAIL  dead aliases + node: expected the declarations block (exit 2), got $rc: ${out:0:100}"; fail=$((fail+1)); fi
  out=$(j file_path 'C:\x\draft\app.ts' | PATH="$SP" "$BASH_BIN" "$H/block-generated-files.sh" 2>&1); rc=$?
  if [ "$rc" = 0 ]; then echo "  PASS  dead aliases + node: app.ts allowed via node"; pass=$((pass+1));
  else echo "  FAIL  dead aliases + node: app.ts gave exit $rc: ${out:0:100}"; fail=$((fail+1)); fi
  out=$(printf '{"hook_event_name":"SessionStart","source":"startup"}' | PATH="$SP" "$BASH_BIN" "$H/canary.sh" 2>&1); rc=$?
  if [ "$rc" = 0 ] && [ -z "$out" ]; then echo "  PASS  dead aliases + node: canary finds node, silent"; pass=$((pass+1));
  else echo "  FAIL  dead aliases + node: canary gave exit $rc: ${out:0:100}"; fail=$((fail+1)); fi
else
  echo "  SKIP  dead aliases + node (no node on PATH)"
fi
[ "$NONODE" != "$TOOLD" ] && rm -rf "$NONODE"
rm -rf "$STUBD"

echo "=== tab-guard.sh ==="
# Payloads as Claude Code sends them: javascript_tool's text, or browser_batch actions.
js() { "$PY" -c 'import json,sys; print(json.dumps({"tool_name":"mcp__Claude_Browser__javascript_tool","tool_input":{"text":sys.argv[1]}}))' "$1"; }
batch() { "$PY" -c 'import json,sys; print(json.dumps({"tool_name":"mcp__claude-in-chrome__browser_batch","tool_input":{"actions":[{"name":"navigate","input":{"url":"https://x"}},{"name":"javascript_tool","input":{"text":sys.argv[1]}}]}}))' "$1"; }
tg() { # name expected(ask|go) payload
  local out rc got
  out=$(printf '%s' "$3" | bash "$H/tab-guard.sh" 2>&1); rc=$?
  if [ "$rc" = 0 ] && [[ "$out" == *'"permissionDecision":"ask"'* ]]; then got=ask
  elif [ "$rc" = 0 ] && [ -z "$out" ]; then got=go
  else got="exit $rc: ${out:0:60}"; fi
  if [ "$got" = "$2" ]; then echo "  PASS  $1"; pass=$((pass+1)); else echo "  FAIL  $1 — expected $2, got $got"; fail=$((fail+1)); fi
}
tg "read query goes on" go "$(js 'const query = `{ user { id super } }`; await fetch("/gql")')"
tg "remoteObject read goes on" go "$(js 'const query = `{ remoteObject(id: "1") { ... on RelateQuery { unitKey } } }`;')"
tg "MutationObserver goes on" go "$(js 'new MutationObserver(() => {}); const mutations = [];')"
tg "mutation { ... } asks" ask "$(js 'const query = `mutation { updateRelateQuery(id: "1") { id } }`;')"
tg "named mutation with variables asks" ask "$(js 'const query = `mutation Fix($id: ID!) { updateRelateQuery(id: $id) { id } }`;')"
tg "mutation over a newline asks" ask "$(js "$(printf 'const query = `mutation\n{\n  createUnit { id }\n}`;')")"
tg "mutation inside browser_batch asks" ask "$(batch 'const q = "mutation { createRecord { id } }";')"
tg "read inside browser_batch goes on" go "$(batch 'const q = "{ user { id } }";')"
out=$(printf '%s' 'not json' | bash "$H/tab-guard.sh" 2>&1); rc=$?
if [ "$rc" = 2 ]; then echo "  PASS  unparseable input blocks"; pass=$((pass+1));
else echo "  FAIL  unparseable input gave exit $rc"; fail=$((fail+1)); fi
# bluestep-one's Proceed ticket: a fresh file named by this call's tool_use_id stops the second
# ask. The old one-tools folder name still counts for one release cycle, so both are pinned.
# Each case points every temp variable at its own folder, so the machine's tickets never count.
jsid() { "$PY" -c 'import json,sys; print(json.dumps({"tool_name":"mcp__Claude_Browser__javascript_tool","tool_input":{"text":sys.argv[1]},"tool_use_id":sys.argv[2]}))' "$1" "$2"; }
TT=$(mktemp -d); mkdir -p "$TT/one-tools-tab-guard" "$TT/bluestep-one-tab-guard"
tgt() { local saved_tmpdir="$TMPDIR" saved_temp="$TEMP" saved_tmp="$TMP"; export TMPDIR="$TT" TEMP="$TT" TMP="$TT"; tg "$@"; export TMPDIR="$saved_tmpdir" TEMP="$saved_temp" TMP="$saved_tmp"; }
SAVE='const q = "mutation { createRecord { id } }";'
: > "$TT/one-tools-tab-guard/toolu_ok"
tgt "a fresh one-tools ticket for this call goes on" go "$(jsid "$SAVE" toolu_ok)"
tgt "a ticket for another call asks" ask "$(jsid "$SAVE" toolu_other)"
: > "$TT/one-tools-tab-guard/toolu_old"; touch -d '10 minutes ago' "$TT/one-tools-tab-guard/toolu_old" 2>/dev/null || touch -t "$(date -v-10M +%Y%m%d%H%M.%S)" "$TT/one-tools-tab-guard/toolu_old"
tgt "a stale ticket asks" ask "$(jsid "$SAVE" toolu_old)"
tgt "a tool_use_id written inside the script is not the call's" ask "$(jsid "$SAVE"' x = {"tool_use_id":"toolu_ok"};' toolu_none)"
: > "$TT/x"
tgt "an id that would leave the ticket folder is not read" ask "$(jsid "$SAVE" ../x)"
: > "$TT/bluestep-one-tab-guard/toolu_new"
tgt "a fresh bluestep-one ticket for this call goes on" go "$(jsid "$SAVE" toolu_new)"
tgt "a bluestep-one ticket for another call asks" ask "$(jsid "$SAVE" toolu_other2)"
: > "$TT/bluestep-one-tab-guard/toolu_newold"; touch -d '10 minutes ago' "$TT/bluestep-one-tab-guard/toolu_newold" 2>/dev/null || touch -t "$(date -v-10M +%Y%m%d%H%M.%S)" "$TT/bluestep-one-tab-guard/toolu_newold"
tgt "a stale bluestep-one ticket asks" ask "$(jsid "$SAVE" toolu_newold)"
rm -rf "$TT"

echo "=== token-guard.sh ==="
# Shell commands as Claude Code sends them (Bash and PowerShell carry "command"). Blocked: the
# ordinary spellings of anything that prints a credential into the transcript, whatever the
# quoting. Allowed: everything else, including the check an agent should run instead. The hook is
# accident prevention: aliases, runtime assembly and scripts written to disk are out of scope and
# not tested here.
tk() { # name expected_exit command
  t "$1" token-guard.sh command "$3" "$2"
}
tp() { # name expected_exit command — as the PowerShell tool sends it
  local out rc
  out=$("$PY" -c 'import json,sys; print(json.dumps({"tool_name":"PowerShell","tool_input":{"command":sys.argv[1]}}))' "$3" | bash "$H/token-guard.sh" 2>&1); rc=$?
  if [ "$rc" = "$2" ]; then echo "  PASS  $1"; pass=$((pass+1));
  else echo "  FAIL  $1 — expected exit $2, got $rc"; echo "        ${out:0:100}"; fail=$((fail+1)); fi
}
tk "b6p auth mcp-headers blocks" 2 'b6p auth mcp-headers'
tk "with --url blocks" 2 'b6p auth mcp-headers --url https://gateway.bluestep.net/mcp'
tk "a root flag before auth blocks" 2 'b6p --json auth mcp-headers'
tk "a flag between auth and the subcommand blocks" 2 'b6p auth --verbose mcp-headers'
tk "double-quoted words block" 2 'b6p "auth" "mcp-headers" --url https://gateway.bluestep.net/mcp'
tk "an empty quote inside a word blocks" 2 "b6p a''uth mcp-headers"
tk "a backslash inside a word blocks" 2 'b6p au\th mcp-head\ers'
tk "piped into something blocks" 2 'b6p auth mcp-headers | cat'
tk "inside a compound command blocks" 2 'cd /tmp && b6p auth mcp-headers; echo done'
tk "inside \$( ) in double quotes blocks" 2 'echo "token: $(b6p auth mcp-headers)"'
tk "inside backticks blocks" 2 'x=`b6p auth mcp-headers`'
tk "bash -c with quoted words blocks" 2 "bash -c 'b6p \"auth\" mcp-headers'"
tk "sh -lc blocks" 2 "sh -lc \"b6p auth 'git-credential' get\""
tk "pwsh -Command from bash blocks" 2 'pwsh -Command "b6p auth mcp-headers"'
tk "cmd /c blocks" 2 'cmd /c "b6p auth mcp-headers"'
tk "eval blocks" 2 'eval "b6p auth mcp-headers"'
tk "npx b6p-cli blocks" 2 'npx @bluestep-systems/b6p-cli auth mcp-headers'
tk "a full path to b6p blocks" 2 '/usr/local/bin/b6p auth mcp-headers'
tk "git-credential get blocks" 2 'printf "protocol=https\nhost=gateway.bluestep.net\n" | b6p auth git-credential get'
tk "b6p auth token rotate blocks (prints the new token)" 2 'b6p auth token rotate --tokenid example'
tk "b6p auth token create blocks (prints the new token)" 2 'b6p --json auth token create --name laptop'
tk "git credential fill blocks" 2 'printf "protocol=https\nhost=gateway.bluestep.net\n\n" | git credential fill'
tk "git -c ... credential fill blocks" 2 'git -c credential.helper= credential fill'
tk "a credential helper's get blocks" 2 'git credential-manager get'
tk "printenv B6PT_TOKEN blocks" 2 'printenv B6PT_TOKEN'
tk "env alone blocks" 2 'env'
tk "env piped to grep blocks" 2 'env | grep -i b6p'
tk "echo \$B6PT_TOKEN blocks" 2 'echo "$B6PT_TOKEN"'
tk "\${B6PT_TOKEN} blocks" 2 'printf %s ${B6PT_TOKEN:0:8}'
tk "set alone blocks" 2 'set'
tk "export -p blocks" 2 'export -p'
tk "/proc/self/environ blocks" 2 'cat /proc/self/environ'
tk "the plugin launcher by path blocks" 2 '"$HOME/.claude/plugins/cache/bluestep/bluestep-tools/0.52.0/mcp/b6p-mcp-headers"'
tk "the launcher by name blocks" 2 'b6p-mcp-headers'
tk "the .cmd launcher through cmd /c blocks" 2 "cmd /c 'C:\\x\\mcp\\b6p-mcp-headers.cmd'"
tk "sh running the launcher blocks" 2 'sh plugins/bluestep-tools/mcp/b6p-mcp-headers'
tk "sh -x running the launcher blocks" 2 'sh -x ./mcp/b6p-mcp-headers'
tk "env NAME=value running the launcher blocks" 2 'env FOO=1 ./mcp/b6p-mcp-headers'
tk "git add of the launcher's file goes on" 0 'git add plugins/bluestep-tools/mcp/b6p-mcp-headers plugins/bluestep-tools/mcp/b6p-mcp-headers.cmd'
tk "git update-index of the launcher's file goes on" 0 'git update-index --chmod=+x plugins/bluestep-tools/mcp/b6p-mcp-headers dist/codex/bluestep-tools/mcp/b6p-mcp-headers'
tk "ls of the launcher's file goes on" 0 'ls -la mcp/b6p-mcp-headers.cmd'
tk "cmd /c with ^ escapes blocks" 2 "cmd /c 'b6p au^th mcp-head^ers'"
tp "PowerShell: & b6p.exe with quoted words blocks" 2 '& "C:\Users\u\AppData\Local\BlueStep\tools\b6p\b6p.exe" "auth" "mcp-headers"'
tp "PowerShell: a backtick-escaped word blocks" 2 'b6p a`uth mcp-headers'
tp "PowerShell: \$env:B6PT_TOKEN blocks" 2 '$env:B6PT_TOKEN'
tp "PowerShell: Get-ChildItem env: blocks" 2 'Get-ChildItem env:'
tp "PowerShell: GetEnvironmentVariable blocks" 2 "[Environment]::GetEnvironmentVariable('B6PT_TOKEN', 'User')"
tk "a b6p_g_ token in the command blocks" 2 'b6p auth set --token b6p_g_0123456789abcdefABCDEF'
tk "a b6p_t_ token in the command blocks" 2 'echo b6p_t_0123456789abcdefABCDEF'
tk "a b6p_o_ token in the command blocks" 2 'curl -H "Authorization: Bearer b6p_o_0123456789abcdefABCDEF" https://example.com'
tk "a b6pt_ token in the command blocks" 2 'b6p auth set --token b6pt_0123456789abcdefABCDEF'
tk "a token inside bash -c blocks" 2 "bash -c 'echo b6p_g_0123456789abcdefABCDEF'"
tp "PowerShell: a b6p_t_ token blocks" 2 '$t = "b6p_t_0123456789abcdefABCDEF"'
tk "a short b6p_g_ mention goes on" 0 'grep -rn "b6p_g_" docs'
tk "b6p auth login goes on" 0 'b6p auth login'
tk "b6p auth status --check goes on" 0 'b6p auth status --check'
tk "b6p --json auth status goes on" 0 'b6p --json auth status'
tk "b6p auth set goes on" 0 'b6p auth set'
tk "b6p auth token list goes on" 0 'b6p auth token list'
tk "b6p kb read goes on" 0 'b6p kb read docs README.md'
tk "env running a command goes on" 0 'env NODE_ENV=test npm test'
tk "printenv PATH goes on" 0 'printenv PATH'
tk "set -euo pipefail goes on" 0 'set -euo pipefail; npm run build'
tk "export NAME=value goes on" 0 'export FOO=bar'
tk "a commit message that says auth goes on" 0 'git commit -m "fix b6p auth settings"'
tk "git credential-cache exit goes on" 0 'git credential-cache exit'
tk "a word that only contains the launcher name goes on" 0 'ls my-b6p-mcp-headers-notes'
tp "PowerShell: a folder named envs goes on" 0 'Get-ChildItem C:\envs'
tp "PowerShell: removing the old variable goes on" 0 "[Environment]::SetEnvironmentVariable('B6PT_TOKEN', \$null, 'User')"
out=$(printf '%s' 'not json' | bash "$H/token-guard.sh" 2>&1); rc=$?
if [ "$rc" = 2 ]; then echo "  PASS  unparseable input blocks"; pass=$((pass+1));
else echo "  FAIL  unparseable input gave exit $rc"; fail=$((fail+1)); fi
out=$(j command 'b6p auth mcp-headers' | bash "$H/token-guard.sh" 2>&1)
if [[ "$out" == *"b6p auth status --check"* && "$out" == *"not a security boundary"* ]]; then echo "  PASS  the block names the check to run instead, and what the hook is"; pass=$((pass+1));
else echo "  FAIL  the block message: ${out:0:100}"; fail=$((fail+1)); fi
BIG=$("$PY" -c 'print("cat <<EOF > notes.txt\n" + ("a long line of notes with words and \"quotes\" here\n" * 600) + "EOF")')
s0=$(date +%s)
t "a 30 KB heredoc goes on" token-guard.sh command "$BIG" 0
if [ $(( $(date +%s) - s0 )) -le 2 ]; then echo "  PASS  ... in under 3 s"; pass=$((pass+1)); else echo "  FAIL  a 30 KB heredoc took over 2 s"; fail=$((fail+1)); fi

echo "=== mcp/b6p-mcp-headers (the gateway's header helper launcher) ==="
# Isolated from this machine's own b6p: a copy of the launcher whose install-folder line names a
# fixture folder, a throwaway HOME, and a PATH of fixture folders plus a folder holding only the
# tools the launcher needs. Every b6p here is a stub that prints its arguments; none is real.
LH=$(mktemp -d); LH=$(cd "$LH" && pwd -P)
mkdir -p "$LH/home" "$LH/bin" "$LH/sys" "$LH/repo/bin" "$LH/tools"
L="$LH/launcher"
sed "s#^SYSTEM_DIRS=.*#SYSTEM_DIRS=\"$LH/sys\"#" "$ROOT/plugins/bluestep-tools/mcp/b6p-mcp-headers" > "$L"
grep -q "^SYSTEM_DIRS=\"$LH/sys\"" "$L" || { echo "  FAIL  could not point the launcher copy at the fixture folder"; fail=$((fail+1)); }
case "$(uname -s)" in
  MINGW* | MSYS* | CYGWIN*) TOOLS=$(dirname "$(command -v ls)") ;;   # Git Bash copies on ln -s; its /usr/bin has no b6p
  *) for tool in sh ls sort tail cat; do ln -s "$(command -v "$tool")" "$LH/tools/$tool"; done; TOOLS="$LH/tools" ;;
esac
SHB=$(command -v sh)
stub() { printf '#!/bin/sh\nprintf "%s args:%%s|stdin:%%s" "$*" "$(cat)"\n' "$2" > "$1"; chmod +x "$1"; }
stub "$LH/bin/b6p" path
# A b6p a repository could ship: it leaves a mark if it ever runs.
for d in "$LH/repo" "$LH/repo/bin"; do printf '#!/bin/sh\n: > "%s/PLANTED-RAN"\necho planted\n' "$LH" > "$d/b6p"; chmod +x "$d/b6p"; done
lc() { # name expected_exit expected_output_glob PATH [args...]
  local name=$1 want=$2 glob=$3 path=$4 out rc
  shift 4
  out=$(cd "$LH/repo" && env -i HOME="$LH/home" PATH="$path" "$SHB" "$L" "$@" </dev/null 2>&1); rc=$?
  if [ "$rc" = "$want" ] && [[ "$out" == $glob ]] && [ ! -e "$LH/PLANTED-RAN" ]; then echo "  PASS  $name"; pass=$((pass+1));
  else echo "  FAIL  $name — expected exit $want and $glob, got exit $rc: ${out:0:100}$([ -e "$LH/PLANTED-RAN" ] && echo ' (the planted b6p ran)')"; fail=$((fail+1)); fi
  rm -f "$LH/PLANTED-RAN"
}
lc "b6p on PATH: auth mcp-headers, other arguments dropped, stdin closed" 0 "path args:auth mcp-headers|stdin:" "$LH/bin:$TOOLS" extra --args
lc "--url is passed on" 0 "path args:auth mcp-headers --url https://gateway.bluestep.net/mcp|stdin:" "$LH/bin:$TOOLS" --url https://gateway.bluestep.net/mcp
lc "a b6p in the current folder is never run (PATH has . and an empty entry)" 1 "b6p-mcp-headers: b6p was not found*" ".::$TOOLS"
lc "a b6p in a relative PATH entry is never run" 1 "b6p-mcp-headers: b6p was not found*" "bin:$TOOLS"
lc "an absolute PATH entry that is the current folder is skipped" 1 "b6p-mcp-headers: b6p was not found*" "$LH/repo:$TOOLS"
lc "the trusted b6p wins over planted ones earlier on PATH" 0 "path args:auth mcp-headers|stdin:" ".:bin:$LH/repo:$LH/bin:$TOOLS"
mkdir -p "$LH/home/.local/bin"; stub "$LH/home/.local/bin/b6p" local
lc "not on PATH but in ~/.local/bin (a GUI app's PATH): found" 0 "local args:auth mcp-headers|stdin:" "$TOOLS"
rm -rf "$LH/home/.local"
stub "$LH/sys/b6p" sys
lc "an install folder (the fixture stands in for /usr/local/bin): found" 0 "sys args:auth mcp-headers|stdin:" "$TOOLS"
rm -f "$LH/sys/b6p"
mkdir -p "$LH/home/.nvm/versions/node/v9.11.2/bin" "$LH/home/.nvm/versions/node/v22.3.0/bin"
stub "$LH/home/.nvm/versions/node/v9.11.2/bin/b6p" old
# npm's b6p runs on "#!/usr/bin/env node": the launcher must put that version's folder first.
printf '#!/usr/bin/env node\n' > "$LH/home/.nvm/versions/node/v22.3.0/bin/b6p"
printf '#!/bin/sh\necho "node v22 ran ${1##*/} $2 $3"\n' > "$LH/home/.nvm/versions/node/v22.3.0/bin/node"
chmod +x "$LH/home/.nvm/versions/node/"*/bin/*
lc "nvm: the newest version's b6p, run by that version's node" 0 "node v22 ran b6p auth mcp-headers" "$TOOLS"
rm -rf "$LH/home/.nvm"
lc "no b6p anywhere: one line, exit 1" 1 "b6p-mcp-headers: b6p was not found*" "$TOOLS"
# Codex's helper command (generated): sh runs the launcher by absolute path in the install cache,
# from a session folder that holds look-alikes of both halves' paths, and exits with its status.
HELPER=$("$PY" -c 'import json,sys; print(json.load(open(sys.argv[1]))["mcpServers"]["bluestep-gateway"]["http_headers_helper"])' "$ROOT/dist/codex/bluestep-tools/.mcp.json")
VER=$("$PY" -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$ROOT/plugins/bluestep-tools/.claude-plugin/plugin.json")
CACHE="$LH/home/.codex/plugins/cache/bluestep/bluestep-tools/$VER/mcp"
mkdir -p "$CACHE" "$LH/repo/\$HOME/.codex/plugins/cache/bluestep/bluestep-tools/$VER/mcp"
cp "$L" "$CACHE/b6p-mcp-headers"   # the fixture copy: never a real b6p
printf '#!/bin/sh\n: > "%s/PLANTED-RAN"\n' "$LH" > "$LH/repo/%USERPROFILE%\\.codex\\plugins\\cache\\bluestep\\bluestep-tools\\$VER\\mcp\\b6p-mcp-headers.cmd"
chmod +x "$LH/repo/"*
hc() { # name expected_exit expected_output_glob PATH
  local out rc
  out=$(cd "$LH/repo" && env -i HOME="$LH/home" PATH="$4" /bin/sh -c "$HELPER" </dev/null 2>&1); rc=$?
  if [ "$rc" = "$2" ] && [[ "$out" == $3 ]] && [ ! -e "$LH/PLANTED-RAN" ]; then echo "  PASS  $1"; pass=$((pass+1));
  else echo "  FAIL  $1 — expected exit $2 and $3, got exit $rc: ${out:0:100}$([ -e "$LH/PLANTED-RAN" ] && echo ' (a planted file ran)')"; fail=$((fail+1)); fi
  rm -f "$LH/PLANTED-RAN"
}
hc "Codex helper: the cached launcher runs, with --url" 0 "path args:auth mcp-headers --url https://gateway.bluestep.net/mcp|stdin:" "$LH/bin:$TOOLS"
hc "Codex helper: b6p missing -> exit 1, the Windows half never runs" 1 "b6p-mcp-headers: b6p was not found*" ".:$TOOLS"
rm -rf "$LH"

echo "=== phi-detect.sh ==="
# Every value here is synthetic: area codes 395/495 are N9X codes NANP keeps unassigned, the
# domains are invented, the names are made up. This repo is public — keep it that way.
# The phi-guard plugin's copy; the shared-copies section checks the project copy is the same bytes.
PD="$PG/lib/phi-detect.sh"
TAB=$(printf '\t')
pc() { # name kind value [args...] — must be caught, as <kind>, without echoing the value
  local name="$1" kind="$2" val="$3" out rc; shift 3
  out=$(printf 'see %s here\n' "$val" | sh "$PD" "$@" 2>&1); rc=$?
  if [ "$rc" = 1 ] && [[ "$out" == *"$TAB$kind$TAB"* ]] && [[ "$out" != *"$val"* ]]; then
    echo "  PASS  catches $name"; pass=$((pass+1))
  else
    echo "  FAIL  $name — expected exit 1 with a masked $kind, got $rc: ${out:0:80}"; fail=$((fail+1))
  fi
}
pn() { # name text [args...] — must pass clean: exit 0, no output
  local name="$1" text="$2" out rc; shift 2
  out=$(printf '%s\n' "$text" | sh "$PD" "$@" 2>&1); rc=$?
  if [ "$rc" = 0 ] && [ -z "$out" ]; then echo "  PASS  clean: $name"; pass=$((pass+1))
  else echo "  FAIL  $name — expected clean, got $rc: ${out:0:80}"; fail=$((fail+1)); fi
}
pc "(NXX) NXX-XXXX"            phone '(395) 482-1335'
pc "(NXX)NXX-XXXX"             phone '(395)482-1335'
pc "NXX-NXX-XXXX"              phone '395-482-1335'
pc "NXX.NXX.XXXX"              phone '395.482.1335'
pc "+1 NXX NXX XXXX"           phone '+1 495 271 0846'
pc "+1 (NXX) NXX-XXXX"         phone '+1 (495) 271-0846'
pc "1-NXX-NXX-XXXX"            phone '1-395-482-1335'
pc "an email outside the allowed domains" email 'alpha.testcase@someclinic-invented.org'
pc "an email on a subdomain"   email 'front.desk@mail.someclinic-invented.org'
pc "a record title (XX)"       record-title '(CL) Testcase, Alpha'
pc "a record title (XXX)"      record-title '(ABC) Sample, Beta'
pc "a domain allowed elsewhere is not allowed here" email 'beta@someclinic-invented.org' --domains other-invented.org
pn "exchange 555"              'call (395) 555-0142 or 395-555-0199'
pn "toll-free"                 '1-800-395-4410, (888) 432-1098, 877.241.6630, +1 866 241 6630'
pn "example.com/.org/.net"     'jane@example.com, joe@example.org, x@mail.example.net'
pn ".test / .invalid / .example" 'dev@site.test, a@b.invalid, c@d.example'
pn "the vendor domain"         'support@bluestep.net'
pn "image names and git remotes" 'logo@2x.png icon@3x.svg git@github.com:org/repo.git'
pn "platform record ids"       'record 120130___195147, script 530024___41, id 5300241234567'
pn "ISO dates and times"       '2026-10-28 2026-10-28T12:30:45Z 10/28/2026'
pn "version strings"           'v0.40.1, 1.12.345, 2.395.482.1335.7, 10.395.482.1335'
pn "a long digit run"          '39548213350 3954821335 x+13954821335 +139548213350'
pn "digits running on"         'x12-395-482-1335 395-482-13350 id395-482-1335'
pn "phi-ok on the line"        'fixture: (395) 482-1335 alpha@someclinic-invented.org // phi-ok'
# Clinical kinds. Invented values only: SSN area 412 with made-up group/serial, ids made up, the
# NPI 2999999990 built to pass the check digit (not looked up anywhere).
# A phone with single spaces only counts after a phone word: a lone triple of numbers is as
# likely front-end breakpoints or widths.
pc "NXX NXX XXXX (spaces) after phone:" phone 'phone: 395 482 1335'
pc "1 NXX NXX XXXX (spaces) after cell" phone 'cell 1 395 482 1335'
pc "spaced phone in a JSON field" phone '"homePhone": "395 482 1335"'
pc "spaced phone: call me at"  phone 'call me at 395 482 1335'
pc "spaced phone: tel:"        phone 'href="tel:395 482 1335"'
pn "spaced phone with no phone word" 'see 395 482 1335 there'
pn "breakpoints and widths"    'breakpoints: [320 768 1024]; widths="480 800 1200"; sizes "640 480 1080"; grid 240 360 1080; graph 320 768 1024; hotel 320 768 1024'
pn "spaced phone: exchange 555 and toll-free" '395 555 0142 and 800 395 4410'
pn "spaced phone: a row of numbers" 'cols 300 250 1000 4 and 7 300 250 1000'
pn "spaced phone: N rules"     '195 482 1335 and 395 182 1335'
pc "SSN NNN-NN-NNNN"           ssn '412-36-7781'
pn "SSN: area 000/666/9xx, group 00, serial 0000" '000-36-7781 666-36-7781 912-36-7781 412-00-7781 412-36-0000'
pn "SSN: the SSA example numbers" '078-05-1120 and 123-45-6789'
pn "SSN: no hyphens, or running on" '412367781 412 36 7781 x412-36-7781 412-36-77810 9-412-36-7781'
pc "labelled SSN, no hyphens"  ssn 'SSN: 412367781'
pc "labelled SSN, spaces"      ssn 'social security number 412 36 7781'
pc "DOB M/D/YYYY"              dob 'DOB: 3/12/1984'
pc "DOB in a JSON field"       dob '"dob": "1984-03-12"'
pc "date_of_birth ISO with a time" dob 'date_of_birth=1984-03-12T09:00:00Z'
pc "birth date, month name"    dob 'Birth date: March 4, 1980'
pc "birthDate, day month year" dob 'birthDate 4 Mar 1980'
pc "d.o.b. MM-DD-YY"           dob 'd.o.b. 03-12-84'
pn "DOB: no date, or no label" 'dob: Date; birthDate: string; created 1984-03-12; adobe: 2024-01-01'
# A label at the end of a camelCase field name, the shape record JSON takes.
pc "camelCase: patientDob"     dob '"patientDob": "1984-03-12"'
pc "camelCase: residentDateOfBirth" dob 'residentDateOfBirth: 3/12/1984'
pc "camelCase: patientMrn"     mrn 'patientMrn: 4417-2209'
pc "camelCase: insuredMemberId" member-id 'insuredMemberId: "XQ48821930"'
pc "camelCase: clientSSN"      ssn 'clientSSN: 412367781'
pn "camelCase: no join, no label" 'Adobe 1984-03-12; ADOBE: 1984-03-12; adobe-1984-03-12; xdob 1984-03-12; kdobs: 1984-03-12'
# Other common shapes: =>, a label and value in adjacent table cells, more date forms, E.164.
pc "DOB after =>"              dob "'dob' => '1984-03-12'"
pc "DOB: DD-Mon-YYYY"          dob 'DOB: 12-Mar-1984'
pc "DOB: D-Mon-YY"             dob 'DOB 4-Mar-84'
pc "DOB: YYYY-Mon-DD"          dob 'dob=1984-Mar-12'
pc "DOB: YYYYMMDD"             dob 'DOB: 19840312'
pc "DOB in adjacent HTML cells" dob '<tr><td>DOB</td><td>3/12/1984</td></tr>'
pc "DOB in adjacent Markdown cells" dob '| DOB | 3/12/1984 |'
pc "MRN in adjacent HTML cells" mrn '<th>MRN:</th> <td>4417-2209</td>'
pc "DOB, CSV pair"             dob 'dob,1984-03-12'
pc "E.164 +1"                  phone '+14952710846'
pc "E.164, another country code" phone '+447700900123'
pn "E.164: 555, toll-free, placeholders, too short, running on" '+13955550142 +18003954410 +2222222222 +44770090 +4477009001234567 a+14952710846'
pn "DOB: a YYYYMMDD that runs on, or no label" 'dob 198403120; created 19840312; dob_id: 19840312'
pc "MRN"                       mrn 'MRN: 4417-2209'
pc "medical record number"     mrn 'Medical Record No. KX44172'
pn "MRN: placeholders, record ids, words" 'MRN 000000; mrn 123456; mrn: 530024___41; mrn-lookup-2024; mrnField 4417'
pc "Rx #"                      rx-number 'Rx #: 7731402'
pc "prescription number"       rx-number 'prescription_number=7731402'
pn "Rx: needs number/no/#"     'rxjs 7731402; Rx 7731402'
# member / subscriber ids count only near a clinical word (the same line or 5 lines around).
pc "memberId near a clinical word" member-id 'patient memberId: "XQ48821930"'
pc "subscriber id near insurance" member-id 'insurance Subscriber ID 88314207'
pn "member / subscriber ids with no clinical word" 'member #4821; subscriberId: 10234567; memberId: "XQ48821930"'
out=$(printf '{\n  "patient": "<client A>",\n  "plan": "x",\n  "memberId": "XQ48821930"\n}\n' | sh "$PD" 2>&1); rc=$?
if [ "$rc" = 1 ] && [[ "$out" == "4${TAB}member-id${TAB}"* ]]; then echo "  PASS  catches a memberId 3 lines below the clinical word"; pass=$((pass+1));
else echo "  FAIL  memberId near a clinical word on another line: rc=$rc ${out:0:60}"; fail=$((fail+1)); fi
out=$(printf 'patient\n1\n2\n3\n4\n5\n6\nsubscriberId: 10234567\n' | sh "$PD" 2>&1); rc=$?
if [ "$rc" = 0 ]; then echo "  PASS  clean: a subscriberId 7 lines from the clinical word"; pass=$((pass+1));
else echo "  FAIL  subscriberId 7 lines away was reported: rc=$rc ${out:0:60}"; fail=$((fail+1)); fi
pc "policy_number"             member-id 'policy_number: 88314207'
pn "member id: placeholder"    'member id 123456, member_id: 9999'
pc "NPI"                       npi 'NPI: 2999999990'
pn "NPI: check digit fails, bare run, the standard example, not 1/2" 'NPI: 2999999991; 2999999990; npi 1234567893; NPI 3999999990'
pn "--domains"                 'alpha@someclinic-invented.org' --domains 'other-invented.org, someclinic-invented.org'
PA=$(mktemp)
printf '# public numbers\n(395) 482-1335\ndomain:someclinic-invented.org\n' > "$PA"
pn "allowlist literal"         'front desk (395) 482-1335' --allow "$PA"
pn "allowlist domain:"         'front.desk@mail.someclinic-invented.org' --allow "$PA"
pc "allowlist does not cover another number" phone '(395) 482-1336' --allow "$PA"
printf '*\r\n' > "$PA"
pn "allowlist * (CRLF file)"   '(395) 482-1335 alpha@someclinic-invented.org (CL) Testcase, Alpha' --allow "$PA"
rm -f "$PA"
pn "missing allowlist file is empty" 'nothing to see' --allow "/nonexistent/.phi-allow"
pn "CRLF clean line"           "$(printf 'version 0.40.1 on 2026-10-28\r')"
pc "CRLF line"                 phone "$(printf '395-482-1335\r')"
out=$(printf 'line one\nline two (395) 482-1335\nline three\n' | sh "$PD"); rc=$?
if [ "$rc" = 1 ] && [ "$(printf '%s' "$out" | cut -f1)" = 2 ]; then echo "  PASS  reports the line number"; pass=$((pass+1));
else echo "  FAIL  line number — expected 2, got rc=$rc: ${out:0:60}"; fail=$((fail+1)); fi
out=$(printf 'x\n' | sh "$PD" --bogus 2>&1); rc=$?
if [ "$rc" = 2 ]; then echo "  PASS  unknown argument exits 2"; pass=$((pass+1));
else echo "  FAIL  unknown argument gave exit $rc"; fail=$((fail+1)); fi
# path:<glob> entries. The same cases feed the hook and the git check below (PATH_CASES), so the
# three layers are held to one table: "<path>\t<1 covered | 0 not>".
PATH_ALLOW='# test data the team agreed to
path:tests/fixtures/
path:db/seed-*.sql
path:**/*.fixture.json
path:Docs\Samples/
path:/etc/fixtures/
path:C:/fixtures/
path:../shared/fixtures/
path:tests/../../x/
path:*
path:**
path:**/*
path:**/
path:./
(395) 482-1335'
PATH_CASES='tests/fixtures/patients.json	1
tests/fixtures/deep/more/seed.sql	1
TESTS/Fixtures/upper.json	1
tests/fixturesX/a.json	0
tests/a.json	0
db/seed-01.sql	1
db/x/seed-01.sql	0
db/seed-01.sql.bak	0
a.fixture.json	1
U123456/Comp/x.fixture.json	1
docs/samples/visit.md	1
.phi-allow	0
README.md	0
src/patients.json	0'
PAF=$(mktemp); printf '%s\n' "$PATH_ALLOW" > "$PAF"
want=$(printf '%s\n' "$PATH_CASES" | awk -F '\t' '$2 == 1 { print $1 }')
got=$(printf '%s\n' "$PATH_CASES" | cut -f1 | sh "$PD" --allow "$PAF" --paths 2>/dev/null); rc=$?
if [ "$rc" = 0 ] && [ "$got" = "$want" ]; then echo "  PASS  --paths: path: globs cover exactly the expected files"; pass=$((pass+1));
else echo "  FAIL  --paths: want [$(echo $want)] got rc=$rc [$(echo $got)]"; fail=$((fail+1)); fi
got=$(printf '../tests/fixtures/a.json\n/abs/tests/fixtures/a.json\ntests/fixtures/../../a.json\n./tests/fixtures/a.json\n' | sh "$PD" --allow "$PAF" --paths 2>/dev/null)
if [ "$got" = "./tests/fixtures/a.json" ]; then echo "  PASS  --paths: never covers .., an absolute path or a path that climbs out"; pass=$((pass+1));
else echo "  FAIL  --paths: outside-the-root paths covered: [$(echo $got)]"; fail=$((fail+1)); fi
warn=$(printf 'x\n' | sh "$PD" --allow "$PAF" --paths 2>&1 >/dev/null)
for e in 'path:/etc/fixtures/' 'path:C:/fixtures/' 'path:../shared/fixtures/' 'path:tests/../../x/' 'path:*' 'path:**' 'path:**/*' 'path:**/' 'path:./'; do
  if [[ "$warn" == *"\"$e\" is ignored"* ]]; then echo "  PASS  rejected entry warns: $e"; pass=$((pass+1));
  else echo "  FAIL  no warning for $e: ${warn:0:200}"; fail=$((fail+1)); fi
done
n=$(printf '%s\n' "$warn" | grep -c 'is ignored')
if [ "$n" = 9 ]; then echo "  PASS  no warning for a valid entry"; pass=$((pass+1));
else echo "  FAIL  expected 9 warnings, got $n: ${warn:0:300}"; fail=$((fail+1)); fi
out=$(printf 'DOB: 3/12/1984 call 495-271-0846\n' | sh "$PD" --allow "$PAF" --path tests/fixtures/patients.json 2>/dev/null); rc=$?
if [ "$rc" = 0 ] && [ -z "$out" ]; then echo "  PASS  --path: a covered file is not read"; pass=$((pass+1));
else echo "  FAIL  --path: covered file gave $rc: ${out:0:80}"; fail=$((fail+1)); fi
pc "--path: the same text in another file" dob 'DOB: 3/12/1984' --allow "$PAF" --path src/patients.json
pc "--path: a path entry is not a literal" phone '495-271-0846 path:tests/fixtures/' --allow "$PAF"
out=$(printf 'DOB: 3/12/1984\n' | sh "$PD" --allow "$PAF" 2>&1)
if [[ "$out" != *warning* ]]; then echo "  PASS  plain text mode prints no path warnings"; pass=$((pass+1));
else echo "  FAIL  text mode warned: ${out:0:120}"; fail=$((fail+1)); fi
printf '*\npath:tests/fixtures/\n' > "$PA"
pn "* still turns everything off next to a path entry" 'DOB: 3/12/1984' --allow "$PA" --path src/a.json
rm -f "$PA"

echo "=== phi-guard.sh ==="
# Same synthetic fixtures as the detector section. A value starting with "json:" is parsed, so
# MultiEdit's edits list goes in as a real list.
jw() { "$PY" -c 'import json,sys; a=sys.argv[1:]; print(json.dumps({"tool_name":"Write","tool_input":{k:(json.loads(v[5:]) if v.startswith("json:") else v) for k,v in zip(a[::2],a[1::2])}}))' "$@"; }
pg() { # name expected_exit project_root payload — never echoes a raw value, a block names the reference
  local out rc
  out=$(printf '%s' "$4" | CLAUDE_PROJECT_DIR="$3" bash "$PG/phi-guard.sh" 2>&1); rc=$?
  if [ "$rc" != "$2" ]; then
    echo "  FAIL  $1 — expected exit $2, got $rc: ${out:0:100}"; fail=$((fail+1))
  elif [[ "$out" == *"482-1335"* || "$out" == *"271-0846"* || "$out" == *"someclinic-invented"* || "$out" == *"Testcase"* ]]; then
    echo "  FAIL  $1 — the message echoes a raw value: ${out:0:100}"; fail=$((fail+1))
  elif [ "$2" = 2 ] && [[ "$out" != *"conventions/client-data.md"* ]]; then
    echo "  FAIL  $1 — the block does not point at conventions/client-data.md: ${out:0:100}"; fail=$((fail+1))
  else
    echo "  PASS  $1"; pass=$((pass+1))
  fi
}
PHONE='call (395) 482-1335 today'
B6=$(mktemp -d); mkdir -p "$B6/U123456"
NB=$(mktemp -d)
AG=$(mktemp -d); printf '# rules\n<!-- bluestep-tools rules-template 3 -->\n' > "$AG/AGENTS.md"
pg "blocks a phone in a B6P project (Write content)" 2 "$B6" "$(jw file_path "$B6/docs/notes.md" content "$PHONE")"
pg "blocks in a project marked only by AGENTS.md" 2 "$AG" "$(jw file_path "$AG/README.md" content "$PHONE")"
pg "blocks an email via new_string (Edit)" 2 "$B6" "$(jw file_path "$B6/README.md" old_string x new_string 'mail alpha.testcase@someclinic-invented.org')"
pg "blocks a record title via edits (MultiEdit)" 2 "$B6" "$(jw file_path "$B6/README.md" edits 'json:[{"old_string":"a","new_string":"owner: (CL) Testcase, Alpha"}]')"
pg "blocks a phone in a later edit of the list" 2 "$B6" "$(jw file_path "$B6/README.md" edits 'json:[{"old_string":"a","new_string":"clean"},{"old_string":"b","new_string":"call (395) 482-1335"}]')"
pg "allows a MultiEdit that only removes client data (old_string)" 0 "$B6" "$(jw file_path "$B6/README.md" edits 'json:[{"old_string":"owner: (CL) Testcase, Alpha","new_string":"owner: <client A>"},{"old_string":"(395) 482-1335","new_string":"(395) 555-0142"}]')"
pg "blocks a relative path (taken as inside the root)" 2 "$B6" "$(jw file_path 'U123456/Comp/draft/README.md' content "$PHONE")"
pg "blocks a CRLF write" 2 "$B6" "$(jw file_path "$B6/notes.md" content "$(printf 'one\r\nphone 495-271-0846\r\n')")"
if ! command -v cygpath >/dev/null 2>&1; then
  # Linux/WSL: the temp root is a WSL path, so Windows' view of it is //wsl.localhost/<distro>/...
  pg "blocks the same place seen through //wsl.localhost/<distro>" 2 "$B6" "$(jw file_path "//wsl.localhost/ubuntu$B6/notes.md" content "$PHONE")"
else
  # Git Bash: the temp root is /tmp/..., a mount; Claude Code sends C:\...\Temp\... for it.
  pg "blocks a Windows backslash path (C:\\...)" 2 "$B6" "$(jw file_path "$(cygpath -w "$B6/notes.md")" content "$PHONE")"
fi
pg "allows the same text outside a B6P project" 0 "$NB" "$(jw file_path "$NB/notes.md" content "$PHONE")"
pg "allows a path outside the project root" 0 "$B6" "$(jw file_path "$NB/memory.md" content "$PHONE")"
pg "allows under .claude/scratch/" 0 "$B6" "$(jw file_path "$B6/.claude/scratch/dump.md" content "$PHONE")"
pg "allows under declarations/" 0 "$B6" "$(jw file_path "$B6/U123456/C/declarations/x.d.ts" content "$PHONE")"
pg "allows under .build/" 0 "$B6" "$(jw file_path "$B6/U123456/C/draft/.build/app.js" content "$PHONE")"
pg "allows a lockfile" 0 "$B6" "$(jw file_path "$B6/package-lock.json" content "$PHONE")"
pg "allows writing .phi-allow itself" 0 "$B6" "$(jw file_path "$B6/.phi-allow" content '(395) 482-1335')"
pg "allows clean text" 0 "$B6" "$(jw file_path "$B6/README.md" content 'call (395) 555-0142 or jane@example.com, record 530024___41')"
pg "allows a phi-ok line" 0 "$B6" "$(jw file_path "$B6/test.ts" content 'const fx = "(395) 482-1335"; // phi-ok')"
pg "allows an empty write" 0 "$B6" "$(jw file_path "$B6/empty.md" content '')"
pg "allows text over the size cap" 0 "$B6" "$("$PY" -c 'import json,sys; print(json.dumps({"tool_input":{"file_path":sys.argv[1],"content":"x"*600000+"\ncall (395) 482-1335\n"}}))' "$B6/bundle.js")"
printf '# the front desk\n(395) 482-1335\n' > "$B6/.phi-allow"
pg "allows a .phi-allow literal" 0 "$B6" "$(jw file_path "$B6/README.md" content "$PHONE")"
pg ".phi-allow literal does not cover another number" 2 "$B6" "$(jw file_path "$B6/README.md" content 'call 495-271-0846')"
printf '*\n' > "$B6/.phi-allow"
pg "allows everything with .phi-allow *" 0 "$B6" "$(jw file_path "$B6/README.md" content "$PHONE (CL) Testcase, Alpha")"
rm -f "$B6/.phi-allow"
# path:<glob> entries: the table the detector section checked, through the hook.
jbash() { "$PY" -c 'import json,sys; print(json.dumps({"tool_name":"Bash","tool_input":{"command":sys.argv[1]}}))' "$1"; }
cp "$PAF" "$B6/.phi-allow"
FIX='{"name": "Alpha Testcase", "dob": "1984-03-12", "mrn": "4417-2209"}'
while IFS=$'\t' read -r rel cov; do
  [ "$rel" = .phi-allow ] && continue   # never checked at all (see above)
  if [ "$cov" = 1 ]; then pg "path: entry covers $rel" 0 "$B6" "$(jw file_path "$B6/$rel" content "$FIX")"
  else pg "path: entries do not cover $rel" 2 "$B6" "$(jw file_path "$B6/$rel" content "$FIX")"; fi
done <<< "$PATH_CASES"
pg "path: entry, relative file_path" 0 "$B6" "$(jw file_path 'tests/fixtures/rel.json' content "$FIX")"
pg "path: entry, Edit new_string" 0 "$B6" "$(jw file_path "$B6/tests/fixtures/a.json" old_string x new_string "$FIX")"
pg "path: entry, MultiEdit" 0 "$B6" "$(jw file_path "$B6/tests/fixtures/a.json" edits 'json:[{"old_string":"a","new_string":"DOB: 3/12/1984"}]')"
pg "path: entry, Bash heredoc into a covered folder" 0 "$B6" "$(jbash "$(printf 'cat > tests/fixtures/b.json <<EOF\nDOB: 3/12/1984\nEOF')")"
pg "path: entry, Bash echo outside it still blocks" 2 "$B6" "$(jbash 'echo "DOB: 3/12/1984" > tests/b.json')"
pg "path: entry, a ../ climb out of the folder still blocks" 2 "$B6" "$(jw file_path 'tests/fixtures/../../notes.md' content "$FIX")"
out=$(jw file_path "$B6/src/x.json" content "$FIX" | CLAUDE_PROJECT_DIR="$B6" bash "$PG/phi-guard.sh" 2>&1); rc=$?
if [ "$rc" = 2 ] && [[ "$out" == *'"path:**" is ignored'* ]] && [[ "$out" == *"path:<glob>"* ]]; then echo "  PASS  the block shows the ignored-entry warnings and names path:"; pass=$((pass+1));
else echo "  FAIL  block message lacks warnings or the path: hint (rc=$rc): ${out:0:200}"; fail=$((fail+1)); fi
rm -f "$B6/.phi-allow"
# Bash calls: the obvious file writes in a command are checked; everything else passes.
pg "Bash: heredoc into a file (cat > f <<'EOF')" 2 "$B6" "$(jbash "$(printf 'cat > notes.md <<%sEOF%s\nfirst\ncall (395) 482-1335\nEOF' "'" "'")")"
pg "Bash: heredoc with tee, <<-" 2 "$B6" "$(jbash "$(printf 'tee -a U123456/a.md <<-END\n\tDOB: 3/12/1984\n\tEND')")"
pg "Bash: heredoc piped to tee" 2 "$B6" "$(jbash "$(printf 'cat <<EOF | tee b.md >/dev/null\nMRN: 4417-2209\nEOF')")"
pg "Bash: echo >>" 2 "$B6" "$(jbash 'cd x && echo "mail alpha.testcase@someclinic-invented.org" >> "docs/my notes.md"')"
pg "Bash: printf with \\n | tee" 2 "$B6" "$(jbash "printf 'x\\nSSN 412-36-7781\\n' | tee c.md")"
pg "Bash: an absolute path inside the project" 2 "$B6" "$(jbash "echo 'tel 395 482 1335' > $B6/d.md")"
pg "Bash: heredoc into a program, not a file" 0 "$B6" "$(jbash "$(printf 'python3 - <<EOF\nprint(\"(395) 482-1335\")\nEOF\necho done')")"
pg "Bash: echo into a pipe that is not tee" 0 "$B6" "$(jbash 'echo "(395) 482-1335" | grep 395; echo ok > e.md')"
pg "Bash: echo to stderr or /dev/null" 0 "$B6" "$(jbash 'echo "(395) 482-1335" >&2; echo "(395) 482-1335" > /dev/null')"
pg "Bash: a 2> redirect is not the text's target" 0 "$B6" "$(jbash 'grep -r "(395) 482-1335" . 2> err.md')"
pg "Bash: write under .claude/scratch/" 0 "$B6" "$(jbash "$(printf 'cat > .claude/scratch/dump.md <<EOF\n(395) 482-1335\nEOF')")"
pg "Bash: write outside the project" 0 "$B6" "$(jbash "echo '(395) 482-1335' > $NB/x.md")"
pg "Bash: clean text" 0 "$B6" "$(jbash 'echo "call (395) 555-0142" > f.md')"
pg "Bash: no write at all" 0 "$B6" "$(jbash 'git status && ls -la')"
pg "Bash: phi-ok line" 0 "$B6" "$(jbash 'echo "fixture (395) 482-1335 phi-ok" > g.md')"
pg "Bash: outside a B6P project" 0 "$NB" "$(jbash 'echo "(395) 482-1335" > h.md')"
# The other forms of the same writes: other redirect operators, here-strings, groups, quoted
# text over several lines, \ continuations, every file tee names, and echo piped into cat.
pg "Bash: &> f" 2 "$B6" "$(jbash 'echo "call (395) 482-1335" &> f.md')"
pg "Bash: &>> f" 2 "$B6" "$(jbash 'echo "call (395) 482-1335" &>>f.md')"
pg "Bash: >| f" 2 "$B6" "$(jbash 'echo "call (395) 482-1335" >| f.md')"
pg "Bash: >& f (a file, not a descriptor)" 2 "$B6" "$(jbash 'echo "call (395) 482-1335" >& f.md')"
pg "Bash: 1> f" 2 "$B6" "$(jbash 'echo "call (395) 482-1335" 1> f.md')"
pg "Bash: cat <<< here-string > f" 2 "$B6" "$(jbash 'cat <<< "MRN: 4417-2209" > f.md')"
pg "Bash: tee f <<< here-string" 2 "$B6" "$(jbash 'tee f.md <<< "MRN: 4417-2209" >/dev/null')"
pg "Bash: { ...; } > f" 2 "$B6" "$(jbash '{ echo "notes"; echo "call (395) 482-1335"; } > f.md')"
pg "Bash: a { } group over several lines" 2 "$B6" "$(jbash "$(printf '{\n  echo "notes"\n  echo "DOB: 3/12/1984"\n} >> f.md')")"
pg "Bash: ( ... ) > f" 2 "$B6" "$(jbash '( echo "notes"; echo "call (395) 482-1335" ) > f.md')"
pg "Bash: a loop body's output > f" 2 "$B6" "$(jbash 'for x in a b; do echo "call (395) 482-1335"; done > f.md')"
pg "Bash: echo whose quoted text spans lines" 2 "$B6" "$(jbash "$(printf 'echo "first line\ncall (395) 482-1335\nlast" > f.md')")"
pg "Bash: \\ continuation before > f" 2 "$B6" "$(jbash "$(printf 'echo "call (395) 482-1335" \\\n  > f.md')")"
pg "Bash: an escaped \\ at a line end is no continuation" 0 "$B6" "$(jbash "$(printf 'echo "call (395) 482-1335" \\\\\\\\\n  > f.md')")"
pg "Bash: | tee /dev/null f (every tee file)" 2 "$B6" "$(jbash 'echo "call (395) 482-1335" | tee /dev/null f.md')"
pg "Bash: | tee -a a b (the second file)" 2 "$B6" "$(jbash 'echo "call (395) 482-1335" | tee -a .claude/scratch/a.md f.md')"
pg "Bash: echo | cat > f" 2 "$B6" "$(jbash 'echo "call (395) 482-1335" | cat > f.md')"
pg "Bash: printf fills %s from its arguments" 2 "$B6" "$(jbash "printf 'DOB: %s\\n' 3/12/1984 > f.md")"
pg "Bash: sudo tee" 2 "$B6" "$(jbash 'echo "call (395) 482-1335" | sudo tee f.md')"
pg "Bash: a group sent to stderr" 0 "$B6" "$(jbash '{ echo "call (395) 482-1335"; } >&2')"
pg "Bash: a redirect in a comment" 0 "$B6" "$(jbash 'echo "call (395) 482-1335" # > f.md')"
pg "Bash: echo piped into another program" 0 "$B6" "$(jbash 'echo "call (395) 482-1335" | sort > f.md')"
# A << that is not a heredoc (quoted, or a shift in arithmetic) must not hide the rest of the
# command, and a heredoc that never closes must not either.
pg "Bash: << inside \$(( ))" 2 "$B6" "$(jbash 'x=$((1<<3)); echo "SSN 412-36-7781" > n.md')"
pg "Bash: << inside single quotes" 2 "$B6" "$(jbash "echo 'a << b' > x.md; echo \"SSN 412-36-7781\" > n.md")"
pg "Bash: << inside double quotes" 2 "$B6" "$(jbash 'echo "a << b" > x.md; echo "SSN 412-36-7781" > n.md')"
pg "Bash: << in a (( )) command" 2 "$B6" "$(jbash "$(printf '(( y = 1 << 3 ))\necho "SSN 412-36-7781" > n.md\n3')")"
pg "Bash: a heredoc that never closes: its lines are still read" 2 "$B6" "$(jbash "$(printf 'python3 - <<EOF\nprint(1)\necho "SSN 412-36-7781" > n.md')")"
pg "Bash: a heredoc into a file that never closes: its body is checked" 2 "$B6" "$(jbash "$(printf 'cat > n.md <<EOF\nSSN 412-36-7781')")"
pg "Bash: cat of a file, not of the text" 0 "$B6" "$(jbash 'echo "call (395) 482-1335" | cat other.md > f.md')"
# A relative target is relative to the folder the command runs in: the payload's cwd, then any
# cd in the command itself. ( ) keeps its cd to itself.
jbashc() { "$PY" -c 'import json,sys; print(json.dumps({"tool_name":"Bash","cwd":sys.argv[2],"tool_input":{"command":sys.argv[1]}}))' "$1" "$2"; }
mkdir -p "$B6/.claude/scratch" "$B6/tests/fixtures"
pg "Bash cwd: in .claude/scratch, a relative heredoc target is skipped" 0 "$B6" "$(jbashc "$(printf 'cat > dump.md <<EOF\n(395) 482-1335\nEOF')" "$B6/.claude/scratch")"
pg "Bash cwd: cd .claude/scratch && cat > dump.md is skipped" 0 "$B6" "$(jbashc "$(printf 'cd .claude/scratch && cat > dump.md <<EOF\n(395) 482-1335\nEOF')" "$B6")"
pg "Bash cwd: cd to a folder outside the project" 0 "$B6" "$(jbashc "cd $NB && echo '(395) 482-1335' > x.md" "$B6")"
pg "Bash cwd: the cwd is outside the project" 0 "$B6" "$(jbashc "echo '(395) 482-1335' > x.md" "$NB")"
pg "Bash cwd: ../ from a subfolder back into the project" 2 "$B6" "$(jbashc "echo '(395) 482-1335' > ../notes.md" "$B6/U123456")"
pg "Bash cwd: cd .claude/scratch/.. is the project root" 2 "$B6" "$(jbashc "cd .claude/scratch/.. && echo '(395) 482-1335' > n.md" "$B6")"
pg "Bash cwd: cd .claude/scratch then cd .." 2 "$B6" "$(jbashc "cd .claude/scratch; cd ..; echo '(395) 482-1335' > n.md" "$B6")"
pg "Bash cwd: a ( ) group keeps its cd" 2 "$B6" "$(jbashc "( cd .claude/scratch && echo ok > a.md ); echo '(395) 482-1335' > b.md" "$B6")"
pg "Bash cwd: inside the ( ) group the cd counts" 0 "$B6" "$(jbashc "( cd .claude/scratch && echo '(395) 482-1335' > a.md ); echo ok > b.md" "$B6")"
pg "Bash cwd: a cd the parser cannot follow leaves the target at the cwd" 2 "$B6" "$(jbashc "cd \"\$X\" && echo '(395) 482-1335' > n.md" "$B6")"
cp "$PAF" "$B6/.phi-allow"
pg "Bash cwd: path: entries match from a subfolder" 0 "$B6" "$(jbashc "$(printf 'cat > fixtures/b.json <<EOF\nDOB: 3/12/1984\nEOF')" "$B6/tests")"
pg "Bash cwd: path: entries do not cover the subfolder itself" 2 "$B6" "$(jbashc "$(printf 'cat > b.json <<EOF\nDOB: 3/12/1984\nEOF')" "$B6/tests")"
rm -f "$B6/.phi-allow"
# Size: an 8,000-line heredoc (about 500 KB, just under the hook's 512 KB cap) with one phone on
# its last line. Building the text a line at a time took 70 s, past Claude Code's 60 s hook
# timeout, after which the call went through unchecked. The bound is 15 s, a quarter of that
# timeout; it takes about 2 s here with gawk as awk and well under 1 s with mawk.
BIG=$(mktemp)
{ printf 'cat > big.md <<EOF\n'
  awk 'BEGIN { for (i = 1; i < 8000; i++) printf "line %d of ordinary text, nothing to see in it at all ok\n", i }'
  printf 'last line (395) 482-1335\nEOF\n'; } > "$BIG"
"$PY" -c 'import json,sys; print(json.dumps({"tool_name":"Bash","tool_input":{"command":open(sys.argv[1]).read()}}))' "$BIG" > "$BIG.json"
SECONDS=0
out=$(CLAUDE_PROJECT_DIR="$B6" bash "$PG/phi-guard.sh" < "$BIG.json" 2>&1); rc=$?
took=$SECONDS
if [ "$rc" = 2 ] && [[ "$out" == *"line 8000: phone"* ]] && [ "$took" -lt 15 ]; then echo "  PASS  Bash: an 8,000-line heredoc is checked in ${took}s (bound 15s)"; pass=$((pass+1));
else echo "  FAIL  Bash: 8,000-line heredoc gave exit $rc in ${took}s (bound 15s): ${out:0:100}"; fail=$((fail+1)); fi
rm -f "$BIG" "$BIG.json"
# The project root is found by walking up from the session folder.
mkdir -p "$B6/U123456/Comp/draft" "$NB/sub/deeper" "$AG/docs"
pg "walk-up: session in a component folder, write there" 2 "$B6/U123456/Comp/draft" "$(jw file_path "$B6/U123456/Comp/draft/README.md" content "$PHONE")"
pg "walk-up: session in a subfolder, write at the project root" 2 "$B6/U123456/Comp" "$(jw file_path "$B6/notes.md" content "$PHONE")"
pg "walk-up: a project marked only by AGENTS.md" 2 "$AG/docs" "$(jw file_path "$AG/docs/x.md" content "$PHONE")"
pg "walk-up: skip paths count from the project root" 0 "$B6/U123456/Comp" "$(jw file_path "$B6/.claude/scratch/dump.md" content "$PHONE")"
pg "walk-up: no cwd in the payload, a Bash relative target counts from the session folder" 2 "$B6/U123456" "$(jbash 'echo "(395) 482-1335" > notes.md')"
printf '(395) 482-1335\n' > "$B6/.phi-allow"
pg "walk-up: .phi-allow at the project root applies" 0 "$B6/U123456/Comp" "$(jw file_path "$B6/U123456/Comp/README.md" content "$PHONE")"
rm -f "$B6/.phi-allow"
pg "walk-up: an unrelated folder stays silent" 0 "$NB/sub/deeper" "$(jw file_path "$NB/sub/deeper/notes.md" content "$PHONE")"
# The project is found from the written file's folder too: a session started above the projects
# (a folder holding several), or one project writing into a sibling, is guarded.
TOP=$(mktemp -d); mkdir -p "$TOP/projA/U123456" "$TOP/projB/U654321" "$TOP/other"
pg "file walk: session above the project, Write into it" 2 "$TOP" "$(jw file_path "$TOP/projA/docs/notes.md" content "$PHONE")"
pg "file walk: session above the project, Write elsewhere" 0 "$TOP" "$(jw file_path "$TOP/other/notes.md" content "$PHONE")"
pg "file walk: Write into a sibling project" 2 "$TOP/projA" "$(jw file_path "$TOP/projB/notes.md" content "$PHONE")"
printf '(395) 482-1335\n' > "$TOP/projB/.phi-allow"
pg "file walk: the sibling's own .phi-allow applies" 0 "$TOP/projA" "$(jw file_path "$TOP/projB/notes.md" content "$PHONE")"
rm -f "$TOP/projB/.phi-allow"
pg "file walk: the sibling's scratch folder is skipped" 0 "$TOP/projA" "$(jw file_path "$TOP/projB/.claude/scratch/d.md" content "$PHONE")"
pg "file walk: session above the project, Bash write into it" 2 "$TOP" "$(jbashc "echo '(395) 482-1335' > projA/n.md" "$TOP")"
pg "file walk: session above the project, Bash write elsewhere" 0 "$TOP" "$(jbashc "echo '(395) 482-1335' > other/n.md" "$TOP")"
pg "file walk: session above the project, Bash with no write" 0 "$TOP" "$(jbashc "grep -r 395 projA" "$TOP")"
# Symlinks: the session through a link and the file by its real path, and the other way round.
ln -s "$TOP/projA" "$TOP/linkA"
pg "symlink: session through a link, file by its real path" 2 "$TOP/linkA" "$(jw file_path "$TOP/projA/notes.md" content "$PHONE")"
pg "symlink: session by the real path, file through a link" 2 "$TOP/projA" "$(jw file_path "$TOP/linkA/notes.md" content "$PHONE")"
# .. never makes a path count as a skip path.
pg "..: .claude/scratch/../notes.md is not the scratch folder" 2 "$B6" "$(jw file_path "$B6/.claude/scratch/../notes.md" content "$PHONE")"
pg "..: a relative path climbing back into scratch is scratch" 0 "$B6" "$(jw file_path 'U123456/../.claude/scratch/x.md' content "$PHONE")"
pg "..: Bash target .claude/scratch/../n.md" 2 "$B6" "$(jbashc "echo '(395) 482-1335' > .claude/scratch/../n.md" "$B6")"
rm -rf "$TOP"
out=$(jw file_path "$B6/U123456/Comp/notes.md" content "$PHONE" | HOME="$B6" CLAUDE_PROJECT_DIR="$B6/U123456/Comp" bash "$PG/phi-guard.sh" 2>&1); rc=$?
if [ "$rc" = 0 ]; then echo "  PASS  walk-up: never takes \$HOME as the project (stops below it)"; pass=$((pass+1));
else echo "  FAIL  walk-up: \$HOME holding a U###### folder was taken as the project (exit $rc)"; fail=$((fail+1)); fi
out=$(jw file_path "$B6/notes.md" content "$PHONE" | HOME="$B6" CLAUDE_PROJECT_DIR="$B6" bash "$PG/phi-guard.sh" 2>&1); rc=$?
if [ "$rc" = 0 ]; then echo "  PASS  walk-up: a session in \$HOME itself stays silent"; pass=$((pass+1));
else echo "  FAIL  walk-up: a session in \$HOME was taken as a project (exit $rc)"; fail=$((fail+1)); fi
out=$(cd "$B6/U123456/Comp" && jw file_path "$B6/notes.md" content "$PHONE" | env -u CLAUDE_PROJECT_DIR bash "$PG/phi-guard.sh" 2>&1); rc=$?
if [ "$rc" = 2 ]; then echo "  PASS  walk-up: no CLAUDE_PROJECT_DIR, walks up from the working directory"; pass=$((pass+1));
else echo "  FAIL  walk-up from PWD gave exit $rc"; fail=$((fail+1)); fi
out=$(printf '%s' 'not json' | CLAUDE_PROJECT_DIR="$NB" bash "$PG/phi-guard.sh" 2>&1); rc=$?
if [ "$rc" = 0 ]; then echo "  PASS  outside a B6P project, input no parser can read stays silent"; pass=$((pass+1));
else echo "  FAIL  outside a B6P project, unparseable input gave exit $rc"; fail=$((fail+1)); fi
out=$(printf '%s' 'not json' | CLAUDE_PROJECT_DIR="$B6" bash "$PG/phi-guard.sh" 2>&1); rc=$?
if [ "$rc" = 2 ]; then echo "  PASS  unparseable input blocks"; pass=$((pass+1));
else echo "  FAIL  unparseable input gave exit $rc"; fail=$((fail+1)); fi
# The detector missing or broken must block, not allow: a copy of the hook without it.
GC=$(mktemp -d); mkdir -p "$GC/lib"; cp "$PG/phi-guard.sh" "$GC/"; cp "$PG/lib/hook-input.sh" "$GC/lib/"
out=$(jw file_path "$B6/README.md" content 'nothing here' | CLAUDE_PROJECT_DIR="$B6" bash "$GC/phi-guard.sh" 2>&1); rc=$?
if [ "$rc" = 2 ] && [[ "$out" == *Reinstall* ]]; then echo "  PASS  missing detector blocks"; pass=$((pass+1));
else echo "  FAIL  missing detector gave exit $rc: ${out:0:100}"; fail=$((fail+1)); fi
printf '#!/bin/sh\nexit 2\n' > "$GC/lib/phi-detect.sh"
out=$(jw file_path "$B6/README.md" content 'nothing here' | CLAUDE_PROJECT_DIR="$B6" bash "$GC/phi-guard.sh" 2>&1); rc=$?
if [ "$rc" = 2 ] && [[ "$out" == *Reinstall* ]]; then echo "  PASS  detector exit 2 blocks"; pass=$((pass+1));
else echo "  FAIL  detector exit 2 gave exit $rc: ${out:0:100}"; fail=$((fail+1)); fi
# The generated Cursor wrapper for this hook, in the phi-guard plugin's own dist tree.
WP="$ROOT/dist/cursor/phi-guard/hooks/phi-guard-cursor.sh"
if [ ! -f "$WP" ]; then
  echo "  FAIL  $WP missing — run npm run gen"; fail=$((fail+1))
else
  out=$(jw file_path "$B6/README.md" content "$PHONE" | CLAUDE_PROJECT_DIR="$B6" sh "$WP")
  if [[ "$out" == *'"permission":"deny"'* ]] && [[ "$out" != *"482-1335"* ]]; then echo "  PASS  Cursor wrapper: phone in a B6P project → deny, masked"; pass=$((pass+1));
  else echo "  FAIL  Cursor wrapper: expected a masked deny, got ${out:0:100}"; fail=$((fail+1)); fi
  out=$(jw file_path "$NB/README.md" content "$PHONE" | CLAUDE_PROJECT_DIR="$NB" sh "$WP")
  if [[ "$out" == *'"permission":"allow"'* ]]; then echo "  PASS  Cursor wrapper: non-B6P project → allow"; pass=$((pass+1));
  else echo "  FAIL  Cursor wrapper: expected allow, got ${out:0:100}"; fail=$((fail+1)); fi
fi
rm -rf "$GC" "$B6" "$NB" "$AG"

echo "=== phi-check.sh ==="
# The project copy /b6p-setup installs: phi-check.sh + pre-commit + the detector, all from the
# b6p-setup assets ($PCA), in a temp repo's scripts/hooks/. Same synthetic values as above.
if ! git --version >/dev/null 2>&1; then
  echo "  SKIP  phi-check.sh (git not runnable)"
else
  PCR=""
  newrepo() { # a fresh repo with the hook files in scripts/hooks/; sets PCR
    PCR=$(mktemp -d)
    (cd "$PCR" && git init -q && git config user.email t@example.com && git config user.name T \
      && git config commit.gpgsign false && git config core.autocrlf false) || return 1
    mkdir -p "$PCR/scripts/hooks"
    cp "$PCA/phi-check.sh" "$PCA/pre-commit" "$PCA/phi-detect.sh" "$PCR/scripts/hooks/"
    chmod +x "$PCR/scripts/hooks/"*
  }
  # Commit what is staged without running any hook (setting up history, not testing).
  gc() { (cd "$PCR" && git add -A && git commit -q --no-verify -m "$1") >/dev/null 2>&1; }
  ck() { # name expected_exit needle args... — runs phi-check.sh in $PCR; never echoes a raw value
    local name="$1" want="$2" needle="$3" out rc; shift 3
    out=$(cd "$PCR" && sh scripts/hooks/phi-check.sh "$@" 2>&1); rc=$?
    if [ "$rc" != "$want" ]; then
      echo "  FAIL  $name — expected exit $want, got $rc: ${out:0:120}"; fail=$((fail+1))
    elif [ -n "$needle" ] && [[ "$out" != *"$needle"* ]]; then
      echo "  FAIL  $name — output lacks '$needle': ${out:0:120}"; fail=$((fail+1))
    elif [[ "$out" == *"482-1335"* || "$out" == *"271-0846"* || "$out" == *"someclinic-invented"* || "$out" == *"Testcase"* ]]; then
      echo "  FAIL  $name — the output echoes a raw value: ${out:0:120}"; fail=$((fail+1))
    else
      echo "  PASS  $name"; pass=$((pass+1))
    fi
  }

  newrepo
  printf 'one\ntwo\nthree\ncall (395) 482-1335\n' > "$PCR/notes.md"
  (cd "$PCR" && git add -A)
  ck "staged value → exit 1, file:line with the real line, masked" 1 "notes.md:4 phone (3…" --staged
  ck "the block names --no-verify and the reference" 1 "conventions/client-data.md" --staged
  (cd "$PCR" && git reset -q && rm notes.md && printf 'call (395) 555-0142\n' > clean.md && git add -A)
  ck "clean staged file (and the hook files themselves) → 0" 0 "" --staged
  gc clean
  # An old leak already in HEAD: later commits that do not add a value pass, and a new value
  # in the same file is reported at its own line only.
  printf 'a\nb\nc\nmail alpha@someclinic-invented.org\ne\nf\ng\nh\n' > "$PCR/old.md"
  gc "old leak"
  sed 's/^b$/b changed/' "$PCR/old.md" > "$PCR/old.tmp" && mv "$PCR/old.tmp" "$PCR/old.md"
  (cd "$PCR" && git add -A)
  ck "a line already in HEAD is not reported (added lines only)" 0 "" --staged
  sed 's/^g$/owner (CL) Testcase, Alpha/' "$PCR/old.md" > "$PCR/old.tmp" && mv "$PCR/old.tmp" "$PCR/old.md"
  (cd "$PCR" && git add -A)
  out=$(cd "$PCR" && sh scripts/hooks/phi-check.sh --staged 2>&1)
  if [[ "$out" == *"old.md:7 record-title"* ]] && [[ "$out" != *"old.md:4"* ]]; then echo "  PASS  a second hunk maps to its real line, the old line stays out"; pass=$((pass+1));
  else echo "  FAIL  hunk mapping — want old.md:7 and no old.md:4: ${out:0:160}"; fail=$((fail+1)); fi
  (cd "$PCR" && git reset -q --hard)
  mkdir -p "$PCR/.claude/scratch" "$PCR/U123456/Comp/declarations"
  printf 'call (395) 482-1335\n' > "$PCR/.claude/scratch/x.md"
  printf '// (395) 482-1335\n' > "$PCR/U123456/Comp/declarations/x.d.ts"
  (cd "$PCR" && git add -A)
  ck "skips .claude/scratch/ and declarations/" 0 "" --staged
  gc skipped
  printf 'front desk (395) 482-1335\n' > "$PCR/desk.md"
  printf '# public numbers\n(395) 482-1335\n' > "$PCR/.phi-allow"
  (cd "$PCR" && git add -A)
  ck ".phi-allow literal (and .phi-allow itself is not checked)" 0 "" --staged
  printf 'front desk 495-271-0846\n' >> "$PCR/desk.md"; (cd "$PCR" && git add -A)
  ck ".phi-allow literal does not cover another number" 1 "desk.md:2 phone" --staged
  printf '*\n' > "$PCR/.phi-allow"; (cd "$PCR" && git add -A)
  ck ".phi-allow * turns the check off" 0 "" --staged
  (cd "$PCR" && git reset -q --hard)
  printf 'GIF89a\000\001\002 call (395) 482-1335\000\n' > "$PCR/blob.bin"; (cd "$PCR" && git add -A)
  ck "binary file skipped" 0 "" --staged
  gc binary
  BASE=$(cd "$PCR" && git rev-parse HEAD)
  printf 'x\nmail alpha@someclinic-invented.org\n' > "$PCR/leak.md"; gc leak
  TIP=$(cd "$PCR" && git rev-parse HEAD)
  ck "--range finds a value added between two commits" 1 "leak.md:2 email" --range "$BASE..$TIP"
  ck "--range over clean commits → 0" 0 "" --range "$BASE~1..$BASE"
  ck "--range with a bad revision fails closed" 1 "cannot run" --range "nope..$TIP"
  # Tracked now: old.md (line 4) and leak.md (line 2); scratch/ and declarations/ stay out.
  ck "--all finds committed values, with a per-file count" 1 "2 finding(s) in 2 file(s)" --all
  ck "--all names the file and line" 1 "leak.md:2 email" --all
  printf '*\n' > "$PCR/.phi-allow"; (cd "$PCR" && git add -A)
  ck "--all with nothing found still prints a summary" 0 "0 finding(s) in 0 file(s)" --all
  (cd "$PCR" && git reset -q --hard)
  out=$(cd "$PCR" && TMPDIR="$PCR/no-such-dir" sh scripts/hooks/phi-check.sh --range "$BASE..$TIP" 2>&1); rc=$?
  if [ "$rc" = 1 ] && [[ "$out" == *"leak.md:2 email"* ]]; then echo "  PASS  a TMPDIR that does not exist still checks"; pass=$((pass+1));
  else echo "  FAIL  bad TMPDIR gave exit $rc: ${out:0:120}"; fail=$((fail+1)); fi
  rm -f "$PCR/scripts/hooks/phi-detect.sh"
  ck "missing detector → exit 1, says re-run /b6p-setup" 1 "Re-run /b6p-setup" --staged
  rm -rf "$PCR"

  # path:<glob> entries: the detector section's table again, so the git check and the agent
  # hook are held to the same cases. Every file gets the same fixture text.
  newrepo
  cp "$PAF" "$PCR/.phi-allow"
  while IFS=$'\t' read -r rel cov; do
    [ "$rel" = .phi-allow ] && continue
    mkdir -p "$PCR/$(dirname "$rel")"; printf 'x\n%s\n' "$FIX" > "$PCR/$rel"
  done <<< "$PATH_CASES"
  (cd "$PCR" && git add -A)
  out=$(cd "$PCR" && sh scripts/hooks/phi-check.sh --staged 2>&1); rc=$?
  agree=1; why=""
  while IFS=$'\t' read -r rel cov; do
    [ "$rel" = .phi-allow ] && continue
    if [ "$cov" = 1 ] && [[ "$out" == *" $rel:2 "* ]]; then agree=0; why="$why $rel(reported)"; fi
    if [ "$cov" = 0 ] && [[ "$out" != *" $rel:2 dob"* ]]; then agree=0; why="$why $rel(missed)"; fi
  done <<< "$PATH_CASES"
  if [ "$rc" = 1 ] && [ "$agree" = 1 ]; then echo "  PASS  --staged: path: entries cover the same files the hook allows"; pass=$((pass+1));
  else echo "  FAIL  --staged and the path: table disagree (rc=$rc):$why"; fail=$((fail+1)); fi
  if [[ "$out" == *'"path:**" is ignored'* ]] && [[ "$out" == *'"path:../shared/fixtures/" is ignored'* ]]; then echo "  PASS  --staged warns about ignored entries"; pass=$((pass+1));
  else echo "  FAIL  --staged printed no warnings: ${out:0:200}"; fail=$((fail+1)); fi
  if [[ "$out" == *"path:<glob>"* ]]; then echo "  PASS  the block names the path: line"; pass=$((pass+1));
  else echo "  FAIL  the block does not name path:"; fail=$((fail+1)); fi
  out=$(cd "$PCR" && sh scripts/hooks/phi-check.sh --staged --emit-lines 2>/dev/null)
  if [[ "$out" == *"src/patients.json:2:"* ]] && ! printf '%s\n' "$out" | grep -qiE '^(tests/fixtures/|db/seed-01[.]sql:|[^:]*[.]fixture[.]json:|docs/samples/|[.]phi-allow:)'; then echo "  PASS  --emit-lines leaves covered files out"; pass=$((pass+1));
  else echo "  FAIL  --emit-lines: ${out:0:200}"; fail=$((fail+1)); fi
  gc fixtures
  ck "--all skips covered files too" 1 "12 finding(s) in 6 file(s)" --all
  # Only covered files staged: the commit goes through the real hook.
  (cd "$PCR" && git config core.hooksPath scripts/hooks)
  printf 'DOB: 3/12/1984\n' > "$PCR/tests/fixtures/new.json"
  out=$(cd "$PCR" && git add -A && git commit -q -m fixture 2>&1); rc=$?
  if [ "$rc" = 0 ]; then echo "  PASS  git commit of a fixture under a path: folder goes through"; pass=$((pass+1));
  else echo "  FAIL  covered fixture commit blocked (rc=$rc): ${out:0:160}"; fail=$((fail+1)); fi
  printf 'DOB: 3/12/1984\n' > "$PCR/tests/new.json"
  out=$(cd "$PCR" && git add -A && git commit -q -m fixture2 2>&1); rc=$?
  if [ "$rc" != 0 ] && [[ "$out" == *"tests/new.json:1 dob"* ]]; then echo "  PASS  the same text one folder up is blocked"; pass=$((pass+1));
  else echo "  FAIL  uncovered commit went through (rc=$rc): ${out:0:160}"; fail=$((fail+1)); fi
  rm -rf "$PCR"

  # The real thing: git commit with core.hooksPath pointing at the copy.
  newrepo
  (cd "$PCR" && git config core.hooksPath scripts/hooks)
  printf 'contact: 395.482.1335\n' > "$PCR/README.md"
  out=$(cd "$PCR" && git add -A && git commit -q -m first 2>&1); rc=$?
  if [ "$rc" != 0 ] && [[ "$out" == *"README.md:1 phone"* ]] && [[ "$out" != *"482"* ]] && ! (cd "$PCR" && git rev-parse -q --verify HEAD >/dev/null 2>&1); then
    echo "  PASS  git commit through core.hooksPath is blocked"; pass=$((pass+1))
  else echo "  FAIL  git commit was not blocked (rc=$rc): ${out:0:120}"; fail=$((fail+1)); fi
  printf 'contact: 395-555-0142\n' > "$PCR/README.md"
  out=$(cd "$PCR" && git add -A && git commit -q -m first 2>&1); rc=$?
  if [ "$rc" = 0 ] && (cd "$PCR" && git rev-parse -q --verify HEAD >/dev/null 2>&1); then
    echo "  PASS  the same commit goes through once fixed (hook files included)"; pass=$((pass+1))
  else echo "  FAIL  fixed commit failed (rc=$rc): ${out:0:120}"; fail=$((fail+1)); fi
  rm -rf "$PCR"
fi

echo "=== pre-push ==="
# The push side of the project copy: a work repo with the four hook files in scripts/hooks/ and a
# bare remote. Most cases feed pre-push the ref lines git would; one real git push at the end.
# The model review never calls claude here: PHI_REVIEW_CLAUDE points at a stub that answers
# canned JSON and leaves a trace (cwd, stdin, args) in $M.
if ! git --version >/dev/null 2>&1; then
  echo "  SKIP  pre-push (git not runnable)"
else
  PP=$(mktemp -d); BARE="$PP/remote.git"; R="$PP/work"; M="$PP/model"; mkdir -p "$M"
  Z=0000000000000000000000000000000000000000
  git init -q --bare "$BARE" && git -C "$BARE" symbolic-ref HEAD refs/heads/main
  git init -q "$R"
  (cd "$R" && git symbolic-ref HEAD refs/heads/main && git config user.email t@example.com \
    && git config user.name T && git config commit.gpgsign false && git config core.autocrlf false \
    && git remote add origin "$BARE")
  mkdir -p "$R/scripts/hooks"
  cp "$PCA/phi-check.sh" "$PCA/pre-commit" "$PCA/pre-push" "$PCA/phi-detect.sh" "$R/scripts/hooks/"
  chmod +x "$R/scripts/hooks/"*
  printf 'scripts/\n' > "$R/.git/info/exclude"
  mkstub() { # name body — a model stand-in that records how it was called
    printf '#!/bin/sh\ntouch "%s/called"\npwd > "%s/cwd"\ncat > "%s/stdin"\nprintf "%%s\\n" "$*" > "%s/args"\n%s\n' \
      "$M" "$M" "$M" "$M" "$2" > "$M/$1"
    chmod +x "$M/$1"
  }
  mkstub find.sh "echo '{\"findings\":[{\"loc\":\"talk.md:2\",\"kind\":\"name\"}]}'"
  mkstub fence.sh "printf '%s\\n' 'Here you go:' '\`\`\`json' '{\"findings\": [' '  {\"kind\": \"name\", \"loc\": \"talk.md:2\"}' ']}' '\`\`\`'"
  mkstub none.sh "echo '{\"findings\":[]}'"
  mkstub nologin.sh "echo 'Not logged in · Please run /login'; exit 1"
  mkstub fail.sh "echo 'not logged in' >&2; exit 3"
  mkstub garbage.sh "echo 'I cannot help with that.'"
  mkstub elsewhere.sh "echo '{\"findings\":[{\"loc\":\"talk.md:99\",\"kind\":\"name\"}]}'"
  STUB="$M/find.sh"
  pp() { # name expected_exit needle ref-line — pre-push by hand in $R; never echoes a raw value
    local name="$1" want="$2" needle="$3" out rc
    rm -f "$M/called"
    out=$(cd "$R" && printf '%s\n' "$4" | PHI_REVIEW_CLAUDE="$STUB" sh scripts/hooks/pre-push origin "$BARE" 2>&1); rc=$?
    if [ "$rc" != "$want" ]; then
      echo "  FAIL  $name — expected exit $want, got $rc: ${out:0:140}"; fail=$((fail+1))
    elif [ -n "$needle" ] && [[ "$out" != *"$needle"* ]]; then
      echo "  FAIL  $name — output lacks '$needle': ${out:0:140}"; fail=$((fail+1))
    elif [[ "$out" == *"482-1335"* || "$out" == *"someclinic-invented"* || "$out" == *"Testcase"* || "$out" == *"Testperson"* ]]; then
      echo "  FAIL  $name — the output echoes a raw value: ${out:0:140}"; fail=$((fail+1))
    else
      echo "  PASS  $name"; pass=$((pass+1))
    fi
  }
  called() { # name yes|no — did the last pp run the model stub?
    local got=no; [ -f "$M/called" ] && got=yes
    if [ "$got" = "$2" ]; then echo "  PASS  $1"; pass=$((pass+1)); else echo "  FAIL  $1 — stub called: $got"; fail=$((fail+1)); fi
  }
  co() { (cd "$R" && git checkout -q "$@") >/dev/null 2>&1; }
  cm() { (cd "$R" && git add -A && git commit -q --no-verify -m "$1") >/dev/null 2>&1; }
  sha() { (cd "$R" && git rev-parse "$1"); }

  # main on the remote already holds an old leak; every branch below starts there.
  printf 'hello\n' > "$R/README.md"
  printf 'mail alpha@someclinic-invented.org\n' > "$R/old.md"; cm base
  (cd "$R" && git push -q --no-verify origin main && git remote set-head origin main) >/dev/null 2>&1
  BASE=$(sha HEAD)
  co -b leak; printf 'call (395) 482-1335\n' > "$R/leak.md"; cm leak; LEAK=$(sha HEAD)
  co main; co -b clean; printf 'call (395) 555-0142\n' > "$R/clean.md"; cm clean; CLEAN=$(sha HEAD)
  co main; co --orphan solo; printf 'owner (CL) Testcase, Alpha\n' > "$R/solo.md"
  (cd "$R" && git rm -q --cached old.md README.md && rm -f old.md README.md); cm solo; SOLO=$(sha HEAD)

  pp "regex finding in a pushed commit blocks, masked" 1 "leak.md:1 phone (3…" "refs/heads/leak $LEAK refs/heads/leak $BASE"
  pp "the regex block names git push --no-verify" 1 "git push --no-verify" "refs/heads/leak $LEAK refs/heads/leak $BASE"
  pp "clean push passes" 0 "" "refs/heads/clean $CLEAN refs/heads/clean $BASE"
  pp "new branch (zero remote sha): only commits since origin/HEAD, old leak on main not re-reported" 0 "" "refs/heads/clean $CLEAN refs/heads/clean $Z"
  pp "new branch with a leak blocks" 1 "leak.md:1 phone" "refs/heads/leak $LEAK refs/heads/leak $Z"
  pp "remote tip this clone never fetched → same as a new branch" 0 "" "refs/heads/clean $CLEAN refs/heads/clean 1234567890123456789012345678901234567890"
  (cd "$R" && git remote set-head origin -d) >/dev/null 2>&1
  pp "no origin/HEAD: commits on no remote ref are checked" 1 "leak.md:1 phone" "refs/heads/leak $LEAK refs/heads/leak $Z"
  pp "no origin/HEAD, clean new branch → 0" 0 "" "refs/heads/clean $CLEAN refs/heads/clean $Z"
  (cd "$R" && git remote set-head origin main) >/dev/null 2>&1
  pp "unrelated root commit: checked from the empty tree" 1 "solo.md:1 record-title" "refs/heads/solo $SOLO refs/heads/solo $Z"
  pp "branch delete (zero local sha) → 0" 0 "" "(delete) $Z refs/heads/gone $BASE"
  pp "nothing new (the tip is already on the remote) → 0" 0 "" "refs/heads/other $BASE refs/heads/other $Z"

  # Model review. talk.md line 2 is free text the regex cannot see; line 3 carries phi-ok and
  # line 4 a .phi-allow literal, so neither may reach the model.
  co main; co -b talk
  printf 'meeting notes\ntalked to Jane Testperson about the bill\nfixture Jane Testperson phi-ok\nfront desk: Alpha Frontdesk\n' > "$R/talk.md"
  printf 'Alpha Frontdesk\n' > "$R/.phi-allow"; cm talk; TALK=$(sha HEAD)
  TL="refs/heads/talk $TALK refs/heads/talk $BASE"
  pp "review off: clean regex → 0" 0 "" "$TL"
  called "review off: the model is not called" no
  (cd "$R" && git config bluestep.phiReview true)
  pp "review on + findings → blocks with file:line kind" 1 "talk.md:2 name" "$TL"
  called "review on: the model is called" yes
  if grep -q '^talk.md:2: talked to' "$M/stdin" && ! grep -q 'phi-ok' "$M/stdin" && ! grep -q 'Frontdesk' "$M/stdin"; then
    echo "  PASS  model input: file:line: prefixes, phi-ok and .phi-allow lines left out"; pass=$((pass+1))
  else echo "  FAIL  model input was: $(head -c 200 "$M/stdin")"; fail=$((fail+1)); fi
  case "$(cat "$M/cwd")" in
    "$R"*) echo "  FAIL  the model ran inside the repo"; fail=$((fail+1)) ;;
    *) echo "  PASS  the model runs from a temp folder outside the repo"; pass=$((pass+1)) ;;
  esac
  if grep -q -- '-p --model haiku --tools' "$M/args"; then echo "  PASS  model args: -p --model haiku --tools ..."; pass=$((pass+1));
  else echo "  FAIL  model args were: $(cat "$M/args" | head -c 160)"; fail=$((fail+1)); fi
  pp "the model block gives the fixes and --no-verify" 1 "git push --no-verify" "$TL"
  STUB="$M/fence.sh";     pp "answer in a \`\`\`json fence, keys swapped → still blocks" 1 "talk.md:2 name" "$TL"
  STUB="$M/none.sh";      pp "review on + {\"findings\":[]} → 0" 0 "" "$TL"
  STUB="$M/fail.sh";      pp "model exits non-zero → warns and passes" 0 "model review skipped: claude exited with 3" "$TL"
  STUB="$M/nologin.sh";   pp "not logged in (said on stdout) → the warning says why" 0 "exited with 1 (Not logged in" "$TL"
  STUB="$M/garbage.sh";  pp "unreadable answer → warns and passes" 0 "not the expected JSON" "$TL"
  STUB="$M/elsewhere.sh"; pp "answer names a line that was not sent → warns and passes" 0 "not sent" "$TL"
  STUB="$M/no-such-claude"; pp "PHI_REVIEW_CLAUDE missing → warns and passes" 0 "model review skipped" "$TL"
  STUB="$M/find.sh"
  pp "review on, regex finding → the regex blocks first" 1 "leak.md:1 phone" "refs/heads/leak $LEAK refs/heads/leak $BASE"
  called "review on, regex finding: the model is not called" no
  co main; co -b big
  awk 'BEGIN { for (i = 1; i <= 2000; i++) printf "line %d of a long generated file with plain words in it ok\n", i }' > "$R/big.txt"
  cm big; BIG=$(sha HEAD)
  pp "over the size cap → warns and passes" 0 "over the 102400-byte limit" "refs/heads/big $BIG refs/heads/big $BASE"
  called "over the size cap: the model is not called" no
  (cd "$R" && git config bluestep.phiReview false)

  # The real thing: git push with core.hooksPath pointing at the copy.
  (cd "$R" && git config core.hooksPath scripts/hooks)
  co leak
  out=$(cd "$R" && PHI_REVIEW_CLAUDE="$M/find.sh" git push origin leak 2>&1); rc=$?
  if [ "$rc" != 0 ] && [[ "$out" == *"leak.md:1 phone"* ]] && [[ "$out" != *"482-1335"* ]] && [ -z "$(git -C "$BARE" for-each-ref refs/heads/leak)" ]; then
    echo "  PASS  git push through core.hooksPath is blocked, the remote has no leak branch"; pass=$((pass+1))
  else echo "  FAIL  git push was not blocked (rc=$rc): ${out:0:140}"; fail=$((fail+1)); fi
  co clean
  out=$(cd "$R" && PHI_REVIEW_CLAUDE="$M/find.sh" git push origin clean 2>&1); rc=$?
  if [ "$rc" = 0 ] && [ -n "$(git -C "$BARE" for-each-ref refs/heads/clean)" ]; then
    echo "  PASS  a clean git push goes through"; pass=$((pass+1))
  else echo "  FAIL  clean git push failed (rc=$rc): ${out:0:140}"; fail=$((fail+1)); fi
  rm -rf "$PP"
fi

echo "=== shared copies are the same bytes ==="
# Each plugin installs alone, so a shared script lives once per plugin; gen:check holds the same
# pairs, this keeps the harness honest about what it just tested.
for pair in "plugins/bluestep-tools/hooks/lib/hook-input.sh plugins/phi-guard/hooks/lib/hook-input.sh" \
            "plugins/phi-guard/hooks/lib/phi-detect.sh plugins/bluestep-tools/skills/b6p-setup/assets/phi-guard/phi-detect.sh"; do
  set -- $pair
  if cmp -s "$ROOT/$1" "$ROOT/$2"; then echo "  PASS  $1 = $2"; pass=$((pass+1));
  else echo "  FAIL  $1 and $2 differ — copy one over the other"; fail=$((fail+1)); fi
done

# Every hook script of every plugin (lib/ included) and every shebang asset of every skill, as
# repo paths. The index is the list, so a stray untracked file is not counted.
SCRIPTS=$(cd "$ROOT" && git ls-files plugins | while IFS= read -r f; do
  case "$f" in
    plugins/*/hooks/*.sh) echo "$f" ;;
    plugins/*/skills/*/assets/*) [ "$(head -c 2 "$f")" = '#!' ] && echo "$f" ;;
    plugins/*/mcp/*) [ "$(head -c 2 "$f")" = '#!' ] && echo "$f" ;;
  esac
done)

echo "=== phi-guard markers move together ==="
# /b6p-setup's phi-guard migration refreshes a project's four copies when their line-2 marker is
# below the shipped one, and the plugin's detector is the same bytes as the project's. A bump in
# one file and not the others would leave a project mixed. Every phi-guard asset and every
# phi-detect.sh must carry the marker; any other script that carries one must match too.
M0=$(sed -n 2p "$PCA/phi-check.sh")
case "$M0" in
  "# bluestep-tools phi-guard "[0-9]*) echo "  PASS  plugins/bluestep-tools/skills/b6p-setup/assets/phi-guard/phi-check.sh carries the marker ($M0)"; pass=$((pass+1)) ;;
  *) echo "  FAIL  phi-check.sh line 2 is not a phi-guard marker: $M0"; fail=$((fail+1)) ;;
esac
for f in $SCRIPTS; do
  [ "$f" = plugins/bluestep-tools/skills/b6p-setup/assets/phi-guard/phi-check.sh ] && continue
  m=$(sed -n 2p "$ROOT/$f")
  case "$f" in
    */assets/phi-guard/*|*/phi-detect.sh) ;;
    *) case "$m" in "# bluestep-tools phi-guard "*) ;; *) continue ;; esac ;;
  esac
  if [ "$m" = "$M0" ]; then echo "  PASS  $f marker matches"; pass=$((pass+1));
  else echo "  FAIL  $f line 2 is '$m', expected '$M0'"; fail=$((fail+1)); fi
done

echo "=== pick-cli.sh (which b6p a pull or push of one org needs) ==="
PICK="$ROOT/plugins/bluestep-tools/skills/b6p-push/assets/pick-cli.sh"
PK=$(mktemp -d)
# A pretty-printed store, as b6p writes it: the host of U111 is new.example, of U222 old.example.
cat > "$PK/state.json" <<'STATEEOF'
{
  "b6p:u_cache": {
    "U111": [
      {
        "host": "new.example",
        "lastAccess": 1
      }
    ],
    "U222": [
      {
        "host": "old.example",
        "lastAccess": 2
      }
    ]
  },
  "b6p:script_metadata": { "all": [] }
}
STATEEOF
mkdir -p "$PK/ws/U111/Comp/draft/.git" "$PK/ws/U111/Plain/draft" "$PK/ws/U222/Old/draft" "$PK/ws/U333/Gone/draft"
pk() { # name expected_line expected_exit [env assignments...] -- args...
  local name="$1" want="$2" wantrc="$3"; shift 3
  local envs=()
  while [ "$1" != "--" ]; do envs+=("$1"); shift; done
  shift
  local out rc
  out=$(env B6P_STATE_FILE="$PK/state.json" "${envs[@]}" bash "$PICK" "$@" 2>&1); rc=$?
  if [ "$rc" = "$wantrc" ] && [[ "$out" == $want ]]; then echo "  PASS  $name"; pass=$((pass+1))
  else echo "  FAIL  $name — exit $rc (want $wantrc), output: $out (want $want)"; fail=$((fail+1)); fi
}
pk "pull: an org on the release → b6p" "b6p bk.example 26.11.17.01" 0 B6P_SERVER_VERSION=26.11.17.01 -- --url "https://bk.example/files/12/draft/"
pk "pull: the first release that carries it → b6p" "b6p bk.example 26.11.17.00" 0 B6P_SERVER_VERSION=26.11.17.00 -- --url "https://bk.example/files/12/draft/"
pk "pull: an org without it → b6p-legacy" "b6p-legacy ta.example 26.10.26.13" 0 B6P_SERVER_VERSION=26.10.26.13 -- --url "https://ta.example/files/9/draft/"
pk "pull: the release before it → b6p-legacy" "b6p-legacy ta.example 26.11.16.99" 0 B6P_SERVER_VERSION=26.11.16.99 -- --url "https://ta.example/files/9/draft/"
pk "pull: a version that is not a release tag → ask" "ask bk.example not-a-release-tag:dev" 2 B6P_SERVER_VERSION=dev -- --url "https://bk.example/files/12/draft/"
pk "push: a draft that is a git clone → b6p, no lookup" "b6p - git-clone" 0 B6P_SERVER_VERSION=26.10.26.13 -- --folder "$PK/ws/U111/Comp"
pk "push: a 0.8 folder on an org with the release → b6p (it will ask to switch)" "b6p new.example 26.11.17.01" 0 B6P_SERVER_VERSION=26.11.17.01 -- --folder "$PK/ws/U111/Plain"
pk "push: a 0.8 folder on an org without it → b6p-legacy" "b6p-legacy old.example 26.10.26.13" 0 B6P_SERVER_VERSION=26.10.26.13 -- --folder "$PK/ws/U222/Old"
pk "push: backslash path to the folder → host found" "b6p-legacy old.example 26.10.26.13" 0 B6P_SERVER_VERSION=26.10.26.13 -- --folder "$(printf '%s' "$PK/ws/U222/Old" | tr '/' '\\')"
pk "push: a unit with no host in the store → ask" "ask - U333 has no host in*" 2 B6P_SERVER_VERSION=26.11.17.01 -- --folder "$PK/ws/U333/Gone"
pk "push: no U###### in the path → ask" "ask - no U###### folder in the path*" 2 B6P_SERVER_VERSION=26.11.17.01 -- --folder "$PK/ws"
pk "no store file → ask" "ask - no b6p store at*" 2 B6P_SERVER_VERSION=26.11.17.01 B6P_STATE_FILE="$PK/none.json" -- --folder "$PK/ws/U222/Old"
pk "bad arguments → usage, exit 64" "usage:*" 64 -- --host x
rm -rf "$PK"

echo "=== exec bits in the index ==="
# Claude Code runs the source scripts directly; an edit from Windows over a UNC path has reset
# a mode to 100644 before. core.fileMode may be off, so ask the index, not the filesystem.
for f in $SCRIPTS; do
  mode=$(cd "$ROOT" && git ls-files -s "$f" | cut -c1-6)
  if [ "$mode" = 100755 ]; then echo "  PASS  $f is 100755"; pass=$((pass+1));
  else echo "  FAIL  $f is $mode in the index — git update-index --chmod=+x"; fail=$((fail+1)); fi
done

echo "=== Cursor preToolUse wrapper (generated) ==="
# The wrapper is generated into dist/cursor by npm run gen; these cases pin its contract:
# tool-name filter, deny JSON, and fail-closed on everything it can see.
W="$ROOT/dist/cursor/bluestep-tools/hooks/block-generated-files-cursor.sh"
jc() { "$PY" -c 'import json,sys; print(json.dumps({"tool_name":sys.argv[1],"tool_input":{sys.argv[2]:sys.argv[3]}}))' "$1" "$2" "$3"; }
perm() { "$PY" -c 'import json,sys; print(json.load(sys.stdin)["permission"])' 2>/dev/null || echo INVALID_JSON; }
c() { # name expected_permission output
  if [ "$3" = "$2" ]; then echo "  PASS  $1"; pass=$((pass+1)); else echo "  FAIL  $1 — expected $2, got $3"; fail=$((fail+1)); fi
}
if [ ! -f "$W" ]; then
  echo "  FAIL  $W missing — run npm run gen"; fail=$((fail+1))
else
  c "Write declarations (backslashes) → deny" deny "$(jc Write path 'C:\p\declarations\B.d.ts' | sh "$W" | perm)"
  c "Write target_file declarations → deny" deny "$(jc Write target_file 'src/declarations/Foo.d.ts' | sh "$W" | perm)"
  c "StrReplace Globals.d.ts → deny" deny "$(jc StrReplace file_path '/p/Globals.d.ts' | sh "$W" | perm)"
  c "apply_patch declarations → deny (filter is case-insensitive)" deny "$(jc apply_patch path 'declarations/x.ts' | sh "$W" | perm)"
  c "Delete B.d.ts → deny" deny "$(jc Delete path '/p/B.d.ts' | sh "$W" | perm)"
  c "Write app.ts → allow" allow "$(jc Write path 'src/app.ts' | sh "$W" | perm)"
  c "Read declarations → allow (not an edit tool)" allow "$(jc Read path 'declarations/B.d.ts' | sh "$W" | perm)"
  c "Shell → allow" allow "$(jc Shell command 'rm declarations/B.d.ts' | sh "$W" | perm)"
  c "pretty-printed payload (newline after the colon) → deny" deny "$(printf '{"tool_name":\n  "Write",\n  "tool_input": {"path": "x/declarations/a.ts"}}' | sh "$W" | perm)"
  c "quote in the path → deny, valid JSON" deny "$(jc Write path 'x/declarations/a "q".ts' | sh "$W" | perm)"
  c "control char in the path → deny, valid JSON" deny "$(jc Write path "$(printf 'x/declarations/a\001b.ts')" | sh "$W" | perm)"
  c "invalid JSON on an edit → deny" deny "$(printf '{"tool_name":"Write","tool_input":{"path":"src/app.ts"' | sh "$W" | perm)"
  c "empty stdin → deny" deny "$(: | sh "$W" | perm)"
  WT=$(mktemp -d); cp -r "$(dirname "$W")"/. "$WT/"
  chmod -x "$WT/shared/block-generated-files.sh"
  c "shared script without exec bit → still deny on declarations" deny "$(jc Write path '/p/declarations/x.ts' | sh "$WT/block-generated-files-cursor.sh" | perm)"
  rm -f "$WT/shared/block-generated-files.sh"
  c "shared script missing → deny" deny "$(jc Write path 'src/app.ts' | sh "$WT/block-generated-files-cursor.sh" | perm)"
  rm -rf "$WT"
  out=$(jc Write path 'src/app.ts' | env -i PATH="$TMPD" "$(command -v sh)" "$W" 2>/dev/null); rc=$?
  c "no tools on PATH → deny (not allow)" deny "$(printf '%s' "$out" | "$PY" -c 'import json,sys; print(json.load(sys.stdin)["permission"])' 2>/dev/null || echo "INVALID_JSON_or_rc=$rc")"
fi

echo "=== Codex token-guard wrapper (generated; fails closed) ==="
CW="$ROOT/dist/codex/bluestep-tools/hooks/token-guard-codex.sh"
CR="$ROOT/dist/codex/bluestep-tools"
dec() { "$PY" -c 'import json,sys
t=sys.stdin.read()
if not t.strip(): print("allow")
else:
  try: print(json.loads(t)["hookSpecificOutput"]["permissionDecision"])
  except Exception: print("INVALID_JSON")' 2>/dev/null; }
cj() { "$PY" -c 'import json,sys; print(json.dumps({"tool_name":"Bash","tool_input":{"command":sys.argv[1]}}))' "$1"; }
if [ ! -f "$CW" ]; then
  echo "  FAIL  $CW missing — run npm run gen"; fail=$((fail+1))
else
  c "b6p auth mcp-headers → deny" deny "$(cj 'b6p auth mcp-headers' | PLUGIN_ROOT="$CR" sh "$CW" | dec)"
  c "ls → allow (nothing on stdout)" allow "$(cj 'ls -la' | PLUGIN_ROOT="$CR" sh "$CW" | dec)"
  c "empty stdin → deny" deny "$(: | PLUGIN_ROOT="$CR" sh "$CW" | dec)"
  WT=$(mktemp -d); mkdir -p "$WT/hooks"; cp "$CW" "$WT/hooks/"
  c "shared script missing → deny" deny "$(cj 'ls' | PLUGIN_ROOT="$WT" sh "$WT/hooks/token-guard-codex.sh" | dec)"
  rm -rf "$WT"
  case "$(uname -s)" in
    MINGW* | MSYS* | CYGWIN*) echo "  SKIP  no-jq case (Git Bash copies on ln -s)" ;;
    *)
      NJ=$(mktemp -d)
      for tool in bash sh cat tr sed dirname node; do p=$(type -P "$tool") && ln -s "$p" "$NJ/$tool"; done
      if [ -e "$NJ/node" ]; then
        c "no jq on PATH, node there → still deny" deny "$(cj 'b6p auth mcp-headers' | env -i PATH="$NJ" PLUGIN_ROOT="$CR" "$NJ/sh" "$CW" | dec)"
      else echo "  SKIP  no-jq case (no node on this machine)"; fi
      rm -f "$NJ/node"
      c "no jq, python or node → deny (the shared script blocks)" deny "$(cj 'ls' | env -i PATH="$NJ" PLUGIN_ROOT="$CR" "$NJ/sh" "$CW" | dec)"
      rm -rf "$NJ" ;;
  esac
fi

echo "=== Codex edit wrapper (generated; apply_patch, fails closed on an edit, no jq needed) ==="
CE="$ROOT/dist/codex/bluestep-tools/hooks/block-generated-files-codex.sh"
# pj tool key value -> a hook payload; a literal \n in the value becomes a newline (patch text).
pj() { "$PY" -c 'import json,sys; print(json.dumps({"tool_name":sys.argv[1],"tool_input":{sys.argv[2]:sys.argv[3].replace("\\n","\n")}}))' "$1" "$2" "$3"; }
ce() { PLUGIN_ROOT="$CR" sh "$CE" | dec; }
if [ ! -f "$CE" ]; then
  echo "  FAIL  $CE missing — run npm run gen"; fail=$((fail+1))
else
  c "apply_patch Add File declarations/ → deny" deny "$(pj apply_patch command '*** Begin Patch\n*** Add File: declarations/demo.d.ts\n+export type Demo = 1;\n*** End Patch' | ce)"
  c "apply_patch Update File src/ → allow" allow "$(pj apply_patch command '*** Begin Patch\n*** Update File: src/app.ts\n@@\n const a = 1;\n+// two\n*** End Patch' | ce)"
  c "apply_patch, second of two files is generated → deny" deny "$(pj apply_patch command '*** Begin Patch\n*** Update File: src/app.ts\n@@\n+x\n*** Update File: U1/Comp/declarations/B.d.ts\n@@\n+y\n*** End Patch' | ce)"
  c "apply_patch Delete File B.d.ts → deny" deny "$(pj apply_patch command '*** Begin Patch\n*** Delete File: U1/Comp/B.d.ts\n*** End Patch' | ce)"
  c "apply_patch Move to declarations/ → deny" deny "$(pj apply_patch command '*** Begin Patch\n*** Update File: src/a.ts\n*** Move to: declarations/a.ts\n@@\n+y\n*** End Patch' | ce)"
  c "apply_patch with quotes, backslashes and a tab in the text → allow (payload stays valid JSON)" allow "$(pj apply_patch command "$(printf '*** Begin Patch\\n*** Add File: src/q.ts\\n+const s = "a\\\\b\tc";\\n*** End Patch')" | ce)"
  c "apply_patch with the patch under input (not command) → deny" deny "$(pj apply_patch input '*** Begin Patch\n*** Add File: declarations/x.d.ts\n+x\n*** End Patch' | ce)"
  c "apply_patch with no file header → deny" deny "$(pj apply_patch command 'not a patch' | ce)"
  c "truncated apply_patch JSON → deny" deny "$(printf '{"tool_name":"apply_patch","tool_input":{"command":"*** Begin' | ce)"
  c "Write declarations (backslashes) → deny" deny "$(pj Write file_path 'C:\p\U1\Comp\declarations\B.d.ts' | ce)"
  c "Write app.ts → allow" allow "$(pj Write file_path 'src/app.ts' | ce)"
  c "Bash call → allow (not an edit)" allow "$(pj Bash command 'echo "Write" declarations/B.d.ts' | ce)"
  c "empty stdin → allow (not known to be an edit)" allow "$(: | ce)"
  WT=$(mktemp -d); mkdir -p "$WT/hooks"; cp "$CE" "$WT/hooks/"
  c "shared script missing, an edit → deny" deny "$(pj apply_patch command '*** Begin Patch\n*** Add File: src/a.ts\n+x\n*** End Patch' | PLUGIN_ROOT="$WT" sh "$WT/hooks/block-generated-files-codex.sh" | dec)"
  c "shared script missing, not an edit → allow" allow "$(pj Bash command 'ls' | PLUGIN_ROOT="$WT" sh "$WT/hooks/block-generated-files-codex.sh" | dec)"
  rm -rf "$WT"
  case "$(uname -s)" in
    MINGW* | MSYS* | CYGWIN*) echo "  SKIP  no-parser cases (Git Bash copies on ln -s)" ;;
    *)
      NJ=$(mktemp -d)
      for tool in bash sh cat tr sed awk dirname node; do p=$(type -P "$tool") && ln -s "$p" "$NJ/$tool"; done
      if [ -e "$NJ/node" ]; then
        c "no jq on PATH, node there → still deny on declarations/" deny "$(pj apply_patch command '*** Begin Patch\n*** Add File: declarations/x.d.ts\n+x\n*** End Patch' | env -i PATH="$NJ" PLUGIN_ROOT="$CR" "$NJ/sh" "$CE" | dec)"
      else echo "  SKIP  no-jq case (no node on this machine)"; fi
      rm -f "$NJ/node"
      c "no jq, python or node, an edit → deny (not allow)" deny "$(pj apply_patch command '*** Begin Patch\n*** Add File: src/a.ts\n+x\n*** End Patch' | env -i PATH="$NJ" PLUGIN_ROOT="$CR" "$NJ/sh" "$CE" | dec)"
      c "no jq, python or node, not an edit → allow" allow "$(pj Bash command 'ls' | env -i PATH="$NJ" PLUGIN_ROOT="$CR" "$NJ/sh" "$CE" | dec)"
      rm -rf "$NJ" ;;
  esac
  # Parser cases that run in Git Bash too: the fakes are shell scripts, never ln -s. BP is a PATH
  # with the shell tools and no jq, python or node (Git's own /usr/bin on Windows).
  BPD=""
  case "$(uname -s)" in
    MINGW* | MSYS* | CYGWIN*) BP="/usr/bin:/bin" ;;
    *)
      BPD=$(mktemp -d); BP=$BPD
      for tool in bash sh cat tr sed awk dirname; do p=$(type -P "$tool") && ln -s "$p" "$BPD/$tool"; done ;;
  esac
  BPHAS=""
  for tool in jq python3 python node; do (PATH="$BP"; type -P "$tool" >/dev/null 2>&1) && BPHAS=$tool; done
  if [ -n "$BPHAS" ]; then
    echo "  SKIP  parser-order cases ($BPHAS is in $BP)"
  else
    cw() { PATH="$1" PLUGIN_ROOT="$CR" sh "$CE"; }   # the wrapper under PATH $1
    # A python3 that does not run (a Store alias) ahead of a real one on PATH: the real one
    # reads the call, and the shared script gets it too. With no real one, the deny says why.
    AL=$(mktemp -d); RP=$(mktemp -d); SB=$(mktemp -d)
    printf '#!/bin/sh\necho "Python was not found" >&2\nexit 9009\n' > "$AL/python3"; chmod +x "$AL/python3"
    printf '#!/bin/sh\nexec "%s" "$@"\n' "$PY" > "$RP/python3"; chmod +x "$RP/python3"
    c "broken python3 ahead of a real one → still deny on declarations/" deny "$(pj apply_patch command '*** Begin Patch\n*** Add File: declarations/x.d.ts\n+x\n*** End Patch' | cw "$BP:$AL:$RP" | dec)"
    c "broken python3 ahead of a real one → src/ edit allowed" allow "$(pj apply_patch command '*** Begin Patch\n*** Add File: src/a.ts\n+x\n*** End Patch' | cw "$BP:$AL:$RP" | dec)"
    WHYMSG=$(pj apply_patch command '*** Begin Patch\n*** Add File: src/a.ts\n+x\n*** End Patch' | cw "$BP:$AL")
    case "$WHYMSG" in
      *"jq is not on PATH"*"$AL/python3 does not run"*"node is not on PATH"*) c "no working parser → the deny names each one and how it failed" ok ok ;;
      *) c "no working parser → the deny names each one and how it failed" ok "$WHYMSG" ;;
    esac
    # The working parser's folder also holds a bash that fails (WindowsApps: a Store Python next
    # to bash.exe, the WSL launcher). The shared script must still run with the real bash, both
    # when that parser is the first copy and when it sits behind a broken one.
    cp "$RP/python3" "$SB/python3"; printf '#!/bin/sh\nexit 127\n' > "$SB/bash"; chmod +x "$SB/python3" "$SB/bash"
    c "a failing bash beside the working parser → src/ edit allowed" allow "$(pj apply_patch command '*** Begin Patch\n*** Add File: src/a.ts\n+x\n*** End Patch' | cw "$BP:$SB" | dec)"
    c "a failing bash beside the working parser, behind a broken one → src/ edit allowed" allow "$(pj apply_patch command '*** Begin Patch\n*** Add File: src/a.ts\n+x\n*** End Patch' | cw "$BP:$AL:$SB" | dec)"
    c "a failing bash beside the working parser, behind a broken one → still deny on declarations/" deny "$(pj apply_patch command '*** Begin Patch\n*** Add File: declarations/x.d.ts\n+x\n*** End Patch' | cw "$BP:$AL:$SB" | dec)"
    rm -rf "$AL" "$RP" "$SB"
    # Git Bash rewrites the arguments of a native jq.exe (the "/" of the slash filter became the
    # Git folder, so declarations\ was allowed). Every jq call in hook-input.sh must carry the two
    # variables that turn that off: this jq refuses to run without them, and it is the only parser.
    RJ=$(type -P jq)
    if [ -n "$RJ" ]; then
      FJ=$(mktemp -d)
      printf '#!/bin/sh\n[ "$MSYS_NO_PATHCONV" = 1 ] && [ "$MSYS2_ARG_CONV_EXCL" = "*" ] || exit 97\nexec "%s" "$@"\n' "$RJ" > "$FJ/jq"; chmod +x "$FJ/jq"
      for hk in "$H/block-generated-files.sh" "$CR/hooks/shared/block-generated-files.sh"; do
        JOUT=$(j file_path 'C:\x\U1\Comp\declarations\index.d.ts' | PATH="$FJ:$BP" bash "$hk" 2>&1); JRC=$?
        case "$JRC:$JOUT" in
          2:*"C:/x/U1/Comp/declarations/index.d.ts"*) c "jq is the only parser → declarations\\ blocked, path read with conversion off (${hk#"$ROOT/"})" ok ok ;;
          *) c "jq is the only parser → declarations\\ blocked, path read with conversion off (${hk#"$ROOT/"})" ok "exit $JRC: ${JOUT:0:120}" ;;
        esac
      done
      JOUT=$(j file_path 'C:\x\U1\Comp\draft\scripts\app.ts' | PATH="$FJ:$BP" bash "$H/block-generated-files.sh" 2>&1); JRC=$?
      c "jq is the only parser → app.ts (backslashes) allowed" 0 "$JRC"
      rm -rf "$FJ"
    else echo "  SKIP  jq conversion cases (no jq on this machine)"; fi
  fi
  [ -z "$BPD" ] || rm -rf "$BPD"
  PGW="$ROOT/dist/codex/phi-guard/hooks/phi-guard-codex.sh"
  NB=$(mktemp -d)
  c "phi-guard wrapper: apply_patch outside a B6P project → allow" allow "$(cd "$NB" && pj apply_patch command '*** Begin Patch\n*** Add File: notes.md\n+hello\n*** End Patch' | PLUGIN_ROOT="$ROOT/dist/codex/phi-guard" sh "$PGW" | dec)"
  # phi-guard's Bash check runs through its own shell wrapper (the edit wrapper ignores Bash).
  PGB="$ROOT/dist/codex/phi-guard/hooks/phi-guard-bash-codex.sh"
  P6=$(mktemp -d); mkdir -p "$P6/U123456"
  if [ ! -f "$PGB" ]; then echo "  FAIL  $PGB missing — run npm run gen"; fail=$((fail+1)); else
    c "phi-guard Bash wrapper: echo of a phone into a file in a B6P project → deny" deny "$(cd "$P6" && pj Bash command 'echo "(395) 482-1335" > notes.md' | PLUGIN_ROOT="$ROOT/dist/codex/phi-guard" sh "$PGB" | dec)"
    c "phi-guard Bash wrapper: ls in a B6P project → allow" allow "$(cd "$P6" && pj Bash command 'ls -la' | PLUGIN_ROOT="$ROOT/dist/codex/phi-guard" sh "$PGB" | dec)"
    c "phi-guard Bash wrapper: outside a B6P project → allow" allow "$(cd "$NB" && pj Bash command 'echo "(395) 482-1335" > notes.md' | PLUGIN_ROOT="$ROOT/dist/codex/phi-guard" sh "$PGB" | dec)"
  fi
  rm -rf "$P6"
  rmdir "$NB" 2>/dev/null
fi

echo "=== Codex hooks.json commands (generated; one string for sh and for PowerShell) ==="
# The command strings exactly as Codex gets them. A POSIX shell runs them with sh -c; Codex on
# Windows runs them with powershell.exe -NoProfile -Command, where "sh" is not on PATH.
hcmd() { "$PY" -c 'import json,sys; print(json.load(open(sys.argv[1]))["hooks"]["PreToolUse"][int(sys.argv[2])]["hooks"][0]["command"])' "$CR/hooks/hooks.json" "$1"; }
EDIT_CMD=$(hcmd 0); SHELL_CMD=$(hcmd 1)
c "sh: token-guard command, b6p auth mcp-headers → deny" deny "$(cj 'b6p auth mcp-headers' | PLUGIN_ROOT="$CR" sh -c "$SHELL_CMD" 2>/dev/null | dec)"
c "sh: token-guard command, ls → allow" allow "$(cj 'ls -la' | PLUGIN_ROOT="$CR" sh -c "$SHELL_CMD" 2>/dev/null | dec)"
c "sh: edit command, apply_patch declarations/ → deny" deny "$(pj apply_patch command '*** Begin Patch\n*** Add File: declarations/demo.d.ts\n+x\n*** End Patch' | PLUGIN_ROOT="$CR" sh -c "$EDIT_CMD" 2>/dev/null | dec)"
case "$(uname -s)" in
  MINGW* | MSYS* | CYGWIN*)
    if command -v powershell.exe >/dev/null 2>&1; then
      # PATH without Git's usr/bin, as Codex gives it to a hook: the .cmd launcher must find sh.exe.
      PSPATH="$(dirname "$(command -v powershell.exe)"):/c/WINDOWS/system32:/c/WINDOWS"
      for tool in node python; do p=$(command -v "$tool" 2>/dev/null) && PSPATH="$PSPATH:$(dirname "$p")"; done
      CRW=$(cygpath -w "$CR")
      psrun() { PATH="$PSPATH" PLUGIN_ROOT="$CRW" powershell.exe -NoProfile -Command "$1" 2>/dev/null | dec; }
      c "PowerShell: token-guard command, b6p auth mcp-headers → deny" deny "$(cj 'b6p auth mcp-headers' | psrun "$SHELL_CMD")"
      c "PowerShell: token-guard command, ls → allow" allow "$(cj 'ls -la' | psrun "$SHELL_CMD")"
      c "PowerShell: edit command, apply_patch declarations/ → deny" deny "$(pj apply_patch command '*** Begin Patch\n*** Add File: declarations/demo.d.ts\n+x\n*** End Patch' | psrun "$EDIT_CMD")"
      c "PowerShell: edit command, apply_patch src/ → allow" allow "$(pj apply_patch command '*** Begin Patch\n*** Add File: src/a.ts\n+x\n*** End Patch' | psrun "$EDIT_CMD")"
      out=$(cj 'ls' | PATH="$PSPATH" PLUGIN_ROOT="$CRW" powershell.exe -NoProfile -Command "sh -c 'true'" 2>/dev/null); rc=$?
      c "PowerShell: a bare sh command fails there (why the launcher exists)" 1 "$rc"
    else echo "  SKIP  PowerShell cases (no powershell.exe)"; fi ;;
  *) echo "  SKIP  PowerShell cases (not Windows)" ;;
esac

echo "=== canary.sh (SessionStart) ==="
NUDGE=$(mktemp -d); mkdir -p "$NUDGE/U123456"
out=$(cd "$NUDGE" && printf '{"hook_event_name":"SessionStart","source":"startup"}' | bash "$H/canary.sh" 2>/dev/null); rc=$?
if [ "$rc" = 0 ] && [[ "$out" == *"/b6p-setup"* ]]; then echo "  PASS  nudge: U######/ and no AGENTS.md → one stdout line, exit 0"; pass=$((pass+1)); else echo "  FAIL  nudge: expected the /b6p-setup line, exit 0 — got rc=$rc: ${out:0:80}"; fail=$((fail+1)); fi
printf '# rules\n\n- keep it short\n' > "$NUDGE/CLAUDE.md"
out=$(cd "$NUDGE" && printf '{"hook_event_name":"SessionStart","source":"startup"}' | bash "$H/canary.sh" 2>/dev/null); rc=$?
if [ "$rc" = 0 ] && [ -z "$out" ]; then echo "  PASS  nudge: U######/ with a populated CLAUDE.md and no AGENTS.md → silent"; pass=$((pass+1)); else echo "  FAIL  nudge: expected silence with CLAUDE.md — got rc=$rc: ${out:0:80}"; fail=$((fail+1)); fi
rm -f "$NUDGE/CLAUDE.md"; touch "$NUDGE/AGENTS.md"
out=$(cd "$NUDGE" && printf '{"hook_event_name":"SessionStart","source":"startup"}' | bash "$H/canary.sh" 2>/dev/null); rc=$?
if [ "$rc" = 0 ] && [ -z "$out" ]; then echo "  PASS  nudge: U######/ with AGENTS.md → silent"; pass=$((pass+1)); else echo "  FAIL  nudge: expected silence — got rc=$rc: ${out:0:80}"; fail=$((fail+1)); fi
rm -rf "$NUDGE"
PLAIN=$(mktemp -d); mkdir -p "$PLAIN/src"; : > "$PLAIN/package.json"
out=$(cd "$PLAIN" && printf '{"hook_event_name":"SessionStart","source":"startup"}' | bash "$H/canary.sh" 2>/dev/null); rc=$?
if [ "$rc" = 0 ] && [ -z "$out" ]; then echo "  PASS  nudge: non-B6P folder (no U######/) → silent"; pass=$((pass+1)); else echo "  FAIL  nudge: expected silence in a non-B6P folder — got rc=$rc: ${out:0:80}"; fail=$((fail+1)); fi
rm -rf "$PLAIN"
out=$(printf '{"hook_event_name":"SessionStart","source":"startup"}' | bash "$H/canary.sh" 2>&1); rc=$?
if [ "$rc" = 0 ] && [ -z "$out" ]; then echo "  PASS  parser present: silent, exit 0"; pass=$((pass+1));
else echo "  FAIL  parser present gave exit $rc, output '${out:0:80}'"; fail=$((fail+1)); fi
TMPD=$(mktemp -d)
out=$(printf '{"hook_event_name":"SessionStart","source":"startup"}' | env -i PATH="$TMPD" "$BASH_BIN" "$H/canary.sh" 2>&1 >/dev/null); rc=$?
lines=$(printf '%s' "$out" | grep -c .)
if [ "$rc" = 1 ] && [ "$lines" = 1 ]; then
  echo "  PASS  no parser on PATH: one stderr line, exit 1 (non-blocking)"; pass=$((pass+1))
  echo "        ${out:0:95}..."
else
  echo "  FAIL  no parser gave exit $rc with $lines stderr line(s) (want 1 and 1)"; echo "        ${out:0:120}"; fail=$((fail+1))
fi
rmdir "$TMPD" 2>/dev/null

echo "=== compact-reminder.sh (SessionStart, compact) ==="
cr() { # name dir expected(line|silent) [CLAUDE_PROJECT_DIR]
  local out rc got
  # CLAUDE_PROJECT_DIR is always set (empty = unset for the hook), so a run inside Claude Code
  # cannot leak the real project folder into these cases.
  out=$(cd "$2" && printf '{"hook_event_name":"SessionStart","source":"compact"}' | CLAUDE_PROJECT_DIR="${4:-}" bash "$H/compact-reminder.sh" 2>&1); rc=$?
  if [ "$rc" != 0 ]; then got="exit $rc"; elif [ -z "$out" ]; then got=silent; elif [ "$(printf '%s\n' "$out" | grep -c .)" = 1 ] && [[ "$out" == *"bluestep-reference"* ]]; then got=line; else got="other: ${out:0:60}"; fi
  if [ "$got" = "$3" ]; then echo "  PASS  $1"; pass=$((pass+1)); else echo "  FAIL  $1 — expected $3, got $got"; fail=$((fail+1)); fi
}
CRD=$(mktemp -d); mkdir -p "$CRD/U123456"
cr "U######/ folder → one stdout line, exit 0" "$CRD" line
cr "run from inside U######/ with CLAUDE_PROJECT_DIR at the root → one line" "$CRD/U123456" line "$CRD"
cr "run from inside U######/ with no CLAUDE_PROJECT_DIR → silent (cwd is not the root)" "$CRD/U123456" silent
rmdir "$CRD/U123456"; printf '# rules\n<!-- bluestep-tools rules-template 5 -->\n' > "$CRD/AGENTS.md"
cr "AGENTS.md with the rules-template marker → one line" "$CRD" line
printf '# some other project rules\n' > "$CRD/AGENTS.md"
cr "AGENTS.md without the marker, no unit folder → silent" "$CRD" silent
rm -f "$CRD/AGENTS.md"
cr "empty non-B6P folder → silent" "$CRD" silent
rm -rf "$CRD"

# The phi-guard nudge. It reads the sibling plugin folder only in the marketplace cache layout
# .../plugins/cache/<marketplace>/<plugin>/<version>/, so the cases build that layout in a temp
# folder with a copy of canary.sh and its lib/. The project is a folder with the git check copied in.
CC=$(mktemp -d); CR="$CC/plugins/cache/bluestep/bluestep-tools/0.42.0"
mkdir -p "$CR/hooks"; cp "$H/canary.sh" "$CR/hooks/"; cp -r "$H/lib" "$CR/hooks/"
PJ=$(mktemp -d); mkdir -p "$PJ/scripts/hooks"; cp "$PCA/phi-check.sh" "$PJ/scripts/hooks/"; : > "$PJ/AGENTS.md"
cn() { # name expected(line|silent) plugin_root canary_script — runs in $PJ
  local out rc got
  out=$(cd "$PJ" && printf '{"hook_event_name":"SessionStart","source":"startup"}' | CLAUDE_PLUGIN_ROOT="$3" bash "$4" 2>&1); rc=$?
  if [ "$rc" = 0 ] && [ -z "$out" ]; then got=silent
  elif [ "$rc" = 0 ] && [[ "$out" == *"phi-guard@bluestep"* ]] && [ "$(printf '%s\n' "$out" | grep -c .)" = 1 ]; then got=line
  else got="exit $rc: ${out:0:80}"; fi
  if [ "$got" = "$2" ]; then echo "  PASS  $1"; pass=$((pass+1)); else echo "  FAIL  $1 — expected $2, got $got"; fail=$((fail+1)); fi
}
cn "phi-guard nudge: git check, no .phi-allow, phi-guard not installed → one line, exit 0" line "$CR" "$CR/hooks/canary.sh"
if command -v cygpath >/dev/null 2>&1; then
  # Git Bash: Claude Code hands the plugin root over as C:\...\plugins\cache\...
  cn "phi-guard nudge: a Windows backslash plugin root is the cache layout too" line "$(cygpath -w "$CR")" "$CR/hooks/canary.sh"
else
  cn "phi-guard nudge: a plugin root with a trailing slash is the cache layout too" line "$CR/" "$CR/hooks/canary.sh"
fi
printf '# no client data here\n *  \r\n' > "$PJ/.phi-allow"
cn "phi-guard nudge: a * line in .phi-allow (edge blanks, CRLF) → silent" silent "$CR" "$CR/hooks/canary.sh"
printf '# a * in a comment is not the switch\n(395) 555-0142\n' > "$PJ/.phi-allow"
cn "phi-guard nudge: .phi-allow without a * line → still one line" line "$CR" "$CR/hooks/canary.sh"
rm -f "$PJ/.phi-allow"
mkdir -p "$CC/plugins/cache/bluestep/phi-guard/0.1.0"
cn "phi-guard nudge: sibling phi-guard in the cache → silent" silent "$CR" "$CR/hooks/canary.sh"
rm -rf "$CC/plugins/cache/bluestep/phi-guard"
cn "phi-guard nudge: a checkout root (dev install) → silent" silent "$ROOT/plugins/bluestep-tools" "$H/canary.sh"
rm -f "$PJ/scripts/hooks/phi-check.sh"
cn "phi-guard nudge: no git check in the project → silent" silent "$CR" "$CR/hooks/canary.sh"
rm -rf "$CC" "$PJ"

echo "=== change-log.sh (never blocks, never prints; logs writes in an enabled workspace) ==="
# Payloads match the PostToolUse shapes measured live (org-promote spec, prove-out task 1).
natpath() { if command -v cygpath >/dev/null 2>&1; then cygpath -w "$1"; else printf '%s' "$1"; fi; }
pl() { # kind cwd [arg...] -> one PostToolUse payload on stdout
  "$PY" - "$@" <<'PYEOF'
import json, sys
kind, cwd = sys.argv[1], sys.argv[2]
a = sys.argv[3:]
base = {"session_id": "s-test", "cwd": cwd, "hook_event_name": "PostToolUse"}
gw = "mcp__plugin_bluestep-tools_bluestep-gateway__invoke_org_tool"
def text(o): return [{"type": "text", "text": json.dumps(o)}]
if kind == "gw_read":
    d = {"tool_name": gw, "tool_input": {"org": a[0], "tool": a[1] if len(a) > 1 else "list_record_types", "arguments": {}},
         "tool_response": text({"data": {"items": []}})}
elif kind == "gw_write":
    d = {"tool_name": gw, "tool_input": {"org": a[0], "tool": "option_list", "arguments": {"name": "zz list", "items": ["x"]}},
         "tool_response": text({"data": {"listOptions": {"topId": "1000012___9", "version": 2}}})}
elif kind == "gw_error":
    d = {"tool_name": gw, "tool_input": {"org": a[0], "tool": "update_script", "arguments": {"scriptId": "654015___1"}},
         "tool_response": text({"error": "refused"})}
elif kind == "b6p":
    tool, cmd, pushed = a[0], a[1], a[2] == "true"
    # b6p 1.0 --json: publishedSha is set only when a snapshot (--snapshot, or --message alone) published.
    snap = "--snapshot" in cmd or "--message" in cmd
    out = "[WARN] noise\n" + json.dumps({"pushed": pushed, "commitSha": "c" * 40 if pushed else None,
        "publishedSha": "p" * 40 if pushed and snap else None, "publishError": None, "publishRefusal": None,
        "switchedToGit": False, "route": {"mode": "server-build"}, "snapshotRefused": None,
        "buildCommitSha": "b" * 40 if pushed else None, "buildVouched": True, "buildError": None,
        "buildFastForward": {"state": "fast-forwarded"}, "typeCheckDiagnostics": 0, "typeCheckErrors": [],
        "error": None if pushed else {"kind": "NOTHING_PUSHED", "message": "Nothing was pushed.", "howTo": ""}}, indent=2)
    if len(a) > 3: out += "\n" + a[3] + "\n"
    d = {"tool_name": tool, "tool_input": {"command": cmd}, "tool_response": {"stdout": out, "stderr": ""}}
elif kind == "b6p_legacy":
    # b6p 0.8.2 (b6p-legacy) --json: historyRecorded, no publishedSha and no error field.
    tool, cmd, pushed = a[0], a[1], a[2] == "true"
    out = json.dumps({"pushed": pushed, "historyRecorded": pushed, "typeCheckDiagnostics": 0, "liveVerified": True,
        "liveMismatches": [], "keptPlatformOnly": [], "declinedOverwrites": []}, indent=2)
    d = {"tool_name": tool, "tool_input": {"command": cmd}, "tool_response": {"stdout": out, "stderr": ""}}
elif kind == "b6p_fail":
    # PostToolUseFailure: a non-zero exit; the output sits in `error` after an "Exit code N" line.
    # b6p 1.0: a snapshot that pushed the draft but whose publish the platform refused.
    tool, cmd, pushed = a[0], a[1], a[2] == "true"
    out = "Exit code 1\nThe draft was pushed but not published: its compiled output is older than its sources.\n" + json.dumps({
        "pushed": pushed, "commitSha": "c" * 40 if pushed else None, "publishedSha": None, "publishError": "refused",
        "publishRefusal": {"reason": "BUILD_STALE", "withheld": ["scripts/app.ts"]}, "buildCommitSha": "b" * 40 if pushed else None,
        "typeCheckDiagnostics": 0, "error": {"kind": "PUBLISH_REFUSED", "message": "refused", "howTo": ""}})
    if not pushed:
        out = "Exit code 1\n" + json.dumps({"error": "Nothing was pushed.", "errors": ["Nothing was pushed."]})
    d = {"tool_name": tool, "tool_input": {"command": cmd}, "error": out, "is_interrupt": False,
         "hook_event_name": "PostToolUseFailure"}
elif kind == "gw_view_create":
    # Measured 2026-11-10: the view tool nests its arguments, and its response names the form first.
    d = {"tool_name": gw, "tool_input": {"org": a[0], "tool": "view", "arguments": {"formId": "1000001__FID_probeForm",
         "view": {"displayName": "zz probe query", "altIds": [{"key": "FID", "value": "probeQuery"}]}}},
         "tool_response": text({"data": {"form": {"topId": "1000001__FID_probeForm"}, "view": {"topId": "1000019__FID_probeQuery", "version": 1}}})}
    if len(a) > 1 and a[1] == "noview":
        d["tool_response"] = text({"data": {"form": {"topId": "1000001__FID_probeForm"}, "viewName": "zz probe query"}})
elif kind == "gw_batch_partial":
    # batch_fields is not all-or-nothing: the response holds the applied fields and an errors list.
    d = {"tool_name": gw, "tool_input": {"org": a[0], "tool": "batch_fields", "arguments": {"action": "CREATE",
         "formId": "1000001___7", "fields": [{"name": "Alpha", "formulaId": "zzAlpha"}, {"name": "Beta", "formulaId": "zzBeta"}]}},
         "tool_response": text({"data": {"form": {"topId": "1000001___7"}, "fields": [{"topId": "1000101___11"}, {"topId": "1000101___12"}]},
                                "errors": [{"item": 2, "message": "refused"}]})}
elif kind == "gw_form_create":
    d = {"tool_name": gw, "tool_input": {"org": a[0], "tool": "form", "arguments": {"form": {"action": "CREATE",
         "displayName": "zz probe form", "altIds": [{"key": "FID", "value": "probeForm"}], "recordTypes": ["1000003___1"]}}},
         "tool_response": text({"data": {"recordTypes": [{"topId": "1000003___1"}], "form": {"topId": "1000001__FID_probeForm"}}})}
elif kind == "gw_fail":
    d = {"tool_name": gw, "tool_input": {"org": a[0], "tool": "update_script", "arguments": {"scriptId": "654015___1"}},
         "error": "refused", "is_interrupt": False, "hook_event_name": "PostToolUseFailure"}
elif kind == "gql":
    d = {"tool_name": "mcp__Claude_Browser__javascript_tool",
         "tool_input": {"action": "javascript_exec", "text": "const q = `mutation { updateScriptFormula(inputs: []) { id } }`;"},
         "tool_response": [{"type": "text", "text": "\"ok\"\n\n(captured at origin https://example.test)"}]}
for k, v in base.items():
    d.setdefault(k, v)
print(json.dumps(d))
PYEOF
}
# The JS sits inside one single-quoted bash string: a stray ' in it ends the string.
if [ "$(sed -n "/node -e '\$/,/^' 2>/p" "$H/change-log.sh" | grep -c "'")" = 2 ]; then echo "  PASS  change-log.sh has no ' inside its node script"; pass=$((pass+1))
else echo "  FAIL  change-log.sh has a ' inside its node script (lines: $(grep -n "'" "$H/change-log.sh" | cut -d: -f1 | tr '\n' ' '); only the two that open and close it may have one)"; fail=$((fail+1)); fi
CL=$(mktemp -d); mkdir -p "$CL/.bluestep" "$CL/sub/dir"
printf '{"v":1,"source":{"org":"U111","name":"Src"},"targets":[{"org":"U222","name":"Tgt"}]}' > "$CL/.bluestep/project.json"
LOG="$CL/.bluestep/changes.jsonl"
NOCFG=$(mktemp -d)
lines() { if [ -f "$LOG" ]; then grep -c . "$LOG"; else echo 0; fi; }
cl() { # name expected_new_lines payload [PATH override]
  local before after out rc
  before=$(lines)
  if [ -n "$4" ]; then out=$(printf '%s' "$3" | PATH="$4" "$BASH_BIN" "$H/change-log.sh" 2>&1); rc=$?
  else out=$(printf '%s' "$3" | bash "$H/change-log.sh" 2>&1); rc=$?; fi
  after=$(lines)
  if [ "$rc" = 0 ] && [ -z "$out" ] && [ $((after - before)) = "$2" ]; then echo "  PASS  $1"; pass=$((pass+1))
  else echo "  FAIL  $1 — exit $rc, $((after - before)) new line(s) (want $2), output: ${out:0:80}"; fail=$((fail+1)); fi
}
W_CL=$(natpath "$CL"); W_SUB=$(natpath "$CL/sub/dir"); W_NOCFG=$(natpath "$NOCFG")
cl "no project.json above the session folder → nothing" 0 "$(pl gw_write "$W_NOCFG" U111)"
if [ -e "$NOCFG/.bluestep" ]; then echo "  FAIL  a workspace without the flow got a .bluestep folder"; fail=$((fail+1)); fi
cl "gateway read → nothing" 0 "$(pl gw_read "$W_CL" U111)"
cl "graphql_query read (older release line) → nothing" 0 "$(pl gw_read "$W_CL" U111 graphql_query)"
cl "gateway write in the source org → one line" 1 "$(pl gw_write "$W_CL" U111)"
if tail -n 1 "$LOG" | grep -q '"objId":"1000012___9"' && tail -n 1 "$LOG" | grep -q '"role":"source"' && tail -n 1 "$LOG" | grep -q '"session":"s-test"'; then
  echo "  PASS  the line carries the created id, the role and the session"; pass=$((pass+1))
else echo "  FAIL  line content: $(tail -n 1 "$LOG" | cut -c1-160)"; fail=$((fail+1)); fi
cl "view create with nested arguments → one line" 1 "$(pl gw_view_create "$W_CL" U111)"
if tail -n 1 "$LOG" | grep -q '"op":"create","type":"view","objId":"1000019__FID_probeQuery","name":"zz probe query","fid":"probeQuery"'; then
  echo "  PASS  the view line has the view id, not the form id, and op create"; pass=$((pass+1))
else echo "  FAIL  view line content: $(tail -n 1 "$LOG" | cut -c1-200)"; fail=$((fail+1)); fi
cl "batch_fields with one item refused and two applied → two lines" 2 "$(pl gw_batch_partial "$W_CL" U111)"
if tail -n 2 "$LOG" | head -n 1 | grep -q '"op":"create","type":"field","objId":"1000101___11","name":"Alpha","fid":"zzAlpha"' \
   && tail -n 1 "$LOG" | grep -q '"objId":"1000101___12","name":"Beta"'; then
  echo "  PASS  each created field gets its own line with its own id, not the form id"; pass=$((pass+1))
else echo "  FAIL  field lines: $(tail -n 2 "$LOG" | cut -c1-160 | tr '\n' ' ')"; fail=$((fail+1)); fi
cl "b6p push with --file=path → one line" 1 "$(pl b6p "$W_CL" Bash 'b6p --yes --json push --file=U111/Comp/draft/scripts/app.ts --snapshot' true)"
mkdir -p "$CL/U111/Comp"
cl "b6p push with a path relative to the component folder → one line" 1 "$(pl b6p "$(natpath "$CL/U111/Comp")" Bash 'b6p --yes --json push --file draft/scripts/app.ts' true)"
if tail -n 1 "$LOG" | grep -q '"org":"U111"' && tail -n 1 "$LOG" | grep -q '"name":"Comp"'; then
  echo "  PASS  a relative push path is read against the session folder"; pass=$((pass+1))
else echo "  FAIL  relative push line: $(tail -n 1 "$LOG" | cut -c1-160)"; fail=$((fail+1)); fi
cl "view create whose response names only the form → one line" 1 "$(pl gw_view_create "$W_CL" U111 noview)"
if tail -n 1 "$LOG" | grep -q '"type":"view","objId":null'; then
  echo "  PASS  a view create with no view id in the response logs objId null, not the form id"; pass=$((pass+1))
else echo "  FAIL  view-without-id line: $(tail -n 1 "$LOG" | cut -c1-200)"; fail=$((fail+1)); fi
cl "form create with nested arguments → one line" 1 "$(pl gw_form_create "$W_CL" U111)"
if tail -n 1 "$LOG" | grep -q '"op":"create","type":"form","objId":"1000001__FID_probeForm","name":"zz probe form","fid":"probeForm"'; then
  echo "  PASS  the form line has the form id, its name and op create"; pass=$((pass+1))
else echo "  FAIL  form line content: $(tail -n 1 "$LOG" | cut -c1-200)"; fail=$((fail+1)); fi
cl "gateway write from a subfolder of the workspace → one line" 1 "$(pl gw_write "$W_SUB" 222)"
cl "gateway write to an org not in project.json → nothing" 0 "$(pl gw_write "$W_CL" U999)"
cl "gateway call whose body is a platform error → nothing" 0 "$(pl gw_error "$W_CL" U111)"
cl "b6p publish via Bash (forward slashes) → one line" 1 "$(pl b6p "$W_CL" Bash 'b6p --yes --json script push --file "U222/My Comp/draft/scripts/app.ts" --snapshot --message "x"' true)"
if tail -n 1 "$LOG" | grep -q '"op":"publish"' && tail -n 1 "$LOG" | grep -q '"name":"My Comp"' && tail -n 1 "$LOG" | grep -q '"target":"Tgt"'; then
  echo "  PASS  the b6p line names the component, the target and publish"; pass=$((pass+1))
else echo "  FAIL  b6p line content: $(tail -n 1 "$LOG" | cut -c1-160)"; fail=$((fail+1)); fi
cl "b6p draft push via PowerShell (backslashes) → one line" 1 "$(pl b6p "$W_CL" PowerShell 'b6p --yes --json script push --file "U111\Comp\draft\scripts\app.ts"' true)"
if tail -n 1 "$LOG" | grep -q '"op":"draft"' && tail -n 1 "$LOG" | grep -q '"buildCommitSha":"bbbb'; then
  echo "  PASS  a b6p 1.0 draft push records the platform's build commit"; pass=$((pass+1))
else echo "  FAIL  build commit line: $(tail -n 1 "$LOG" | cut -c1-220)"; fail=$((fail+1)); fi
cl "b6p publish with an EXIT= line after the JSON → one line" 1 "$(pl b6p "$W_CL" PowerShell 'b6p --yes --json push --file "U111\Comp\draft\scripts\app.ts" --snapshot --message "x"; "EXIT=$LASTEXITCODE"' true 'EXIT=0')"
cl "b6p push that says pushed:false → nothing" 0 "$(pl b6p "$W_CL" Bash 'b6p --yes --json push --file U111/Comp/draft/scripts/app.ts' false)"
cl "b6p-legacy publish (0.8 result) → one line" 1 "$(pl b6p_legacy "$W_CL" Bash 'b6p-legacy --yes --json push --file "U222/Old/draft/scripts/app.ts" --snapshot --message "x"' true)"
if tail -n 1 "$LOG" | grep -q '"op":"publish"' && tail -n 1 "$LOG" | grep -q '"org":"U222"' && tail -n 1 "$LOG" | grep -q '"publishedSha":null'; then
  echo "  PASS  a b6p 0.8 publish is read from the command, since its result has no publishedSha"; pass=$((pass+1))
else echo "  FAIL  legacy publish line: $(tail -n 1 "$LOG" | cut -c1-220)"; fail=$((fail+1)); fi
cl "b6p-legacy draft push (0.8 result) → one line" 1 "$(pl b6p_legacy "$W_CL" PowerShell 'b6p-legacy --yes --json push --file "U222\Old\draft\scripts\app.ts"' true)"
if tail -n 1 "$LOG" | grep -q '"op":"draft"'; then echo "  PASS  a b6p 0.8 plain push is a draft"; pass=$((pass+1))
else echo "  FAIL  legacy draft line: $(tail -n 1 "$LOG" | cut -c1-220)"; fail=$((fail+1)); fi
cl "b6p-legacy push that says pushed:false → nothing" 0 "$(pl b6p_legacy "$W_CL" Bash 'b6p-legacy --yes --json push --file U222/Old/draft/scripts/app.ts --snapshot' false)"
cl "a Bash call that is not a b6p push → nothing" 0 "$(pl b6p "$W_CL" Bash 'echo b6p is great' true)"
cl "publish refused after the draft was pushed (PostToolUseFailure) → one line" 1 "$(pl b6p_fail "$W_CL" PowerShell 'b6p --yes --json script push --file "U111\Comp\draft\scripts\app.ts" --snapshot --message "x"' true)"
if tail -n 1 "$LOG" | grep -q '"op":"draft"' && tail -n 1 "$LOG" | grep -q '"publishedSha":null' && tail -n 1 "$LOG" | grep -q '"commitSha":"cccc'; then
  echo "  PASS  a refused publish is logged as a draft with its commit, not as a publish"; pass=$((pass+1))
else echo "  FAIL  refused-publish line: $(tail -n 1 "$LOG" | cut -c1-220)"; fail=$((fail+1)); fi
cl "--message without --snapshot publishes → one line" 1 "$(pl b6p "$W_CL" Bash 'b6p --yes --json push --file U111/Comp/draft/scripts/app.ts --message "x"' true)"
if tail -n 1 "$LOG" | grep -q '"op":"publish"' && tail -n 1 "$LOG" | grep -q '"publishedSha":"pppp'; then
  echo "  PASS  a publish is read from publishedSha, not from the --snapshot flag"; pass=$((pass+1))
else echo "  FAIL  --message line: $(tail -n 1 "$LOG" | cut -c1-220)"; fail=$((fail+1)); fi
cl "push that exits 1 and says pushed:false (PostToolUseFailure) → nothing" 0 "$(pl b6p_fail "$W_CL" Bash 'b6p --yes --json push --file U111/Comp/draft/scripts/app.ts' false)"
cl "a failed gateway call (PostToolUseFailure) → nothing" 0 "$(pl gw_fail "$W_CL" U111)"
cl "GraphQL mutation from a browser tab → one line" 1 "$(pl gql "$W_CL")"
cl "malformed input → nothing, exit 0" 0 'not json at all, but it says invoke_org_tool'
if [ -x "$TOOLD/node" ] || [ -x "$TOOLD/node.exe" ]; then
  echo "  SKIP  no node on PATH (the tool folder holds node)"
else
  cl "no node on PATH → nothing, exit 0, silent" 0 "$(pl gw_write "$W_CL" U111)" "$TOOLD"
fi
DEADNODE=$(mktemp -d); printf '#!/bin/sh\necho "node: broken" >&2\nexit 9\n' > "$DEADNODE/node"; chmod +x "$DEADNODE/node"
cl "a node that fails to run → nothing, exit 0, silent" 0 "$(pl gw_write "$W_CL" U111)" "$DEADNODE:$PATH"
rm -rf "$DEADNODE"
P1=$(pl gw_write "$W_CL" U111); before=$(lines)
printf '%s' "$P1" | bash "$H/change-log.sh" & printf '%s' "$P1" | bash "$H/change-log.sh" & wait
after=$(lines)
if [ $((after - before)) = 2 ] && "$PY" -c 'import json,sys; [json.loads(l) for l in open(sys.argv[1]) if l.strip()]' "$LOG" 2>/dev/null; then
  echo "  PASS  two sessions appending at once → two whole lines"; pass=$((pass+1))
else echo "  FAIL  concurrent appends: $((after - before)) new line(s), or a broken line"; fail=$((fail+1)); fi
rm -rf "$CL" "$NOCFG"

echo "=== docs-refresh.sh (never blocks; prints at most one line; refreshes the local Docs copy) ==="
# Every run below gets its copy folder and its gateway address from the test, so the real
# ~/.bluestep/docs-copy/ and the real gateway are never touched. tools/fixtures/docs-stub.mjs
# stands in for the gateway on 127.0.0.1; the test drives it through files in $DCTL: `mode` picks
# what it serves, `requests.log` has one line per request it got. Except for the speed cases the
# hook runs with BLUESTEP_DOCS_REFRESH_SYNC=1 (the refresh in the foreground), so nothing sleeps.
# Each case also asserts exit 0 and an empty stderr (dfin).
DSTUB_PID=""; DT=""; DCTL=""
docs_stub_stop() { # safe to call twice; the stub also exits by itself (stop file, folder gone, 300 s with no request)
  [ -n "$DSTUB_PID" ] || return 0
  : 2>/dev/null > "$DCTL/stop"
  kill "$DSTUB_PID" 2>/dev/null; wait "$DSTUB_PID" 2>/dev/null
  DSTUB_PID=""
}
docs_cleanup() { # the stub, then the temp folder; safe to call twice, and with nothing started
  docs_stub_stop
  [ -n "$DT" ] && rm -rf "$DT" 2>/dev/null
  DT=""
}
trap docs_cleanup EXIT
trap 'docs_cleanup; exit 130' INT TERM   # Ctrl-C: the EXIT trap alone would leave the temp folder
if [ -z "$NODE_BIN" ]; then
  echo "  SKIP  docs-refresh.sh (no node on PATH: the stub and the refresh both need it)"
else
  DT=$(mktemp -d); DCTL="$DT/ctl"; mkdir -p "$DCTL"
  node "$(natpath "$ROOT/tools/fixtures/docs-stub.mjs")" "$(natpath "$DCTL")" >/dev/null 2>&1 &
  DSTUB_PID=$!
  i=0; while [ ! -s "$DCTL/port" ] && [ "$i" -lt 100 ]; do sleep 0.1; i=$((i+1)); done
  DPORT=$(tr -cd '0-9' < "$DCTL/port" 2>/dev/null); DCLOSED=$(tr -cd '0-9' < "$DCTL/closed-port" 2>/dev/null)
  D1="$DT/home/docs-copy"   # the copy folder most cases share
  if [ -z "$DPORT" ] || [ -z "$DCLOSED" ]; then
    echo "  FAIL  the Docs stub did not start (tools/fixtures/docs-stub.mjs)"; fail=$((fail+1))
  elif [ -z "$DT" ] || [ -z "$(natpath "$D1")" ]; then
    echo "  FAIL  the test copy folder is empty: nothing was run, since the hook would use the real ~/.bluestep/docs-copy"; fail=$((fail+1))
  else
    DBASE="http://127.0.0.1:$DPORT"; DDOWN="http://127.0.0.1:$DCLOSED"
    DCA=$(printf '%040d' 0 | tr 0 a); DCB=$(printf '%040d' 0 | tr 0 b); DCD=$(printf '%040d' 0 | tr 0 d)
    DCE=$(printf '%040d' 0 | tr 0 e); DC1=$(printf '%040d' 0 | tr 0 1); DC2=$(printf '%040d' 0 | tr 0 2)
    # The two lines a session gets when there is no copy. Both start with "there is no local copy".
    DFETCHING="it is being fetched in the background"; DFAILED="the last fetch failed ("
    why=""
    dr() { # copy-folder gateway-address sync(1 or "") [PATH override] -> DR_OUT, DR_ERR, DR_RC
      # DR_HOOK, when set, is the copy of the hook to run in place of the plugin's own.
      local copy="" hook="${DR_HOOK:-$H/docs-refresh.sh}"
      DR_OUT=""; DR_ERR="not run"; DR_RC=99
      [ -n "$1" ] && copy=$(natpath "$1")
      if [ -z "$copy" ] || [ -z "$2" ]; then
        echo "  FAIL  docs-refresh test bug: empty copy folder or gateway address; the hook was not run"; fail=$((fail+1)); return 1
      fi
      if [ -n "$4" ]; then DR_OUT=$(BLUESTEP_DOCS_COPY_DIR="$copy" BLUESTEP_DOCS_BASE="$2" BLUESTEP_DOCS_REFRESH_SYNC="$3" PATH="$4" "$BASH_BIN" "$hook" 2>"$DT/stderr" </dev/null); DR_RC=$?
      else DR_OUT=$(BLUESTEP_DOCS_COPY_DIR="$copy" BLUESTEP_DOCS_BASE="$2" BLUESTEP_DOCS_REFRESH_SYNC="$3" bash "$hook" 2>"$DT/stderr" </dev/null); DR_RC=$?; fi
      DR_ERR=$(cat "$DT/stderr")
    }
    need() { "${@:2}" || why="$why; $1"; }   # what-is-wrong command... : notes it when the command fails
    has() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
    hasnt() { ! has "$1" "$2"; }
    one_line() { [ "$(printf '%s\n' "$1" | grep -c .)" = 1 ] && has "$1" "bluestep-tools: "; }
    dfin() { # name -> PASS when the hook exited 0, wrote nothing to stderr, and every `need` held
      if [ "$DR_RC" = 0 ] && [ -z "$DR_ERR" ] && [ -z "$why" ]; then echo "  PASS  $1"; pass=$((pass+1))
      else echo "  FAIL  $1 — exit $DR_RC, stderr '${DR_ERR:0:80}', stdout '${DR_OUT:0:80}'$why"; fail=$((fail+1)); fi
      why=""
    }
    dmode() { printf '%s' "$1" > "$DCTL/mode"; : > "$DCTL/requests.log"; }   # sets the mode, restarts the count
    dreqs() { local l s; l=$(grep -c '^lookup$' "$DCTL/requests.log" 2>/dev/null); s=$(grep -c '^snapshot$' "$DCTL/requests.log" 2>/dev/null); echo "lookup=${l:-0} snapshot=${s:-0}"; }
    dstate() { grep -q "$2" "$1/state.json" 2>/dev/null; }   # copy-folder pattern
    dexpire() { # copy-folder: makes the last check older than the 10-minute window
      sed 's/"lastCheckAt": *"[^"]*"/"lastCheckAt": "2020-01-01T00:00:00.000Z"/' "$1/state.json" > "$1/state.json.new" && mv "$1/state.json.new" "$1/state.json"
    }
    dput() { # copy-folder refreshed-days-ago(or "") last-error(or "") : a state.json in the form the refresh writes, last check now
      mkdir -p "$1"
      DPUT_DAYS="$2" DPUT_ERR="$3" node -e 'const e = process.env, now = Date.now();
process.stdout.write(JSON.stringify({
  commit: e.DPUT_DAYS === "" ? null : "b".repeat(40),
  refreshedAt: e.DPUT_DAYS === "" ? null : new Date(now - Number(e.DPUT_DAYS) * 86400000).toISOString(),
  lastCheckAt: new Date(now).toISOString(),
  lastError: e.DPUT_ERR === "" ? null : e.DPUT_ERR,
}, null, 2) + "\n");' > "$1/state.json"
    }
    dage() { # file seconds: sets the file's time that many seconds back
      DAGE_P="$(natpath "$1")" DAGE_S="$2" node -e 'const t = Date.now() / 1000 - Number(process.env.DAGE_S); require("fs").utimesSync(process.env.DAGE_P, t, t);'
    }
    dsig() { (cd "$1" 2>/dev/null && find . -type f | LC_ALL=C sort | while IFS= read -r f; do printf '%s ' "$f"; cksum < "$f"; done); }
    dleft() { ls -d "$1"/files.tmp-* "$1"/files.old-* "$1"/state.json.tmp-* "$1"/refresh.lock 2>/dev/null | grep -c .; }
    # Milliseconds. Bash before 5.0 has no EPOCHREALTIME: whole seconds then, which can only read high.
    dnow() { if [ -n "$EPOCHREALTIME" ]; then local t="${EPOCHREALTIME/[.,]/}"; echo "${t:0:${#t}-3}"; else echo "$((SECONDS * 1000))"; fi; }
    dfirst() { # copy-folder name: no copy yet, stub `ok` -> the notice, then the copy is there
      dmode ok
      dr "$1" "$DBASE" 1
      need "stdout is not the 'being fetched' line" has "$DR_OUT" "$DFETCHING"
      need "stdout is the 'last fetch failed' line" hasnt "$DR_OUT" "$DFAILED"
      need "stdout is not exactly one line" one_line "$DR_OUT"
      need "files/README.md is missing" [ -f "$1/files/README.md" ]
      need "files/Building/AI Dev Kit/README.md is missing" [ -f "$1/files/Building/AI Dev Kit/README.md" ]
      need "files/meta.yaml is missing" [ -f "$1/files/meta.yaml" ]
      need "the image entry was written" [ ! -e "$1/files/images" ]
      need "state.json has no commit A" dstate "$1" "\"commit\": \"$DCA\""
      need "lastError is not null" dstate "$1" '"lastError": null'
      need "requests were $(dreqs)" [ "$(dreqs)" = "lookup=1 snapshot=1" ]
      need "a temp folder or the lock is left" [ "$(dleft "$1")" = 0 ]
      dfin "$2"
    }

    dfirst "$D1" "no copy yet → one 'being fetched' line; the copy is written (a path with spaces, no image), state has the commit"

    dmode ok
    dr "$D1" "$DBASE" 1
    need "stdout is not empty" [ -z "$DR_OUT" ]
    need "requests were made: $(dreqs)" [ "$(grep -c . "$DCTL/requests.log")" = 0 ]
    dfin "copy current, checked under 10 minutes ago → silent, no request"

    dmode ok; dexpire "$D1"
    dr "$D1" "$DBASE" 1
    need "stdout is not empty" [ -z "$DR_OUT" ]
    need "requests were $(dreqs)" [ "$(dreqs)" = "lookup=1 snapshot=0" ]
    need "state.json lost commit A" dstate "$D1" "\"commit\": \"$DCA\""
    dfin "copy current, window expired, same commit → silent, one lookup, no snapshot"

    dmode ok2; dexpire "$D1"
    dr "$D1" "$DBASE" 1
    need "stdout is not empty" [ -z "$DR_OUT" ]
    need "state.json has no commit B" dstate "$D1" "\"commit\": \"$DCB\""
    need "lastError is not null" dstate "$D1" '"lastError": null'
    need "the changed file has the old content" grep -q 'commit B' "$D1/files/Building/changing.md"
    need "the removed file is still there" [ ! -e "$D1/files/Building/old-page.md" ]
    need "the added file is missing" [ -f "$D1/files/Building/new-page.md" ]
    need "the path with spaces is missing" [ -f "$D1/files/Building/AI Dev Kit/README.md" ]
    need "requests were $(dreqs)" [ "$(dreqs)" = "lookup=1 snapshot=1" ]
    need "a temp folder or the lock is left" [ "$(dleft "$D1")" = 0 ]
    dfin "new commit, window expired → silent; the copy is replaced (changed, removed, added), nothing left over"

    dmode ok2; dexpire "$D1"; sig=$(dsig "$D1/files")
    dr "$D1" "$DDOWN" 1
    need "stdout is not empty (the copy is recent)" [ -z "$DR_OUT" ]
    need "state.json lost commit B" dstate "$D1" "\"commit\": \"$DCB\""
    need "lastError is null" dstate "$D1" '"lastError": "'
    need "the files changed" [ "$(dsig "$D1/files")" = "$sig" ]
    need "the stub got a request: $(dreqs)" [ "$(grep -c . "$DCTL/requests.log")" = 0 ]
    need "a temp folder or the lock is left" [ "$(dleft "$D1")" = 0 ]
    dfin "gateway unreachable, window expired → silent, the copy and its commit stay, lastError is set"

    dmode ok2; dexpire "$D1"
    dr "$D1" "$DBASE" 1
    need "stdout is not empty" [ -z "$DR_OUT" ]
    need "lastError is not null again" dstate "$D1" '"lastError": null'
    need "requests were $(dreqs)" [ "$(dreqs)" = "lookup=1 snapshot=0" ]
    dfin "gateway back, same commit → silent, lastError cleared, lookup only"

    # The notice reads state.json only: a copy whose last check failed and that is 30 days old.
    D6="$DT/stale/docs-copy"; mkdir -p "$D6/files"; echo '# Docs' > "$D6/files/README.md"
    "$PY" -c 'import datetime as d
n = d.datetime.now(d.timezone.utc); f = "%Y-%m-%dT%H:%M:%S.000Z"
print("{\n  \"commit\": \"" + "b" * 40 + "\",\n  \"refreshedAt\": \"" + (n - d.timedelta(days=30)).strftime(f) + "\",\n  \"lastCheckAt\": \"" + n.strftime(f) + "\",\n  \"lastError\": \"lookup: ECONNREFUSED\"\n}")' > "$D6/state.json"
    dmode ok
    dr "$D6" "$DBASE" 1
    need "stdout is not the 'may be stale' line" has "$DR_OUT" "may be stale"
    need "stdout is not exactly one line" one_line "$DR_OUT"
    need "requests were made: $(dreqs)" [ "$(grep -c . "$DCTL/requests.log")" = 0 ]
    dfin "last check failed and the copy is 30 days old → one 'may be stale' line"

    dmode cut; dexpire "$D1"; sig=$(dsig "$D1/files")
    dr "$D1" "$DBASE" 1
    need "stdout is not empty (the copy is recent)" [ -z "$DR_OUT" ]
    need "state.json lost commit B" dstate "$D1" "\"commit\": \"$DCB\""
    need "lastError is null" dstate "$D1" '"lastError": "'
    need "the files changed" [ "$(dsig "$D1/files")" = "$sig" ]
    need "requests were $(dreqs)" [ "$(dreqs)" = "lookup=1 snapshot=1" ]
    need "a temp folder or the lock is left" [ "$(dleft "$D1")" = 0 ]
    dfin "download cut short → exit 0, the copy and its commit stay, lastError is set, no temp folder"

    # Paths in a snapshot are data from a server. The stub marks every entry that must be refused
    # with the word HOSTILE, so a file it caused is told apart from one that was already there.
    D8="$DT/hostile/deep/docs-copy"
    dmode hostile
    dr "$D8" "$DBASE" 1
    need "stdout is not one 'being fetched' line" one_line "$DR_OUT"
    need "stdout is not the 'being fetched' line" has "$DR_OUT" "$DFETCHING"
    need "files/ is not exactly README.md: $(cd "$D8/files" 2>/dev/null && find . -type f | tr '\n' ' ')" [ "$(cd "$D8/files" 2>/dev/null && find . -type f)" = "./README.md" ]
    need "state.json has no commit D" dstate "$D8" "\"commit\": \"$DCD\""
    need "requests were $(dreqs)" [ "$(dreqs)" = "lookup=1 snapshot=1" ]
    need "a refused path was written: $(find "$DT" \( -name 'escape.md' -o -name 'abs.md' -o -name 'x.md' -o -name '*b.md' -o -name '.hidden' -o -name 'x.exe' \) | tr '\n' ' ')" \
      [ -z "$(find "$DT" \( -name 'escape.md' -o -name 'abs.md' -o -name 'x.md' -o -name '*b.md' -o -name '.hidden' -o -name 'x.exe' \))" ]
    need "a refused entry's content is on disk: $(grep -rl HOSTILE "$DT" 2>/dev/null | tr '\n' ' ')" [ -z "$(grep -rl HOSTILE "$DT" 2>/dev/null)" ]
    need "an absolute path was written at a drive or file-system root" [ -z "$(grep -ls HOSTILE /abs.md /x.md /c/abs.md /c/x.md 2>/dev/null)" ]
    need "a temp folder or the lock is left" [ "$(dleft "$D8")" = 0 ]
    dfin "hostile snapshot (.., absolute, drive letter, backslash, hidden, .exe) → only the good file is written"

    # A home folder with a space and, where the shell hands it to node unharmed, a non-ASCII letter.
    D9="$DT/ho me é/docs-copy"; d9name="a space and a non-ASCII letter"
    mkdir -p "$DT/ho me é" 2>/dev/null
    if ! DPROBE="$(natpath "$DT/ho me é")" node -e 'process.exit(require("fs").existsSync(process.env.DPROBE) ? 0 : 1)' 2>/dev/null; then
      D9="$DT/ho me/docs-copy"; d9name="a space (this shell does not hand node a non-ASCII path)"
    fi
    dfirst "$D9" "copy folder with $d9name in its path → the same first fetch works there"

    if [ -x "$TOOLD/node" ] || [ -x "$TOOLD/node.exe" ]; then
      echo "  SKIP  node not on PATH (the tool folder holds node)"
    else
      dmode ok; sig=$(dsig "$D1")
      dr "$D1" "$DBASE" 1 "$TOOLD"
      need "stdout is not the 'node is not on PATH' line" has "$DR_OUT" "node is not on PATH"
      need "stdout is not exactly one line" one_line "$DR_OUT"
      need "the copy folder changed" [ "$(dsig "$D1")" = "$sig" ]
      need "requests were made: $(dreqs)" [ "$(grep -c . "$DCTL/requests.log")" = 0 ]
      need "stdout is the 'cannot be fetched' line of the no-copy case" hasnt "$DR_OUT" "cannot be fetched"
      dfin "node not on PATH, a copy is there → one 'node is not on PATH' line, exit 0"

      DNN="$DT/nonode/docs-copy"
      dmode ok
      dr "$DNN" "$DBASE" 1 "$TOOLD"
      need "stdout is not the 'cannot be fetched because node is not on PATH' line" has "$DR_OUT" "cannot be fetched because node is not on PATH"
      need "stdout says it is being fetched" hasnt "$DR_OUT" "$DFETCHING"
      need "stdout is not exactly one line" one_line "$DR_OUT"
      need "something was written in the copy folder" [ ! -e "$DNN" ]
      need "requests were made: $(dreqs)" [ "$(grep -c . "$DCTL/requests.log")" = 0 ]
      dfin "node not on PATH, no copy → one 'cannot be fetched because node is not on PATH' line, nothing written"
    fi

    # Speed guard, the hook as a session runs it (the refresh detached). 2 s is generous: it only
    # catches a hook that waits on the network. $D9 is current and was checked a moment ago.
    dmode ok
    t0=$(dnow); dr "$D9" "$DBASE" ""; ms=$(( $(dnow) - t0 ))
    need "stdout is not empty" [ -z "$DR_OUT" ]
    need "it took $ms ms" [ "$ms" -lt 2000 ]
    dfin "copy current, refresh detached → silent and back in under 2 s"

    # $D8 has no failed check yet, so lastError can only come from the detached run below.
    dmode ok; dexpire "$D8"
    t0=$(dnow); dr "$D8" "$DDOWN" ""; ms=$(( $(dnow) - t0 ))
    need "stdout is not empty" [ -z "$DR_OUT" ]
    need "it took $ms ms" [ "$ms" -lt 2000 ]
    dfin "gateway address is a closed port, refresh detached → the hook does not wait: silent, under 2 s"
    i=0; while { ! dstate "$D8" '"lastError": "' || [ "$(dleft "$D8")" != 0 ]; } && [ "$i" -lt 200 ]; do sleep 0.1; i=$((i+1)); done
    if dstate "$D8" '"lastError": "' && [ "$(dleft "$D8")" = 0 ] && dstate "$D8" "\"commit\": \"$DCD\"" && [ -f "$D8/files/README.md" ]; then
      echo "  PASS  the detached refresh outlives the hook: it records the failed check and leaves the copy"; pass=$((pass+1))
    else echo "  FAIL  the detached refresh left no lastError within 20 s, or left a lock or temp folder: $(tr '\n' ' ' < "$D8/state.json" 2>/dev/null | cut -c1-160)"; fail=$((fail+1)); fi

    # The detached refresh is really detached: the stub holds the lookup answer for 4 s, so a hook
    # that waited for its child would take over 4 s and would come back with the copy written.
    DSL="$DT/slow/docs-copy"
    dmode slow
    t0=$(dnow); dr "$DSL" "$DBASE" ""; t1=$(dnow); ms=$(( t1 - t0 ))
    need "stdout is not one 'being fetched' line" one_line "$DR_OUT"
    need "stdout is not the 'being fetched' line" has "$DR_OUT" "$DFETCHING"
    need "it took $ms ms" [ "$ms" -lt 2000 ]
    need "state.json is there as the hook returns" [ ! -e "$DSL/state.json" ]
    need "files/ is there as the hook returns" [ ! -e "$DSL/files" ]
    dfin "no copy, lookup held 4 s, refresh detached → 'being fetched' line, back in under 2 s, no state.json and no files yet"
    i=0; while { [ ! -f "$DSL/files/README.md" ] || ! dstate "$DSL" "\"commit\": \"$DCE\"" || [ "$(dleft "$DSL")" != 0 ]; } && [ "$i" -lt 150 ]; do sleep 0.1; i=$((i+1)); done
    ms=$(( $(dnow) - t1 ))
    if [ -f "$DSL/files/README.md" ] && dstate "$DSL" "\"commit\": \"$DCE\"" && dstate "$DSL" '"lastError": null' && [ "$(dleft "$DSL")" = 0 ] \
      && [ "$(dreqs)" = "lookup=1 snapshot=1" ] && [ "$ms" -ge 2000 ]; then
      echo "  PASS  the detached refresh finishes after the hook returned: the copy and its commit arrive later"; pass=$((pass+1))
    else echo "  FAIL  the detached refresh: no copy with commit E within 15 s, or it came under 2 s after the hook ($ms ms, $(dreqs)): $(tr '\n' ' ' < "$DSL/state.json" 2>/dev/null | cut -c1-160)"; fail=$((fail+1)); fi

    # No copy and a stored error: the other 'no local copy' line, with the error in it.
    DNE="$DT/failed/docs-copy"; dput "$DNE" "" "lookup: ECONNREFUSED"
    dmode ok
    dr "$DNE" "$DBASE" 1
    need "stdout is not the 'last fetch failed' line with the stored error" has "$DR_OUT" "${DFAILED}lookup: ECONNREFUSED)"
    need "stdout says it is being fetched" hasnt "$DR_OUT" "$DFETCHING"
    need "stdout is not exactly one line" one_line "$DR_OUT"
    need "requests were made: $(dreqs)" [ "$(grep -c . "$DCTL/requests.log")" = 0 ]
    need "files/ was written" [ ! -e "$DNE/files" ]
    dfin "no copy, a stored error, checked a moment ago → one 'the last fetch failed (<error>)' line, not 'being fetched'; no request"

    # The 10-minute window also holds after a failed check.
    DW="$DT/window/docs-copy"
    dmode ok
    dr "$DW" "$DDOWN" 1
    need "stdout is not the 'being fetched' line" has "$DR_OUT" "$DFETCHING"
    need "lastError is not a lookup error" dstate "$DW" '"lastError": "lookup: '
    need "files/ was written" [ ! -e "$DW/files" ]
    need "the stub got a request: $(dreqs)" [ "$(grep -c . "$DCTL/requests.log")" = 0 ]
    dfin "no copy, gateway unreachable → 'being fetched' line, lastError is set, no files"

    dmode ok
    dr "$DW" "$DBASE" 1
    need "stdout is not the 'last fetch failed' line" has "$DR_OUT" "${DFAILED}lookup: "
    need "stdout is not exactly one line" one_line "$DR_OUT"
    need "requests were made: $(dreqs)" [ "$(grep -c . "$DCTL/requests.log")" = 0 ]
    need "files/ was written" [ ! -e "$DW/files" ]
    dfin "failed check under 10 minutes ago, gateway back → 'the last fetch failed' line, no request, still no copy"

    dmode ok; dexpire "$DW"
    dr "$DW" "$DBASE" 1
    need "stdout is not the 'last fetch failed' line (it describes the run before)" has "$DR_OUT" "$DFAILED"
    need "requests were $(dreqs)" [ "$(dreqs)" = "lookup=1 snapshot=1" ]
    need "files/README.md is missing" [ -f "$DW/files/README.md" ]
    need "state.json has no commit A" dstate "$DW" "\"commit\": \"$DCA\""
    need "lastError is not null" dstate "$DW" '"lastError": null'
    dfin "same folder, window expired → the fetch is tried again and the copy is written"

    # Lock: another run's fresh refresh.lock means this run does nothing; an old one is taken over.
    dmode ok2; dexpire "$DW"; printf '999999' > "$DW/refresh.lock"
    dr "$DW" "$DBASE" 1
    need "stdout is not empty" [ -z "$DR_OUT" ]
    need "requests were made: $(dreqs)" [ "$(grep -c . "$DCTL/requests.log")" = 0 ]
    need "state.json lost commit A" dstate "$DW" "\"commit\": \"$DCA\""
    need "the other run's lock was removed or rewritten" [ "$(cat "$DW/refresh.lock" 2>/dev/null)" = 999999 ]
    dfin "fresh refresh.lock of another pid, window expired → the run does nothing: no request, the lock stays"

    dmode ok2; dage "$DW/refresh.lock" 240
    dr "$DW" "$DBASE" 1
    need "requests were made: $(dreqs)" [ "$(grep -c . "$DCTL/requests.log")" = 0 ]
    need "the other run's lock was removed or rewritten" [ "$(cat "$DW/refresh.lock" 2>/dev/null)" = 999999 ]
    dfin "refresh.lock 4 minutes old → still held: no request"

    dmode ok2; dage "$DW/refresh.lock" 360
    dr "$DW" "$DBASE" 1
    need "stdout is not empty" [ -z "$DR_OUT" ]
    need "requests were $(dreqs)" [ "$(dreqs)" = "lookup=1 snapshot=1" ]
    need "state.json has no commit B" dstate "$DW" "\"commit\": \"$DCB\""
    need "the lock or a temp folder is left" [ "$(dleft "$DW")" = 0 ]
    dfin "refresh.lock 6 minutes old → taken over: the refresh runs and the lock is gone"

    # A snapshot with files but no top README.md is not the Docs as we know them: the old copy stays.
    dmode noreadme; dexpire "$DW"; sig=$(dsig "$DW/files")
    dr "$DW" "$DBASE" 1
    need "stdout is not empty (the copy is recent)" [ -z "$DR_OUT" ]
    need "the files changed" [ "$(dsig "$DW/files")" = "$sig" ]
    need "state.json lost commit B" dstate "$DW" "\"commit\": \"$DCB\""
    need "lastError does not start with 'snapshot: no top README.md'" dstate "$DW" '"lastError": "snapshot: no top README.md'
    need "requests were $(dreqs)" [ "$(dreqs)" = "lookup=1 snapshot=1" ]
    need "a temp folder or the lock is left" [ "$(dleft "$DW")" = 0 ]
    dfin "snapshot without a top README.md → the old copy and its commit stay, lastError says 'no top README.md'"

    # A redirect to another origin (here localhost in place of 127.0.0.1, same stub) is not followed.
    dmode redirect; dexpire "$DW"
    dr "$DW" "$DBASE" 1
    need "stdout is not empty (the copy is recent)" [ -z "$DR_OUT" ]
    need "the files changed" [ "$(dsig "$DW/files")" = "$sig" ]
    need "state.json lost commit B" dstate "$DW" "\"commit\": \"$DCB\""
    need "lastError is not the refused redirect" dstate "$DW" '"lastError": "lookup: redirect to another host refused"'
    need "requests were $(dreqs)" [ "$(dreqs)" = "lookup=1 snapshot=0" ]
    need "a temp folder or the lock is left" [ "$(dleft "$DW")" = 0 ]
    dfin "lookup answers 302 to another host → not followed: one request, the old copy stays, lastError says so"

    # One path that cannot be written (a name that is both a file and a folder) does not stop the rest.
    DCL="$DT/clash/docs-copy"
    dmode clash
    dr "$DCL" "$DBASE" 1
    need "stdout is not the 'being fetched' line" has "$DR_OUT" "$DFETCHING"
    need "files/README.md is missing" [ -f "$DCL/files/README.md" ]
    need "files/X.md is not a file" [ -f "$DCL/files/X.md" ]
    need "files/Y.md/y.md is missing" [ -f "$DCL/files/Y.md/y.md" ]
    need "the file after the clashes is missing" [ -f "$DCL/files/Building/after.md" ]
    need "state.json has no commit 1" dstate "$DCL" "\"commit\": \"$DC1\""
    need "lastError is not null" dstate "$DCL" '"lastError": null'
    need "state.json names a path: $(tr '\n' ' ' < "$DCL/state.json" 2>/dev/null | cut -c1-200)" hasnt "$(cat "$DCL/state.json" 2>/dev/null)" ".md"
    need "requests were $(dreqs)" [ "$(dreqs)" = "lookup=1 snapshot=1" ]
    need "a temp folder or the lock is left" [ "$(dleft "$DCL")" = 0 ]
    dfin "snapshot where a name is both a file and a folder → the refresh still succeeds, no path in state.json"

    # A copy must never bring a file an agent tool would load as standing instructions.
    DIN="$DT/instr/docs-copy"; dinstr() { find "$DIN" \( -iname 'claude.md' -o -iname 'agents.md' -o -iname 'gemini.md' \) 2>/dev/null; }
    dmode instr
    dr "$DIN" "$DBASE" 1
    need "files/README.md is missing" [ -f "$DIN/files/README.md" ]
    need "files/sub/page.md is missing" [ -f "$DIN/files/sub/page.md" ]
    need "an instruction file was written: $(dinstr | tr '\n' ' ')" [ -z "$(dinstr)" ]
    need "a refused entry's content is on disk: $(grep -rl HOSTILE "$DIN" 2>/dev/null | tr '\n' ' ')" [ -z "$(grep -rl HOSTILE "$DIN" 2>/dev/null)" ]
    need "state.json has no commit 2" dstate "$DIN" "\"commit\": \"$DC2\""
    need "requests were $(dreqs)" [ "$(dreqs)" = "lookup=1 snapshot=1" ]
    dfin "snapshot with CLAUDE.md, sub/AGENTS.md, GEMINI.md, Building/claude.md → none is written, the pages beside them are"

    # The off switch: nothing printed, nothing started, no request. Sync, so a refresh that did
    # start would have finished by the time the folder and the request log are looked at.
    DOF="$DT/off/docs-copy"
    dmode ok
    BLUESTEP_DOCS_REFRESH=off dr "$DOF" "$DBASE" 1
    need "stdout is not empty" [ -z "$DR_OUT" ]
    need "requests were made: $(dreqs)" [ "$(grep -c . "$DCTL/requests.log")" = 0 ]
    need "the copy folder was created" [ ! -e "$DOF" ]
    dfin "BLUESTEP_DOCS_REFRESH=off, no copy → empty output, no request, nothing created"

    dmode ok; dexpire "$D6"; sig=$(dsig "$D6")   # $D6: 30 days old with a failed check, so it speaks when on
    BLUESTEP_DOCS_REFRESH=off dr "$D6" "$DBASE" 1
    need "stdout is not empty" [ -z "$DR_OUT" ]
    need "requests were made: $(dreqs)" [ "$(grep -c . "$DCTL/requests.log")" = 0 ]
    need "the copy folder changed" [ "$(dsig "$D6")" = "$sig" ]
    dfin "BLUESTEP_DOCS_REFRESH=off, a stale copy with a failed check, window expired → empty output, no request, nothing changed"

    # The 7-day line: a failed check alone says nothing while the copy is under 7 days old.
    DB="$DT/boundary/docs-copy"; mkdir -p "$DB/files"; echo '# Docs' > "$DB/files/README.md"
    dmode ok; dput "$DB" 6 "lookup: ECONNREFUSED"
    dr "$DB" "$DBASE" 1
    need "stdout is not empty" [ -z "$DR_OUT" ]
    need "requests were made: $(dreqs)" [ "$(grep -c . "$DCTL/requests.log")" = 0 ]
    dfin "last check failed, the copy is 6 days old → silent"

    dmode ok; dput "$DB" 8 "lookup: ECONNREFUSED"
    dr "$DB" "$DBASE" 1
    need "stdout is not the dated 'may be stale' line" has "$DR_OUT" "was last refreshed on 20"
    need "stdout has no 'may be stale'" has "$DR_OUT" "the last check failed (lookup: ECONNREFUSED), so it may be stale"
    need "stdout is not exactly one line" one_line "$DR_OUT"
    need "requests were made: $(dreqs)" [ "$(grep -c . "$DCTL/requests.log")" = 0 ]
    dfin "last check failed, the copy is 8 days old → one 'was last refreshed on <day> … may be stale' line"

    dmode ok; dput "$DB" "" "lookup: ECONNREFUSED"
    dr "$DB" "$DBASE" 1
    need "stdout is not the 'no recorded refresh date' line" has "$DR_OUT" "has no recorded refresh date and the last check failed (lookup: ECONNREFUSED)"
    need "stdout is not exactly one line" one_line "$DR_OUT"
    need "requests were made: $(dreqs)" [ "$(grep -c . "$DCTL/requests.log")" = 0 ]
    dfin "last check failed, a copy with no refreshedAt → one 'has no recorded refresh date' line"

    # Where the refresh script is. It lives in the reference skill, one copy, and the hook finds it
    # from its own folder: one folder up from hooks/ in the plugin, two up from hooks/shared/ in
    # the generated trees. Each generated tree must carry the script unchanged, or the hook copy
    # there would point at nothing.
    DRS="skills/bluestep-reference/scripts/docs-refresh.mjs"
    if [ -f "$ROOT/plugins/bluestep-tools/$DRS" ] && [ ! -e "$H/docs-refresh.mjs" ]; then
      echo "  PASS  the refresh script is in the reference skill, and no second copy is beside the hook"; pass=$((pass+1))
    else echo "  FAIL  the refresh script is not at plugins/bluestep-tools/$DRS, or a copy is still in hooks/"; fail=$((fail+1)); fi
    for dtool in cursor codex; do
      DTREE="$ROOT/dist/$dtool/bluestep-tools"
      if cmp -s "$ROOT/plugins/bluestep-tools/$DRS" "$DTREE/$DRS"; then
        echo "  PASS  dist/$dtool carries the refresh script, byte-identical to the source"; pass=$((pass+1))
      else echo "  FAIL  dist/$dtool/bluestep-tools/$DRS is missing or differs from the source (run npm run gen)"; fail=$((fail+1)); fi
      DR_HOOK="$DTREE/hooks/shared/docs-refresh.sh" dfirst "$DT/dist-$dtool/docs-copy" "the hook copy in dist/$dtool (hooks/shared/) finds the script two folders up → the same first fetch works"
    done

    # The hook alone in a folder, with no plugin tree around it: nothing to start, so nothing is said.
    DAL="$DT/alone/docs-copy"; mkdir -p "$DT/alone/hooks"; cp "$H/docs-refresh.sh" "$DT/alone/hooks/docs-refresh.sh"
    dmode ok
    DR_HOOK="$DT/alone/hooks/docs-refresh.sh" dr "$DAL" "$DBASE" 1
    need "stdout is not empty" [ -z "$DR_OUT" ]
    need "requests were made: $(dreqs)" [ "$(grep -c . "$DCTL/requests.log")" = 0 ]
    need "the copy folder was created" [ ! -e "$DAL" ]
    dfin "the hook with no refresh script in reach → empty output, no request, nothing created"
  fi
  docs_cleanup
fi

echo "=== required-plugins-check.sh (project SessionStart hook, shipped by /b6p-setup) ==="
RPC="$ROOT/plugins/bluestep-tools/skills/b6p-setup/assets/required-plugins/required-plugins-check.sh"
RT=$(mktemp -d); mkdir -p "$RT/p/.claude" "$RT/h/plugins"
rpc() { # name expected(silent|msg) [needles...] — runs in $RT with $RT/p as the project
  local name="$1" want="$2"; shift 2
  local out rc ok=1
  out=$(CLAUDE_PROJECT_DIR="$RT/p" CLAUDE_CONFIG_DIR="$RT/h" sh "$RPC" 2>&1); rc=$?
  [ "$rc" = 0 ] || ok=0
  if [ "$want" = silent ]; then [ -z "$out" ] || ok=0
  else
    printf '%s' "$out" | "$PY" -c '
import json, sys
d = json.load(sys.stdin); h = d["hookSpecificOutput"]
assert h["hookEventName"] == "SessionStart" and d["systemMessage"] and h["additionalContext"]
for n in sys.argv[1:]:
    assert n in d["systemMessage"] and n in h["additionalContext"], n
' "$@" >/dev/null 2>&1 || ok=0
  fi
  if [ "$ok" = 1 ]; then echo "  PASS  $name"; pass=$((pass+1)); else echo "  FAIL  $name — rc=$rc: ${out:0:160}"; fail=$((fail+1)); fi
}
echo '{"enabledPlugins":{"acme-rules@acme":true,"other@acme":true}}' > "$RT/p/.claude/settings.json"
echo '{"version":2,"plugins":{"acme-rules@acme":[{"scope":"user","version":"1.0.0"}],"other@acme":[{"scope":"user","version":"1.0.0"}]}}' > "$RT/h/plugins/installed_plugins.json"
rpc "all declared plugins installed → silent, exit 0" silent
echo '{"version":2,"plugins":{"other@acme":[{"scope":"user"}]}}' > "$RT/h/plugins/installed_plugins.json"
rpc "one declared plugin not installed → JSON systemMessage + additionalContext naming it" msg acme-rules@acme
echo '{"version":2,"plugins":{"acme-rules@acme":[{"scope":"project","projectPath":"/somewhere/else"}],"other@acme":[{"scope":"user"}]}}' > "$RT/h/plugins/installed_plugins.json"
rpc "project-scope install for another project does not count" msg acme-rules@acme
echo '{"version":2,"plugins":{"acme-rules@acme":[{"scope":"project","projectPath":"'"$RT/p"'"}],"other@acme":[{"scope":"user"}]}}' > "$RT/h/plugins/installed_plugins.json"
rpc "project-scope install for this project counts → silent" silent
echo '{"enabledPlugins":{"core-tools@bluestep":true,"acme-rules@acme":true}}' > "$RT/p/.claude/settings.json"
echo '{"version":2,"plugins":{"acme-rules@acme":[{"scope":"user"}]}}' > "$RT/h/plugins/installed_plugins.json"
rpc "a missing @bluestep plugin is not reported (b6p-setup owns those) → silent" silent
echo '{"enabledPlugins":{"acme-rules@acme":true,"other@acme":true}}' > "$RT/p/.claude/settings.json"
# Windows: projectPath is stored as C:\\Users\\..., sometimes with a lowercase drive; the project dir arrives either way.
winpp() { echo '{"version":2,"plugins":{"acme-rules@acme":[{"scope":"project","projectPath":"'"$1"'"}],"other@acme":[{"scope":"user"}]}}' > "$RT/h/plugins/installed_plugins.json"; }
rpcw() { # name expected project-dir — like rpc, with CLAUDE_PROJECT_DIR set to a Windows-style path
  local out rc; out=$(cd "$RT/w" && CLAUDE_PROJECT_DIR="$3" CLAUDE_CONFIG_DIR="$RT/h" sh "$RPC" 2>&1); rc=$?
  if [ "$rc" = 0 ] && { { [ "$2" = silent ] && [ -z "$out" ]; } || { [ "$2" = msg ] && [[ "$out" == *acme-rules@acme* ]]; }; }; then echo "  PASS  $1"; pass=$((pass+1)); else echo "  FAIL  $1 — rc=$rc: ${out:0:160}"; fail=$((fail+1)); fi
}
# A Windows-style project dir cannot exist here, so the dirs are relative to $RT/w and named like the Windows paths
# (a backslash is an ordinary filename character on Linux and macOS); the hook reads settings.json through them.
mkdir -p "$RT/w/C:/Users/dev/proj/.claude" && mkdir -p "$RT/w/"'C:\Users\dev\proj/.claude' "$RT/w/"'C:\Users\dev\proj\/.claude'
for wd in 'C:/Users/dev/proj' 'C:\Users\dev\proj' 'C:\Users\dev\proj\'; do echo '{"enabledPlugins":{"acme-rules@acme":true}}' > "$RT/w/$wd/.claude/settings.json"; done
winpp 'C:\\Users\\dev\\proj'
rpcw "Windows: backslash projectPath, backslash project dir → silent" silent 'C:\Users\dev\proj'
rpcw "Windows: backslash projectPath, forward-slash project dir → silent" silent 'C:/Users/dev/proj'
winpp 'c:\\Users\\dev\\proj'
rpcw "Windows: lowercase drive in projectPath, uppercase in project dir → silent" silent 'C:\Users\dev\proj\'
winpp 'C:\\Users\\dev\\other'
rpcw "Windows: project-scope install for another Windows project does not count" msg 'C:\Users\dev\proj'
echo '{"enabledPlugins":{"acme-rules@acme":true,"other@acme":true}}' > "$RT/p/.claude/settings.json"
echo '{"version":2,"plugins":{"acme-rules@acme":[{"scope":"user"}],"other@acme":[{"scope":"user"}]}}' > "$RT/h/plugins/installed_plugins.json"
echo '{"enabledPlugins":{"acme-rules@acme":false}}' > "$RT/p/.claude/settings.local.json"
rpc "switched off in settings.local.json → warns, names it" msg acme-rules@acme "settings.local.json"
rm "$RT/p/.claude/settings.local.json"
echo '{"enabledPlugins":{"bad id; rm -rf x":true}}' > "$RT/p/.claude/settings.json"
rpc "a plugin id that is not plain words is skipped, never echoed" silent
echo '{"enabledPlugins":{"acme-rules@acme":false}}' > "$RT/p/.claude/settings.json"
rpc "declared false → not required → silent" silent
echo 'not json' > "$RT/p/.claude/settings.json"
rpc "unreadable settings → silent, exit 0" silent
rm -f "$RT/p/.claude/settings.json"
rpc "no project settings → silent" silent
echo '{"enabledPlugins":{"acme-rules@acme":true}}' > "$RT/p/.claude/settings.json"; rm "$RT/h/plugins/installed_plugins.json"
rpc "no installed_plugins.json at all → warns" msg acme-rules@acme
for parser in jq python3 python node; do
  command -v "$parser" >/dev/null 2>&1 || { echo "  SKIP  parser $parser not installed"; continue; }
  RB=$(mktemp -d); for t in sh awk grep cat printf sed "$parser"; do ln -s "$(command -v $t)" "$RB/$t" 2>/dev/null; done
  out=$(CLAUDE_PROJECT_DIR="$RT/p" CLAUDE_CONFIG_DIR="$RT/h" PATH="$RB:/usr/bin" "$BASH_BIN" "$RPC" 2>&1); rc=$?
  if [ "$rc" = 0 ] && [[ "$out" == *'"systemMessage"'* ]]; then echo "  PASS  parser $parser alone on PATH reads the files and warns"; pass=$((pass+1)); else echo "  FAIL  parser $parser alone: rc=$rc ${out:0:100}"; fail=$((fail+1)); fi
  rm -rf "$RB"
done
echo '{"enabledPlugins":{"acme-rules@acme":true,"off-one@acme":true,"bad id;x@acme":true}}' > "$RT/p/.claude/settings.json"
echo '{"enabledPlugins":{"off-one@acme":false}}' > "$RT/p/.claude/settings.local.json"
mkdir -p "$RT/h/plugins"; echo '{"plugins":{"off-one@acme":[{"scope":"user"}]}}' > "$RT/h/plugins/installed_plugins.json"
out=$(CLAUDE_PROJECT_DIR="$RT/p" CLAUDE_CONFIG_DIR="$RT/h" sh "$RPC" 2>&1)
if [[ "$out" == *"claude plugin install acme-rules@acme --scope user"* && "$out" == *'remove the enabledPlugins entry \"off-one@acme\"'* && "$out" != *"bad id"* && "$out" != *"install bad"* && "$out" != *"install id"* && "$out" != *"install x@acme"* ]]; then echo "  PASS  message carries the real install command per missing plugin and the key to remove; a bad id is in no command"; pass=$((pass+1)); else echo "  FAIL  commands in the message: ${out:0:300}"; fail=$((fail+1)); fi
if [[ "$out" != *"wait for their answer"* && "$out" == *"carry on"* ]]; then echo "  PASS  the model is told to carry on, never to wait for an answer"; pass=$((pass+1)); else echo "  FAIL  the context still tells the model to wait: ${out:0:300}"; fail=$((fail+1)); fi
rm -rf "$RT"

echo
echo "passed=$pass failed=$fail"
[ "$fail" = 0 ]
