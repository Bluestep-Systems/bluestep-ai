#!/bin/bash
# docs-refresh: keeps the local copy of the public BlueStep Docs fresh (SessionStart, matcher
# "startup"). Claude Code only.
#
# What it does: reads ~/.bluestep/docs-copy/state.json, prints at most one line, starts
# docs-refresh.mjs (the refresh itself) in the background, and exits 0.
#
# Where the refresh is: skills/bluestep-reference/scripts/docs-refresh.mjs. It lives in the skill,
# not beside this hook, because a skill's files ship to every tool as they are, so the same file
# can be run on any of them; there is one copy. This hook finds it from its own folder
# (refresh_script below).
#
# Why at most one line: stdout of a SessionStart hook is added to the model's context, so the
# normal case (a copy is there and the last check worked, or the copy is under 7 days old) prints
# nothing and costs nothing. It speaks only when the agent should read the Docs another way:
#   - there is no copy yet and it is being fetched (first session, or the folder was removed);
#   - there is no copy and the last fetch failed (offline, a proxy node does not use, ...);
#   - the last check failed and the copy is over 7 days old, or has no refresh date;
#   - node is not on PATH, so nothing refreshes the copy.
# The line about a failed check describes the previous session's refresh: this one has only just
# started. After a failed check the refresh waits 10 minutes before it asks again.
#
# Why the refresh is detached: the lookup and the download take seconds, and a session must not
# wait for them. The form used below was measured on Windows (Git Bash) with a throwaway hook of
# the same shape: it returned in about 0.1 s, and the child outlived both the hook and the
# `claude` process. The child runs with stdin, stdout and stderr closed; what went wrong goes to
# state.json, which the next session reads here.
#
# Not a guardrail: it never blocks and it fails open. Every path ends in `exit 0`, and nothing is
# written to stderr. It reads no hook input, so it does not use lib/hook-input.sh (whose no-parser
# path blocks). state.json is read with sed only: no jq, no python. A missing or broken state.json
# means "unknown", and unknown prints nothing when a copy is there.
#
# To turn it off: BLUESTEP_DOCS_REFRESH=off in the environment. Nothing is printed, nothing is
# started, and no request is made. The copy on disk stays as it is.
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

# Sets LAST_ERROR to the last error in state.json, ready to print, or to nothing. It sets a
# variable so the caller needs no subshell, and the normal case (the last check worked) is
# answered without a fork: each one is slow on Git Bash. The text comes from a file: printable
# ASCII only (state_value), quotes unescaped, capped.
last_error() {
  local file="$1" state="" error apostrophe="'"
  LAST_ERROR=""
  [ -f "$file" ] || return 0
  state=$(<"$file")
  case "$state" in
    *'"lastError": null'*) return 0 ;;
  esac
  error=$(state_value lastError "$file")
  error=${error//'\"'/$apostrophe}
  LAST_ERROR="${error:0:$MAX_ERROR_CHARS}"
}

# The day STALE_DAYS ago as YYYY-MM-DD (UTC), or nothing. GNU date first, then BSD date (macOS).
cutoff_day() {
  local day
  day=$(date -u -d "$STALE_DAYS days ago" +%Y-%m-%d 2>/dev/null || date -u -v-"$STALE_DAYS"d +%Y-%m-%d 2>/dev/null)
  case "$day" in
    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) printf '%s' "$day" ;;
  esac
}

# Sets HOME_DIR to the home folder as node sees it (os.homedir()), because docs-refresh.mjs
# writes the copy there and the agent's file tool and the permission rule resolve ~ the same
# way. On Windows that is USERPROFILE, which Git Bash's HOME can differ from (a network drive on
# a domain machine).
home_dir() {
  if [ -n "${USERPROFILE:-}" ]; then
    HOME_DIR="${USERPROFILE//\\//}"
  else
    HOME_DIR="${HOME:-}"
  fi
}

# Sets SCRIPT to the refresh script, or to nothing when it is not in this plugin tree. The path is
# worked out from this hook's own folder, so it needs no environment variable. This file sits in
# hooks/ in the Claude Code plugin (the skill is one folder up) and in hooks/shared/ in the
# generated Cursor and Codex trees (two folders up); the first that exists wins.
refresh_script() {
  local up
  SCRIPT=""
  for up in "$1/.." "$1/../.."; do
    if [ -f "$up/skills/bluestep-reference/scripts/docs-refresh.mjs" ]; then
      SCRIPT="$up/skills/bluestep-reference/scripts/docs-refresh.mjs"
      return 0
    fi
  done
}

main() {
  local src dir copy has_node="" line="" error day cutoff
  [ "${BLUESTEP_DOCS_REFRESH:-}" = "off" ] && return 0

  src="${BASH_SOURCE[0]}"
  case "$src" in
    */*) dir="${src%/*}" ;;
    *) dir="." ;;
  esac

  # No refresh script (this hook was copied out of its plugin): there is nothing to start, and
  # every line below would promise a refresh that cannot run. Say nothing.
  refresh_script "$dir"
  [ -n "$SCRIPT" ] || return 0

  command -v node >/dev/null 2>&1 && has_node=1

  copy="${BLUESTEP_DOCS_COPY_DIR:-}"
  if [ -z "$copy" ]; then
    home_dir
    [ -n "$HOME_DIR" ] && copy="$HOME_DIR/.bluestep/docs-copy"
  fi

  # No folder to look in (no home): nothing to say; the refresh finds the home folder itself.
  if [ -n "$copy" ]; then
    last_error "$copy/state.json"
    error="$LAST_ERROR"
    if [ ! -f "$copy/files/README.md" ]; then
      if [ -z "$has_node" ]; then
        line="there is no local copy of the BlueStep Docs, and it cannot be fetched because node is not on PATH. Read a Docs page by fetching its address plus .md with the shell (start at $DOCS_TOP)."
      elif [ -n "$error" ]; then
        line="there is no local copy of the BlueStep Docs: the last fetch failed ($error) and is tried again at most every 10 minutes. Read a Docs page by fetching its address plus .md with the shell (start at $DOCS_TOP)."
      else
        line="there is no local copy of the BlueStep Docs yet; it is being fetched in the background. Until it is there, read a Docs page by fetching its address plus .md with the shell (start at $DOCS_TOP)."
      fi
    else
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
    node "$SCRIPT" </dev/null >/dev/null 2>&1
  else
    # The subshell and the closed stdio are what let the child outlive this hook without the
    # session waiting on it. Keep the form as it is: it is the one that was measured.
    ( node "$SCRIPT" </dev/null >/dev/null 2>&1 & )
  fi
  return 0
}

main 2>/dev/null
exit 0
