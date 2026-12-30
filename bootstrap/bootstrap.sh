#!/bin/bash
# BlueStep machine bootstrap for macOS: installs the tools the BlueStep agent plugins need, for this
# user only and with no admin rights. Run it yourself, in Terminal, never from an agent.
#
# People run it through the launcher (install.sh). From a file you downloaded, checked and read:
#   bash bootstrap.sh [options]
#
# What it does: finds your AI apps; installs Node.js, Git, gh, b6p, b6p-legacy and the Claude Code CLI
# when they are missing or too old, at the versions and SHA-256 in tool-versions.json; asks for your
# git name and email; offers the BlueStep sign-in; installs the plugins; prints a summary.
# Everything it installs is public. Only one-tools, for BlueStep staff, needs a GitHub account, so gh,
# the GitHub sign-in and one-tools come only with --internal.
# It is the Mac twin of bootstrap.ps1: same steps, options, status words and exit codes. The why is in
# docs/decisions/machine-bootstrap.md.
#
# Where things go:
#   ~/.bluestep/tools/       this script's own copies of the tools
#   ~/.bluestep/bin/         links to them, and a small wrapper for Git
#   ~/.bluestep/bootstrap/   one log per run; it never holds a token
#   ~/.zprofile              one marked block that puts ~/.bluestep/bin on the PATH (bash:
#                            ~/.bash_profile or ~/.profile)
#
# For maintainers: pure ASCII, and only the bash 3.2 and commands that a new Mac has. Everything is in
# functions called on the last line, so a download cut off halfway runs nothing. Under "curl | bash"
# stdin is this script: questions are read from /dev/tty, and every child gets its own stdin.

# Keep in step with bootstrap/version.json (the script cannot read that file under curl | bash).
SCRIPT_VERSION='1.7.0'
REPO='Bluestep-Systems/bluestep-ai'
VERSIONS_PATH='plugins/bluestep-tools/skills/b6p-setup/assets/tool-versions.json'
MIN_MACOS=15
# SHA-256 of bootstrap/claude-plugins.mjs, the part of the plugin step that runs in Node. CI checks it.
HELPER_SHA256='ed683ac4f0478345adc1fc553d4de68a47b45d4316465d90f4df81f7280c0605'
RAW_URL="${BLUESTEP_BOOTSTRAP_RAW:-https://raw.githubusercontent.com/$REPO}"
GATEWAY_URL='https://gateway.bluestep.net/mcp'
TOKEN_DOCS_URL='https://gateway.bluestep.net/support/docs/Building/Authentication-and-tokens/Create-a-platform-token'

BS_HOME="$HOME/.bluestep"
TOOLS="$BS_HOME/tools"
BIN="$BS_HOME/bin"
LOCAL_BIN="$HOME/.local/bin"
MARK_BEGIN='# >>> BlueStep tools >>>'
MARK_END='# <<< BlueStep tools <<<'
WRAPPER_MARK='# BlueStep bootstrap: wrapper for the portable Git'

DRY_RUN='' VERSIONS_FILE='' REF='' SKIP_TOKEN='' SKIP_GITHUB='' SKIP_GIT_AUTHOR='' SKIP_PLUGINS=''
OPT_PHI_GUARD='' OPT_ONE_TOOLS='' OPT_BLUESTEP_ONE='' NO_OPT_INS='' STAFF=''
LOG_FILE='' WORK='' VF='' PAIR=''
R_ITEM=(); R_STATUS=(); R_DETAIL=()
SECRETS=()
PLANNED=' ' TURN_USED=0 TURN_LAST='' OLD_TOKEN='' GITHUB_IN='' TTY_STATE=''
HELPER='' HELPER_WHY='' LACKS=' ' FLAGS=' ' PHI_LACKS='' PHI_YES='' PHI_HOW='' ONE_YES='' CHOICES=()
APP_CLAUDE_CLI='' APP_CLAUDE='' APP_CURSOR='' APP_CODEX=''
C_RED='' C_GREEN='' C_YELLOW='' C_CYAN='' C_DIM='' C_TURN='' C_OFF=''

usage() {
  cat <<'EOF'
BlueStep machine bootstrap for macOS. Options:
  --internal           for BlueStep staff: also gh, the GitHub sign-in and one-tools
  --dry-run            only look, and say what a real run would do
  --skip-token         skip the GitHub and BlueStep sign-ins
  --skip-github        with --internal: skip only the GitHub sign-in
  --skip-git-author    do not ask for your name and work email
  --skip-plugins       skip the plugins, and the Claude Code CLI only they need
  --phi-guard          install phi-guard without asking
  --one-tools          install one-tools without asking (Claude only; implies --internal)
  --bluestep-one       install bluestep-one without asking (Claude only)
  --no-opt-ins         do not ask about the optional plugins
  --versions-file F    use a local tool-versions.json
  --ref REF            load tool-versions.json from this branch, tag or commit
  --help               show this
EOF
}

# ------------------------------------------------------------------ log, redaction, output

add_secret() { [ "${#1}" -ge 4 ] && SECRETS[${#SECRETS[@]}]="$1"; return 0; }

redact() {
  # Prints its argument without any token: the registered ones, then anything shaped like one. The
  # text goes to sed through a builtin, so it is in no process's arguments.
  local t="$1" s
  for s in "${SECRETS[@]}"; do t="${t//"$s"/[redacted]}"; done
  case "$t" in
    *b6p*_*|*gh[pousr]_*|*github_pat_*|*[Aa]uthorization:*)
      printf '%s\n' "$t" | sed -E \
        -e 's/(b6pt_|b6p_[gto]_)[A-Za-z0-9_.-]+/\1[redacted]/g' \
        -e 's/(gh[pousr]_|github_pat_)[A-Za-z0-9_]+/\1[redacted]/g' \
        -e 's/([Aa]uthorization: *([Bb]earer|[Tt]oken|[Bb]asic) +)[^ ]+/\1[redacted]/g' ;;
    *) printf '%s\n' "$t" ;;
  esac
}

log() {
  # log TEXT [LEVEL]
  [ -n "$LOG_FILE" ] || return 0
  printf '%s [%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "${2:-info}" "$(redact "$1")" >> "$LOG_FILE" 2>/dev/null
  return 0
}

say() {
  # say TEXT [info|warn|error|step|ok]
  local t c=''
  t="$(redact "$1")"
  log "$1" "${2:-info}"
  case "${2:-info}" in
    warn) c="$C_YELLOW" ;; error) c="$C_RED" ;; ok) c="$C_GREEN" ;; step) c="$C_CYAN"; echo ;;
  esac
  printf '%s%s%s\n' "$c" "$t" "${c:+$C_OFF}"
}

level_of() {
  case "$1" in ok|installed|updated) echo ok ;; failed) echo error ;; 'needs you'|'needs IT') echo warn ;; *) echo info ;; esac
}

result() {
  # result ITEM STATUS DETAIL. Status: ok | installed | updated | would install | would update |
  # needs you | needs IT | failed | skipped
  local n=${#R_ITEM[@]}
  R_ITEM[$n]="$1"; R_STATUS[$n]="$2"; R_DETAIL[$n]="$(redact "$3")"
  say "  $1: $2 - $3" "$(level_of "$2")"
}

activity() { say "    $1${2:+ - $2}..."; }

# ------------------------------------------------------------------ running programs

kill_tree() {
  local c
  for c in $(pgrep -P "$1" 2>/dev/null); do kill_tree "$c"; done
  kill "$1" 2>/dev/null
}

capture() {
  # capture SECONDS CMD...  -> OUT, ERR, RC, TIMED_OUT. No keyboard, and a time limit, so a program
  # that waits or opens a window cannot hang the run. ACTIVITY (one use) prints a "still working"
  # line every 10 s. WATCH_FILE (one use) adds how much of that file is there. Never put a secret in
  # the arguments: STDIN_TEXT (one use) is written to the program's stdin by a builtin.
  local limit="$1" pid start next=10 now activity="$ACTIVITY" watch="$WATCH_FILE" text="$STDIN_TEXT" size
  shift
  ACTIVITY=''; WATCH_FILE=''; STDIN_TEXT=''; TIMED_OUT=''
  if [ -n "$text" ]; then
    printf '%s\n' "$text" | "$@" >"$WORK/out" 2>"$WORK/err" &
  else
    "$@" >"$WORK/out" 2>"$WORK/err" </dev/null &
  fi
  pid=$!; text=''; start=$SECONDS
  sleep 0.05
  while kill -0 "$pid" 2>/dev/null; do
    now=$((SECONDS - start))
    if [ "$now" -ge "$limit" ]; then TIMED_OUT=1; kill_tree "$pid"; break; fi
    if [ -n "$activity" ] && [ "$now" -ge "$next" ]; then
      size=''
      if [ -n "$watch" ] && [ -f "$watch" ]; then size=" ($(($(wc -c < "$watch") / 1048576)) MB so far)"; fi
      printf '%s      still working... %s s%s%s\n' "$C_DIM" "$next" "$size" "$C_OFF"
      next=$((next + 10))
    fi
    sleep 0.2
  done
  wait "$pid" 2>/dev/null; RC=$?
  OUT="$(tr -d '\000' < "$WORK/out")"; ERR="$(tr -d '\000' < "$WORK/err")"
  if [ -n "$TIMED_OUT" ]; then RC=124; ERR="timed out after $limit s"; fi
  return "$RC"
}

tail_text() {
  # The last two lines of what capture got, for a report line.
  printf '%s\n%s\n' "$OUT" "$ERR" | grep -v '^[[:space:]]*$' | tail -n 2 | tr '\n' ' ' | cut -c1-300 | sed 's/ *$//'
}

# ------------------------------------------------------------------ versions

version_of() {
  # The first x.y[.z...] in the text: "git version 2.50.1 (Apple Git-155)" -> 2.50.1
  local re='([0-9]+(\.[0-9]+)+)'
  [[ "$1" =~ $re ]] && printf '%s' "${BASH_REMATCH[1]}"
}

version_lt() {
  # version_lt A B: true when A is below B. Missing parts count as 0.
  local a b i x y n
  IFS=. read -r -a a <<< "$1"; IFS=. read -r -a b <<< "$2"
  n=${#a[@]}; [ "${#b[@]}" -gt "$n" ] && n=${#b[@]}
  for ((i = 0; i < n; i++)); do
    x=$((10#${a[$i]:-0})); y=$((10#${b[$i]:-0}))
    [ "$x" -lt "$y" ] && return 0
    [ "$x" -gt "$y" ] && return 1
  done
  return 1
}

vf() {
  # vf KEY.PATH -> the value in the versions file, or nothing. plutil is part of macOS.
  local v
  v="$(plutil -extract "$1" raw -o - "$VF" 2>/dev/null)" && printf '%s' "$v"
}

test_copy() {
  # test_copy PATH -> T_VERSION, T_NOTE; true when "PATH --version" works and names a version.
  capture 30 "$1" --version
  T_VERSION="$(version_of "$OUT $ERR")"
  T_NOTE="$(printf '%s\n%s\n' "$OUT" "$ERR" | grep -v '^[[:space:]]*$' | head -n 1)"
  if [ "$RC" = 0 ] && [ -n "$T_VERSION" ]; then return 0; fi
  T_NOTE="--version exit $RC: $T_NOTE"
  return 1
}

# ------------------------------------------------------------------ PATH

profile_file() {
  # The file a new Terminal window of this user's shell reads at login.
  local f
  case "${SHELL:-/bin/zsh}" in
    */bash)
      # bash reads the first of these that exists, so a new one would hide the user's own.
      for f in .bash_profile .bash_login .profile; do
        if [ -e "$HOME/$f" ]; then echo "$HOME/$f"; return; fi
      done
      echo "$HOME/.bash_profile" ;;
    *) echo "${ZDOTDIR:-$HOME}/.zprofile" ;;
  esac
}

path_line() { printf '%s\n' 'export PATH="$HOME/.bluestep/bin:$HOME/.local/bin:$PATH"'; }

profile_has_block() { grep -qF "$MARK_BEGIN" "$(profile_file)" 2>/dev/null; }

add_profile_block() {
  # Adds the marked block once. False when the file cannot be written.
  local f
  f="$(profile_file)"
  profile_has_block && return 0
  if [ -e "$f" ] && [ ! -w "$f" ]; then return 1; fi
  {
    if [ -s "$f" ] && [ -n "$(tail -c 1 "$f")" ]; then echo; fi
    printf '%s\n' "$MARK_BEGIN"; path_line; printf '%s\n' "$MARK_END"
  } 2>/dev/null >> "$f" || return 1
  log "added the PATH block to $f"
}

session_path() {
  # Puts our folders in front for the rest of this run.
  case ":$PATH:" in "$BIN:"*|":$BIN:"*) ;; *) PATH="$BIN:$PATH" ;; esac
  case ":$PATH:" in *":$LOCAL_BIN:"*) ;; *) PATH="$BIN:$LOCAL_BIN:${PATH#"$BIN:"}" ;; esac
  export PATH
  hash -r
}

