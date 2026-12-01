// shop-pc/server/src/proxy.ts — cloud mode with a shop PC (CLAUDE.md section 2, Who talks to what: staff at the business
// open <slug>.local.fasolya.com, which passes everything on to the cloud; Local server jobs: "forwards to Supabase"). The
// staff app's database reads and function calls, the owner's email login, photos and the staff login go to the cloud as
// they came, with the cloud's publishable key in place of the app's "shop-pc"; the cloud checks every login and right
// itself (RLS, the functions' own checks), so the PC decides nothing about them. Only the staff login is narrowed: this PC
// serves one business, so another link name gets the answer of a wrong password.
// Why pass through instead of a copy: a cloud-mode business has no local database copy; the PC is there only to print and to
// give the tablets one address on the shop's network.
import type { IncomingMessage, ServerResponse } from "node:http";

const PASSED = /^\/(rest|auth|storage|functions)\/v1\//;
const REQUEST_HEADERS = ["authorization", "content-type", "accept", "prefer", "range", "range-unit", "accept-profile", "content-profile",
  "x-client-info", "x-upsert", "cache-control"];
const RESPONSE_HEADERS = ["content-type", "content-range", "cache-control", "etag", "last-modified", "preference-applied", "location"];
const MAX_BODY = 20 * 1024 * 1024;   // a product photo is the largest thing sent

/** Whether the path is one the PC passes on in cloud mode. */
export const passedOn = (path: string) => PASSED.test(path);

function readAll(req: IncomingMessage): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    const parts: Buffer[] = [];
    let size = 0;
    req.on("data", (c: Buffer) => { size += c.length; if (size > MAX_BODY) { reject(new Error("too large")); req.destroy(); } else parts.push(c); });
    req.on("end", () => resolve(Buffer.concat(parts)));
    req.on("error", reject);
  });
}

export async function passOn(req: IncomingMessage, res: ServerResponse, opts: { cloudUrl: string; cloudKey: string; slug: string | null;
  fetch?: typeof fetch }) {
  const url = new URL(req.url ?? "/", "http://shop-pc");
  const headers: Record<string, string> = { apikey: opts.cloudKey };
  for (const h of REQUEST_HEADERS) { const v = req.headers[h]; if (typeof v === "string") headers[h] = v; }
  // the app on this PC holds no cloud key: an anonymous call carries the publishable key, as the app does on the cloud
  if (!headers.authorization || headers.authorization === "Bearer shop-pc") headers.authorization = `Bearer ${opts.cloudKey}`;
  let body: Buffer | undefined;
  if (req.method !== "GET" && req.method !== "HEAD") {
    try { body = await readAll(req); } catch { res.writeHead(413, { "content-type": "application/json" }).end(JSON.stringify({ code: "INVALID_VALUE" })); return; }
    // one business per PC: the staff login of another link name is a wrong login here (LOGIN TRY LIMIT RULE)
    if (url.pathname === "/functions/v1/staff-login" && opts.slug) {
      let given: unknown = null;
      try { given = (JSON.parse(body.toString("utf8") || "{}") as { slug?: unknown }).slug; } catch { /* the cloud answers it */ }
      if (typeof given === "string" && given.trim().toLowerCase() !== opts.slug) {
        res.writeHead(401, { "content-type": "application/json" }).end(JSON.stringify({ code: "WRONG_LOGIN", retry_after: null }));
        return;
      }
    }
  }
  let r: Response;
  try {
    r = await (opts.fetch ?? fetch)(`${opts.cloudUrl.replace(/\/+$/, "")}${url.pathname}${url.search}`,
      { method: req.method, headers, body: body ? new Uint8Array(body) : undefined, signal: AbortSignal.timeout(30_000) });
  } catch {
    // the shop's internet is down: the app shows its "no connection" state, and may continue at the cloud address
    res.writeHead(502, { "content-type": "application/json" }).end(JSON.stringify({ code: "CLOUD_UNREACHABLE", message: "the cloud cannot be reached from the shop PC" }));
    return;
  }
  const out: Record<string, string> = {};
  for (const h of RESPONSE_HEADERS) { const v = r.headers.get(h); if (v) out[h] = v; }
  res.writeHead(r.status, out);
  res.end(Buffer.from(await r.arrayBuffer()));
}
