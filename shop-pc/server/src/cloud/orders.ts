// shop-pc/server/src/cloud/orders.ts — app orders in hybrid (sql/RULES.md, reservation_order_pending: "Approval order", APPROVAL
// CHECK, "On reject"). The orders wait on the cloud only, and the cloud is their source of truth: a dish goes on a bill here only
// once the cloud said it is approved (owner, 2026-12-07). The tablet asks exactly what it asks the cloud in cloud mode (the same
// staff app, the same calls: CLAUDE.md section 5), and the PC does the hybrid steps itself:
//   approve_online_order_cloud(p_order_group, p_rejected) →
//     0. FETCH: reads the order's rows from the cloud (never from the tablet); only those still waiting are answered, whatever
//        happened to the rest (0223), and a takeaway's accepted ones join the bill its order's accepted dishes are on while
//        that bill is open and that order still "preparing", else a bill of their own (0225, 0226);
//     1. TRY here: approve_online_order runs on this PC's database and is undone, so every check the bill makes (stock, the
//        price shown, a closed bill) answers before the customer is told anything, and nothing is saved;
//     2. CLOUD: set_pending_order_status marks the ticked dishes approved and the unticked ones rejected, each only if still
//        waiting. No answer (the internet is gone): nothing goes on a bill and nothing prints; the order keeps waiting;
//     3. BILL here: only the dishes the cloud approved go on one bill, and their ticket prints.
//   Why the cloud first: it alone decides whether an order still stands. Example (before): Riva accepted Sara's burger as the
//   internet dropped; the bill had it, the cloud never heard it and expired the order 30 minutes later, and when the internet
//   came back this PC took the cooked burger off table 4's bill: 7,000 IQD lost.
//   Between 2 and 3 the reply can be lost, or the power cut: the cloud says approved and the bill has nothing. So the order is
//   kept in a file (app-order-accepting.json) from just before 2 until 3 is done; the APPROVAL CHECK (every 5 minutes and on
//   each reconnection) and the waiter's next Accept put the approved dishes on the bill. One this database then refuses (the
//   table's bill closed meanwhile) shows on the Online orders page as "not on a bill", for 12 hours.
//   reads of reservation_order_pending and customer → passed on to the cloud, after the same permission the cloud's own
//     staff policy needs (DELIVERY READ RULE; customer_staff_read), limited to this PC's business.
// The PC answers one business only (BUSINESS ISOLATION RULE): the tablet's login, the device token and every read are that one.
import { readFileSync, renameSync, writeFileSync } from "node:fs";
import type { Database } from "../database/db.ts";
import type { Claims } from "../tablets/jwt.ts";
import { CloudError, type Cloud, type CloudRead } from "./cloud.ts";
import { parseSelect, RequestError } from "../tablets/rest.ts";
import { logFailedCall, type DbFailure } from "./errorlog.ts";
import { jobFailed } from "../tablets/guard.ts";
/** A row as step 0 reads it from the cloud. */
type Pending = { id: number; status: string; id_product: number; quantity: number | string; note: string | null; price_shown: number | string;
  order_type: "on_site" | "takeaway" | "delivery"; id_customer: string | null; id_reservation: number | null; delivery_phone: string | null;
  delivery_address: string | null; is_gift_wish: boolean; id_customer_gifter: string | null; id_reservation_gifter: number | null };
type Line = { id_pending: number; id_line: number; id_reservation: number; id_staff: number | null; created_at: string; is_open: boolean };
/** An order whose dishes the cloud may have approved while this PC's bill does not have them yet: kept from just before the cloud
 *  is asked until they are on the bill, or the cloud says it approved none. at: when (ms); ids: the ticked dishes. */
type Accepting = Record<string, { biz: number; at: number; id_staff: number; ids: number[] }>;
/** A dish the cloud approved that this PC's database then refused to put on a bill: shown to staff, one card per dish. */
export type Stuck = { group: string; row: Pending; at: number };
/** One of them as the Online orders page shows it: the dish, how many, and the table's bill it was meant for (null: a bill of
 *  its own, takeaway or delivery). */
export type Conflict = { id_pending: number; id_reservation: number | null; quantity: number; product: Record<string, string>;
  order_type: string; place: number | null };

const PENDING_COLUMNS = "id,status,id_product,quantity,note,price_shown,order_type,id_customer,id_reservation,delivery_phone," +
  "delivery_address,is_gift_wish,id_customer_gifter,id_reservation_gifter";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
