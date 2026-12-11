---
description: "What the BlueStep Docs do not have yet about a wrapped javascript:submitForm(...) address used as a link: it ignores target=_blank, ctrl-click and Open in new tab do not work, and a click commits the form around it; as reported, not re-run"
---

# Clicking a wrapped entry link — what the Docs do not have yet

> This page holds only what the BlueStep Docs do not have yet: what a link does when its `href` is a wrapped `javascript:submitForm(...)` value. The rest is in the BlueStep Docs, BlueStep.js (BSJS) → Merge reports, "Merge report URLs", section "Inside a form, some addresses come wrapped": which calls come back as `javascript:submitForm('Relate',null,'<address>')` (with the report inside a form: `entry.editUrl()` and the `viewUrl()` of a report from `B.find.mergeReport`; `entry.viewUrl()` stays plain, and on the report's own page or from an endpoint nothing is wrapped), the unwrap pattern that lets a plain value through, unwrap before you add or strip a parameter, and don't put a wrapped value in a link that opens a new tab or `fetch` it. Where this page and the Docs disagree, the Docs win.

Everything below is as reported, not re-run here: the run behind the Docs page clicked no link.

A `javascript:` value runs in the current page instead of going to an address. As a link's `href`:

- it ignores `target="_blank"`: the link never opens a new tab;
- ctrl-click and right-click "Open in new tab" do not work on it;
- **a click commits the form around it**: a save, from what looks like a plain "view" link.

When a rendered link stays in the same tab or saves the form, read its `href` in the page first.
