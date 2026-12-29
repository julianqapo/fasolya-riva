// shop-pc/server/src/tablets/server.ts — the shop PC's web address, in both modes: a hybrid PC answers from its own database; in
// cloud mode it passes the database calls, logins and photos on to the cloud (proxy.ts). It answers the same paths the Supabase
// project answers, so the staff app's Supabase adapter works unchanged when it is opened on this PC (services.container.ts
// picks this PC's own address):
//   POST /functions/v1/staff-login   the POS login, checked by the database and signed with the local key (LOCAL LOGIN RULE)
//   GET  /rest/v1/<table>            a table read (rest.ts), as the staff member's login, limited by RLS; the two tables
//                                    that exist only on the cloud are read there (orders.ts)
//   POST /rest/v1/rpc/<function>     a function call a staff login may run (rpc.ts, cloud-calls.ts); a failed one is written to
//                                    the developer's error log afterwards (errorlog.ts); approving an app order is done by
//                                    this PC itself, step by step (orders.ts)
//   GET/POST /setup/v1/…             pairing: the setup page's status, a staff member asking, asking again (lifecycle.ts);
//                                    the network card tablets reach the PC on, chosen by the owner (network.ts)
//   everything else                  the staff app's files (static.ts); a page before the PC is ready → the setup page
// Every answer that is not a file is JSON shaped like Supabase's, so the app's error codes stay the same (ERROR LAYERS
// RULE: a database error's detail carries {"code": …}).
import type { IncomingMessage, ServerResponse } from "node:http";
import { randomUUID } from "node:crypto";
import { asAway, DatabaseAway, DatabaseBusy, type Database } from "../database/db.ts";
import type { Catalog } from "../database/schema.ts";
import { fitsDoor, signedHere, signJwt, verifyJwt, type Claims, type Door } from "./jwt.ts";
import { buildRead, joinedOverCap, overCap, READ_CAP, RequestError } from "./rest.ts";
import { buildCall, pickFunction } from "./rpc.ts";
import { CLOUD_ONLY_FUNCTIONS } from "./cloud-calls.ts";
import { CLOUD_TABLES, OrderError, type Orders } from "../cloud/orders.ts";
import { CloudError } from "../cloud/cloud.ts";
import { PairingError } from "../start/pairing.ts";
import type { Printers } from "../printing/printers.ts";
import { dotsOf, drawTest, escpos } from "../printing/ticket.ts";
import { createStaffNow, type AskStaffNow } from "./staff-now.ts";
import { ownerOnCloud, passOn, passedOn, withOwnSlug } from "./proxy.ts";
import type { EmergencyStatus } from "../network/emergency.ts";
import type { NetworkStatus } from "../network/network.ts";
import type { Lifecycle } from "../start/lifecycle.ts";
import { serveApp } from "./static.ts";
import { pathOf } from "./guard.ts";
import { logFailedCall, logged, type DbFailure } from "../cloud/errorlog.ts";
import { DRAIN, failed } from "./guard.ts";
import { isWebp, MAX_PHOTO, type PhotoStore } from "../cloud/photos.ts";
import type { PushRelay } from "../cloud/push.ts";
import { DEBT_CALLS, type DebtCall, type DebtRelay } from "../cloud/debts.ts";
import { HISTORY_CALLS, type HistoryRelay } from "../cloud/history.ts";
import type { Updates } from "../updates/updates.ts";
import { claimsFor, readInput } from "../../../../cloud/functions/staff-login/login.ts";

/** orders: the hybrid online orders (orders.ts); missing while this PC has no cloud connection set up. */
/** identity: the business this PC serves and whether it is ready for logins (lifecycle.ts): its link name and type are
 *  known from the owner's approval on, and logins are taken once the business was copied here. setup: the setup page's
 *  answers (pairing), missing on a PC set up by hand while developing. */
export type Identity = { slug: string | null; type: string | null; ready: boolean;
  /** cloud: the business works on the cloud and this PC only prints and passes every request on (proxy.ts) */
  mode?: "local" | "cloud" };
export type Deps = { db: Database; catalog: Catalog; key: string; identity: () => Identity; appDir: string; orders?: Orders;
  setup?: Pick<Lifecycle, "status" | "ask" | "check" | "startOver" | "startAgain" | "signOut">; now?: () => number;
  /** the printers this PC reaches (printers.ts), for the Printers page */
  printers?: Printers;
  /** cloud mode: where requests are passed on, and the cloud's check of its own logins (jwt.ts) */
  cloud?: { url: string; key: string; verify: (token: string, now: number) => Claims | null; ready?: () => boolean };
  /** emergency mode (emergency.ts): set on the plain door's handler only. Its logins carry door "emergency" and work only
   *  through it while it is open; the normal address refuses them, and the door refuses the normal address's logins. */
  door?: Door;
  /** the emergency door's state and names, for the setup page and the staff app (null: not a hybrid PC at work) */
  emergency?: () => EmergencyStatus | null;
  /** the PC's network cards and the one tablets reach it on (network.ts); choose: false when that card is not there now */
  network?: { status(): NetworkStatus; choose(card: string): boolean };
  /** the PC's clock is more than 5 minutes off the cloud's (clock.ts, LOCAL CLOCK RULE) */
  clockWrong?: () => boolean;
  /** a hybrid business's product photos, kept on this PC (photos.ts, IMAGE SYNC RULE) */
  photos?: { store: PhotoStore };
  /** a hybrid tablet's push sign-up, passed on to the cloud for the staff member this PC checked (push.ts) */
  push?: PushRelay;
  /** a hybrid tablet's debt requests, passed on to the cloud, and the cloud's answers for closing a bill (debts.ts, DEBT
   *  CONFIRMED FIRST RULE); missing with no cloud */
  debts?: DebtRelay;
  /** a hybrid tablet's Reservation history: who joined its bills with the app, asked of the cloud (history.ts, 0309); missing with no cloud */
  history?: HistoryRelay;
  /** is the person behind a login still allowed in (staff-now.ts); made here when not given */
  staffNow?: AskStaffNow;
  /** this PC's version and its next one (updates.ts); missing while developing */
  updates?: Pick<Updates, "status" | "updateNow"> };

const MAX_BODY = 1024 * 1024;   // a request body over 1 MB is refused unread: no screen sends anything near it
const CLOUD_ONLY = new Set(CLOUD_ONLY_FUNCTIONS);

