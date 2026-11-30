import test from "node:test";
import assert from "node:assert/strict";
import { readFile, readdir } from "node:fs/promises";
import {
  BUILDS,
  MAX_AMOUNT_CENTS,
  parseAmount,
  createDownloadIntent,
  createSupportIntent,
} from "../src/payments.js";
import { DOWNLOADS, downloadsFor } from "../server/downloads.js";

test("US dollar input preserves cents without rounding fractional cents", () => {
  for (const [raw, cents] of [
    ["0", 0],
    ["0.00", 0],
    [" 2 ", 200],
    ["1.1", 110],
    [".01", 1],
    ["19.99", 1999],
    ["001.05", 105],
    ["1000.00", MAX_AMOUNT_CENTS],
  ]) {
    assert.deepEqual(parseAmount(raw), { ok: true, cents }, raw);
  }
});

test("ambiguous, signed, exponent, and non-decimal amounts are rejected", () => {
  for (const raw of [
    "", " ", "-1", "-0", "+1", "1e2", "0x10", "Infinity", "NaN",
    "$2", "1,000", "1,50", "1.001", "1.", ".", "2 3", "2\n3",
    "<script>", null, undefined, 1, NaN, Infinity, {}, [],
  ]) {
    const result = parseAmount(raw);
    assert.equal(result.ok, false, String(raw));
    assert.equal(typeof result.error, "string");
    assert.equal("cents" in result, false);
  }
});

test("the amount ceiling rejects overflow instead of silently capping a payment", () => {
  for (const raw of ["1000.01", "1001", "9999999999999999", "0".repeat(1000)]) {
    assert.equal(parseAmount(raw).ok, false, raw);
  }
});

test("downloads are fixed-price checkouts and never resolve to a release URL in the browser", () => {
  for (const build of BUILDS) {
    const intent = createDownloadIntent(build);
    assert.deepEqual(intent, { ok: true, kind: "checkout", context: build });
    assert.equal("url" in intent, false);
    assert.equal("amountCents" in intent, false);
  }
  for (const build of ["support", "https://example.com", "constructor", ["windows-x64"], undefined])
    assert.equal(createDownloadIntent(build).ok, false, String(build));
});

test("support keeps a custom amount, and zero never starts checkout or a download", () => {
  assert.deepEqual(createSupportIntent("0"), { ok: true, kind: "no-contribution" });
  assert.deepEqual(createSupportIntent("2.50"), {
    ok: true,
    kind: "checkout",
    amountCents: 250,
    currency: "usd",
    context: "support",
  });
  assert.equal(createSupportIntent("-2").ok, false);
});

test("server release assets cover every build and a paid build unlocks only its platform", () => {
  assert.deepEqual(Object.keys(DOWNLOADS), [...BUILDS]);
  assert.deepEqual(downloadsFor("download"), { download: DOWNLOADS.download });
  for (const context of ["windows-x64", "windows-arm64"])
    assert.deepEqual(downloadsFor(context), {
      "windows-x64": DOWNLOADS["windows-x64"],
      "windows-arm64": DOWNLOADS["windows-arm64"],
    });
  for (const context of ["support", "constructor", "", undefined]) assert.equal(downloadsFor(context), null);
  assert.equal(new URL(DOWNLOADS.download).pathname.split("/").at(-1), "Snowy-macOS-arm64.dmg");
  for (const architecture of ["x64", "arm64"])
    assert.equal(new URL(DOWNLOADS[`windows-${architecture}`]).pathname.split("/").at(-1), `Snowy-Setup-${architecture}.exe`);
});

test("the shipped site has no source-repository links, open-source claims or free-download offers", async () => {
  const root = new URL("../", import.meta.url);
  const files = ["index.html", ...(await readdir(new URL("src/", root))).map((file) => `src/${file}`)];
  for (const file of files) {
    const text = await readFile(new URL(file, root), "utf8");
    assert.doesNotMatch(text, /github|open[- ]source|source code|download for \$0/i, file);
  }
});
