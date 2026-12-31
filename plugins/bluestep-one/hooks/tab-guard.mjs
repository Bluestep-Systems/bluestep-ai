// PreToolUse on the browser script tools (the desktop app's built-in browser pane and Claude in
// Chrome: javascript_tool, and browser_batch items that run one). Since release 26.10.21.02 the
// gateway has no GraphQL tools, so GraphQL goes to /gql from a signed-in tab, and this hook guards
// the changes a script would make from a tab:
// - a script that holds no GraphQL mutation and presses no Save, Submit, Sign or Delete control
//   goes on as usual (reads, DOM checks, opening a page);
// - any mutation, and any script that saves by pressing the page's own control, is put to the user ("ask"), in plain words: a tab may be signed in to any org,
//   and the hook cannot see which, so only the user can tell a test save on a test org from a write
//   to a real one. A component's build or publish is no exception: those run through
//   `b6p component`, so one sent from a tab is asked like any other.
// The check reads the script's text, so a mutation built at run time is not seen, nor a click made
// with the browser's `computer` tool, which names no control: it is a safety net, not a wall. Does nothing outside a project (lib/config.mjs finds it); a project whose config
// cannot be read is still a project, so every change is asked. The script
// reading is in lib/tab-script.mjs, shared with the tab-guard mod (register.tsx): with mods on, the
// mod holds the call first and shows a fuller card. When the user presses Proceed there, the mod
// leaves a ticket for this exact call and this hook does not ask again. No ticket (mods off, no card, a failed mod) and this hook asks as it always did, so a
// script that changes data is never run unasked. bluestep-tools has its own tab guard
// (hooks/tab-guard.sh) that runs beside this one, in parallel, and reads the same ticket, so this
// hook leaves a ticket where it is: the sweep removes it once it is stale.
import { readFileSync, readdirSync, rmSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { cwdOf, loadConfig, readInput } from "./lib/config.mjs";
import { TICKET_FOLDER, TICKET_MAX_AGE_MS, classify, scriptsOf, ticketText } from "./lib/tab-script.mjs";

// Whether the mod left a fresh ticket for this exact call. Leaves it for bluestep-tools' guard (a
// tool_use_id names one call, so a ticket cannot be spent twice) and sweeps the stale ones.
function hasTicket(input, scripts) {
  const folder = join(tmpdir(), TICKET_FOLDER);
  const id = String(input.tool_use_id ?? "");
  let isValid = false;
  if (/^[\w-]+$/.test(id)) {
    const file = join(folder, id);
    try {
      const isFresh = Date.now() - statSync(file).mtimeMs <= TICKET_MAX_AGE_MS;
      isValid = isFresh && readFileSync(file, "utf8") === ticketText(String(input.tool_name ?? ""), scripts);
    } catch {
      // no ticket
    }
  }
  try {
    for (const name of readdirSync(folder)) {
      const file = join(folder, name);
      if (Date.now() - statSync(file).mtimeMs > TICKET_MAX_AGE_MS) rmSync(file, { force: true });
    }
  } catch {
    // no folder
  }
  return isValid;
}

function ask(reason) {
  process.stdout.write(
    JSON.stringify({
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "ask",
        permissionDecisionReason: reason,
      },
    })
  );
}

try {
  const input = readInput();
  const loaded = loadConfig(cwdOf(input));
  if (loaded.status !== "none" && input) {
    const scripts = scriptsOf(String(input.tool_name ?? ""), input.tool_input);
    const verdicts = scripts.map((s) => classify(s));
    if (verdicts.some((v) => v !== "none") && !hasTicket(input, scripts)) {
      // Short on purpose: the app's card shows about two lines of it. No org or record names: the
      // user need not know them. The mod's card title is this text's first sentence (ASK_TEXT in
      // register.tsx): keep them alike.
      // A click is read from the script's words, so it is a "may".
      const verb = verdicts.includes("other") ? "would" : "may";
      ask(`This script ${verb} change data in BlueStep. Allow it only if you want Claude to make this change.`);
    }
  }
} catch {
  // a fault in this hook never blocks the browser
}
process.exit(0);
