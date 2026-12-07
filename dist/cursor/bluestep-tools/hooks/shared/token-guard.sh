#!/bin/bash
# Stop an agent from printing a credential into the conversation by accident.
# Enforces: references/platform-token.md, "Security" — the token never lands in a transcript.
#
# ACCIDENT PREVENTION, NOT A SECURITY BOUNDARY. Any program running as the user can read b6p's
# token, and an agent that sets out to get around this hook can: an alias or function, a command
# assembled at run time, a script written to disk and then run, a language runtime's own process
# call (Python's subprocess, Node's child_process). None of that is in scope. This hook keeps the
# ordinary spellings of the commands below from putting a secret in a transcript when an agent
# reaches for one to "check" something.
#
# What it blocks, in a Bash or PowerShell command:
#   * b6p auth mcp-headers and b6p auth git-credential, which print b6p's token (they are for
#     the MCP client and git), and running the plugin's mcp/b6p-mcp-headers launcher, which runs
#     the first. A command that only names the launcher's file (git add, ls, chmod) goes on.
#   * b6p auth token create and b6p auth token rotate, which print the new token.
#   * git credential fill / get, and a git-credential-<helper> get, which print a stored password:
#     for the gateway, b6p's token once b6p is git's credential helper.
#   * A command that carries a platform token itself: a value that starts b6p_g_, b6p_t_ or the
#     older b6pt_, or b6p_o_ (not a valid platform token, but a secret all the same), followed by
#     twelve or more token characters. The message never repeats the value.
#   * Printing the environment, which holds B6PT_TOKEN where Cursor still needs it: env or
#     printenv with nothing to run or naming B6PT_TOKEN, set / export / declare with no names,
#     /proc/<pid>/environ, PowerShell's env: drive, and any expansion of B6PT_TOKEN.
# Instead: `b6p auth status --check` says whether the token works, and the user reconnects the
# gateway from /mcp.
#
# How it reads a command: as shell words. Quotes and backslash escapes are taken out by sh rules
# (PowerShell's '' and backtick rules for the PowerShell tool, cmd's ^ inside cmd /c), so b6p "auth" 'mcp-headers' and
# b6p a''uth mcp-headers read like the plain spelling. Commands split at ; & | newlines,
# parentheses and braces; $( ) and backticks start a command of their own, inside double quotes
# too. One level of bash/sh/zsh -c '...', pwsh/powershell -Command ..., cmd /c ..., eval and
# Invoke-Expression is read as well. A word naming the command anywhere in a command counts, so
# `echo b6p auth mcp-headers` is blocked too; the message says to use Read or Grep for a file
# that only names one. Written for bash 3.2 (macOS): no ${x,,}, no associative arrays.

HOOK_NAME="token-guard"
# A failed source is fatal, as in block-generated-files.sh: without the helper nothing below runs.
source "${BASH_SOURCE[0]%/*}/lib/hook-input.sh" || {
  echo "BLOCKED: the BlueStep guardrail hook could not load its input helper (${BASH_SOURCE[0]%/*}/lib/hook-input.sh), so it cannot check this call. Reinstall or update the bluestep-tools plugin." >&2
  exit 2
}
hook_require_parse

CMD=$(hook_field command)
[ -n "$CMD" ] || exit 0

# One character per byte, whatever the locale; every comparison below ignores case. No external
# tool is used from here on (bash only), so a missing grep or tr cannot turn a block into an allow.
export LC_ALL=C
shopt -s nocasematch

MODE=sh
TOOL_RE='"tool_name"[[:space:]]*:[[:space:]]*"PowerShell"'
if [[ $HOOK_INPUT =~ $TOOL_RE ]]; then MODE=ps; fi

