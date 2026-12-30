#!/bin/bash
# Tests bootstrap/bootstrap.sh in the Docker bench (mac/run-local.sh): made-up tools, a curl that
# serves them from a folder, and a home folder per case. It proves the script's choices, not macOS
# itself; the real installs are macos-smoke.sh on GitHub's Mac runners.
#   bootstrap-test.sh [case name ...]      no name = every case
[ -d /opt/mac-stubs ] || { echo 'Run this through tools/bootstrap-test/mac/run-local.sh.'; exit 2; }
here="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$(cd "$here/../.." && pwd)/bootstrap/bootstrap.sh"
WORK_ROOT="$(mktemp -d)"
trap 'rm -rf "$WORK_ROOT"' EXIT
FX="$WORK_ROOT/fixtures"

# ---------------------------------------------------------------- made-up tools

exe() { cat > "$1"; chmod 755 "$1"; }

make_fixtures() {
  local v d
  mkdir -p "$FX/www" "$FX/stubs"
  for v in 24.1.0 26.15.1; do
    d="$FX/n/node-v$v-darwin-arm64"; mkdir -p "$d/bin" "$d/lib/node_modules/npm"
    exe "$d/bin/node" <<EOF
#!/bin/sh
[ "\$1" = --version ] && { echo v$v; exit 0; }
exec /usr/local/bin/node "\$@"
EOF
    printf '#!/bin/sh\necho 11.0.0\n' | exe "$d/bin/npm"
    tar -czf "$FX/www/node-$v.tar.gz" -C "$FX/n" "node-v$v-darwin-arm64"
  done
  d="$FX/g"; mkdir -p "$d/bin" "$d/libexec/git-core" "$d/share/git-core/templates" "$d/etc"
  # The made-up portable Git needs the wrapper's variables for anything but --version, like the real one.
  exe "$d/bin/git" <<'EOF'
#!/bin/sh
[ "$1" = --version ] && { echo 'git version 2.56.1'; exit 0; }
[ -d "$GIT_EXEC_PATH" ] && [ -d "$GIT_TEMPLATE_DIR" ] || { echo "git: 'remote-https' is not a git command" >&2; exit 128; }
if [ "$1 $2" = 'config --global' ]; then
  f="$HOME/.gitconfig-fake"; touch "$f"
  if [ $# = 3 ]; then grep "^$3=" "$f" | tail -n 1 | cut -d= -f2- | grep .; exit $?; fi
  printf '%s=%s\n' "$3" "$4" >> "$f"; exit 0
fi
echo "system=$GIT_CONFIG_SYSTEM"
EOF
  tar -czf "$FX/www/git-2.56.1.tar.gz" -C "$d" .
  d="$FX/h/gh_2.103.3_macOS_arm64"; mkdir -p "$d/bin"
  exe "$d/bin/gh" < "$here/mac/fake-gh"
  (cd "$FX/h" && zip -qr "$FX/www/gh-2.103.3.zip" .)
  for v in 1.9.0 1.14.0; do sed "s/FAKE_VERSION/$v/" "$here/mac/fake-b6p" > "$FX/www/b6p-$v"; done
  printf '#!/bin/sh\necho 0.8.2\n' > "$FX/www/b6p-legacy-0.8.2"
  exe "$FX/www/claude-2.1.318" <<EOF
#!/bin/sh
[ "\$1" = install ] || { echo '2.1.318 (Claude Code)'; exit 0; }
mkdir -p "\$HOME/.local/bin"
cp "$here/mac/fake-claude" "\$HOME/.local/bin/claude"; chmod 755 "\$HOME/.local/bin/claude"
EOF
  exe "$FX/stubs/curl" <<'EOF'
#!/bin/sh
# curl, from a folder. It logs its arguments: the tests look there for a leaked token.
echo "curl $*" >> "$STUB_LOG"
out='' url='' cfg=''
while [ $# -gt 0 ]; do
  case "$1" in -o) out="$2"; shift ;; -K) cfg="$(cat)"; shift ;; https://*) url="$1" ;; esac
  shift
done
case "$url" in
  https://gateway.bluestep.net/*)
    case "$cfg" in *"Bearer b6p_g_good"*) printf 200 ;; *) printf "${FAKE_GATEWAY:-401}" ;; esac; exit 0 ;;
  https://raw.githubusercontent.com/*/claude-plugins.mjs) f="$PLUGINS_FILE" ;;
  https://raw.githubusercontent.com/*/tool-versions.json) f="$VERSIONS" ;;
  *) f="$WWW/${url##*/}" ;;
