#!/bin/bash
# Runs the macOS bootstrap for real on a GitHub runner, as a new standard user, on a Mac with no
# Xcode: a dry run, a real run with the public plugins, a second run that must change nothing, and
# the staff option. Nobody signs in to anything. ci.yml runs it; nothing else should.
#
#   macos-smoke.sh prepare   as the runner's admin: adds the user, moves Xcode aside, copies the files
#   macos-smoke.sh run       the same admin: starts "user" as that user, with a new Mac's environment
#   macos-smoke.sh user      as that user: the checks
#
# It adds a user and moves Xcode, so it refuses to run anywhere but on a throwaway runner.
if [ "${GITHUB_ACTIONS:-}" != true ] || [ "${RUNNER_ENVIRONMENT:-}" != github-hosted ] || [ "$(uname -s)" != Darwin ]; then
  echo 'macos-smoke.sh runs only on a GitHub-hosted Mac runner: it adds a user and moves Xcode aside.' >&2
  exit 2
fi
USER_NAME=bstest
SHARE=/Users/Shared/bootstrap-smoke
SCRIPT="$SHARE/bootstrap/bootstrap.sh"
VERSIONS="$SHARE/tool-versions.json"
failed=0

ok() { echo "ok   $1"; }
bad() { echo "::error title=macOS bootstrap::$1"; failed=1; }

