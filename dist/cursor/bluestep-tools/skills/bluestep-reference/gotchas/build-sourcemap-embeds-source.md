---
description: "Text removed from a script's TypeScript stays in the repo inside the built .build files until the script is pushed again and rebuilt: why searches and the client-data checks miss it, and the steps to clean it up; every pushed commit also stays in the script's git history on the platform"
---

# Compiled output keeps text removed from source

> This page holds only what the BlueStep Docs do not have yet: what you see after removing text from a script, why a search and the client-data checks miss it, and the steps to clean it up. That each built `.js` ends with a source map holding the whole `.ts` file, how a push is built and published, and where the local draft stands after a push are in the BlueStep Docs, Agent user manual → "Script builds" and "Scripts and endpoints", and BlueStep Git → b6p user manual, "Work on scripts". Where this page and the Docs disagree, the Docs win.

These points follow from the source map in the built file; the clean-up steps have not been run end to end on the platform.

## Symptom

You remove something from a component's TypeScript (client data, a secret, an old comment) and
commit. A search of the source finds nothing. The text is still in the repo.

## Cause

Each built file in `draft/.build/` ends with a source map that holds the full TypeScript source it
was built from (BlueStep Docs, Agent user manual → "Script builds"). Until `.build/` is rebuilt, the
old source rides along inside the compiled `.js`, base64-encoded.

Plain-text search does not see it, and neither do the client-data checks: they skip `.build/` and
cannot read base64 anyway.

## Fix

1. Fix the TypeScript source.
2. Push the component with `/b6p-push`. The platform rebuilds `.build/` from the fixed source on
   every push. That the rebuilt file no longer holds the removed text has not been run here, so
   confirm it as below.
3. Commit the rebuilt `.build/` files in the project repo too.

To confirm, decode the sourcemap of each compiled file and search the result. Older commits still
hold the old `.build/` files; cleaning history is a separate decision (see
[client data](../conventions/client-data.md)).

**The platform keeps every pushed commit.** A script's draft is a git repository on the platform, and b6p never force-pushes, so text pushed once stays in the script's history there
even after a fixed publish; no b6p command removes it (not checked against b6p's source or help here).