esac
[ -f "$f" ] || { echo "curl: (22) The requested URL returned error: 404" >&2; exit 22; }
cp "$f" "$out"
EOF
}

asset() { printf '{ "url": "https://fake.test/%s", "sha256": "%s" }' "$1" "$(shasum -a 256 "$FX/www/$1" | cut -d' ' -f1)"; }

versions_file() {
  # versions_file NODE B6P -> a tool-versions.json that pins these; the rest is fixed.
  local a
  printf '{ "schema": 1, "tools": {'
  a="$(asset "node-$1.tar.gz")"; printf '"node": { "min": "24.0.0", "pinned": "%s", "assets": { "macos-arm64": %s, "macos-x64": %s } },' "$1" "$a" "$a"
  a="$(asset git-2.56.1.tar.gz)"; printf '"git-portable": { "min": "2.40.0", "pinned": "2.56.1", "assets": { "macos-arm64": %s, "macos-x64": %s } },' "$a" "$a"
  a="$(asset gh-2.103.3.zip)"; printf '"gh": { "min": "2.40.0", "pinned": "2.103.3", "assets": { "macos-arm64": %s, "macos-x64": %s } },' "$a" "$a"
  a="$(asset "b6p-$2")"; printf '"b6p": { "min": "1.8.1", "pinned": "%s", "assets": { "macos-arm64": %s, "macos-x64": %s } },' "$2" "$a" "$a"
  printf '"b6p-legacy": { "min": "0.8.2", "pinned": "0.8.2", "assets": { "macos-arm64": %s } },' "$(asset b6p-legacy-0.8.2)"
  a="$(asset claude-2.1.318)"; printf '"claude": { "min": "2.1.316", "pinned": "2.1.318", "assets": { "macos-arm64": %s, "macos-x64": %s } }' "$a" "$a"
  printf '}, "plugins": { "bluestep-tools": { "id": "bluestep-tools@bluestep", "min": "0.52.0" }, "bluestep-one": { "id": "bluestep-one@bluestep", "requires": ["bluestep-tools"] }, "one-tools": { "id": "one-tools@bluestep-internal", "min": "0.13.0", "requires": ["bluestep-one"], "marketplace": { "name": "bluestep-internal", "source": "https://github.com/Bluestep-Systems/bluestep-ai-internal.git" }, "accessRepo": "Bluestep-Systems/bluestep-ai-internal" } } }\n'
}

# ---------------------------------------------------------------- a case

new_home() {
  H="$C/home"; mkdir -p "$H" "$C/bin"
  export HOME="$H" SHELL=/bin/zsh USER=mac STUB_LOG="$C/stub.log" WWW="$FX/www" VERSIONS="$C/v.json" PLUGINS_FILE="${SCRIPT%/*}/claude-plugins.mjs"
  : > "$STUB_LOG"
  cp "$FX/v-new.json" "$C/v.json"
  export PATH="$C/bin:$FX/stubs:/opt/mac-stubs:/usr/bin:/bin:/usr/sbin:/sbin"
}
run() { OUT="$(/bin/bash "$SCRIPT" "$@" 2>&1 </dev/null)"; CODE=$?; }
tools_only() { run --internal --versions-file "$C/v.json" --skip-token --skip-plugins --skip-git-author "$@"; }

