// shop-pc/server/src/tablets/rest.ts — answers the staff app's table reads (GET /rest/v1/<table>?select=…) the way Supabase's
// reader (PostgREST) does, so the app's Supabase adapter works unchanged on the shop PC (CLAUDE.md section 5: only the
// address changes). It understands exactly what the staff app sends: columns and aliases, a column read as text
// (`rate::text`, the only cast: an exchange rate keeps every digit, where a JSON number loses them past about 16), joined tables by their foreign
// key (`place:place!reservation_place_fkey(id, number)`), the filters eq, neq, gt, gte, lt, lte, like, ilike, is, in,
// not and or, order, limit, offset, a count and a single row. Anything else is refused with PGRST100, never guessed.
// One answer holds at most READ_CAP rows. A limit above that is refused before any SQL. A read with no limit is asked
// for one past the cap: if that many exist, the caller refuses and sends nothing, so a dish list is never shortened in
// silence. Why: a staff login can ask for a whole table. Example: a year of the Log, with no limit, fills a 4 GB PC
// until the tablets show "server offline" and the kitchen tickets stop.
// The rows joined to them are held the same way: at most READ_CAP in one list, never a list inside a list, at most LISTS lists
// and ITEMS things asked for in one read. Why: the cap was on the outer rows alone, and the business is one row. Example:
// business?select=*,reservation(*,reservation_order(*)) built every bill and every line of a year as one text in memory.
// Safety: every table and column name is checked against the catalog (schema.ts) before it is written into SQL, and every
// value is a query parameter. The query runs as the staff member's login role (db.ts), so RLS limits it to their business
// exactly as on the cloud, and a table they may not read is refused by the database itself.
import type { Catalog, ForeignKey } from "../database/schema.ts";

/** A request the server refuses before it reaches the database, with Supabase's own status and code. */
export class RequestError extends Error {
  status: number;
  code: string;
  constructor(status: number, code: string, message: string) { super(message); this.status = status; this.code = code; }
}
const bad = (message: string) => new RequestError(400, "PGRST100", message);

/** The most rows one table answer may hold. shared/services/supabase/pages.ts PAGE is the same number. */
export const READ_CAP = 100;

/** What one read may ask for: more than any screen does (the Menu: 10 things, 2 lists). */
const LISTS = 2, ITEMS = 50;

/** A joined list of one of the rows holds more than the cap (each list is asked for one past it). `lists`: where they are. */
export const joinedOverCap = (rows: unknown[], lists: string[][]): boolean => rows.some((row) => lists.some((path) => {
  const at = path.reduce<unknown>((o, key) => (o as Record<string, unknown> | null | undefined)?.[key], row);
  return Array.isArray(at) && at.length > READ_CAP;
}));

/** A read that asked for no limit and would have returned more than the cap. A HEAD count is not one: it sends no rows. */
export const overCap = (open: boolean, method: string, count: number) => open && method !== "HEAD" && count > READ_CAP;

const NAME = /^[a-z_][a-z0-9_]*$/;
const q = (name: string) => `"${name}"`;   // only ever called on a name that passed NAME and the catalog

type Item =
  | { kind: "star" }
  | { kind: "col"; name: string; key: string; text?: true }
  | { kind: "embed"; table: string; hint?: string; key: string; items: Item[] };

/** Splits at the commas that are not inside parentheses or double quotes. */
function splitTop(s: string): string[] {
  const out: string[] = [];
  let depth = 0, quoted = false, start = 0;
  for (let i = 0; i < s.length; i++) {
    const ch = s[i];
    if (ch === '"') quoted = !quoted;
    else if (!quoted && ch === "(") depth++;
    else if (!quoted && ch === ")") { if (--depth < 0) throw bad("unbalanced parentheses"); }
    else if (!quoted && depth === 0 && ch === ",") { out.push(s.slice(start, i)); start = i + 1; }
  }
  if (depth !== 0 || quoted) throw bad("unbalanced parentheses or quotes");
  out.push(s.slice(start));
  return out.map((p) => p.trim()).filter((p) => p !== "");
}

