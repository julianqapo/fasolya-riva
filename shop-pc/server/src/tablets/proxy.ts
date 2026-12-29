// shop-pc/server/src/tablets/proxy.ts — cloud mode with a shop PC (CLAUDE.md section 2, Who talks to what: staff at the business
// open <slug>.local.fasolya.com, which passes everything on to the cloud; Local server jobs: "forwards to Supabase"). The
// staff app's database reads and function calls, the owner's email login, photos and the staff login go to the cloud as
// they came, with the cloud's publishable key in place of the app's "shop-pc"; the cloud checks every login and right
// itself (RLS, the functions' own checks), so the PC decides nothing about them. Only the staff login is narrowed: this PC
// serves one business, so another link name gets the answer of a wrong password.
// What only the PC can do (its update, its network card) it answers itself, and asks the cloud who the owner is (ownerOnCloud).
// Why pass through instead of a copy: a cloud-mode business has no local database copy; the PC is there only to print and to
// give the tablets one address on the shop's network.
import type { IncomingMessage, ServerResponse } from "node:http";
import { Readable } from "node:stream";
import { pipeline } from "node:stream/promises";
import type { ReadableStream as WebStream } from "node:stream/web";
import { CloudError } from "../cloud/cloud.ts";
import { DRAIN } from "./guard.ts";
import type { Claims } from "./jwt.ts";

const PASSED = /^\/(rest|auth|storage|functions)\/v1\//;
const REQUEST_HEADERS = ["authorization", "content-type", "accept", "prefer", "range", "range-unit", "accept-profile", "content-profile",
  "x-client-info", "x-upsert", "cache-control"];
const RESPONSE_HEADERS = ["content-type", "content-range", "cache-control", "etag", "last-modified", "preference-applied", "location"];
const MAX_BODY = 2 * 1024 * 1024;   // a product photo (1 MB, photos.ts) with the form around it is the largest thing sent

/** Whether the path is one the PC passes on in cloud mode. */
export const passedOn = (path: string) => PASSED.test(path);

function readAll(req: IncomingMessage): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    const parts: Buffer[] = [];
    let size = 0;
    // over the limit: the rest is dropped, never kept, so the tablet gets its answer (cut off now, it would say "no connection");
    // but at most DRAIN more, then the connection is cut. Why: an upload that never ended kept the PC busy for 5 minutes
    req.on("data", (c: Buffer) => {
      size += c.length;
      if (size <= MAX_BODY) parts.push(c); else if (size - c.length <= MAX_BODY) reject(new Error("too large")); else if (size > MAX_BODY + DRAIN) req.destroy();
    });
    req.on("end", () => resolve(Buffer.concat(parts)));
    req.on("error", reject);
  });
}

/** How long the cloud may take to begin its answer, and then to send its next part. Why not 30 seconds for the whole: a slow
 *  line was cut while the answer still came. Example: on a café's weak mobile internet a 1 MB dish photo takes 35 seconds; it
 *  was cut at 30 every time and never showed. Nothing arriving for a minute is no internet. */
const ANSWER_MS = 30_000, QUIET_MS = 60_000;
/** The slowest line an upload is still waited for, in bytes a millisecond (16 KB a second): the wait for the answer's start grows
 *  by the time the body takes to go out at that speed. Why: that wait also holds the upload itself. Example: on the same weak
 *  line a new 1 MB dish photo took 35 seconds to go up; it was cut at 30 every time, and the tablet said "no connection".
 *  shortcut: a speed assumed, not measured, since fetch does not say how far a body got; measure it if uploads grow. */
const SLOWEST_BYTES_PER_MS = 16;

