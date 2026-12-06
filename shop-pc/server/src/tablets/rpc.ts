// shop-pc/server/src/tablets/rpc.ts — answers the staff app's function calls (POST /rest/v1/rpc/<name>, every write: RPC ONLY
// RULE) the way Supabase does: the JSON body's keys are the function's input names. Only functions in the catalog are
// called: those the database grants to staff logins (schema.ts); the database's own grants and checks decide the rest.
import type { DbFunction } from "../database/schema.ts";
import { RequestError } from "./rest.ts";

export type Call = { sql: string; params: unknown[]; shape: DbFunction["shape"] };

/** The one function of that name whose inputs fit the body: every key is one of its inputs, and every input without a
 *  default is given. None, or two, is refused: a call is never matched by guessing. */
export function pickFunction(candidates: DbFunction[], body: Record<string, unknown>): DbFunction {
  const keys = Object.keys(body);
  const fits = candidates.filter((f) =>
    keys.every((k) => f.args.some((a) => a.name === k)) && f.args.every((a) => a.hasDefault || keys.includes(a.name)));
  if (fits.length !== 1) throw new RequestError(404, "PGRST202", `no function "${candidates[0]?.name ?? "?"}" takes these inputs`);
  return fits[0];
}

/** A JSON value as a query parameter for an input of this type. */
function toParam(value: unknown, type: string): unknown {
  if (value === null || value === undefined) return null;
  if (type === "json" || type === "jsonb") return JSON.stringify(value);
  if (type.endsWith("[]")) {
    if (!Array.isArray(value)) throw new RequestError(400, "PGRST100", "a list was expected");
    return value;
  }
  if (typeof value === "object") return JSON.stringify(value);
  return String(value);
}

export function buildCall(fn: DbFunction, body: Record<string, unknown>): Call {
  const params: unknown[] = [];
  // named inputs (p_x => $1::type), so the order of the body's keys never matters; the type is the catalog's, never the
  // request's, and the name passed the catalog too
  const args = fn.args.filter((a) => a.name in body).map((a) => {
    params.push(toParam(body[a.name], a.type));
    return `"${a.name}" => $${params.length}::${a.type}`;
  }).join(", ");
  const call = `public."${fn.name}"(${args})`;
  const sql = {
    void: `SELECT ${call}`,
    scalar: `SELECT pg_catalog.to_json(${call})::text AS body`,
    row: `SELECT pg_catalog.to_json(f)::text AS body FROM ${call} f`,
    set: `SELECT COALESCE(pg_catalog.json_agg(f), '[]'::json)::text AS body FROM ${call} f`,
  }[fn.shape];
  return { sql, params, shape: fn.shape };
}