/** The tables the tablet reads that exist only on the cloud, and the tables a read of them may join (all synced copies
 *  of what staff read on this PC anyway). */
export const CLOUD_TABLES = new Set(["reservation_order_pending", "customer"]);
const JOINABLE = new Set(["product", "reservation", "place"]);
const READ_PARAMS = new Set(["select", "order", "limit", "offset", "or"]);
const APPROVE = "SELECT public.approve_online_order($1, $2, $3::jsonb, $4::public.order_type, $5::uuid, $6, $7, $8, $9) AS r";
/** A cloud answer still on its way when the PC gave up on it may land a little later: an order the cloud approved none of is
 *  forgotten only after this long. */
const LATE_ANSWER_MS = 60_000;
/** A dish the bill keeps refusing is shown, and tried again, this long; then the customer is long gone. */
const STUCK_FOR_MS = 12 * 60 * 60_000;
/** Undoes the TRY (step 1) after its checks passed. */
const UNDO = Symbol("undo");

/** A refusal with the staff app's code, in Supabase's shape (the app reads `details`). */
export class OrderError extends Error {
  status: number;
  code: string;
  extra: Record<string, unknown>;
  constructor(status: number, code: string, message: string, extra: Record<string, unknown> = {}) {
    super(message); this.status = status; this.code = code; this.extra = extra;
  }
}

const say = (m: string) => console.log(`app orders: ${m}`);
/** A refusal of the database itself (a 5-character SQLSTATE), not a database that did not answer. */
const refusedByDb = (e: unknown) => { const c = (e as { code?: unknown }).code; return typeof c === "string" && c.length === 5; };