drive() {
  # drive 'text=>keys' ... -- [options]: the "curl | bash" form in a terminal, with someone answering.
  local steps=()
  while [ "$1" != -- ]; do steps[${#steps[@]}]="$1"; shift; done; shift
  OUT="$(/usr/bin/python3 "$here/mac/tty-drive.py" "${steps[@]}" -- /bin/sh -c 's="$1"; shift; cat "$s" | /bin/bash -s -- "$@"' sh "$SCRIPT" --versions-file "$C/v.json" "$@" 2>&1)"; CODE=$?
}
have_tools() {
  # Good copies of everything on the PATH, so a case about the later steps installs nothing.
  printf '#!/bin/sh\n[ "$1" = --version ] && { echo v26.15.1; exit 0; }\nexec /usr/local/bin/node "$@"\n' | exe "$C/bin/node"
  printf '#!/bin/sh\nexport GIT_EXEC_PATH=%s GIT_TEMPLATE_DIR=%s\nexec %s "$@"\n' "$FX/g/libexec/git-core" "$FX/g/share/git-core/templates" "$FX/g/bin/git" | exe "$C/bin/git"
  exe "$C/bin/gh" < "$here/mac/fake-gh"; sed 's/FAKE_VERSION/1.14.0/' "$here/mac/fake-b6p" | exe "$C/bin/b6p"
  printf '#!/bin/sh\necho 0.8.2\n' | exe "$C/bin/b6p-legacy"
}
have_author() { printf 'user.name=Jane Doe\nuser.email=jane@example.com\n' > "$H/.gitconfig-fake"; }
no_token_anywhere() {
  # no_token_anywhere TOKEN: not on screen, not in the log, not in any program's arguments.
  hasnt "$1"
  if grep -rqF -- "$1" "$H/.bluestep/bootstrap" "$STUB_LOG"; then fail "the token is in a log or an argument"; else pass 'the token is in no log and no argument'; fi
}

pass() { echo "ok   $CASE: $1"; }
fail() { printf 'FAIL %s: %s\n' "$CASE" "$1"; printf '%s\n' "$OUT" | tail -n 45 | sed 's/^/     /'; echo "$CASE" >> "$WORK_ROOT/failed"; }
code_is() { if [ "$CODE" = "$1" ]; then pass "exit $1"; else fail "exit $CODE, wanted $1"; fi; }
has() { case "$OUT" in *"$1"*) pass "says: $1" ;; *) fail "does not say: $1" ;; esac; }
hasnt() { case "$OUT" in *"$1"*) fail "says: $1" ;; *) pass "does not say: $1" ;; esac; }
ok_if() { local what="$1"; shift; if "$@"; then pass "$what"; else fail "$what"; fi; }
no_log() { if grep -q "$1" "$STUB_LOG"; then fail "ran: $(grep "$1" "$STUB_LOG" | head -n 1)"; else pass "never ran: $1"; fi; }
snapshot() { (cd "$H" && find . -path ./.bluestep/bootstrap -prune -o -type f -exec shasum {} + | sort; cd "$H" && find . -type l -exec readlink {} + | sort) | shasum; }

# ---------------------------------------------------------------- base and tools

