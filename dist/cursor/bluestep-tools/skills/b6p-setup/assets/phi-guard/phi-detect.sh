#!/bin/sh
# bluestep-tools phi-guard 2
# Find text that looks like client data: phone numbers, email addresses, record titles, SSNs, and
# labelled dates of birth, record numbers, prescription numbers, member ids and NPIs.
#
# Why this exists: while debugging, agents copy real client and contact data into docs, spec
# files, comments and README examples, and from there it lands in git history. Cleaning that up
# once took redacting dozens of files, republishing components and recreating a repo. This is the
# one detector behind every layer that tries to stop it: the write-time guardrail (phi-guard.sh),
# and the pre-commit / pre-push hooks that /b6p-setup copies into a project. One copy of the
# rules, so the layers never disagree.
#
# It has to run wherever git hooks and agent hooks run — Git Bash on Windows, WSL, macOS with
# bash 3.2 and BSD awk — so it is POSIX sh plus POSIX awk: no gawk extensions, no regex interval
# counts like {3} (some awks don't support them), no grep -P, no jq.
#
# Usage:
#   phi-detect.sh [--allow <file>] [--domains <list>] [--path <rel>] < text
#   phi-detect.sh --allow <file> --paths < paths
#
#   --allow <file>    project allowlist, one entry per line, '#' starts a comment line:
#                       <literal>      this exact text is fine anywhere (a public support number)
#                       domain:<d>     emails at <d> (and its subdomains) are fine
#                       path:<glob>    files under this path hold test data and are not checked
#                       *              the whole check is off for this project
#                     A missing file is the same as an empty one.
#   --domains <list>  more allowed email domains, comma- or space-separated.
#   --path <rel>      the file the text is going into, relative to the project root. When a
#                     path: entry covers it, nothing is read or reported (exit 0).
#   --paths           instead of checking text: read relative paths on stdin, one per line, and
#                     print the ones a path: entry covers. The git check uses this; the agent
#                     hook uses --path. Both go through the same rules below.
#
# path:<glob> entries. Relative to the project root (the folder that holds .phi-allow). Letter
# case is ignored and \ reads as /, as everywhere else in phi-guard. A * matches within one
# folder name, ** matches any number of folders, and a trailing / means the folder and
# everything under it (path:tests/fixtures/). Without a trailing / the glob must match the whole
# path (path:db/seed-*.sql). Nothing else is special. An entry is ignored, with a warning on
# stderr, when it is absolute, contains .., or is only * and / (it would match everything: use
# a * line for that). A path entry never covers .phi-allow itself, a path with a .. folder or an
# absolute path. Warnings are printed only with --path or --paths, so a caller sees them once.
#
# Output: one line per finding, "<line number>\t<kind>\t<masked value>", where kind is one of
# the names below and the value is cut to its first two characters plus "…" — so a block
# message never echoes the data back into a transcript or terminal scrollback. For a labelled
# kind the value is what follows the label, not the label.
# Exit: 0 nothing found, 1 findings, 2 bad arguments.
#
# What counts (and what doesn't):
#   phone         US-style numbers WITH separators or parentheses: (NXX) NXX-XXXX, NXX-NXX-XXXX,  phi-ok
#                 NXX.NXX.XXXX, +1 NXX NXX XXXX (N = 2-9). A bare digit run never counts, so
#                 record ids, timestamps and long numbers stay out. Allowed: exchange 555 (the
#                 placeholder range) and toll-free area codes 800/833/844/855/866/877/888.
#                 Also E.164 with nothing between the digits: +1NXXNXXXXXX (same rules), and +
#                 another country code with 10 to 15 digits in all (not one digit over and over).
#   email         local@domain.tld outside the allowed domains: example.com/.org/.net, any .test,  phi-ok
#                 .invalid, .example or .localhost name, bluestep.net, plus --domains and
#                 domain: entries. Not counted: image names like logo@2x.png and git@ remotes.
#   record-title  "(XX) Last, First" — 2-3 capitals in parentheses, then "Word, Word".  phi-ok
#   phone (again) NXX NXX XXXX with single spaces, same rules as above, only right after a  phi-ok
#                 phone word (phone, tel, cell, mobile, fax, call, contact, pager, ph: "call me
#                 at", "homePhone": ...), and not when another digit group sits right before or
#                 after it. A bare triple of numbers is as likely breakpoints or widths.
#   ssn           NNN-NN-NNNN, hyphens required. Not counted: area 000, 666 or 900-999, group  phi-ok
#                 00, serial 0000, and the two numbers the SSA calls invalid examples
#                 (078-05-1120, 123-45-6789).
#   Labelled values. The label is required, so a bare date or id never counts. Letter case is
#   free, words may be joined by a space, _ or - (date_of_birth, memberId), a label may end a
#   camelCase name (patientDob, clientSSN), and between label and value may come a quote, a
#   colon, =, =>, #, -, a comma or a |, and HTML tags, as in a JSON field "dob": "...", a PHP
#   array 'dob' => ..., or a label and its value in adjacent table cells (HTML or Markdown).
#   dob           dob / d.o.b. / date of birth / birth date / birthdate, then a date:  phi-ok
#                 M/D/YYYY, M-D-YY, YYYY-MM-DD, "Mar 4, 1980", "4 March 1980", 12-Mar-1980,
#                 1980-Mar-12, 19800312.
#   ssn           ssn / social security number|no|#, then 9 digits with or without - or spaces.
#   mrn           mrn / medical record number|no|# / med rec no|#, then an id.
#   rx-number     rx / prescription, then number|no|num|#, then an id.
#   member-id     member / subscriber / policy / insurance / medicare / medicaid, then  phi-ok
#                 id|number|no|#, then an id. member and subscriber only count with a
#                 clinical word (patient, insurance, health, claim, DOB, ...) on the same line
#                 or within 5 lines: alone they are as likely a club member or a pub/sub topic.
#                 An id is up to 3 letters, then digits (hyphens allowed inside), then up to one
#                 letter, with at least 4 digits, and not followed by a letter, digit or _ (so
#                 a platform record id like 530024___41 is not an id). Not counted: obvious
#                 placeholders whose digits are all one digit or count up from 1 (0000, 99999,
#                 123456).
#   npi           npi (optionally npi number|no|#|id), then 10 digits starting 1 or 2 that pass
#                 the NPI check digit (Luhn with the 80840 prefix). Not counted: 1234567893, the
#                 example the NPI standard itself uses. A bare 10-digit run never counts.
#   A line containing phi-ok is skipped (for test data that only looks real).

