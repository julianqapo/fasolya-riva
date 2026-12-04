// shop-pc/server/src/https.ts — the shop PC's secure address (CLAUDE.md section 2, Local address and HTTPS, steps 1-4):
//   1. its name is <organization_slug>.local.fasolya.com;
//   2. it gets a real certificate for that name from Let's Encrypt, proving it owns the name with a DNS record (DNS-01) that
//      the cloud writes for it (cloud/functions/shop-pc-dns, with this PC's device token: only its own name); the private
//      key is made here and never leaves this PC;
//   3. it renews the certificate by itself 30 days before it ends (certificates last 90), trying every hour; internet is
//      needed only then. The certificate it holds is served first, whatever happens to the renewal (never one for another name), and a renewal still
//      failing with fewer than 20 days left is told to the developer once a day (warn);
//   4. on start, and whenever its address on the shop's network changes (looked at every 5 minutes), it asks the cloud to
//      point its name to that address.
// It serves the same app and answers on HTTPS (FASOLYA_HTTPS_PORT, 443 by default), which browsers require to install the
// app, show notifications and work offline. The plain http port stays for the setup page on this PC, and only there
// (127.0.0.1, port.ts).
// Why a real certificate: a self-made one shows "Not secure" on every tablet until someone installs it by hand.
import { createServer as createHttpsServer, type Server } from "node:https";
import { createSecureContext } from "node:tls";
import type { IncomingMessage, ServerResponse } from "node:http";
import type { Duplex } from "node:stream";
import { X509Certificate } from "node:crypto";
import { mkdirSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { dropRequest, dropSocket, guarded } from "./guard.ts";

const DAY = 86_400_000;
const RENEW_DAYS = 30, WARN_DAYS = 20;
/** The certificate and its key, as PEM text. */
export type Pem = { key: string; cert: string };

/** Days left before the certificate ends; 0 when it cannot be read. */
export function daysLeft(certPem: string, now = Date.now()): number {
  try { return Math.floor((new Date(new X509Certificate(certPem).validTo).getTime() - now) / DAY); } catch { return 0; }
}

/** True when the certificate is for this name, and it and the key can be served together (a crash between saving the two leaves a
 *  pair that cannot). Why the name: a PC that another business took over still holds the first one's certificate, and every
 *  tablet would refuse it. */
function usable(pem: Pem, name: string): boolean {
  try { createSecureContext(pem); return !!new X509Certificate(pem.cert).checkHost(name); } catch { return false; }
}

/** Let's Encrypt, DNS-01, through the cloud's DNS function. The account and the certificate's keys are made here. */
export async function obtainCertificate(name: string, opts: { dns: (body: Record<string, unknown>) => Promise<unknown>; accountKey: string;
  staging?: boolean; wait?: (ms: number) => Promise<void> }): Promise<Pem> {
  const acme = (await import("acme-client")).default;
  const client = new acme.Client({ directoryUrl: opts.staging ? acme.directory.letsencrypt.staging : acme.directory.letsencrypt.production,
    accountKey: opts.accountKey });
  const [key, csr] = await acme.crypto.createCsr({ commonName: name });
  const wait = opts.wait ?? ((ms: number) => new Promise<void>((r) => setTimeout(r, ms)));
  const cert = await client.auto({ csr, email: "support@fasolya.com", termsOfServiceAgreed: true, challengePriority: ["dns-01"],
    // the record is public in a few seconds at Cloudflare; Let's Encrypt is asked only after 30 seconds
    challengeCreateFn: async (_a, _c, value) => { await opts.dns({ action: "challenge", value }); await wait(30_000); },
    challengeRemoveFn: async (_a, _c, value) => { await opts.dns({ action: "challenge_done", value }); },
    skipChallengeVerification: true });
  return { key: key.toString(), cert };
}

export function startHttps(opts: { dataDir: string; slug: string; port: number; handler: (req: IncomingMessage, res: ServerResponse) => void;
  upgrade: (req: IncomingMessage, socket: Duplex, head: Buffer) => void; dns: (body: Record<string, unknown>) => Promise<unknown>;
  obtain?: (name: string) => Promise<Pem>; staging?: boolean; log?: (m: string) => void; now?: () => number; address: () => string | null;
  portRetryMs?: number; retryMs?: number;
  /** Told at most once a day while a renewal fails with fewer than 20 days left (days: null = no certificate at all). */
  warn?: (days: number | null, reason: string) => Promise<unknown> }) {
  const say = opts.log ?? ((m: string) => console.log(`https: ${m}`));
  const name = `${opts.slug}.local.fasolya.com`;
  const dir = join(opts.dataDir, "tls");
  mkdirSync(dir, { recursive: true, mode: 0o700 });
  const file = (f: string) => join(dir, f);
  const read = (f: string) => { try { return readFileSync(file(f), "utf8"); } catch { return null; } };
  // written whole, forced to the disk, then renamed, owner-only: the key never sits half-written, also after a power cut, and other users of the PC cannot read it
  const write = (f: string, text: string) => { writeFileSync(file(`${f}.new`), text, { mode: 0o600, flush: true }); renameSync(file(`${f}.new`), file(f)); };
  // server: set only once it really listens; busy: one attempt at a time (the hourly one and a port retry never overlap)
  let server: Server | null = null, stopped = false, lastAddress: string | null = null, busy = false;
  const timers: NodeJS.Timeout[] = [];

  async function accountKey(): Promise<string> {
    const had = read("account.pem");
    if (had) return had;
    const acme = (await import("acme-client")).default;
    const made = (await acme.crypto.createPrivateKey()).toString();
    write("account.pem", made);
    return made;
  }
  const obtain = opts.obtain ?? (async (n: string) => obtainCertificate(n, { dns: opts.dns, accountKey: await accountKey(), staging: opts.staging }));

  /** The certificate this PC holds is served first; then a new one is got when it has fewer than 30 days left (or there is
   *  none yet). Why first: renewing came first before, so a PC restarted while renewals failed served nothing at all.
   *  Example: 25 days left and a fault on our side; an update restarts the PC, and no tablet opens. */
  async function ensure() {
    const cert = read("cert.pem"), key = read("key.pem");
    const held: Pem | null = cert && key && usable({ cert, key }, name) ? { cert, key } : null;
    if (held && !server) await serve(held);
    const days = held ? daysLeft(held.cert, opts.now?.()) : null;
    if (stopped || (days !== null && days >= RENEW_DAYS)) return;
    say(held ? `renewing the certificate for ${name}` : `getting a certificate for ${name}`);
    let pem: Pem;
    try { pem = await obtain(name); } catch (e) {
      if (days === null || days < WARN_DAYS) await warnDaily(days, (e as Error).message);
      throw e;
    }
    write("key.pem", pem.key);
    write("cert.pem", pem.cert);
    await serve(pem);
  }

  /** Once a day, also across restarts; a warning that could not be saved is tried again at the next hour. */
  async function warnDaily(days: number | null, reason: string) {
    const now = opts.now?.() ?? Date.now();
    if (!opts.warn || now - Number(read("warned") ?? 0) < DAY) return;
    try { await opts.warn(days, reason); write("warned", String(now)); } catch (e) { say(`could not warn: ${(e as Error).message}`); }
  }

  async function serve(pem: Pem) {
    if (stopped) return;
    if (server) server.setSecureContext({ key: pem.key, cert: pem.cert });
    else {
      // kept only once it listens. Why: a server kept after a failed listen was never tried again. Example: at start
      // another program held port 443 for ten minutes; the tablets found no shop PC all day, until someone restarted it
      const s = createHttpsServer({ key: pem.key, cert: pem.cert }, guarded("a request", opts.handler, dropRequest));
      s.on("upgrade", guarded("a live connection", opts.upgrade, dropSocket));
      try { await new Promise<void>((resolve, reject) => { s.once("error", reject); s.listen(opts.port, () => resolve()); }); }
      catch (e) {
        s.close();
        throw Object.assign(new Error(`port ${opts.port} is used by another program, or this PC may not use it (${(e as { code?: string }).code ?? (e as Error).message})`),
          { port: true });
      }
      if (stopped) { s.close(); return; }
      s.on("error", (e) => say(`port ${opts.port}: ${e.message}`));   // open already: only one connection failed
      server = s;
      say(`serving https://${name}${opts.port === 443 ? "" : `:${opts.port}`}`);
    }
  }

  /** The name points to this PC's address on the shop's network, told to the cloud only when it changed. */
  async function point() {
    const ip = opts.address();   // the card tablets reach it on (network.ts)
    if (!ip || ip === lastAddress) return;
    await opts.dns({ action: "address", ip });
    lastAddress = ip;
    say(`${name} → ${ip}`);
  }

  /** A port that cannot be opened is tried again every minute (another program usually lets it go soon); a certificate
   *  that cannot be had yet, at the next hour. */
  const tryEnsure = () => {
    if (busy || stopped) return;
    busy = true;
    void ensure().catch((e) => {
      if ((e as { port?: boolean }).port) {
        say(`${(e as Error).message}; tried again in a minute`);
        const t = setTimeout(tryEnsure, opts.portRetryMs ?? 60_000);
        t.unref(); timers.push(t);
      } else say(`certificate waits (tried again in an hour): ${(e as Error).message}`);
    }).finally(() => { busy = false; });
  };
  const tryPoint = () => void point().catch((e) => say(`address waits: ${(e as Error).message}`));
  tryPoint(); tryEnsure();
  timers.push(setInterval(tryPoint, 5 * 60_000), setInterval(tryEnsure, opts.retryMs ?? 60 * 60_000));
  for (const t of timers) t.unref();
  return {
    name,
    /** Done once the first certificate is served and the port really listens (tests wait for it). */
    ready: () => server !== null,
    /** Points the name again now (a staff member chose another network card): not at the next 5 minutes. */
    point: tryPoint,
    async stop() { stopped = true; for (const t of timers) { clearInterval(t); clearTimeout(t); } await new Promise<void>((r) => (server ? server.close(() => r()) : r())); },
  };
}
export type Https = ReturnType<typeof startHttps>;