in_new_shell() {
  # in_new_shell TOOL -> the copy a new Terminal window finds. The shell runs in a session of its own
  # (perl setsid), so an interactive zsh cannot take this terminal away from the script.
  local sh="${SHELL:-/bin/zsh}" find='whence -p'
  case "$sh" in */bash) find='type -P' ;; */zsh) ;; *) sh=/bin/zsh ;; esac
  capture 20 env -i HOME="$HOME" USER="${USER:-}" LOGNAME="${LOGNAME:-${USER:-}}" SHELL="$sh" TERM=dumb ${ZDOTDIR:+ZDOTDIR="$ZDOTDIR"} \
    PATH=/usr/bin:/bin:/usr/sbin:/sbin perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV or exit 127' \
    "$sh" -l -i -c "printf 'BS-FOUND:%s\n' \"\$($find $1)\""
  printf '%s\n' "$OUT" | sed -n 's/^.*BS-FOUND://p' | head -n 1
}

# ------------------------------------------------------------------ downloads

use_system_proxy() {
  # curl does not read the macOS proxy setting by itself.
  local p host port
  [ -z "${https_proxy:-}${HTTPS_PROXY:-}${ALL_PROXY:-}${all_proxy:-}" ] || return 0
  command -v scutil >/dev/null 2>&1 || return 0
  p="$(scutil --proxy 2>/dev/null)"
  case "$p" in *'HTTPSEnable : 1'*) ;; *) return 0 ;; esac
  host="$(printf '%s\n' "$p" | sed -n 's/^ *HTTPSProxy : //p')"
  port="$(printf '%s\n' "$p" | sed -n 's/^ *HTTPSPort : //p')"
  [ -n "$host" ] || return 0
  export https_proxy="http://$host${port:+:$port}"
  log "using the system proxy $host${port:+:$port}"
}

sha256_of() { shasum -a 256 "$1" | awk '{ print $1 }'; }

download() {
  # download URL SHA256 FILE LABEL ETA. False, with FAIL set, when it did not arrive or its hash is
  # not the pinned one; then the file is gone, so nothing can be installed from it.
  local got
  FAIL=''
  case "$1" in https://*) ;; *) FAIL="refusing a non-HTTPS URL: $1"; return 1 ;; esac
  log "    downloading $1"
  activity "Downloading $4" "$5"
  ACTIVITY=1 WATCH_FILE="$3"
  if ! capture 1800 curl -fsSL --proto '=https' --connect-timeout 30 --retry 2 -A "bluestep-bootstrap/$SCRIPT_VERSION (macOS)" -o "$3" "$1"; then
    FAIL="download failed: $1 : $(tail_text)"; rm -f "$3"; return 1
  fi
  got="$(sha256_of "$3")"
  if [ "$got" != "$2" ]; then
    rm -f "$3"
    FAIL="SHA-256 mismatch for $1 (expected $2, got $got); nothing was installed from it"; return 1
  fi
  say "    SHA-256 ok ($(printf '%s' "$got" | cut -c1-12)...)"
}

# ------------------------------------------------------------------ installing a tool

swap_in() {
  # swap_in NEW TARGET: the old folder is set aside, the new one moved in, and only then is the old
  # one deleted. If the new one cannot be moved in, the old one goes back. SWAP_FAILED tells the
  # caller it was this step, and not the download.
  local old=''
  if [ -e "$2" ]; then
    old="$2.old-$(date '+%Y%m%d%H%M%S')"
    if ! mv "$2" "$old" 2>"$WORK/mv"; then SWAP_FAILED=1; FAIL="$(cat "$WORK/mv")"; return 1; fi
  fi
  if ! mv "$1" "$2" 2>"$WORK/mv"; then
    SWAP_FAILED=1; FAIL="$(cat "$WORK/mv")"
    if [ -n "$old" ]; then rm -rf "$2"; mv "$old" "$2"; fi
    return 1
  fi
  if [ -n "$old" ]; then rm -rf "$old"; fi
  return 0
}

our_exe() {
  # our_exe TOOL -> the program inside this script's own copy.
  case "$1" in
    node) echo "$TOOLS/node/bin/node" ;; git) echo "$TOOLS/git/bin/git" ;; gh) echo "$TOOLS/gh/bin/gh" ;;
    claude) echo "$LOCAL_BIN/claude" ;; *) echo "$TOOLS/$1/$1" ;;
  esac
}

is_ours() {
  # is_ours FILE: a link into our tools folder, our Git wrapper, or a file in the tools folder.
  local to
  case "$1" in "$TOOLS"/*) return 0 ;; esac
  if [ -L "$1" ]; then to="$(readlink "$1")"; case "$to" in "$TOOLS"/*) return 0 ;; esac; fi
  [ -f "$1" ] && head -n 2 "$1" 2>/dev/null | tr -d '\000' | grep -qF "$WRAPPER_MARK"
}

write_git_wrapper() {
  # The portable Git is built for the folder "/", so on its own it finds neither its HTTPS helper nor
  # its templates (measured). GitHub Desktop sets these three variables; so does this wrapper.
  cat > "$1" <<EOF
#!/bin/sh
$WRAPPER_MARK
d="$TOOLS/git"
GIT_EXEC_PATH="\$d/libexec/git-core"
GIT_TEMPLATE_DIR="\$d/share/git-core/templates"
GIT_CONFIG_SYSTEM="\${GIT_CONFIG_SYSTEM:-\$d/etc/gitconfig}"
export GIT_EXEC_PATH GIT_TEMPLATE_DIR GIT_CONFIG_SYSTEM
exec "\$d/bin/git" "\$@"
EOF
  chmod 755 "$1"
}

link_tool() {
  # Puts TOOL in ~/.bluestep/bin. Never replaces a file this script did not make.
  local n
  mkdir -p "$BIN" || { FAIL="could not create $BIN"; return 1; }
  [ "$1" = claude ] && return 0
  if [ -e "$BIN/$1" ] || [ -L "$BIN/$1" ]; then
    is_ours "$BIN/$1" || { FAIL="$BIN/$1 is a file this script did not put there; delete it and run this script again"; return 2; }
  fi
  if [ "$1" = git ]; then
    if write_git_wrapper "$BIN/.git.new" && mv -f "$BIN/.git.new" "$BIN/git"; then return 0; fi
    FAIL="could not write $BIN/git"; return 1
  fi
  ln -sfn "$(our_exe "$1")" "$BIN/$1" || { FAIL="could not write $BIN/$1"; return 1; }
  if [ "$1" = node ]; then
    for n in npm npx; do
      if [ -e "$BIN/$n" ] || [ -L "$BIN/$n" ]; then is_ours "$BIN/$n" || continue; fi
      [ -e "$TOOLS/node/bin/$n" ] && ln -sfn "$TOOLS/node/bin/$n" "$BIN/$n"
    done
  fi
  return 0
}

install_files() {
  # install_files TOOL ASSET_KEY VERSION: download, check, unpack, swap in. False with FAIL set.
  local tool="$1" key="$2" version="$3" url sha dl stage root rc=0
  url="$(vf "$key.url")"; sha="$(vf "$key.sha256")"
  mkdir -p "$TOOLS" || { FAIL="could not create $TOOLS"; return 1; }
  dl="$(mktemp -d "$TOOLS/.download.XXXXXX")" && stage="$(mktemp -d "$TOOLS/.staging.XXXXXX")" || { FAIL="could not write in $TOOLS"; return 1; }
  if ! download "$url" "$sha" "$dl/${url##*/}" "$LABEL" "$ETA"; then rm -rf "$dl" "$stage"; return 1; fi
  if [ "$tool" = claude ]; then
    # Anthropic's own binary sets up ~/.local/bin/claude and updates itself from there on. With the
    # version named: a bare "install" would move to the latest one.
    chmod 755 "$dl/${url##*/}"
    activity "Setting up the Claude Code CLI $version" 'about a minute'
    ACTIVITY=1
    capture 1200 "$dl/${url##*/}" install "$version" || { FAIL="claude install exit $RC: $(tail_text)"; rc=1; }
    log "claude install: exit $RC $OUT $ERR"
    rm -rf "$dl" "$stage"
    return $rc
  fi
  case "$url" in
    *.tar.gz) activity "Unpacking $LABEL" 'a few seconds'; capture 600 tar -xzf "$dl/${url##*/}" -C "$stage" || rc=1 ;;
    *.zip) activity "Unpacking $LABEL" 'a few seconds'; capture 600 unzip -q "$dl/${url##*/}" -d "$stage" || rc=1 ;;
    *) mv "$dl/${url##*/}" "$stage/$tool" && chmod 755 "$stage/$tool" || rc=1 ;;
  esac
  if [ $rc = 1 ]; then FAIL="could not unpack $url: $(tail_text)"; rm -rf "$dl" "$stage"; return 1; fi
  # An archive with one top folder (node-vX-darwin-arm64/) is used from inside it.
  root="$stage"
  if [ "$(ls -A "$stage" | wc -l)" -eq 1 ] && [ -d "$stage/$(ls -A "$stage")" ]; then root="$stage/$(ls -A "$stage")"; fi
  if [ ! -x "$root/${EXE_IN#/}" ]; then FAIL="${EXE_IN#/} not found in $url"; rm -rf "$dl" "$stage"; return 1; fi
  if [ "$tool" = node ] && [ -d "$root/lib/node_modules/npm" ]; then
    # "npm install -g" goes to ~/.local, not into this folder, which the next update replaces.
    printf '%s\n' 'prefix=${HOME}/.local' > "$root/lib/node_modules/npm/npmrc"
  fi
  # It must run here before it replaces a copy that works (security software can block a program).
  if ! test_copy "$root/${EXE_IN#/}"; then
    BLOCKED=1; FAIL="$tool $version does not run on this Mac ($T_NOTE)"; rm -rf "$dl" "$stage"; return 1
  fi
  swap_in "$root" "$TOOLS/$tool" || rc=1
  rm -rf "$dl" "$stage"
  return $rc
}

