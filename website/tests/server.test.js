import test from "node:test";
import assert from "node:assert/strict";
import { Webhook } from "standardwebhooks";
import { createServer } from "../server.mjs";
import { ORIGIN } from "../server/worker.js";
import { DOWNLOADS } from "../server/downloads.js";

const ref = "d15b0f1b-a942-4d07-88c0-7731e6b5bdbc";
const secret = "whsec_" + Buffer.from("snowy-testing-secret-32-bytes-long").toString("base64");

async function start() {
  const checkouts = [];
  const server = await createServer({
    POLAR_ACCESS_TOKEN: "test",
    POLAR_WEBHOOK_SECRET: secret,
    POLAR_DOWNLOAD_PRODUCT_ID: "download-product",
    POLAR_SUPPORT_PRODUCT_ID: "support-product",
    POLAR_FETCH: async (url, options) => {
      if (options.method === "POST") {
        checkouts.push(JSON.parse(options.body));
        return Response.json({ id: "checkout-id", url: "https://polar.sh/checkout/test" });
      }
      const created = checkouts.at(-1);
      return Response.json({ product_id: created.products[0], currency: "usd", status: "succeeded", amount: created.amount ?? 199 });
    },
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const base = `http://127.0.0.1:${server.address().port}`;
  return { base, checkouts, close: () => new Promise((resolve) => server.close(resolve)) };
}

test("serves only the shipped site, with the _headers security headers", async (t) => {
  const { base, close } = await start();
  t.after(close);
  const page = await fetch(base + "/");
  assert.equal(page.status, 200);
  assert.match(page.headers.get("content-type"), /text\/html/);
  assert.match(page.headers.get("content-security-policy"), /frame-ancestors 'none'/);
  assert.match(await page.text(), /Buy for \$1\.99/);
  for (const path of ["/src/app.js?v=1", "/styles.css", "/assets/favicon.svg", "/windows/update.json"])
    assert.equal((await fetch(base + path)).status, 200, path);
  assert.match((await fetch(base + "/windows/update.json")).headers.get("content-type"), /application\/json/);
  for (const path of ["/server/worker.js", "/server/downloads.js", "/server.mjs", "/package.json", "/wrangler.jsonc",
    "/tests/server.test.js", "/docs/payments.md", "/.gitignore", "/src/../server/downloads.js", "/%2e%2e/README.md", "/missing"])
    assert.equal((await fetch(base + path)).status, 404, path);
  assert.equal((await fetch(base + "/", { method: "POST" })).status, 405);
});

test("runs the payment Worker: fixed-price download, origin check, links only after success", async (t) => {
  const { base, checkouts, close } = await start();
  t.after(close);
  const post = (value, origin = ORIGIN) => fetch(base + "/api/checkout", {
    method: "POST",
    headers: { origin, "content-type": "application/json" },
    body: JSON.stringify(value),
  });
  assert.equal((await post({ context: "download", requestId: ref }, "https://evil.test")).status, 403);
  assert.equal((await post({ amountCents: 0, context: "download", requestId: ref })).status, 422);
  const created = await post({ context: "windows-arm64", requestId: ref });
  assert.equal(created.status, 200);
  assert.equal((await created.json()).url, "https://polar.sh/checkout/test");
  assert.deepEqual(checkouts[0].products, ["download-product"]);
  assert.equal("amount" in checkouts[0], false);
  const status = await (await fetch(`${base}/api/payment?ref=${ref}`)).json();
  assert.deepEqual(status.downloads, { "windows-x64": DOWNLOADS["windows-x64"], "windows-arm64": DOWNLOADS["windows-arm64"] });
});

test("verifies webhook signatures on the raw body", async (t) => {
  const { base, close } = await start();
  t.after(close);
  const raw = JSON.stringify({ type: "order.paid", data: { id: "test-order" } });
  const now = new Date();
  const headers = (id) => ({ "webhook-id": id, "webhook-timestamp": String(Math.floor(now / 1000)), "webhook-signature": new Webhook(secret).sign(id, now, raw) });
  assert.equal((await fetch(base + "/api/webhooks/polar", { method: "POST", headers: headers("evt-1"), body: raw })).status, 202);
  assert.equal((await fetch(base + "/api/webhooks/polar", { method: "POST", headers: headers("evt-2"), body: raw + " " })).status, 403);
});
