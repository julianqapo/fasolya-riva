// shop-pc/server/src/server.ts — the shop PC's one web address (hybrid mode). It answers the same paths the Supabase
// project answers, so the staff app's Supabase adapter works unchanged when it is opened on this PC (services.container.ts
// picks this PC's own address):
//   POST /functions/v1/staff-login   the POS login, checked by the database and signed with the local key (LOCAL LOGIN RULE)
//   GET  /rest/v1/<table>            a table read (rest.ts), as the staff member's login, limited by RLS; the two tables
//                                    that exist only on the cloud are read there (orders.ts)
//   POST /rest/v1/rpc/<function>     a function call, allow-list only (rpc.ts, allowlist.ts); a failed one is written to
//                                    the developer's error log afterwards (errorlog.ts); approving an app order is done by
//                                    this PC itself, step by step (orders.ts)
//   everything else                  the staff app's files (static.ts)
// Every answer that is not a file is JSON shaped like Supabase's, so the app's error codes stay the same (ERROR LAYERS
// RULE: a database error's detail carries {"code": …}).
import type { IncomingMessage, ServerResponse } from "node:http";
import { randomUUID } from "node:crypto";
import type { Database } from "./db.ts";
import type { Catalog } from "./schema.ts";
import { verifyJwt, type Claims } from "./jwt.ts";
import { buildRead, RequestError } from "./rest.ts";
import { buildCall, pickFunction } from "./rpc.ts";
import { ALLOWED_FUNCTIONS, CLOUD_ONLY_FUNCTIONS } from "./allowlist.ts";
import { CLOUD_TABLES, OrderError, type Orders } from "./orders.ts";
import { CloudError } from "./cloud.ts";
import { serveApp } from "./static.ts";
import { logFailedCall, type DbFailure } from "./errorlog.ts";
import { claimsFor, readInput, signJwt } from "../../../cloud/functions/staff-login/login.ts";

/** orders: the hybrid online orders (orders.ts); missing while this PC has no cloud connection set up. */
export type Deps = { db: Database; catalog: Catalog; key: string; slug: string; type: string; appDir: string; orders?: Orders; now?: () => number };

const MAX_BODY = 1024 * 1024;   // a request body over 1 MB is refused unread: no screen sends anything near it
const ALLOWED = new Set(ALLOWED_FUNCTIONS);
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
      if (size > MAX_BODY) { reject(new RequestError(413, "PGRST100", "the request is too large")); req.destroy(); return; }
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

/** The tablet's address on the shop's network, as the connection itself shows it (never a header: LOGIN TRY LIMIT RULE
 *  point 6). An IPv4 address seen through IPv6 (::ffff:192.168.1.7) is written as plain IPv4. */
const tabletAddress = (req: IncomingMessage) => (req.socket.remoteAddress ?? "").replace(/^::ffff:(\d+\.\d+\.\d+\.\d+)$/, "$1");

/** A database error as Supabase's reader answers it: its SQLSTATE, message, detail and hint. */
function dbError(res: ServerResponse, e: unknown) {
  const err = e as { code?: string; message?: string; detail?: string; hint?: string };
  if (e instanceof RequestError) { json(res, e.status, { code: e.code, message: e.message, details: null, hint: null }); return; }
  if (e instanceof OrderError) { json(res, e.status, { ...appError(e.code, e.message), details: JSON.stringify({ code: e.code, ...e.extra }) }); return; }
  if (e instanceof CloudError) { json(res, e.status, appError(e.code, e.message)); return; }
  if (typeof err.code !== "string" || err.code.length !== 5) {
    console.error("request failed:", err.message);
    json(res, 500, appError("UNKNOWN", "the shop PC could not answer"));
    return;
  }
  json(res, err.code === "42501" ? 403 : 400, { code: err.code, message: err.message ?? "", details: err.detail ?? null, hint: err.hint ?? null });
}