prepare() {
  local d repo found
  repo="$(cd "$(dirname "$0")/../.." && pwd)"
  # The password is random and never used: the runner's admin switches to this user with sudo.
  sudo sysadminctl -addUser $USER_NAME -fullName 'BS Test' -password "$(openssl rand -hex 16)" -shell /bin/zsh >/dev/null 2>&1
  sudo createhomedir -c -u $USER_NAME >/dev/null 2>&1
  id $USER_NAME || { bad 'the test user was not created'; exit 1; }
  if id -Gn $USER_NAME | tr ' ' '\n' | grep -qx admin; then bad 'the test user is an admin'; exit 1; fi
  for d in /Applications/Xcode*.app /Library/Developer/CommandLineTools; do
    if [ -e "$d" ]; then sudo mv "$d" "$d.hidden"; fi
  done
  sudo rm -f /var/db/xcode_select_link
  # The runner's Homebrew tools reach every login shell through /etc/paths and /etc/paths.d.
  sudo rm -f /etc/paths.d/*omebrew*
  for d in node npm npx git gh b6p claude; do
    if [ -e "/usr/local/bin/$d" ] || [ -L "/usr/local/bin/$d" ]; then sudo mv "/usr/local/bin/$d" "/usr/local/bin/$d.hidden"; fi
  done
  found="$(as_user /bin/zsh -l -c 'whence -p node npm gh b6p claude; whence -p git | grep -vx /usr/bin/git')"
  if [ -n "$found" ]; then bad "a new Terminal still finds the runner's own tools: $(echo $found)"; exit 1; fi
  mkdir -p "$SHARE/tools"
  cp -R "$repo/bootstrap" "$SHARE/"
  cp -R "$repo/tools/bootstrap-test" "$SHARE/tools/"
  cp "$repo/plugins/bluestep-tools/skills/b6p-setup/assets/tool-versions.json" "$VERSIONS"
  chmod -R a+rX "$SHARE"
}

# as_user CMD...: as the test user, with the environment a new Mac gives.
as_user() {
  local home
  home="$(dscl . -read /Users/$USER_NAME NFSHomeDirectory | awk '{ print $2 }')"
  cd / && sudo -u $USER_NAME env -i HOME="$home" USER=$USER_NAME LOGNAME=$USER_NAME SHELL=/bin/zsh TERM=dumb LANG=en_US.UTF-8 \
    PATH=/usr/bin:/bin:/usr/sbin:/sbin GITHUB_ACTIONS=true RUNNER_ENVIRONMENT=github-hosted "$@"
}

bootstrap() {
  # bootstrap NAME SHELL-PREFIX... -- OPTIONS: runs it, keeps its output in $OUT_FILE, wants exit 0.
  local name="$1" code; shift
  OUT_FILE="$HOME/$name.txt"
  echo "::group::bootstrap.sh $*"
  # A login shell, so the PATH is the one a new Terminal window has.
  /bin/zsh -l -c 'exec /bin/bash "$@"' zsh "$SCRIPT" --versions-file "$VERSIONS" "$@" </dev/null 2>&1 | tee "$OUT_FILE"
  code=${PIPESTATUS[0]}
  echo '::endgroup::'
  if [ "$code" = 0 ]; then ok "$name: exit 0"; else bad "$name: exit $code"; fi
}
status_is() {
  # status_is ITEM STATUS: the item's own line, "  ITEM: STATUS - ...".
  local line
  line="$(grep -F "  $1: " "$OUT_FILE" | head -n 1)"
  case "$line" in *"  $1: $2 - "*) ok "$1: $2" ;; *) bad "$1 is not '$2': ${line:-no line}" ;; esac
}
not_said() { if grep -qi -- "$1" "$OUT_FILE"; then bad "it says '$1': $(grep -i -- "$1" "$OUT_FILE" | head -n 1)"; else ok "nothing about '$1'"; fi; }
pinned() { plutil -extract "tools.$1.pinned" raw -o - "$VERSIONS"; }
state() {
  # Everything a second run must leave alone.
  cat "$HOME/.zprofile" "$HOME/.claude/settings.json" "$HOME/.claude/plugins/installed_plugins.json" 2>/dev/null | shasum
  ls -l "$HOME/.bluestep/bin" "$HOME/.bluestep/tools" | shasum
}

user() {
  local t spec got before
  cd "$HOME" || exit 1
  echo "macOS $(sw_vers -productVersion) $(uname -m), $(/bin/bash --version | head -n 1), $(id -un)"
  if sudo -n true 2>/dev/null; then bad 'this user can use sudo'; else ok 'no sudo'; fi
  if xcode-select -p >/dev/null 2>&1; then bad 'the developer tools are still there'; else ok 'no developer tools'; fi
  mkdir -p "$HOME/Applications/Claude.app"   # so the Claude part runs; the app itself is not needed

  bootstrap dry-run --dry-run
  for t in node git b6p claude; do status_is $t 'would install'; done
  if [ -e "$HOME/.bluestep/tools" ] || [ -e "$HOME/.zprofile" ]; then bad 'the dry run changed something'; else ok 'the dry run changed nothing'; fi

  bootstrap first-run --phi-guard --bluestep-one
  for t in node git b6p claude 'claude-code: marketplace bluestep' 'claude-code: bluestep-tools' 'claude-code: core-tools' \
    'claude-code: phi-guard' 'claude-code: bluestep-one' 'claude-code: auto-update bluestep'; do status_is "$t" installed; done
  if [ "$(uname -m)" = arm64 ]; then status_is b6p-legacy installed; else status_is b6p-legacy skipped; fi
  not_said 'github login'; not_said 'one-tools'
  if [ -e "$HOME/.bluestep/tools/gh" ]; then bad 'gh was installed without --internal'; else ok 'no gh'; fi

  for t in node git b6p claude; do
    spec=$t; [ $t = git ] && spec=git-portable
    got="$(/bin/zsh -l -c "$t --version" 2>&1 | head -n 1)"
    case "$got" in *"$(pinned $spec)"*) ok "a new Terminal runs $t: $got" ;; *) bad "a new Terminal runs $t: $got, not $(pinned $spec)" ;; esac
  done
  if /bin/zsh -l -c 'git clone -q --depth 1 https://github.com/Bluestep-Systems/bluestep-ai.git clone && git init -q new && git -C new -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m t'; then
    ok 'the portable Git clones over HTTPS and commits'
  else
    bad 'the portable Git cannot clone or commit'
  fi
  if /bin/zsh -l -c 'npm install -g --silent is-number@7.0.0' && [ -d "$HOME/.local/lib/node_modules/is-number" ]; then ok 'npm installs global packages outside the Node folder'; else bad 'npm install -g did not go to ~/.local'; fi
  if pgrep -f 'Install Command Line Developer Tools' >/dev/null; then bad "Apple's installer window was opened"; else ok "Apple's installer was not opened"; fi

  before="$(state)"
  bootstrap second-run --phi-guard --bluestep-one
  for t in node git b6p claude 'claude-code: bluestep-tools' 'claude-code: bluestep-one' 'claude-code: auto-update bluestep'; do status_is "$t" ok; done
  not_said 'downloading'
  if [ "$(state)" = "$before" ]; then ok 'the second run changed nothing'; else bad 'the second run changed something'; fi

  bootstrap staff-run --internal --no-opt-ins --skip-github
  status_is gh installed; status_is 'github login' skipped; status_is node ok
  case "$(/bin/zsh -l -c 'gh --version' 2>&1)" in *"$(pinned gh)"*) ok 'a new Terminal runs gh' ;; *) bad 'a new Terminal does not run the pinned gh' ;; esac

  echo '::group::launcher-test.sh'
  if /bin/zsh -l -c "exec /bin/bash $SHARE/tools/bootstrap-test/launcher-test.sh"; then ok 'the launcher test passes'; else bad 'the launcher test failed'; fi
  echo '::endgroup::'
  exit $failed
}

case "${1:-}" in prepare) prepare ;; run) as_user /bin/bash "$SHARE/tools/bootstrap-test/macos-smoke.sh" user ;; user) user ;; *) echo 'usage: macos-smoke.sh prepare|run|user'; exit 2 ;; esac