export function parseSelect(select: string): Item[] {
  if (select.trim() === "") return [{ kind: "star" }];
  return splitTop(select).map((part): Item => {
    if (part === "*") return { kind: "star" };
    const embed = /^(?:([a-z_][a-z0-9_]*):)?([a-z_][a-z0-9_]*)(?:!([a-z_][a-z0-9_]*))?\((.*)\)$/s.exec(part);
    if (embed) {
      const [, alias, table, hint, inner] = embed;
      return { kind: "embed", table, hint, key: alias ?? table, items: parseSelect(inner) };
    }
    const col = /^(?:([a-z_][a-z0-9_]*):)?([a-z_][a-z0-9_]*)(::text)?$/.exec(part);
    if (col) return { kind: "col", name: col[2], key: col[1] ?? col[2], ...(col[3] ? { text: true as const } : {}) };
    throw bad(`cannot read the select item "${part.slice(0, 60)}"`);
  });
}

class Builder {
  params: unknown[] = [];
  /** where the joined lists are in a row, as keys from its top */
  lists: string[][] = [];
  private n = 0;
  private items = 0;
  catalog: Catalog;
  constructor(catalog: Catalog) { this.catalog = catalog; }
  alias() { return `t${this.n++}`; }
  param(v: unknown) { this.params.push(v); return `$${this.params.length}`; }

  column(table: string, name: string, alias: string): string {
    if (!NAME.test(name) || !this.catalog.columns.get(table)?.has(name)) throw bad(`"${table}" has no column "${name}"`);
    return `${alias}.${q(name)}`;
  }

  /** The joined table's foreign key: named by the hint, or the only one between the two tables. */
  foreignKey(table: string, target: string, hint?: string): ForeignKey {
    const all = this.catalog.foreignKeys.filter((k) => (k.from === table && k.to === target) || (k.from === target && k.to === table));
    const found = hint ? all.filter((k) => k.name === hint) : all;
    if (found.length !== 1) {
      throw new RequestError(400, found.length ? "PGRST201" : "PGRST200",
        `${found.length ? "more than one" : "no"} relationship between "${table}" and "${target}"${hint ? ` named "${hint}"` : ""}`);
    }
    return found[0];
  }

  /** `path`: the keys down to here; `inList`: inside a joined list, where another list would multiply it. */
  list(table: string, alias: string, items: Item[], path: string[] = [], inList = false): string {
    this.items += items.length;
    if (this.items > ITEMS) throw bad(`ask for at most ${ITEMS} things`);
    return items.map((item) => {
      if (item.kind === "star") return `${alias}.*`;
      if (item.kind === "col") return `${this.column(table, item.name, alias)}${item.text ? "::text" : ""} AS ${q(item.key)}`;
      if (!this.catalog.columns.has(item.table)) throw bad(`there is no table "${item.table}"`);
      const fk = this.foreignKey(table, item.table, item.hint);
      const inner = this.alias();
      const toOne = fk.from === table;   // this row points to one row of the joined table (a bill's table)
      const on = (toOne ? fk.toCols : fk.fromCols).map((c, i) =>
        `${inner}.${q(c)} = ${alias}.${q((toOne ? fk.fromCols : fk.toCols)[i])}`).join(" AND ");
      const here = [...path, item.key];
      if (!toOne) {
        if (inList) throw bad("a joined list inside a joined list");
        if (this.lists.push(here) > LISTS) throw bad(`ask for at most ${LISTS} joined lists`);
      }
      const rows = `SELECT ${this.list(item.table, inner, item.items, here, inList || !toOne)} FROM public.${q(item.table)} ${inner} WHERE ${on}`;
      return toOne
        ? `(SELECT pg_catalog.row_to_json(e) FROM (${rows} LIMIT 1) e) AS ${q(item.key)}`
        : `(SELECT COALESCE(pg_catalog.json_agg(e), '[]'::json) FROM (${rows} LIMIT ${READ_CAP + 1}) e) AS ${q(item.key)}`;
    }).join(", ");
  }

  /** One filter: `op.value` or `not.op.value` on a column. */
  condition(table: string, alias: string, column: string, expr: string): string {
    const m = /^(not\.)?(eq|neq|gt|gte|lt|lte|like|ilike|is|in)\.(.*)$/s.exec(expr);
    if (!m) throw bad(`cannot read the filter "${column}=${expr.slice(0, 60)}"`);
    const [, not, op, raw] = m;
    const col = this.column(table, column, alias);
    let sql: string;
    if (op === "is") {
      const v = { null: "NULL", true: "TRUE", false: "FALSE", unknown: "UNKNOWN" }[raw.toLowerCase()];
      if (!v) throw bad(`"is" takes null, true, false or unknown, not "${raw.slice(0, 20)}"`);
      sql = `${col} IS ${v}`;
    } else if (op === "in") {
      const inside = /^\((.*)\)$/s.exec(raw);
      if (!inside) throw bad(`"in" needs a list in parentheses`);
      const values = inside[1] === "" ? [] : splitTop(inside[1]).map((v) => v.replace(/^"(.*)"$/s, "$1"));
      sql = `${col} = ANY(${this.param(values)})`;
    } else {
      const sym = { eq: "=", neq: "<>", gt: ">", gte: ">=", lt: "<", lte: "<=", like: "LIKE", ilike: "ILIKE" }[op]!;
      const value = op === "like" || op === "ilike" ? raw.replace(/\*/g, "%") : raw;
      sql = `${col} ${sym} ${this.param(value)}`;
    }
    return not ? `NOT (${sql})` : sql;
  }