export function createOrders(deps: { db: Database; cloud: Cloud; now?: () => Date;
  /** where the orders the cloud may have approved before the bill got them are kept, so they survive a restart */
  acceptingFile: string }) {
  const now = deps.now ?? (() => new Date());
  const busy = new Map<string, Promise<unknown>>();   // one answer per order at a time on this PC (two tablets, a retry, the check)
  const stuck = new Map<string, Stuck[]>();

  let accepting: Accepting = {};
  try { accepting = Object(JSON.parse(readFileSync(deps.acceptingFile, "utf8"))) as Accepting; } catch { /* none yet */ }
  /** Keeps (or, with null, forgets) an order being accepted. A disk that cannot save it never stops the order: it is still
   *  finished while this program runs. */
  const keep = (group: string, a: Accepting[string] | null) => {
    if (!a && !accepting[group]) return;
    if (a) accepting[group] = a; else delete accepting[group];
    try {
      writeFileSync(`${deps.acceptingFile}.new`, JSON.stringify(accepting), { mode: 0o600, flush: true });
      renameSync(`${deps.acceptingFile}.new`, deps.acceptingFile);
    } catch (e) { jobFailed(say, "saving an app order being accepted", e); }
  };
  /** One answer per order at a time, whoever asks: the tablets and the check. */
  const serial = <T>(group: string, run: () => Promise<T>): Promise<T> => {
    const p = (busy.get(group) ?? Promise.resolve()).catch(() => undefined).then(run);
    busy.set(group, p);
    return p.finally(() => { if (busy.get(group) === p) busy.delete(group); });
  };

  /** The device token's business, which must be the tablet's. */
  const business = (claims: Claims) => {
    const id = deps.cloud.businessId();
    if (id === null) throw new CloudError("CLOUD_NOT_PAIRED", 502);
    if (id !== claims.id_business) throw new OrderError(403, "NO_PERMISSION", "this shop PC serves another business");
    return id;
  };
  const asPc = <T>(claims: object, sql: string, params: unknown[]) =>
    deps.db.asLogin("fasolya_local_server", claims, async (q) => (await q(sql, params)).rows[0]?.r as T);
  const asTablet = <T>(claims: Claims, sql: string, params: unknown[]) =>
    deps.db.asLogin("authenticated", claims, async (q) => (await q(sql, params)).rows[0]?.r as T);
  const linesOf = (biz: number, ids: number[]) =>
    asPc<Line[]>({}, "SELECT public.list_app_order_lines($1, $2::bigint[]) AS r", [biz, ids]);
  const setStatus = (items: object[]) => deps.cloud.rpc<{ id: number; status: string }[]>("set_pending_order_status", { p_items: items });
  /** Every row of one order, as the cloud has it now. */
  const readGroup = async (biz: number, group: string) => {
    const search = new URLSearchParams({ select: PENDING_COLUMNS, id_business: `eq.${biz}`, order_group: `eq.${group}`, order: "id" });
    return JSON.parse((await deps.cloud.read("reservation_order_pending", search)).body) as Pending[];
  };
  // the same check the cloud's read policies make (fn_rls_staff_business_with: an active staff member, the owner or with
  // the permission, a login not out of date), on this PC's database
  const mayHandleOrders = async (claims: Claims) =>
    Number(await asTablet<string | null>(claims, "SELECT public.fn_rls_staff_business_with(ARRAY['online_orders']) AS r", [])) === claims.id_business;
  const isStaff = async (claims: Claims) =>
    Number(await asTablet<string | null>(claims, "SELECT public.fn_rls_staff_business() AS r", [])) === claims.id_business;

  /** approve_online_order's inputs for these dishes of one order, with the cloud's own values (WHO MAY CALL IT); `rows` is
   *  the whole order, for the bill its accepted dishes are on. */
  async function inputsFor(biz: number, idStaff: number, ticked: Pending[], rows: Pending[]) {
    const f = ticked[0];
    // a takeaway or delivery dish joins the bill the order's accepted dishes are on, never a second order in the customer's app;
    // only while that bill is open (0225): paid and closed, it takes no line, so the dish gets a bill of its own. Example: Sara
    // paid for her burger; her fries, still waiting, failed "bill closed" on every Accept and then expired. The database also
    // uses it only while that order is still "preparing" (approve_online_order, 0226): done or on the road, a bill of its own
    const accepted = rows.filter((r) => r.status === "approved" && !ticked.some((t) => t.id === r.id)).map((r) => r.id);
    const bill = f.id_reservation ?? (accepted.length ? (await linesOf(biz, accepted)).find((l) => l.is_open)?.id_reservation ?? null : null);
    const lines = ticked.map((r) => ({ id_pending: r.id, id_product: r.id_product, quantity: r.quantity, note: r.note, price_shown: r.price_shown }));
    return f.is_gift_wish
      ? [biz, idStaff, JSON.stringify(lines), "on_site", f.id_customer_gifter, f.id_reservation_gifter, null, null, f.id_reservation]
      : [biz, idStaff, JSON.stringify(lines), f.order_type, f.id_customer, bill, f.delivery_phone, f.delivery_address, null];
  }
  /** Step 1: every check of approve_online_order, then undone; throws the database's refusal. */
  const tryOn = (claims: object, inputs: unknown[]) => deps.db.asLogin("fasolya_local_server", claims, async (q) => {
    await q(APPROVE, inputs);
    throw UNDO;
  }).catch((e: unknown) => { if (e !== UNDO) throw e; });
  /** Step 3: the dishes on the bill; a retry adds nothing twice (approve_online_order, RETRY). */
  const putOn = (claims: object, inputs: unknown[]) => asPc<{ id_reservation: number; approved: number[] }>(claims, APPROVE, inputs);

  /** An order kept in the file: the dishes the cloud approved that are on no bill here go on one now. Forgotten once they are,
   *  or once the cloud approved none of them (after LATE_ANSWER_MS), or after STUCK_FOR_MS. Throws when the cloud cannot be
   *  read (kept for the next look) or the database refuses (shown as stuck, tried again at the next look). */
  async function settle(group: string, claims: object) {
    const a = accepting[group];
    if (!a) return null;
    const biz = deps.cloud.businessId();
    if (biz === null) return null;
    if (a.biz !== biz || Date.now() - a.at > STUCK_FOR_MS) { keep(group, null); stuck.delete(group); return null; }
    const rows = await readGroup(biz, group);
    const ours = rows.filter((r) => a.ids.includes(r.id) && r.status === "approved");
    const on = ours.length ? new Set((await linesOf(biz, ours.map((r) => r.id))).map((l) => l.id_pending)) : new Set<number>();
    const missing = ours.filter((r) => !on.has(r.id));
    if (!missing.length) {
      if (ours.length || Date.now() - a.at > LATE_ANSWER_MS) { keep(group, null); stuck.delete(group); }
      return null;
    }
    try {
      const result = await putOn(claims, await inputsFor(biz, a.id_staff, missing, rows));
      keep(group, null); stuck.delete(group);
      say(`order ${group}: approved on the cloud, now on bill #${result.id_reservation}`);
      return result;
    } catch (e) {
      if (refusedByDb(e)) stuck.set(group, missing.map((row) => ({ group, row, at: a.at })));
      throw e;
    }
  }

  /** The request body of approve_online_order_cloud, read strictly: the order and the unticked lines with their reasons. */
  function readApproval(body: Record<string, unknown>) {
    if (Object.keys(body).some((k) => k !== "p_order_group" && k !== "p_rejected")) throw new RequestError(404, "PGRST202", "no such inputs");
    const group = body.p_order_group;
    if (typeof group !== "string" || !UUID.test(group)) throw new OrderError(400, "INVALID_VALUE", "p_order_group is not an order");
    const raw = body.p_rejected ?? [];
    if (!Array.isArray(raw) || raw.length > 500) throw new OrderError(400, "INVALID_VALUE", "p_rejected is not a list");
    const rejected = raw.map((x) => {
      const r = x as { id?: unknown; reason?: unknown };
      if (!r || !Number.isSafeInteger(r.id) || typeof r.reason !== "string" && r.reason !== undefined && r.reason !== null) {
        throw new OrderError(400, "INVALID_VALUE", "each unticked line is {id, reason}");
      }
      return { id: r.id as number, reason: typeof r.reason === "string" ? r.reason.trim() : "" };
    });
    if (rejected.some((r) => r.reason === "")) throw new OrderError(400, "NOTE_REQUIRED", "give a reason for each unticked item");
    return { group: group.toLowerCase(), rejected };
  }

  async function answer(claims: Claims, biz: number, group: string, rejected: { id: number; reason: string }[]) {
    // an earlier Accept of this order the cloud approved while the bill never got it: finished first
    const earlier = await settle(group, claims);

    // 0. FETCH: the rows themselves, from the cloud; nothing about the order comes from the tablet
    const rows = await readGroup(biz, group);
    // only the dishes still waiting are answered, whatever happened to the rest of the order (approve_online_order_cloud, 0223)
    const waiting = rows.filter((r) => r.status === "pending" && !(r.is_gift_wish && !r.id_customer_gifter));
    if (!waiting.length) {
      if (earlier) return { ...earlier, rejected: [] };
      throw new OrderError(409, "ORDER_NOT_PENDING", "this order was cancelled or handled already");
    }
    const ids = new Set(rows.map((r) => r.id));
    if (rejected.some((r) => !ids.has(r.id))) throw new OrderError(400, "INVALID_VALUE", "an unticked line is not in this order");
    const rejectedIds = new Set(rejected.map((r) => r.id));
    if (rejected.some((r) => !waiting.some((w) => w.id === r.id))) {
      throw new OrderError(409, "ORDER_NOT_PENDING", "an unticked item was cancelled or handled already");
    }
    const ticked = waiting.filter((r) => !rejectedIds.has(r.id));
    const rejectItems = rejected.map((r) => ({ id: r.id, status: "rejected", id_staff: claims.id_staff, reason: r.reason }));
    if (!ticked.length) {
      await setStatus(rejectItems);
      return { rejected: [...rejectedIds] };
    }

    // 1. TRY here: the bill's own checks answer before the customer is told anything; nothing is saved
    const f = ticked[0];
    try {
      await tryOn(claims, await inputsFor(biz, claims.id_staff, ticked, rows));
    } catch (e) {
      // a refusal of the database is logged like any failed call (WHO LOGS A FAILED ACTION)
      if (refusedByDb(e)) {
        await logFailedCall(deps.db, "approve_online_order", { p_order_group: group, p_lines: ticked.map((r) => r.id) }, claims, e as DbFailure)
          .catch(() => undefined);
      }
      // the order's own bill (the table, or a wish's wisher) is closed here: nobody is left to serve it, so it ends now (GIFT
      // WISH RULE step 4, BILL CLOSED, ORDERS WAITING). A closed gifter's bill is left to the cloud, which opens the wish again
      // when that bill arrives (GIFT WISH RULE step 5). Only the order's own bill: the accepted dishes' bill closing a moment ago
      // ends nothing, the next Accept makes a new one.
      if (codeOf(e) === "BILL_CLOSED" && f.id_reservation !== null && await billClosed(claims, f.id_reservation)) {
        await setStatus(waiting.map((r) => ({ id: r.id, status: "expired" }))).catch(() => undefined);
      }
      throw e;
    }

    // 2. CLOUD: each only if still waiting. Kept in the file first: the cloud may approve them and its reply never arrive
    keep(group, { biz, at: Date.now(), id_staff: claims.id_staff, ids: ticked.map((r) => r.id) });
    const after = await setStatus([...ticked.map((r) => ({ id: r.id, status: "approved", id_staff: claims.id_staff, approved_at: now().toISOString() })),
      ...rejectItems]);
    const approved = ticked.filter((r) => after.some((a) => a.id === r.id && a.status === "approved"));
    // why a ticked dish was not approved a moment ago, each with its own code (CLEAR ERRORS): the customer cancelled it, it
    // ran out of time, or another tablet answered it. Example: an order expires as Accept is tapped; the waiter must not be
    // told the customer cancelled it.
    const missed = ticked.filter((r) => !approved.includes(r)).map((r) => after.find((a) => a.id === r.id)?.status);
    const why = missed.includes("cancelled") ? "CUSTOMER_CANCELLED" : missed.includes("expired") ? "ORDER_EXPIRED" : "ORDER_NOT_PENDING";
    // never on the bill, nothing cooked
    if (!approved.length) {
      keep(group, null);
      throw new OrderError(409, why, `${why}: none of it was approved just now; it is not on the bill`);
    }

    // 3. BILL here: only what the cloud approved
    let result: { id_reservation: number; approved: number[] };
    try {
      result = await putOn(claims, await inputsFor(biz, claims.id_staff, approved, rows));
    } catch (e) {
      // the cloud said approved, the bill refused (sold out in the second between): the card, and the check tries again
      if (refusedByDb(e)) stuck.set(group, approved.map((row) => ({ group, row, at: accepting[group]?.at ?? Date.now() })));
      throw e;
    }
    keep(group, null);
    if (approved.length < ticked.length) {
      throw new OrderError(409, why, `${why}: part of it was not approved just now; the rest is on bill #${result.id_reservation}`);
    }
    return { ...result, rejected: [...rejectedIds] };
  }

  async function billClosed(claims: Claims, id: number) {
    return (await asTablet<boolean | null>(claims, "SELECT is_discharged AS r FROM public.reservation WHERE id_business = $1 AND id = $2",
      [claims.id_business, id])) === true;
  }

  return {
    /** approve_online_order_cloud on this PC: one order at a time, whatever tablet asks. */
    async approve(claims: Claims, body: Record<string, unknown>) {
      const biz = business(claims);
      const { group, rejected } = readApproval(body);
      if (!(await mayHandleOrders(claims))) throw new OrderError(403, "NO_PERMISSION", "permission online_orders needed");
      return serial(group, () => answer(claims, biz, group, rejected));
    },

    /** A tablet's read of a cloud-only table, passed on to the cloud for this PC's business only. */
    async read(claims: Claims, table: string, search: URLSearchParams, headers: { accept?: string; prefer?: string }): Promise<CloudRead> {
      const biz = business(claims);
      for (const k of search.keys()) {
        if (!READ_PARAMS.has(k) && !/^[a-z_][a-z0-9_]*$/.test(k)) throw new RequestError(400, "PGRST100", `cannot read the parameter "${k.slice(0, 40)}"`);
      }
      const check = (items: ReturnType<typeof parseSelect>) => {
        for (const it of items) {
          if (it.kind !== "embed") continue;
          if (!JOINABLE.has(it.table)) throw new RequestError(400, "PGRST100", `"${it.table}" is not joined here`);
          check(it.items);
        }
      };
      check(parseSelect(search.get("select") ?? ""));
      // the rows the cloud's staff policy gives this staff member, never more: none without the permission
      const allowed = table === "reservation_order_pending" ? await mayHandleOrders(claims) : await isStaff(claims);
      if (!allowed) return { status: 200, contentRange: "*/0", body: "[]" };
      const out = new URLSearchParams(search);
      out.append("id_business", `eq.${biz}`);
      // a wish is not an order for staff until someone gifts it (GIFT WISH RULE step 4; the staff policy, 0053)
      if (table === "reservation_order_pending") out.set("and", "(or(is_gift_wish.eq.false,id_customer_gifter.not.is.null))");
      if (table === "customer") out.delete("id_business");   // a customer belongs to no business: the cloud's policy limits it
      const prefer = /\bcount=(exact|planned|estimated)\b/.exec(headers.prefer ?? "")?.[0];
      return deps.cloud.read(table, out, { accept: headers.accept, prefer });
    },

    /** The APPROVAL CHECK, every 5 minutes and after each reconnection: every order kept in the file gets the dishes the
     *  cloud approved onto a bill (settle). A dish the bill refuses stays on the Online orders page. Throws the first failure
     *  (no internet: the next look tries again), after trying every order. */
    async check() {
      if (deps.cloud.businessId() === null) return;
      let failed: unknown = null;
      for (const group of Object.keys(accepting)) {
        try { await serial(group, () => settle(group, {})); } catch (e) { failed ??= e; }
      }
      for (const [group, s] of stuck) if (!accepting[group] || Date.now() - (s[0]?.at ?? 0) > STUCK_FOR_MS) stuck.delete(group);
      if (failed !== null) throw failed;
    },
    stuck: () => [...stuck.values()].flat(),
    /** Before the move back to the cloud locks this PC (sync.ts): a look now, then true while an order the cloud approved may
     *  still be on its way to a bill here. One the bill refused (stuck) does not hold the move: it never goes on a bill. */
    async waiting() {
      await this.check().catch(() => undefined);
      return Object.keys(accepting).some((g) => !stuck.has(g));
    },

    /** The Online orders page's cards: each dish the cloud approved that this PC's database refused to put on a bill. Staff
     *  who may handle app orders only. */
    async conflicts(claims: Claims): Promise<Conflict[]> {
      const biz = business(claims);
      if (!(await mayHandleOrders(claims))) throw new OrderError(403, "NO_PERMISSION", "permission online_orders needed");
      const all = [...stuck.values()].flat();
      if (!all.length) return [];
      const names = await asTablet<{ id: number; name: Record<string, string> }[] | null>(claims,
        "SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', p.id, 'name', p.name)) AS r FROM public.product p WHERE p.id_business = $1 AND p.id = ANY ($2::bigint[])",
        [biz, all.map((s) => s.row.id_product)]) ?? [];
      const places = await asTablet<{ id: number; place: number | null }[] | null>(claims,
        `SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', r.id, 'place', pl.number)) AS r FROM public.reservation r
           LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
          WHERE r.id_business = $1 AND r.id = ANY ($2::bigint[])`,
        [biz, all.map((s) => s.row.id_reservation).filter((x) => x !== null)]) ?? [];
      return all.map(({ row }) => ({ id_pending: row.id, id_reservation: row.id_reservation, quantity: Number(row.quantity),
        product: names.find((n) => n.id === row.id_product)?.name ?? {}, order_type: row.order_type,
        place: places.find((p) => p.id === row.id_reservation)?.place ?? null }));
    },
  };
}

