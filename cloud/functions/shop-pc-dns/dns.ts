// cloud/functions/shop-pc-dns/dns.ts — the rules of the shop PC's DNS records (CLAUDE.md section 2, Local address and
// HTTPS), on their own so they are tested without the cloud (dns.test.ts). Only for the caller's own business's name
// (server_dns_name), and only two records:
//   - <slug>.local.fasolya.com → the PC's address on the shop's network (A record, DNS only, 60 seconds), a private address
//     only: a shop PC is never reached from the internet;
//   - _acme-challenge.<slug>.local.fasolya.com → the one-time value Let's Encrypt asks for (TXT), removed once used.
// Never more than one of each per shop: a new value takes the place of the old one, and any other record at that name is
// removed (2026-12-22). Why: fasolya.com holds a limited number of records at Cloudflare (200 on its free plan), and each
// challenge added one more. Example: a shop PC, or someone who signed up and approved their own, asks 200 times; the domain
// is full, and no shop can get its certificate, so no tablet opens the app there.
// Cloudflare holds fasolya.com's records (owner, 2026-11-26); its token, limited to that zone's records, lives only in this
// function (secret CLOUDFLARE_DNS_TOKEN, with CLOUDFLARE_ZONE_ID).

export type DnsAction = { action: "address"; ip: string } | { action: "challenge" | "challenge_done"; value: string };

/** A private IPv4 address (10/8, 172.16/12, 192.168/16), the only kind a shop PC's name may point to. */
export function privateAddress(ip: unknown): ip is string {
  if (typeof ip !== "string") return false;
  const m = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/.exec(ip);
  if (!m) return false;
  const p = m.slice(1).map(Number);
  if (p.some((x) => x > 255)) return false;
  return p[0] === 10 || (p[0] === 172 && p[1] >= 16 && p[1] <= 31) || (p[0] === 192 && p[1] === 168);
}

/** The request, read strictly; null for anything else. A challenge value is the 43-character base64url Let's Encrypt gives. */
export function readAction(body: unknown): DnsAction | null {
  const b = (body && typeof body === "object" ? body : {}) as Record<string, unknown>;
  if (b.action === "address") return privateAddress(b.ip) ? { action: "address", ip: b.ip } : null;
  if ((b.action === "challenge" || b.action === "challenge_done") && typeof b.value === "string" && /^[A-Za-z0-9_-]{43}$/.test(b.value)) {
    return { action: b.action, value: b.value };
  }
  return null;
}

/** The record names for a link name (the SLUG RULE's format, checked again: it becomes part of a DNS name). */
export function names(slug: string): { host: string; challenge: string } | null {
  if (!/^[a-z0-9-]{3,40}$/.test(slug)) return null;
  return { host: `${slug}.local.fasolya.com`, challenge: `_acme-challenge.${slug}.local.fasolya.com` };
}

type Record_ = { id: string; type: string; name: string; content: string };

/** Applies the action at Cloudflare: the shop's one A record or its one TXT record set (made or changed), or that TXT removed. */
export async function apply(a: DnsAction, slug: string, cf: { token: string; zone: string }, doFetch: typeof fetch = fetch): Promise<void> {
  const n = names(slug);
  if (!n) throw new Error("not a link name");
  const base = `https://api.cloudflare.com/client/v4/zones/${encodeURIComponent(cf.zone)}/dns_records`;
  const call = async (path: string, init: RequestInit = {}) => {
    const r = await doFetch(base + path, { ...init, signal: init.signal ?? AbortSignal.timeout(10_000),
      headers: { authorization: `Bearer ${cf.token}`, "content-type": "application/json" } });
    if (r.status === 404 && init.method === "DELETE") return null;   // gone already (a call at the same moment removed it): what we want
    const out = await r.json() as { success?: boolean; result?: unknown };
    if (!r.ok || !out.success) throw new Error(`Cloudflare answered ${r.status}`);
    return out.result;
  };
  // per_page: Cloudflare lists 100 unless asked for more, and what is not listed is never removed
  const find = async (type: string, name: string) =>
    (await call(`?type=${type}&name=${encodeURIComponent(name)}&per_page=5000`)) as Record_[];
  /** The one record of this kind at this name: changed in place, or made when there is none; any other one there is removed.
   *  Calls at the same moment each find none and each make one, so what was made is looked at again; all of them keep the same one
   *  (the lowest id). Why not each its own: two calls would remove each other's, and a shop PC whose name points nowhere is
   *  found by no tablet. */
  const setOne = async (record: { type: "A" | "TXT"; name: string; content: string; ttl: number; proxied?: boolean }) => {
    const body = JSON.stringify(record);
    let there = await find(record.type, record.name), made: string | null = null;
    if (!there.length) {
      made = (await call("", { method: "POST", body }) as Record_).id;
      there = await find(record.type, record.name);
    }
    const [keep, ...extra] = there.sort((x, y) => (x.id < y.id ? -1 : 1));
    if (keep && keep.id !== made) await call(`/${keep.id}`, { method: "PUT", body });
    for (const x of extra) await call(`/${x.id}`, { method: "DELETE" });
  };
  if (a.action === "address") {
    await setOne({ type: "A", name: n.host, content: a.ip, ttl: 60, proxied: false });
  } else if (a.action === "challenge") {
    await setOne({ type: "TXT", name: n.challenge, content: `"${a.value}"`, ttl: 60 });
  } else {
    for (const r of await find("TXT", n.challenge)) if (r.content.replace(/"/g, "") === a.value) await call(`/${r.id}`, { method: "DELETE" });
  }
}