copy_fix_hint() {
  # What to do about another copy that a new Terminal finds first. The script never changes it.
  case "$1" in
    b6p)
      case "$(readlink "$2" 2>/dev/null)" in
        *node_modules/@bluestep-systems/b6p-cli*) echo 'it was installed with npm, so remove it with: npm uninstall -g @bluestep-systems/b6p-cli (then open a new Terminal window)' ;;
        *) echo "delete that file, or replace it with b6p $3 or newer (then open a new Terminal window)" ;;
      esac ;;
    node) echo "update that Node.js to $3 or newer the way you installed it, or remove it" ;;
    *) echo 'remove or update that copy' ;;
  esac
}

finish_tool() {
  # finish_tool TOOL MIN DONE STATUS: link it, put it on the PATH, and look at it as a new Terminal
  # window would.
  local tool="$1" min="$2" done_text="$3" status="$4" exe winner rc
  exe="$(our_exe "$tool")"
  [ -x "$exe" ] || { result "$tool" failed "$exe is missing after the install"; return; }
  link_tool "$tool"; rc=$?
  if [ $rc = 2 ]; then result "$tool" 'needs you' "$done_text at $exe, but $FAIL"; return; fi
  if [ $rc != 0 ]; then result "$tool" failed "$FAIL"; return; fi
  [ "$tool" = git ] && exe="$BIN/git"
  if ! test_copy "$exe"; then
    result "$tool" 'needs IT' "$exe does not run ($T_NOTE); ask IT whether programs may run from this folder"; return
  fi
  if version_lt "$T_VERSION" "$min"; then result "$tool" failed "$exe reports $T_VERSION, below $min"; return; fi
  local version="$T_VERSION"
  session_path
  if ! add_profile_block; then
    result "$tool" 'needs you' "$done_text at $exe, but $(profile_file) could not be changed; add this line to it: $(path_line)"; return
  fi
  winner="$(in_new_shell "$tool")"
  if [ -z "$winner" ]; then
    result "$tool" 'needs you' "$done_text at $exe, but a new Terminal window does not find it; check that $(profile_file) is read, or add to your shell: $(path_line)"; return
  fi
  if [ "$winner" != "$BIN/$tool" ] && [ "$winner" != "$exe" ]; then
    test_copy "$winner"
    result "$tool" 'needs you' "$done_text at $exe, but a new Terminal window finds $winner (${T_VERSION:-broken}) first; $(copy_fix_hint "$tool" "$winner" "$min")"; return
  fi
  result "$tool" "$status" "$version at $exe ($done_text)"
}

find_tool() {
  # find_tool TOOL -> FOUND (a path or nothing) and WHY_NOT.
  local dev
  FOUND="$(type -P "$1")"; WHY_NOT='not found'
  if [ "$1" = claude ] && [ -z "$FOUND" ] && [ -x "$LOCAL_BIN/claude" ]; then FOUND="$LOCAL_BIN/claude"; fi
  if [ "$1" = git ] && [ "$FOUND" = /usr/bin/git ]; then
    # Without Apple's developer tools this is a stub that opens their installer window. xcode-select
    # says which it is without opening anything (measured), so the stub is never run.
    dev="$(xcode-select -p 2>/dev/null)" || dev=''
    if [ -z "$dev" ] || [ ! -x "$dev/usr/bin/git" ]; then
      FOUND=''; WHY_NOT="not found (/usr/bin/git only opens the installer of Apple's developer tools)"
    fi
  fi
}

tool_step() {
  # tool_step TOOL SPEC: keep it, update our own copy, or install the pinned version.
  local tool="$1" spec="$2" min pinned why update_from='' key done_text status ours
  min="$(vf "tools.$spec.min")"; pinned="$(vf "tools.$spec.pinned")"; key="tools.$spec.assets.$PAIR"
  case "$tool" in
    node) LABEL='Node.js'; EXE_IN=/bin/node; ETA='under a minute' ;;
    git) LABEL='Git'; EXE_IN=/bin/git; ETA='about a minute' ;;
    gh) LABEL='GitHub CLI (gh)'; EXE_IN=/bin/gh; ETA='under a minute' ;;
    b6p) LABEL='b6p'; EXE_IN=/b6p; ETA='under a minute' ;;
    b6p-legacy) LABEL='b6p-legacy (b6p 0.8.2)'; EXE_IN=/b6p-legacy; ETA='under a minute' ;;
    claude) LABEL='Claude Code CLI'; EXE_IN=/claude; ETA='one to three minutes' ;;
  esac
  if [ -z "$min" ] || [ -z "$pinned" ]; then result "$tool" failed "missing from tool-versions.json"; return; fi
  say "[$tool] minimum $min, tested version $pinned" step

  # 1. What this Terminal finds today.
  find_tool "$tool"
  why="$WHY_NOT"
  if [ -n "$FOUND" ]; then
    if test_copy "$FOUND"; then
      say "    found $FOUND: $T_VERSION"
      if ! version_lt "$T_VERSION" "$min"; then
        # Our own copy follows the pin, so running this again is how it is updated. Anyone else's
        # copy at or above the minimum is left alone, and so is Claude's, which updates itself.
        if [ "$tool" = claude ] || ! is_ours "$FOUND" || ! version_lt "$T_VERSION" "$pinned"; then
          result "$tool" ok "$T_VERSION at $FOUND"; return
        fi
        update_from="$T_VERSION"; why="our own copy is $T_VERSION; the tested version is now $pinned"
      else
        why="$T_VERSION is below $min"
      fi
    else
      say "    found $FOUND: no version"
      why="broken ($T_NOTE)"
    fi
  fi
  say "    $why"

  # 2. Our own copy may be there already, off the PATH (a run that stopped halfway).
  ours="$(our_exe "$tool")"
  if [ -z "$update_from" ] && [ -x "$ours" ] && [ "$ours" != "$FOUND" ]; then
    if test_copy "$ours" && ! version_lt "$T_VERSION" "$pinned"; then
      say "    our copy is already installed: $ours ($T_VERSION)"
      if [ -n "$DRY_RUN" ]; then result "$tool" 'would install' "PATH only: $BIN ($T_VERSION)"; return; fi
      finish_tool "$tool" "$min" 'PATH fixed' installed; return
    fi
  fi

  if [ -z "$FOUND" ] && [ -f "$BIN/$tool" ] && ! is_ours "$BIN/$tool" && test_copy "$BIN/$tool" && ! version_lt "$T_VERSION" "$min"; then
    # The user's own copy, in the folder the BlueStep Docs name, but that folder is not on the PATH.
    if [ -n "$DRY_RUN" ]; then result "$tool" 'would install' "PATH only: $BIN ($T_VERSION)"; return; fi
    if add_profile_block; then session_path; result "$tool" installed "$T_VERSION at $BIN/$tool (PATH fixed)"
    else result "$tool" 'needs you' "$T_VERSION is at $BIN/$tool, but $(profile_file) could not be changed; add this line to it: $(path_line)"; fi
    return
  fi

  # 3. Install the pinned version.
  if [ -z "$(vf "$key.url")" ]; then
    if [ "$tool" = b6p-legacy ]; then
      result "$tool" skipped "there is no b6p 0.8.2 for this kind of Mac; only an org without BlueStep's git-only release needs it"
    else
      result "$tool" failed "$why; tool-versions.json has no $PAIR download for $tool"
    fi
    return
  fi
  if [ -n "$DRY_RUN" ]; then
    say "    would download $(vf "$key.url")"
    say "    would check SHA-256 $(vf "$key.sha256")"
    if [ -n "$update_from" ]; then result "$tool" 'would update' "$update_from -> $pinned"; else result "$tool" 'would install' "$pinned ($why)"; fi
    return
  fi
  SWAP_FAILED=''; BLOCKED=''; FAIL=''
  if ! install_files "$tool" "$key" "$pinned"; then
    if [ -n "$update_from" ] && [ -n "$SWAP_FAILED" ]; then
      result "$tool" 'needs you' "$update_from is still there and works, but it could not be replaced with $pinned ($FAIL). Quit Claude, Cursor and Codex fully and run this script again"
    elif [ -n "$BLOCKED" ]; then
      result "$tool" 'needs IT' "$FAIL; ${update_from:+$update_from is still there and works; }ask IT whether programs may run from $TOOLS"
    else
      result "$tool" failed "$FAIL"
    fi
    return
  fi
  if [ -n "$update_from" ]; then done_text="$update_from -> $pinned"; status=updated; else done_text="$pinned installed"; status=installed; fi
  finish_tool "$tool" "$min" "$done_text" "$status"
}

