# phi-guard

A write-time check for client data in BlueStep (B6P) projects. Before an agent's Edit or Write
lands, or a Bash command writes a file in one of the plain ways listed below, it reads the text
being written and blocks it when part of it has one of the shapes in "What it detects". The agent
then rewrites the text with placeholders. It never changes the text itself.

It is a pattern check, not a privacy guarantee. It finds values with a recognisable shape, and a
few kinds only next to a label. It does not find names, street addresses, diagnoses or anything
else written as plain prose, and it does not see data an agent writes any other way. The git
checks below are the gate for what it misses.

## What it detects

The detector, `hooks/lib/phi-detect.sh`, reports these kinds. Each value is printed cut to two
characters, so a block message never repeats the data.

| Kind | Shape | Not counted |
|---|---|---|
| `phone` | US numbers with separators or parentheses: `(NXX) NXX-XXXX`, `NXX-NXX-XXXX`, `NXX.NXX.XXXX`, and `NXX NXX XXXX` right after a phone word (`phone`, `tel`, `cell`, `mobile`, `fax`, `call`, `contact`, `pager`, `ph`), with an optional `+1` / `1-` in front (N is 2-9); E.164 with no separators: `+1NXXNXXXXXX`, or `+` another country code and 10 to 15 digits in all | Exchange 555, toll-free area codes, a bare digit run, digits that run on into a longer number, a spaced number inside a row of numbers or with no phone word before it (`breakpoints 320 768 1024`) |
| `email` | `local@domain.tld` | `example.com/.org/.net`, `.test`, `.invalid`, `.example`, `.localhost`, `bluestep.net`, domains in `.phi-allow`, `name@2x.png`, `git@` remotes |
| `record-title` | `(XX) Last, First`: 2-3 capitals in parentheses, then two capitalised words with a comma | |
| `ssn` | `NNN-NN-NNNN` (hyphens required), or 9 digits after an SSN label | Area 000, 666 or 900-999, group 00, serial 0000, and the SSA example numbers 078-05-1120 and 123-45-6789 |
| `dob` | A date after a label: `DOB`, `d.o.b.`, `date of birth`, `birth date` / `birthDate`. Dates: `M/D/YYYY`, `M-D-YY`, `YYYY-MM-DD`, `Mar 4, 1980`, `4 March 1980`, `12-Mar-1980`, `1980-Mar-12`, `19800312` | A date with no label |
| `mrn` | An id after `MRN` / `medical record number` / `med rec no` | |
| `rx-number` | An id after `Rx #` / `Rx number` / `prescription number` | `Rx` alone |
| `member-id` | An id after `member`, `subscriber`, `policy`, `insurance`, `medicare` or `medicaid` + `id` / `number` / `no` / `#` | `member` and `subscriber` ids with no clinical word (`patient`, `insurance`, `health`, `claim`, `DOB`, ...) on the same line or within 5 lines |
| `npi` | 10 digits starting 1 or 2 after an `NPI` label, that pass the NPI check digit | A bare 10-digit run, 1234567893 (the standard's own example) |

Labels are matched in any letter case, with the words joined by a space, `_` or `-` or nothing
(`date_of_birth`, `memberId`), also at the end of a camelCase field name (`patientDob`,
`clientSSN`, `insuredMemberId`; `adobe` is still not `dob`). Between label and value may come a
quote, `:`, `=`, `=>`, `#`, `-`, a comma or a `|`, and HTML tags, so a JSON field, a PHP or Ruby
`'dob' => ...`, a CSV pair and a label and value in adjacent table cells (`<td>DOB</td><td>...`,
`| DOB | ... |`) all count. An "id" is up to three letters, then at least four digits (hyphens
allowed), then at most one letter; ids that are plainly placeholders (all one digit, or counting
up from 1, as in `123456`) and platform record ids such as `530024___41` are not counted.

Not detected, among others (the git checks use the same detector, so only the optional pre-push
model review below can catch these):

- international numbers written with separators (`+44 7700 900123`), and US numbers written
  with no separator at all and no `+1` (`4952710846`: a bare digit run);
- a label and its value on different lines: a table whose header row names the column and whose
  data rows hold the values, HTML cells split over lines, a JSON key on one line and its value on
  the next;
- dates written out in words, or with a two-digit year and no separator (`031284`);
- ids with more than three letters in front, or fewer than four digits.

It is opt-in: not every client handles PHI, so whoever owns a machine that works on such projects
installs it. It runs on Claude Code, and on Cursor and Codex through their generated wrappers
(which may not see every write there).

## Scope

- **Installed per machine** (user scope), not per project.
- **Acts only in a B6P project**: the project root holds a `U######/` unit folder, or an
  `AGENTS.md` with the rules-template marker `/b6p-setup` writes. Everywhere else it stays silent.
- **Off for one project** with this in the project's `.claude/settings.json`:

  ```json
  { "enabledPlugins": { "phi-guard@bluestep": false } }
  ```

- **Finds a file's project by walking up** from the folder of the file being written to the
  first folder that passes that test, so a session started in a component folder, one started
  above several projects (`~/dev`), and a write from one project into a sibling are all guarded,
  each file against its own project's `.phi-allow`. Paths are compared after `.` and `..` are
  taken out and symlinks resolved, so `.claude/scratch/../notes.md` is checked. It never takes
  `$HOME` or the filesystem root as a project. Outside a B6P session it reads a call's input only
  when a write could land in a project, and never blocks for want of a JSON parser there.
- **Skips** `.claude/scratch/` (the place for real data while debugging), `declarations/`,
  `.build/`, `static/assets/`, `node_modules/`, lockfiles and `.phi-allow`, all counted from the
  project root, and any file outside the project.
- **Escape hatches**: `phi-ok` on a line (test data that only looks real), and a committed
  `.phi-allow` at the project root, one entry per line:
  - a literal value, allowed anywhere (the org's public front-desk number);
  - `domain:<domain>`, emails at that domain;
  - `path:<glob>`, files that hold made-up test data, not checked at all;
  - `*`, the check off for the whole project.

### Path allowances

A fixture or seed file full of invented but realistic values (labelled dates of birth, record
numbers) would need `phi-ok` on every line. A `path:` line says the whole file or folder holds
test data instead:

```text
# .phi-allow — committed, reviewed like code
path:tests/fixtures/
```

**A path allowance is a hole the team agrees to.** Nothing under it is checked, by this hook or
by the git `pre-commit` / `pre-push` checks, so real data pasted there later goes through too.
Add one only for a folder whose whole purpose is invented data, and treat the line like code:
committed, in a reviewed change. Nothing is allowed by default.

- The glob is relative to the project root (where `.phi-allow` lives). `*` matches within one
  folder name, `**` across folders, and a trailing `/` means the folder and everything in it
  (`path:tests/fixtures/`). Without the `/` the glob must match the whole file path
  (`path:db/seed-*.sql`, `path:**/*.fixture.json`). Letter case is ignored and `\` reads as `/`.
- Ignored, with a warning, when the glob is absolute, contains `..`, or matches everything
  (`*`, `**`, `**/*`, `./`). A `*` line on its own keeps its meaning: the whole check off.
- Never covers `.phi-allow` itself or a path outside the project.
- The agent hook and the git checks read the line through the same code (the detector's
  `--path` / `--paths`), so they always agree about which files it covers. The optional model
  review is not sent those files either.

## Shell writes

On Claude Code (and on Codex, through its own wrapper) the hook also runs on Bash calls. It reads
the command the way the shell does (quotes, escapes, `$( )`, `$(( ))`, comments, `\` line
continuations, heredoc bodies) and checks every write whose text the command itself spells out:

- the text: `echo`, `printf` (with its `%s` arguments filled in), or `cat` / `tee` reading a
  heredoc (`<<EOF`, `<<-EOF`, `<<'EOF'`), a here-string (`<<< "..."`) or what is piped into them;
- where it goes: `>`, `>>`, `>|`, `&>`, `&>>`, `>& file`, every file `tee` names (`sudo tee`
  too), and the redirect after a `{ ...; }` or `( ... )` group or a `do ... done` / `then ... fi`
  body, which takes the text of every command inside it.

Quoted text may span lines. Each target is checked with the text that lands in it, exactly like
an Edit: the same kinds, skip paths and escape hatches. A relative target counts from the folder
the command runs in: the shell's current folder (which stays where earlier commands left it),
then any `cd` in the command itself, so `cd .claude/scratch && cat > dump.md <<EOF` is the
scratch folder. A `cd` it cannot follow (`cd -`, `cd "$X"`) is ignored. A target with a variable
in it is taken as it is and checked as a file in the project.

Everything else is **not** read, and reaches git unchecked by this hook; the git `pre-commit`
check is the gate for it:

- commands that copy or edit files: `sed -i`, `cp`, `mv`, `cat other.md > notes.md`, `curl -o`;
- a script or program that writes the file itself, or whose output is redirected
  (`python3 - <<EOF > notes.md`, `jq ... > notes.md`): what it prints is not known from the
  command;
- text that only exists when the command runs: a variable (`echo "$X" > f`), a command inside
  `$( )` or backquotes, `printf -v`;
- writes nested where the parser does not look: inside `$( )`, `bash -c '...'`, `eval`,
  `xargs`, a process substitution (`>(tee notes.md)`), or after `exec > notes.md`;
- `echo` piped through any program other than `cat` or `tee` (`echo ... | sort > f`);
- a command over 512 KB, skipped whole, a small write inside it included (the same cap skips an
  Edit or Write over 512 KB: a generated bundle or a data dump).

On Cursor the shell part is not wired at all (a Shell hook's `allow` may skip Cursor's own
approval of the command), so there only Edit/Write-style tools are checked.


## Install

Claude Code CLI:

```
claude plugin install phi-guard@bluestep --scope user
```

Claude desktop app: Customize → Plugins, then install `phi-guard` from the `bluestep` marketplace.
Plugins there are managed by your account, so the CLI command above does not apply.

Cursor and Codex: the generated marketplaces in this repo list `phi-guard` next to
`bluestep-tools`. Install it the same way; on Codex, trust its hooks when asked (again after an
update that wires a new one). On Codex the shell hook fails closed, like every guardrail shell
hook: if the plugin's files are missing or damaged, or on Windows Git for Windows is not
installed, it denies every shell command in every project, and in a B6P project it also denies
every one on a machine with no working jq, python or node. Reinstall the plugin, or turn it off,
to get the shell back.

## How it fits with the git client-data check

This plugin only sees what an agent writes, and only in the ways above. Hand edits, other tools,
other shell writes and pasted files reach git without it. The git client-data check covers those:
`/b6p-setup` (in the `bluestep-tools` plugin) copies `pre-commit` and `pre-push` hooks into a
project's `scripts/hooks/`, committed, so every teammate gets that gate whether or not they have
this plugin. Both use the same detector, so they report the same kinds; the git checks read only
the lines a commit or push adds.

### The optional pre-push model review

The `pre-push` hook can also ask a model to look for what no pattern finds: names, street
addresses and birth dates in free text. It is **off unless turned on**, per clone, by the person
who owns that clone:

```sh
git config bluestep.phiReview true
```

- **What it sends:** only the lines the pushed commits add, each prefixed with `file:line`. Lines
  with `phi-ok` or a `.phi-allow` literal, the skipped paths and the `path:` files above are left
  out. Over about 100 KB it sends nothing and warns.
- **Where:** to Claude, through `claude -p` on the user's own Claude Code login (Haiku, no tools,
  no MCP servers, no project settings, not saved as a session). That is the provider the agent
  sessions already use; no other service sees the lines.
- **What a finding does:** blocks the push and prints only `file:line kind`, never the value.
- **It fails open:** if `claude` is missing, not logged in, errors, times out (60 s) or gives an
  answer that cannot be read, it prints a warning and the push goes through. The pattern check
  that ran just before it is the required gate.

What the checks catch and what to do when one blocks is in the `bluestep-reference` skill →
`conventions/client-data.md`.

## Contents

- `hooks/hooks.json` — `PreToolUse` on `Edit|Write` and on `Bash`, both running the same script.
- `hooks/phi-guard.sh` — the hook. Inside a B6P project it fails closed: if its helper or detector
  is missing, or no JSON parser runs, it blocks with a message instead of letting the call through.
  Outside one it exits before reading anything.
- `hooks/lib/phi-detect.sh` — the detector. `bluestep-tools` ships a second copy for the git
  client-data check (`skills/b6p-setup/assets/phi-guard/phi-detect.sh`); `npm run gen:check`
  fails when the two differ.
- `hooks/lib/hook-input.sh` — reads the hook's input. Kept identical to the `bluestep-tools` copy
  the same way.
