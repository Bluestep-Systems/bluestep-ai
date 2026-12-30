#!/bin/bash
# Finds the newest published BlueStep machine bootstrap for the Mac and runs it.
#
# This is the launcher behind the one line people paste in Terminal:
#
#   curl -fsSL https://raw.githubusercontent.com/Bluestep-Systems/bluestep-ai/main/bootstrap/install.sh | bash
#
# With options:
#
#   curl -fsSL https://raw.githubusercontent.com/Bluestep-Systems/bluestep-ai/main/bootstrap/install.sh | bash -s -- --dry-run
#
# It follows the same rules as install.ps1 (docs/decisions/machine-bootstrap.md, decision 16):
#   1. Lists the repo's bootstrap-v<X.Y.Z> tags, newest first.
#   2. Takes the newest one whose GitHub Release is published, is not marked pre-release, and
#      whose commit is on the main branch. Marking a Release as pre-release pulls it back.
#   3. Downloads bootstrap.sh at that tag, checks that it names the same version, and runs it with
#      the options it was given.
# It never runs bootstrap.sh from main, and when GitHub cannot be asked it runs nothing.
#
# BLUESTEP_BOOTSTRAP_API and BLUESTEP_BOOTSTRAP_RAW replace the two GitHub addresses, for tests.
#
# Keep this file small, pure ASCII, and in the bash 3.2 that macOS ships. Everything is in functions
# called on the last line, so a download cut off halfway runs nothing.

LAUNCHER_VERSION='1.0.0'
REPO='Bluestep-Systems/bluestep-ai'
TMP=''

stop() {
  # stop WHY [NEXT]
  printf '\nBlueStep setup did not start: %s\n' "$1" >&2
  printf 'Nothing was installed or changed. %s\n' "${2:-Try again in a few minutes.}" >&2
  printf 'If it keeps failing, the releases page has a command for one fixed version: https://github.com/%s/releases?q=bootstrap\n' "$REPO" >&2
  exit 1
}

fetch() {
  # fetch URL FILE -> HTTP (000 when there was no answer); true on 200.
  HTTP="$(curl -sSL --connect-timeout 20 --max-time 120 -A "bluestep-bootstrap-launcher/$LAUNCHER_VERSION" \
    -o "$2" -w '%{http_code}' "$1" 2>"$TMP/curl-error")" || HTTP=000
  [ "$HTTP" = 200 ]
}

stop_api() {
  # 403 and 429 are GitHub's limit on questions from one network address (60 an hour).
  case "$HTTP" in
    403|429) stop "GitHub is not answering this network for now ($1): too many requests came from its address." \
      'The limit clears within an hour: try again later, or from another network.' ;;
    000) stop "GitHub could not be asked $1 ($(tail -n 1 "$TMP/curl-error" 2>/dev/null))." ;;
    *) stop "GitHub could not be asked $1 (HTTP $HTTP)." ;;
  esac
}

field() {
  # field FILE NAME -> the first bare value (true, false, a number) of "NAME" in a JSON answer.
  # Text inside a JSON string has its quotes escaped, so a release note cannot match.
  grep -oE "\"$2\"[[:space:]]*:[[:space:]]*(true|false|[0-9]+)" "$1" | head -n 1 | grep -oE '(true|false|[0-9]+)$'
}

main() {
  local api raw v tag picked='' url named code
  api="${BLUESTEP_BOOTSTRAP_API:-https://api.github.com/repos/$REPO}"
  raw="${BLUESTEP_BOOTSTRAP_RAW:-https://raw.githubusercontent.com/$REPO}"
  if [ "$(uname -s)" != Darwin ]; then
    stop 'this command is for a Mac.' 'On Windows, use the PowerShell command from the same page. Linux is not supported yet.'
  fi
  TMP="$(mktemp -d "${TMPDIR:-/tmp}/bluestep-setup.XXXXXX")" || stop 'could not make a temporary folder.'
  trap 'rm -rf "$TMP"' EXIT

  printf 'BlueStep setup launcher %s - looking for the newest published version...\n' "$LAUNCHER_VERSION"

  # 1. The bootstrap tags, newest first. Only plain X.Y.Z counts.
  fetch "$api/git/matching-refs/tags/bootstrap-v" "$TMP/refs" || stop_api 'for the list of versions'
  grep -oE '"refs/tags/bootstrap-v[0-9]+\.[0-9]+\.[0-9]+"' "$TMP/refs" | sed -E 's/.*-v([0-9.]+)"/\1/' |
    sort -t. -k1,1nr -k2,2nr -k3,3nr | head -n 5 > "$TMP/versions"
  [ -s "$TMP/versions" ] || stop 'GitHub listed no bootstrap version.'

  # 2. The newest one that is published, not pulled back, and on main (at most 5 looked at).
  while read -r v; do
    tag="bootstrap-v$v"
    if ! fetch "$api/releases/tags/$tag" "$TMP/release"; then
      [ "$HTTP" = 404 ] || stop_api "about $tag"
      printf '  %s has no published Release: skipped.\n' "$tag"
      continue
    fi
    if [ "$(field "$TMP/release" draft)" != false ] || [ "$(field "$TMP/release" prerelease)" != false ]; then
      printf '  %s is a draft or marked pre-release: skipped.\n' "$tag"
      continue
    fi
    # main...tag has ahead_by 0 exactly when main already holds the tag's commit.
    fetch "$api/compare/main...$tag" "$TMP/compare" || stop_api "whether $tag is on the main branch"
    if [ "$(field "$TMP/compare" ahead_by)" != 0 ]; then
      printf '  %s is not on the main branch: skipped.\n' "$tag"
      continue
    fi
    picked="$v"
    break
  done < "$TMP/versions"
  [ -n "$picked" ] || stop 'none of the newest bootstrap versions has a published Release.'

  # 3. That tag's script. It must name the same version: it loads its versions file by it.
  tag="bootstrap-v$picked"
  url="$raw/$tag/bootstrap/bootstrap.sh"
  if ! fetch "$url" "$TMP/bootstrap.sh"; then
    [ "$HTTP" = 404 ] && stop "the newest published version ($picked) does not support the Mac yet." 'Follow the steps by hand for now.'
    stop "could not download $url (HTTP $HTTP)."
  fi
  named="$(sed -nE "s/^SCRIPT_VERSION='([0-9.]+)'\$/\1/p" "$TMP/bootstrap.sh" | head -n 1)"
  [ "$named" = "$picked" ] || stop "the script at $tag does not say it is version $picked."

  printf 'Running BlueStep bootstrap %s (%s)\n\n' "$picked" "$url"
  /bin/bash "$TMP/bootstrap.sh" "$@"
  code=$?
  exit "$code"
}

main "$@"; exit $?
