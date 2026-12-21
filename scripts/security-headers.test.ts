// scripts/security-headers.test.ts — every app sends the same security headers wherever it is served (CLAUDE.md section 2,
// Deploying on Vercel: SECURITY HEADERS RULE): the staff app, the website and the admin app from their vercel.json, the
// customer app from its next.config.ts, and the staff app again from the shop PC (static.ts). They are written in five files,
// since Vercel reads only plain JSON; this test holds the one list. Why: a header forgotten in one place protects nobody there.
// Example: without X-Frame-Options another site hides the Bill under a fake page, and a waiter's tap lands on Pay.
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { fileURLToPath } from "node:url";
import { serveApp } from "../shop-pc/server/src/tablets/static.ts";

type Header = { key: string; value: string };
type Rule = { source: string; has?: unknown; headers: Header[] };
const at = (path: string) => fileURLToPath(new URL(`../${path}`, import.meta.url));

/** The headers of an app; `device`: it uses the camera (QR codes, barcodes) and the location (places near you, the business's
 *  own place). An app that does not is refused both. */
const wanted = (device: boolean): Record<string, string> => ({
  "X-Frame-Options": "DENY",
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "strict-origin-when-cross-origin",
  "Permissions-Policy": `camera=${device ? "(self)" : "()"}, geolocation=${device ? "(self)" : "()"}, microphone=(), payment=(), usb=()`,
  "Content-Security-Policy": "base-uri 'self'; object-src 'none'; frame-ancestors 'none'",
});
const DEVICE: Record<string, boolean> = { staff: true, customer: true, website: false, admin: false };

/** What an app answers with on every address and every path: only rules with no condition, for all paths. */
async function sent(app: string): Promise<Record<string, string>> {
  const rules: Rule[] = app === "customer"
    ? await (await import("../apps/customer/next.config.ts")).default("phase-development-server").headers!()
    : JSON.parse(readFileSync(at(`apps/${app}/vercel.json`), "utf8")).headers ?? [];
  const every = rules.filter((r) => !r.has && ["/(.*)", "/:path*"].includes(r.source));
  return Object.fromEntries(every.flatMap((r) => r.headers).map((h) => [h.key, h.value]));
}

test("every app is on this list, so a new one cannot be served without the headers", () => {
  const apps = readdirSync(at("apps")).filter((a) => existsSync(at(`apps/${a}/package.json`)));
  assert.deepEqual(apps.sort(), Object.keys(DEVICE).sort());
});

for (const [app, device] of Object.entries(DEVICE)) test(`the ${app} app sends every security header`, async () => {
  const got = await sent(app);
  for (const [key, value] of Object.entries(wanted(device))) assert.equal(got[key], value, `${app}: ${key}`);
});

test("a development copy keeps them beside its noindex", async () => {
  const before = process.env.VERCEL_ENV;
  process.env.VERCEL_ENV = "preview";
  try {
    const got = await sent("customer");
    assert.equal(got["X-Robots-Tag"], "noindex, nofollow");
    assert.equal(got["X-Frame-Options"], "DENY");
  } finally { if (before === undefined) delete process.env.VERCEL_ENV; else process.env.VERCEL_ENV = before; }
});

test("the shop PC sends the staff app's headers with every file, a missing one too", async () => {
  // the app's own source folder stands for the built one: serveApp only needs files to hand out
  const server = createServer((req, res) => serveApp(at("apps/staff/public"), "restaurant", req, res, req.url!));
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  try {
    for (const path of ["/sw.js", "/icon.svg", "/nothing-here"]) {
      const res = await fetch(`http://127.0.0.1:${(server.address() as AddressInfo).port}${path}`);
      await res.arrayBuffer();
      for (const [key, value] of Object.entries(wanted(true))) assert.equal(res.headers.get(key), value, `${path}: ${key}`);
    }
  } finally { server.close(); server.closeAllConnections(); }
});

// the rule refuses the camera and the location where an app does not use them; one that starts to must say so here first.
// Example: a scanner added to the admin app would open no camera there, with nothing on screen saying why
test("an app that uses the camera or the location is allowed them", () => {
  const files = (dir: string): string[] => readdirSync(dir, { withFileTypes: true }).flatMap((e) =>
    e.name === "node_modules" || e.name.startsWith(".") ? [] : e.isDirectory() ? files(`${dir}/${e.name}`) : /(?<!\.test)\.tsx?$/.test(e.name) ? [`${dir}/${e.name}`] : []);
  for (const [app, device] of Object.entries(DEVICE)) {
    const code = files(at(`apps/${app}/app`)).map((f) => readFileSync(f, "utf8")).join("\n");
    assert.equal(/navigator\.(mediaDevices|geolocation)/.test(code), device, app);
  }
});
