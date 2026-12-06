// shop-pc/server/src/database/schema.ts — what the server knows about the local database, read once at start from pg_catalog
// (readable by every login): each table's columns and foreign keys (for the staff app's reads: rest.ts) and every function
// a staff login may run, by the database's own grants (for its function calls: rpc.ts). Names a request uses are checked against this, so no
// name that is not a real table, column, key or function ever reaches SQL.
import type { Query } from "./db.ts";

export type ForeignKey = { name: string; from: string; fromCols: string[]; to: string; toCols: string[] };
export type FnArg = { name: string; type: string; hasDefault: boolean };
/** How a function's answer is shaped, the way Supabase shapes it: void = no body, scalar = the value, row = one object,
 *  set = a list. */
export type FnShape = "void" | "scalar" | "row" | "set";
export type DbFunction = { name: string; args: FnArg[]; shape: FnShape };
export type Catalog = { columns: Map<string, Set<string>>; foreignKeys: ForeignKey[]; functions: Map<string, DbFunction[]> };

/** `functionNames`: only these functions; none = every function the staff login's role (authenticated) may run. */
export async function readCatalog(query: Query, functionNames?: readonly string[]): Promise<Catalog> {
  const columns = new Map<string, Set<string>>();
  const cols = await query(`SELECT c.relname AS t, a.attname AS c FROM pg_catalog.pg_class c
      JOIN pg_catalog.pg_attribute a ON a.attrelid = c.oid
     WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'v', 'm', 'p') AND a.attnum > 0 AND NOT a.attisdropped`);
  for (const r of cols.rows) {
    if (!columns.has(r.t)) columns.set(r.t, new Set());
    columns.get(r.t)!.add(r.c);
  }
  const fks = await query(`SELECT k.conname AS name, cf.relname AS "from", ct.relname AS "to",
      ARRAY(SELECT a.attname::text FROM unnest(k.conkey) WITH ORDINALITY u(n, i)
              JOIN pg_catalog.pg_attribute a ON a.attrelid = k.conrelid AND a.attnum = u.n ORDER BY u.i) AS "fromCols",
      ARRAY(SELECT a.attname::text FROM unnest(k.confkey) WITH ORDINALITY u(n, i)
              JOIN pg_catalog.pg_attribute a ON a.attrelid = k.confrelid AND a.attnum = u.n ORDER BY u.i) AS "toCols"
    FROM pg_catalog.pg_constraint k
    JOIN pg_catalog.pg_class cf ON cf.oid = k.conrelid JOIN pg_catalog.pg_class ct ON ct.oid = k.confrelid
   WHERE k.contype = 'f' AND k.connamespace = 'public'::regnamespace AND ct.relnamespace = 'public'::regnamespace`);
  const fns = await query(`SELECT p.proname AS name, p.proretset AS set, t.typname AS ret, t.typtype AS kind,
      p.pronargs AS nargs, p.pronargdefaults AS ndefaults,
      COALESCE(p.proargnames, '{}') AS names, COALESCE(p.proargmodes::text[], '{}') AS modes,
      ARRAY(SELECT pg_catalog.format_type(x, NULL) FROM unnest(p.proargtypes) WITH ORDINALITY u(x, i) ORDER BY u.i) AS types
    FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_type t ON t.oid = p.prorettype
   WHERE p.pronamespace = 'public'::regnamespace
     AND CASE WHEN $1::text[] IS NULL THEN pg_catalog.has_function_privilege('authenticated', p.oid, 'EXECUTE') ELSE p.proname = ANY($1) END`,
    [functionNames ?? null]);
  const functions = new Map<string, DbFunction[]>();
  for (const f of fns.rows) {
    const names: string[] = f.names, modes: string[] = f.modes;
    // input arguments only (modes i, b, v; no modes = all are inputs), in order; the last ndefaults have defaults
    const inputNames = modes.length ? names.filter((_, i) => modes[i] !== "o" && modes[i] !== "t") : names.slice(0, f.nargs);
    const args = (f.types as string[]).map((type, i) => ({ name: inputNames[i] ?? "", type, hasDefault: i >= f.nargs - f.ndefaults }));
    const shape: FnShape = f.ret === "void" ? "void" : f.set ? "set" : f.kind === "c" || f.ret === "record" ? "row" : "scalar";
    if (!functions.has(f.name)) functions.set(f.name, []);
    functions.get(f.name)!.push({ name: f.name, args, shape });
  }
  return { columns, foreignKeys: fks.rows, functions };
}