tools_step() {
  local t d
  if [ -z "$DRY_RUN" ]; then
    # What a run that was cut short left. An old copy with no new one in its place goes back.
    for d in "$TOOLS"/*.old-*; do
      [ -e "$d" ] || continue
      if [ -e "${d%.old-*}" ]; then rm -rf "$d"; else mv "$d" "${d%.old-*}"; fi
    done
    for d in "$TOOLS"/.download.* "$TOOLS"/.staging.*; do [ -e "$d" ] && rm -rf "$d"; done
  fi
  # Node first: the plugins' guardrail hooks and the plugin step need it.
  for t in node git gh b6p b6p-legacy claude; do
    # Our own copy of gh is kept up to date even without --internal.
    if [ "$t" = gh ] && [ -z "$STAFF" ] && [ ! -e "$TOOLS/gh" ]; then continue; fi
    if [ "$t" = claude ]; then
      if [ -n "$SKIP_PLUGINS" ]; then result claude skipped '--skip-plugins'; continue; fi
      if [ -z "$APP_CLAUDE_CLI$APP_CLAUDE" ]; then result claude skipped 'no Claude Code CLI or desktop app found'; continue; fi
    fi
    if [ "$t" = git ]; then tool_step git git-portable; else tool_step "$t" "$t"; fi
  done
}

# ------------------------------------------------------------------ detect

find_app() {
  # find_app NAME.app -> its path, in the Mac's or the user's Applications folder.
  local d
  for d in /Applications "$HOME/Applications"; do if [ -d "$d/$1" ]; then echo "$d/$1"; return; fi; done
}

detect_apps() {
  APP_CLAUDE_CLI="$(type -P claude)"
  if [ -z "$APP_CLAUDE_CLI" ] && [ -x "$LOCAL_BIN/claude" ]; then APP_CLAUDE_CLI="$LOCAL_BIN/claude"; fi
  APP_CLAUDE="$(find_app Claude.app)"
  APP_CURSOR="$(find_app Cursor.app)"; [ -n "$APP_CURSOR" ] || APP_CURSOR="$(type -P cursor)"
  APP_CODEX="$(type -P codex)"; [ -n "$APP_CODEX" ] || APP_CODEX="$(find_app Codex.app)"
  say "  Claude Code CLI      ${APP_CLAUDE_CLI:-not found}"
  say "  Claude desktop app   ${APP_CLAUDE:-not found}"
  say "  Cursor               ${APP_CURSOR:-not found}"
  say "  Codex                ${APP_CODEX:-not found}"
}

load_versions() {
  # The versions file: a local one, or the one at this script's own tag. False with FAIL set.
  local url
  if [ -n "$VERSIONS_FILE" ]; then
    [ -f "$VERSIONS_FILE" ] || { FAIL="no such file: $VERSIONS_FILE"; return 1; }
    VF="$VERSIONS_FILE"; say "versions file: $VF (local, --versions-file)"
  else
    url="$RAW_URL/${REF:-bootstrap-v$SCRIPT_VERSION}/$VERSIONS_PATH"
    say "versions file: $url"
    VF="$WORK/tool-versions.json"
    capture 120 curl -fsSL --connect-timeout 30 --retry 2 -o "$VF" "$url" || { FAIL="could not load the versions file from $url : $(tail_text)"; return 1; }
  fi
  [ "$(vf schema)" = 1 ] || { FAIL="the versions file could not be read, or is not schema 1"; return 1; }
}

# ------------------------------------------------------------------ your turn (questions)

# Every point where the user must act shows the same block: a rule, "YOUR TURN (n of N) - title",
# plain lines, then the question. PLANNED holds the blocks still ahead, so a skipped one lowers N.

has_tty() { { : </dev/tty; } 2>/dev/null; }

plan_turn() { PLANNED="$PLANNED$1 "; }

skip_turn() {
  local k
  for k in "$@"; do PLANNED="${PLANNED/ $k / }"; done
}

show_turn() {
  # show_turn KEY TITLE LINE...
  local key="$1" title="$2" left l width
  shift 2
  if [ "$TURN_LAST" != "$key" ]; then TURN_USED=$((TURN_USED + 1)); TURN_LAST="$key"; skip_turn "$key"; fi
  left=0; for l in $PLANNED; do left=$((left + 1)); done
  title="YOUR TURN ($TURN_USED of $((TURN_USED + left))) - $title"
  log "$title"
  width="$({ stty size </dev/tty | cut -d' ' -f2; } 2>/dev/null)"
  case "$width" in ''|*[!0-9]*) width=72 ;; esac
  [ "$width" -lt 40 ] && width=72
  [ "$width" -gt 100 ] && width=100
  printf '\n%s%s%s\n' "$C_YELLOW" "$(printf '%*s' "$width" '' | tr ' ' '=')" "$C_OFF"
  printf '%s%s%s\n\n' "$C_TURN" "$title" "$C_OFF"
  for l in "$@"; do redact "$l"; done
}

ask() {
  # ask QUESTION -> ANSWER, trimmed. False when nobody can answer. Read from the terminal: under
  # "curl | bash" stdin is the script itself.
  ANSWER=''
  has_tty || return 1
  printf '\n\a%s: ' "$1" >/dev/tty
  IFS= read -r ANSWER </dev/tty || { ANSWER=''; return 1; }
  ANSWER="$(printf '%s' "$ANSWER" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
}

ask_secret() {
  # Like ask, with nothing shown. The answer is registered for redaction before anything else.
  ANSWER=''
  has_tty || return 1
  printf '\n\a%s: ' "$1" >/dev/tty
  IFS= read -r -s ANSWER </dev/tty || { ANSWER=''; printf '\n' >/dev/tty; return 1; }
  printf '\n' >/dev/tty
  ANSWER="${ANSWER//[[:space:]]/}"
  add_secret "$ANSWER"
}

echo_turn() { printf '\n%s-> %s%s\n' "$C_GREEN" "$1" "$C_OFF"; log "-> $1"; }

# ------------------------------------------------------------------ git author

git_global() { capture 30 git config --global "$1" && printf '%s' "$OUT"; }

looks_like_email() { local re='^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'; [[ "$1" =~ $re ]]; }

git_author_step() {
  # b6p commits every push and takes the author from git. Asked once, never guessed.
  local item='git author' name email missing='' later='/b6p-push will ask for it later' try lines
  say '[git author]' step
  find_tool git
  [ -n "$FOUND" ] || { result "$item" skipped 'git is not installed (see the git item)'; return; }
  name="$(git_global user.name)"; email="$(git_global user.email)"
  if [ -n "$name" ] && [ -n "$email" ]; then result "$item" ok "pushes will carry $name <$email> (git config --global)"; return; fi
  [ -n "$name" ] || missing='user.name'
  [ -n "$email" ] || missing="${missing:+$missing and }user.email"
  missing="git config --global has no $missing"
  if [ -n "$DRY_RUN" ]; then result "$item" 'would install' "$missing; would ask for it"; return; fi
  if [ -n "$SKIP_GIT_AUTHOR" ]; then result "$item" skipped "--skip-git-author; $missing; $later"; return; fi
  has_tty || { result "$item" skipped "no one to ask (no terminal); $missing; $later"; return; }
  lines=('Every change you push to a BlueStep script is saved under your name and work email,'
    'so your team can see who made it. They are saved once, for your user only.')
  [ -n "$name" ] && lines[${#lines[@]}]="Your name is already set: $name"
  [ -n "$email" ] && lines[${#lines[@]}]="Your work email is already set: $email"
  show_turn git-author 'Your name on script changes' "${lines[@]}" "Press Enter on an empty line to skip this; $later."
  if [ -z "$name" ]; then
    ask 'Your full name (for example Jane Doe)'; name="$ANSWER"
    [ -n "$name" ] || { echo_turn 'git author: skipped'; result "$item" skipped "no name entered; $later"; return; }
  fi
  if [ -z "$email" ]; then
    for try in 1 2; do
      ask 'Your work email'; email="$ANSWER"
      if [ -z "$email" ] || looks_like_email "$email"; then break; fi
      say "    That does not look like an email address (try $try of 2)." warn; email=''
    done
    [ -n "$email" ] || { echo_turn 'git author: skipped'; result "$item" skipped "no email entered; $later"; return; }
  fi
  if ! capture 30 git config --global user.name "$name" || ! capture 30 git config --global user.email "$email"; then
    result "$item" failed "git config --global exit $RC: $(tail_text)"; return
  fi
  if [ "$(git_global user.name)" != "$name" ] || [ "$(git_global user.email)" != "$email" ]; then
    result "$item" failed 'git config --global does not read back what was entered'; return
  fi
  echo_turn "git author: $name <$email>"
  result "$item" installed "pushes will carry $name <$email> (git config --global)"
}

# ------------------------------------------------------------------ GitHub sign-in

gh_signed_in() {
  # True, with GH_LINE, when gh is signed in to github.com.
  type -P gh >/dev/null || return 1
  capture 30 gh auth status --hostname github.com || return 1
  GH_LINE="$(printf '%s\n%s\n' "$OUT" "$ERR" | sed -n 's/^.*\(Logged in to .*\)$/\1/p' | head -n 1)"
  [ -n "$GH_LINE" ] || GH_LINE='logged in to github.com'
}

wait_or_esc() {
  # Waits for process $1 and returns its exit code. Esc gives up (STOPPED=1); so do 16 minutes, since
  # GitHub's code lasts 15. Esc and not a letter: a code pasted here by mistake can hold any letter.
  local end=$((SECONDS + 960)) key more
  STOPPED=''
  while kill -0 "$1" 2>/dev/null; do
    if [ $SECONDS -gt $end ]; then break; fi
    if IFS= read -r -s -n 1 -t 1 key </dev/tty 2>/dev/null; then
      if [ "$key" = $'\033' ]; then
        # An arrow key also starts with Esc, and brings more characters right behind it.
        more=''; IFS= read -r -s -n 1 -t 1 more </dev/tty 2>/dev/null
        case "$more" in
          '['|O) IFS= read -r -s -n 1 -t 1 more </dev/tty 2>/dev/null ;;
          *) STOPPED=1; break ;;
        esac
      fi
    else
      sleep 0.2
    fi
  done
  if kill -0 "$1" 2>/dev/null; then kill_tree "$1"; fi
  wait "$1" 2>/dev/null
}

github_step() {
  local item='github login' url='https://github.com/login/device' args try choice='' pid code
  local later='the public plugins install without it. To sign in later: run this script again'
  say '[github login]' step
  type -P gh >/dev/null || { result "$item" 'needs you' 'gh is not installed (see the gh item); run this script again once it is'; return; }
  if gh_signed_in; then GITHUB_IN=1; result "$item" ok "$GH_LINE"; return; fi
  if [ -n "$DRY_RUN" ]; then result "$item" 'would install' 'not signed in; would ask whether to sign in (gh auth login --web, then gh auth setup-git) or to skip'; return; fi
  for try in 1 2 3; do
    has_tty || break
    show_turn github 'GitHub sign-in' \
      "GitHub's own tool (gh) signs you in through your browser, so this computer can" \
      'download plugins that live in private repositories.' \
      '  - Press Enter to sign in (the usual way).' \
      '  - No GitHub account, or you cannot sign in right now? Type S and press Enter.' \
      '    The rest of the setup goes on, and the public plugins install without it.'
    ask 'Press Enter to sign in (or type S to skip)' || { choice=''; break; }
    case "$ANSWER" in
      ''|[Yy]|[Yy][Ee][Ss]) choice=signin; break ;;
      [Ss]) choice=skip; break ;;
      *) say '    Type only S here, or press Enter alone.' warn; choice=skip ;;
    esac
  done
  if [ -z "$choice" ]; then
    result "$item" 'needs you' 'not signed in, and there is no terminal to answer in; run the script in Terminal, or run gh auth login yourself'; return
  fi
  if [ "$choice" = skip ]; then
    echo_turn 'GitHub sign-in: skipped (run this script again to sign in)'
    result "$item" skipped "you skipped it; $later"; return
  fi
  echo_turn 'GitHub sign-in: through the browser'
  # gh runs with its keyboard closed: it then prints the code, asks nothing and waits for the
  # approval. So this script opens the browser itself and keeps the keyboard, and Esc can stop it.
  args=(auth login --hostname github.com --git-protocol https --web)
  capture 30 gh auth login --help
  case "$OUT$ERR" in *--clipboard*) args[${#args[@]}]=--clipboard ;; esac
  echo
  printf '%s\n' 'A one-time code appears below, and your browser opens on GitHub.' \
    '  1. In the browser, sign in if asked, then enter the code (if a line below says it' \
    '     was copied, paste it with Cmd+V) and approve.' \
    '  2. Come back to this window: the script goes on by itself.' \
    "No browser opened? Open $url yourself and enter the code there." \
    'To give up, press Esc in this window: the setup goes on without GitHub.'
  echo
  log "running: gh ${args[*]} (stdin closed)"
  gh "${args[@]}" </dev/null &
  pid=$!
  sleep 2   # so the code shows before the browser covers this window
  if kill -0 "$pid" 2>/dev/null; then open "$url" >/dev/null 2>&1 || log 'could not open the browser' warn; fi
  wait_or_esc "$pid"; code=$?
  log "gh auth login: exit $code${STOPPED:+ (stopped: Esc pressed)}"
  if ! gh_signed_in; then
    if [ -n "$STOPPED" ]; then
      echo_turn 'GitHub sign-in: skipped (run this script again to sign in)'
      result "$item" skipped "you stopped the sign-in; $later"; return
    fi
    echo_turn 'GitHub: not signed in (run this script again to retry)'
    result "$item" 'needs you' "gh auth login did not finish (exit $code); the public plugins install without it. Run this script again to retry"; return
  fi
  GITHUB_IN=1
  echo_turn 'GitHub: signed in'
  activity 'Letting git use your GitHub sign-in' 'a few seconds'
  if ! capture 60 gh auth setup-git --hostname github.com; then
    result "$item" failed "$GH_LINE, but gh auth setup-git failed (exit $RC): $(tail_text)"; return
  fi
  result "$item" installed "$GH_LINE (signed in; git uses the gh login)"
}

# ------------------------------------------------------------------ BlueStep sign-in

b6p_check() {
  # b6p's own answer: does the gateway take the token it holds? The token never passes through here.
  # CHECK: ok | none | refused | unknown, and CHECK_WHY.
  local flat reason missing
  CHECK=unknown
  activity 'Asking b6p whether the gateway takes its token' 'a few seconds'
  capture 45 b6p --json auth status --check
  log "b6p auth status --check: exit $RC $ERR"
  flat="$(printf '%s' "$OUT" | tr -d ' \t\r\n')"
  case "$flat" in *'"check":{'*) ;; *) CHECK_WHY="b6p gave no answer (exit $RC)"; return ;; esac
  flat="${flat#*\"check\":}"
  reason="$(printf '%s\n' "$flat" | sed -n 's/.*"reason":"\([^"]*\)".*/\1/p')"
  missing="$(printf '%s\n' "$flat" | sed -n 's/.*"missingScope":"\([^"]*\)".*/\1/p')"
  case "$reason" in
    token-missing) CHECK=none; CHECK_WHY='no token stored' ;;
    unreachable) CHECK_WHY='the gateway could not be reached' ;;
    token-invalid) CHECK=refused; CHECK_WHY="$reason" ;;
    *)
      # Another scope missing does not matter to the gateway: the MCP took the token.
      case "$flat" in *'"mcp":true'*) CHECK=ok; CHECK_WHY='the gateway takes it'; return ;; esac
      CHECK=refused; CHECK_WHY="${reason:-unknown}${missing:+ ($missing)}" ;;
  esac
}

