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
//   Between 2 and 3 the reply can be lost, or the power cut: the cloud says approved and the bill has nothing. The APPROVAL
//   CHECK (every 5 minutes and on each reconnection) and the waiter's next Accept compare the two databases: each dish the cloud
//   approved in the last 12 hours that has no line here goes on the bill. A line staff cancelled counts as placed, so it never
//   comes back (ONE LINE PER APP DISH, 0265). While Steps 1–3 run, a per-product lock on this PC serializes those product ids
//   with local table sales (`send_order`), price/menu edits (`set_product_price`, `update_product`), and other approvals, so
//   another tablet cannot grab the last unit during the split-second cloud call. If the bill still permanently refuses a dish
//   (e.g. closed table or sold out after a lost reply), it shows on the Online orders page as "not on a bill" for 12 hours and
//   is NOT retried while it stays stuck, so returning stock never silently resurrects an old handled order. Nothing is remembered
//   outside the databases (owner, 2026-12-09; replaced: a file, app-order-accepting.json, then the program's memory, which a restart lost).
//   reads of reservation_order_pending and customer → passed on to the cloud, after the same permission the cloud's own
//     staff policy needs (DELIVERY READ RULE; customer_staff_read), limited to this PC's business.
// The PC answers one business only (BUSINESS ISOLATION RULE): the tablet's login, the device token and every read are that one.
import type { Database } from "../database/db.ts";
import type { Claims } from "../tablets/jwt.ts";
import { CloudError, type Cloud, type CloudRead } from "./cloud.ts";
import { parseSelect, RequestError } from "../tablets/rest.ts";
import { logFailedCall, type DbFailure } from "./errorlog.ts";
import { jobFailed } from "../tablets/guard.ts";
/** A row as step 0 reads it from the cloud. */
type Pending = { id: number; status: string; id_product: number; quantity: number | string; note: string | null; price_shown: number | string;
  order_type: "on_site" | "takeaway" | "delivery"; id_customer: string | null; id_reservation: number | null; delivery_phone: string | null;
  delivery_address: string | null; is_gift_wish: boolean; id_customer_gifter: string | null; id_reservation_gifter: number | null;
  order_group: string; id_staff_approved: number | null; approved_at: string | null };
/** A line here made for an app dish; is_deleted: staff cancelled it (it still counts as placed, 0265). */
type Line = { id_pending: number; id_line: number; id_reservation: number; id_staff: number | null; created_at: string; is_open: boolean;
  is_deleted: boolean };
/** A dish the cloud approved that this PC's database then refused to put on a bill: shown to staff, one card per dish. */
export type Stuck = { group: string; row: Pending; at: number };
/** One of them as the Online orders page shows it: the dish, how many, and the table's bill it was meant for (null: a bill of
 *  its own, takeaway or delivery). */
export type Conflict = { id_pending: number; id_reservation: number | null; quantity: number; product: Record<string, string>;
  order_type: string; place: number | null };

const PENDING_COLUMNS = "id,status,id_product,quantity,note,price_shown,order_type,id_customer,id_reservation,delivery_phone," +
  "delivery_address,is_gift_wish,id_customer_gifter,id_reservation_gifter,order_group,id_staff_approved,approved_at";
export const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
/** The tables the tablet reads that exist only on the cloud, and the tables a read of them may join (all synced copies
 *  of what staff read on this PC anyway). */
export const CLOUD_TABLES = new Set(["reservation_order_pending", "customer"]);
const JOINABLE = new Set(["product", "reservation", "place"]);
const READ_PARAMS = new Set(["select", "order", "limit", "offset", "or"]);
const APPROVE = "SELECT public.approve_online_order($1, $2, $3::jsonb, $4::public.order_type, $5::uuid, $6, $7, $8, $9) AS r";
/** The cloud's approved dishes are compared this far back; a dish the bill permanently refused is shown as a conflict card
 *  this long without being retried, then the customer is long gone. */