allow_file=""
domains=""
one_path=""
mode=text
while [ $# -gt 0 ]; do
  case "$1" in
    --allow)
      [ $# -ge 2 ] || { echo "phi-detect: --allow needs a file" >&2; exit 2; }
      allow_file=$2; shift 2 ;;
    --path)
      [ $# -ge 2 ] || { echo "phi-detect: --path needs a path" >&2; exit 2; }
      one_path=$2; mode=path; shift 2 ;;
    --paths)
      mode=paths; shift ;;
    --domains)
      [ $# -ge 2 ] || { echo "phi-detect: --domains needs a list" >&2; exit 2; }
      domains=$2; shift 2 ;;
    -h | --help)
      sed -n '3,/^$/p' "$0" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *)
      echo "phi-detect: unknown argument '$1' (use --allow <file>, --domains <list>, --path <rel> or --paths)" >&2
      exit 2 ;;
  esac
done

# Paths and lists go in through the environment, not awk -v: -v treats backslashes as escapes,
# which mangles a Windows path. LC_ALL=C makes [A-Z] mean A to Z in every awk and locale.
PHI_ALLOW_FILE=$allow_file PHI_DOMAINS=$domains PHI_PATH=$one_path PHI_MODE=$mode LC_ALL=C awk '
# glob_re(g) -> an anchored regex for a path: glob (already lower-cased, / only, no leading ./).
function glob_re(g,   folder, re, i, c) {
  folder = 0
  if (substr(g, length(g)) == "/") { folder = 1; sub(/\/+$/, "", g) }
  if (g ~ /\/\*\*$/) { folder = 1; g = substr(g, 1, length(g) - 3) }   # a/** is the folder a/
  re = ""
  for (i = 1; i <= length(g); i++) {
    c = substr(g, i, 1)
    if (c == "*" && substr(g, i + 1, 1) == "*") {
      if (substr(g, i + 2, 1) == "/") { re = re "(.*/)?"; i += 2 } else { re = re ".*"; i++ }
    }
    else if (c == "*") re = re "[^/]*"
    else if (c == "^") re = re "\\^"
    else if (c == "]") re = re "[]]"
    else if (c ~ /[.+?(){}|$[]/) re = re "[" c "]"
    else re = re c
  }
  return "^" re (folder ? "/" : "$")
}

# path_warn(entry, why): a path: entry that is ignored. Only when paths are being checked.
function path_warn(e, why) {
  if (ENVIRON["PHI_MODE"] != "text")
    printf "phi-detect: warning: .phi-allow entry \"%s\" is ignored: %s\n", e, why | "cat 1>&2"
}

# add_path(entry): validate one path: entry and keep its regex.
function add_path(e,   g) {
  g = substr(e, 6); sub(/^[ \t]+/, "", g)
  gsub(/\\/, "/", g); g = tolower(g)
  if (g ~ /^\// || g ~ /^[a-z]:/ || g ~ /^~/) { path_warn(e, "an absolute path (write it relative to the project root)"); return }
  if (index(g, "..")) { path_warn(e, "it contains .. (a path entry stays inside the project)"); return }
  while (substr(g, 1, 2) == "./") g = substr(g, 3)
  if (g == "" || g ~ /^[*\/]+$/) { path_warn(e, "it would match every file (a * line turns the whole check off, if that is meant)"); return }
  pre[++npre] = glob_re(g)
}

# path_ok(p) -> 1 when a path: entry covers p (relative to the project root).
function path_ok(p,   i) {
  gsub(/\\/, "/", p); p = tolower(p)
  while (substr(p, 1, 2) == "./") p = substr(p, 3)
  sub(/\/+$/, "", p)
  if (p == "" || p ~ /^\// || p ~ /^[a-z]:/ || ("/" p "/") ~ /\/\.\.\//) return 0
  if (p == ".phi-allow") return 0
  for (i = 1; i <= npre; i++) if (p ~ pre[i]) return 1
  return 0
}

BEGIN {
  # Allowed email domains (suffix match: sub.example.com counts) and top-level names.
  nd = split("example.com example.org example.net bluestep.net", dom, " ")
  extra = ENVIRON["PHI_DOMAINS"]
  gsub(/,/, " ", extra)
  ne = split(extra, tmp, " ")
  for (i = 1; i <= ne; i++) dom[++nd] = tolower(tmp[i])
  split("test invalid example localhost", t, " ")
  for (i in t) tld_ok[t[i]] = 1
  split("png jpg jpeg gif svg webp", t, " ")
  for (i in t) img_ext[t[i]] = 1

  # The project allowlist.
  nlit = 0; off = 0; npre = 0
  f = ENVIRON["PHI_ALLOW_FILE"]
  if (f != "") {
    while ((getline ln < f) > 0) {
      sub(/\r$/, "", ln)
      sub(/^[ \t]+/, "", ln); sub(/[ \t]+$/, "", ln)
      if (ln == "" || substr(ln, 1, 1) == "#") continue
      if (ln == "*") { off = 1; continue }
      if (substr(ln, 1, 7) == "domain:") {
        d = substr(ln, 8); sub(/^[ \t]+/, "", d)
        if (d != "") dom[++nd] = tolower(d)
        continue
      }
      if (substr(ln, 1, 5) == "path:") { add_path(ln); continue }
      lit[++nlit] = ln
    }
    close(f)
  }
  mode = ENVIRON["PHI_MODE"]
  # The file this text goes into is covered by a path: entry: nothing to check.
  if (mode == "path" && path_ok(ENVIRON["PHI_PATH"])) exit 0

  # Patterns, built from pieces because there are no {n} counts. N = 2-9, D = any digit.
  D = "[0-9]"; N = "[2-9]"
  NXX = N D D; XXXX = D D D D; S = "[-. ]"
  re_plus  = "\\+1" S "?" NXX S NXX S XXXX
  re_plusp = "\\+1" S "?\\(" NXX "\\)" S "?" NXX S XXXX
  re_paren = "\\(" NXX "\\) ?" NXX S XXXX
  re_dash  = NXX "-" NXX "-" XXXX
  re_dot   = NXX "\\." NXX "\\." XXXX
  # E.164, the form phone APIs store: +1 and ten digits with nothing between, or another
  # country code and 10 to 15 digits in all.
  re_e164us = "\\+1" NXX NXX XXXX
  re_e164   = "\\+[2-9]" D D D D D D D D D "(" D ")?(" D ")?(" D ")?(" D ")?(" D ")?"
  re_email = "[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z][A-Za-z]+"
  re_title = "\\([A-Z][A-Z][A-Z]?\\) ?[A-Z][A-Za-z\047-]+, ?[A-Z][A-Za-z\047-]+"
  re_space = NXX " " NXX " " XXXX
  re_ssn   = D D D "-" D D "-" XXXX

  # Labelled values, matched on the lower-cased line. J joins the words of a label (date of
  # birth, date_of_birth, dateofbirth); SEP is what may sit between label and value.
  J = "[ _-]?"
  # SEP also takes PHP/Ruby "=>", a comma or a | (CSV and Markdown tables), and HTML tags, so a
  # label and its value in adjacent table cells (<td>DOB</td><td>...) count.
  TAG = "(<[^<>]*>[ \t]*)*"
  SEP = "[\"\047]?" TAG "[ \t]*(=>|[:=#|,-])?[ \t]*" TAG "[\"\047]?"
  NUMW = "(number|num|no\\.?|#)"
  D12 = D D "?"
  Y4 = "[12]" D D D
  MON = "(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\\.?"
  DATE = "(" Y4 "[-/.]" D12 "[-/.]" D12 "|" D12 "[-/.]" D12 "[-/.]" D D "(" D D ")?|" \
         MON " " D12 ",? " Y4 "|" D12 " " MON ",? " Y4 "|" \
         D12 "[-/]" MON "[-/]" "(" Y4 "|" D D ")|" Y4 "[-/]" MON "[-/]" D12 "|" \
         "[12]" D D D "[01]" D "[0-3]" D ")"
  ID = "[a-z]?[a-z]?[a-z]?-?[0-9][0-9-]*[0-9][a-z]?"
  lab_dob = "(dob|d\\.o\\.b\\.?|date" J "of" J "birth|birth" J "date)"
  lab_ssn = "(ssn|social" J "security" J "(number|num|no\\.?|#)?)"
  lab_mrn = "(mrn|medical" J "record" J NUMW "|med\\.?" J "rec\\.?" J "(no\\.?|#))"
  lab_rx  = "(rx|prescription)" J NUMW
  lab_mem = "(policy|insurance|medicare|medicaid)" J "(id|number|num|no\\.?|#)"
  # member / subscriber ids only count near a clinical word (CLIN, within CTX lines): alone they
  # are as likely a club member or a pub/sub subscriber.
  lab_memw = "(member|subscriber)" J "(id|number|num|no\\.?|#)"
  lab_npi = "npi(" J "(number|num|no\\.?|#|id))?"
  re_dob = lab_dob SEP DATE
  re_lssn = lab_ssn SEP D D D "[- ]?" D D "[- ]?" XXXX
  re_mrn = lab_mrn SEP ID
  re_rx  = lab_rx SEP ID
  re_mem = lab_mem SEP ID
  re_memw = lab_memw SEP ID
  CLIN = "(patient|resident|insur|medicaid|medicare|medical|health|clinic|hospital|payer|payor|" \
         "coverage|eligib|claim|copay|deductible|pharm|prescri|diagnos|dob|birth|mrn|npi|" \
         "beneficiar|enrollee|hmo|ppo)"
  CTX = 5
  # A phone written with single spaces only, and no + or (), counts after a phone word: phone,
  # tel, cell, mobile, fax, call, contact, pager, ph, then up to two more words and a separator.
  # Without one, "320 768 1024" is as likely a list of breakpoints or widths.
  PHCTX = "(phone|(^|[^a-z])tel|cell|mobile|fax|call|contact|pager|(^|[^a-z])ph)[a-z_]*" \
          "( [a-z]+)?( [a-z]+)?[\"\047]?" TAG "[ \t]*(=>|[:=#|,-])?[ \t]*" TAG \
          "[\"\047(]?(\\+?1[ .-]?)?$"
  re_npi = lab_npi SEP "[12]" D D D D D D D D D
  # The value part of each, to find where the value starts inside a match.
  val["dob"] = DATE; val["ssn"] = D D D "[- ]?" D D "[- ]?" XXXX; val["npi"] = "[12]" D D D D D D D D D
  val["mrn"] = ID; val["rx-number"] = ID; val["member-id"] = ID

  found = 0
}

function mask(v) { return substr(v, 1, 2) "\342\200\246" }   # "…" as UTF-8 bytes

function report(kind, v) {
  printf "%d\t%s\t%s\n", LNO, kind, mask(v)
  found = 1
}

# Replace w[st .. st+len-1] with spaces, so a value is reported once and the next pattern
# does not see it again.
function blank(st, len,   pad) {
  pad = sprintf("%" len "s", "")
  w = substr(w, 1, st - 1) pad substr(w, st + len)
  lw = substr(lw, 1, st - 1) pad substr(lw, st + len)
}

# The character at position i of w, or "" off either end. Not substr(w, 0, 1): gawk returns
# the first character for that.
function ch(i) { return i < 1 ? "" : substr(w, i, 1) }

function is_alnum(c) { return c ~ /[A-Za-z0-9_]/ }
function is_letdig(c) { return c ~ /[A-Za-z0-9]/ }
function is_digit(c) { return c ~ /[0-9]/ }

# A phone match only counts when it is not part of a longer number: no letter or digit
# right before or after it, and no ".5" / "-5" running on (a dotted version, a longer id).
# One exception on the left: a lone country code, as in 1-NXX-NXX-XXXX.
function phone_bounded(st, len,   p1, p2, p3, n1, n2) {
  p1 = ch(st - 1); p2 = ch(st - 2); p3 = ch(st - 3)
  n1 = ch(st + len); n2 = ch(st + len + 1)
  if (is_alnum(p1)) return 0
  if ((p1 == "-" || p1 == ".") && is_digit(p2)) {
    if (p2 != "1" || is_alnum(p3)) return 0
  }
  if (is_digit(n1)) return 0
  if ((n1 == "-" || n1 == ".") && is_digit(n2)) return 0
  return 1
}

# The space-separated form also must not sit in a row of numbers ("300 250 1000 4"), except
# after a lone country code 1.
# phone_ctx(st) -> 1 when a phone word comes right before position st (PHCTX).
function phone_ctx(st,   a) {
  a = st > 60 ? st - 60 : 1
  return substr(lw, a, st - a) ~ PHCTX
}

function space_bounded(st, len,   p2, p3, n2) {
  if (!phone_bounded(st, len)) return 0
  p2 = ch(st - 2); p3 = ch(st - 3); n2 = ch(st + len + 1)
  if (ch(st - 1) == " " && is_digit(p2) && (p2 != "1" || is_alnum(p3) || p3 == "-" || p3 == ".")) return 0
  if (ch(st + len) == " " && is_digit(n2)) return 0
  return 1
}

function digits(v,   d) { d = v; gsub(/[^0-9]/, "", d); return d }

function ssn_allowed(v,   d, a) {
  d = digits(v)
  if (d == "078051120" || d == "123456789") return 1
  a = substr(d, 1, 3)
  if (a == "000" || a == "666" || substr(a, 1, 1) == "9") return 1
  if (substr(d, 4, 2) == "00" || substr(d, 6, 4) == "0000") return 1
  return 0
}

# An id that is plainly a placeholder: fewer than 4 digits, one digit over and over (0000,
# 99999), or counting up from 1 (1234, 123456789).
function id_placeholder(v,   d, i, same) {
  d = digits(v)
  if (length(d) < 4) return 1
  if (index("12345678901234567890", d) == 1) return 1
  same = 1
  for (i = 2; i <= length(d); i++) if (substr(d, i, 1) != substr(d, 1, 1)) { same = 0; break }
  return same
}

# NPI check digit: Luhn over "80840" + the 10 digits. 1234567893 is the example in the NPI standard itself.
function npi_valid(v,   d, s, i, n, k) {
  d = digits(v)
  if (d == "1234567893") return 0
  d = "80840" d
  s = 0; k = 0
  for (i = length(d); i >= 1; i--) {
    n = substr(d, i, 1) + 0
    if (k % 2 == 1) { n = n * 2; if (n > 9) n = n - 9 }
    s += n; k++
  }
  return s % 10 == 0
}

function phone_allowed(v,   d) {
  d = v; gsub(/[^0-9]/, "", d)
  if (length(d) == 11) d = substr(d, 2)
  if (substr(d, 4, 3) == "555") return 1
  if (substr(d, 1, 3) ~ /^8(00|33|44|55|66|77|88)$/) return 1
  return 0
}

function email_allowed(v,   at, local, d, n, parts, i) {
  at = index(v, "@")
  local = substr(v, 1, at - 1)
  d = tolower(substr(v, at + 1))
  if (local == "git") return 1                       # git@host:org/repo remotes
  n = split(d, parts, ".")
  if (parts[n] in tld_ok) return 1
  if (parts[n] in img_ext) return 1                  # logo@2x.png
  for (i = 1; i <= nd; i++) {
    if (d == dom[i]) return 1
    if (length(d) > length(dom[i]) + 1 && substr(d, length(d) - length(dom[i])) == "." dom[i]) return 1
  }
  return 0
}

# Find every labelled value of one kind, left to right, on the lower-cased copy lw (same
# positions as w). The label must not run on from a letter or digit ("adobe" is not "dob"),
# except across a camelCase join: a lower-case letter then the label starting upper-case in the
# original text (patientDob, clientSSN, insuredMemberId), the way field names in record JSON are
# written. The value must not run on into a letter or digit, or into "_" (a record id like
# 530024___41).
function scan_label(re, kind,   from, rest, st, len, m, vst, vlen, v, ok, nx, i) {
  from = 1
  while (from <= length(lw)) {
    rest = substr(lw, from)
    if (!match(rest, re)) break
    st = from + RSTART - 1; len = RLENGTH
    m = substr(lw, st, len)
    # The value is the longest tail of the match that is a whole value: try each start.
    vst = 0
    for (i = 1; i <= len; i++) {
      if (match(substr(m, i), "^" val[kind] "$")) { vst = st + i - 1; vlen = len - i + 1; break }
    }
    ok = (vst > 0) && (!is_letdig(ch(st - 1)) || (ch(st - 1) ~ /[a-z]/ && ch(st) ~ /[A-Z]/))
    nx = ch(st + len)
    if (kind == "dob") { if (is_digit(nx)) ok = 0 }  # a date may run on into a time: 1980-03-04T09:00
    else if (is_letdig(nx) || nx == "_") ok = 0
    else if ((nx == "-" || nx == ".") && is_digit(ch(st + len + 1))) ok = 0
    if (!ok) { from = st + 1; continue }
    v = substr(w, vst, vlen)
    if (kind == "dob") report(kind, v)
    else if (kind == "ssn") { if (!ssn_allowed(v)) report(kind, v) }
    else if (kind == "npi") { if (npi_valid(v)) report(kind, v) }
    else if (!id_placeholder(v)) report(kind, v)
    blank(st, len)
    from = st + len
  }
}

# Find every match of re in w, left to right. kind decides the boundary and allow checks.
function scan(re, kind,   from, rest, st, len, v, ok) {
  from = 1
  while (from <= length(w)) {
    rest = substr(w, from)
    if (!match(rest, re)) break
    st = from + RSTART - 1; len = RLENGTH
    v = substr(w, st, len)
    ok = 1
    if (kind == "phone" || kind == "ssn" || kind == "phone-intl") ok = phone_bounded(st, len)
    if (kind == "phone-space") ok = space_bounded(st, len) && phone_ctx(st)
    if (!ok) { from = st + 1; continue }             # try again one character on
    if (kind == "phone-space") { if (!phone_allowed(v)) report("phone", v) }
    else if (kind == "ssn") { if (!ssn_allowed(v)) report(kind, v) }
    else if (kind == "phone" && !phone_allowed(v)) report(kind, v)
    else if (kind == "phone-intl" && !id_placeholder(v)) report("phone", v)
    else if (kind == "email" && !email_allowed(v)) report(kind, v)
    else if (kind == "record-title") report(kind, v)
    blank(st, len)
    from = st + len
  }
}

mode == "paths" {
  w = $0; sub(/\r$/, "", w)
  if (path_ok(w)) print w
  next
}

# The text is kept and checked at the end, so a line can be judged by the lines around it.
{ if (!off) TXT[NR] = $0 }

# check_line(i, ctx): report the findings on line i. ctx: a clinical word is within CTX lines.
function check_line(i, ctx,   p) {
  LNO = i
  w = TXT[i]
  sub(/\r$/, "", w)                                  # CRLF files
  if (index(w, "phi-ok")) return
  lw = tolower(w)
  for (i = 1; i <= nlit; i++) {                      # allowlist literals: plain text, not regex
    while ((p = index(w, lit[i])) > 0) blank(p, length(lit[i]))
  }
  scan(re_email, "email")
  scan_label(re_dob,  "dob")
  scan_label(re_lssn, "ssn")
  scan_label(re_npi,  "npi")
  scan_label(re_mrn,  "mrn")
  scan_label(re_rx,   "rx-number")
  scan_label(re_mem,  "member-id")
  if (ctx) scan_label(re_memw, "member-id")
  scan(re_title, "record-title")
  scan(re_plusp, "phone")
  scan(re_plus,  "phone")
  scan(re_paren, "phone")
  scan(re_dash,  "phone")
  scan(re_dot,   "phone")
  scan(re_e164us, "phone")
  scan(re_e164,  "phone-intl")
  scan(re_space, "phone-space")
  scan(re_ssn,   "ssn")
}

END {
  if (mode != "paths" && !off) {
    for (i = 1; i <= NR; i++) clin[i] = (tolower(TXT[i]) ~ CLIN)
    for (i = 1; i <= NR; i++) {
      c = 0
      for (j = i - CTX; j <= i + CTX && !c; j++) if (j >= 1 && j <= NR && clin[j]) c = 1
      check_line(i, c)
    }
  }
  exit found ? 1 : 0
}
'
