#!/bin/bash
# Ask before a browser script changes data on a BlueStep org.
# Enforces: reference/gql-in-a-tab.md, "Writes" — a change made from a signed-in tab, by a GraphQL
# mutation or by a script that presses the page's own Save, needs the user's yes.
#
# GraphQL that an org no longer serves through the gateway runs as a POST to /gql from a browser
# tab (javascript_tool, or a browser_batch item that runs one). /b6p-setup allows the browser tools
# so a read does not stop on a permission prompt; this hook is what keeps a write from going
# through unasked. A script that changes nothing goes on. One that holds a mutation, or presses a
# Save, Submit, Sign or Delete control, is put to the user.
# The hook cannot see which org the tab is signed in to, so it never decides a write is fine.
#
# It reads the script's text, so a mutation built at run time is not seen: it is a safety net,
# which is why gql-in-a-tab.md says to write every mutation out in full. A click made with the
# browser's `computer` tool names no control and never reaches this hook. In auto mode Claude Code
# may answer the ask without showing it.

HOOK_NAME="tab-guard"
# A failed source is fatal, as in block-generated-files.sh: without the helper nothing below runs.
source "${BASH_SOURCE[0]%/*}/lib/hook-input.sh" || {
  echo "BLOCKED: the BlueStep guardrail hook could not load its input helper (${BASH_SOURCE[0]%/*}/lib/hook-input.sh), so it cannot check this call. Reinstall or update the bluestep-tools plugin." >&2
  exit 2
}
hook_require_parse

# Match on the raw payload rather than one field: a browser_batch nests its scripts in an actions
# array, and the payload is JSON, so a newline in the script arrives as the two characters \n.
# Those count as space here. A match anywhere asks; a stray match only costs one question.
WS='([[:space:]]|\\[nrt])'
MUTATION="(^|[^A-Za-z0-9_\$])mutation(${WS}+[A-Za-z_][A-Za-z0-9_]*)?${WS}*[({]"

# A save made by pressing the page's own control holds no mutation: the page sends it. Two signs: the
# script opens with a comment that says it saves, submits, signs or deletes; or it clicks, submits or
# dispatches an event and names a Save, Submit, Sign or Delete control. "Saved", "Signature",
# "Sign in" and code such as `map.delete(` do not count. Keep these in step with bluestep-one
# (hooks/lib/tab-script.mjs). The folder paths are dropped first: a project called "save-…" is not a
# control.
SAYS_SAVES="\"text\"[[:space:]]*:[[:space:]]*\"${WS}*/[/*]+${WS}*(\\*${WS}*)?((saves|submits|signs|deletes)([^a-z]|\$)|(save|submit|sign|delete)(:| (a|an|the|this|it)([^a-z]|\$)))"
PRESSES="\\.(click|submit|requestSubmit)(\\?\\.)?${WS}*\\(|(dispatchEvent|trigger)${WS}*\\(|\\.on([Cc]lick|[Ss]ubmit)(\\?\\.)?${WS}*\\(|\\.(click|submit)\\.(call|apply)\\("
SAVE_CONTROL="(^|[^A-Za-z]|\\\\[bnrt])((save|submit|SAVE|SUBMIT|DELETE|SIGN)([^a-z]|\$)|(delete|sign)([^a-z (?]|\$))|[\"'\`/^](delete|sign) [a-z]|(Save|Submit|Delete|Sign)([^a-z]|\$)"
saves_by_click() {
  local text
  text=$(printf '%s' "$HOOK_INPUT" | sed -E 's/"(cwd|transcript_path)"[[:space:]]*:[[:space:]]*"([^"\\]|\\.)*"//g; s/SIGN[ _-]?(IN|OUT|UP)([^A-Za-z]|$)/\2/g; s/[Ss]igns?([ _-]|\\+s[*+]?)?([Ii]n|[Oo]ut|[Uu]p)([^a-z]|$)/\3/g') || return 0
  has "$text" "$SAYS_SAVES" -i || { has "$text" "$PRESSES" && has "$text" "$SAVE_CONTROL"; }
}
# Only grep's "no match" is a no: if grep could not run, the answer is yes and the user is asked.
has() { printf '%s' "$1" | grep -Eq $3 -- "$2"; [ $? -ne 1 ]; }

verb=would
printf '%s' "$HOOK_INPUT" | grep -Eq "$MUTATION"
case $? in
  1)
    saves_by_click || exit 0 # nothing it would change: reads and page checks go on
    verb=may                 # a click is read from the script's words
    ;;
esac

# The bluestep-one plugin's tab-guard mod shows its own card first. When the user presses Proceed
# there, it leaves a ticket for this exact call: a file named by the call's tool_use_id, in
# bluestep-one-tab-guard/ under the system temp folder, fresh for two minutes. bluestep-one's own
# hook checks what the ticket holds; this one only needs to know the user already said yes to this
# call, so it goes on when a fresh ticket by that name exists and asks otherwise. Without this,
# Proceed was followed by this hook's prompt for the same call. Keep the folder name and the age
# in step with bluestep-one (hooks/lib/tab-script.mjs). one-tools-tab-guard/ is the folder the
# old private one-tools plugin wrote; drop it after one release cycle.
# Only the real top-level key counts: inside the script's text a quote arrives escaped (\").
ids=$(printf '%s' "$HOOK_INPUT" | grep -Eo '"tool_use_id"[[:space:]]*:[[:space:]]*"[A-Za-z0-9_-]+"' | sed -E 's/.*"([A-Za-z0-9_-]+)"$/\1/' | sort -u)
if [ -n "$ids" ] && [ "$(printf '%s\n' "$ids" | wc -l)" -eq 1 ]; then
  for dir in "$TMPDIR" "$TEMP" "$TMP" /tmp; do
    [ -n "$dir" ] || continue
    command -v cygpath >/dev/null 2>&1 && dir=$(cygpath -u "$dir")
    for folder in bluestep-one-tab-guard one-tools-tab-guard; do
      ticket="${dir%/}/$folder/$ids"
      if [ -f "$ticket" ] && [ -n "$(find "$ticket" -mmin -2 2>/dev/null)" ]; then
        exit 0
      fi
    done
  done
fi

# A change, or grep could not run: ask. Plain words, no org or tool names (the user need not
# know them); the script itself shows under the prompt.
printf '%s' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"This script '"$verb"' change data in BlueStep. Allow it only if you want Claude to make this change."}}'
exit 0
