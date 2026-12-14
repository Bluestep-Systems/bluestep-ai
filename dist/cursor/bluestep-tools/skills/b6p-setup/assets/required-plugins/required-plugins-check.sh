#!/bin/sh
# bluestep-tools required-plugins-check 1
#
# SessionStart hook for a project that depends on plugins of its own (an organization rules
# plugin). Committed in the project's scripts/hooks/ and called from the project's committed
# .claude/settings.json, so it runs for a teammate whether or not any plugin is loaded: a plugin
# cannot report its own absence, a project hook can.
#
# Reads: the project's .claude/settings.json (enabledPlugins set to true), its
# .claude/settings.local.json (a false there switches one off for this person) and the machine's
# installed_plugins.json. When a declared plugin is not installed or is switched off it prints one
# JSON object: systemMessage (shown to the person) and additionalContext (for the model).
# Silent when all is well. Never blocks: it is a warning, not a guardrail, so it always exits 0
# and says nothing when no JSON parser (jq, python3, python, node) runs.
# POSIX sh; paths are never executed; plugin ids that are not plain words are skipped.

proj="${CLAUDE_PROJECT_DIR:-$PWD}"
cfg="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"

# flatten <file>: one line per scalar, "key|key|key<TAB>value", from the first parser that runs.
flatten() {
  [ -f "$1" ] || return 0
  out=$(jq -r 'path(..|scalars) as $p | ([$p[]|tostring]|join("|")) + "\t" + (getpath($p)|tostring)' "$1" 2>/dev/null) && { [ -n "$out" ] && printf '%s\n' "$out"; return 0; }
  for py in python3 python; do
    out=$("$py" -I -c '
import json, sys
def walk(v, p):
    if isinstance(v, dict):
        for k, x in v.items(): walk(x, p + [str(k)])
    elif isinstance(v, list):
        for i, x in enumerate(v): walk(x, p + [str(i)])
    elif v is not None:
        print("|".join(p) + "\t" + ("true" if v is True else "false" if v is False else str(v).replace("\n", " ")))
walk(json.load(open(sys.argv[1], encoding="utf-8-sig")), [])
' "$1" 2>/dev/null) && { [ -n "$out" ] && printf '%s\n' "$out"; return 0; }
  done
  out=$(node -e '
const w = (v, p) => {
  if (v && typeof v === "object") for (const k of Object.keys(v)) w(v[k], p.concat(k));
  else if (v !== null) console.log(p.join("|") + "\t" + String(v).replace(/\n/g, " "));
};
w(JSON.parse(require("fs").readFileSync(process.argv[1], "utf8").replace(/^﻿/, "")), []);
' "$1" 2>/dev/null) && { [ -n "$out" ] && printf '%s\n' "$out"; return 0; }
  return 0
}

tab=$(printf '\t')
declared=$(flatten "$proj/.claude/settings.json" | awk -F"$tab" '$1 ~ /^enabledPlugins\|/ && $2 == "true" { sub(/^enabledPlugins\|/, "", $1); print $1 }')
[ -n "$declared" ] || exit 0
off=$(flatten "$proj/.claude/settings.local.json" | awk -F"$tab" '$1 ~ /^enabledPlugins\|/ && $2 == "false" { sub(/^enabledPlugins\|/, "", $1); print $1 }')
installed=$(flatten "$cfg/plugins/installed_plugins.json" | awk -F"$tab" -v proj="$proj" '
  $1 ~ /^plugins\|/ { split($1, a, "|"); id = a[2]; row = id "|" a[3]; f = a[4]
    if (f == "scope") scope[row] = $2; if (f == "projectPath") pp[row] = $2; ids[row] = id }
  END { sub(/\/+$/, "", proj)
    for (r in ids) { s = scope[r]; p = pp[r]; sub(/\/+$/, "", p)
      if (s == "user" || ((s == "project" || s == "local") && (p == "" || p == proj))) print ids[r] } }')

missing=""; disabled=""
nl="
"; IFS="$nl"
for id in $declared; do
  case "$id" in *[!A-Za-z0-9@._-]*|"") continue ;; esac
  if printf '%s\n' "$off" | grep -Fxq -e "$id"; then disabled="$disabled $id"; continue; fi
  printf '%s\n' "$installed" | grep -Fxq -e "$id" || missing="$missing $id"
done
unset IFS
missing=${missing# }; disabled=${disabled# }
[ -n "$missing$disabled" ] || exit 0

msg="This project needs plugins that are not loaded, so its team rules are not in this session."
if [ -n "$missing" ]; then
  cmds=""; for id in $missing; do cmds="$cmds claude plugin install $id --scope user;"; done
  msg="$msg Not installed: $missing. Run:${cmds} the project's .claude/settings.json names the marketplace if it is not registered yet."
fi
if [ -n "$disabled" ]; then
  keys=""; for id in $disabled; do keys="$keys \\\"$id\\\","; done
  msg="$msg Switched off for you in .claude/settings.local.json: remove the enabledPlugins entry${keys%,}."
fi
msg="$msg Then start a new session; /b6p-setup shows the details."
ctx="Before any other work, tell the user in one line that these project plugins are not loaded and the project's rules from them are missing in this session. Not installed: ${missing:-none}. Switched off in .claude/settings.local.json: ${disabled:-none}. Then wait for their answer."
printf '{"systemMessage":"%s","hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"%s"}}\n' "$msg" "$ctx"
exit 0
