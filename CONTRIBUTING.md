# Contributing to bluestep-ai

How a change gets into the BlueStep plugins in this repo: how to propose it, what must pass, who
reviews it, and how it reaches the people who use the plugins.

## Ways to contribute

- **Tell us what should change.** Run `/bspecs-feedback` in your agent, or open an issue. You do
  not need to write anything else.
- **Open a pull request.** Follow the steps below.

## Make a change

1. Branch from `main`. One change per pull request.
2. Change what you need under `plugins/<name>/`, and add a **fragment**,
   `changes/<name>/<slug>.md`: the change as it should read in the changelog, plus its `level`
   (patch = fix, minor = feature, major = breaking) and `section`. The format is in
   [`changes/README.md`](changes/README.md). Every change to what a plugin ships needs one, its
   README included. A change under `tools/gen-cross-tool/` needs a fragment for every plugin that
   ships to Cursor and Codex.
3. Do not bump a plugin's `version` and do not edit a `CHANGELOG.md`. A release does both (see
   [Releases](#releases)).
4. If the change touches a **hook**, say so in the fragment: Codex users must trust hooks again
   after an update that changes one, or the hooks silently stop running.
5. Run `npm run gen` and commit the regenerated `dist/` and marketplace files with your change.
   Run `npm run test:hooks` after touching a hook.
6. Open the pull request and fill in the template. Keep it a draft until it is ready for review.

A change that touches no plugin (docs, CI, this file) needs no fragment.

**The bootstrap scripts are the exception to "no version bump".** A change under `bootstrap/`
(other than the launchers, `install.ps1` and `install.sh`) or to `tool-versions.json` must bump `bootstrap/version.json`
and the same version in `bootstrap/bootstrap.ps1` and `bootstrap/bootstrap.sh`; the Bootstrap version check fails without it.
A change to a launcher is live for every new user as soon as it merges.

## Checks

These must be green before a merge, and the branch must be up to date with `main`:

- Validate (Node 18), Validate (Node 20), Validate (Node 22)
- Validate tool-versions.json
- Cross-tool output drift check
- Plugin Node tests
- Bootstrap version check
- Plugin change notes check
- Claude plugin validate --strict

Two more are not required: Bootstrap changes, which runs on every pull request, and Bootstrap
smoke, which runs when a pull request touches the bootstrap.

<!-- shared:start -->
## Review

Every pull request is reviewed before it merges. The reviewers are `fchazarreta-bs`,
`bblack-bluestep` and `Caffeine-01`.

| Your pull request | Approvals it needs |
|---|---|
| You are not a reviewer, and it changes nothing that executes | 1 reviewer |
| You are not a reviewer, and it changes something that executes | 2 reviewers |
| You are a reviewer (any change, release pull requests included) | 1 other reviewer |

**Something that executes** is anything that runs on a person's machine or in CI:

- in a plugin: its manifest (`.claude-plugin/`, which can declare hooks and MCP servers), hooks
  (`hooks/`, `hooks.json`), MCP servers (`.mcp.json`, `mcp/`), `tools/`, any `scripts/` folder,
  the files a skill installs or runs (`skills/*/assets/`), and any script file wherever it sits
  (`.sh`, `.mjs`, `.js`, `.cjs`, `.ts`, `.tsx`, `.ps1`, `.cmd`, `.py`);
- in the repo itself: the marketplace manifest, CI workflows, the root `tools/` folder, and
  anything else that runs when someone works in this repo or installs from it;
- the review rules themselves: this file and `.github/CODEOWNERS`.

The exact paths are listed in [`.github/CODEOWNERS`](.github/CODEOWNERS).

How long it takes:

- The clock starts when the pull request is marked ready for review. Drafts are not reviewed.
- Within 2 working days a reviewer approves it, asks for changes, or says when they will look.
- If nobody has answered after 2 working days, mention the reviewers in a comment on the pull
  request.

An approval covers the commits the reviewer saw. If you push after an approval, ask for a new
one.

Once it has its approvals and the checks are green, it is merged: by the author if they can
merge, otherwise by a reviewer. A reviewer never merges their own pull request without another
reviewer's approval, and never uses an admin bypass to do it.

## Reviewer checklist

For every pull request:

- [ ] It does what its description says, and nothing else.
- [ ] Every plugin it changes has a fragment under `changes/<plugin>/`, with the right `level` and
      `section`, written for the person who uses the plugin. No version bump, no `CHANGELOG.md`
      edit. A release pull request is the exception: it bumps the version and removes the
      fragments.
- [ ] The checks are green.
- [ ] Nothing in it breaks this repo's content rules (see [Content rules](#content-rules)).
<!-- authoring-standard: when the standard is published, replace the next item with a link to it -->
- [ ] New or changed skills, agents and manifests follow the conventions in this repo's README and
      its rules file (`CLAUDE.md` or `AGENTS.md`).

For a change that executes, also:

- [ ] You know what runs, and on which event or command.
- [ ] You know what it can read, write and send, and where to. Nothing leaves the machine that the
      description does not mention.
- [ ] You know what happens when it fails: it blocks the person, or it lets the action through.
      That choice is the right one for what it guards.
- [ ] It works on every system the plugin supports, Windows with Git Bash included.
- [ ] Its tests are added or updated, and they run in CI.
- [ ] If the author is not a reviewer, a second reviewer has approved.

## Releases

A merge does not reach the people who already have a plugin until that plugin is released. A
new install takes `main` as it is, so `main` must always be fit to ship. Any reviewer cuts a
release when one is needed: `/release <plugin>` opens a release pull request that bumps the version and folds the
fragments into `CHANGELOG.md`. Another reviewer approves it, and CI tags the release after the
merge. The details are in the README, under "For maintainers".

## Not reviewed here

Knowledge-base articles (the BlueStep Docs and the other knowledge bases) are not in this repo
and are not reviewed here. They follow the knowledge base's own flow.
<!-- shared:end -->

## Content rules

This repo is public. Nothing that identifies a customer, a person or BlueStep's internal business
goes in: no organization names or ids, no people's names, no internal addresses, no secrets. Keep
the technique, drop where it came from. The rule and its reasons are in
[`docs/decisions/content-sanitization-for-public-tooling.md`](docs/decisions/content-sanitization-for-public-tooling.md).

## How this is enforced here

`main` is protected by a ruleset: a pull request needs one approval from a code owner
([`.github/CODEOWNERS`](.github/CODEOWNERS)), the checks above, and a branch that is up to date.
GitHub does not count the second approval, and it does not ask for a new approval after a push.
Repo admins can bypass the ruleset, and the reviewers are admins. The reviewers hold those rules
themselves.
