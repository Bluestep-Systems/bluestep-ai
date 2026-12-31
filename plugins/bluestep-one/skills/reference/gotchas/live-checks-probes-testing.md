# Gotchas — live checks and probes

Prefix `G`.

A line that starts "Probe, run by the agent from a tab" is the agent's own check on an org; it is
never a pattern for component code, which reaches data only through its host.

---

### G-168 — A component repo's `.scratch/` is neither tracked nor ignored, so one `git add .` sends probe scripts and drafts to the platform

What looks right: helper files kept in a dot folder stay local. What happens: a component repo's
remote is the platform's own git, its `.gitignore` lists only `/types/`, `/node_modules/` and the
package files, and `.git/info/exclude` may list only `types`. So a `.scratch/` folder (probe
scripts that write to the org, edit scripts, commit messages, notes) shows as untracked. A
`git add .` or `git add -A` commits it into `draft`, and the next build carries it.

**How to tell.** `git -C <component repo> status --short` shows `?? .scratch/`, and
`.git/info/exclude` does not list it.

What to do: when a component repo is set up, add `.scratch/` to its `.git/info/exclude` (local,
never pushed), and stage files by name.

**Applies to:** any BlueStep One component

### G-179 — A test fixture made from a form's definition can be cut or changed on the way, so count its fields and compare hashes

What looks right: read the form once, copy the answer into a fixture file, and test against it. What
happens: one read may hold only part of a form's fields, and a long answer copied from a tab into a
file can lose or change text. The fixture still parses, and the tests pass on a form that is not the
real one.

**How to tell.** The number of fields in the fixture is not the `fieldTotal` of the answer.

What to do: Probe, run by the agent from a tab (never component code): read every page of the form's
fields with `relateForm` over `/gql`, asking for `fieldTotal` too (limits and paging: BlueStep Docs,
Building › AI Dev Kit › Agent user manual › *GraphQL*, *Read data*). Check that the fixture has
`fieldTotal` fields. Compute a hash of the text in the page and again from the file, and compare the
two. For dates in mock rows, see the Docs, Building › BlueStep One components › *Screens and shared
code*, *Mock rows for a test or a preview page*.

**Applies to:** any BlueStep One component
