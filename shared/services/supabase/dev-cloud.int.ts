// shared/services/supabase/dev-cloud.int.ts — for the service tests of the cloud-only parts only (NO DUMMY DATA RULE, CLAUDE.md
// section 0): the development copy of the CLOUD database (fasolya_dev_cloud, built by cloud/scripts/dev-setup.sh: Riva and
// Adam with the same ids) answered at the paths of a Supabase project, so a service under test runs exactly as the apps run
// on the cloud: table reads (rest.ts) and function calls (rpc.ts) as the login, with its claims, under the database's own
// grants and RLS; the customer API (cloud/functions/customer-api: its own readCall and error log); the staff login
// (cloud/functions/staff-login: check_staff_password as fasolya_login, claimsFor); the payment-gateway function itself
// (cloud/functions/payment-gateway/handler.ts, with the providers' real test servers). The rows are real: made by the real
// functions, read back from the real tables.
// The one stand-in is Supabase Auth's email code: a test cannot read a mailbox, so the code "sent" is kept here for the test
// to type (codeFor), as the person would read it from the email. The login it gives is made the way Supabase makes it:
// an auth.users row, and the claims passed through the database's own custom_access_token_hook (the owner's id_business
// and id_staff). Live updates (Realtime) and file storage are not answered.
// Needs FASOLYA_DEV_CLOUD_URL (the database owner of fasolya_dev_cloud); tests are skipped without it.
import { createServer, type IncomingMessage, type ServerResponse } from "node:http";
import { createHmac, randomInt, randomUUID, timingSafeEqual } from "node:crypto";
import pg from "pg";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { readCatalog, type Catalog } from "../../../shop-pc/server/src/database/schema.ts";
import { buildRead, RequestError } from "../../../shop-pc/server/src/tablets/rest.ts";
import { buildCall, pickFunction } from "../../../shop-pc/server/src/tablets/rpc.ts";
import { claimsFor, readInput, readServerSecret, serverClaimsFor } from "../../../cloud/functions/staff-login/login.ts";
import { businessOf, codeOf, customerOf, loggableInputs, loggableMessage, personLogin, readCall, severityOf } from "../../../cloud/functions/customer-api/api.ts";
import { paymentGateway } from "../../../cloud/functions/payment-gateway/handler.ts";
import type { Db } from "../../../cloud/functions/payment-gateway/db.ts";

const DB_URL = process.env.FASOLYA_DEV_CLOUD_URL;
/** The `skip` of every test that needs the development cloud database. */
export const cloudSkip: string | false = !DB_URL ? "set FASOLYA_DEV_CLOUD_URL (cloud/scripts/dev-setup.sh)" : false;
const KEY = `dev-cloud-${randomUUID()}`;   // this run's signing key: a login made by one run means nothing to the next
const PUBLISHABLE = "dev-cloud-publishable";
const HOUR = 3600;

type Role = "authenticated" | "anon" | "fasolya_login";
type Claims = Record<string, unknown> & { sub?: string; email?: string; exp: number };

export type DevCloud = {
  /** The project's address and publishable key, as the apps are given them. */
  url: string; publishableKey: string;
  /** The database owner's connection, for reading what was saved. */
  admin: pg.Client;
  /** The cloud functions' own connection (the database owner, as Supabase's SUPABASE_DB_URL), as payment-gateway and
   *  payment-sweep take it (cloud/functions/payment-gateway/db.ts). */
  functionsDb: Db;
  /** A client logged in as Riva's (1) or Adam's (2) owner with an email code entered just now. */
  owner(idBusiness?: 1 | 2): Promise<SupabaseClient>;
  /** That owner's login itself, as a page sends it to a cloud function (Authorization: Bearer). */
  ownerToken(idBusiness?: 1 | 2): Promise<string>;
  /** A client logged in through the real staff login (cloud/functions/staff-login) with this username and password. */
  login(slug: string, username: string, password: string): Promise<SupabaseClient>;
  /** The business's waiter (password from cloud/scripts/dev-setup.sh). */
  waiter(slug?: "riva" | "adam"): Promise<SupabaseClient>;
  /** The last code "emailed" to this address: what the person reads in their mailbox. */
  codeFor(email: string): string | undefined;
  /** The language kept on this email's login (user_metadata.language), the one its code emails are written in. */
  languageFor(email: string): string | undefined;
  close(): Promise<void>;
};

