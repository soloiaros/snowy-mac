# Payments

Website downloads cost a fixed $1.99 (one time, USD) through Polar hosted
checkout. The wish list keeps an optional custom-amount tip. Card details stay
on Polar; no payment SDK is loaded in the browser. Production API requests and
the webhook use `2026-10`.

This is a convenience purchase: the GitHub release downloads stay free, and
the website does not link to them or to the source repository.

## Polar setup

Two one-time USD products, configured in `wrangler.jsonc`:

- `POLAR_DOWNLOAD_PRODUCT_ID`: fixed price, $1.99. Used for Mac and Windows
  downloads. The worker never sends an amount for it, so the price shown on the
  site (`index.html`, `PRICE` in `src/download-flow.js`) must match this
  product. Download checkout returns 503 until the ID is set.
- `POLAR_SUPPORT_PRODUCT_ID`: custom amount. Used only by the wish-list tip and
  the app's "drop some coins" link.

POLAR_ACCESS_TOKEN and POLAR_WEBHOOK_SECRET are encrypted Cloudflare bindings,
never source files or frontend variables.

The Windows price sheet offers a choice of two installers. The selected build is
stored with the checkout reference; a paid Windows checkout unlocks both
installers, a paid Mac checkout unlocks the DMG.

## Routes

- POST /api/checkout: same-origin JSON only, allowlisted context and UUIDv4
  request reference. Download contexts must not carry an amount; support needs
  exact integer cents from 1 to 100000. There is no free bypass. Product,
  currency, return URL and success URL are controlled by the server.
- GET /api/payment?ref=UUID: retrieves the session directly from Polar,
  verifies the product for that context and the currency, and returns only
  status, amount and context. For a succeeded download checkout it also returns
  the release links (`server/downloads.js`, never shipped to the browser). It
  never returns customer or billing information.
- POST /api/webhooks/polar: validates the original body using Standard Webhooks,
  checks the signed timestamp, and deduplicates authenticated event IDs.
  Fulfillment happens on the return page, so refunds and repeated events cannot
  trigger duplicate fulfillment.

A paid return keeps `?payment=REF` in the address, so reloading within the
retention window shows the download again. After it expires, the page says so
and points to the Polar receipt.

## Storage and failure handling

SQLite Durable Objects serialize checkout creation by request reference. A
retry returns the existing URL. A timeout of uncertain outcome never sends a
second provider request for the same reference. Changed amounts or builds
require a new reference. The UI disables repeated submission, keeps buy buttons
disabled while a return is being confirmed, and restores controls on failure.

Checkout references, provider session IDs and URLs expire after 24 hours.
Webhook IDs expire after 7 days. Shared rate buckets expire after 60 seconds:
15 checkout requests and 60 status requests per client IP per minute. Only an
IP hash is used to name the bucket; raw IPs, card details, emails, names and
webhook bodies are not saved. Payment bookkeeping and refunds remain in the
Polar dashboard.

During a provider outage, validation failure or cancellation, no download is
offered: the page explains the problem and the visitor can try again. Return
parameters alone never prove payment.

## Verification

Run npm ci --ignore-scripts, npm test, npm run check and npm run deploy:dry-run.
Tests cover amount tampering, amounts sent for fixed-price downloads, origins,
size limits, duplicate/concurrent checkout, provider ambiguity, rate limits,
links withheld until success, product mismatch, an unset product ID, and
signed/replayed webhooks. A test also keeps source-repository links and
free-download offers out of the shipped site. Browser checks simulate a provider
outage, a cancelled return, and paid Mac, Windows and support returns.

A live checkout can be opened without entering card details or completing a
purchase. No real charge should be made by an automated deployment check.

References: [Checkout API](https://polar.sh/docs/api-reference/2026-10/checkouts/create-checkout-session),
[Webhook validation](https://polar.sh/docs/integrate/webhooks/delivery).
