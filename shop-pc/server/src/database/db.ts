// shop-pc/server/src/database/db.ts — the server's connections to the local PostgreSQL (design notes, Database Connections): a
// small pool for requests. Every request runs in its own transaction as a login role, with the login's claims set the way
// Supabase sets them (the JWT claims shim, CLAUDE.md section 2), so the same RLS policies and functions decide on both
// servers. The pool's own login (fasolya_server, NOINHERIT: setup.ts) has no rights of its own.
import pg from "pg";

export type Query = (text: string, params?: unknown[]) => Promise<pg.QueryResult>;
/** authenticated: a staff request; fasolya_login: the login check (LOGIN TRY LIMIT RULE); fasolya_local_server: what the
 *  program does itself, e.g. logging a failed call (WHO LOGS A FAILED ACTION). */
export type LoginRole = "authenticated" | "fasolya_login" | "fasolya_local_server";
const SET_ROLE: Record<LoginRole, string> = {
  authenticated: "SET LOCAL ROLE authenticated",
  fasolya_login: "SET LOCAL ROLE fasolya_login",
  fasolya_local_server: "SET LOCAL ROLE fasolya_local_server",
};

/** PostgreSQL did not answer, or went away in the middle: it restarts for its fixes, crashed, or takes no more connections. The tablet
 *  gets its own message (DATABASE_AWAY, server.ts); what went wrong is in `message`. */
export class DatabaseAway extends Error {
  readonly code: "DATABASE_AWAY" | "DATABASE_BUSY" = "DATABASE_AWAY";
  constructor(cause: unknown) { super(cause instanceof Error && cause.message ? cause.message : String((cause as { code?: unknown } | null)?.code ?? cause)); }
}

/** PostgreSQL is there but busy: every connection is at work on other requests for longer than a request may wait, or a quick
 *  check ran out of its time. A DatabaseAway in everything the program does with it (it waits, it is tried again, it never logs
 *  a person out); only its code and words differ (DATABASE_BUSY: "busy, try again in a moment"). Why its own code (CLEAR
 *  ERRORS): "not answering" made Riva restart a PC that was only printing and syncing on a Friday night. */
export class DatabaseBusy extends DatabaseAway {
  override readonly code = "DATABASE_BUSY";
}

/** How long a request waits for one of the pool's connections (one at work, or a new one PostgreSQL has not answered yet). */
export const CONNECT_MS = 5_000;
const POOL_SIZE = 8;

/** The failure as DatabaseAway when it says the database is gone, also from a connection of its own (openClient), else null. */
export function asAway(e: unknown): DatabaseAway | null {
  if (e instanceof DatabaseAway) return e;
  const code = String((e as { code?: unknown } | null)?.code ?? "");
  return /^(57P0|08|ECONN)/.test(code) || /^(Connection terminated|Client has encountered a connection error)/.test(e instanceof Error ? e.message : "") ? new DatabaseAway(e) : null;
}

export type Database = {
  /** `limitMs`: how long one statement may take; 10 seconds, so a person never waits longer. Only background work that reads a
   *  whole business asks for more (sync.ts). */
  asLogin<T>(role: LoginRole, claims: object, run: (query: Query) => Promise<T>, limitMs?: number): Promise<T>;
  /** Catalog reads at start (pg_catalog is readable by every login). */
  catalog: Query;
  close(): Promise<void>;
};

/** A connection of its own (migrations, the copy, the live updates, the sync lock). Every one is opened here, never with
 *  `new pg.Client` (connections.test.ts). Why: pg reports a lost connection (PostgreSQL restarting for its fixes,
 *  a crash) as an 'error' event, and with no listener Node stops the whole program: every tablet loses the shop PC. The
 *  query in flight still fails as usual; `onLost` lets its owner react (connect again, take its lock again). */
export function openClient(url: string, onLost?: (e: Error) => void): pg.Client {
  const c = new pg.Client({ connectionString: url });
  c.on("error", onLost ?? ((e) => console.error("database connection lost:", e.message)));
  return c;
}

/** `loginNow`: the time in seconds the logins are signed with (clock.ts, point 5). Given to every transaction as app.login_now, so a
 *  logout is dated with the same clock (fn_login_time, STAFF TOKEN RULE). Example: the PC's clock a day ahead, a new password
 *  logged its own person out until the next day. */
/** `connectMs`: CONNECT_MS (tests: shorter). Why a limit: without one a request waited for a connection as long as the system
 *  tried, up to 2 minutes when a firewall dropped the database's packets, and the tablet spun with no message (CLAUDE.md
 *  section 9: every request has a timeout). Ran out with every connection at work: DATABASE_BUSY; else DATABASE_AWAY. */
export function openDatabase(url: string, loginNow?: () => number, connectMs = CONNECT_MS): Database {
  const pool = new pg.Pool({ connectionString: url, max: POOL_SIZE, idleTimeoutMillis: 30_000, connectionTimeoutMillis: connectMs });
  // the connections a request holds now: only connected ones count, so a connection PostgreSQL never answered is "away", not "busy"
  let inUse = 0;
  pool.on("acquire", () => { inUse++; });
  pool.on("release", () => { inUse--; });
  // each connection listens for its own loss from the moment it is made, waiting or in use: the pool stops listening to the
  // ones a request is using, and PostgreSQL restarting in the middle of one order then stopped the whole program. The
  // request in flight fails as usual, and the next one gets a fresh connection
  pool.on("connect", (c) => c.on("error", (e) => console.error("database connection lost:", e.message)));
  pool.on("error", () => undefined);   // the pool repeats the loss of a waiting one: already said above
  return {
    async asLogin(role, claims, run, limitMs = 10_000) {
      const client = await pool.connect().catch((e: unknown) => { throw inUse >= POOL_SIZE ? new DatabaseBusy(e) : new DatabaseAway(e); });
      try {
        await client.query("BEGIN");
        // the role is one of three fixed names, never a request value
        await client.query(SET_ROLE[role]);
        await client.query(`SELECT pg_catalog.set_config('request.jwt.claims', $1, true), pg_catalog.set_config('statement_timeout', $2, true),
          pg_catalog.set_config('app.login_now', $3, true)`, [JSON.stringify(claims), String(limitMs), loginNow ? new Date(loginNow() * 1000).toISOString() : ""]);
        const result = await run((text, params) => client.query(text, params));
        await client.query("COMMIT");
        return result;
      } catch (e) {
        // not even the undo is answered: the connection itself is gone, so PostgreSQL undid the work (or, lost at the very end, kept it:
        // the same request key then saves nothing twice)
        const answers = await client.query("ROLLBACK").then(() => true, () => false);
        throw answers ? e : new DatabaseAway(e);
      } finally {
        client.release();
      }
    },
    catalog: (text, params) => pool.query(text, params),
    close: () => pool.end(),
  };
}
