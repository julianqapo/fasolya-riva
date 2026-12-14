// cloud/functions/payment-gateway/db.ts — the database as payment-gateway and payment-sweep reach it, as plain statements:
// postgres.ts gives it from Deno's client on the cloud (the database owner, SUPABASE_DB_URL), and the tests from Node's pg on
// the development copy of the cloud database (shared/services/supabase/dev-cloud.int.ts). Why a shape of our own: the same
// code then runs in both, so the tests try the function itself, not a copy of it.
/** Rows as the driver reads them: bigint and numeric as text, jsonb as objects. */
export type Rows = Record<string, unknown>[];
/** One statement with its values ($1, $2, …; jsonb values are sent as JSON text with a ::jsonb cast). */
export type Query = (text: string, params?: unknown[]) => Promise<Rows>;
/** One statement as the connected role, or several in one transaction (rolled back when `run` throws). */
export type Db = { query: Query; begin<T>(run: (query: Query) => Promise<T>): Promise<T> };
