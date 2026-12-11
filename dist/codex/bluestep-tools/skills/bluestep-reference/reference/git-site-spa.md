---
description: "What the BlueStep Docs do not have yet about GitSites, none of it re-run: a GitSite bundle mounted into another page (base './', the cross-origin module block, the same-origin /b/ proxy that streams it, and serving the proxied bytes without Content-Encoding), github.com-only repository addresses, the PENDING and FAILED deploy states, and not force-pushing the deploy branch"
---

# GitSites — what the Docs do not have yet

> This page holds only what the BlueStep Docs do not have yet, and none of it was re-run: a bundle mounted into another page, and three deploy details. The rest is in the BlueStep Docs. BlueStep Git, "Set up a GitSite": the GitHub repository, **New Git Site**, the deployment fields (**Repository URL**, **Git Ref**, **Index Path**, **Source Maps**, **Compression**, **GitHub Token**, **Webhook Secret**, set only on the screen), saving deploys, the status line `DEPLOYED @`, **Pull**, the webhook, which requests get the entry page (`Accept: text/html` or a browser opening a page; JSON gets a 406), `Cache-Control`, IP Filter Settings and Permissions. Agent user manual, "Serve an app from a GitSite": the two addresses (`/spa/` for files, the root for routes), the `/spa/` base for the build only (`command === 'build'`), why `'/'` and `'./'` fail for a routed app, addresses your app can't use, a build branch and a deploy branch, the check before a push, data over `/gql` and `/b/` called by absolute path, when to use an endpoint, read arguments such as `unit`, no user mutations, and what to do when it goes wrong. Where this page and the Docs disagree, the Docs win.

## A bundle mounted into another page

As reported, not re-run.

When another page loads the app's entry script (from the GitSite directly, or through a `/b/` proxy
as below), build with a relative base, `base: './'`: every asset, chunk and CSS address then
resolves from wherever the entry was loaded, and the host page owns the address, so the relative
base has one depth to resolve from. Don't put a domain or an absolute prefix in it.

Loading the bundle **into a page on another origin** (a merge report on an org domain, say): a
module load (`<script type="module">`, `import()`) is a CORS request, and the GitSite sends no
`Access-Control-Allow-Origin` header (that half was seen: a GitSite's answers carry none), so the
browser blocks it. The fix as reported: a thin `/b/` endpoint on the consuming origin that fetches
the bundle with `B.net.fetch` and streams it; with `base: './'` the hashed chunks and CSS resolve
back through the proxy by `import.meta.url`. Inside the proxy, the GitSite serves gzip when the
request asks for it (seen) and `B.net.fetch` gives the bytes decoded: serve them plain, and do not
pass on the upstream `Content-Encoding` header.

## Three deploy details

As reported, not re-run:

- **Repository URL** takes `https://github.com/<owner>/<repo>` addresses only, checked when the site
  is saved and again at deploy. The Docs' "Set up a GitSite" shows a BlueStep Git repository
  (`forge:<name>`) there; neither form was run.
- Besides `DEPLOYED @ <commit>`, the status line can show `PENDING` and `FAILED`, with the last
  deploy error.
- Never force-push the deploy branch: its history is how you go back (set **Git Ref** to the earlier
  commit and save). The Agent user manual's pipeline prompt force-pushes `build`; which of the two
  holds was not run.