function json(res: ServerResponse, status: number, body: unknown, extra: Record<string, string> = {}) {
  res.writeHead(status, { "Content-Type": "application/json; charset=utf-8", "Cache-Control": "no-store", ...extra });
  res.end(body === undefined ? "" : typeof body === "string" ? body : JSON.stringify(body));
}

/** Supabase's error shape: the app reads our code from `details` (errors.ts in shared/services/supabase). */
const appError = (code: string, message: string) => ({ code, message, details: JSON.stringify({ code }), hint: null });

function readBody(req: IncomingMessage): Promise<unknown> {
  return new Promise((resolve, reject) => {
    let size = 0;
    const chunks: Buffer[] = [];
    req.on("data", (c: Buffer) => {
      size += c.length;
      // over the limit: the rest is dropped, never kept, so the tablet gets its answer (cut off now, it would say "no connection");
      // but at most DRAIN more, then the connection is cut. Why: an upload that never ended kept the PC busy for 5 minutes
      if (size > MAX_BODY) { if (size - c.length <= MAX_BODY) reject(new RequestError(413, "PGRST100", "the request is too large")); else if (size > MAX_BODY + DRAIN) req.destroy(); return; }
      chunks.push(c);
    });
    req.on("end", () => {
      const text = Buffer.concat(chunks).toString("utf8");
      if (text === "") { resolve({}); return; }
      try { resolve(JSON.parse(text)); } catch { reject(new RequestError(400, "PGRST102", "the body is not JSON")); }
    });
    req.on("error", reject);
  });
}

/** A request body as it came, up to `limit` bytes (a photo: 1 MB, with room for the form around it). */
function readRaw(req: IncomingMessage, limit: number): Promise<Buffer> {
  return new Promise((resolve, reject) => {
    let size = 0;
    const chunks: Buffer[] = [];
    req.on("data", (c: Buffer) => {
      size += c.length;
      if (size > limit) { if (size - c.length <= limit) reject(new RequestError(413, "PGRST100", "the photo is larger than 1 MB")); else if (size > limit + DRAIN) req.destroy(); return; }   // as readBody
      chunks.push(c);
    });
    req.on("end", () => resolve(Buffer.concat(chunks)));
    req.on("error", reject);
  });
}

/** Whether every %-code of the address is whole (decodeURIComponent throws URIError otherwise). */
const decodable = (path: string) => { try { decodeURIComponent(path); return true; } catch { return false; } };
/** Supabase Storage's error shape (the app's storage client reads `message`; any failure is UPLOAD_FAILED to the screen). */
const storageError = (res: ServerResponse, status: number, error: string, message: string) =>
  json(res, status, { statusCode: String(status), error, message });

/** The page that asks (its Origin) is on the address the request came to: the PC's own setup page, never another site. Names
 *  compared as hostName() reads them, port included. */