export async function passOn(req: IncomingMessage, res: ServerResponse, opts: { cloudUrl: string; cloudKey: string; slug: string | null;
  fetch?: typeof fetch; answerMs?: number; quietMs?: number; slowestBytesPerMs?: number }) {
  const url = new URL(req.url ?? "/", "http://shop-pc");
  const headers: Record<string, string> = { apikey: opts.cloudKey };
  for (const h of REQUEST_HEADERS) { const v = req.headers[h]; if (typeof v === "string") headers[h] = v; }
  // the app on this PC holds no cloud key: an anonymous call carries the publishable key, as the app does on the cloud
  if (!headers.authorization || headers.authorization === "Bearer shop-pc") headers.authorization = `Bearer ${opts.cloudKey}`;
  let body: Buffer | undefined;
  if (req.method !== "GET" && req.method !== "HEAD") {
    try { body = await readAll(req); } catch { res.writeHead(413, { "content-type": "application/json" }).end(JSON.stringify({ code: "INVALID_VALUE" })); return; }
    // one business per PC: the staff login of another link name is a wrong login here (LOGIN TRY LIMIT RULE); none at all is
    // this PC's own, which the staff app on its address no longer sends (owner, 2026-12-05): the cloud's login needs it
    if (url.pathname === "/functions/v1/staff-login" && opts.slug) {
      let parsed: unknown = null;
      try { parsed = JSON.parse(body.toString("utf8") || "{}"); } catch { /* the cloud answers it */ }
      const filled = withOwnSlug(parsed, opts.slug);
      if (filled !== parsed) body = Buffer.from(JSON.stringify(filled));
      const given = filled && typeof filled === "object" ? (filled as { slug?: unknown }).slug : null;
      if (typeof given === "string" && given.trim().toLowerCase() !== opts.slug) {
        res.writeHead(401, { "content-type": "application/json" }).end(JSON.stringify({ code: "WRONG_LOGIN", retry_after: null }));
        return;
      }
    }
  }
  let r: Response;
  const cut = new AbortController();
  const sending = Math.ceil((body?.length ?? 0) / (opts.slowestBytesPerMs ?? SLOWEST_BYTES_PER_MS));
  let quiet = setTimeout(() => cut.abort(), (opts.answerMs ?? ANSWER_MS) + sending);
  try {
    r = await (opts.fetch ?? fetch)(`${opts.cloudUrl.replace(/\/+$/, "")}${url.pathname}${url.search}`,
      { method: req.method, headers, body: body ? new Uint8Array(body) : undefined, signal: cut.signal });
  } catch {
    clearTimeout(quiet);
    // the shop's internet is down: the app shows its "no connection" state, and may continue at the cloud address
    res.writeHead(502, { "content-type": "application/json" }).end(JSON.stringify({ code: "CLOUD_UNREACHABLE", message: "the cloud cannot be reached from the shop PC" }));
    return;
  }
  const out: Record<string, string> = {};
  for (const h of RESPONSE_HEADERS) { const v = r.headers.get(h); if (v) out[h] = v; }
  res.writeHead(r.status, out);
  // passed on as it arrives, never gathered here: however long the cloud's answer is, it does not fill this PC's memory.
  // Cut off halfway, the tablet's connection is cut too, so it never takes half an answer for a whole one
  // given up only when nothing arrives for QUIET_MS, however long the whole takes
  const still = () => { clearTimeout(quiet); quiet = setTimeout(() => cut.abort(), opts.quietMs ?? QUIET_MS); };
  still();
  try {
    if (r.body) {
      const answer = Readable.fromWeb(r.body as WebStream).on("data", still);
      await pipeline(answer, res).catch(() => res.destroy());
    } else res.end();
  } finally { clearTimeout(quiet); }
}

/** Cloud mode: whether this login is the business's owner, asked of the cloud with the person's own login, so its read
 *  policies decide (a removed or logged-out person reads nothing). The PC's own staff table is empty then.
 *  Errors: LOGIN_AGAIN (the cloud does not take this login), CLOUD_UNREACHABLE (no answer, or not the cloud's: a Wi-Fi's
 *  own page), never "not the owner" for either. */
export async function ownerOnCloud(opts: { cloudUrl: string; cloudKey: string; authorization: string; claims: Claims }): Promise<boolean> {
  const search = new URLSearchParams({ select: "is_admin", id_business: `eq.${opts.claims.id_business}`, id: `eq.${opts.claims.id_staff}` });
  let status = 0, rows: unknown = null;
  try {
    const r = await fetch(`${opts.cloudUrl.replace(/\/+$/, "")}/rest/v1/staff?${search}`,
      { headers: { apikey: opts.cloudKey, authorization: opts.authorization, accept: "application/json" }, signal: AbortSignal.timeout(10_000) });
    status = r.status;
    rows = await r.json();
  } catch { /* no answer in time, or not JSON: refused below */ }
  if (status === 401) throw new CloudError("LOGIN_AGAIN", 401, "log in again");
  if (status !== 200 || !Array.isArray(rows)) throw new CloudError("CLOUD_UNREACHABLE", 502, "the cloud cannot be reached from the shop PC");
  // Empty result means staff_read RLS rejected this login (inactive staff, changed password, or closed business).
  if (rows.length === 0) throw new CloudError("LOGIN_AGAIN", 401, "log in again");
  return (rows[0] as { is_admin?: unknown } | null | undefined)?.is_admin === true;
}

/** A staff login's body with this PC's own link name when it carries none (missing, or an empty or blank text): the staff
 *  app on this PC's own address sends none (owner, 2026-12-05), since a PC serves one business. Anything else is returned
 *  as it came, the same object, so a link name given is still checked (another business's is a wrong login). Used by the
 *  login here (server.ts) and the one passed on to the cloud (passOn). */
export function withOwnSlug(body: unknown, own: string | null): unknown {
  if (!own || !body || typeof body !== "object" || Array.isArray(body)) return body;
  const slug = (body as Record<string, unknown>).slug;
  if (slug !== undefined && !(typeof slug === "string" && !slug.trim())) return body;
  return { ...(body as Record<string, unknown>), slug: own };
}
