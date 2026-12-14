// cloud/functions/payment-gateway/postgres.ts — the database for payment-gateway and payment-sweep on the cloud (db.ts): Deno's
// postgres client, connected as the database owner (SUPABASE_DB_URL, given by Supabase to every function). Only the two
// index.ts files import it, so the rest runs under Node in the tests.
import postgres from "npm:postgres@3.4.5";
import type { Db, Query, Rows } from "./db.ts";

export function cloudDb(): Db {
  const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { max: 1, prepare: false });
  const on = (s: postgres.Sql | postgres.TransactionSql): Query => async (text, params = []) =>
    [...(await s.unsafe(text, params as postgres.ParameterOrJSON<never>[]))] as Rows;
  return { query: on(sql), begin: <T,>(run: (q: Query) => Promise<T>) => sql.begin((tx) => run(on(tx))) as Promise<T> };
}
