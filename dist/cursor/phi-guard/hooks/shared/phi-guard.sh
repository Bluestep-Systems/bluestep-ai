#!/bin/bash
# Block writes that put client data (PHI) into a BlueStep project's files.
# Enforces: real client and contact data never goes into anything that gets committed —
# placeholders there, real data only in .claude/scratch/ (bluestep-reference →
# conventions/client-data.md).
#
# While debugging, agents copy real phone numbers, emails and record titles into docs, specs,
# comments and README examples, and from there they land in git history, where cleaning them up
# is expensive. This hook runs the shared detector (lib/phi-detect.sh) on the text an Edit or
# Write is about to put in a file, or that a Bash command spells out and sends to a file (echo,
# printf, a heredoc or here-string, into a redirect or tee), and blocks with exit 2, so the agent
# rewrites it with placeholders. It never rewrites the text itself. The pre-commit hook
# /b6p-setup installs is the gate for everything this one cannot see (hand edits, other tools,
# every other shell write).
#
# This is the phi-guard plugin's one hook. Silent outside B6P projects. A file's project root is
# the first folder, from the file's own folder up, that holds a U######/ unit folder or an
# AGENTS.md with the rules-template marker /b6p-setup writes (the text "bluestep-tools
# rules-template") — the same test /b6p-setup uses. So a session started above the project
# (~/dev holding several), or one project writing into a sibling, is guarded too. The walk stops
# below $HOME and below the filesystem root: neither is ever taken as a project. The session
# folder gets the same walk first: inside a project the hook fails closed (a payload it cannot
# read blocks); outside one it reads the payload only when a write could land in a project.

# _is_b6p <dir> -> 0 when <dir> is a B6P project root.
_is_b6p() {
  local d
  for d in "$1"/U[0-9][0-9][0-9][0-9][0-9][0-9]; do
    [ -d "$d" ] && return 0
  done
  [ -f "$1/AGENTS.md" ] && grep -q 'bluestep-tools rules-template' "$1/AGENTS.md" 2>/dev/null
}