const sign = (claims: object) => {
  const part = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
  const head = part({ alg: "HS256", typ: "JWT" }), body = part(claims);
  return `${head}.${body}.${createHmac("sha256", KEY).update(`${head}.${body}`).digest("base64url")}`;
};
const verify = (token: string): Claims | null => {
  const [head, body, sig] = token.split(".");
  if (!sig) return null;
  const want = createHmac("sha256", KEY).update(`${head}.${body}`).digest(), got = Buffer.from(sig, "base64url");
  if (got.length !== want.length || !timingSafeEqual(got, want)) return null;
  const c = JSON.parse(Buffer.from(body, "base64url").toString("utf8")) as Claims;
  return c.exp > Date.now() / 1000 ? c : null;
};
const json = (res: ServerResponse, status: number, body: unknown) => {
  res.writeHead(status, { "Content-Type": "application/json", "Cache-Control": "no-store" });
  res.end(body === undefined ? undefined : typeof body === "string" ? body : JSON.stringify(body));
};
const readBody = async (req: IncomingMessage) => {
  const chunks: Buffer[] = [];
  for await (const c of req) chunks.push(c as Buffer);
  const text = Buffer.concat(chunks).toString("utf8");
  return text ? JSON.parse(text) : null;
};

/** The address of the page that called, as PostgREST hands it to the database (request.headers): a browser always sends its
 *  page's address; a test has no page, so it calls from the staff app's development address (CLAUDE.md section 1), where
 *  register_business reads the business type, unless it says another (an "origin" header). */
const BROWSER_ORIGIN = "http://restaurant.localhost:3100";
const originOf = (req: { headers: Record<string, string | string[] | undefined> }) => String(req.headers.origin ?? BROWSER_ORIGIN);

