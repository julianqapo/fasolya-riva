// shop-pc/server/src/network/https.test.ts — the shop PC's secure address (https.ts) with a pretend Let's Encrypt (certificates made
// here with openssl): the first start gets a certificate, keeps it owner-only and serves the app over HTTPS; a certificate
// with fewer than 30 days left is renewed; one with more is kept; one it holds is served while renewals fail, and the
// developer is told once a day; one for another business's name is never served; the name is pointed to the PC's address once per change,
// and only to a private address; with no certificate yet it is asked for again soon, and a try that never ends is given up.
import { test } from "node:test";
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { request } from "node:https";
import { setTimeout as later } from "node:timers/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createServer as createTcp } from "node:net";
import { daysLeft, obtainCertificate, startHttps, type Pem } from "./https.ts";

function selfSigned(days: number, slug = "riva"): Pem {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-tls-"));
  execFileSync("openssl", ["req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256", "-nodes", "-days", String(days), "-subj", `/CN=${slug}.local.fasolya.com`,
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
  await until(() => h.ready() && daysLeft(readFileSync(join(dir, "tls", "cert.pem"), "utf8")) > 80);   // the old one is served meanwhile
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

test("a port another program holds at start: not ready, tried again, served once the port is free", async () => {
  const dir = mkdtempSync(join(tmpdir(), "fasolya-https-"));
  const port = 20443 + Math.floor(Math.random() * 1000);
  const other = createTcp();
  await new Promise<void>((r) => other.listen(port, r));
  const said: string[] = [];
  const h = startHttps({ dataDir: dir, slug: "riva", port, log: (m) => said.push(m), handler: (_q, r) => r.end("ok"), upgrade: () => undefined,
    address: () => null, dns: async () => ({}), obtain: async () => selfSigned(90), portRetryMs: 100 });
  await until(() => said.some((m) => m.includes("used by another program")));
  await new Promise((r) => setTimeout(r, 300));
  assert.equal(h.ready(), false, "not ready while the port is taken");
  assert.ok(said.filter((m) => m.includes("used by another program")).length >= 2, "tried again, saying why");
  await new Promise<void>((r) => other.close(() => r()));
  await until(() => h.ready());
  assert.equal(h.ready(), true, "the port is free: it listens by itself");
  assert.equal(await get(port), "ok", "served over HTTPS");
  await h.stop();
});


/** A PC folder that already holds this certificate, and the secure address started on it while every renewal fails. */
function failing(held: Pem | null, more: Partial<Parameters<typeof startHttps>[0]> = {}, dir = mkdtempSync(join(tmpdir(), "fasolya-https-"))) {
  if (held) {
    execFileSync("mkdir", ["-p", join(dir, "tls")]);
    writeFileSync(join(dir, "tls", "key.pem"), held.key); writeFileSync(join(dir, "tls", "cert.pem"), held.cert);
  }
  const port = 21443 + Math.floor(Math.random() * 1000), warned: (number | null)[] = [];
  let tries = 0;
  const h = startHttps({ dataDir: dir, slug: "riva", port, log: () => undefined, handler: (_q, r) => r.end("ok"), upgrade: () => undefined,
    address: () => null, dns: async () => ({}), obtain: async () => { tries++; throw new Error("the DNS record was refused"); },
    warn: async (d) => { warned.push(d); }, retryMs: 50, ...more });
  return { h, port, dir, warned, tries: () => tries };
}

test("restarted while renewals fail: the certificate it holds is served at once, and renewing goes on", async () => {
  const x = failing(selfSigned(25));
  await until(() => x.h.ready() && x.tries() >= 3);
  assert.equal(x.h.ready(), true, "before: nothing was served until a new certificate came");
  assert.equal(await get(x.port), "ok", "tablets open the app");
  assert.deepEqual(x.warned, [], "25 days left: there is still time, nobody is told");
  await x.h.stop();
});

// before, only "can it be loaded" was checked: a PC another business took over served the first one's certificate for months
test("the certificate it holds is another business's: never served, a new one is got for its own name and kept", async () => {
  const x = failing(selfSigned(80, "adam"));
  await until(() => x.warned.length > 0);
  assert.deepEqual([x.h.ready(), x.warned], [false, [null]], "no new one yet: nothing is served, and the developer is told");
  await x.h.stop();
  const asked: string[] = [];
  const y = failing(selfSigned(80, "adam"), { obtain: async (n) => { asked.push(n); return selfSigned(90); } });
  await until(() => y.h.ready());
  assert.deepEqual(asked, ["riva.local.fasolya.com"], "once, for its own name");
  assert.equal(await get(y.port), "ok");
  await y.h.stop();
  const z = failing(null, {}, y.dir);
  await until(() => z.h.ready());
  assert.equal(z.tries(), 0, "after a restart its own certificate is served, nothing asked");
  await z.h.stop();
});

test("a failed renewal, then one that works: the new certificate is served without a restart", async () => {
  let ok = false;
  const x = failing(selfSigned(10), { obtain: async () => { if (!ok) throw new Error("no"); return selfSigned(90); } });
  await until(() => x.h.ready() && x.warned.length > 0);
  ok = true;
  const days = () => daysLeft(readFileSync(join(x.dir, "tls", "cert.pem"), "utf8"));
  await until(() => days() > 80);
  assert.ok(days() > 80);
  assert.equal(await get(x.port), "ok");
  await x.h.stop();
});

test("fewer than 20 days left: told once a day, also across a restart; one that could not be saved is told again", async () => {
  let now = Date.now(), refuse = true;
  const said: number[] = [];
  const warn = async (d: number | null) => { if (refuse) { refuse = false; throw new Error("the database is restarting"); } said.push(d!); };
  const x = failing(selfSigned(15), { warn, now: () => now });
  await until(() => x.tries() >= 5);
  assert.equal(said.length, 1, "the refused one was tried again, then once only");
  assert.ok(said[0] >= 13 && said[0] <= 15);
  await x.h.stop();
  const again = failing(null, { warn, now: () => now }, x.dir);
  await until(() => again.tries() >= 3);
  assert.equal(said.length, 1, "a restart the same day says nothing new");
  now += 25 * 3_600_000;
  await until(() => said.length === 2);
  assert.equal(said.length, 2, "the next day, again");
  await again.h.stop();
});

test("no certificate at all, or one half saved (a crash between the key and the certificate): not served, told, tried again", async () => {
  const none = failing(null);
  await until(() => none.warned.length > 0);
  assert.deepEqual([none.warned, none.h.ready()], [[null], false]);
  await none.h.stop();
  const half = failing({ key: selfSigned(90).key, cert: selfSigned(90).cert });
  await until(() => half.warned.length > 0);
  assert.deepEqual([half.warned, half.h.ready()], [[null], false], "a key of another certificate is never served");
  await half.h.stop();
});

// before: the next try came an hour later, also with no certificate at all, so a new PC could not be opened for that hour
test("no certificate yet: asked for again soon, in 15 minutes, not in an hour; one that holds one waits the hour", async (t) => {
  const waits: number[] = [], real = globalThis.setTimeout;
  t.mock.method(globalThis, "setTimeout", ((f: () => void, ms?: number, ...a: unknown[]) => { if (ms! >= 60_000) waits.push(ms! / 60_000); return real(f, ms, ...a); }) as never);
  const refused = async () => { throw Object.assign(new Error("connect ECONNREFUSED"), { port: 443 }); };   // as the system says it: not our own port
  const none = failing(null, { retryMs: undefined, obtain: refused });
  await until(() => waits.includes(15));
  assert.deepEqual(waits, [10, 15], "the try may take 10 minutes; the next one comes 15 minutes after it");
  await none.h.stop();
  waits.length = 0;
  const held = failing(selfSigned(25), { retryMs: undefined });
  await until(() => waits.includes(60));
  assert.deepEqual(waits, [10, 60]);
  await held.h.stop();
});

test("the internet drops for a moment while a new PC asks: the next try gets its certificate", async () => {
  let tries = 0;
  const x = failing(null, { retryMs: undefined, noneRetryMs: 50, obtain: async () => { if (++tries < 3) throw new Error("no internet"); return selfSigned(90); } });
  await until(() => x.h.ready());
  assert.equal(await get(x.port), "ok", "tablets open the app");
  await later(200);
  assert.equal(tries, 3, "and then nothing more is asked");
  await x.h.stop();
});

// before: nothing was tried again until someone restarted the PC
test("a try that never ends is given up and tried again", async () => {
  let tries = 0;
  const x = failing(null, { noneRetryMs: 30, limitMs: 60, obtain: () => ++tries < 3 ? new Promise<Pem>(() => undefined) : Promise.resolve(selfSigned(90)) });
  await until(() => x.h.ready());
  assert.deepEqual([x.h.ready(), tries], [true, 3]);
  assert.equal(await get(x.port), "ok");
  await x.h.stop();
});

test("the certificate library itself gives up a request after a minute (it waits for good by default)", async () => {
  const acme = (await import("acme-client")).default;
  await assert.rejects(obtainCertificate("riva.local.fasolya.com", { dns: async () => ({}), accountKey: "not a key" }));   // stops before it asks anyone
  assert.equal(acme.axios.defaults.timeout, 60_000);
});
