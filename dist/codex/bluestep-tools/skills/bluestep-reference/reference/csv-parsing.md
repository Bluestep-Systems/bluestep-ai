---
description: "Reading an uploaded CSV in a script: which of the three ways to get the file to prefer, and what to clean before parsing (BOM, line ends, money values, charset, large files)"
---

# Reading an uploaded CSV: which way to get the file, and what to clean

> How to get a document, read its content, parse CSV (`B.io.csv`, `B.text.csv`) and find a subfolder is in the BlueStep Docs, BlueStep.js (BSJS) → The B API, "Read a document, a folder or a CSV file". This page holds only what that page does not have yet. Where this page and the Docs disagree, the Docs win.

These points have not been run on the platform.

## Which way to get the file

There are three ways to get the file; use them in this order:

1. **A document field on a form or record (preferred).** The uploaded file is read through the platform's object model, so this way makes no HTTP call.
2. **A document in a folder.** Use it for files uploaded to the file system and not to a record.
3. **A fetch by URL.** The fallback only: it depends on the URL and on the session. Prefer the first two for uploaded files.

## Before you parse

- Strip the UTF-8 BOM: it spoils the first header key on files exported from a spreadsheet or an accounting tool.
- Handle `\r\n` line ends.
- Clean money values (`$`, thousands commas, `(123)` for a negative) before `parseFloat`.
- Pass the charset when the file is Windows-1252.
- Read a huge file through `forReader(...)`: it does not hold the whole file in memory.

## Reading the content with no super user

A merge report runs as the signed-in user, and the first two ways read the file under that user's record and folder security.

For a document in a Shared-Files folder, read from an endpoint with **Run as Super User** off by a user who is not a super user, the BlueStep Docs have the run (BlueStep.js (BSJS) → The B API, "Documents and CSV", "Who may read a document"): with Reader on the folder every content read worked, and without it every read threw a security error.

An earlier report, which does not say where the document was, saw every content read throw `RemoteSecurityException ... !isSuperUser` from an endpoint, though the document and its folder gave that user access and the `/download/` URL served the file; turning on **Run as Super User** fixed it (as reported 2026-09, not re-run). The Shared-Files run did not see that, and a document on a record (Record Files, a document field) was not tried. Whether a merge report differs is not known. That setting lifts platform filtering for the whole script, so filter in code: see [conventions/public-facing-api.md](../conventions/public-facing-api.md).

A platform `/download/...` URL needs a signed-in session and ignores Basic Auth (as reported 2026-09, not re-run here).