gateway_check() {
  # gateway_check TOKEN -> GATE: ok | refused | unknown, and GATE_WHY. One MCP "initialize" call; the
  # header goes to curl on its stdin, never in its arguments.
  local body='{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","capabilities":{},"clientInfo":{"name":"bluestep-bootstrap","version":"'"$SCRIPT_VERSION"'"}}}'
  activity 'Checking the token with the BlueStep gateway' 'a few seconds (up to 20)'
  STDIN_TEXT="header = \"Authorization: Bearer $1\""
  capture 30 curl -sS --max-time 20 -K - -o /dev/null -w '%{http_code}' -H 'Accept: application/json, text/event-stream' \
    -H 'Content-Type: application/json' --data "$body" "$GATEWAY_URL"
  GATE=unknown; GATE_WHY="HTTP $OUT"
  case "$OUT" in 2??) GATE=ok ;; 401|403) GATE=refused ;; ''|000) GATE_WHY="${ERR:-no answer}" ;; esac
}

is_token() {
  # The shape of a platform token. No quote or backslash, so it is safe inside curl's config line.
  local re='^(b6p_[gt]_|b6pt_)[^[:space:]"\]+$'
  [[ "$1" =~ $re ]]
}

b6p_store() {
  # b6p_store TOKEN: hands it to b6p on stdin. False with FAIL set.
  capture 60 b6p auth clear || { FAIL="b6p auth clear exit $RC: $(tail_text)"; return 1; }
  STDIN_TEXT="$1"
  capture 60 b6p auth set || { FAIL="b6p auth set exit $RC: $(tail_text)"; return 1; }
  case "$OUT$ERR" in *'No changes made'*) FAIL='b6p kept its old token'; return 1 ;; esac
}

store_and_report() {
  # store_and_report TOKEN WHERE-FROM, after gateway_check said ok or unknown. An unknown one is
  # stored too: it cannot be judged, so it is kept rather than lost.
  if ! b6p_store "$1"; then
    if [ "$GATE" = ok ]; then result 'platform token' failed "the gateway accepted $2, but $FAIL"
    else result 'platform token' failed "could not reach the gateway ($GATE_WHY), and $FAIL"; fi
  elif [ "$GATE" = ok ]; then result 'platform token' installed "the gateway accepted $2; stored in b6p"
  else result 'platform token' 'needs you' "could not reach the gateway ($GATEWAY_URL, $GATE_WHY) to check $2; stored in b6p unchecked, run b6p auth status --check later"; fi
}

