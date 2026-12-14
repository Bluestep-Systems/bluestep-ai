---
description: "What the BlueStep Docs do not have yet about <b-include>: a cross-origin include needs CORS headers from the other site (as reported, not re-run), and the rich-text editor lets the tag through with src, run-scripts and csrf (the tag seen kept on a test org; the platform still rewrites it when the entry is saved)"
---

# `<b-include>` — what the Docs do not have yet

> This page holds only what the BlueStep Docs do not have yet: the other site's CORS headers, and the rich-text editor. The rest is in the BlueStep Docs, BlueStep.js (BSJS) → Merge reports, "Load a fragment with b-include": write it with a closing tag (it is not self-closing; what follows a self-closed tag is lost), the attributes `src`, `run-scripts` and `csrf` and the properties `el.src`, `el.runScripts` and `el.csrf`, the spinner and the "Failed to load content." box with **Reload** (a `/b/` path that does not exist answers 500), give it its `src` before it goes into the page (one given a `src` later never loads), a new `src` or taking it out of the page cancels the request, scripts in the fragment with `run-scripts="true"`, the CSRF token chosen by the address (`b6p-csrf-token`), only in HTML your script writes (a saved HTML field gets `<xxb-includexx>`), and loading a merge report's sections one by one with `contentOnlyUrl()`. A RelateScript caller cannot build that last one: [merge-report-async-loading](merge-report-async-loading.md). Where this page and the Docs disagree, the Docs win.

## A cross-origin include

As reported, not re-run here: the run loaded a file from another site but did not read that
site's headers.

For a cross-origin include, the other site must send CORS headers:

```html
<b-include src="https://other.example.com/widget" csrf="false"></b-include>
```

## The rich-text editor lets the tag through

The rich-text editor lets `<b-include>` through, with its `src`, `run-scripts` and `csrf`
attributes. Seen on a test org (2026-12-11): HTML set through the editor's source view kept
`<b-include src="…"></b-include>`. That it keeps `run-scripts` and `csrf` too is as reported, not
re-run.

The editor keeping the tag does not make it live: when the entry is saved the platform rewrites it
to `<xxb-includexx>`, and it never loads from that field (the Docs page, "Only in HTML your script
writes").
