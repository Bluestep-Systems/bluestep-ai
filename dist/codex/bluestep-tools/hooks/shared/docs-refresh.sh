#!/bin/bash
# docs-refresh: keeps the local copy of the public BlueStep Docs fresh (SessionStart, matcher
# "startup"). Claude Code only.
#
# What it does: reads ~/.bluestep/docs-copy/state.json, prints at most one line, starts
# docs-refresh.mjs (the refresh itself) in the background, and exits 0.
#
# Why at most one line: stdout of a SessionStart hook is added to the model's context, so the
# normal case (a copy is there and the last check worked, or the copy is under 7 days old) prints
# nothing and costs nothing. It speaks only when the agent should read the Docs another way:
#   - there is no copy yet (first session, or the folder was removed);
#   - the last check failed and the copy is over 7 days old;
#   - node is not on PATH, so nothing refreshes the copy.
# The line about a stale copy describes the previous session's refresh: this one has only just
# started.
#
# Why the refresh is detached: the lookup and the download take seconds, and a session must not
# wait for them. Measured on Windows (Git Bash): the hook returns in about 0.1 s, and the child
# outlives both the hook and the `claude` process. The child runs with stdin, stdout and stderr
# closed; what went wrong goes to state.json, which the next session reads here.
#
# Not a guardrail: it never blocks and it fails open. Every path ends in `exit 0`, and nothing is
# written to stderr. It reads no hook input, so it does not use lib/hook-input.sh (whose no-parser
# path blocks). state.json is read with sed only: no jq, no python. A missing or broken state.json
# means "unknown", and unknown prints nothing when a copy is there.
#
# Tests only:
#   BLUESTEP_DOCS_COPY_DIR      the copy folder, in place of ~/.bluestep/docs-copy
#   BLUESTEP_DOCS_REFRESH_SYNC  =1 runs the refresh in the foreground (stdio still closed), so a
#                               test can check the result without sleeping
#
# Why: docs/decisions/docs-and-plugin-reference.md

DOCS_TOP="https://gateway.bluestep.net/support/docs/README.md"
STALE_DAYS=7
MAX_ERROR_CHARS=120

# One string value of state.json, or nothing (key absent, value null, file missing or broken).
# docs-refresh.mjs writes one key per line, so a line match is enough.
state_value() {
  LC_ALL=C sed -n 's/^[[:space:]]*"'"$1"'":[[:space:]]*"\(.*\)",\{0,1\}[[:space:]]*$/\1/p' "$2" 2>/dev/null |
    head -n 1 | LC_ALL=C tr -cd '\40-\176'
}

# The day STALE_DAYS ago as YYYY-MM-DD (UTC), or nothing. GNU date first, then BSD date (macOS).
cutoff_day() {
  local day
  day=$(date -u -d "$STALE_DAYS days ago" +%Y-%m-%d 2>/dev/null || date -u -v-"$STALE_DAYS"d +%Y-%m-%d 2>/dev/null)
  case "$day" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) printf '%s' "$day" ;;
  esac
}

main() {
  local src dir copy has_node="" line="" error state day cutoff apostrophe="'"
  src="${BASH_SOURCE[0]}"
  case "$src" in
    */*) dir="${src%/*}" ;;
    *) dir="." ;;
  esac

  command -v node >/dev/null 2>&1 && has_node=1

  copy="${BLUESTEP_DOCS_COPY_DIR:-}"
  [ -z "$copy" ] && [ -n "$HOME" ] && copy="$HOME/.bluestep/docs-copy"

  # No folder to look in (no HOME): nothing to say; the refresh finds the home folder itself.
  if [ -n "$copy" ]; then
    if [ ! -f "$copy/files/README.md" ]; then
      if [ -n "$has_node" ]; then
        line="there is no local copy of the BlueStep Docs yet; it is being fetched in the background. Until it is there, read a Docs page by fetching its address plus .md with the shell (start at $DOCS_TOP)."
      else
        line="there is no local copy of the BlueStep Docs, and it cannot be fetched because node is not on PATH. Read a Docs page by fetching its address plus .md with the shell (start at $DOCS_TOP)."
      fi
    else
      # The normal case, without a fork (each one is slow on Git Bash): the last check worked.
      state=""
      [ -f "$copy/state.json" ] && state=$(<"$copy/state.json")
      case "$state" in
        *'"lastError": null'*) error="" ;;
        *)
          # The text comes from a file: printable ASCII only (state_value), quotes unescaped, capped.
          error=$(state_value lastError "$copy/state.json")
          error=${error//'\"'/$apostrophe}
          error="${error:0:$MAX_ERROR_CHARS}"
          ;;
      esac
      if [ -n "$error" ]; then
        day=$(state_value refreshedAt "$copy/state.json")
        day="${day:0:10}"
        case "$day" in
          "")
            line="the local copy of the BlueStep Docs has no recorded refresh date and the last check failed ($error), so it may be stale. For anything that must be current, fetch the page's .md address (start at $DOCS_TOP)."
            ;;
          [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9])
            # YYYY-MM-DD sorts as text. No cutoff (a date that knows neither form): no notice.
            cutoff=$(cutoff_day)
            if [ -n "$cutoff" ] && [ "$day" \< "$cutoff" ]; then
              line="the local copy of the BlueStep Docs was last refreshed on $day and the last check failed ($error), so it may be stale. For anything that must be current, fetch the page's .md address (start at $DOCS_TOP)."
            fi
            ;;
        esac
      fi
      if [ -z "$line" ] && [ -z "$has_node" ]; then
        line="the local copy of the BlueStep Docs is not being refreshed because node is not on PATH. For anything that must be current, fetch the page's .md address (start at $DOCS_TOP)."
      fi
    fi
  elif [ -z "$has_node" ]; then
    line="the local copy of the BlueStep Docs is not being refreshed because node is not on PATH. Read a Docs page by fetching its address plus .md with the shell (start at $DOCS_TOP)."
  fi

  [ -n "$line" ] && printf 'bluestep-tools: %s\n' "$line"

  [ -n "$has_node" ] || return 0
  if [ "${BLUESTEP_DOCS_REFRESH_SYNC:-}" = "1" ]; then
    node "$dir/docs-refresh.mjs" </dev/null >/dev/null 2>&1
  else
    # The subshell and the closed stdio are what let the child outlive this hook without the
    # session waiting on it. Keep the form as it is: it is the one that was measured.
    ( node "$dir/docs-refresh.mjs" </dev/null >/dev/null 2>&1 & )
  fi
  return 0
}

main 2>/dev/null
exit 0