token_step() {
  # b6p's own store is the only place the token is kept. First choice: b6p's browser sign-in, where
  # no token passes through this script. Second: a pasted token, checked before it is stored, so a
  # refused one never replaces the one already there.
  local item='platform token' stored='' choice='' try state='no token stored' code token lines
  local again='run this script again, or run b6p auth login in your own terminal'
  say '[platform token]' step
  [ -f "$HOME/.b6p/secrets.enc" ] && stored=1
  if [ -n "$DRY_RUN" ]; then
    if [ -n "$stored" ]; then result "$item" ok 'b6p login file present; gateway not checked (dry run)'
    else result "$item" 'would install' 'no b6p login file; would offer the browser sign-in (b6p auth login), or ask for a token and store it with b6p auth set'; fi
    return
  fi
  type -P b6p >/dev/null || { result "$item" 'needs you' 'b6p is not installed (see the b6p item); run this script again once it is'; return; }
  if [ -n "$stored" ]; then
    b6p_check
    case "$CHECK" in
      ok) result "$item" ok 'b6p holds a token the gateway accepts'; return ;;
      unknown) result "$item" 'needs you' "b6p holds a token, but it could not be checked ($CHECK_WHY); run b6p auth status --check later"; return ;;
      none) say '    b6p has a login file but no token in it (signed out or cleared).'; stored='' ;;
      refused)
        say "    b6p's token was refused ($CHECK_WHY): it is expired, revoked, or lacks the mcp scope. A new one is needed." warn
        state='the gateway refused the stored token' ;;
    esac
  fi
  if is_token "$OLD_TOKEN"; then
    gateway_check "$OLD_TOKEN"
    if [ "$GATE" = ok ] || { [ "$GATE" = unknown ] && [ -z "$stored" ]; }; then store_and_report "$OLD_TOKEN" 'the token from B6PT_TOKEN'; return; fi
    if [ "$GATE" = refused ]; then say "    the B6PT_TOKEN variable holds a token the gateway refuses ($GATE_WHY)." warn; fi
  fi
  has_tty || { result "$item" 'needs you' "$state, and there is no terminal to answer in; $again"; return; }

  for try in 1 2 3; do
    show_turn token 'BlueStep sign-in' \
      'b6p signs you in to BlueStep through your browser. There is no token to create.' \
      '  - Press Enter to sign in through the browser (the usual way).' \
      '  - No browser on this computer? Type T and press Enter: the next question takes a' \
      '    platform token you created.' \
      '  - Type S and press Enter to skip this for now.'
    choice=skip
    ask 'Press Enter for the browser sign-in (or type T or S)' || break
    case "$ANSWER" in '') choice=browser; break ;; [Tt]) choice=token; break ;; [Ss]) break ;; esac
    # Something this long is a token pasted in the wrong place. A short word is not: hiding "skip"
    # would hide it in every line after this one.
    [ "${#ANSWER}" -ge 12 ] && add_secret "$ANSWER"
    ANSWER=''
    say '    Type only T or S here, or press Enter alone. A token goes in the next question (type T), where it stays hidden.' warn
  done
  if [ "$choice" = skip ]; then
    echo_turn 'BlueStep sign-in: skipped (run this script again to add it)'
    result "$item" 'needs you' "$state (sign-in skipped); $again"; return
  fi
  if [ "$choice" = browser ]; then
    lines=('b6p signs you in now. Do this, in order:')
    [ -n "$stored" ] && lines[1]='  0. If it first asks whether to sign in again or to replace the token it holds, choose Yes.'
    show_turn token 'BlueStep sign-in' "${lines[@]}" \
      '  1. It shows a one-time code and says "Press Enter": press Enter HERE (in this window).' \
      '  2. A browser opens: enter the code there and allow the sign-in.' \
      '  3. Come back to this window. If it asks "Set up git to use this token", choose Yes.' \
      'If the browser cannot open, b6p prints the address: open it on any device and enter the code.'
    echo
    log 'running: b6p auth login'
    b6p auth login </dev/tty; code=$?
    log "b6p auth login: exit $code"
    b6p_check
    if [ "$CHECK" = ok ]; then
      echo_turn 'BlueStep: signed in'
      result "$item" installed 'signed in through the browser (b6p auth login); b6p holds a token the gateway accepts'; return
    fi
    if [ $code = 0 ] && [ "$CHECK" = unknown ]; then
      echo_turn 'BlueStep: signed in (not checked yet)'
      result "$item" 'needs you' "b6p auth login finished, but the token could not be checked ($CHECK_WHY); run b6p auth status --check later"; return
    fi
    echo_turn 'BlueStep: not signed in'
    say "    The browser sign-in did not leave b6p with a token the gateway accepts (exit $code; check: $CHECK_WHY)." warn
    say '    Next: paste a platform token instead, or press Enter there to skip and run this script again later.' warn
  fi

  for try in 1 2 3; do
    # No token prefix with a character right behind it in these lines: redact would hide it.
    show_turn token "Platform token$([ $try -gt 1 ] && echo " (try $try of 3)")" \
      'Paste your BlueStep platform token (it starts with b6p_g_ or b6p_t_ and has no spaces).' \
      'No token yet? This page says how to create one (pick the "b6p CLI" scopes):' \
      "  $TOKEN_DOCS_URL" \
      'What you paste does NOT show on screen. That is normal: paste it once (Cmd+V) and' \
      'press Enter. Enter alone skips this for now.'
    ask_secret 'Paste the token, then press Enter'
    token="$ANSWER"; ANSWER=''
    if [ -z "$token" ]; then
      echo_turn 'platform token: skipped (run this script again to add it)'
      result "$item" 'needs you' "$state (no token entered); $again"; return
    fi
    if ! is_token "$token"; then
      say "    That does not look like a platform token: it starts with b6p_g_ or b6p_t_ and has no spaces (try $try of 3)." warn; continue
    fi
    echo_turn 'platform token: received (hidden); checking it next'
    gateway_check "$token"
    if [ "$GATE" != refused ]; then store_and_report "$token" 'the token you pasted'; return; fi
    say "    The gateway refused that token ($GATE_WHY). Check that you copied all of it, or create a new one with the b6p CLI scope preset (it includes mcp)." warn
    state='the gateway refused the token you pasted'
  done
  result "$item" 'needs you' "$state; nothing was saved; create a new one and run this script again"
}

cursor_token_step() {
  # Cursor cannot ask b6p for the token, so it still reads B6PT_TOKEN, which this script never writes.
  local item='cursor: gateway token' steps="set it yourself: bootstrap/README.md, section 'Cursor', then quit and reopen Cursor"
  [ -n "$APP_CURSOR" ] || return 0
  if [ -z "$OLD_TOKEN" ]; then
    result "$item" 'needs you' "Cursor reads the platform token from the B6PT_TOKEN variable, which is not set and which this script does not write; $steps"; return
  fi
  if [ -n "$DRY_RUN" ]; then result "$item" ok 'B6PT_TOKEN is set for Cursor; gateway not checked (dry run)'; return; fi
  GATE=refused; GATE_WHY='not a platform token'
  if is_token "$OLD_TOKEN"; then gateway_check "$OLD_TOKEN"; fi
  case "$GATE" in
    ok) result "$item" ok 'B6PT_TOKEN is set for Cursor and the gateway accepts it' ;;
    refused) result "$item" 'needs you' "the B6PT_TOKEN variable Cursor reads holds a token the gateway refuses ($GATE_WHY); put a token you created there instead (the browser sign-in's token stays inside b6p): $steps" ;;
    *) result "$item" 'needs you' "could not reach the gateway ($GATE_WHY) to check the B6PT_TOKEN variable Cursor reads; run this script again later" ;;
  esac
}

signin_steps() {
  if [ -n "$SKIP_TOKEN" ]; then
    say "[${STAFF:+github login, }platform token] skipped (--skip-token)" step
    if [ -n "$STAFF" ]; then result 'github login' skipped '--skip-token'; fi
    result 'platform token' skipped '--skip-token'
    return
  fi
  if [ -z "$STAFF" ]; then
    log 'github login: not offered (no --internal)'
  elif [ -n "$SKIP_GITHUB" ]; then
    say '[github login] skipped (--skip-github)' step
    result 'github login' skipped '--skip-github; the public plugins install without it. To sign in later: run this script again without --skip-github'
  else
    github_step
  fi
  skip_turn github
  OLD_TOKEN="$(old_variable)"
  add_secret "$OLD_TOKEN"
  token_step
  skip_turn token
  cursor_token_step
}

old_variable() {
  # An app opened from the Dock reads launchctl's variables, not the shell's.
  printf '%s' "${B6PT_TOKEN:-$(launchctl getenv B6PT_TOKEN 2>/dev/null)}"
}

plan_turns() {
  # The YOUR TURN blocks this run expects to show, from cheap read-only checks, so each block can say
  # "n of N". A step that turns out not to need its question takes it off again.
  PLANNED=' '
  if [ -n "$DRY_RUN" ] || ! has_tty; then plan_opt_ins; return; fi
  if [ -z "$SKIP_GIT_AUTHOR" ]; then
    find_tool git
    if [ -n "$FOUND" ] && { [ -z "$(git_global user.name)" ] || [ -z "$(git_global user.email)" ]; }; then plan_turn git-author; fi
  fi
  if [ -z "$SKIP_TOKEN" ]; then
    if [ -n "$STAFF" ] && [ -z "$SKIP_GITHUB" ] && type -P gh >/dev/null && ! gh_signed_in; then plan_turn github; fi
    if [ ! -f "$HOME/.b6p/secrets.enc" ] && [ -z "$(old_variable)" ]; then plan_turn token; fi
  fi
  plan_opt_ins
  plan_turn next
}

# ------------------------------------------------------------------ plugins

load_helper() {
  # claude-plugins.mjs: next to this script when it runs from a checkout, else from this script's own
  # tag. Its SHA-256 is in this script, so either way it is the one that was tested with it.
  local own="${BASH_SOURCE[0]:-}" url got
  HELPER=''; HELPER_WHY=''
  type -P node >/dev/null || { HELPER_WHY='it needs Node.js (see the node item); run this script again once it is there'; return 1; }
  if [ -n "$own" ] && [ -f "${own%/*}/claude-plugins.mjs" ]; then
    cp "${own%/*}/claude-plugins.mjs" "$WORK/claude-plugins.mjs"
  else
    url="$RAW_URL/${REF:-bootstrap-v$SCRIPT_VERSION}/bootstrap/claude-plugins.mjs"
    capture 120 curl -fsSL --connect-timeout 30 --retry 2 -o "$WORK/claude-plugins.mjs" "$url" || { HELPER_WHY="could not download $url: $(tail_text)"; return 1; }
  fi
  got="$(sha256_of "$WORK/claude-plugins.mjs")"
  if [ "$got" != "$HELPER_SHA256" ]; then HELPER_WHY="claude-plugins.mjs is not the one this script was released with (SHA-256 $got)"; return 1; fi
  HELPER="$WORK/claude-plugins.mjs"
}

run_helper() {
  # run_helper MODE [ARGS]: runs it and turns each line it prints into output, results and facts.
  local kind a b c ended='' mode="$1" cli
  shift
  cli="$(claude_cli)"
  while IFS=$'\t' read -r kind a b c; do
    case "$kind" in
      result) result "$a" "$b" "$c" ;;
      activity) activity "$a" "$b" ;;
      beat) printf '%s      still working... %s s%s\n' "$C_DIM" "$a" "$C_OFF" ;;
      log) log "$a" ;;
      lacks) LACKS="$LACKS$a " ;;
      flag) FLAGS="$FLAGS$a " ;;
      done) ended=1 ;;
    esac
  done < <(node "$HELPER" "$mode" --versions "$VF" ${cli:+--claude "$cli"} "$@" 2>"$WORK/helper-err" </dev/null)
  if [ -z "$ended" ]; then result 'claude-code: plugins' failed "the plugin step broke off: $(tail -n 3 "$WORK/helper-err" | tr '\n' ' ')"; fi
}

