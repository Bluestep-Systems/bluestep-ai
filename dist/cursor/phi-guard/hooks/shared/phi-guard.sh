#!/bin/bash
# Block writes that put client data (PHI) into a BlueStep project's files.
# Enforces: real client and contact data never goes into anything that gets committed —
# placeholders there, real data only in .claude/scratch/ (bluestep-reference →
# conventions/client-data.md).
#
# While debugging, agents copy real phone numbers, emails and record titles into docs, specs,
# comments and README examples, and from there they land in git history, where cleaning them up
# is expensive. This hook runs the shared detector (lib/phi-detect.sh) on the text an Edit or
# Write is about to put in a file, or that a Bash command writes the obvious way (a heredoc, an
# echo or printf into > / >> or tee), and blocks with exit 2, so the agent rewrites it with
# placeholders. It never rewrites the text itself. The pre-commit hook /b6p-setup installs is the
# gate for everything this one cannot see (hand edits, other tools, every other shell write).
#
# This is the phi-guard plugin's one hook. Silent outside B6P projects. The project root is the
# first folder, from the session folder up, that holds a U######/ unit folder or an AGENTS.md with
# the rules-template marker /b6p-setup writes (the text "bluestep-tools rules-template") — the
# same test /b6p-setup uses. The walk stops below $HOME and below the filesystem root: neither is
# ever taken as a project.

# _is_b6p <dir> -> 0 when <dir> is a B6P project root.
_is_b6p() {
  local d
  for d in "$1"/U[0-9][0-9][0-9][0-9][0-9][0-9]; do
    [ -d "$d" ] && return 0
  done
  [ -f "$1/AGENTS.md" ] && grep -q 'bluestep-tools rules-template' "$1/AGENTS.md" 2>/dev/null
}

# The project root: from the session folder up to the first B6P project, with forward slashes
# for the file tests (Git Bash reads C:/x and //wsl.localhost/x fine; a backslash path it does
# not always). A session started in a component folder, or in docs/, is still guarded. The walk
# never checks $HOME (compared with -ef, so /c/Users/x and C:/Users/x are the same place), the
# filesystem root or a bare drive: a stray U###### folder there must not turn every folder below
# it into a project. No external command per step, so the walk is cheap on every Bash call.
START=$(printf '%s' "${CLAUDE_PROJECT_DIR:-$PWD}" | tr '\\' '/')
while [ "${#START}" -gt 1 ] && [ "${START%/}" != "$START" ]; do START=${START%/}; done
ROOT=""
d=$START
while [ -n "$d" ] && [ "$d" != "/" ]; do
  case "$d" in [A-Za-z]:) break ;; esac
  if [ -n "${HOME:-}" ] && [ "$d" -ef "$HOME" ]; then break; fi
  if _is_b6p "$d"; then ROOT=$d; break; fi
  p=${d%/*}
  [ "$p" != "$d" ] || break
  d=$p
done

# Not in a B6P project: stay out of the way. This runs before the input is read, so outside a
# project the hook costs next to nothing on Bash calls, which are many.
[ -n "$ROOT" ] || exit 0

HOOK_NAME="phi-guard"
HOOK_DIR="${BASH_SOURCE[0]%/*}"
# ${BASH_SOURCE[0]%/*} rather than $(dirname ...): no external command, so this still works
# when PATH is empty. And a failed source is fatal — without the helper the checks below would
# all see an empty value, find nothing, and exit 0, which is the fail-open bug again.
source "$HOOK_DIR/lib/hook-input.sh" || {
  echo "BLOCKED: the BlueStep guardrail hook could not load its input helper ($HOOK_DIR/lib/hook-input.sh), so it cannot check this call. Reinstall or update the phi-guard plugin." >&2
  exit 2
}
hook_require_parse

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
  while [ "${#p}" -gt 1 ] && [ "${p%/}" != "$p" ]; do p=${p%/}; done
  printf '%s' "$p"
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
  local F R REL FOUND rc n line kind masked
  # Where the file is, relative to the project root. A relative path is taken as inside the root.
  F=$(_norm "$FILE")
  R=$(_norm "$ROOT")
  case "$F" in
    /*)
      if [ "$R" = "/" ]; then
        REL=${F#/}
      else
        case "$F/" in
          "$R"/*) REL=${F#"$R"} ; REL=${REL#/} ;;
          *) return 0 ;;  # outside the project: memory files, temp files — never committed from here
        esac
      fi ;;
    *) REL=$F ;;
  esac
  while [ "${REL#./}" != "$REL" ]; do REL=${REL#./}; done

  # Paths that are allowed to hold anything: the scratch folder (git-ignored, for real data while
  # debugging), platform-generated and build output, dependencies, lockfiles, and the allowlist.
  case "/$REL" in
    */.claude/scratch/* | */declarations/* | */.build/* | */static/assets/* | */node_modules/*) return 0 ;;
    */package-lock.json | */yarn.lock | */pnpm-lock.yaml) return 0 ;;
  esac
  [ "$REL" = "$ALLOW_NAME" ] && return 0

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
  [ -f "$ROOT/$ALLOW_NAME" ] && ALLOW_ARGS=(--allow "$ROOT/$ALLOW_NAME" --path "$REL")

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