const STUCK_FOR_MS = 12 * 60 * 60_000;
/** Undoes the TRY (step 1) after its checks passed. */
const UNDO = Symbol("undo");
/** The cloud's approved dishes are read this many at a time (Supabase answers at most 1,000 rows per read). */
const PAGE = 1000;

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
/** Transient PostgreSQL SQLSTATE classes (connection, deadlock/serialization, resource limits, lock wait, statement timeout /
 *  shutdown, system I/O): never a permanent dish conflict, always retried on the next check. */
const TRANSIENT_SQLSTATE = /^(08|40|53|55|57|58)/;
/** A permanent bill refusal (closed bill, sold out, price changed): shown as a dish conflict, never retried while stuck, and
 *  never holds a move. SYNC_LOCKDOWN (0443) and transient PostgreSQL failures are temporary, never dish conflicts. */
const permanentBillRefusal = (e: unknown) =>
  refusedByDb(e) && !TRANSIENT_SQLSTATE.test((e as { code: string }).code) && codeOf(e) !== "SYNC_LOCKDOWN";

/** now: the right time (the program gives clock.ts's, the cloud's while this PC's clock is wrong). Why: approved_at goes to the
 *  cloud and the APPROVAL CHECK compares it with the cloud's own times, so this PC's wrong clock would date the approval wrong
 *  and look over the wrong 12 hours (the audit's 11, 2026-12-14). Example: the PC 20 minutes behind dated Sara's 21:00 order
 *  20:40, and a gift wish approved at 00:10 on the 1st counted for the month before. */