claude_cli() { type -P claude || { [ -x "$LOCAL_BIN/claude" ] && echo "$LOCAL_BIN/claude"; }; }
has_claude() { [ -n "$APP_CLAUDE_CLI$APP_CLAUDE" ]; }
has_word() { case "$1" in *" $2 "*) return 0 ;; esac; return 1; }

codex_cli() {
  # On the PATH, or inside the desktop app.
  local d
  type -P codex && return
  for d in /Applications "$HOME/Applications"; do
    if [ -x "$d/Codex.app/Contents/Resources/codex" ]; then echo "$d/Codex.app/Contents/Resources/codex"; return; fi
  done
}

codex_has() {
  # codex_has 'TABLE START' FILE-TEXT-ONLY: true when config.toml has a table whose header starts so.
  # Codex writes [marketplaces.NAME], [plugins."ID"] and [hooks.state."ID:..."]; quotes are optional.
  tr -d "\"' \t" < "$CODEX_CONFIG" 2>/dev/null | grep -qF "[$1"
}

codex_value() {
  # codex_value TABLE KEY -> its string value.
  awk -v table="[$1]" -v key="$2" '
    { line = $0; bare = line; gsub(/[ \t"\047]/, "", bare) }
    bare ~ /^\[/ { inside = (bare == table); next }
    inside && index(bare, key "=") == 1 { sub(/^[^=]*=[ \t]*/, "", line); gsub(/^["\047]|["\047][ \t]*(#.*)?$/, "", line); print line; exit }
  ' "$CODEX_CONFIG" 2>/dev/null
}

cursor_has() {
  local d
  for d in Bluestep-Systems-bluestep-ai Bluestep-Systems-bspecs; do [ -d "$HOME/.cursor/plugins/cache/$d/$1" ] && return 0; done
  return 1
}

plan_opt_ins() {
  # Which opt-ins some app here still lacks. LACKS is what Claude lacks; PHI_LACKS adds the others.
  LACKS=' '; FLAGS=' '; PHI_LACKS=''
  CODEX_CONFIG="${CODEX_HOME:-$HOME/.codex}/config.toml"
  if [ -n "$SKIP_PLUGINS" ]; then return; fi
  if has_claude && load_helper; then run_helper plan; fi
  if has_word "$LACKS" phi-guard; then PHI_LACKS=1; fi
  if [ -n "$APP_CODEX" ] && ! codex_has 'plugins.phi-guard@bluestep]'; then PHI_LACKS=1; fi
  if [ -n "$APP_CURSOR" ] && ! cursor_has phi-guard; then PHI_LACKS=1; fi
  if [ -n "$DRY_RUN$NO_OPT_INS" ] || ! has_tty; then return; fi
  if [ -n "$PHI_LACKS" ] && [ -z "$OPT_PHI_GUARD" ]; then plan_turn phi-guard; fi
  # one-tools is asked only with a GitHub sign-in, so not when that step is skipped and there is none.
  if [ -n "$STAFF" ] && [ -z "$OPT_ONE_TOOLS" ] && has_word "$LACKS" one-tools &&
    { [ -z "$SKIP_GITHUB$SKIP_TOKEN" ] || gh_signed_in; }; then plan_turn one-tools; fi
  if [ -z "$OPT_ONE_TOOLS$OPT_BLUESTEP_ONE" ] && has_word "$LACKS" bluestep-one; then plan_turn bluestep-one; fi
}

opt_in() {
  # opt_in KEY OPTION ON WHAT-LINES... -> YES (1 or empty) and HOW.
  local key="$1" option="$2" on="$3"
  shift 3
  YES=''
  if [ -n "$on" ]; then YES=1; HOW="$option"
  elif [ -n "$NO_OPT_INS" ]; then HOW='--no-opt-ins'
  elif [ -n "$DRY_RUN" ]; then HOW="dry run, not asked; a real run asks y/N, or pass $option"
  else
    if has_tty; then
      show_turn "$key" "Install $key?" "$@" 'y = install it now, n = skip it (you can add it later by running this again)'
    fi
    if ask "Install $key now? [y/N]"; then
      case "$ANSWER" in [Yy]|[Yy][Ee][Ss]) YES=1; HOW='you answered y' ;; *) HOW='you answered N' ;; esac
      echo_turn "$key: $([ -n "$YES" ] && echo 'will be installed' || echo skipped)"
    else
      HOW="there is no terminal to answer in; pass $option to install it"
    fi
  fi
  log "opt-in $key: ${YES:-0} ($HOW)"
}

choose_opt_ins() {
  # Asks what is still missing and leaves the answers in CHOICES, for claude-plugins.mjs.
  local repo
  CHOICES=()
  PHI_YES=''; PHI_HOW=''
  if [ -n "$PHI_LACKS" ]; then
    opt_in phi-guard --phi-guard "$OPT_PHI_GUARD" 'phi-guard stops the AI agent when it is about to write what looks like real' 'client data into a B6P project.'
    PHI_YES="$YES"; PHI_HOW="$HOW"
    add_choice phi-guard
  fi
  skip_turn phi-guard
  ONE_YES=''
  if [ -n "$STAFF" ] && has_word "$LACKS" one-tools; then
    repo="$(vf plugins.one-tools.accessRepo)"
    if [ -z "$OPT_ONE_TOOLS$NO_OPT_INS$DRY_RUN" ] && [ -n "$repo" ] && [ -z "$GITHUB_IN" ] && ! gh_signed_in; then
      # A private repo: without a GitHub sign-in the install cannot work, so it is not asked.
      CHOICES=("${CHOICES[@]}" --choice "one-tools=skip:not offered: it needs a GitHub sign-in with access to $repo. Run this script again and sign in to GitHub to add it")
    else
      opt_in one-tools --one-tools "$OPT_ONE_TOOLS" 'one-tools adds the BlueStep One team tools. It is only for BlueStep One work, and' "your GitHub login needs access to $repo (this script checks that first)."
      ONE_YES="$YES"
      if [ -n "$YES" ] && [ -n "$repo" ] && ! can_read_repo "$repo"; then
        CHOICES=("${CHOICES[@]}" --choice "one-tools=needs:ask for access to $repo: $FAIL; then run this script again")
      else
        add_choice one-tools
      fi
    fi
  fi
  skip_turn one-tools
  if [ -z "$ONE_YES" ] && has_word "$LACKS" bluestep-one; then
    opt_in bluestep-one --bluestep-one "$OPT_BLUESTEP_ONE" 'bluestep-one builds BlueStep One components in Claude Code: it sets up a component folder,' 'then builds, publishes and checks a component one step at a time. Only for that work.'
    add_choice bluestep-one
  fi
  skip_turn bluestep-one
}

add_choice() {
  if [ -n "$YES" ]; then CHOICES=("${CHOICES[@]}" --choice "$1=yes"); else CHOICES=("${CHOICES[@]}" --choice "$1=no:$HOW"); fi
}

can_read_repo() {
  # Read only: can this machine's GitHub login see the repo? False with FAIL set.
  type -P gh >/dev/null || { FAIL='gh is not installed, so access cannot be checked (see the gh item)'; return 1; }
  activity "Checking that your GitHub login can open $1" 'a few seconds'
  capture 60 gh api "repos/$1" --jq .full_name && return 0
  case "$OUT$ERR" in
    *'auth login'*|*'not logged in'*|*'authentication required'*) FAIL='not signed in to GitHub (see the github login item)' ;;
    *SAML*|*SSO*) FAIL="your GitHub login is not authorized for the organization's single sign-on" ;;
    *404*|*'Not Found'*) FAIL='your GitHub login cannot see it' ;;
    *) FAIL="gh api exit $RC: $(tail_text)" ;;
  esac
  return 1
}

claude_plugins() {
  local cli args=()
  say '[plugins: Claude Code]' step
  cli="$(claude_cli)"
  if [ -z "$HELPER" ]; then
    if [ -n "$DRY_RUN" ] && ! type -P node >/dev/null; then
      result 'claude-code: plugins' 'would install' 'bluestep-tools and core-tools, once Node.js is there (they are not looked at before that)'
    else
      result 'claude-code: plugins' "$(type -P node >/dev/null && echo failed || echo skipped)" "$HELPER_WHY"
    fi
    return
  fi
  if [ -z "$cli" ] && [ -z "$DRY_RUN" ]; then
    result 'claude-code: plugins' 'needs you' 'the claude CLI is not available (see the claude item); run this script again once it is'; return
  fi
  [ -n "$cli" ] || say '    the claude CLI is not installed yet: reading its plugin files instead'
  [ -n "$DRY_RUN" ] && args[0]=--dry-run
  [ -n "$APP_CLAUDE" ] && args[${#args[@]}]=--desktop
  run_helper apply "${args[@]}" "${CHOICES[@]}"
}

codex_plugins() {
  local codex can_add='' ready=1 item='codex: marketplace bluestep' source id name want have=' ' untrusted=''
  local clicks="in Codex: Plugins -> add the marketplace $REPO -> install bluestep-tools, then Review -> trust its hooks"
  say '[plugins: Codex]' step
  codex="$(codex_cli)"
  [ -n "$codex" ] || { result 'codex: plugins' 'needs you' "no codex command found; $clicks"; return; }
  say "    codex: $codex"
  activity 'Checking what this Codex can do with plugins' 'a few seconds'
  capture 30 "$codex" plugin --help
  if [ "$RC" = 0 ] && printf '%s\n%s\n' "$OUT" "$ERR" | grep -qE '^[[:space:]]+add[[:space:]]'; then can_add=1; fi
  if codex_has 'marketplaces.bluestep]'; then
    # Whatever it points at, plugins install from it: never changed or removed here.
    source="$(codex_value marketplaces.bluestep source)"
    result "$item" ok "registered, $(codex_value marketplaces.bluestep source_type) $source; left as is"
  elif [ -z "$can_add" ]; then
    result 'codex: plugins' 'needs you' "this Codex has no plugin commands; $clicks"; return
  elif [ -n "$DRY_RUN" ]; then
    result "$item" 'would install' "not registered; would run: codex plugin marketplace add $REPO"
  else
    activity 'Adding the bluestep plugin marketplace to Codex' 'up to a minute'; ACTIVITY=1
    if capture 600 "$codex" plugin marketplace add "$REPO"; then result "$item" installed "added from $REPO"
    else result "$item" failed "codex plugin marketplace add $REPO exit $RC: $(tail_text)"; ready=''; fi
  fi
  want=bluestep-tools
  if codex_has 'plugins.phi-guard@bluestep]' || [ -n "$PHI_YES" ]; then want='bluestep-tools phi-guard'; fi
  for name in $want; do
    id="$name@bluestep"
    if codex_has "plugins.$id]"; then result "codex: $name" ok installed; have="$have$name "
    elif [ -z "$ready" ]; then result "codex: $name" skipped 'its marketplace is not registered (see the marketplace item)'
    elif [ -z "$can_add" ]; then result "codex: $name" 'needs you' "in Codex: Plugins -> bluestep -> install $name"; have="$have$name "
    elif [ -n "$DRY_RUN" ]; then result "codex: $name" 'would install' "would run: codex plugin add $id"; have="$have$name "
    else
      activity "Installing $name for Codex" 'up to a minute'; ACTIVITY=1
      if capture 600 "$codex" plugin add "$id"; then result "codex: $name" installed "$id"; have="$have$name "
      else result "codex: $name" failed "codex plugin add $id exit $RC: $(tail_text)"; fi
    fi
  done
  if [ "$want" = bluestep-tools ]; then result 'codex: phi-guard' skipped "opt-in, not chosen ($PHI_HOW)"; fi
  for name in $have; do codex_has "hooks.state.$name@bluestep:" || untrusted="${untrusted:+$untrusted and }$name"; done
  if [ -n "$untrusted" ]; then
    result 'codex: hook trust' 'needs you' "Codex runs a plugin's hooks only after you trust them, once: open Codex -> Plugins -> $untrusted -> Review -> trust. Again after an update that changes a hook."
  fi
}

cursor_plugins() {
  # Cursor has no command to install a plugin, so this looks at its folders and lists the clicks.
  local name missing=''
  say '[plugins: Cursor]' step
  for name in bluestep-tools ${PHI_YES:+phi-guard}; do cursor_has "$name" || missing="${missing:+$missing and }$name"; done
  if [ -z "$missing" ]; then result 'cursor: plugins' ok 'installed through Cursor'; return; fi
  result 'cursor: plugins' 'needs you' "in Cursor: (1) connect GitHub to Cursor (Connect GitHub in the sidebar, or Cursor settings); without it the import does nothing and shows no error; (2) plugins -> Add Marketplace -> Import from Repo -> https://github.com/$REPO; (3) install $missing from it, and turn it on in Manage if it is off. Open your project folder first."
}

plugins_step() {
  if [ -n "$SKIP_PLUGINS" ]; then
    say '[plugins] skipped (--skip-plugins)' step; result plugins skipped '--skip-plugins'; return
  fi
  if ! has_claude && [ -z "$APP_CODEX$APP_CURSOR" ]; then
    say '[plugins]' step
    result plugins skipped 'no agent tool found (Claude Code CLI or desktop app, Cursor, Codex); install one and run this script again'; return
  fi
  choose_opt_ins
  if has_claude; then claude_plugins; fi
  if [ -n "$APP_CODEX" ]; then codex_plugins; fi
  if [ -n "$APP_CURSOR" ]; then cursor_plugins; fi
}

# ------------------------------------------------------------------ report

report() {
  local i w=12 failed=0 yours=0
  say 'Summary' step
  for ((i = 0; i < ${#R_ITEM[@]}; i++)); do [ "${#R_ITEM[$i]}" -gt "$w" ] && w=${#R_ITEM[$i]}; done
  say "$(printf '  %-*s %-13s %s' "$w" item status detail)"
  for ((i = 0; i < ${#R_ITEM[@]}; i++)); do
    say "$(printf '  %-*s %-13s %s' "$w" "${R_ITEM[$i]}" "${R_STATUS[$i]}" "${R_DETAIL[$i]}")" "$(level_of "${R_STATUS[$i]}")"
    case "${R_STATUS[$i]}" in failed) failed=$((failed + 1)) ;; 'needs you'|'needs IT') yours=$((yours + 1)) ;; esac
  done
  say ''
  say "script version: $SCRIPT_VERSION"
  say "log: ${LOG_FILE:-none}"
  if [ $failed -gt 0 ]; then say "$failed item(s) failed (exit code 1). Fix what the detail says and run this script again: it keeps what works and repairs the rest." error; fi
  if [ $yours -gt 0 ]; then say "$yours item(s) need you or IT: the detail says what to do. They alone do not fail the run." warn; fi
  if [ -n "$DRY_RUN" ]; then
    say 'Dry run: nothing was changed. Run it again without --dry-run to apply.' step
  else
    show_next "$((failed + yours))"
  fi
  [ $failed -eq 0 ]
}

show_next() {
  # show_next HOW-MANY-ITEMS-NEED-A-LOOK
  local lines
  PLANNED=' '
  lines=('The tools are set up. To start using them:'
    '  1. Quit the app fully with Cmd+Q; closing the window is not enough.'
    '     (Claude, Cursor or Codex: whichever you use.)'
    '  2. Open the app again.'
    '  3. Open your project folder in it.'
    '  4. Type /b6p-setup and press Enter.')
  if has_word "$FLAGS" one-tools; then lines[${#lines[@]}]='  5. For BlueStep One work, also type /one-setup and press Enter.'
  elif has_word "$FLAGS" bluestep-one; then lines[${#lines[@]}]='  5. In a BlueStep One component folder, type /bluestep-one:setup and press Enter.'; fi
  [ "$1" -gt 0 ] && lines[${#lines[@]}]='First, look at the items above marked failed or needs you: their detail says what to do.'
  show_turn next 'Restart the app' "${lines[@]}"
  if [ -t 1 ]; then printf '\a'; fi
  echo
}

clean_up() {
  # On every way out, Ctrl+C included: no sign-in left waiting, the keyboard as it was, no temp files.
  # Programs in the background ignore Ctrl+C, so each one is ended here.
  local c
  for c in $(pgrep -P $$ 2>/dev/null); do kill_tree "$c"; done
  [ -n "$TTY_STATE" ] && stty "$TTY_STATE" </dev/tty 2>/dev/null
  rm -rf "$WORK"
}

# ------------------------------------------------------------------ main

parse_options() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --dry-run) DRY_RUN=1 ;; --skip-token) SKIP_TOKEN=1 ;; --skip-github) SKIP_GITHUB=1 ;;
      --skip-git-author) SKIP_GIT_AUTHOR=1 ;; --skip-plugins) SKIP_PLUGINS=1 ;; --phi-guard) OPT_PHI_GUARD=1 ;;
      --internal) STAFF=1 ;; --one-tools) OPT_ONE_TOOLS=1 STAFF=1 ;; --bluestep-one) OPT_BLUESTEP_ONE=1 ;; --no-opt-ins) NO_OPT_INS=1 ;;
      --versions-file|--ref)
        [ -n "${2:-}" ] || { echo "$1 needs a value." >&2; exit 2; }
        if [ "$1" = --ref ]; then REF="$2"; else VERSIONS_FILE="$2"; fi; shift ;;
      --help|-h) usage; exit 0 ;;
      *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
    esac
    shift
  done
}

