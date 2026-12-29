# Migration `propagation-offer` — moving changes between orgs

**Says to the user:** "moving changes between orgs is not set up". One line per project.

**What it fixes.** Most projects build in a sandbox or config org and then update production or
other orgs. `/b6p-propagate` carries a finished change across, but it is off until a project names
its orgs, and a user who never heard of it moves changes by hand. This migration asks each project
once whether to turn it on, on a first setup and in a project set up before the question existed.
What the flow does is in `${CLAUDE_PLUGIN_ROOT}/skills/b6p-propagate/SKILL.md`; point there, do
not restate it.

## Detect

Read-only: two file tests.

1. **The flow is off:** no `.bluestep/project.json` in the project folder or any parent. With one,
   the flow is on and this migration does not detect.
2. **The project has not answered:** no `.bluestep/propagation-offer.json` in the project folder
   or any parent, walked up the same way as test 1. With one, the project said "Not now" and is
   not asked again, also when setup runs from a subfolder.

Detects when both hold. A fresh folder detects too, so the question is part of a first setup. The
answer file is not committed unless the user commits it: a fresh clone, or a teammate's copy
without it, is asked again.

## Steps

One step, and it **asks**: whether a team builds in one org and updates others is theirs to say.

**Ask only in a run that can finish it.** Skip the question in this run, write nothing, and let
the report say it will be asked on a later `/b6p-setup` run, when either holds:

- **The gateway did not answer** in this run's step 1 (`available_tenants` was not loaded or
  failed). `enable` resolves the orgs through the gateway, so a "Yes" now would collect answers it
  cannot check. This is the usual case on a new machine, where the gateway needs a new session
  after the token is stored.
- **Setup runs as another skill's setup preflight** (`/b6p-pull`, `/b6p-push`, `/quick-task`,
  `/spec-create` and the like call step 2 for a folder that is not ready). The user came for that
  request; the question waits for a `/b6p-setup` run of its own.

1. Ask one question whose text first says what the skill is, then asks, in the user's language.
   Put both in the question itself, not in a message before it, so the card always carries them:
   "Most teams build in a sandbox or config org first. `/b6p-propagate` carries a finished change
   from there to production or your other orgs: code, config and any new fields, lists, queries
   or forms, one org at a time, after you approve a plan. Do you work in a sandbox or config org
   and then update production or other orgs?" Under `--all`, name the project at the start.
2. Offer these two options, in this order. Where the tool has no question card, ask the same in
   one plain question.
   - **Yes, turn it on (recommended)** — "I ask which org you work in and which orgs receive your
     changes, and write one small config file here. From then on I note what each change touched
     and, when you finish a task, ask whether to move it. Nothing moves without your yes on a
     plan."
   - **Not now** — "I will not ask again in this project. You can turn it on any time with
     `/b6p-propagate enable`."
3. On the answer:
   - **Yes** → run `enable` as
     `${CLAUDE_PLUGIN_ROOT}/skills/b6p-propagate/references/project-config.md` › `enable` says,
     with its own questions and its one yes on a summary. It writes `.bluestep/project.json`,
     which ends the detection. If the user stops `enable` half-way, nothing is recorded and the
     next run asks again.
   - **Not now** → write `.bluestep/propagation-offer.json` (create the folder if it is absent),
     UTF-8 without a BOM:

     ```json
     { "v": 1, "answer": "not-now", "at": "<YYYY-MM-DD>" }
     ```

     Write nothing else. This file turns nothing on: the change-log hook and the close-out look
     only for `.bluestep/project.json`. Write it in the project folder (where `AGENTS.md` is), never in
     a subfolder the run started from. It is a project file, meant to be shared like the config:
     committed, a teammate or a fresh clone is not asked again; not committed, they are. Say so in
     the report. Deleting it brings the question back.
   - **No answer, or the question is dismissed** → write nothing; the next run asks again.

## Under `--all`

The sweep's table shows the row for each project that detects. Ask the question only for the
projects the user picks, one project at a time, naming the project in the question.

## Report

One line: what `enable` wrote, or "Moving changes between orgs is off here; `/b6p-propagate
enable` turns it on any time." When the question was skipped: "Moving changes between orgs: asked
on the next `/b6p-setup` run" (with "once the gateway answers" when that was the reason).