const sameSite = (origin: string, host: string | undefined) => {
  try { const o = new URL(origin); return !!host && o.protocol.startsWith("http") && `${hostName(o.host)}:${o.port}` === `${hostName(host)}:${new URL(`http://${host}`).port}`; }
  catch { return false; }
};
/** The tablet's address on the shop's network, as the connection itself shows it (never a header: LOGIN TRY LIMIT RULE
 *  point 6). An IPv4 address seen through IPv6 (::ffff:192.168.1.7) is written as plain IPv4. */
const tabletAddress = (req: IncomingMessage) => (req.socket.remoteAddress ?? "").replace(/^::ffff:(\d+\.\d+\.\d+\.\d+)$/, "$1");
/** The name the request was sent to (its Host), lowercased, without its port and without the one dot a name may end with; ""
 *  when missing or not a name. Why the dot: "riva.local.fasolya.com." is the same name, and the staff app takes it as the shop PC
 *  (local-address.ts). Example: a waiter's old bookmark ended with the dot; every setup button answered OTHER_PAGE. */
const hostName = (host: string | undefined) => { try { return host ? new URL(`http://${host}`).hostname.toLowerCase().replace(/\.$/, "") : ""; } catch { return ""; } };
/** A name that means this computer to every browser, whatever any name on the internet points at: no web page can be served
 *  at it. (*.localhost: the developer's riva.local.localhost, scripts/dev-setup.sh.) */
const thisComputer = (name: string) => name === "localhost" || name.endsWith(".localhost") || name === "127.0.0.1" || name === "[::1]";

/** PostgreSQL's five-letter code of a failure, else null. A digit is in every one of them, and in no file or network error ("EPIPE"). */
const sqlState = (e: unknown): string | null => {
  const c = (e as { code?: unknown } | null)?.code;
  return typeof c === "string" && /^(?=.*\d)[0-9A-Z]{5}$/.test(c) ? c : null;
};
/** A failure nobody foresaw, so the developer must hear it (guard.ts): not a refusal with its own code, not one already in the error
 *  log as a failed call, and not what the request itself asked wrong (a value or a right the database refuses: classes 22, 23, 42501). */
function unforeseen(e: unknown): boolean {
  if (e instanceof RequestError || e instanceof OrderError || e instanceof CloudError || e instanceof PairingError) return false;
  return !(e instanceof Object && logged.has(e)) && !/^(22|23|42501)/.test(sqlState(e) ?? "");
}

/** A database error as Supabase's reader answers it: its SQLSTATE, message, detail and hint. */
function dbError(res: ServerResponse, e: unknown) {
  const err = e as { code?: string; message?: string; detail?: string; hint?: string };
  if (e instanceof RequestError) { json(res, e.status, { code: e.code, message: e.message, details: null, hint: null }); return; }
  if (e instanceof OrderError) { json(res, e.status, { ...appError(e.code, e.message), details: JSON.stringify({ code: e.code, ...e.extra }) }); return; }
  if (e instanceof CloudError) { json(res, e.status, appError(e.code, e.message)); return; }
  if (e instanceof PairingError) { json(res, e.status, { ...appError(e.code, e.message), retry_after: e.retryAfter }); return; }
  if (e instanceof DatabaseAway) { json(res, 500, appError(e.code, e.code === "DATABASE_BUSY" ? "the shop PC's database is busy" : "the shop PC's database does not answer")); return; }
  if (!sqlState(e)) { json(res, 500, appError("UNKNOWN", "the shop PC could not answer")); return; }
  json(res, err.code === "42501" ? 403 : 400, { code: err.code!, message: err.message ?? "", details: err.detail ?? null, hint: err.hint ?? null });
}

/** The bill whose debt requests the database needs before it saves a debt on a customer with the app; null for any other failure. */
function needsDebts(e: unknown): number | null {
  try {
    const d = JSON.parse((e as { detail?: string }).detail ?? "null") as { code?: unknown; id?: unknown } | null;
    return d?.code === "DEBT_NEEDS_INTERNET" && Number.isSafeInteger(d.id) ? d.id as number : null;
  } catch { return null; }
}

/** Product ids a local RPC touches that could race with an in-flight hybrid online-order approval (orders.ts):
 *  send_order (takes stock), set_product_price (changes price_sell), update_product (toggles is_active / removes).
 *  Defensive against arbitrary bodies (NOTHING STOPS THE PROGRAM): invalid or oversized inputs return [] so Postgres answers
 *  its own error without acquiring locks. */
export function productIdsForRpc(name: string, body: Record<string, unknown>): number[] {
  const parseId = (v: unknown): number | null => {
    if (typeof v === "number") return Number.isSafeInteger(v) && v > 0 ? v : null;
    if (typeof v === "string" && /^[0-9]{1,16}$/.test(v)) {
      const n = Number(v);
      return Number.isSafeInteger(n) && n > 0 ? n : null;
    }
    return null;
  };
  if (name === "send_order") {
    const lines = body.p_lines;
    if (!Array.isArray(lines) || lines.length > 1000) return [];
    const out: number[] = [];
    for (const item of lines) {
      if (item && typeof item === "object") {
        const id = parseId((item as Record<string, unknown>).id_product);
        if (id !== null) out.push(id);
      }
    }
    return out;
  }
  if (name === "set_product_price" || name === "update_product") {
    const id = parseId(body.p_id_product);
    return id !== null ? [id] : [];
  }
  return [];
}

/** The test print's request, or null when it is not one: nothing in it is used before it is checked. */
function readTest(raw: unknown): { id: string; name: string; text: string; paper_mm: number } | null {
  const b = raw && typeof raw === "object" ? raw as Record<string, unknown> : {};
  const short = (v: unknown, max: number): v is string => typeof v === "string" && v.trim() !== "" && v.length <= max;
  return short(b.id, 100) && short(b.name, 60) && short(b.text, 200) && (b.paper_mm === 58 || b.paper_mm === 80)
    ? { id: b.id, name: b.name, text: b.text, paper_mm: b.paper_mm } : null;
}

export function createHandler(deps: Deps) {
  const now = deps.now ?? (() => Math.floor(Date.now() / 1000));

  const login = (req: IncomingMessage): Claims | null => {
    const auth = req.headers.authorization ?? "";
    if (!auth.startsWith("Bearer ")) return null;
    const me = deps.identity();
    // TOKEN SIGNING RULE: only cloud mode accepts cloud-signed tokens; in hybrid mode this PC accepts only its own local key
    const claims = verifyJwt(auth.slice(7), deps.key, now())
      ?? (me.mode === "cloud" ? deps.cloud?.verify(auth.slice(7), now()) : null) ?? null;
    // the cloud's keys were never read (the PC started before the internet): nobody's login can be checked, and "log in again"
    // would sign every tablet out
    if (!claims && me.mode === "cloud" && deps.cloud?.ready?.() === false) throw new CloudError("CLOUD_UNREACHABLE", 502, "the cloud cannot be reached from the shop PC");
    if (!claims) return null;
    // a login of the emergency door only there, and only while it is open; the door takes no other login
    return fitsDoor(claims, deps.door) ? claims : null;
  };

  const staffNow = deps.staffNow ?? createStaffNow(deps);
  const loginAgain = () => new OrderError(401, "LOGIN_AGAIN", "log in again");

  /** Every door this PC answers itself starts here: a good login of a person who may use the app NOW (staff-now.ts), with the
   *  permission when one is named. `login` alone, the signature, is enough only where the database decides itself (/rest) and for
   *  the setup page's status (below); staff-now.test.ts refuses any other use.
   *  Errors: LOGIN_AGAIN, NO_PERMISSION, CLOUD_UNREACHABLE. */
  async function staff(req: IncomingMessage, permission?: string): Promise<Claims> {
    const claims = login(req);
    if (!claims) throw loginAgain();
    const is = await staffNow((req.headers.authorization ?? "").slice(7), claims, permission);
    if (!is.active) throw loginAgain();
    if (!is.may) throw new OrderError(403, "NO_PERMISSION", `permission ${permission} needed`);
    return claims;
  }

  /** The setup page's status is asked by every tablet every 15 seconds, and must also say "the internet is down" and "the
   *  business moved, log in again". So a login this PC signed is enough while the PC has no staff of its own to ask, a database or a cloud
   *  that does not answer refuses nobody (only the cloud: the PC's own database that does not answer refuses, as DATABASE_AWAY), and the cloud's answer is
   *  kept for a minute.
   *  shortcut: so a person switched off in cloud mode may read it for one minute more (no business data is in it). */
  const statusAsked = new Map<string, { ok: boolean; until: number }>();
  async function mayReadStatus(req: IncomingMessage): Promise<boolean> {
    const claims = login(req);
    if (!claims) return false;
    const token = (req.headers.authorization ?? "").slice(7), me = deps.identity();
    const ask = () => staffNow(token, claims, undefined, 3000).then((s) => s.active, () => true);
    // a PC working on its own database: no answer refuses. Why: a waiter switched off at 6 pm read the network cards and the unsent
    // changes while PostgreSQL restarted. Only the database's own "not active" is "log in again": any failure (restarting, too busy to
    // answer within 3 seconds, out of connections) is DATABASE_AWAY, or DATABASE_BUSY when it is only too busy, and the person stays
    // logged in. Why: the app signs out on "log in again". Example: on a Friday night a report kept the database busy, one status
    // check ran out of time, and Omar's tablet went to the login page in the middle of an order
    if (me.ready && me.mode !== "cloud") return staffNow(token, claims, undefined, 3000).then((s) => s.active, (e: unknown) => {
      throw asAway(e) ?? ((e as { code?: unknown } | null)?.code === "57014" ? new DatabaseBusy(e) : new DatabaseAway(e));
    });
    if (verifyJwt(token, deps.key, now())) return true;
    for (const [k, v] of statusAsked) if (v.until <= now()) statusAsked.delete(k);
    const known = statusAsked.get(token);
    if (known) return known.ok;
    const ok = await ask();
    statusAsked.set(token, { ok, until: now() + 60 });
    return ok;
  }

  async function staffLogin(req: IncomingMessage, res: ServerResponse) {
    const me = deps.identity();
    // no link name: the staff app on this PC's own address sends none (owner, 2026-12-05), since this PC serves one business
    const input = readInput(withOwnSlug(await readBody(req), me.slug));
    if (!input) { json(res, 400, { code: "INVALID_VALUE" }); return; }
    // this PC serves one business only: another link name gets the same answer as a wrong password (LOGIN TRY LIMIT
    // RULE point 5), and its tries are never counted against this business's logins
    // not ready yet (waiting for the owner, or still copying the business): the setup page says what happens
    if (!me.ready) { json(res, 409, { code: "SHOP_PC_NOT_READY", retry_after: null }); return; }
    if (input.slug !== me.slug) { json(res, 401, { code: "WRONG_LOGIN", retry_after: null }); return; }
    const address = tabletAddress(req);
    const answer = await deps.db.asLogin("fasolya_login", {}, async (query) =>
      // input.device: the tablet's own name, so a tablet the router gave a new address is still known (LOGIN TRY LIMIT RULE point 7)
      (await query("SELECT public.check_staff_password($1, $2, $3, $4::inet, $5) AS r", [input.slug, input.username, input.password, address, input.device])).rows[0].r) as
      { ok: boolean; id_business?: number; id_staff?: number; is_admin?: boolean; code?: string; retry_after?: string };
    if (!answer.ok) { json(res, 401, { code: answer.code ?? "WRONG_LOGIN", retry_after: answer.retry_after ?? null }); return; }
    const claims = { ...claimsFor(Number(answer.id_business), Number(answer.id_staff), now(), randomUUID()), ...(deps.door ? { door: "emergency" } : {}) };
    json(res, 200, { token: await signJwt(claims, deps.key), expires_at: claims.exp, is_admin: !!answer.is_admin });
  }

  async function read(req: IncomingMessage, res: ServerResponse, table: string, search: URLSearchParams, claims: Claims) {
    if (CLOUD_TABLES.has(table)) {
      // they exist only on the cloud (sql/INDEX.md: WHERE EACH TABLE EXISTS): read there, for this business only (orders.ts)
      if (!deps.orders) throw new CloudError("CLOUD_NOT_PAIRED", 502);
      const r = await deps.orders.read(claims, table, search, { accept: String(req.headers.accept ?? "") || undefined, prefer: String(req.headers.prefer ?? "") });
      json(res, r.status, req.method === "HEAD" ? undefined : r.body, r.contentRange ? { "Content-Range": r.contentRange } : {});
      return;
    }
    const prefer = String(req.headers.prefer ?? "");
    const withCount = /count=(exact|planned|estimated)/.test(prefer);
    const r = buildRead(deps.catalog, table, search, withCount);
    const { body, total } = await deps.db.asLogin("authenticated", claims, async (query) => ({
      body: (await query(r.sql, r.params)).rows[0].body as string,
      total: r.countSql ? Number((await query(r.countSql, r.params)).rows[0].n) : null,
    }));
    const rows = JSON.parse(body) as unknown[];
    if (overCap(r.open, req.method ?? "GET", rows.length) || joinedOverCap(rows, r.lists)) {
      throw new RequestError(400, "PGRST100", `ask for at most ${READ_CAP} rows`);
    }
    const range = rows.length ? `${r.offset}-${r.offset + rows.length - 1}` : "*";
    const headers = { "Content-Range": `${range}/${total ?? "*"}` };
    // .single(): exactly one row, as one object (PGRST116 otherwise, like Supabase)
    if (String(req.headers.accept ?? "").startsWith("application/vnd.pgrst.object+json")) {
      if (rows.length !== 1) {
        json(res, 406, { code: "PGRST116", message: "JSON object requested, multiple (or no) rows returned",
          details: `The result contains ${rows.length} rows`, hint: null });
        return;
      }
      json(res, 200, req.method === "HEAD" ? undefined : rows[0], headers);
      return;
    }
    json(res, 200, req.method === "HEAD" ? undefined : body, headers);
  }

  async function call(req: IncomingMessage, res: ServerResponse, name: string, claims: Claims) {
    if ((name === "save_push_subscription" || name === "remove_push_subscription") && deps.push) {
      // push on a hybrid tablet: this PC checks the login and passes it on for that staff member (push.ts)
      const body = await readBody(req);
      if (!body || typeof body !== "object" || Array.isArray(body)) throw new RequestError(400, "PGRST102", "the body must be a JSON object");
      json(res, 200, await deps.push.relay(claims, name, body as Record<string, unknown>));
      return;
    }
    if ((DEBT_CALLS as string[]).includes(name) && deps.debts) {
      // a debt on a customer with the app, asked on a hybrid tablet: the requests are the cloud's, this PC checks the login
      // and passes it on for that staff member (debts.ts)
      const body = await readBody(req);
      if (!body || typeof body !== "object" || Array.isArray(body)) throw new RequestError(400, "PGRST102", "the body must be a JSON object");
      json(res, 200, await deps.debts.relay(claims, name as DebtCall, body as Record<string, unknown>));
      return;
    }
    if (HISTORY_CALLS.includes(name)) {
      // Reservation history's app guests, on a hybrid tablet: who joined is the cloud's, this PC checks the login (history.ts);
      // a PC not paired with the cloud yet says so, and the page shows the bills without them
      if (!deps.history) throw new CloudError("CLOUD_NOT_PAIRED", 502);
      const body = await readBody(req);
      if (!body || typeof body !== "object" || Array.isArray(body)) throw new RequestError(400, "PGRST102", "the body must be a JSON object");
      json(res, 200, await deps.history.relay(claims, body as Record<string, unknown>));
      return;
    }
    if (name === "mark_product_image_uploaded" && deps.photos) {
      // a photo added in hybrid: its file is on this PC, the cloud gets it later (photos.ts, IMAGE SYNC RULE), so this PC
      // answers it itself: the photo's file arrived here, for a login that may add photos (check_photo_upload)
      const body = await readBody(req) as { p_id_product_img?: unknown };
      const id = Number(body?.p_id_product_img);
      if (!Number.isSafeInteger(id) || id <= 0) { json(res, 400, appError("INVALID_VALUE", "which photo")); return; }
      const c = await deps.db.asLogin("authenticated", claims, async (q) =>
        (await q("SELECT public.check_photo_upload($1) AS r", [id])).rows[0].r) as { id: number; cloud_path: string };
      if (!deps.photos.store.has(c.cloud_path)) { json(res, 400, appError("NOT_FOUND", "the file was not uploaded")); return; }
      json(res, 200, { id });
      return;
    }
    if (CLOUD_ONLY.has(name)) { json(res, 409, appError("CLOUD_ONLY", `${name} exists only on the cloud`)); return; }
    if (name === "approve_online_order_cloud") {
      // approving an app order in hybrid: this PC does the steps itself (orders.ts, RELAYED_FUNCTIONS)
      if (!deps.orders) throw new CloudError("CLOUD_NOT_PAIRED", 502);
      const body = await readBody(req);
      if (!body || typeof body !== "object" || Array.isArray(body)) throw new RequestError(400, "PGRST102", "the body must be a JSON object");
      json(res, 200, await deps.orders.approve(claims, body as Record<string, unknown>));
      return;
    }
    // every function a staff login may run, by the database's own grants (schema.ts); the database checks the rest
    const candidates = deps.catalog.functions.get(name);
    if (!candidates?.length) { json(res, 404, { code: "PGRST202", message: `no function "${name.slice(0, 64)}" may be called here`, details: null, hint: null }); return; }
    const body = await readBody(req);
    if (!body || typeof body !== "object" || Array.isArray(body)) throw new RequestError(400, "PGRST102", "the body must be a JSON object");
    const c = buildCall(pickFunction(candidates, body as Record<string, unknown>), body as Record<string, unknown>);
    const run = (debts?: string) => deps.db.asLogin("authenticated", claims, async (query) => {
      if (debts) await query("SELECT pg_catalog.set_config('app.bill_debts', $1, true)", [debts]);
      return (await query(c.sql, c.params)).rows[0]?.body as string | undefined;
    });
    const execute = async () => {
      try {
        return await run().catch(async (e) => {
          // a debt on a customer with the app: the database saved nothing and names the bill, the cloud says what its customers
          // were asked and answered, and the call runs once more with that answer (DEBT CONFIRMED FIRST RULE,
          // fn_debt_request_read). The cloud does not answer: the same refusal goes to the tablet, DEBT_NEEDS_INTERNET
          const bill = needsDebts(e);
          const requests = bill === null ? null : await deps.debts?.read(bill).catch((x) => { console.error(`debt requests of bill ${bill}:`, (x as Error).message); return null; });
          if (!Array.isArray(requests)) throw e;
          return run(JSON.stringify({ id_reservation: bill, requests }));
        });
      } catch (e) {
        // the database undid the call; now it is logged in a transaction of its own (WHO LOGS A FAILED ACTION)
        if (sqlState(e)) await logFailedCall(deps.db, name, body, claims, e as DbFailure);
        throw e;
      }
    };
    // Serialize local stock/price/menu changes on the same product(s) with any in-flight hybrid online-order approval
    // (orders.ts) so another tablet cannot steal the last unit or flip the price between Step 1 and Step 3.
    const productIds = deps.orders?.withProducts ? productIdsForRpc(name, body as Record<string, unknown>) : [];
    const out = productIds.length ? await deps.orders!.withProducts(productIds, execute) : await execute();
    if (c.shape === "void") { res.writeHead(204, { "Cache-Control": "no-store" }).end(); return; }
    json(res, 200, out ?? "null");
  }

  /** A hybrid business's photos, as Supabase Storage answers the staff app (photos.ts): a photo at its public address, a
   *  new photo's file, and taking away the file of a photo already removed. */
  async function storageCall(req: IncomingMessage, res: ServerResponse, path: string) {
    const photos = deps.photos!;
    const OBJ = "/storage/v1/object/";
    // a photo at its public address, as on the cloud, where the bucket is public to read (0224): no login (an <img> sends
    // none), no link that ends. The PC's own copy; one it has not fetched yet (a new PC still copying them) is sent to the
    // cloud's public address. Its files are its one business's only: they are written only below, for its own logins.
    const pub = `${OBJ}public/products/`;
    if ((req.method === "GET" || req.method === "HEAD") && path.startsWith(pub)) {
      const p = decodeURIComponent(path.slice(pub.length));
      const bytes = photos.store.read(p);
      if (!bytes) {
        if (deps.cloud && photos.store.businessOf(p) !== null) {
          res.writeHead(302, { Location: `${deps.cloud.url.replace(/\/+$/, "")}${OBJ}public/products/${p}`, "Cache-Control": "no-store" }).end();
          return;
        }
        storageError(res, 404, "not_found", "Object not found"); return;
      }
      res.writeHead(200, { "Content-Type": "image/webp", "Content-Length": bytes.length, "Cache-Control": "public, max-age=3600",
        "X-Content-Type-Options": "nosniff" });
      res.end(req.method === "HEAD" ? undefined : bytes);
      return;
    }
    const claims = await staff(req);
    const mine = (p: unknown): p is string => typeof p === "string" && photos.store.businessOf(p) === Number(claims.id_business);
    const list = (v: unknown) => (Array.isArray(v) ? v.slice(0, 100) : []);
    // a new photo's file: only where add_product_image put its row, by a login that may add photos, a real WebP of 1 MB at most
    if ((req.method === "POST" || req.method === "PUT") && path.startsWith(`${OBJ}products/`)) {
      const p = decodeURIComponent(path.slice(`${OBJ}products/`.length));
      if (!mine(p)) { storageError(res, 403, "Unauthorized", "not this business's photo"); return; }
      const id = Number(/(\d+)\.webp$/.exec(p)![1]);
      const c = await deps.db.asLogin("authenticated", claims, async (q) =>
        (await q("SELECT public.check_photo_upload($1) AS r", [id])).rows[0].r) as { cloud_path: string };
      if (c.cloud_path !== p) { storageError(res, 403, "Unauthorized", "not where this photo goes"); return; }
      if (req.method === "POST" && req.headers["x-upsert"] !== "true" && photos.store.has(p)) { storageError(res, 409, "Duplicate", "The resource already exists"); return; }
      const raw = await readRaw(req, MAX_PHOTO + 64 * 1024);
      const type = String(req.headers["content-type"] ?? "");
      let bytes = raw;
      if (type.startsWith("multipart/form-data")) {
        // the browser's storage client sends a Blob as a form, its file under an empty name
        const form = await new Response(new Uint8Array(raw), { headers: { "content-type": type } }).formData().catch(() => null);   // not a form: not a photo
        const file = [...(form?.values() ?? [])].find((v): v is File => typeof v !== "string");
        bytes = file ? Buffer.from(await file.arrayBuffer()) : Buffer.alloc(0);
      }
      if (!isWebp(bytes)) { storageError(res, 415, "invalid_mime_type", "a photo is a WebP of 1 MB at most"); return; }
      photos.store.write(p, bytes);
      json(res, 200, { Id: String(id), Key: `products/${p}` });
      return;
    }
    // the file of a photo already removed (delete_product_image): only this business's, only once its row is gone, and
    // only by the owner or staff with manage_menu, as the cloud's bucket allows (0041). Why the login is checked first:
    // RLS shows a login that is switched off or out of date no rows at all, so to it every photo would look removed.
    // Example: a waiter switched off at 6 pm, whose login lasts until 5 am, would otherwise delete every menu photo.
    if (req.method === "DELETE" && path === `${OBJ}products`) {
      const b = await readBody(req) as { prefixes?: unknown };
      const asked = list(b?.prefixes).filter(mine);
      const gone = await deps.db.asLogin("authenticated", claims, async (q) => {
        const may = Number((await q("SELECT public.fn_rls_staff_business_with(ARRAY['manage_menu']) AS r")).rows[0].r) === Number(claims.id_business);
        if (!may) return null;
        const out: string[] = [];
        for (const p of asked) {
          if (!(await q("SELECT EXISTS (SELECT 1 FROM public.product_img WHERE cloud_path = $1) AS r", [p])).rows[0].r) out.push(p);
        }
        return out;
      });
      if (!gone) { storageError(res, 403, "Unauthorized", "only the owner or staff who may change the menu remove photos"); return; }
      for (const p of gone) photos.store.remove(p);
      json(res, 200, gone.map((name) => ({ name })));
      return;
    }
    json(res, 404, appError("CLOUD_ONLY", "not on the shop PC"));
  }

  /** What this PC says about itself to the setup page and every staff screen. A wrong clock is named as the reason when the
   *  cloud cannot be reached: a clock years off breaks the secure connection, and "check the internet" would send people to
   *  the router. */
  function setupStatus(here: boolean) {
    const s = deps.setup!.status(), updates = deps.updates?.status(), next = updates?.available, clockWrong = deps.clockWrong?.() ?? false;
    const signOut = s.sign_out && (s.stage !== "closed" || here) ? s.sign_out : null;
    return { ...s, sign_out: signOut, problem: clockWrong && (!s.problem || s.problem === "CLOUD_UNREACHABLE") ? "CLOCK_WRONG" : s.problem,
      emergency: deps.emergency?.() ?? null, network: deps.network?.status() ?? null, clock_wrong: clockWrong,
      update: next?.ready ? { version: next.version, back: next.back } : null, update_here: here && !deps.identity().ready,
      update_problem: updates?.problem ?? null };
  }

  /** Whether the login is the owner's: from this PC's staff, or, when the business works on the cloud, from the cloud (the
   *  PC's own staff table is empty then, and the real owner was told "only the owner", 2026-12-03). */
  async function isOwner(req: IncomingMessage): Promise<boolean> {
    const claims = login(req);
    if (!claims) throw loginAgain();
    if (deps.identity().mode === "cloud" && deps.cloud) {
      return ownerOnCloud({ cloudUrl: deps.cloud.url, cloudKey: deps.cloud.key, authorization: req.headers.authorization ?? "", claims });
    }
    const row = await deps.db.asLogin("authenticated", claims, async (q) => (await q(
      "SELECT s.is_admin AS r, public.fn_rls_staff_business() AS active FROM public.staff s WHERE s.id_business = $1 AND s.id = $2",
      [claims.id_business, claims.id_staff])).rows[0] as { r?: boolean; active?: unknown } | undefined);
    if (!row || Number(row.active) !== claims.id_business) throw loginAgain();
    return row.r === true;
  }

  /** The setup page's calls (pairing): what stage the PC is in, a staff member asking for it, and asking again after the
   *  owner said no. Asking carries the person's own username and password, which the cloud checks. The status, from another
   *  device, needs a staff login of a person still active (mayReadStatus): it names who asked, the network cards and how many changes never reached
   *  the cloud. On this computer (the installer page at localhost) it stays open, since nobody has a login yet. On the plain
   *  emergency door, while that door is open, it stays open too: staff see whose PC it is before they log in again. */
  async function setupCall(req: IncomingMessage, res: ServerResponse, path: string) {
    // only at one of this PC's own names. Why: a web page can point its own name at this PC after it loaded ("DNS rebinding");
    // then its Origin and the Host match each other, and from the PC's own browser it counts as "on this computer", with no
    // login. Example: an ad on a news page Riva reads at the counter read the PC's network cards and picked the hidden WSL one,
    // and every tablet showed "server offline". Its name is none of these, so it is refused before anything is read or done.
    const name = hostName(req.headers.host), me = deps.identity(), door = deps.emergency?.() ?? null;
    const own = [me.slug ? `${me.slug}.local.fasolya.com` : null, door?.name, door?.address, deps.network?.status()?.address];
    if (!name || (!thisComputer(name) && !own.includes(name))) {
      json(res, 403, appError("OTHER_PAGE", "only the setup page of this PC may do this")); return;
    }
    // asked on this computer itself, at a name that means this computer
    const here = thisComputer(name) && ["127.0.0.1", "::1"].includes(tabletAddress(req));
    // only the setup page itself, at the address it was opened on: a browser names the page that asks (Origin). Why: any web page
    // open on this PC asks from this computer too, with no login. Example: an ad on a news page Riva reads at the counter picked
    // the PC's hidden WSL card, and every tablet showed "server offline". A program on this PC sends no Origin and is let in.
    if (req.method !== "GET" && req.headers.origin !== undefined && !sameSite(req.headers.origin, req.headers.host)) {
      json(res, 403, appError("OTHER_PAGE", "only the setup page of this PC may do this")); return;
    }
    // this PC's version: any staff login reads it (Settings shows it); Update now is the owner's (CLAUDE.md section 2). While this
    // PC does not work yet, whoever sits at it: nobody can log in. Example: Riva's new PC was set up with last month's Setup, so
    // its copy stopped (PC_OLDER); the new version was downloaded and nobody could install it, and her restaurant stood still
    if (path === "/setup/v1/updates" || path === "/setup/v1/update-now") {
      if (path === "/setup/v1/updates" && req.method === "GET") { await staff(req); json(res, 200, deps.updates?.status() ?? null); return; }
      if (path === "/setup/v1/update-now" && req.method === "POST") {
        if (!(here && !deps.identity().ready) && !(await isOwner(req))) { json(res, 403, appError("OWNER_ONLY", "only the owner updates the shop PC")); return; }
        const started = deps.updates?.updateNow();
        if (!started) {
          const why = deps.updates?.status().problem;   // a disk that is full keeps it from being ready, or from starting
          json(res, 409, appError(why === "UPDATE_DISK_FULL" || why === "UPDATE_NOT_SAVED" ? why : "NO_UPDATE", "no new version can start now")); return;
        }
        json(res, 200, { updating: true });
        return;
      }
    }
    if (path === "/setup/v1/status" && req.method === "GET") {
      if (!here && !deps.door && !(await mayReadStatus(req))) { json(res, 401, appError("LOGIN_AGAIN", "log in to see this PC")); return; }
      if (!deps.setup) { json(res, 200, { stage: deps.identity().ready ? "ready" : "unpaired", slug: deps.identity().slug }); return; }
      json(res, 200, setupStatus(here)); return;
    }
    if (!deps.setup) { json(res, 200, { stage: deps.identity().ready ? "ready" : "unpaired", slug: deps.identity().slug }); return; }
    // the network card tablets reach this PC on: whoever sits at this PC (the installer opens the page at localhost, where
    // the app holds no login of this PC), or the owner from another device. Why not a waiter: Sara picks the laptop's
    // virtual card, the shop's name points at an address no tablet can reach, and the kitchen tickets stop. Only a card
    // the PC has now.
    if (path === "/setup/v1/network" && req.method === "POST") {
      if (!deps.network) { json(res, 404, appError("NOT_FOUND", "no such setup call")); return; }
      if (!here && !(await isOwner(req))) { json(res, 403, appError("OWNER_ONLY", "only the owner chooses the network")); return; }
      const raw = await readBody(req);
      const card = raw && typeof raw === "object" ? (raw as Record<string, unknown>).card : undefined;
      if (typeof card !== "string" || !card || card.length > 200 || !deps.network.choose(card)) {
        json(res, 400, appError("INVALID_VALUE", "no such network card on this PC now")); return;
      }
      json(res, 200, setupStatus(here));
      return;
    }
    if (path === "/setup/v1/ask" && req.method === "POST") {
      const input = readInput(await readBody(req));
      if (!input) { json(res, 400, appError("INVALID_VALUE", "link name, username and password")); return; }
      await deps.setup.ask(input.slug, input.username, input.password);
      json(res, 200, setupStatus(here));
      return;
    }
    // Check now (asks the cloud at once whether the owner switched to this PC) and Ask again (cancels the request): they answer the
    // status, so the same login as the status. Why: without one, anyone on the Wi-Fi read who asked for the PC, its network cards
    // and its unsent changes, and could cancel a staff member's request. Example: a customer on Riva's Wi-Fi
    if ((path === "/setup/v1/check" || path === "/setup/v1/start-over") && req.method === "POST"
        && !here && !deps.door && !(await mayReadStatus(req))) { json(res, 401, appError("LOGIN_AGAIN", "log in to see this PC")); return; }
    if (path === "/setup/v1/check" && req.method === "POST") { await deps.setup.check(); json(res, 200, setupStatus(here)); return; }
    if (path === "/setup/v1/start-over" && req.method === "POST") { deps.setup.startOver(); json(res, 200, setupStatus(here)); return; }
    // TRYING HYBRID AGAIN: the owner's own username and password (checked by the cloud) empty this PC; `confirm` once the
    // owner was told what never reached the cloud
    if (path === "/setup/v1/start-again" && req.method === "POST") {
      const raw = await readBody(req);
      const b = (raw && typeof raw === "object" ? raw : {}) as Record<string, unknown>;
      if (typeof b.username !== "string" || typeof b.password !== "string" || !b.username.trim() || !b.password
          || b.username.length > 100 || b.password.length > 200) {
        json(res, 400, appError("INVALID_VALUE", "username and password")); return;
      }
      await deps.setup.startAgain(b.username, b.password, b.confirm === true);
      json(res, 200, setupStatus(here));
      return;
    }
    // signing this PC out of its business: empties the PC and leaves it unpaired; when the business is already closed,
    // every login is refused by the database, so on this PC itself (`here`) no password is needed
    if (path === "/setup/v1/sign-out" && req.method === "POST") {
      const raw = await readBody(req);
      if (raw !== null && (typeof raw !== "object" || Array.isArray(raw))) {
        json(res, 400, appError("INVALID_VALUE", "invalid request")); return;
      }
      const b = (raw && typeof raw === "object" ? raw : {}) as Record<string, unknown>;
      const closed = deps.setup.status().stage === "closed";
      if (closed) {
        if (!here) { json(res, 403, appError("OWNER_ONLY", "sign out on this PC itself")); return; }
        await deps.setup.signOut({ confirm: b.confirm === true, here, address: tabletAddress(req) });
      } else {
        if (typeof b.username !== "string" || typeof b.password !== "string" || !b.username.trim() || !b.password
            || b.username.length > 100 || b.password.length > 200) {
          json(res, 400, appError("INVALID_VALUE", "username and password")); return;
        }
        await deps.setup.signOut({ username: b.username, password: b.password, confirm: b.confirm === true, here, address: tabletAddress(req) });
      }
      json(res, 200, setupStatus(here));
      return;
    }
    json(res, 404, appError("NOT_FOUND", "no such setup call"));
  }

  return async function handle(req: IncomingMessage, res: ServerResponse) {
    try {
      const path = pathOf(req);
      if (path === null) { json(res, 400, { code: "PGRST100", message: "this is not an address", details: null, hint: null }); return; }
      const url = new URL(req.url ?? "/", "http://shop-pc");
      // an address whose %-codes are broken ("%E0%A4%A") is refused with its own code, never "Something went wrong"
      // (CLEAR ERRORS): every table, function and photo path read below is decoded from it, so one check here covers
      // them all (a page or file address is the static files' own business: static.ts answers it as not found)
      if (/^\/(rest|storage)\/v1\//.test(path) && !decodable(path)) {
        if (path.startsWith("/storage/")) storageError(res, 400, "InvalidKey", "the address is not encoded correctly");
        else json(res, 400, { code: "PGRST100", message: "the address is not encoded correctly", details: null, hint: null });
        return;
      }
      // cloud mode: the database, logins and photos are the cloud's; this PC passes them on as they came (proxy.ts)
      const me0 = deps.identity();
      if (me0.mode === "cloud" && me0.ready && deps.cloud && passedOn(path)) {
        // a login this PC signed before the business moved back to the cloud: the cloud does not know it, so the app is told
        // to log in again here (with the cloud's own answer it would only show "Something went wrong"), whatever its times
        // say: one made with the clock fast, or out of date, is no use either (jwt.ts: signedHere)
        const bearer = /^Bearer (.+)$/.exec(req.headers.authorization ?? "")?.[1];
        if (bearer && signedHere(bearer, deps.key)) { json(res, 401, appError("LOGIN_AGAIN", "log in again")); return; }
        await passOn(req, res, { cloudUrl: deps.cloud.url, cloudKey: deps.cloud.key, slug: me0.slug });
        return;
      }
      if (path === "/functions/v1/staff-login") {
        if (req.method !== "POST") { json(res, 405, { code: "INVALID_VALUE" }); return; }
        await staffLogin(req, res);
        return;
      }
      if (path.startsWith("/setup/v1/")) { await setupCall(req, res, path); return; }
      // the printers this PC reaches (Printers page): any active staff member, who may read that page (it names the shop's machines)
      if (path === "/printers/v1/found" && req.method === "GET") {
        await staff(req);
        json(res, 200, deps.printers ? await deps.printers.found() : []);
        return;
      }
      // "Print test" (Printers page): the printer picked prints its name, so staff see which one it is; only who may change
      // the printers (manage_printers, as set_printer asks), since it uses the kitchen's paper
      if (path === "/printers/v1/test") {
        if (req.method !== "POST") { json(res, 405, appError("INVALID_VALUE", "not this way")); return; }
        await staff(req, "manage_printers");
        const test = readTest(await readBody(req));
        if (!test) { json(res, 400, appError("INVALID_VALUE", "a printer of this PC, a name, a line of text and 58 or 80 mm paper")); return; }
        try {
          if (!deps.printers) throw new Error("no printers");
          await deps.printers.send(test.id, escpos(drawTest(test, dotsOf(test.paper_mm))));
        } catch (e) {
          console.log(`print: the test on ${test.id} failed: ${(e as Error).message}`);
          json(res, 502, appError("PRINTER_NOT_REACHED", "the printer did not take the test")); return;
        }
        json(res, 200, {});
        return;
      }
      // the Online orders page's cards: app dishes the cloud approved that this PC's database then refused to put on a bill
      // (APPROVAL CHECK, orders.ts); a staff login only
      if (path === "/orders/v1/conflicts") {
        if (!me0.ready) { json(res, 409, appError("SHOP_PC_NOT_READY", "this shop PC is not ready yet")); return; }
        const claims = await staff(req);
        if (!deps.orders || deps.identity().mode === "cloud") { json(res, 200, []); return; }   // on the cloud no order waits for this PC
        if (req.method === "GET") { json(res, 200, await deps.orders.conflicts(claims)); return; }
        json(res, 405, appError("INVALID_VALUE", "not this way"));
        return;
      }
      if (path.startsWith("/rest/v1/")) {
        // LOCAL START RULE: refuse reads and calls while the PC is still unpaired or copying the database
        if (!me0.ready) { json(res, 409, appError("SHOP_PC_NOT_READY", "this shop PC is not ready yet")); return; }
        const claims = login(req);
        // a missing, changed or expired login: the app signs this device out and shows the login (STAFF TOKEN RULE)
        if (!claims) { json(res, 401, appError("LOGIN_AGAIN", "log in again")); return; }
        const rest = path.slice("/rest/v1/".length);
        if (rest.startsWith("rpc/")) {
          if (req.method !== "POST") { json(res, 405, { code: "PGRST100", message: "functions are called with POST", details: null, hint: null }); return; }
          await call(req, res, decodeURIComponent(rest.slice(4)), claims);
          return;
        }
        // RPC ONLY RULE: a table is read, never written; every change is a function call
        if (req.method !== "GET" && req.method !== "HEAD") { json(res, 405, appError("RPC_ONLY", "tables are changed only through functions")); return; }
        await read(req, res, decodeURIComponent(rest), url.searchParams, claims);
        return;
      }
      if (path.startsWith("/storage/v1/") && deps.photos) {
        if (!me0.ready) { json(res, 409, appError("SHOP_PC_NOT_READY", "this shop PC is not ready yet")); return; }
        await storageCall(req, res, path);
        return;
      }
      // the parts of a Supabase project this PC does not have: the owner's email login, live updates (photos: above)
      // error_code: where the email login's library reads the code
      if (/^\/(auth|storage|realtime|functions)\/v1\//.test(path)) { json(res, 404, { ...appError("CLOUD_ONLY", "not on the shop PC"), error_code: "CLOUD_ONLY" }); return; }
      if (req.method !== "GET" && req.method !== "HEAD") { json(res, 405, { code: "INVALID_VALUE" }); return; }
      // a page asked for before the PC is ready opens the setup page instead (the staff app's files are the same)
      const me = deps.identity();
      const isPage = !/\.[a-z0-9]+$/i.test(path);
      if (!me.ready && isPage && !path.startsWith("/setup")) { res.writeHead(302, { Location: "/setup/", "Cache-Control": "no-store" }).end(); return; }
      // before the owner's approval the PC does not know its business type: the neutral Fasolya icons (static.ts)
      serveApp(deps.appDir, me.type, req, res, path);
    } catch (e) {
      if (e === req.errored) return;   // the tablet itself went away while it was sending: nobody to answer, and nothing failed here
      if (unforeseen(e)) failed("a request", e);
      if (!res.headersSent) dbError(res, e);
      else res.destroy();
    }
  };
}