# Fast path: nothing this hook looks for is in the command, even with quotes, backslashes,
# backticks and carets taken out. Nearly every command ends here, and the word-by-word read
# below (bash string handling, slow on a long heredoc) only runs when one is.
FLAT=${CMD//[\"\'\\\`^]/}
RE_WORDS='mcp-headers|git-credential|b6pt_token|printenv|environ|env:'
RE_GIT='credential(-[a-z0-9-]+)?[[:space:]]+(fill|get)'
RE_ENV="(^|[;&|(){}[:space:]])(env|set|export|declare|typeset)([[:space:]]|\$)"
RE_TOKEN='b6p(t_|_[gto]_)[A-Za-z0-9_.-]{12,}'
if ! [[ $FLAT =~ $RE_WORDS || $FLAT =~ $RE_GIT || $FLAT =~ $RE_ENV || $FLAT =~ $RE_TOKEN || ($FLAT == *b6p* && $FLAT == *auth*) ]]; then
  exit 0
fi

SEP=$'\x1f'   # ends one command in TOKENS
TOKENS=()

# tokenize <sh|ps|cmd> <text> -> TOKENS: the words, SEP after each command.
tokenize() {
  local mode=$1 s=$2 n=${#2} i=0 c nx w="" inword=0 q="" stack=""
  TOKENS=()
  local rest seg
  while [ "$i" -lt "$n" ]; do
    # Take a run of ordinary characters in one step: a long heredoc stays fast.
    rest=${s:i}
    if [ "$q" = "'" ]; then
      seg=${rest%%"'"*}
    elif [ "$q" = '"' ]; then
      seg=${rest%%[\\\"\`\$]*}
    else
      seg=${rest%%[[:space:]\<\>\;\&\|\(\)\{\}\'\"\\\`\$\^]*}
    fi
    if [ -n "$seg" ]; then
      w+=$seg; inword=1; i=$((i + ${#seg}))
      continue
    fi
    c=${s:i:1}
    nx=${s:i+1:1}
    if [ "$q" = "'" ]; then
      if [ "$c" = "'" ]; then
        if [ "$mode" = ps ] && [ "$nx" = "'" ]; then w+="'"; i=$((i + 1)); else q=""; fi
      else
        w+=$c
      fi
    elif [ "$q" = '"' ]; then
      case $c in
        '"') q="" ;;
        '\') if [ "$mode" = sh ]; then w+=$nx; i=$((i + 1)); else w+=$c; fi ;;
        '`')
          if [ "$mode" = cmd ]; then w+=$c
          elif [ "$mode" = ps ]; then w+=$nx; i=$((i + 1))
          else
            [ "$inword" = 1 ] && TOKENS+=("$w"); w=""; inword=0; TOKENS+=("$SEP")
            stack+='`'; q=""
          fi ;;
        '$')
          if [ "$nx" = "(" ]; then
            [ "$inword" = 1 ] && TOKENS+=("$w"); w=""; inword=0; TOKENS+=("$SEP")
            stack+='('; q=""; i=$((i + 1))
          else w+=$c; fi ;;
        *) w+=$c ;;
      esac
    else
      case $c in
        ' ' | $'\t' | '<' | '>')
          [ "$inword" = 1 ] && TOKENS+=("$w"); w=""; inword=0 ;;
        $'\n' | $'\r' | ';' | '&' | '|' | '(' | ')' | '{' | '}')
          [ "$inword" = 1 ] && TOKENS+=("$w"); w=""; inword=0; TOKENS+=("$SEP")
          # The ) that closes a $( opened inside double quotes goes back into the quotes.
          if [ "$c" = ")" ] && [ "${stack: -1}" = "(" ]; then stack=${stack%?}; q='"'; inword=1; fi ;;
        "'") q="'"; inword=1 ;;
        '"') q='"'; inword=1 ;;
        '\')
          if [ "$mode" = sh ]; then w+=$nx; i=$((i + 1)); else w+=$c; fi; inword=1 ;;
        '^')
          if [ "$mode" = cmd ]; then w+=$nx; i=$((i + 1)); else w+=$c; fi; inword=1 ;;
        '`')
          if [ "$mode" = cmd ]; then w+=$c; inword=1
          elif [ "$mode" = ps ]; then w+=$nx; i=$((i + 1)); inword=1
          else
            [ "$inword" = 1 ] && TOKENS+=("$w"); w=""; inword=0; TOKENS+=("$SEP")
            if [ "${stack: -1}" = '`' ]; then stack=${stack%?}; q='"'; inword=1; fi
          fi ;;
        '$')
          if [ "$nx" = "(" ]; then
            [ "$inword" = 1 ] && TOKENS+=("$w"); w=""; inword=0; TOKENS+=("$SEP"); i=$((i + 1))
          else w+=$c; inword=1; fi ;;
        *) w+=$c; inword=1 ;;
      esac
    fi
    i=$((i + 1))
  done
  [ "$inword" = 1 ] && TOKENS+=("$w")
  TOKENS+=("$SEP")
}

