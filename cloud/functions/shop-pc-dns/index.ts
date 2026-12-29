// cloud/functions/shop-pc-dns/index.ts — the shop PC's DNS records (CLAUDE.md section 2, Local address and HTTPS, steps 2
// and 4): with its device token, the business's active shop PC points <slug>.local.fasolya.com to its address on the shop's
// network, and adds and removes the one-time record Let's Encrypt asks for. The caller's own login is checked by the
// database (server_dns_name, called with that login), which answers its business's link name; the records are written only
// for that name (dns.ts). The Cloudflare token lives only here (secrets CLOUDFLARE_DNS_TOKEN, CLOUDFLARE_ZONE_ID); no PC,
// app or browser ever holds it.
import { readText } from "../customer-api/api.ts";
import { apply, readAction } from "./dns.ts";

const URL_ = Deno.env.get("SUPABASE_URL")!;
const ANON = Deno.env.get("SUPABASE_ANON_KEY")!;
const CF = { token: Deno.env.get("CLOUDFLARE_DNS_TOKEN") ?? "", zone: Deno.env.get("CLOUDFLARE_ZONE_ID") ?? "" };

Deno.serve(async (req) => {
  const reply = (status: number, body: object) =>
    new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json", "Cache-Control": "no-store" } });
  if (req.method !== "POST") return reply(405, { code: "INVALID_VALUE" });
  if (!CF.token || !CF.zone) return reply(503, { code: "DNS_UNAVAILABLE" });   // the token was not set up: nothing is written
  // an address or a 43-letter value: read only up to 4 KB, also when the request names no size (customer-api/api.ts: readText)
  const text = await readText(req.body, 4096).catch(() => "");
  if (text === null) return reply(413, { code: "INVALID_VALUE" });
  let body: unknown = null;
  try { body = JSON.parse(text); } catch { /* not JSON: refused just below */ }
  const action = readAction(body);
  if (!action) return reply(400, { code: "INVALID_VALUE" });
  const authorization = req.headers.get("authorization");
  if (!authorization) return reply(401, { code: "LOGIN_AGAIN" });
  // the caller's own login, checked by the database: only the business's active shop PC gets its name
  let who: Response;
  try {
    who = await fetch(`${URL_}/rest/v1/rpc/server_dns_name`, { method: "POST", signal: AbortSignal.timeout(10_000),
      headers: { apikey: ANON, authorization, "content-type": "application/json" }, body: "{}" });
  } catch (e) {
    console.error("shop-pc-dns: server_dns_name failed", e instanceof Error ? e.message : e);
    return reply(502, { code: "DNS_FAILED" });
  }
  if (!who.ok) {
    let errBody: { details?: string; code?: string } | null = null;
    try { errBody = await who.json() as { details?: string; code?: string }; } catch { /* not JSON */ }
    let code: string | null = null;
    try { code = (JSON.parse(errBody?.details ?? "{}") as { code?: string }).code ?? null; } catch { /* not JSON */ }
    if (!code) {
      if (who.status === 401 || errBody?.code === "PGRST301" || errBody?.code === "PGRST303") code = "LOGIN_AGAIN";
      else if (errBody?.code === "57014" || who.status === 504) code = "TIMEOUT";
      else if (who.status >= 500) code = "UNKNOWN";
      else code = "NO_PERMISSION";
    }
    // DNS_LIMIT: this PC asked 60 times within an hour (DNS CALL LIMIT RULE); it tries again by itself later
    return reply(code === "DNS_LIMIT" ? 429 : who.status === 401 ? 401 : who.status >= 500 ? 502 : 403, { code });
  }
  const { slug } = await who.json() as { slug: string };
  try {
    await apply(action, slug, CF);
    return reply(200, { ok: true });
  } catch (e) {
    console.error("shop-pc-dns: apply failed", e instanceof Error ? e.message : e);
    return reply(502, { code: "DNS_FAILED" });
  }
});