# _find_root <dir> -> FOUND: the first B6P project root from <dir> up (forward slashes), or empty.
# The walk never checks $HOME (compared with -ef, so /c/Users/x and C:/Users/x are the same
# place), the filesystem root or a bare drive: a stray U###### folder there must not turn every
# folder below it into a project. No external command per step, so it is cheap on every call.
_find_root() {
  local d=$1 p
  FOUND=""
  while [ "${#d}" -gt 1 ] && [ "${d%/}" != "$d" ]; do d=${d%/}; done
  while [ -n "$d" ] && [ "$d" != "/" ]; do
    case "$d" in [A-Za-z]:) break ;; esac
    if [ -n "${HOME:-}" ] && [ "$d" -ef "$HOME" ]; then break; fi
    if _is_b6p "$d"; then FOUND=$d; return 0; fi
    p=${d%/*}
    [ "$p" != "$d" ] || break
    d=$p
  done
  return 1
}

# _fwd <path> -> FWD: the path with forward slashes, in plain bash (Git Bash reads C:/x and
# //wsl.localhost/x fine; a backslash path it does not always). A loop, not ${p//\\//}, which
# does not substitute reliably under MSYS.
_fwd() {
  FWD=$1
  while :; do
    case "$FWD" in
      *\\*) FWD="${FWD%%\\*}/${FWD#*\\}" ;;
      *) return 0 ;;
    esac
  done
}

_fwd "${CLAUDE_PROJECT_DIR:-$PWD}"
START=$FWD
while [ "${#START}" -gt 1 ] && [ "${START%/}" != "$START" ]; do START=${START%/}; done
_find_root "$START"
ROOT=$FOUND

HOOK_NAME="phi-guard"
HOOK_DIR="${BASH_SOURCE[0]%/*}"
if [ -z "$ROOT" ]; then
  # Not in a B6P session. A write can still land in a project, so the payload is read, but as
  # cheaply as it can be, and nothing here blocks for want of a parser: outside a project the
  # hook stays out of the way, as it always has.
  HOOK_INPUT=$(cat)
  case "$HOOK_INPUT" in
    *'"command"'*)
      # A Bash call that writes nothing never needs parsing. \u003e / \u003c: an encoder that
      # escapes < and > in JSON.
      case "$HOOK_INPUT" in
        *'>'* | *'<<'* | *tee* | *'\u003e'* | *'\u003c\u003c'*) ;;
        *) exit 0 ;;
      esac ;;
    *'"file_path"'*)
      # An Edit or Write: its path is near the start of the payload. Read it without a parser
      # and walk up from its folder; no project there, nothing to do. A path this cannot read
      # plainly (escapes other than \\ and \/) goes to the parser below.
      _head=${HOOK_INPUT:0:4096}
      _p=""
      case "$_head" in
        *'"file_path":"'*) _p=${_head#*'"file_path":"'} ;;
        *'"file_path": "'*) _p=${_head#*'"file_path": "'} ;;
      esac
      case "$_p" in
        *'"'*)
          _p=${_p%%'"'*}
          case "$_p" in
            *\\) _p="" ;;
            *'\u'* | *'\"'* | *'\n'* | *'\t'*) _p="" ;;
          esac ;;
        *) _p="" ;;
      esac
      if [ -n "$_p" ]; then
        _p=${_p//'\/'/\/}
        _p=${_p//'\\'/\\}
        _fwd "$_p"
        case "$FWD" in
          /* | [A-Za-z]:*) _find_root "${FWD%/*}" || exit 0 ;;
        esac
      fi ;;
  esac
  HOOK_INPUT_READ=1 HOOK_SOFT=1 source "$HOOK_DIR/lib/hook-input.sh" 2>/dev/null || exit 0
  [ -n "$_hook_parser" ] || exit 0
else
  # ${BASH_SOURCE[0]%/*} rather than $(dirname ...): no external command, so this still works
  # when PATH is empty. And a failed source is fatal — without the helper the checks below would
  # all see an empty value, find nothing, and exit 0, which is the fail-open bug again.
  source "$HOOK_DIR/lib/hook-input.sh" || {
    echo "BLOCKED: the BlueStep guardrail hook could not load its input helper ($HOOK_DIR/lib/hook-input.sh), so it cannot check this call. Reinstall or update the phi-guard plugin." >&2
    exit 2
  }
  hook_require_parse
fi

# Above this size the text is a generated bundle or a data dump, not something an agent typed
# by hand: scanning it slows every such write, and it is the wrong layer to judge it. The
# pre-commit check still sees whatever of it gets committed.
MAX_BYTES=524288

ALLOW_NAME=".phi-allow"

# _norm <path> -> a form two paths can be compared in: forward slashes, lower case (Windows
# paths ignore case; on Linux this can only make us check more, never less), and one prefix for
# the same place seen from Windows and from WSL — C:/x and /mnt/c/x become /c/x, and
# //wsl.localhost/<distro>/x (or //wsl$/<distro>/x) becomes /x. No trailing slash.
# In Git Bash an absolute path first goes through `cygpath -m`: its /tmp, /usr and the like are
# mounts, so $PWD can read /tmp/x while Claude Code sends C:\Users\...\Temp\x for the same file.
_norm() {
  local p=$1
  case "$p" in
    /* | [A-Za-z]:*)
      if command -v cygpath >/dev/null 2>&1; then p=$(cygpath -m -- "$p" 2>/dev/null) || p=$1; fi ;;
  esac
  p=$(printf '%s' "$p" | tr '\\' '/' | tr '[:upper:]' '[:lower:]')
  case "$p" in
    //wsl.localhost/* | //wsl\$/*)
      p=${p#//*/}
      case "$p" in */*) p="/${p#*/}" ;; *) p="/" ;; esac ;;
    [a-z]:/* | [a-z]:) p="/${p%%:*}${p#?:}" ;;
    /mnt/[a-z]/* | /mnt/[a-z]) p=${p#/mnt} ;;
  esac
  case "$p" in
    //*) ;;  # some other UNC share: keep the leading double slash
    *) p=$(printf '%s' "$p" | sed 's#//*#/#g') ;;
  esac
  _dots "$p"
  p=$DOTS
  while [ "${#p}" -gt 1 ] && [ "${p%/}" != "$p" ]; do p=${p%/}; done
  printf '%s' "$p"
}

# _phys <path> -> the path with symlinks resolved: its deepest folder that exists, through
# cd -P, then the rest as written. The path as it is when no folder of it but / exists.
_phys() {
  local p=$1 tail="" r
  while [ -n "$p" ] && [ "$p" != "/" ]; do
    if [ -d "$p" ]; then
      r=$(CDPATH='' cd -P -- "$p" 2>/dev/null && pwd -P) || break
      printf '%s' "$r$tail"
      return 0
    fi
    case "$p" in */*) ;; *) break ;; esac
    tail="/${p##*/}$tail"
    p=${p%/*}
  done
  printf '%s' "$1"
}

# _dots <path> -> DOTS: the path with its . and .. folders taken out, as the system reads them,
# so .claude/scratch/../notes.md is notes.md and is checked. A .. that climbs above the start
# of a relative path stays. Plain bash, no external command.
_dots() {
  local rest=$1 lead="" out="" seg
  case "$rest" in
    //*) lead="//"; rest=${rest#//} ;;
    /*) lead="/"; rest=${rest#/} ;;
  esac
  while [ -n "$rest" ]; do
    seg=${rest%%/*}
    if [ "$seg" = "$rest" ]; then rest=""; else rest=${rest#*/}; fi
    case "$seg" in
      "" | .) ;;
      ..)
        case "$out" in
          "") [ -n "$lead" ] || out=".." ;;
          .. | */..) out="$out/.." ;;
          */*) out=${out%/*} ;;
          *) out="" ;;
        esac ;;
      *) out="${out:+$out/}$seg" ;;
    esac
  done
  DOTS="$lead$out"
  [ -n "$DOTS" ] || DOTS="."
}


# file_path / path: Claude Code and Codex. target_file / relative_workspace_path: the names
# Cursor's agent tools have used (see block-generated-files.sh). Text: content (Write),
# new_string (Edit), new_source (NotebookEdit, which the Edit|Write matcher also catches; its
# path key is notebook_path), and for MultiEdit the new_string of each entry in edits — never an
# old_string, so an edit that takes client data OUT of a file is not blocked for the text it
# removes. The line numbers a MultiEdit block reports count through those new_strings in order.
# A Bash call has no path, only a command; the shell part at the end reads it.
FILE=$(hook_field_path file_path path target_file relative_workspace_path notebook_path)
CMD=""
[ -n "$FILE" ] || CMD=$(hook_field command)
if [ -z "$CMD" ]; then
  TEXT=$(hook_field content new_string new_source)
  [ -n "$TEXT" ] || TEXT=$(hook_field_items edits new_string)
  [ -n "$TEXT" ] || exit 0
fi

# check_one: FILE and TEXT hold one write. Returns when it is fine; blocks (exit 2) when not.
check_one() {
  local A F R REL PROOT FOUND rc n line kind masked
  # The file as an absolute path, forward slashes, no . or .. folders. A relative path (an Edit
  # or Write path; Bash targets are made absolute before this) counts from the session's
  # project root, or from the session folder.
  _fwd "$FILE"; A=$FWD
  case "$A" in
    /* | [A-Za-z]:*) ;;
    *) A="${ROOT:-$START}/$A" ;;
  esac
  _dots "$A"; A=$DOTS

  # Its project: walk up from the file's own folder. When that finds none, the session's project
  # still counts if the file is inside it seen another way: through a symlink (compared after
  # resolving them) or from Windows vs WSL (_norm maps those).
  if _find_root "${A%/*}"; then
    PROOT=$FOUND
    F=$(_norm "$A"); R=$(_norm "$PROOT")
  elif [ -n "$ROOT" ]; then
    PROOT=$ROOT
    F=$(_norm "$(_phys "$A")"); R=$(_norm "$(_phys "$ROOT")")
    case "$F/" in
      "$R"/*) ;;
      *) F=$(_norm "$A"); R=$(_norm "$ROOT") ;;
    esac
  else
    return 0  # in no project: memory files, temp files, other repos
  fi
  if [ "$R" = "/" ]; then
    REL=${F#/}
  else
    case "$F/" in
      "$R"/*) REL=${F#"$R"} ; REL=${REL#/} ;;
      *) return 0 ;;  # outside the project: never committed from here
    esac
  fi

  # Paths that are allowed to hold anything: the scratch folder (git-ignored, for real data while
  # debugging), platform-generated and build output, dependencies, lockfiles, and the allowlist.
  # Never a path with a .. folder left in it (there should be none after _dots; if one slipped
  # through, .claude/scratch/../notes.md must not count as scratch).
  case "/$REL/" in
    */../*) ;;
    *)
      case "/$REL" in
        */.claude/scratch/* | */declarations/* | */.build/* | */static/assets/* | */node_modules/*) return 0 ;;
        */package-lock.json | */yarn.lock | */pnpm-lock.yaml) return 0 ;;
      esac
      [ "$REL" = "$ALLOW_NAME" ] && return 0 ;;
  esac

  [ "${#TEXT}" -gt "$MAX_BYTES" ] && return 0

  DETECT="$HOOK_DIR/lib/phi-detect.sh"
  if [ ! -f "$DETECT" ]; then
    echo "BLOCKED: the BlueStep client-data hook could not find its detector ($DETECT), so it cannot check this write. Reinstall or update the phi-guard plugin." >&2
    exit 2
  fi

  # The allowlist, and the file's place for its path: entries. The detector decides whether a
  # path: entry covers REL, by the same rules the git check uses (phi-detect.sh --help), so the
  # two never disagree about which files hold test data.
  ALLOW_ARGS=()
  [ -f "$PROOT/$ALLOW_NAME" ] && ALLOW_ARGS=(--allow "$PROOT/$ALLOW_NAME" --path "$REL")

  FOUND=$(printf '%s\n' "$TEXT" | sh "$DETECT" "${ALLOW_ARGS[@]}" 2>&1)
  rc=$?
  # Warnings about ignored path: entries go to stderr as they are, ahead of any block message.
  WARN=""
  if [[ "$FOUND" == *"phi-detect: warning:"* ]]; then
    local rest=""
    while IFS= read -r line; do
      case "$line" in
        "phi-detect: warning:"*) WARN="$WARN$line"$'\n' ;;
        *) rest="$rest$line"$'\n' ;;
      esac
    done <<< "$FOUND"
    FOUND=$rest
    printf '%s' "$WARN" >&2
  fi
  case "$rc" in
    0) return 0 ;;
    1) ;;
    *)
      echo "BLOCKED: the BlueStep client-data detector failed (exit $rc), so this write could not be checked. Reinstall or update the phi-guard plugin. Detector said: ${FOUND:0:200}" >&2
      exit 2 ;;
  esac

  # Findings: "<line>\t<kind>\t<masked>" — the value is already cut to two characters, so the
  # message never echoes the data back into the transcript.
  {
    if [ -n "$CMD" ]; then
      echo "BLOCKED: this command writes what looks like real client data to '${FILE:-a file}' (line numbers count from the first line it writes there). Values are cut short on purpose:"
    else
      echo "BLOCKED: this write to '${FILE:-the file}' has what looks like real client data. Values are cut short on purpose:"
    fi
    n=0
    while IFS=$'\t' read -r line kind masked; do
      [ -n "$kind" ] || continue
      n=$((n+1))
      [ "$n" -le 10 ] && echo "  line $line: $kind $masked"
    done <<< "$FOUND"
    [ "$n" -gt 10 ] && echo "  ... and $((n-10)) more"
    echo "Project files get committed, so real client or contact data does not go in them. Instead:"
    echo "  - use placeholders: <client A>, a 555-01xx phone number, name@example.com"
    echo "  - keep real data you need for debugging in .claude/scratch/ (git-ignored, not checked)"
    echo "  - if this is test data that only looks real, add phi-ok to the line"
    echo "  - if it is a public number or domain (the org's own front desk), list it in $ALLOW_NAME at the project root (the number as is, or domain:<domain>)"
    echo "  - if this whole file or folder holds made-up test data, the team can agree to a path:<glob> line in $ALLOW_NAME (path:tests/fixtures/); ask the user, do not add one yourself"
    echo "More: the bluestep-reference skill, conventions/client-data.md."
  } >&2
  exit 2
}