case_refuses() {
  FAKE_OS=Linux run; code_is 1; has 'This script is for macOS'
  FAKE_MACOS=14.7 run; code_is 1; has 'needs macOS 15 or newer'
  run --no-such-option; code_is 2; has 'Unknown option: --no-such-option'
  printf '#!/bin/sh\necho 0\n' | exe "$C/bin/id"
  run; code_is 1; has 'Do not run this with sudo'; rm "$C/bin/id"
  ok_if 'nothing was written' [ ! -e "$H/.bluestep" ]
}
case_parses() {
  OUT="$(/bin/bash -n "$SCRIPT" 2>&1)"; CODE=$?; code_is 0
  ok_if 'pure ASCII' [ "$(LC_ALL=C tr -d '\000-\177' < "$SCRIPT" | wc -c)" -eq 0 ]
  OUT="$(sed '$d' "$SCRIPT" | /bin/bash 2>&1)"; ok_if 'a cut-off download runs nothing' [ -z "$OUT" ]
}
case_dry_run() {
  tools_only --dry-run; code_is 0
  has 'would download https://fake.test/node-26.15.1.tar.gz'; has 'Dry run: nothing was changed'
  no_log '^curl'; no_log 'STUB GIT WAS RUN'
  ok_if 'only the log was written' [ "$(cd "$H" && find . -type f | grep -vc bootstrap/)" -eq 0 ]
}
case_new_mac() {
  mkdir -p "$H/Applications/Claude.app"; printf 'export A=1' > "$H/.zprofile"
  run --internal --versions-file "$C/v.json" --skip-token --no-opt-ins --skip-git-author; code_is 0
  has 'node: installed - 26.15.1'; has 'git: installed - 2.56.1'; has 'gh: installed - 2.103.3'; has 'b6p: installed - 1.14.0'
  has 'b6p-legacy: installed - 0.8.2'; has 'claude: installed - 2.1.318'
  no_log 'STUB GIT WAS RUN'
  ok_if 'the profile keeps its own line' grep -qx 'export A=1' "$H/.zprofile"
  ok_if 'one PATH block' [ "$(grep -c '>>> BlueStep' "$H/.zprofile")" -eq 1 ]
  ok_if 'npm installs outside the Node folder' grep -q 'prefix=${HOME}/.local' "$H/.bluestep/tools/node/lib/node_modules/npm/npmrc"
  ok_if 'npm is linked' [ -x "$H/.bluestep/bin/npm" ]
  ok_if 'the Git wrapper works, with its own system config' [ "$("$H/.bluestep/bin/git" x)" = "system=$H/.bluestep/tools/git/etc/gitconfig" ]
  ok_if 'the Git wrapper respects GIT_CONFIG_SYSTEM' [ "$(GIT_CONFIG_SYSTEM=/mine "$H/.bluestep/bin/git" x)" = 'system=/mine' ]
  ok_if 'no download folder is left' [ -z "$(ls -d "$H"/.bluestep/tools/.[ds]* 2>/dev/null)" ]
  # Again, in the same Terminal window: nothing is downloaded or changed.
  : > "$STUB_LOG"; local before; before="$(snapshot)"
  tools_only; code_is 0; has 'node: ok'; has 'git: ok'; has 'b6p-legacy: ok'; no_log '^curl'
  ok_if 'a second run changes no file' [ "$(snapshot)" = "$before" ]
}
case_intel() { FAKE_ARCH=x86_64 tools_only; code_is 0; has 'platform: macos-x64'; has 'b6p-legacy: skipped'; has 'b6p: installed'; }
case_rosetta() { FAKE_ARCH=x86_64 FAKE_CHIP_ARM64=1 tools_only --dry-run; has 'platform: macos-arm64'; }
case_bad_hash() {
  sed 's/\(b6p-1.14.0", "sha256": "\)[0-9a-f]*/\10000/g' "$FX/v-new.json" > "$C/v.json"
  tools_only; code_is 1; has 'b6p: failed - SHA-256 mismatch'; has 'node: installed'
  ok_if 'nothing was installed from it' [ ! -e "$H/.bluestep/tools/b6p" ]
}
case_no_download() {
  sed 's#fake.test/gh-2.103.3.zip#fake.test/gone.zip#g' "$FX/v-new.json" > "$C/v.json"
  tools_only; code_is 1; has 'gh: failed - download failed: https://fake.test/gone.zip'; has 'b6p: installed'
}
case_update_ours() {
  cp "$FX/v-old.json" "$C/v.json"; tools_only; has 'node: installed - 24.1.0'
  cp "$FX/v-new.json" "$C/v.json"; tools_only; code_is 0; has 'node: updated - 26.15.1'; has '24.1.0 -> 26.15.1'; has 'b6p: updated - 1.14.0'; has 'gh: ok'
  ok_if 'no old folder is left' [ -z "$(ls -d "$H"/.bluestep/tools/*.old-* 2>/dev/null)" ]
}
case_failed_swap() {
  cp "$FX/v-old.json" "$C/v.json"; tools_only; cp "$FX/v-new.json" "$C/v.json"
  exe "$C/bin/mv" <<'EOF'
#!/bin/sh
case "$1 $2" in */.staging.*/tools/node) echo 'mv: busy' >&2; exit 1 ;; esac
exec /bin/mv "$@"
EOF
  tools_only; code_is 0; has 'node: needs you - 24.1.0 is still there and works'
  ok_if 'the old Node still runs' [ "$("$H/.bluestep/bin/node" --version)" = v24.1.0 ]
}
case_blocked_update() {
  # The new Node does not start: the one that works must still be there.
  cp "$FX/v-old.json" "$C/v.json"; tools_only
  mkdir -p "$C/n/node-v26.15.1-darwin-arm64/bin"; printf '#!/bin/sh\necho killed >&2; exit 137\n' | exe "$C/n/node-v26.15.1-darwin-arm64/bin/node"
  mkdir "$C/www"; cp "$FX/www/"* "$C/www/"; tar -czf "$C/www/node-26.15.1.tar.gz" -C "$C/n" .
  export WWW="$C/www"
  sed "s/$(shasum -a 256 "$FX/www/node-26.15.1.tar.gz" | cut -d' ' -f1)/$(shasum -a 256 "$C/www/node-26.15.1.tar.gz" | cut -d' ' -f1)/" "$FX/v-new.json" > "$C/v.json"
  tools_only; has 'node: needs IT - node 26.15.1 does not run on this Mac'; has '24.1.0 is still there and works'
  ok_if 'the old Node still runs' [ "$("$H/.bluestep/bin/node" --version)" = v24.1.0 ]
}
case_cut_short_swap() {
  # A run that died between the two moves left the only good copy aside, and now there is no network.
  tools_only; mv "$H/.bluestep/tools/node" "$H/.bluestep/tools/node.old-20260101000000"; export WWW="$C/none"
  tools_only; code_is 0; has 'node: ok - 26.15.1'
}
case_interrupted() {
  # Ctrl+C (TERM here: bash ignores INT for a program started with &) leaves no download running.
  exe "$C/bin/curl" <<'EOF'
#!/bin/sh
case "$*" in *node-*) echo $$ > "$STUB_LOG.pid"; exec sleep 120 ;; esac
exec "$(dirname "$WWW")/stubs/curl" "$@"
EOF
  /bin/bash "$SCRIPT" --versions-file "$C/v.json" --skip-token --skip-plugins --skip-git-author > "$C/out" 2>&1 </dev/null &
  local pid=$! i=0
  while [ ! -s "$STUB_LOG.pid" ] && [ $i -lt 100 ]; do sleep 0.1; i=$((i + 1)); done
  kill -TERM $pid; wait $pid; CODE=$?; OUT="$(cat "$C/out")"; sleep 0.3
  code_is 130; ok_if 'the download was running' [ -s "$STUB_LOG.pid" ]
  if kill -0 "$(cat "$STUB_LOG.pid")" 2>/dev/null; then fail 'the download still runs'; else pass 'the download was stopped'; fi
}
case_keeps_good_tools() {
  printf '#!/bin/sh\necho v24.9.0\n' | exe "$C/bin/node"; tools_only; code_is 0
  has "node: ok - 24.9.0 at $C/bin/node"; ok_if 'it is not shadowed by a link' [ ! -e "$H/.bluestep/bin/node" ]
}
case_shadowed() {
  # An old Node that .zshrc puts in front (nvm does this) still wins in a new Terminal window.
  printf '#!/bin/sh\necho v18.0.0\n' | exe "$C/bin/node"; echo "export PATH=\"$C/bin:\$PATH\"" > "$H/.zshrc"
  tools_only; code_is 0; has 'node: needs you - 26.15.1 installed at'; has "a new Terminal window finds $C/bin/node (18.0.0) first"
}
case_own_file_in_bin() {
  mkdir -p "$H/.bluestep/bin"; printf '#!/bin/sh\necho 1.0.0\n' | exe "$H/.bluestep/bin/b6p"
  tools_only; code_is 0; has 'b6p: needs you'; has 'delete it and run this script again'
  ok_if "the user's file is untouched" [ "$("$H/.bluestep/bin/b6p")" = 1.0.0 ]
}
case_own_good_file_in_bin() {
  mkdir -p "$H/.bluestep/bin"; printf '#!/bin/sh\necho 1.12.0\n' | exe "$H/.bluestep/bin/b6p"
  tools_only; code_is 0; case "$OUT" in *'b6p: installed - 1.12.0'*|*'b6p: ok - 1.12.0'*) pass 'the good copy is kept' ;; *) fail 'the good copy is kept' ;; esac
}
case_apple_git() {
  mkdir -p "$C/clt/usr/bin"; printf '#!/bin/sh\necho "git version 2.50.1 (Apple Git-155)"\n' | exe "$C/clt/usr/bin/git"
  export FAKE_XCODE="$C/clt"; tools_only; code_is 0; has 'git: ok - 2.50.1 at /usr/bin/git'; ok_if 'no portable Git' [ ! -e "$H/.bluestep/tools/git" ]
}
case_read_only_profile() {
  echo '# mine' > "$H/.zprofile"; chmod 444 "$H/.zprofile"; tools_only; code_is 0; has 'could not be changed; add this line to it'
}
case_bash_user() {
  export SHELL=/bin/bash; echo '# mine' > "$H/.profile"; tools_only; code_is 0; has 'node: installed'
  ok_if 'the block went to ~/.profile' grep -q '>>> BlueStep' "$H/.profile"; ok_if 'no ~/.bash_profile was made' [ ! -e "$H/.bash_profile" ]
}
case_bash_login_user() {
  export SHELL=/bin/bash; echo '# mine' > "$H/.bash_login"; echo '# other' > "$H/.profile"; tools_only; code_is 0
  ok_if 'the block went to ~/.bash_login' grep -q '>>> BlueStep' "$H/.bash_login"; ok_if 'no ~/.bash_profile was made' [ ! -e "$H/.bash_profile" ]
}
case_from_tag() { run --skip-token --skip-plugins --skip-git-author --dry-run; has '/bootstrap-v'; has '/tool-versions.json'; code_is 0; }

