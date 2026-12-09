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

From an endpoint run by a user who is not a super user, every content read threw `RemoteSecurityException ... !isSuperUser`, though the document and its folder gave that user access and the `/download/` URL served the file. That covered `content()`, `toBytes()`, `contentType()`, `forReader()`, `forInputStream()` and `B.find.document(id).toBytes()`. Turning on the component's **Run as Super User** setting fixed it (as reported 2026-09 from an endpoint, not re-run here; whether a merge report hits the same throw is not known). That setting lifts platform filtering for the whole script, so filter in code: see [conventions/public-facing-api.md](../conventions/public-facing-api.md).

A platform `/download/...` URL needs a signed-in session and ignores Basic Auth (as reported 2026-09, not re-run here).