if [ -z "$CMD" ]; then
  check_one
  exit 0
fi

# A Bash call. The awk below reads the command as the shell would and finds the writes whose
# text the command itself spells out: echo, printf, a heredoc or here-string into cat or tee,
# or any of those piped into cat or tee, sent to a file by > >> >| &> &>> or >& <file>, by tee
# (every file it names), or by the redirect after a { } or ( ) group or a loop body. Each gives
# a target and the text that lands there, checked like an Edit. Everything else a command can do
# (sed -i, cp, curl -o, a script, text built up in a variable first, a command inside $( ), a
# program that writes the file itself) is not parsed here: the pre-commit check sees what of it
# gets committed. A target with a variable in it is taken as it is, so $X/notes.md counts as
# inside the project and gets checked.
case "$CMD" in
  *'<<'* | *'>'* | *tee*) ;;
  *) exit 0 ;;
esac
# A command over the 512 KB cap is skipped whole, a small echo or heredoc inside it included: it
# is a generated payload, parsing it would slow the call, and the pre-commit check still sees
# what of it gets committed. A trade-off, made on purpose.
[ "${#CMD}" -gt "$MAX_BYTES" ] && exit 0
WRITES=$(printf '%s\n' "$CMD" | LC_ALL=C awk '
  # Find the file writes in a shell command whose text can be known from the command alone,
  # and print, for each, "P\t<bytes>\t<target>" and then exactly <bytes> bytes: the text that
  # would land in the file, one "\n" after each line. The count lets the shell below cut each
  # text out in one step.
  #
  # The command is read the way the shell reads it: quotes, escapes, $( ), $(( )), ${ }, `` and
  # comments are taken whole, \ at a line end joins the lines, and a heredoc body is the lines
  # after the line that opened it. Then each simple command is looked at for the text it prints
  # (echo, printf, cat or tee of a heredoc, a here-string or what is piped in) and where its
  # output goes (> >> >| &> &>> >& <file>, tee files, or a pipe into cat or tee). A { } or ( )
  # group, and a do ... done or then ... fi body, sends its commands output on to its own
  # redirect. Other programs are not followed: what they print is unknown.
  #
  # Text is kept as segments (a string, or a range of input lines for a heredoc body) and only
  # printed at the end, never joined into one growing string: in mawk and BSD awk that costs
  # time in the square of the text size. Lines are searched in windows for the same reason.

  # ---- texts ----
  function tnew() { T_n[++tn] = 0; return tn }
  function tstr(id, v,   j) { j = ++T_n[id]; S_k[id, j] = "s"; S_v[id, j] = v }
  function trange(id, a, b, strip,   j) {
    if (b < a) return
    j = ++T_n[id]; S_k[id, j] = "r"; S_a[id, j] = a; S_b[id, j] = b; S_t[id, j] = strip
  }
  function tcat(dst, src,   j, m) {
    for (j = 1; j <= T_n[src]; j++) {
      m = ++T_n[dst]
      S_k[dst, m] = S_k[src, j]; S_v[dst, m] = S_v[src, j]
      S_a[dst, m] = S_a[src, j]; S_b[dst, m] = S_b[src, j]; S_t[dst, m] = S_t[src, j]
    }
  }
  function tline(id, j, i,   v) { v = L[i]; if (S_t[id, j]) sub(/^\t+/, "", v); return v }
  # place(target) -> the target as seen from where the command started: a relative target
  # after "cd dir" is dir/target. After a cd the parser cannot follow ("cd -", "cd $X") a
  # relative target is left as it is.
  function place(t) {
    if (t ~ /^(\/|~|[A-Za-z]:)/ || !CDK || CD == "") return t
    return CD "/" t
  }
  # cd(dir): follow a cd. No dir is $HOME; "-", a variable or a command makes it unknown.
  function cd(d) {
    if (d == "") d = "~"
    if (d == "-" || d ~ /[$`]/) { CDK = 0; return }
    if (d ~ /^(\/|~|[A-Za-z]:)/ || CD == "") CD = d
    else CD = CD "/" d
  }
  # write(target, text): print one write. /dev/ targets are not files in the project.
  function write(t, id,   j, i, len) {
    if (id <= 0 || !T_n[id] || t == "" || t ~ /^\/dev\//) return
    t = place(t)
    gsub(/\n/, " ", t)
    len = 0
    for (j = 1; j <= T_n[id]; j++) {
      if (S_k[id, j] == "s") len += length(S_v[id, j]) + 1
      else for (i = S_a[id, j]; i <= S_b[id, j]; i++) len += length(tline(id, j, i)) + 1
    }
    printf "P\t%d\t%s\n", len, t
    for (j = 1; j <= T_n[id]; j++) {
      if (S_k[id, j] == "s") printf "%s\n", S_v[id, j]
      else for (i = S_a[id, j]; i <= S_b[id, j]; i++) printf "%s\n", tline(id, j, i)
    }
  }

  # ---- reading the command: line ln, column col, s = L[ln] ----
  function nextline() { if (ln >= NL) return 0; ln++; s = L[ln]; col = 1; return 1 }
  # find(ch, from) / findre(re, from) -> the first position at or after from on this line that
  # is ch / matches re, or 0. Searched 4 KB at a time, so a long line is not copied per search.
  function find(ch, from,   i) {
    while (from <= length(s)) {
      i = index(substr(s, from, 4096), ch)
      if (i) return from + i - 1
      from += 4096
    }
    return 0
  }
  function findre(re, from) {
    while (from <= length(s)) {
      if (match(substr(s, from, 4096), re)) return from + RSTART - 1
      from += 4096
    }
    return 0
  }
  # sq(): at a single quote; the text up to the closing one (which may be lines later).
  function sq(   q, w) {
    col++; w = ""
    while (1) {
      q = find(Q, col)
      if (q) { w = w substr(s, col, q - col); col = q + 1; return w }
      w = w substr(s, col)
      if (!nextline()) { col = length(s) + 1; return w }
      w = w "\n"
    }
  }
  # ansi(): at the quote of an ANSI-C $-quote; the text with its escapes read.
  function ansi(   q, w, c) {
    col++; w = ""
    while (1) {
      q = findre(RE_ANSI, col)
      if (!q) {
        w = w substr(s, col)
        if (!nextline()) { col = length(s) + 1; return w }
        w = w "\n"; continue
      }
      w = w substr(s, col, q - col); col = q
      if (substr(s, col, 1) == Q) { col++; return w }
      c = substr(s, col + 1, 1); col += 2
      if (c == "n") w = w "\n"; else if (c == "t") w = w "\t"; else w = w c
    }
  }
  # dq(): at a double quote; the text up to the closing one, with \ escapes read.
  function dq(   q, w, c) {
    col++; w = ""
    while (1) {
      q = findre(RE_DQ, col)
      if (!q) {
        w = w substr(s, col)
        if (!nextline()) { col = length(s) + 1; return w }
        w = w "\n"; continue
      }
      w = w substr(s, col, q - col); col = q
      c = substr(s, col, 1)
      if (c == "\"") { col++; return w }
      if (c == "$") { w = w dollar(1); continue }
      if (c == "`") { w = w backq(); continue }
      if (col == length(s)) { if (!nextline()) { col = length(s) + 1; return w }; continue }
      c = substr(s, col + 1, 1); col += 2
      if (c ~ /[$`"\\]/) w = w c; else w = w "\\" c
    }
  }
  # backq(): at a backquote; the raw text up to the closing one.
  function backq(   q, w) {
    w = "`"; col++
    while (1) {
      q = findre(RE_BQ, col)
      if (!q) {
        w = w substr(s, col)
        if (!nextline()) { col = length(s) + 1; return w }
        w = w "\n"; continue
      }
      w = w substr(s, col, q - col + 1); col = q + 1
      if (substr(s, q, 1) == "`") return w
      w = w substr(s, col, 1); col++
    }
  }
  # parens(): at "("; the raw text up to the matching ")", quotes inside skipped whole.
  function parens(   d, w, q, c) {
    d = 0; w = ""
    while (1) {
      if (col > length(s)) {
        if (!nextline()) return w
        w = w "\n"; continue
      }
      q = findre(RE_PAREN, col)
      if (!q) { w = w substr(s, col); col = length(s) + 1; continue }
      w = w substr(s, col, q - col); col = q
      c = substr(s, col, 1)
      if (c == "(") { d++; w = w c; col++ }
      else if (c == ")") { d--; w = w c; col++; if (d <= 0) return w }
      else if (c == Q) w = w Q sq() Q
      else if (c == "\"") w = w "\"" dq() "\""
      else if (c == "`") w = w backq()
      else { w = w substr(s, col, 2); col += 2 }
    }
  }
  # dollar(indq): at "$"; $( ), $(( )), ${ } and ANSI-C $-quotes whole, else the "$" alone.
  function dollar(indq,   c, d, w, q) {
    c = substr(s, col + 1, 1)
    if (c == "(") { col++; return "$" parens() }
    if (c == "{") {
      w = "$"; col++; d = 0
      while (1) {
        if (col > length(s)) { if (!nextline()) return w; w = w "\n"; continue }
        q = findre("[{}]", col)
        if (!q) { w = w substr(s, col); col = length(s) + 1; continue }
        w = w substr(s, col, q - col + 1); col = q + 1
        if (substr(s, q, 1) == "{") d++; else if (--d <= 0) return w
      }
    }
    if (c == Q && !indq) { col++; return ansi() }
    col++
    return "$"
  }
  # word(): one shell word from col, quotes removed. Sets WQ when any part was quoted or escaped.
  function word(   w, c) {
    w = ""; WQ = 0
    while (col <= length(s)) {
      c = substr(s, col, 1)
      if (c ~ /[ \t;&|<>()]/) break
      if (c == Q) { WQ = 1; w = w sq(); continue }
      if (c == "\"") { WQ = 1; w = w dq(); continue }
      if (c == "$") { if (substr(s, col + 1, 1) == Q) WQ = 1; w = w dollar(0); continue }
      if (c == "`") { w = w backq(); continue }
      if (c == "\\") {
        if (col == length(s)) { if (!nextline()) { col++; break }; continue }
        WQ = 1; w = w substr(s, col + 1, 1); col += 2; continue
      }
      if (match(substr(s, col, 256), RE_PLAIN)) { w = w substr(s, col, RLENGTH); col += RLENGTH; continue }
      w = w c; col++
    }
    return w
  }
  function tok(type, v) { TT[++nt] = type; TV[nt] = v; TQ[nt] = 0; TF[nt] = ""; HD[nt] = "" }
  # redir(fd): at "<" or ">"; one redirect token. A heredoc reads its delimiter now and its
  # body at the end of the line.
  function redir(fd,   op, c2, c3, k) {
    c2 = substr(s, col, 2); c3 = substr(s, col, 3)
    if (c3 == "<<<" || c3 == "<<-") op = c3
    else if (c2 ~ /^(<<|>>|>\||>&|<&|<>)$/) op = c2
    else op = substr(s, col, 1)
    col += length(op)
    tok("r", op); TF[nt] = fd
    if (op == "<<" || op == "<<-") {
      k = nt
      while (substr(s, col, 1) ~ /[ \t]/) col++
      HD[k] = word(); HS[k] = (op == "<<-")
      if (HD[k] != "") pend[++npend] = k
    }
  }
  # bodies(): at the end of a line that opened heredocs: each body runs to its delimiter line.
  # When no line closes it, the body runs to the end, as the shell would write it, and the lines
  # are also read as commands: a << the parser took for a heredoc must not hide the rest.
  function bodies(   j, k, i, chk) {
    for (j = 1; j <= npend; j++) {
      k = pend[j]; HA[k] = ln + 1
      for (i = ln + 1; i <= NL; i++) {
        chk = L[i]
        if (HS[k]) sub(/^\t+/, "", chk)
        if (chk == HD[k]) break
      }
      HB[k] = i - 1
      if (i > NL) break    # no delimiter: the body runs to the end
      ln = i; s = L[ln]
    }
    npend = 0
  }
  function tokenize(   c, c2, w) {
    ln = 1; s = L[1]; col = 1; nt = 0; npend = 0
    while (1) {
      if (col > length(s)) {
        tok("nl", "")
        if (npend) bodies()
        if (!nextline()) break
        continue
      }
      c = substr(s, col, 1); c2 = substr(s, col, 2)
      if (c == " " || c == "\t") { col++; continue }
      if (c == "#") { col = length(s) + 1; continue }
      if (c == "\\" && col == length(s)) { if (!nextline()) col++; continue }
      # (( ... )) is arithmetic: its << is a shift, not a heredoc. One word, read whole.
      if (c2 == "((") { w = parens(); tok("w", w); TQ[nt] = 1; continue }
      if (c2 == "&>") { col++; redir("&"); continue }
      if (c2 ~ /^(&&|\|\||;;|\|&)$/) { tok("op", c2); col += 2; continue }
      if (c ~ /[;&|()]/) { tok("op", c); col++; continue }
      if (c2 == "<(" || c2 == ">(") { col++; w = parens(); tok("w", c w); TQ[nt] = 1; continue }
      if (c == "<" || c == ">") { redir(""); continue }
      w = word()
      if (w ~ /^[0-9]+$/ && !WQ && substr(s, col, 1) ~ /[<>]/) { redir(w); continue }
      tok("w", w); TQ[nt] = WQ
    }
  }

  # ---- what the commands print, and where it goes ----
  function at(v) { return TT[p] == "w" && !TQ[p] && TV[p] == v }
  function sep() { return TT[p] == "nl" || (TT[p] == "op" && TV[p] ~ /^(;|&|&&|\|\||;;)$/) }
  # list(end): commands up to the word or ")" that ends a group ("" at the top). Returns the text
  # its commands print to its standard output.
  function list(end,   acc, t, st) {
    acc = tnew()
    while (p <= nt) {
      if (sep()) { p++; continue }
      if (TT[p] == "op" && TV[p] == ")") { if (end == "") { p++; continue }; break }
      if (TT[p] == "w" && !TQ[p] && TV[p] ~ /^(}|done|fi|esac)$/) {
        if (end == "") { p++; continue }
        break
      }
      st = p
      t = pipeline()
      if (t > 0) tcat(acc, t)
      if (p == st) p++
    }
    return acc
  }
  function pipeline(   out) {
    out = command(0)
    while (TT[p] == "op" && (TV[p] == "|" || TV[p] == "|&")) {
      p++
      while (TT[p] == "nl") p++
      out = command(out)
    }
    return out
  }
  # group(end): the body of a { }, ( ), do/done or then/fi, then its own redirects.
  # A ( ) subshell keeps its cd to itself.
  function group(end,   t, cd0, cdk0) {
    p++
    cd0 = CD; cdk0 = CDK
    t = list(end)
    if (end == ")") { CD = cd0; CDK = cdk0; if (TT[p] == "op" && TV[p] == ")") p++ }
    else if (at(end)) p++
    return simple(t, 1)
  }
  function command(pin) {
    while (TT[p] == "w" && !TQ[p] && TV[p] ~ /^(if|elif|else|while|until|time|!)$/) p++
    if (at("{")) return group("}")
    if (at("do")) return group("done")
    if (at("then")) return group("fi")
    if (TT[p] == "op" && TV[p] == "(") return group(")")
    return simple(pin, 0)
  }
  # out_redir(op, fd, target) -> 1 when the redirect sends standard output to the target file.
  function out_redir(op, fd, t) {
    if (fd == "&") return 1                      # &> and &>>: standard output and error
    if (fd != "" && fd != "1") return 0
    if (op == ">&") return t !~ /^([0-9]+|-)$/
    return op == ">" || op == ">>" || op == ">|"
  }
  # simple(in, isgroup): one simple command (or, isgroup, the redirects after a group whose
  # text is pin). pin is the text piped in (0 for none). Returns the text it sends on.
  function simple(pin, isgroup,   n, argv, nr, rop, rfd, rtg, hin, k, op, a, i, j, name, out, src, red, files) {
    n = 0; nr = 0; hin = 0
    while (p <= nt) {
      if (TT[p] == "w") {
        if (isgroup) break
        if (n == 0 && !TQ[p] && TV[p] ~ /^[A-Za-z_][A-Za-z0-9_]*\+?=/) { p++; continue }
        argv[++n] = TV[p]; p++; continue
      }
      if (TT[p] != "r") break
      k = p; op = TV[k]; p++
      if (op == "<<" || op == "<<-") {
        if (HD[k] != "") { hin = tnew(); trange(hin, HA[k], HB[k], HS[k]) }
        continue
      }
      if (TT[p] != "w") continue
      a = TV[p]; p++
      if (op == "<<<") { hin = tnew(); tstr(hin, a); continue }
      if (op == "<") { hin = -1; continue }
      rop[++nr] = op; rfd[nr] = TF[k]; rtg[nr] = a
    }
    out = 0
    if (isgroup) out = pin
    else {
      src = hin ? hin : pin
      i = 1
      while (i <= n && argv[i] ~ /^(sudo|command|builtin|exec|nohup|env)$/) {
        i++
        while (i <= n && (argv[i] ~ /^-/ || argv[i] ~ /^[A-Za-z_][A-Za-z0-9_]*=/)) i++
      }
      name = argv[i]; sub(/.*\//, "", name)
      if (name == "echo") out = echo_text(argv, i + 1, n)
      else if (name == "printf") out = printf_text(argv, i + 1, n)
      else if (name == "cat") {
        files = 0
        for (j = i + 1; j <= n; j++) if (argv[j] !~ /^-./ && argv[j] != "-") files = 1
        if (!files) out = src
      }
      else if (name == "cd" || name == "pushd") {
        for (j = i + 1; j <= n && argv[j] ~ /^-./; j++) ;
        cd(j <= n ? argv[j] : "")
      }
      else if (name == "popd") CDK = 0
      else if (name == "tee") {
        for (j = i + 1; j <= n; j++) {
          if (argv[j] == "--") { for (j++; j <= n; j++) write(argv[j], src); break }
          if (argv[j] !~ /^-./) write(argv[j], src)
        }
        out = src
      }
    }
    red = 0
    for (k = 1; k <= nr; k++) {
      if (out_redir(rop[k], rfd[k], rtg[k])) { red = 1; write(rtg[k], out) }
      else if (rop[k] == ">&" && (rfd[k] == "" || rfd[k] == "1")) red = 1
    }
    return red ? 0 : out
  }
  # The escapes echo -e and printf read, taken always: checking too much is the safe side.
  function escapes(v) { gsub(/\\n/, "\n", v); gsub(/\\t/, " ", v); return v }
  function echo_text(argv, f, n,   v, id) {
    while (f <= n && argv[f] ~ /^-[neE]+$/) f++
    if (f > n) return 0
    v = argv[f]
    for (f++; f <= n; f++) v = v " " argv[f]
    id = tnew(); tstr(id, escapes(v)); return id
  }
  # printf: each % conversion takes the next argument, and the format repeats while any are left.
  function printf_text(argv, f, n,   fmt, rest, v, i, used, ai, rounds, id) {
    if (argv[f] == "--") f++
    if (f > n || argv[f] ~ /^-v/) return 0
    fmt = argv[f]; ai = f + 1; v = ""; rounds = 0
    do {
      rest = fmt; used = 0
      while ((i = index(rest, "%")) > 0) {
        v = v substr(rest, 1, i - 1); rest = substr(rest, i)
        if (substr(rest, 2, 1) == "%") { v = v "%"; rest = substr(rest, 3); continue }
        if (match(rest, /^%[-+ #0-9.]*[a-zA-Z]/)) {
          used = 1
          if (ai <= n) v = v argv[ai++]
          rest = substr(rest, RLENGTH + 1); continue
        }
        v = v "%"; rest = substr(rest, 2)
      }
      v = v rest
    } while (used && ai <= n && ++rounds < 100)
    for (; ai <= n; ai++) v = v " " argv[ai]
    id = tnew(); tstr(id, escapes(v)); return id
  }

  BEGIN {
    Q = "\047"
    RE_PLAIN = "^[^ \t;&|<>()" Q "\"\\\\$`]+"
    RE_DQ = "[\"\\\\$`]"
    RE_BQ = "[`\\\\]"
    RE_ANSI = "[" Q "\\\\]"
    RE_PAREN = "[()" Q "\"\\\\`]"
  }
  { sub(/\r$/, ""); L[++NL] = $0 }
  END {
    if (!NL) exit
    tokenize()
    CD = ""; CDK = 1
    p = 1
    while (p <= nt) { st = p; list(""); if (p == st) p++ }
  }
' 2>/dev/null) || {
  echo "BLOCKED: the BlueStep client-data hook could not read the file writes in this command (awk failed), so it cannot check them. Reinstall or update the phi-guard plugin, or check that awk runs." >&2
  exit 2
}
[ -n "$WRITES" ] || exit 0
BASE=$(hook_top_field cwd | _hook_slashes)
[ -n "$BASE" ] || BASE=$START

# Each write is "P<tab><bytes><tab><target>" and then <bytes> bytes of text. Every text is cut
# out of WRITES in one substring step, so the time grows with the size of the command and not
# with its square: building it a line at a time took 70 s for an 8,000-line heredoc, past the
# hook timeout, after which the write went through unchecked. LC_ALL=C makes ${#x} and ${x:o:n}
# count bytes, as awk did, and keeps them from walking the string to count characters.
LC_ALL=C
pos=0
total=${#WRITES}
while [ "$pos" -lt "$total" ]; do
  hdr=${WRITES:pos:8192}
  hdr=${hdr%%$'\n'*}
  case "$hdr" in
    P$'\t'[0-9]*$'\t'*) ;;
    *)
      echo "BLOCKED: the BlueStep client-data hook could not read the file writes in this command (unexpected parser output), so it cannot check them. Reinstall or update the phi-guard plugin." >&2
      exit 2 ;;
  esac
  rest=${hdr#P?}
  len=${rest%%$'\t'*}
  FILE=${rest#*$'\t'}
  case "$FILE" in
    "~") FILE=$HOME ;;
    "~/"*) FILE="$HOME/${FILE#"~/"}" ;;
  esac
  # A relative target is relative to the folder the command runs in: the payload's cwd (Claude
  # Code and Codex keep it between Bash calls), or the session folder when there is none.
  case "$FILE" in
    /* | [A-Za-z]:*) ;;
    *) FILE="$BASE/$FILE" ;;
  esac
  pos=$((pos + ${#hdr} + 1))
  # The text ends with its last line's "\n"; leave it off. Not with ${TEXT%$'\n'}: on a
  # large text that pattern match alone took a second.
  TEXT=""
  [ "$len" -gt 0 ] && TEXT=${WRITES:pos:len-1}
  pos=$((pos + len))
  check_one
done
exit 0