# ---------------------------------------------------------------- sign-ins

case_signin_all() {
  have_tools
  drive 'Your full name=>Jane Doe' 'Your work email=>not-an-email' 'Your work email=>jane@example.com' 'Press Enter to sign in (=>' \
    'Press Enter for the browser=>' 'Press Enter to open the browser=>' -- --internal --skip-plugins
  code_is 0; hasnt 'TTY-DRIVE'
  has 'YOUR TURN (1 of 4) - Your name'; has 'YOUR TURN (2 of 4) - GitHub'; has 'YOUR TURN (3 of 4) - BlueStep'; has 'YOUR TURN (4 of 4) - Restart the app'
  has 'git author: installed - pushes will carry Jane Doe <jane@example.com>'
  has 'github login: installed'; has 'platform token: installed - signed in through the browser'
  no_log 'STDIN WAS OPEN'; no_log 'NO KEYBOARD'
  ok_if 'the browser was opened on GitHub' grep -q '^open https://github.com/login/device' "$STUB_LOG"
  ok_if 'git uses the gh login' grep -q '^gh auth setup-git' "$STUB_LOG"
  # Again: nothing to ask.
  drive -- --internal --skip-plugins; code_is 0; has 'git author: ok'; has 'github login: ok'; has 'platform token: ok'; has 'YOUR TURN (1 of 1) - Restart'
}
case_not_staff() {
  # The plain command: no GitHub account is needed, so nothing about it is asked, installed or said.
  drive 'Your full name=>Jane Doe' 'Your work email=>jane@example.com' 'Press Enter for the browser=>' 'Press Enter to open the browser=>' -- --skip-plugins
  code_is 0; hasnt 'TTY-DRIVE'; has 'YOUR TURN (1 of 3) - Your name'; has 'YOUR TURN (2 of 3) - BlueStep'; has 'platform token: installed'
  hasnt 'GitHub'; hasnt 'github login'; hasnt 'gh:'; no_log 'gh-2.103.3'; ok_if 'no gh' [ ! -e "$H/.bluestep/tools/gh" ]
}
case_not_staff_keeps_our_gh() {
  cp "$FX/v-old.json" "$C/v.json"; tools_only; run --versions-file "$C/v.json" --skip-token --skip-plugins --skip-git-author; code_is 0; has 'gh: ok'
}
case_signin_skips() {
  have_tools
  drive 'Your full name=>' 'Press Enter to sign in (=>x' 'Press Enter to sign in (=>s' 'Press Enter for the browser=>S' -- --internal --skip-plugins
  code_is 0; hasnt 'TTY-DRIVE'; has 'git author: skipped'; has 'github login: skipped - you skipped it'
  has 'platform token: needs you - no token stored (sign-in skipped)'; no_log '^gh auth login --hostname'
}
case_mistyped_word() {
  have_tools; have_author; touch "$H/.fake-gh-in"
  drive 'Press Enter for the browser=>skip' 'Press Enter for the browser=>s' -- --skip-plugins
  code_is 0; hasnt 'TTY-DRIVE'; has '(sign-in skipped)'; hasnt '[redacted]'
}
case_github_esc() {
  have_tools; have_author; export FAKE_GH=hang
  drive 'Press Enter to sign in (=>' 'AAAA-1111=>\e\c' 'Press Enter for the browser=>s' -- --internal --skip-plugins
  code_is 0; hasnt 'TTY-DRIVE'; has 'github login: skipped - you stopped the sign-in'; has 'platform token: needs you'
  if pgrep -f '^sleep 60' >/dev/null; then fail 'gh was left waiting'; else pass 'nothing is left waiting'; fi
}
case_github_arrow_key() {
  have_tools; have_author; export FAKE_GH_SECONDS=6
  drive 'Press Enter to sign in (=>' 'AAAA-1111=>\e[A\c' 'Press Enter for the browser=>s' -- --internal --skip-plugins
  code_is 0; has 'github login: installed'
}
case_paste_token() {
  have_tools; have_author; touch "$H/.fake-gh-in"
  drive 'Press Enter for the browser=>t' 'Paste the token, then=>hello-there' 'Paste the token, then=>b6p_g_refused1' 'Paste the token, then=>b6p_g_good12345' -- --internal --skip-plugins
  code_is 0; hasnt 'TTY-DRIVE'; has 'does not look like a platform token'; has 'The gateway refused that token (HTTP 401)'
  has 'platform token: installed - the gateway accepted the token you pasted; stored in b6p'
  no_token_anywhere good12345; no_token_anywhere refused1; no_token_anywhere hello-there
  ok_if 'b6p has it' [ "$(cat "$H/.b6p/token")" = good ]
}
case_token_in_wrong_place() {
  # Typed at the plain question it does show on screen, but it is never used, logged or passed on.
  have_tools; have_author; touch "$H/.fake-gh-in"
  drive 'Press Enter for the browser=>b6p_g_good777' 'Press Enter for the browser=>s' -- --internal --skip-plugins
  code_is 0; has 'Type only T or S here'
  if grep -rqF good777 "$H/.bluestep/bootstrap" "$STUB_LOG"; then fail 'it was logged'; else pass 'it was not logged'; fi
}
case_browser_did_not_finish() {
  have_tools; have_author; touch "$H/.fake-gh-in"; export FAKE_LOGIN=none
  drive 'Press Enter for the browser=>' 'Press Enter to open the browser=>' 'Paste the token, then=>' -- --internal --skip-plugins
  code_is 0; hasnt 'TTY-DRIVE'; has 'BlueStep: not signed in'; has 'platform token: needs you - no token stored (no token entered)'
}
case_gateway_down() {
  have_tools; have_author; touch "$H/.fake-gh-in"; export FAKE_GATEWAY=000
  drive 'Press Enter for the browser=>t' 'Paste the token, then=>b6p_g_far999' -- --internal --skip-plugins
  code_is 0; has 'platform token: needs you - could not reach the gateway'; has 'stored in b6p unchecked'; no_token_anywhere far999
}
case_stored_tokens() {
  have_tools; have_author; touch "$H/.fake-gh-in"; mkdir -p "$H/.b6p"; : > "$H/.b6p/secrets.enc"
  echo good > "$H/.b6p/token"; drive -- --internal --skip-plugins; has 'platform token: ok'
  echo far > "$H/.b6p/token"; drive -- --internal --skip-plugins; has 'platform token: needs you - b6p holds a token, but it could not be checked'
  echo bad > "$H/.b6p/token"; drive 'Press Enter for the browser=>' 'Press Enter to open the browser=>' -- --internal --skip-plugins
  has 'was refused (token-invalid)'; has 'platform token: installed'
  rm "$H/.b6p/token"; drive 'Press Enter for the browser=>s' -- --internal --skip-plugins; has 'no token in it'; code_is 0
}
case_old_variable() {
  have_tools; have_author; touch "$H/.fake-gh-in"; export B6PT_TOKEN=b6p_g_good555
  mkdir -p "$H/Applications/Cursor.app"
  drive -- --internal --skip-plugins; code_is 0; has 'platform token: installed - the gateway accepted the token from B6PT_TOKEN'
  has 'YOUR TURN (1 of 1) - Restart'
  has 'cursor: gateway token: ok'; no_token_anywhere good555
  export B6PT_TOKEN=''; drive -- --internal --skip-plugins; has 'cursor: gateway token: needs you - Cursor reads the platform token'
}
case_no_terminal() {
  have_tools; run --internal --versions-file "$C/v.json" --skip-plugins; code_is 0
  has 'git author: skipped - no one to ask'; has 'github login: needs you - not signed in, and there is no terminal'
  has 'platform token: needs you - no token stored, and there is no terminal'
}
case_signin_dry_run() {
  have_tools; run --internal --versions-file "$C/v.json" --skip-plugins --dry-run; code_is 0
  has 'git author: would install'; has 'github login: would install'; has 'platform token: would install'; no_log 'auth login'; no_log 'auth set'
}