# A Bash call. Only the obvious ways a command writes a file are read: a heredoc whose command
# sends its output to a file (cat > f <<EOF, tee f <<EOF, cat <<EOF | tee f), and echo / printf
# into > / >> or | tee. Each gives a target and the text that lands there, checked like an
# Edit. Everything else a command can do (sed -i, cp, curl -o, a script, text built up in a
# variable first, a program that writes the file itself) is not parsed here: the pre-commit
# check sees what of it gets committed. A target with a variable in it is taken as it is, so
# $X/notes.md counts as inside the project and gets checked.
case "$CMD" in
  *'<<'* | *'>'* | *tee*) ;;
  *) exit 0 ;;
esac
[ "${#CMD}" -gt "$MAX_BYTES" ] && exit 0
WRITES=$(printf '%s\n' "$CMD" | LC_ALL=C awk '
  # Find the obvious file writes in a shell command and print, for each, "P\t<bytes>\t<target>"
  # and then exactly <bytes> bytes: the text that would land in the file, one "\n" after each
  # line. The count lets the shell below cut each text out of the output in one step. The lines
  # are kept in an array and printed once the write ends, never joined into one growing string:
  # in mawk and BSD awk that costs time in the square of the text size.
  function emit_target(t) { gsub(/\n/, " ", t); tgt = t; nb = 0; blen = 0 }
  function add_line(s) { B[++nb] = s; blen += length(s) + 1 }
  function flush(   i) {
    printf "P\t%d\t%s\n", blen, tgt
    for (i = 1; i <= nb; i++) printf "%s\n", B[i]
    nb = 0; blen = 0
  }
  function emit_text(s,   n, parts, i) {
    gsub(/\\n/, "\n", s); gsub(/\\t/, " ", s)
    n = split(s, parts, "\n")
    for (i = 1; i <= n; i++) add_line(parts[i])
    flush()
  }
  # word_at(s, i) -> one shell word starting at i (quotes removed), sets WEND to the index after it.
  function word_at(s, i,   c, q, out) {
    out = ""; q = ""
    while (i <= length(s)) {
      c = substr(s, i, 1)
      if (q != "") { if (c == q) q = ""; else out = out c; i++; continue }
      if (c == "\047" || c == "\"") { q = c; i++; continue }
      if (c ~ /[ \t;|&<>()]/) break
      if (c == "\\" && i < length(s)) { out = out substr(s, i + 1, 1); i += 2; continue }
      out = out c; i++
    }
    WEND = i
    return out
  }
  function skip_blanks(s, i) { while (i <= length(s) && substr(s, i, 1) ~ /[ \t]/) i++; return i }
  # redir_at(s, i) -> with s[i] == ">", the file this redirect writes to, or "" for >& and >(.
  # Sets REND to the index after it.
  function redir_at(s, i,   t) {
    if (substr(s, i + 1, 1) == ">") i++
    if (substr(s, i + 1, 1) == "&" || substr(s, i + 1, 1) == "(") { REND = i + 2; return "" }
    t = word_at(s, skip_blanks(s, i + 1)); REND = WEND
    return t
  }
  # fd_before(s, i) -> the file descriptor digit written right before the ">" at i ("2>"), or "".
  function fd_before(s, i,   p) {
    p = substr(s, i - 1, 1)
    if (i > 1 && p ~ /[0-9]/ && (i == 2 || substr(s, i - 2, 1) ~ /[ \t]/)) return p
    return ""
  }
  # tee_at(s, i) -> with s[i] == "|", the first file of a "| tee [-a] <file>" right after it, or "".
  function tee_at(s, i,   p) {
    p = skip_blanks(s, i + 1)
    if (substr(s, p, 3) != "tee" || substr(s, p + 3, 1) !~ /[ \t]/) return ""
    p = skip_blanks(s, p + 3)
    while (substr(s, p, 1) == "-") { word_at(s, p); p = skip_blanks(s, WEND) }
    return word_at(s, p)
  }
  # target_on(line) -> the file a heredoc line writes to: its first stdout redirect, a "tee <file>"
  # at the start of a command, or a "| tee <file>"; "" when there is none.
  function target_on(s,   i, c, q, fd, t) {
    q = ""
    for (i = 1; i <= length(s); i++) {
      c = substr(s, i, 1)
      if (q != "") { if (c == q) q = ""; continue }
      if (c == "\047" || c == "\"") { q = c; continue }
      if (c == ">") {
        fd = fd_before(s, i)
        t = redir_at(s, i); i = REND - 1
        if (t != "" && (fd == "" || fd == "1")) return t
        continue
      }
      if (c == "|") { t = tee_at(s, i); if (t != "") return t; continue }
      if (substr(s, i, 4) ~ /^tee[ \t]/ && (i == 1 || substr(s, i - 1, 1) ~ /[ \t;&(]/)) {
        t = tee_at(" " substr(s, i), 1); if (t != "") return t
      }
    }
    return ""
  }
  # echo_writes(line): every echo/printf on the line whose output goes to a file, through a
  # redirect in the same command or a "| tee <file>" right after it.
  function echo_writes(s,   off, st, i, c, q, txt, t, fd) {
    off = 0
    while (match(substr(s, off + 1), /(^|[ \t;&|(])(echo|printf)[ \t]/)) {
      st = off + RSTART + RLENGTH
      txt = ""; q = ""; t = ""
      for (i = st; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (q != "") { if (c == q) q = ""; else txt = txt c; continue }
        if (c == "\047" || c == "\"") { q = c; continue }
        if (c == ";" || c == "&" || c == ")") break
        if (c == ">") {
          fd = fd_before(s, i)
          if (fd != "") txt = substr(txt, 1, length(txt) - 1)
          c = redir_at(s, i); i = REND - 1
          if (c != "" && (fd == "" || fd == "1") && t == "") t = c
          continue
        }
        if (c == "|") { if (t == "") t = tee_at(s, i); break }
        txt = txt c
      }
      if (t != "") { emit_target(t); emit_text(txt) }
      off = i
      if (off >= length(s)) break
    }
  }
  BEGIN { inbody = 0 }
  {
    line = $0; sub(/\r$/, "", line)
    if (inbody) {
      chk = line
      if (strip) sub(/^\t+/, "", chk)
      if (chk == delim) { inbody = 0; if (capture) flush(); next }
      if (capture) add_line(line)
      next
    }
    # A heredoc: <<WORD, <<-WORD, or the word quoted (not <<< here-strings).
    h = index(line, "<<")
    while (h > 0 && substr(line, h + 2, 1) == "<") { nh = index(substr(line, h + 3), "<<"); h = nh ? h + 2 + nh : 0 }
    if (h > 0) {
      p = h + 2; strip = 0
      if (substr(line, p, 1) == "-") { strip = 1; p++ }
      delim = word_at(line, skip_blanks(line, p))
      if (delim != "") {
        t = target_on(line)
        inbody = 1; capture = (t != "")
        if (capture) emit_target(t)
        next
      }
    }
    echo_writes(line)
  }
  END { if (inbody && capture) flush() }
' 2>/dev/null) || {
  echo "BLOCKED: the BlueStep client-data hook could not read the file writes in this command (awk failed), so it cannot check them. Reinstall or update the phi-guard plugin, or check that awk runs." >&2
  exit 2
}
[ -n "$WRITES" ] || exit 0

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
  case "$FILE" in "~/"*) FILE="$HOME/${FILE#"~/"}" ;; esac
  pos=$((pos + ${#hdr} + 1))
  # The text ends with its last line's "\n"; leave it off. Not with ${TEXT%$'\n'}: on a
  # large text that pattern match alone took a second.
  TEXT=""
  [ "$len" -gt 0 ] && TEXT=${WRITES:pos:len-1}
  pos=$((pos + len))
  check_one
done
exit 0
