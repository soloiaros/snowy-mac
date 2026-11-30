// Download contexts. Release URLs are not shipped to the browser: the server
// returns them only after Polar confirms a paid checkout for one of these.
export const BUILDS = Object.freeze(["download", "windows-x64", "windows-arm64"]);
export const MAX_AMOUNT_CENTS = 100_000;

export function isBuild(value) {
  return typeof value === "string" && BUILDS.includes(value);
}

// Parse a decimal string, not a floating-point dollar value. The server
// repeats validation; these checks are for the UI.
export function parseAmount(raw) {
  if (typeof raw !== "string") {
    return { ok: false, error: "Enter an amount in US dollars." };
  }
  const value = raw.trim();
  if (
    value.length > 16 ||
    !/^(?:\d+(?:\.\d{1,2})?|\.\d{1,2})$/.test(value)
  ) {
    return {
      ok: false,
      error: "Enter $0 or more, with up to two decimal places.",
    };
  }
  const [dollars, fraction = ""] = value.split(".");
  const cents = Number(dollars || "0") * 100 + Number(fraction.padEnd(2, "0"));
  if (!Number.isSafeInteger(cents) || cents > MAX_AMOUNT_CENTS) {
    return { ok: false, error: "Choose an amount from $0 to $1,000." };
  }
  return { ok: true, cents };
}

// Downloads have one fixed price, set on the Polar product. The browser never
// sends an amount for them.
export function createDownloadIntent(build) {
  if (!isBuild(build)) return { ok: false, error: "Choose a download." };
  return { ok: true, kind: "checkout", context: build };
}

// Optional tips from the wish list keep a custom amount.
export function createSupportIntent(raw) {
  const amount = parseAmount(raw);
  if (!amount.ok) return amount;
  if (amount.cents === 0) return { ok: true, kind: "no-contribution" };
  return {
    ok: true,
    kind: "checkout",
    amountCents: amount.cents,
    currency: "usd",
    context: "support",
  };
}
