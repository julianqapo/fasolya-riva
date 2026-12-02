// shop-pc/server/src/https.ts — the shop PC's secure address (CLAUDE.md section 2, Local address and HTTPS, steps 1-4):
//   1. its name is <organization_slug>.local.fasolya.com;
//   2. it gets a real certificate for that name from Let's Encrypt, proving it owns the name with a DNS record (DNS-01) that
//      the cloud writes for it (cloud/functions/shop-pc-dns, with this PC's device token: only its own name); the private
//      key is made here and never leaves this PC;
//   3. it renews the certificate by itself 30 days before it ends (certificates last 90), asking once a day; internet is
//      needed only then;
//   4. on start, and whenever its address on the shop's network changes (looked at every 5 minutes), it asks the cloud to
//      point its name to that address.
// It serves the same app and answers on HTTPS (FASOLYA_HTTPS_PORT, 443 by default), which browsers require to install the
// app, show notifications and work offline. The plain http port stays for the setup page on this PC (localhost).
// Why a real certificate: a self-made one shows "Not secure" on every tablet until someone installs it by hand.
import { createServer as createHttpsServer, type Server } from "node:https";
import type { IncomingMessage, ServerResponse } from "node:http";
import type { Duplex } from "node:stream";
import { X509Certificate } from "node:crypto";
import { mkdirSync, readFileSync, renameSync, writeFileSync } from "node:fs";
import { networkInterfaces } from "node:os";
import { join } from "node:path";

const DAY = 86_400_000;
/** The certificate and its key, as PEM text. */
export type Pem = { key: string; cert: string };

/** Days left before the certificate ends; 0 when it cannot be read. */
export function daysLeft(certPem: string, now = Date.now()): number {
  try { return Math.floor((new Date(new X509Certificate(certPem).validTo).getTime() - now) / DAY); } catch { return 0; }
}

/** The PC's address on the shop's network: its first private IPv4 address (the one its name points to). */
export function lanAddress(list = networkInterfaces()): string | null {
  for (const addrs of Object.values(list)) for (const a of addrs ?? []) {
    if (a.family !== "IPv4" || a.internal) continue;
    const p = a.address.split(".").map(Number);
    if (p[0] === 10 || (p[0] === 172 && p[1] >= 16 && p[1] <= 31) || (p[0] === 192 && p[1] === 168)) return a.address;
  }
  return null;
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
  obtain?: (name: string) => Promise<Pem>; staging?: boolean; log?: (m: string) => void; now?: () => number; address?: () => string | null;
  portRetryMs?: number }) {
  const say = opts.log ?? ((m: string) => console.log(`https: ${m}`));
  const name = `${opts.slug}.local.fasolya.com`;
  const dir = join(opts.dataDir, "tls");
  mkdirSync(dir, { recursive: true, mode: 0o700 });
  const file = (f: string) => join(dir, f);
  const read = (f: string) => { try { return readFileSync(file(f), "utf8"); } catch { return null; } };
  // written whole then renamed, owner-only: the key never sits half-written, and other users of the PC cannot read it
  const write = (f: string, text: string) => { writeFileSync(file(`${f}.new`), text, { mode: 0o600 }); renameSync(file(`${f}.new`), file(f)); };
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

  /** The certificate: kept, or a new one when it has fewer than 30 days left (or none yet); then served. */
  async function ensure() {
    let pem: Pem | null = read("cert.pem") && read("key.pem") ? { cert: read("cert.pem")!, key: read("key.pem")! } : null;
    if (!pem || daysLeft(pem.cert, opts.now?.()) < 30) {
      say(pem ? `renewing the certificate for ${name}` : `getting a certificate for ${name}`);
      pem = await obtain(name);
      write("key.pem", pem.key);
      write("cert.pem", pem.cert);
    }
    if (stopped) return;
    if (server) server.setSecureContext({ key: pem.key, cert: pem.cert });
    else {
      // kept only once it listens. Why: a server kept after a failed listen was never tried again. Example: at start
      // another program held port 443 for ten minutes; the tablets found no shop PC all day, until someone restarted it
      const s = createHttpsServer({ key: pem.key, cert: pem.cert }, opts.handler);
      s.on("upgrade", opts.upgrade);
      try { await new Promise<void>((resolve, reject) => { s.once("error", reject); s.listen(opts.port, () => resolve()); }); }
      catch (e) {
        s.close();
        throw Object.assign(new Error(`port ${opts.port} is used by another program, or this PC may not use it (${(e as { code?: string }).code ?? (e as Error).message})`),
          { port: true });
      }
      if (stopped) { s.close(); return; }
      server = s;
      say(`serving https://${name}${opts.port === 443 ? "" : `:${opts.port}`}`);
    }
  }

  /** The name points to this PC's address on the shop's network, told to the cloud only when it changed. */
  async function point() {
    const ip = (opts.address ?? lanAddress)();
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
  timers.push(setInterval(tryPoint, 5 * 60_000), setInterval(tryEnsure, 60 * 60_000));
  for (const t of timers) t.unref();
  return {
    name,
    /** Done once the first certificate is served and the port really listens (tests wait for it). */
    ready: () => server !== null,
    async stop() { stopped = true; for (const t of timers) { clearInterval(t); clearTimeout(t); } await new Promise<void>((r) => (server ? server.close(() => r()) : r())); },
  };
}
export type Https = ReturnType<typeof startHttps>;
