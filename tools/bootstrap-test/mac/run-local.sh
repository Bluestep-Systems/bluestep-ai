#!/usr/bin/env bash
# Runs the macOS bootstrap tests in Docker, on Linux or in WSL (Windows: see bootstrap/README.md).
#   tools/bootstrap-test/mac/run-local.sh [test file name ...]     no name = all of them, at once
# The repo is mounted read-only and the container has no network, so nothing on the machine changes.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../../.." && pwd)"
image=bluestep-bootstrap-mac-test
docker build -q -t "$image" "$here" >/dev/null
[ $# -gt 0 ] || set -- launcher-test.sh bootstrap-test.sh claude-plugins.test.mjs
out="$(mktemp -d)"; trap 'rm -rf "$out"' EXIT
pids=()
for t in "$@"; do
  case "$t" in *.mjs) run=(node --test) ;; *) run=(/bin/bash) ;; esac
  docker run --rm --network none -v "$repo:/repo:ro" "$image" "${run[@]}" "/repo/tools/bootstrap-test/$t" > "$out/$t" 2>&1 &
  pids+=($!)
done
failed=0; i=0
for t in "$@"; do
  if wait "${pids[$i]}"; then echo "== $t: passed"; tail -n 1 "$out/$t"; else failed=1; echo "== $t: FAILED"; cat "$out/$t"; fi
  i=$((i + 1))
done
exit "$failed"
