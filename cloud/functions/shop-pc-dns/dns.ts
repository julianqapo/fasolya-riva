// cloud/functions/shop-pc-dns/dns.ts — the rules of the shop PC's DNS records (CLAUDE.md section 2, Local address and
// HTTPS), on their own so they are tested without the cloud (dns.test.ts). Only for the caller's own business's name
// (server_dns_name), and only two records:
//   - <slug>.local.fasolya.com → the PC's address on the shop's network (A record, DNS only, 60 seconds), a private address
//     only: a shop PC is never reached from the internet;
//   - _acme-challenge.<slug>.local.fasolya.com → the one-time value Let's Encrypt asks for (TXT), removed once used.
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

/** Applies the action at Cloudflare: the A record set (created or changed), a TXT record added, or that TXT removed. */
export async function apply(a: DnsAction, slug: string, cf: { token: string; zone: string }, doFetch: typeof fetch = fetch): Promise<void> {
  const n = names(slug);
  if (!n) throw new Error("not a link name");
  const base = `https://api.cloudflare.com/client/v4/zones/${encodeURIComponent(cf.zone)}/dns_records`;
  const call = async (path: string, init: RequestInit = {}) => {
    const r = await doFetch(base + path, { ...init, headers: { authorization: `Bearer ${cf.token}`, "content-type": "application/json" } });
    const out = await r.json() as { success?: boolean; result?: unknown };
    if (!r.ok || !out.success) throw new Error(`Cloudflare answered ${r.status}`);
    return out.result;
  };
  const find = async (type: string, name: string) =>
    (await call(`?type=${type}&name=${encodeURIComponent(name)}`)) as Record_[];
  if (a.action === "address") {
    const [rec, ...extra] = await find("A", n.host);
    const body = JSON.stringify({ type: "A", name: n.host, content: a.ip, ttl: 60, proxied: false });
    if (rec) await call(`/${rec.id}`, { method: "PUT", body }); else await call("", { method: "POST", body });
    for (const x of extra) await call(`/${x.id}`, { method: "DELETE" });
  } else if (a.action === "challenge") {
    await call("", { method: "POST", body: JSON.stringify({ type: "TXT", name: n.challenge, content: `"${a.value}"`, ttl: 60 }) });
  } else {
    for (const r of await find("TXT", n.challenge)) if (r.content.replace(/"/g, "") === a.value) await call(`/${r.id}`, { method: "DELETE" });
  }
}
