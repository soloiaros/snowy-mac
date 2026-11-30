// Production server for the Zima Board (see docs/deployment.md). It serves the
// files that scripts/build.mjs ships and hands /api/* to the same payment
// Worker the tests cover, with an in-memory stand-in for Durable Objects.
import http from "node:http";
import { readFile, stat } from "node:fs/promises";
import { dirname, extname, resolve, sep } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import worker, { ORIGIN, PaymentState } from "./server/worker.js";

const root = dirname(fileURLToPath(import.meta.url));
// Mirrors scripts/build.mjs: nothing else in this folder is served.
const PUBLIC = ["index.html", "styles.css", "src/", "assets/", "windows/"];
const MIME = {
  ".html": "text/html; charset=utf-8",
  ".js": "text/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".json": "application/json; charset=utf-8",
  ".svg": "image/svg+xml",
  ".png": "image/png",
  ".webp": "image/webp",
  ".ico": "image/x-icon",
  ".mp3": "audio/mpeg",
};
const HOP_BY_HOP = new Set(["connection", "keep-alive", "transfer-encoding", "upgrade", "host"]);

// The "/*" block of _headers, so security headers match the Cloudflare setup.
async function siteHeaders() {
  const text = await readFile(resolve(root, "_headers"), "utf8").catch(() => "");
  const headers = {};
  let inBlock = false;
  for (const line of text.split("\n")) {
    if (!line.trim()) continue;
    if (!/^\s/.test(line)) { inBlock = line.trim() === "/*"; continue; }
    const match = inBlock && line.match(/^\s+([A-Za-z-]+):\s*(.+)$/);
    if (match) headers[match[1]] = match[2].trim();
  }
  return headers;
}

// Product IDs default to wrangler.jsonc; environment variables override them.
async function configVars() {
  try {
    return JSON.parse(await readFile(resolve(root, "wrangler.jsonc"), "utf8")).vars ?? {};
  } catch {
    return {};
  }
}

// One PaymentState per name, like idFromName/get. Every object sets an alarm
// (rate buckets, checkouts, events), and the alarm frees it, so memory stays
// bounded. State is lost on restart; Polar remains the source of truth.
export function memoryDurableObjects(env) {
  const objects = new Map();
  return {
    idFromName: (name) => name,
    get(name) {
      let object = objects.get(name);
      if (object) return object;
      const data = new Map();
      let queue = Promise.resolve();
      let timer;
      const ctx = {
        storage: {
          get: async (key) => structuredClone(data.get(key)),
          put: async (key, value) => { data.set(key, structuredClone(value)); },
          deleteAll: async () => { data.clear(); },
          setAlarm: async (time) => {
            clearTimeout(timer);
            timer = setTimeout(() => {
              objects.delete(name);
              object.alarm();
            }, Math.max(0, time - Date.now()));
            timer.unref?.();
          },
        },
        blockConcurrencyWhile(fn) {
          const run = queue.then(fn);
          queue = run.catch(() => {});
          return run;
        },
      };
      object = new PaymentState(ctx, env);
      objects.set(name, object);
      return object;
    },
  };
}

export async function createEnv(overrides = {}) {
  const vars = await configVars();
  const pick = (key) => process.env[key] || vars[key] || "";
  const env = {
    POLAR_ACCESS_TOKEN: process.env.POLAR_ACCESS_TOKEN || "",
    POLAR_WEBHOOK_SECRET: process.env.POLAR_WEBHOOK_SECRET || "",
    POLAR_DOWNLOAD_PRODUCT_ID: pick("POLAR_DOWNLOAD_PRODUCT_ID"),
    POLAR_SUPPORT_PRODUCT_ID: pick("POLAR_SUPPORT_PRODUCT_ID"),
    ...overrides,
  };
  env.PAYMENTS ??= memoryDurableObjects(env);
  return env;
}

async function api(req, res, env) {
  const headers = new Headers();
  for (const [key, value] of Object.entries(req.headers))
    if (value !== undefined && !HOP_BY_HOP.has(key)) headers.set(key, Array.isArray(value) ? value.join(", ") : value);
  const hasBody = req.method !== "GET" && req.method !== "HEAD";
  const request = new Request(new URL(req.url, ORIGIN), {
    method: req.method,
    headers,
    ...(hasBody ? { body: req, duplex: "half" } : {}),
  });
  const response = await worker.fetch(request, env);
  const body = Buffer.from(await response.arrayBuffer());
  res.writeHead(response.status, { ...Object.fromEntries(response.headers), "Content-Length": body.length });
  res.end(body);
}

async function asset(req, res, pathname, headers) {
  const notFound = () => {
    res.writeHead(404, { "Content-Type": "text/plain; charset=utf-8", "X-Content-Type-Options": "nosniff" });
    res.end("Not found");
  };
  if (req.method !== "GET" && req.method !== "HEAD") {
    res.writeHead(405, { Allow: "GET, HEAD" });
    res.end();
    return;
  }
  const relative = pathname === "/" ? "index.html" : pathname.slice(1);
  if (relative.split("/").some((part) => part.startsWith(".")) ||
      !PUBLIC.some((entry) => (entry.endsWith("/") ? relative.startsWith(entry) : relative === entry)))
    return notFound();
  const file = resolve(root, relative);
  if (!file.startsWith(root + sep)) return notFound();
  const info = await stat(file).catch(() => null);
  if (!info?.isFile()) return notFound();
  res.writeHead(200, {
    ...headers,
    "Content-Type": MIME[extname(file)] || "application/octet-stream",
    "Content-Length": info.size,
  });
  res.end(req.method === "HEAD" ? undefined : await readFile(file));
}

export async function createServer(overrides = {}) {
  const env = await createEnv(overrides);
  const headers = await siteHeaders();
  return http.createServer(async (req, res) => {
    let pathname;
    try {
      pathname = decodeURIComponent(new URL(req.url, ORIGIN).pathname);
    } catch {
      res.writeHead(400);
      res.end();
      return;
    }
    try {
      if (pathname.startsWith("/api/")) await api(req, res, env);
      else await asset(req, res, pathname, headers);
    } catch (error) {
      console.error("Request failed", error?.name);
      if (!res.headersSent) res.writeHead(500, { "Content-Type": "text/plain; charset=utf-8" });
      res.end("Something went wrong.");
    }
  });
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const port = Number(process.env.PORT || 4002);
  const server = await createServer();
  server.listen(port, "0.0.0.0", () => console.log(`Snowy on :${port}`));
}
