// shop-pc/server/src/https.test.ts — the shop PC's secure address (https.ts) with a pretend Let's Encrypt (certificates made
// here with openssl): the first start gets a certificate, keeps it owner-only and serves the app over HTTPS; a certificate
// with fewer than 30 days left is renewed; one with more is kept; the name is pointed to the PC's address once per change,
// and only to a private address.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { request } from "node:https";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { daysLeft, lanAddress, startHttps, type Pem } from "./https.ts";

function selfSigned(days: number): Pem {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-tls-"));
  execFileSync("openssl", ["req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256", "-nodes", "-days", String(days), "-subj", "/CN=riva.local.fasolya.com",
    "-keyout", join(dir, "k.pem"), "-out", join(dir, "c.pem")], { stdio: "ignore" });
  return { key: readFileSync(join(dir, "k.pem"), "utf8"), cert: readFileSync(join(dir, "c.pem"), "utf8") };
}
const get = (port: number) => new Promise<string>((resolve, reject) => {
  request({ host: "127.0.0.1", port, path: "/", servername: "riva.local.fasolya.com", rejectUnauthorized: false }, (res) => {
    let body = ""; res.on("data", (c) => { body += c; }); res.on("end", () => resolve(body));
  }).on("error", reject).end();
});
const until = async (ok: () => boolean) => { for (let i = 0; i < 100 && !ok(); i++) await new Promise((r) => setTimeout(r, 30)); };

test("the first start gets a certificate, keeps its key owner-only, and serves the app over HTTPS", async () => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-https-"));
  const asked: string[] = [], dns: Record<string, unknown>[] = [];
  const h = startHttps({ dataDir: dir, slug: "riva", port: 18443 + Math.floor(Math.random() * 1000), log: () => undefined,
    handler: (_req, res) => res.end("the staff app"), upgrade: () => undefined, address: () => "192.168.1.20",
    dns: async (b) => { dns.push(b); return {}; }, obtain: async (n) => { asked.push(n); return selfSigned(90); } });
  await until(() => h.ready());
  assert.deepEqual(asked, ["riva.local.fasolya.com"], "one certificate, for its own name");
  assert.equal(statSync(join(dir, "tls", "key.pem")).mode & 0o777, 0o600, "the key is the PC's alone");
  assert.deepEqual(dns, [{ action: "address", ip: "192.168.1.20" }], "its name points to its address on the shop's network");
  await h.stop();
});

test("renewed with fewer than 30 days left; kept with more", async () => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-https-"));
  const old = selfSigned(10);
  execFileSync("mkdir", ["-p", join(dir, "tls")]);
  writeFileSync(join(dir, "tls", "key.pem"), old.key); writeFileSync(join(dir, "tls", "cert.pem"), old.cert);
  let obtained = 0;
  const port = 19443 + Math.floor(Math.random() * 1000);
  const h = startHttps({ dataDir: dir, slug: "riva", port, log: () => undefined, handler: (_q, r) => r.end("ok"), upgrade: () => undefined,
    address: () => null, dns: async () => ({}), obtain: async () => { obtained++; return selfSigned(90); } });
  await until(() => h.ready());
  assert.equal(obtained, 1, "10 days left: renewed");
  assert.ok(daysLeft(readFileSync(join(dir, "tls", "cert.pem"), "utf8")) > 80, "the new one is kept");
  assert.equal(await get(port), "ok", "served over HTTPS");
  await h.stop();
  const again = startHttps({ dataDir: dir, slug: "riva", port, log: () => undefined, handler: (_q, r) => r.end("ok"), upgrade: () => undefined,
    address: () => null, dns: async () => ({}), obtain: async () => { obtained++; return selfSigned(90); } });
  await until(() => again.ready());
  assert.equal(obtained, 1, "89 days left: kept, nothing asked");
  await again.stop();
});

test("the address is a private one, or none", () => {
  assert.equal(lanAddress({ lo: [{ address: "127.0.0.1", family: "IPv4", internal: true } as never], en0: [{ address: "192.168.1.20", family: "IPv4", internal: false } as never] }), "192.168.1.20");
  assert.equal(lanAddress({ en0: [{ address: "8.8.8.8", family: "IPv4", internal: false } as never] }), null, "never a public address");
});