main() {
  local arch macos log_dir="$BS_HOME/bootstrap" code
  parse_options "$@"
  if [ -t 1 ]; then
    C_RED=$'\033[31m' C_GREEN=$'\033[32m' C_YELLOW=$'\033[33m' C_CYAN=$'\033[36m' C_DIM=$'\033[2m' C_TURN=$'\033[30;43m' C_OFF=$'\033[0m'
  fi
  if [ "$(uname -s)" != Darwin ]; then echo 'This script is for macOS. On Windows use bootstrap.ps1; Linux is not supported yet.' >&2; return 1; fi
  if [ "$(id -u)" = 0 ]; then echo 'Do not run this with sudo: it sets things up for your own user and needs no admin rights. Run it again without sudo.' >&2; return 1; fi
  macos="$(sw_vers -productVersion)"
  if [ "${macos%%.*}" -lt "$MIN_MACOS" ] 2>/dev/null; then
    echo "This Mac has macOS $macos. The BlueStep setup needs macOS $MIN_MACOS or newer: update it in System Settings -> General -> Software Update, then run this again." >&2; return 1
  fi
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/bluestep-bootstrap.XXXXXX")" || { echo 'Could not make a temporary folder.' >&2; return 1; }
  chmod 700 "$WORK"
  if has_tty; then TTY_STATE="$(stty -g </dev/tty 2>/dev/null)"; fi
  trap clean_up EXIT
  trap 'exit 130' INT TERM
  if mkdir -p "$log_dir" 2>/dev/null; then
    LOG_FILE="$log_dir/$(date '+%Y%m%d-%H%M%S').log"
    while [ -e "$LOG_FILE" ]; do LOG_FILE="${LOG_FILE%.log}-2.log"; done
    : > "$LOG_FILE" 2>/dev/null || LOG_FILE=''
  fi
  [ -n "$LOG_FILE" ] || echo "Could not open a log file in $log_dir. Going on without a log."

  say "BlueStep bootstrap $SCRIPT_VERSION${DRY_RUN:+ (dry run: nothing is downloaded or changed)}" step
  say "log: ${LOG_FILE:-none}"
  # Apple silicon says x86_64 in a Terminal that runs under Rosetta, so ask for the chip as well.
  arch=x64
  if [ "$(uname -m)" = arm64 ] || [ "$(sysctl -n hw.optional.arm64 2>/dev/null)" = 1 ]; then arch=arm64; fi
  PAIR="macos-$arch"
  say "platform: $PAIR, macOS $macos"
  if profile_has_block; then session_path; fi
  use_system_proxy
  detect_apps
  if ! load_versions; then say "Stopped: $FAIL" error; return 1; fi

  tools_step
  plan_turns
  git_author_step
  skip_turn git-author
  signin_steps
  plugins_step
  report; code=$?
  return $code
}

main "$@"; exit $?
