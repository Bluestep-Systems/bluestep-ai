# deploy-lib — the older way to publish a Vite merge report (read when a project deploys with `npm run deploy`)

**Temporary, and as reported: nothing on this page was re-run.** Before the git-only web release, a
Vite app in a merge report's `static/` was published with **deploy-lib**, an npm tool that uploads
the built files over WebDAV. Today publish with b6p instead: build into the pulled report's
`draft/static/` and push. That route was run end to end, and it is in the BlueStep Docs, BSJS →
Off-platform apps, "Publish a Vite build".

Read this page only for a project that still has deploy-lib in its `package.json`, to know what it
did and to move it to the b6p route. Pulling the report with `--enable-git` moves the script to
git, and that cannot be undone.

## Why it stops working

As reported, not re-run: on a server with the git-only release, every WebDAV write into a script's
`draft/` or `snapshot/` is refused with HTTP 403 ("This script is edited through git; use the BSJS
editor or the b6p CLI."), so `npm run deploy` cannot reach the report. Whether deploy-lib gets a
git-based release is not known.

## Install

deploy-lib is not on npm; it installs from its git repository:

```bash
npm install git+https://github.com/BlueStep-Platform/deploy-lib.git
```

Upstream: [github.com/BlueStep-Platform/deploy-lib](https://github.com/BlueStep-Platform/deploy-lib).

## The `config` block in `package.json`: mind the casing

deploy-lib reads its settings from npm's `config` values.

- **`config.deployUrl` is camelCase.** deploy-lib reads `npm_package_config_deployUrl`, and npm
  keeps the key's case. The deploy-lib README shows a lowercase `deployurl`, which fails with no
  message: the deploy has no target. Filed upstream as
  [deploy-lib issue #30](https://github.com/BlueStep-Platform/deploy-lib/issues/30).
- **`config.deploypathsuffix` and `config.builddir` are lowercase**: `"static"` (the files land in
  the report's `static/`) and `"dist"` (Vite's build folder).

```json
{
  "repository": {
    "type": "git",
    "url": "git+https://github.com/<owner>/<repo>.git"
  },
  "config": {
    "deployUrl": "https://<site>/files/<id>/",
    "deploypathsuffix": "static",
    "builddir": "dist"
  },
  "scripts": {
    "build": "tsc -b && vite build",
    "deploy": "deploy-lib"
  }
}
```

`deployUrl` is the report's WebDAV folder (its `/files/<id>/` root). deploy-lib runs the `build`
script when you pass `--build`.

## Run it

```bash
npm run deploy -- --build --clean
```

- `--build` runs the `build` script first, for a fresh `dist/`.
- `--clean` removes remote files that are not in the new build, so old hashed files do not pile up
  in `static/`. On the b6p route, Vite's `emptyOutDir` does this.

One run uploads to both `draft/static/` and `snapshot/static/`. deploy-lib kept no history; the b6p
route records each publish as a commit in the report's git history.

## The token

deploy-lib takes the first of these it finds, and sends it as `Authorization: Bearer <token>`:

1. `--token-file <path>`;
2. the `BLUESTEP_TOKEN` environment variable;
3. `.env-local`, a dotenv file holding `BLUESTEP_TOKEN`, read from the current folder;
4. otherwise it asks.

Never commit a token or print its value.

**`.env-local` is not `.env.local`.** deploy-lib reads `.env-local` (with a hyphen). The usual ignore
patterns (`*.local`, `.env`, `.env*.local`) do not match it, so a token there can be committed by
mistake. Add `.env-local` to `.gitignore` by name, or use `--token-file` with a file outside the
repository, or the environment variable.

## Node

deploy-lib uses Web Crypto, which is not a global before Node 20: on Node 18 a deploy fails with
`crypto is not defined`. The Node that Vite and b6p need is on the Docs page above.