export async function startDevCloud(): Promise<DevCloud> {
  const pool = new pg.Pool({ connectionString: DB_URL, max: 6 });
  const admin = new pg.Client({ connectionString: DB_URL });
  await admin.connect();
  /** One request: its own transaction, as the login's role with its claims, the way PostgREST runs it on Supabase. */
  const asLogin = async <T,>(role: Role, claims: object, run: (q: pg.PoolClient) => Promise<T>, origin = BROWSER_ORIGIN): Promise<T> => {
    const c = await pool.connect();
    try {
      await c.query("BEGIN");
      await c.query(`SET LOCAL ROLE ${role}`);   // one of three fixed names, never a request value
      await c.query("SELECT pg_catalog.set_config('request.jwt.claims', $1, true), pg_catalog.set_config('request.headers', $2, true)",
        [JSON.stringify(claims), JSON.stringify({ origin })]);
      const out = await run(c);
      await c.query("COMMIT");
      return out;
    } catch (e) { await c.query("ROLLBACK").catch(() => undefined); throw e; } finally { c.release(); }
  };
  // every function a login may call: the database's own grants decide, as on Supabase
  const names = (await admin.query(`SELECT DISTINCT p.proname AS n FROM pg_catalog.pg_proc p WHERE p.pronamespace = 'public'::regnamespace
     AND (pg_catalog.has_function_privilege('authenticated', p.oid, 'EXECUTE') OR pg_catalog.has_function_privilege('anon', p.oid, 'EXECUTE'))`)).rows.map((r) => r.n as string);
  const catalog: Catalog = await readCatalog((t, p) => admin.query(t, p), names);

  // the cloud functions' own connection: payment-gateway (answered below, its own code) and payment-sweep (run by its tests)
  const functionsDb: Db = {
    query: async (text, params = []) => (await pool.query(text, params)).rows,
    begin: async (run) => {
      const c = await pool.connect();
      try {
        await c.query("BEGIN");
        const out = await run(async (text, params = []) => (await c.query(text, params)).rows);
        await c.query("COMMIT");
        return out;
      } catch (e) { await c.query("ROLLBACK").catch(() => undefined); throw e; } finally { c.release(); }
    },
  };
  // set once the server listens: the function calls the database's functions at this project's own address
  let payments: ((req: Request) => Promise<Response>) | null = null;

  const codes = new Map<string, string>();
  // each login's user_metadata, by email, as Supabase keeps it: set by a code request only when it makes the login, merged
  // by a PUT to /auth/v1/user (the code emails read its language: cloud/email-templates/README.md)
  const meta = new Map<string, Record<string, unknown>>();
  /** A Supabase login for this email: its auth.users row, and the claims the database's access token hook gives. */
  const session = async (email: string) => {
    const user = (await admin.query(`INSERT INTO auth.users (id, email, email_confirmed_at) VALUES (gen_random_uuid(), $1, now())
      ON CONFLICT (email) DO UPDATE SET email_confirmed_at = COALESCE(auth.users.email_confirmed_at, now()) RETURNING id`, [email])).rows[0].id as string;
    const now = Math.floor(Date.now() / 1000);
    const base = { sub: user, email, role: "authenticated", aud: "authenticated", iat: now, exp: now + HOUR, session_id: randomUUID(),
      amr: [{ method: "otp", timestamp: now }] };
    const claims = (await admin.query("SELECT public.custom_access_token_hook($1) -> 'claims' AS c",
      [{ user_id: user, claims: base, authentication_method: "otp" }])).rows[0].c;
    return { access_token: sign(claims), token_type: "bearer", expires_in: HOUR, expires_at: now + HOUR, refresh_token: randomUUID(),
      user: { id: user, aud: "authenticated", role: "authenticated", email, email_confirmed_at: new Date().toISOString(), app_metadata: {}, user_metadata: meta.get(email) ?? {},
        created_at: new Date().toISOString() } };
  };
  const refreshes = new Map<string, string>();   // refresh token → email

  const pgError = (res: ServerResponse, e: unknown) => {
    if (e instanceof RequestError) { json(res, e.status, { code: e.code, message: e.message, details: null, hint: null }); return; }
    const err = e as { code?: string; message?: string; detail?: string; hint?: string };
    json(res, err.code === "42501" ? 403 : 400, { code: err.code, message: err.message ?? "", details: err.detail ?? null, hint: err.hint ?? null });
  };

  const server = createServer(async (req, res) => {
    const url = new URL(req.url ?? "/", "http://x"), path = url.pathname;
    const bearer = String(req.headers.authorization ?? "").replace(/^Bearer\s+/i, "");
    const claims = bearer && bearer !== PUBLISHABLE ? verify(bearer) : null;
    try {
      // Supabase Auth, email code only (the stand-in: see the file header)
      if (path === "/auth/v1/otp") {
        const b = await readBody(req), email = String(b.email).toLowerCase();
        const known = (await admin.query("SELECT 1 FROM auth.users WHERE email = $1", [email])).rowCount;
        if (!known && !meta.has(email)) meta.set(email, { ...(b.data ?? {}) });   // only a new login takes the request's data
        codes.set(email, String(randomInt(100000, 1000000)));
        json(res, 200, {});
        return;
      }
      if (path === "/auth/v1/verify") {
        const b = await readBody(req), email = String(b.email).toLowerCase();
        if (!codes.has(email) || codes.get(email) !== String(b.token)) {
          json(res, 403, { code: 403, error_code: "otp_expired", msg: "Token has expired or is invalid" });
          return;
        }
        codes.delete(email);
        const s = await session(email);
        refreshes.set(s.refresh_token, email);
        json(res, 200, s);
        return;
      }
      if (path === "/auth/v1/token" && url.searchParams.get("grant_type") === "refresh_token") {
        const email = refreshes.get(String((await readBody(req))?.refresh_token));
        if (!email) { json(res, 400, { code: 400, error_code: "refresh_token_not_found", msg: "Invalid Refresh Token" }); return; }
        const s = await session(email);
        refreshes.set(s.refresh_token, email);
        json(res, 200, s);
        return;
      }
      if (path === "/auth/v1/user") {
        if (!claims) { json(res, 401, { code: 401, error_code: "bad_jwt", msg: "invalid JWT" }); return; }
        const email = String(claims.email).toLowerCase();
        if (req.method === "PUT") {
          const b = await readBody(req);
          if (b?.data) meta.set(email, { ...(meta.get(email) ?? {}), ...b.data });
        }
        json(res, 200, { id: claims.sub, aud: "authenticated", role: "authenticated", email: claims.email, app_metadata: {}, user_metadata: meta.get(email) ?? {} });
        return;
      }
      if (path === "/auth/v1/logout") { res.writeHead(204).end(); return; }

      // the staff login: cloud/functions/staff-login, step for step
      if (path === "/functions/v1/staff-login") {
        const body = await readBody(req), secret = readServerSecret(body);
        if (secret) {   // a shop PC asks for its logins (SHOP PC SECRET RULE)
          const pc = await asLogin("fasolya_login", {}, async (q) => (await q.query("SELECT public.check_local_server($1) AS r", [secret])).rows[0].r);
          if (!pc.ok) { json(res, 403, { code: pc.code, slug: pc.slug, asked_by: pc.asked_by, asked_at: pc.asked_at }); return; }
          const of = (kind: "server" | "sync") => serverClaimsFor(Number(pc.id_business), pc.id_local_server, kind, Math.floor(Date.now() / 1000), randomUUID());
          json(res, 200, { server_token: sign(of("server")), sync_token: sign(of("sync")), expires_at: of("server").exp, id_business: pc.id_business, slug: pc.slug,
            type: pc.type, sync_type: pc.sync_type, switch_requested_to: pc.switch_requested_to ?? null });
          return;
        }
        const input = readInput(body);
        if (!input) { json(res, 400, { code: "INVALID_VALUE" }); return; }
        const answer = await asLogin("fasolya_login", {}, async (q) => (await q.query(
          "SELECT public.check_staff_password($1, $2, $3, '127.0.0.1'::inet) AS r", [input.slug, input.username, input.password])).rows[0].r);
        if (!answer.ok) { json(res, 401, { code: answer.code ?? "WRONG_LOGIN", retry_after: answer.retry_after ?? null }); return; }
        const c = claimsFor(Number(answer.id_business), Number(answer.id_staff), Math.floor(Date.now() / 1000), randomUUID());
        json(res, 200, { token: sign(c), expires_at: c.exp, is_admin: !!answer.is_admin });
        return;
      }
      // the customer API: cloud/functions/customer-api, step for step (the write as the customer, a refusal logged after)
      if (path === "/functions/v1/customer-api") {
        if (!claims) { json(res, 401, { message: "no login", details: JSON.stringify({ code: "NO_PERMISSION" }) }); return; }
        if (!personLogin(`Bearer ${bearer}`)) { json(res, 403, { message: "not a customer's login", details: JSON.stringify({ code: "NO_PERMISSION" }) }); return; }
        const call = readCall(await readBody(req));
        if (!call) { json(res, 400, { message: "not a customer write", details: JSON.stringify({ code: "INVALID_VALUE" }) }); return; }
        const c = buildCall(pickFunction(catalog.functions.get(call.fn) ?? [], call.args), call.args);
        try {
          const out = await asLogin("authenticated", claims, async (q) => (await q.query(c.sql, c.params)).rows[0]?.body as string | undefined, originOf(req));
          json(res, 200, out ?? "null");
        } catch (e) {
          const err = e as { code?: string; message?: string; detail?: string };
          await admin.query(`SELECT public.log_system_error($1, 'api', $2, $3, $4, $5::public.error_severity, NULL, NULL, NULL, $6::uuid)`,
            [businessOf(call.args), codeOf({ code: err.code, details: err.detail }), loggableMessage(err.message), { function: call.fn, inputs: loggableInputs(call.args) },
              severityOf(err.code), customerOf(`Bearer ${bearer}`)]);
          json(res, 400, { message: err.message, details: err.detail ?? null, code: err.code ?? null });
        }
        return;
      }
      // the payment-gateway cloud function: its own code (handler.ts), on this database, the providers' real test servers
      if (path === "/functions/v1/payment-gateway" && payments) {
        const headers = Object.entries(req.headers).flatMap(([k, v]) => (v === undefined ? [] : [[k, String(v)] as [string, string]]));
        const chunks: Buffer[] = [];
        for await (const c of req) chunks.push(c as Buffer);
        const r = await payments(new Request(`http://127.0.0.1${path}`, { method: req.method, headers,
          body: req.method === "POST" || req.method === "PUT" ? Buffer.concat(chunks) : undefined }));
        res.writeHead(r.status, Object.fromEntries(r.headers));
        res.end(Buffer.from(await r.arrayBuffer()));
        return;
      }
      if (path.startsWith("/rest/v1/")) {
        if (bearer && bearer !== PUBLISHABLE && !claims) { json(res, 401, { code: "PGRST301", message: "JWT expired", details: null, hint: null }); return; }
        const role: Role = claims ? "authenticated" : "anon", rest = decodeURIComponent(path.slice("/rest/v1/".length));
        if (rest.startsWith("rpc/")) {
          const name = rest.slice(4), candidates = catalog.functions.get(name);
          if (!candidates?.length) { json(res, 404, { code: "PGRST202", message: `no function "${name}"`, details: null, hint: null }); return; }
          const body = (await readBody(req)) ?? {};
          const c = buildCall(pickFunction(candidates, body), body);
          const out = await asLogin(role, claims ?? { role: "anon" }, async (q) => (await q.query(c.sql, c.params)).rows[0]?.body as string | undefined, originOf(req));
          if (c.shape === "void") { res.writeHead(204).end(); return; }
          json(res, 200, out ?? "null");
          return;
        }
        if (req.method !== "GET" && req.method !== "HEAD") { json(res, 405, { code: "RPC_ONLY", message: "tables are changed only through functions" }); return; }
        const r = buildRead(catalog, rest, url.searchParams, /count=/.test(String(req.headers.prefer ?? "")));
        const { body, total } = await asLogin(role, claims ?? { role: "anon" }, async (q) => ({ body: (await q.query(r.sql, r.params)).rows[0].body as string,
          total: r.countSql ? Number((await q.query(r.countSql, r.params)).rows[0].n) : null }));
        const rows = JSON.parse(body) as unknown[];
        res.setHeader("Content-Range", `${rows.length ? `${r.offset}-${r.offset + rows.length - 1}` : "*"}/${total ?? "*"}`);
        if (String(req.headers.accept ?? "").startsWith("application/vnd.pgrst.object+json")) {
          if (rows.length !== 1) { json(res, 406, { code: "PGRST116", message: "JSON object requested, multiple (or no) rows returned", details: null, hint: null }); return; }
          json(res, 200, rows[0]);
          return;
        }
        json(res, 200, req.method === "HEAD" ? undefined : body);
        return;
      }
      json(res, 404, { code: "NOT_HERE", message: `${path} is not answered by the development cloud` });
    } catch (e) { if (!res.headersSent) pgError(res, e); else res.destroy(); }
  });
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
  // this computer takes test payments (testPaymentsAllowed), and knows no provider's live server
  payments = paymentGateway({ db: functionsDb, url: base, anon: PUBLISHABLE, live: {}, testPayments: true });
  const client = (token: string) => createClient(base, PUBLISHABLE, { accessToken: async () => token });
  const login = async (slug: string, username: string, password: string) => {
    const r = await fetch(`${base}/functions/v1/staff-login`, { method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ slug, username, password }) });
    if (r.status !== 200) throw new Error(`${username} login failed: ${await r.text()}`);
    return client((await r.json()).token);
  };
  const ownerToken = async (idBusiness = 1) => {
    const email = (await admin.query("SELECT email FROM public.business WHERE id = $1", [idBusiness])).rows[0].email as string;
    return (await session(email)).access_token;
  };
  return {
    url: base, publishableKey: PUBLISHABLE, admin, functionsDb,
    owner: async (idBusiness = 1) => client(await ownerToken(idBusiness)),
    ownerToken,
    login,
    waiter: (slug = "riva") => login(slug, "waiter", "Waiter#2026"),
    codeFor: (email) => codes.get(email.trim().toLowerCase()),
    languageFor: (email) => meta.get(email.trim().toLowerCase())?.language as string | undefined,
    async close() { server.close(); await pool.end(); await admin.end(); },
  };
}