  /** `or=(a.eq.1,b.not.is.null)`: each part is column.op.value. */
  orGroup(table: string, alias: string, raw: string): string {
    const inside = /^\((.*)\)$/s.exec(raw);
    if (!inside) throw bad("\"or\" needs its filters in parentheses");
    const parts = splitTop(inside[1]).map((p) => {
      const dot = p.indexOf(".");
      if (dot < 1) throw bad(`cannot read the filter "${p.slice(0, 60)}"`);
      return this.condition(table, alias, p.slice(0, dot), p.slice(dot + 1));
    });
    if (!parts.length) throw bad("\"or\" has no filters");
    return `(${parts.join(" OR ")})`;
  }
}

export type Read = { sql: string; countSql: string | null; params: unknown[]; offset: number; open: boolean; lists: string[][] };

const RESERVED = new Set(["select", "order", "limit", "offset", "or"]);

/** The SQL for one read: its rows as one JSON text, and the count when asked (Prefer: count=exact). */
export function buildRead(catalog: Catalog, table: string, search: URLSearchParams, withCount: boolean): Read {
  if (!NAME.test(table) || !catalog.columns.has(table)) throw new RequestError(404, "PGRST205", `there is no table "${table}"`);
  const b = new Builder(catalog);
  const alias = b.alias();
  const where: string[] = [];
  for (const [key, value] of search) {
    if (RESERVED.has(key)) continue;
    // filters and orders on a joined table (bill.is_discharged=…, product.order=…) are not sent by the staff app
    if (!NAME.test(key)) throw bad(`cannot read the filter "${key.slice(0, 60)}"`);
    where.push(b.condition(table, alias, key, value));
  }
  for (const value of search.getAll("or")) where.push(b.orGroup(table, alias, value));
  const select = search.getAll("select");
  if (select.length > 1) throw bad("one select only");
  const list = b.list(table, alias, parseSelect(select[0] ?? "*"));
  const order = (search.get("order") ?? "").split(",").filter(Boolean).map((o) => {
    const [name, ...mods] = o.split(".");
    const col = b.column(table, name, alias);
    let dir = "", nulls = "";
    for (const m of mods) {
      if (m === "asc" || m === "desc") dir = ` ${m.toUpperCase()}`;
      else if (m === "nullsfirst" || m === "nullslast") nulls = ` NULLS ${m === "nullsfirst" ? "FIRST" : "LAST"}`;
      else throw bad(`cannot read the order "${o.slice(0, 60)}"`);
    }
    return col + dir + nulls;
  });
  const whole = (name: string) => {
    const v = search.get(name);
    if (v === null) return null;
    if (!/^\d{1,9}$/.test(v)) throw bad(`${name} must be a whole number`);
    return Number(v);
  };
  const limit = whole("limit"), offset = whole("offset") ?? 0;
  if (limit !== null && limit > READ_CAP) throw bad(`limit is at most ${READ_CAP}`);
  const take = limit ?? READ_CAP + 1;   // no limit: one past the cap, so the caller can refuse instead of shortening
  const from = `FROM public.${q(table)} ${alias}${where.length ? ` WHERE ${where.join(" AND ")}` : ""}`;
  const rows = `SELECT ${list} ${from}${order.length ? ` ORDER BY ${order.join(", ")}` : ""}` +
    ` LIMIT ${take}${offset ? ` OFFSET ${offset}` : ""}`;
  return {
    sql: `SELECT COALESCE(pg_catalog.json_agg(r), '[]'::json)::text AS body FROM (${rows}) r`,
    countSql: withCount ? `SELECT pg_catalog.count(*) AS n ${from}` : null,
    params: b.params,
    offset,
    open: limit === null,
    lists: b.lists,
  };
}
