// shared/services/supabase/rpc.ts — the two ways every cloud service talks to the database: `call` runs a database
// function (every write: RPC ONLY RULE) and `rows` runs a read (its RLS read policy limits it to the login's business).
// Both give up after 10 seconds (TIMEOUT), turn a failure into a DbError with the database's own code (ERROR LAYERS
// RULE), and sign the device out when the login is no longer valid (LOGIN_AGAIN, STAFF_INACTIVE: STAFF TOKEN RULE).
import type { SupabaseClient } from "@supabase/supabase-js";
import { DbError, withTimeout } from "../errors.ts";
import { toDbError } from "./errors.ts";

export type Caller = {
  call: <R = Record<string, unknown>>(fn: string, args: Record<string, unknown>) => Promise<R>;
  rows: <R>(query: PromiseLike<{ data: unknown; error: unknown }>) => Promise<R>;
};

export function caller(client: SupabaseClient, onLoginGone: (code: string) => void): Caller {
  const fail = (e: unknown) => {
    const err = e instanceof DbError ? e : toDbError(e as never);
    if (err.code === "LOGIN_AGAIN" || err.code === "STAFF_INACTIVE") onLoginGone(err.code);
    return err;
  };
  return {
    async call(fn, args) {
      const { data, error } = await withTimeout(Promise.resolve(client.rpc(fn, args)));
      if (error) throw fail(error);
      return data as never;
    },
    async rows(query) {
      const { data, error } = await withTimeout(Promise.resolve(query));
      if (error) throw fail(error);
      return data as never;
    },
  };
}