function codeOf(e: unknown): string | null {
  try {
    const d = (e as { detail?: string }).detail;
    return d ? (JSON.parse(d) as { code?: string }).code ?? null : null;
  } catch { return null; }
}

export type Orders = ReturnType<typeof createOrders>;

/** Keeps the tablets' screens in step with the waiting orders: one Realtime subscription on the cloud for this PC (never
 *  one per tablet), each change passed to this business's tablets as a live update (live.ts); after each (re)connection
 *  the screens read again, since an order may have come or gone meanwhile, and the APPROVAL CHECK runs, as it does every
 *  5 minutes. Returns the way to stop. */
export function keepOrdersLive(cloud: Cloud, orders: Orders, deliver: (c: { id_business: number; table: string; op: "INSERT" | "UPDATE" | "DELETE" }) => void,
  everyMs = 5 * 60_000): () => void {
  // after each check, the Online orders page reads again when its cards changed (a dish not on a bill, or one gone)
  const key = () => orders.stuck().map((d) => d.row.id).join(",");
  const check = () => {
    const before = key();
    void orders.check().then(() => { if (key() !== before) tell("UPDATE"); }, (e) => jobFailed(say, "the check of the app orders", e));
  };
  const tell = (op: "INSERT" | "UPDATE" | "DELETE") => {
    const biz = cloud.businessId();
    if (biz !== null) deliver({ id_business: biz, table: "reservation_order_pending", op });
  };
  const stop = cloud.watch("reservation_order_pending", tell, () => { tell("UPDATE"); check(); });
  const timer = setInterval(check, everyMs);
  timer.unref();
  return () => { clearInterval(timer); stop(); };
}
