# Deployment

Production is **https://snowy.aauburn.com**, served from a Zima Board 2 on the
local network. Cloudflare Tunnel (`cloudflared`) carries traffic to Caddy,
which proxies the hostname to the `zima-https-github-com-soloiaros-snowy-mac`
container on port 4002 (`zima-network`). There is no client analytics.

The container runs `server.mjs` (Node 22). It serves only what
`scripts/build.mjs` ships (`index.html`, `styles.css`, `src/`, `assets/`,
`windows/`) with the `/*` headers from `_headers`, and hands `/api/*` to the
same payment Worker as the tests (`server/worker.js`), using an in-memory
stand-in for Durable Objects. That state is lost on restart: checkout return
links from before a restart can no longer be confirmed, and rate buckets reset.

## Publish

Push to `main`, then run the deploy script on the board:

```sh
ssh archie@192.168.1.48 'sh -s' < website/scripts/deploy-zima.sh
```

It clones `main` (or `REF=<branch>`), builds `website/Dockerfile`, starts the
new container with the project's environment variables from ZimaHost, and
keeps the old one until the new one answers. A failed start rolls back. The
previous image stays tagged `:previous`.

**Do not press Redeploy in ZimaHost for Snowy.** ZimaHost replaces the project's
Dockerfile with its generic Node template, which expects `package.json` at the
repository root, and it removes the running container before that build
fails ("COPY failed: no source files were specified").

## Configuration

Environment variables live in the ZimaHost project settings and override the
product IDs in `wrangler.jsonc`:

- `POLAR_DOWNLOAD_PRODUCT_ID`, `POLAR_SUPPORT_PRODUCT_ID`
- `POLAR_ACCESS_TOKEN`, `POLAR_WEBHOOK_SECRET` (secrets; never in this repo)

`wrangler.jsonc` must stay strict JSON (no comments), because `server.mjs`
reads it with `JSON.parse`. The Cloudflare Worker settings in it are used for
`npm run deploy:dry-run` only; `npm run deploy` is not how production ships.

## Verify

Before deploying: `npm test`, `npm run check`, and `npm run test:browser`
against `npm run dev`. After deploying, check the main page, a versioned
script (`/src/app.js?v=…`), `/windows/update.json`, a missing-file 404, and
that the price sheet opens Polar checkout at $1.99 without paying.

Cloudflare caches CSS and JavaScript for up to four hours while HTML is not
cached. When a module changes, bump the `?v=` tag in `index.html` and in the
imports that load it, so new HTML never runs old scripts.