# ---------------------------------------------------------------- plugins

have_claude() { mkdir -p "$H/Applications/Claude.app" "$H/.local/bin"; exe "$H/.local/bin/claude" < "$here/mac/fake-claude"; }
signed_in() { have_author; mkdir -p "$H/.b6p"; : > "$H/.b6p/secrets.enc"; echo good > "$H/.b6p/token"; }
fake_codex() {
  exe "$C/bin/codex" <<'EOF'
#!/bin/sh
echo "codex $*" >> "$STUB_LOG"
f="$HOME/.codex/config.toml"; mkdir -p "$HOME/.codex"
case "$*" in
  'plugin --help') printf 'Commands:\n  add   Install a plugin\n  list  List\n' ;;
  'plugin marketplace add '*) printf '[marketplaces.bluestep]\nsource_type = "git"\nsource = "%s"\n' "$4" >> "$f" ;;
  'plugin add '*) printf '[plugins."%s"]\nenabled = true\n' "$3" >> "$f" ;;
  *) exit 1 ;;
esac
EOF
}
case_plugins_not_staff() {
  have_tools; have_claude; signed_in
  drive 'Install phi-guard now?=>y' 'Install bluestep-one now?=>' --
  code_is 0; hasnt 'TTY-DRIVE'; has 'YOUR TURN (1 of 3) - Install phi-guard?'; has 'YOUR TURN (3 of 3) - Restart'
  has 'claude-code: bluestep-tools: installed'; has 'claude-code: core-tools: installed'; has 'claude-code: phi-guard: installed'
  has 'claude-code: bluestep-one: skipped - opt-in, not chosen (you answered N)'; hasnt 'one-tools'; hasnt 'GitHub sign-in'; no_log '^gh '
  # Again: nothing changes. bluestep-one is still missing, so it is asked again.
  local before; before="$(snapshot)"
  drive 'Install bluestep-one now?=>' --; code_is 0; has 'claude-code: phi-guard: ok'; ok_if 'a second run changes no file' [ "$(snapshot)" = "$before" ]
}
case_plugins_staff() {
  have_tools; have_claude; signed_in; touch "$H/.fake-gh-in"; export FAKE_GH_ACCESS=1
  drive 'Install phi-guard now?=>n' 'Install one-tools now?=>y' -- --internal
  code_is 0; hasnt 'TTY-DRIVE'; has 'claude-code: one-tools: installed'; has 'claude-code: bluestep-one: installed'; has 'also type /one-setup'; hasnt 'Install bluestep-one?'
}
case_plugins_staff_without_access() {
  have_tools; have_claude; signed_in; touch "$H/.fake-gh-in"
  run --versions-file "$C/v.json" --one-tools; code_is 0
  has 'claude-code: one-tools: needs you - ask for access to Bluestep-Systems/bluestep-ai-internal: your GitHub login cannot see it'; has 'claude-code: bluestep-one: installed'
}
case_plugins_staff_without_github() {
  have_tools; have_claude; signed_in
  run --versions-file "$C/v.json" --internal --skip-github; code_is 0; has 'claude-code: one-tools: skipped - not offered: it needs a GitHub sign-in'
}
case_plugins_codex_and_cursor() {
  have_tools; fake_codex; signed_in; mkdir -p "$H/Applications/Cursor.app"
  run --versions-file "$C/v.json" --phi-guard; code_is 0
  has 'codex: marketplace bluestep: installed'; has 'codex: bluestep-tools: installed'; has 'codex: phi-guard: installed'; has 'codex: hook trust: needs you'
  has 'install bluestep-tools and phi-guard from it'; hasnt 'claude-code:'
  printf '[hooks.state."bluestep-tools@bluestep:x"]\ntrusted_hash = "1"\n[hooks.state."phi-guard@bluestep:x"]\ntrusted_hash = "1"\n' >> "$H/.codex/config.toml"
  run --versions-file "$C/v.json"; has 'codex: marketplace bluestep: ok - registered, git Bluestep-Systems/bluestep-ai'; has 'codex: phi-guard: ok'; hasnt 'codex: hook trust'
}
case_plugins_no_node() {
  sed 's#fake.test/node-26.15.1.tar.gz#fake.test/gone.tar.gz#g' "$FX/v-new.json" > "$C/v.json"; have_claude; signed_in
  run --versions-file "$C/v.json" --skip-token; code_is 1; has 'claude-code: plugins: skipped - it needs Node.js'
}
case_plugins_wrong_helper() {
  # Under curl | bash the helper comes from the tag; one with another hash never runs.
  have_tools; have_claude; signed_in; echo 'console.log("no")' > "$C/other.mjs"; export PLUGINS_FILE="$C/other.mjs"
  OUT="$(/bin/bash -s -- --versions-file "$C/v.json" < "$SCRIPT" 2>&1)"; CODE=$?; code_is 1; has 'claude-code: plugins: failed - claude-plugins.mjs is not the one'
}
case_plugins_no_apps() { have_tools; signed_in; run --versions-file "$C/v.json"; code_is 0; has 'plugins: skipped - no agent tool found'; }
case_plugins_dry_run() {
  have_claude; run --versions-file "$C/v.json" --dry-run; code_is 0; has 'claude-code: plugins: would install'
  have_tools; run --versions-file "$C/v.json" --dry-run; code_is 0; has 'claude-code: bluestep-tools: would install'; no_log 'claude plugin \(install\|marketplace add\)'
}

# ---------------------------------------------------------------- run

make_fixtures
versions_file 26.15.1 1.14.0 > "$FX/v-new.json"
versions_file 24.1.0 1.9.0 > "$FX/v-old.json"
[ $# -gt 0 ] || set -- $(sed -n 's/^case_\([a-z_0-9]*\)() .*/\1/p' "$0")
started=0
for c in "$@"; do
  ( CASE="$c"; C="$WORK_ROOT/$c"; mkdir -p "$C"; new_home; "case_$c" ) > "$WORK_ROOT/$c.out" 2>&1 &
  started=$((started + 1)); [ $((started % 8)) -eq 0 ] && wait
done
wait
for c in "$@"; do
  # A case that stopped early printed nothing; count it as failed too.
  grep -qE '^(ok|FAIL)' "$WORK_ROOT/$c.out" || { echo "FAIL $c: printed no check"; echo "$c" >> "$WORK_ROOT/failed"; }
  cat "$WORK_ROOT/$c.out"
done
if [ -s "$WORK_ROOT/failed" ]; then echo "failed: $(sort -u "$WORK_ROOT/failed" | tr '\n' ' ')"; exit 1; fi
echo "all $# bootstrap cases passed under bash $BASH_VERSION"