REASON=""
MSG_B6P="this command would print b6p's platform token into the conversation. b6p auth mcp-headers, b6p auth git-credential and the plugin's b6p-mcp-headers launcher are for the MCP client and git only."
MSG_NEW="this command would print a new platform token into the conversation. Creating or rotating a token is for the user to run in their own terminal."
MSG_GIT="this command would print a stored password into the conversation (for the gateway, b6p's platform token)."
MSG_TOKEN="this command contains a BlueStep platform token, and running it would put the token into the conversation and the shell history. The user stores a token with b6p auth login (or b6p auth set) in their own terminal."
MSG_ENV="this command would print environment variables into the conversation, and on a machine set up for Cursor they hold the platform token (B6PT_TOKEN)."

# check_command <mode> <depth> <words...>: one command's words.
check_command() {
  local mode=$1 depth=$2
  shift 2
  local -a W=("$@") P
  local n=${#W[@]} k j b w named other names prev
  for ((k = 0; k < n; k++)); do
    w=${W[k]}
    b=${w##*/}; b=${b##*\\}   # the last path part: C:\x\b6p.exe -> b6p.exe
    # The launcher, when it is run: the first word of a command, or the word a shell or a
    # runner starts (flags and NAME=value words between them skipped). A command that only names
    # the file (git add, ls, chmod, cat) goes on: it prints no token.
    case $w in
      *b6p-mcp-headers | *b6p-mcp-headers.cmd)
        if [ "$k" = 0 ]; then REASON=$MSG_B6P; return; fi
        j=$((k - 1))
        while [ "$j" -gt 0 ] && [[ ${W[j]} == -* || ${W[j]} == *=* ]]; do j=$((j - 1)); done
        prev=${W[j]}
        case $prev in
          /c | /k | /s/c | /d/c | /q/c | /d/s/c) REASON=$MSG_B6P; return ;;
        esac
        prev=${prev##*/}; prev=${prev##*\\}
        case $prev in
          sh | bash | zsh | dash | ksh | sh.exe | bash.exe | zsh.exe | cmd | cmd.exe | call | start | exec | command | env | env.exe | source | . | nohup | time | sudo | xargs)
            REASON=$MSG_B6P; return ;;
        esac ;;
    esac
    case $w in
      */proc/*/environ | env: | env:\* | env:\\ | env:/ | env:B6PT_TOKEN) REASON=$MSG_ENV; return ;;
    esac
    # b6p itself, by name or path, or through npx / pnpm dlx / node.
    if [[ $b == b6p || $b == b6p.exe || $b == b6p.cmd || $b == b6p.ps1 || $w == @bluestep-systems/b6p-cli* || ($w == *b6p-cli* && ($w == *.js || $w == *.mjs)) ]]; then
      P=()
      for ((j = k + 1; j < n; j++)); do [[ ${W[j]} == -* ]] || P+=("${W[j]}"); done
      if [[ ${P[0]} == auth ]]; then
        case ${P[1]} in mcp-headers | git-credential) REASON=$MSG_B6P; return ;; esac
        if [[ ${P[1]} == token ]]; then
          case ${P[2]} in create | rotate) REASON=$MSG_NEW; return ;; esac
        fi
      fi
    fi
    # git credential fill / get, and a credential helper run directly.
    if [[ $b == git || $b == git.exe ]]; then
      P=()
      for ((j = k + 1; j < n; j++)); do
        case ${W[j]} in
          -c | -C | --git-dir | --work-tree | --namespace) j=$((j + 1)) ;;
          -*) ;;
          *) P+=("${W[j]}") ;;
        esac
      done
      if [[ ${P[0]} == credential ]]; then
        case ${P[1]} in fill | get) REASON=$MSG_GIT; return ;; esac
      fi
      if [[ ${P[0]} == credential-* && ${P[1]} == get ]]; then REASON=$MSG_GIT; return; fi
    fi
    if [[ $b == git-credential-* && ${W[k + 1]} == get ]]; then REASON=$MSG_GIT; return; fi
    # The environment, printed whole or for B6PT_TOKEN. env with a command to run is fine.
    case $b in
      env | env.exe | printenv | printenv.exe)
        named=0; other=0
        for ((j = k + 1; j < n; j++)); do
          case ${W[j]} in
            -u | --unset | -C | --chdir | -S | --split-string) j=$((j + 1)) ;;
            -*) ;;
            B6PT_TOKEN) named=1 ;;
            *=*) ;;
            *) other=1 ;;
          esac
        done
        if [ "$named" = 1 ] || [ "$other" = 0 ]; then REASON=$MSG_ENV; return; fi
        ;;
    esac
    if [ "$k" = 0 ] && [ "$mode" = sh ]; then
      case $w in
        set) if [ "$n" = 1 ]; then REASON=$MSG_ENV; return; fi ;;
        export | declare | typeset)
          names=0
          for ((j = 1; j < n; j++)); do [[ ${W[j]} == -* ]] || names=1; done
          if [ "$names" = 0 ]; then REASON=$MSG_ENV; return; fi ;;
      esac
    fi
    # One level of a command string handed to another shell.
    if [ "$depth" = 0 ]; then
      case $b in
        bash | sh | zsh | dash | ksh | bash.exe | sh.exe | zsh.exe)
          for ((j = k + 1; j < n - 1; j++)); do
            if [[ ${W[j]} =~ ^-[a-zA-Z]*c[a-zA-Z]*$ ]]; then
              check_string sh 1 "${W[j + 1]}"
              [ -n "$REASON" ] && return
              break
            fi
          done ;;
        pwsh | powershell | pwsh.exe | powershell.exe)
          for ((j = k + 1; j < n - 1; j++)); do
            case ${W[j]} in
              -c | -co | -com | -comm | -comma | -comman | -command | -commandwithargs | -cwa)
                check_string ps 1 "${W[*]:j+1}"
                [ -n "$REASON" ] && return
                break ;;
            esac
          done ;;
        cmd | cmd.exe)
          for ((j = k + 1; j < n - 1; j++)); do
            case ${W[j]} in
              /c | /k | /s/c | /d/c | /q/c | /d/s/c)
                check_string cmd 1 "${W[*]:j+1}"
                [ -n "$REASON" ] && return
                break ;;
            esac
          done ;;
        eval)
          if [ "$k" -lt $((n - 1)) ]; then check_string "$mode" 1 "${W[*]:k+1}"; [ -n "$REASON" ] && return; fi ;;
        iex | invoke-expression)
          if [ "$k" -lt $((n - 1)) ]; then check_string ps 1 "${W[*]:k+1}"; [ -n "$REASON" ] && return; fi ;;
      esac
    fi
  done
}

# check_string <mode> <depth> <text>: every command in the text.
check_string() {
  local mode=$1 depth=$2 text=$3 t
  # Any expansion or read of B6PT_TOKEN, in sh, PowerShell or cmd spelling.
  case $text in
    *'$B6PT_TOKEN'* | *'${B6PT_TOKEN'* | *'$env:B6PT_TOKEN'* | *'${env:B6PT_TOKEN'* | *'%B6PT_TOKEN%'* | *"GetEnvironmentVariable('B6PT_TOKEN'"* | *'GetEnvironmentVariable("B6PT_TOKEN"'*)
      REASON=$MSG_ENV; return ;;
  esac
  if [[ $text =~ $RE_TOKEN ]]; then REASON=$MSG_TOKEN; return; fi
  tokenize "$mode" "$text"
  local -a all cur
  all=("${TOKENS[@]}")
  cur=()
  for t in "${all[@]}"; do
    if [ "$t" = "$SEP" ]; then
      if [ "${#cur[@]}" -gt 0 ]; then
        check_command "$mode" "$depth" "${cur[@]}"
        [ -n "$REASON" ] && return
      fi
      cur=()
    else
      cur+=("$t")
    fi
  done
}

check_string "$MODE" 0 "$CMD"

if [ -n "$REASON" ]; then
  echo "BLOCKED: $REASON Never run it as an agent. To check the token, run: b6p auth status --check. To reconnect the gateway, the user runs /mcp or starts a new session. If you only meant to read or search a file that names the command, use the Read or Grep tool. (This hook is accident prevention, not a security boundary.)" >&2
  exit 2
fi
exit 0
