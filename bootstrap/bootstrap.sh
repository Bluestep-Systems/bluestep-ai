#!/bin/bash
# BlueStep machine bootstrap for macOS: installs the tools the BlueStep agent plugins need, for this
# user only and with no admin rights. Run it yourself, in Terminal, never from an agent.
#
# People run it through the launcher (install.sh). From a file you downloaded, checked and read:
#   bash bootstrap.sh [options]
#
# What it does: finds your AI apps; installs Node.js, Git, gh, b6p, b6p-legacy and the Claude Code CLI
# when they are missing or too old, at the versions and SHA-256 in tool-versions.json; asks for your
# git name and email; offers the GitHub and BlueStep sign-ins; installs the plugins; prints a summary.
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

BS_HOME="$HOME/.bluestep"
TOOLS="$BS_HOME/tools"
BIN="$BS_HOME/bin"
LOCAL_BIN="$HOME/.local/bin"
MARK_BEGIN='# >>> BlueStep tools >>>'
MARK_END='# <<< BlueStep tools <<<'
WRAPPER_MARK='# BlueStep bootstrap: wrapper for the portable Git'

DRY_RUN='' VERSIONS_FILE='' REF='' SKIP_TOKEN='' SKIP_GITHUB='' SKIP_GIT_AUTHOR='' SKIP_PLUGINS=''
OPT_PHI_GUARD='' OPT_ONE_TOOLS='' OPT_BLUESTEP_ONE='' NO_OPT_INS=''
LOG_FILE='' WORK='' VF='' PAIR=''
R_ITEM=(); R_STATUS=(); R_DETAIL=()
SECRETS=()
APP_CLAUDE_CLI='' APP_CLAUDE='' APP_CURSOR='' APP_CODEX=''
C_RED='' C_GREEN='' C_YELLOW='' C_CYAN='' C_DIM='' C_TURN='' C_OFF=''

usage() {
  cat <<'EOF'
BlueStep machine bootstrap for macOS. Options:
  --dry-run            only look, and say what a real run would do
  --skip-token         skip the GitHub and BlueStep sign-ins
  --skip-github        skip only the GitHub sign-in
  --skip-git-author    do not ask for your name and work email
  --skip-plugins       skip the plugins, and the Claude Code CLI only they need
  --phi-guard          install phi-guard without asking
  --one-tools          install one-tools without asking (Claude only)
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
  case "${SHELL:-/bin/zsh}" in
    */bash)
      if [ -e "$HOME/.bash_profile" ] || [ ! -e "$HOME/.profile" ]; then echo "$HOME/.bash_profile"; else echo "$HOME/.profile"; fi ;;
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
  SWAP_FAILED=''; FAIL=''
  if ! install_files "$tool" "$key" "$pinned"; then
    if [ -n "$update_from" ] && [ -n "$SWAP_FAILED" ]; then
      result "$tool" 'needs you' "$update_from is still there and works, but it could not be replaced with $pinned ($FAIL). Quit Claude, Cursor and Codex fully and run this script again"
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
    for d in "$TOOLS"/*.old-* "$TOOLS"/.download.* "$TOOLS"/.staging.*; do [ -e "$d" ] && rm -rf "$d"; done
  fi
  # Node first: the plugins' guardrail hooks and the plugin step need it.
  for t in node git gh b6p b6p-legacy claude; do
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
    url="${BLUESTEP_BOOTSTRAP_RAW:-https://raw.githubusercontent.com/$REPO}/${REF:-bootstrap-v$SCRIPT_VERSION}/$VERSIONS_PATH"
    say "versions file: $url"
    VF="$WORK/tool-versions.json"
    capture 120 curl -fsSL --connect-timeout 30 --retry 2 -o "$VF" "$url" || { FAIL="could not load the versions file from $url : $(tail_text)"; return 1; }
  fi
  [ "$(vf schema)" = 1 ] || { FAIL="the versions file could not be read, or is not schema 1"; return 1; }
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
  echo
  echo 'The tools are set up. To start using them, quit the app fully, open it again, and run /b6p-setup.'
}

# ------------------------------------------------------------------ main

parse_options() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --dry-run) DRY_RUN=1 ;; --skip-token) SKIP_TOKEN=1 ;; --skip-github) SKIP_GITHUB=1 ;;
      --skip-git-author) SKIP_GIT_AUTHOR=1 ;; --skip-plugins) SKIP_PLUGINS=1 ;; --phi-guard) OPT_PHI_GUARD=1 ;;
      --one-tools) OPT_ONE_TOOLS=1 ;; --bluestep-one) OPT_BLUESTEP_ONE=1 ;; --no-opt-ins) NO_OPT_INS=1 ;;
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
  trap 'rm -rf "$WORK"' EXIT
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
  report; code=$?
  return $code
}

main "$@"; exit $?