export function createOrders(deps: { db: Database; cloud: Cloud; now?: () => Date; onStuckChange?: (idBusiness: number) => void }) {
  const now = deps.now ?? (() => new Date());
  const busy = new Map<string, Promise<unknown>>();   // one answer per order at a time on this PC (two tablets, a retry, the check)
  const stuck = new Map<string, Stuck[]>();
  // Per-product lock queue on this PC: serializes Steps 1–3 of an online approval with local table sales (`send_order`),
  // price/menu edits (`set_product_price`, `update_product`), and other approvals touching the SAME product id(s), so another
  // tablet cannot grab the last unit during the split-second cloud call. Always acquired in ascending id order (deadlock-free).
  const productLocks = new Map<number, Promise<unknown>>();

  /** Runs `run` while holding exclusive in-process locks on every valid product id in `ids` (sorted ascending, deduplicated).
   *  Unrelated products never wait; empty `ids` runs immediately; every lock is released in `finally`. */
  async function withProducts<T>(ids: readonly number[], run: () => Promise<T>): Promise<T> {
    const sorted = [...new Set(ids.filter((id) => Number.isSafeInteger(id) && id > 0))].sort((a, b) => a - b);
    if (!sorted.length) return run();
    const releases: (() => void)[] = [];
    try {
      for (const id of sorted) {
        const prev = productLocks.get(id);
        let release!: () => void;
        const gate = new Promise<void>((resolve) => { release = resolve; });
        const tail = (prev ?? Promise.resolve()).then(() => gate);
        productLocks.set(id, tail);
        releases.push(() => {
          release();
          if (productLocks.get(id) === tail) productLocks.delete(id);
        });
        if (prev) await prev;
      }
      return await run();
    } finally {
      for (let i = releases.length - 1; i >= 0; i--) releases[i]();
    }
  }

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
  /** The dishes the cloud approved in the last STUCK_FOR_MS, page by page. */
  const readApproved = async (biz: number) => {
    const since = new Date(now().getTime() - STUCK_FOR_MS).toISOString(), all: Pending[] = [];
    for (let offset = 0; ; offset += PAGE) {
      const search = new URLSearchParams({ select: PENDING_COLUMNS, id_business: `eq.${biz}`, status: "eq.approved",
        approved_at: `gte.${since}`, order: "id", limit: String(PAGE), offset: String(offset) });
      const page = JSON.parse((await deps.cloud.read("reservation_order_pending", search)).body) as Pending[];
      all.push(...page);
      if (page.length < PAGE) return all;
    }
  };
  /** The ids of these dishes that have a line here, a cancelled one too: placed (0265). */
  const placedOf = async (biz: number, ids: number[]) =>
    new Set(ids.length ? (await linesOf(biz, ids)).map((l) => l.id_pending) : []);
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
    const bill = f.id_reservation ?? (accepted.length ? (await linesOf(biz, accepted)).find((l) => l.is_open && !l.is_deleted)?.id_reservation ?? null : null);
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

  /** One order: each dish the cloud approved in the last STUCK_FOR_MS that has no line here and was not already refused goes
   *  on a bill now, as the staff member who approved it. A dish the bill already permanently refused stays in `stuck` as a
   *  conflict card for STUCK_FOR_MS and is never retried, so returning stock never silently resurrects an old handled order.
   *  Throws when the cloud cannot be read or the database refuses a newly tried dish. */
  async function finish(biz: number, group: string, notify = false) {
    const rows = await readGroup(biz, group);
    const approved = rows.filter((r) => r.status === "approved" && r.approved_at !== null
      && now().getTime() - Date.parse(r.approved_at) <= STUCK_FOR_MS);
    const placed = await placedOf(biz, approved.map((r) => r.id));
    const missing = approved.filter((r) => !placed.has(r.id));
    const prevById = new Map((stuck.get(group) ?? []).map((s) => [s.row.id, s]));
    const kept: Stuck[] = [];
    const toPlace: Pending[] = [];
    for (const row of missing) {
      const was = prevById.get(row.id);
      if (was) kept.push({ group, row, at: was.at });
      else toPlace.push(row);
    }
    if (kept.length) stuck.set(group, kept);
    else stuck.delete(group);
    let result: { id_reservation: number; approved: number[] } | null = null, failed: unknown = null, addedStuck = false;
    for (const staff of new Set(toPlace.map((r) => r.id_staff_approved))) {
      const mine = toPlace.filter((r) => r.id_staff_approved === staff);
      try {
        result = await withProducts(mine.map((r) => Number(r.id_product)), async () =>
          putOn({}, await inputsFor(biz, Number(staff), mine, rows)));
        say(`order ${group}: approved on the cloud, now on bill #${result.id_reservation}`);
      } catch (e) {
        // permanent bill refusal -> conflict card, never retried; SYNC_LOCKDOWN / transient DB errors stay un-stuck so the move
        // waits and the next check retries them (0443)
        if (permanentBillRefusal(e)) {
          stuck.set(group, [...stuck.get(group) ?? [], ...mine.map((row) => ({ group, row, at: Date.parse(row.approved_at!) }))]);
          addedStuck = true;
        }
        if (failed === null || (permanentBillRefusal(failed) && !permanentBillRefusal(e))) failed = e;
      }
    }
    if (addedStuck && notify) deps.onStuckChange?.(biz);
    if (failed !== null) throw failed;
    return result;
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
    const earlier = await finish(biz, group, true);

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

    // Hold per-product locks across Steps 1–3 so no local table sale (`send_order`), price/menu edit, or second online
    // approval for the same product(s) can grab the last unit between Step 1's check and Step 3's save.
    return withProducts(ticked.map((r) => Number(r.id_product)), async () => {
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

      // 2. CLOUD: each only if still waiting. A reply lost on the way back is finished by the APPROVAL CHECK (finish)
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
        throw new OrderError(409, why, `${why}: none of it was approved just now; it is not on the bill`);
      }

      // 3. BILL here: only what the cloud approved
      let result: { id_reservation: number; approved: number[] };
      try {
        result = await putOn(claims, await inputsFor(biz, claims.id_staff, approved, rows));
      } catch (e) {
        // the cloud said approved, the bill refused: show the conflict card and never retry while stuck;
        // SYNC_LOCKDOWN and transient DB errors are temporary, never dish conflicts (0443)
        if (permanentBillRefusal(e)) {
          const prev = stuck.get(group) ?? [];
          const add = approved.filter((row) => !prev.some((s) => s.row.id === row.id))
            .map((row) => ({ group, row, at: now().getTime() }));
          if (add.length) {
            stuck.set(group, [...prev, ...add]);
            deps.onStuckChange?.(biz);
          }
        }
        throw e;
      }
      if (approved.length < ticked.length) {
        throw new OrderError(409, why, `${why}: part of it was not approved just now; the rest is on bill #${result.id_reservation}`);
      }
      return { ...result, rejected: [...rejectedIds] };
    });
  }

  async function billClosed(claims: Claims, id: number) {
    return (await asTablet<boolean | null>(claims, "SELECT is_discharged AS r FROM public.reservation WHERE id_business = $1 AND id = $2",
      [claims.id_business, id])) === true;
  }

  return {
    /** Serializes local RPCs (`send_order`, `set_product_price`, `update_product`) with in-flight hybrid online approvals on
     *  the same product id(s), in ascending id order so unrelated products never wait and multi-item calls never deadlock. */
    withProducts,
    /** approve_online_order_cloud on this PC: one order at a time, whatever tablet asks. */
    async approve(claims: Claims, body: Record<string, unknown>) {
      const biz = business(claims);
      const { group, rejected } = readApproval(body);
      if (!(await mayHandleOrders(claims))) {
        if (!(await isStaff(claims))) throw new OrderError(401, "LOGIN_AGAIN", "log in again");
        throw new OrderError(403, "NO_PERMISSION", "permission online_orders needed");
      }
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

    /** The APPROVAL CHECK, every 5 minutes and after each reconnection: the dishes the cloud approved in the last 12 hours
     *  are compared with this PC's lines, and each order with a dish that has none is finished (finish). A dish the bill
     *  refuses stays on the Online orders page. Throws a failure (no internet: the next look tries again; one the cloud did
     *  not answer before a refusal), after trying every order. */
    async check() {
      const biz = deps.cloud.businessId();
      if (biz === null) return;
      const approved = await readApproved(biz);
      const placed = await placedOf(biz, approved.map((r) => r.id));
      const groups = new Set(approved.filter((r) => !placed.has(r.id)).map((r) => r.order_group));
      let failed: unknown = null;
      for (const group of groups) {
        try { await serial(group, () => finish(biz, group)); } catch (e) { if (failed === null || (permanentBillRefusal(failed) && !permanentBillRefusal(e))) failed = e; }
      }
      for (const group of [...stuck.keys()]) if (!groups.has(group)) stuck.delete(group);
      if (failed !== null) throw failed;
    },
    stuck: () => [...stuck.values()].flat(),
    /** Before the move back to the cloud locks this PC (sync.ts): a look now, then true while an order the cloud approved may
     *  still be on its way to a bill here (including when a newly-seen approved dish hits SYNC_LOCKDOWN, 0443). One the bill
     *  permanently refused while unlocked (stuck) does not hold the move: it never goes on a bill. */
    async waiting() {
      try { await this.check(); } catch (e) { return !permanentBillRefusal(e); }   // cloud down or DB locked on an unplaced dish: still waiting
      return false;   // every dish the cloud approved has a line here, or the bill permanently refused it
    },

    /** The Online orders page's cards: each dish the cloud approved that this PC's database refused to put on a bill. Staff
     *  who may handle app orders only. */
    async conflicts(claims: Claims): Promise<Conflict[]> {
      const biz = business(claims);
      if (!(await mayHandleOrders(claims))) {
        if (!(await isStaff(claims))) throw new OrderError(401, "LOGIN_AGAIN", "log in again");
        throw new OrderError(403, "NO_PERMISSION", "permission online_orders needed");
      }
      const cutoff = now().getTime() - STUCK_FOR_MS;
      const all = [...stuck.values()].flat().filter((s) => s.at >= cutoff);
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
    void orders.check()
      .catch((e) => jobFailed(say, "the check of the app orders", e))
      .finally(() => { if (key() !== before) tell("UPDATE"); });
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
