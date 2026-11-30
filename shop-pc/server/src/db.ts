// shop-pc/server/src/db.ts — the server's connections to the local PostgreSQL (design notes, Database Connections): a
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

export type Database = {
  asLogin<T>(role: LoginRole, claims: object, run: (query: Query) => Promise<T>): Promise<T>;
  /** Catalog reads at start (pg_catalog is readable by every login). */
  catalog: Query;
  close(): Promise<void>;
};

export function openDatabase(url: string): Database {
  const pool = new pg.Pool({ connectionString: url, max: 8, idleTimeoutMillis: 30_000 });
  // a broken idle connection must not stop the program; the next request gets a fresh one
  pool.on("error", (e) => console.error("database connection lost:", e.message));
  return {
    async asLogin(role, claims, run) {
      const client = await pool.connect();
      try {
        await client.query("BEGIN");
        // the role is one of three fixed names, never a request value
        await client.query(SET_ROLE[role]);
        await client.query("SELECT pg_catalog.set_config('request.jwt.claims', $1, true), pg_catalog.set_config('statement_timeout', '10s', true)",
          [JSON.stringify(claims)]);
        const result = await run((text, params) => client.query(text, params));
        await client.query("COMMIT");
        return result;
      } catch (e) {
        await client.query("ROLLBACK").catch(() => undefined);
        throw e;
      } finally {
        client.release();
      }
    },
    catalog: (text, params) => pool.query(text, params),
    close: () => pool.end(),
  };
}
