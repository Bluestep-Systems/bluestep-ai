#!/bin/bash
# Tests bootstrap/install.sh (the Mac launcher) against fake-github.mjs, the local stand-in for
# GitHub. The fake serves a stub bootstrap.sh that only prints what it was given, so nothing on the
# machine changes. Needs node. Runs on a Mac and in the Docker bench (mac/run-local.sh).
here="$(cd "$(dirname "$0")" && pwd)"
launcher="$(cd "$here/../.." && pwd)/bootstrap/install.sh"
work="$(mktemp -d)"
fake_pid=''
trap 'stop_fake; rm -rf "$work"' EXIT
failed=0

check() {
  # check NAME CODE-WANTED WANT-TEXT... ; a text that starts with ! must not be there.
  local name="$1" want="$2" ok=1 t; shift 2
  [ "$CODE" = "$want" ] || ok=0
  for t in "$@"; do
    case "$t" in
      '!'*) case "$OUT" in *"${t#!}"*) ok=0 ;; esac ;;
      *) case "$OUT" in *"$t"*) ;; *) ok=0 ;; esac ;;
    esac
  done
  if [ $ok = 1 ]; then echo "ok   $name"; else printf 'FAIL %s\n     exit %s\n%s\n' "$name" "$CODE" "$OUT"; failed=$((failed + 1)); fi
}
start_fake() {
  # start_fake [NAME=value ...]
  local i=0
  : > "$work/port"
  env "$@" node "$here/fake-github.mjs" "$launcher" > "$work/port" &
  fake_pid=$!
  while [ ! -s "$work/port" ] && [ $i -lt 50 ]; do sleep 0.1; i=$((i + 1)); done
  port="$(sed -n 's/^PORT //p' "$work/port")"
  [ -n "$port" ] || { echo 'fake-github did not start'; exit 1; }
  export BLUESTEP_BOOTSTRAP_API="http://127.0.0.1:$port/api" BLUESTEP_BOOTSTRAP_RAW="http://127.0.0.1:$port/raw"
}
stop_fake() { [ -n "$fake_pid" ] && { kill "$fake_pid"; wait "$fake_pid"; } 2>/dev/null; fake_pid=''; }
run_file() { OUT="$(/bin/bash "$launcher" "$@" 2>&1 </dev/null)"; CODE=$?; }
run_pipe() { OUT="$(set -o pipefail; curl -fsSL "http://127.0.0.1:$port/raw/main/bootstrap/install.sh" | /bin/bash -s -- "$@" 2>&1)"; CODE=$?; }

/bin/bash -n "$launcher"; CODE=$?; OUT=''; check 'install.sh parses' 0
OUT="$(LC_ALL=C tr -d '\000-\177' < "$launcher" | wc -c | tr -d ' ')"; CODE=0; [ "$OUT" = 0 ] || CODE=1; check 'install.sh is pure ASCII' 0

start_fake
run_file
check 'picks 1.10.0 (above 1.9.0; pre-release, draft, no-Release and off-main tags skipped)' 0 \
  'STUB bootstrap 1.10.0 args=0' '1.14.0 is not on the main branch' '1.13.0 is a draft or marked' '1.12.0 has no published Release' '1.11.0 is a draft or marked'
run_file --dry-run --versions-file '/x y/v.json'
check 'options reach the bootstrap, spaces kept' 0 'args=3 [--dry-run] [--versions-file] [/x y/v.json]'
run_pipe
check 'curl | bash runs the stub' 0 'STUB bootstrap 1.10.0 args=0'
run_pipe --dry-run
check 'curl | bash -s -- passes options' 0 'args=1 [--dry-run]'

# A download cut off anywhere before the last line runs nothing.
lines="$(wc -l < "$launcher")"
OUT=''; CODE=0
for n in 30 60 90 $((lines - 1)); do OUT="$OUT$(head -n "$n" "$launcher" | /bin/bash 2>/dev/null)"; done
check 'a cut-off download runs nothing' 0 '!STUB' '!looking for'

leftovers() { ls -d "${TMPDIR:-/tmp}"/bluestep-setup.* 2>/dev/null | wc -l | tr -d ' '; }
OUT="$(leftovers)"; CODE=0; [ "$OUT" = 0 ] || CODE=1; check 'no temporary folder is left' 0
stop_fake

run_file
check 'GitHub unreachable: stops, runs nothing' 1 'did not start' '!STUB'
start_fake FAKE_LIMIT=1; run_file
check 'GitHub rate limit: stops and says so' 1 'too many requests' '!STUB'; stop_fake
start_fake FAKE_EXIT=3; run_file
check "the bootstrap's exit code comes back" 3 'STUB bootstrap 1.10.0'; stop_fake
start_fake FAKE_MISMATCH=1; run_file
check 'a script that names another version is refused' 1 'does not say it is version 1.10.0' '!STUB'; stop_fake
start_fake FAKE_NO_SH=1; run_file
check 'a version without bootstrap.sh: says the Mac is not supported yet' 1 'does not support the Mac yet' '!STUB'; stop_fake

if [ $failed -gt 0 ]; then echo "$failed case(s) failed"; exit 1; fi
echo "all launcher cases passed under bash $BASH_VERSION"