export function createHandler(deps: Deps) {
  const now = deps.now ?? (() => Math.floor(Date.now() / 1000));

  const login = (req: IncomingMessage): Claims | null => {
    const auth = req.headers.authorization ?? "";
    return auth.startsWith("Bearer ") ? verifyJwt(auth.slice(7), deps.key, now()) : null;
  };

  async function staffLogin(req: IncomingMessage, res: ServerResponse) {
    const input = readInput(await readBody(req));
    if (!input) { json(res, 400, { code: "INVALID_VALUE" }); return; }
    // this PC serves one business only: another link name gets the same answer as a wrong password (LOGIN TRY LIMIT
    // RULE point 5), and its tries are never counted against this business's logins
    if (input.slug !== deps.slug) { json(res, 401, { code: "WRONG_LOGIN", retry_after: null }); return; }
    const address = tabletAddress(req);
    const answer = await deps.db.asLogin("fasolya_login", {}, async (query) =>
      (await query("SELECT public.check_staff_password($1, $2, $3, $4::inet) AS r", [input.slug, input.username, input.password, address])).rows[0].r) as
      { ok: boolean; id_business?: number; id_staff?: number; is_admin?: boolean; code?: string; retry_after?: string };
    if (!answer.ok) { json(res, 401, { code: answer.code ?? "WRONG_LOGIN", retry_after: answer.retry_after ?? null }); return; }
    const claims = claimsFor(Number(answer.id_business), Number(answer.id_staff), now(), randomUUID());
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
    if (CLOUD_ONLY.has(name)) { json(res, 409, appError("CLOUD_ONLY", `${name} exists only on the cloud`)); return; }
    if (name === "approve_online_order_cloud") {
      // approving an app order in hybrid: this PC does the steps itself (orders.ts, RELAYED_FUNCTIONS)
      if (!deps.orders) throw new CloudError("CLOUD_NOT_PAIRED", 502);
      const body = await readBody(req);
      if (!body || typeof body !== "object" || Array.isArray(body)) throw new RequestError(400, "PGRST102", "the body must be a JSON object");
      json(res, 200, await deps.orders.approve(claims, body as Record<string, unknown>));
      return;
    }
    const candidates = ALLOWED.has(name) ? deps.catalog.functions.get(name) : undefined;
    if (!candidates?.length) { json(res, 404, { code: "PGRST202", message: `no function "${name.slice(0, 64)}" may be called here`, details: null, hint: null }); return; }
    const body = await readBody(req);
    if (!body || typeof body !== "object" || Array.isArray(body)) throw new RequestError(400, "PGRST102", "the body must be a JSON object");
    const c = buildCall(pickFunction(candidates, body as Record<string, unknown>), body as Record<string, unknown>);
    let out: string | undefined;
    try {
      out = await deps.db.asLogin("authenticated", claims, async (query) => (await query(c.sql, c.params)).rows[0]?.body as string | undefined);
    } catch (e) {
      // the database undid the call; now it is logged in a transaction of its own (WHO LOGS A FAILED ACTION)
      const err = e as { code?: unknown };
      if (typeof err.code === "string" && err.code.length === 5) await logFailedCall(deps.db, name, body, claims, e as DbFailure);
      throw e;
    }
    if (c.shape === "void") { res.writeHead(204, { "Cache-Control": "no-store" }).end(); return; }
    json(res, 200, out ?? "null");
  }

  return async function handle(req: IncomingMessage, res: ServerResponse) {
    try {
      const url = new URL(req.url ?? "/", "http://shop-pc");
      const path = url.pathname;
      if (path === "/functions/v1/staff-login") {
        if (req.method !== "POST") { json(res, 405, { code: "INVALID_VALUE" }); return; }
        await staffLogin(req, res);
        return;
      }
      if (path.startsWith("/rest/v1/")) {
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
      // the parts of a Supabase project this PC does not have: the owner's email login, photo storage, live updates
      if (/^\/(auth|storage|realtime|functions)\/v1\//.test(path)) { json(res, 404, appError("CLOUD_ONLY", "not on the shop PC")); return; }
      if (req.method !== "GET" && req.method !== "HEAD") { json(res, 405, { code: "INVALID_VALUE" }); return; }
      serveApp(deps.appDir, deps.type, req, res, path);
    } catch (e) {
      if (!res.headersSent) dbError(res, e);
      else res.destroy();
    }
  };
}
