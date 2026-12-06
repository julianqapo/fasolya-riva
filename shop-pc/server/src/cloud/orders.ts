// shop-pc/server/src/cloud/orders.ts — app orders in hybrid (sql/RULES.md, reservation_order_pending: "Approval order", APPROVAL
// CHECK, "On reject"). The orders wait on the cloud only; the bill is on this PC. The tablet asks exactly what it asks the
// cloud in cloud mode (the same staff app, the same calls: CLAUDE.md section 5), and the PC does the hybrid steps itself:
//   approve_online_order_cloud(p_order_group, p_rejected) →
//     0. FETCH: reads the order's rows from the cloud (never from the tablet); only those still waiting are answered, whatever
//        happened to the rest (0223), and a takeaway's accepted ones join the bill its order's accepted dishes are on while
//        that bill is open and that order still "preparing", else a bill of their own (0225, 0226);
//     1. LOCAL first: approve_online_order on this PC's database puts the ticked lines on one bill;
//     2. CLOUD second: set_pending_order_status marks them approved and the unticked ones rejected, each only if still
//        waiting. A line the customer cancelled (or that expired) meanwhile is taken off the bill again. If the internet
//        is gone, the bill keeps the lines and the APPROVAL CHECK tells the cloud later, the unticked dishes too: they are
//        on no bill, so this PC keeps them in a file until the cloud heard them (app-order-refusals.json). Why: forgotten, they
//        stayed "waiting" for good. Example: Riva accepts Sara's burger and refuses the fries as the internet drops; Sara's
//        phone said "waiting" for the fries all evening, and no tablet could refuse them any more.
//   a line unticked is refused when it is already on a bill here, whether or not other lines are ticked.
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
/** A waiting row as step 0 reads it from the cloud. */
type Pending = { id: number; status: string; id_product: number; quantity: number | string; note: string | null; price_shown: number | string;
  order_type: "on_site" | "takeaway" | "delivery"; id_customer: string | null; id_reservation: number | null; delivery_phone: string | null;
  delivery_address: string | null; is_gift_wish: boolean; id_customer_gifter: string | null; id_reservation_gifter: number | null };
type Line = { id_pending: number; id_line: number; id_reservation: number; id_staff: number | null; created_at: string; is_open: boolean };
/** An app order the cloud says is cancelled, rejected or expired after this PC put it on a bill. The line is taken off.
 *  wasted: the kitchen ticket had printed, or the line was done, so the stock stays out. */
export type Disagreement = { id_pending: number; id_line: number; id_reservation: number; status: string; wasted: boolean };
/** One of them as the Online orders page shows it: the dish, the bill, and that it was taken off. */
export type Conflict = { id_pending: number; id_reservation: number; status: string; quantity: number; product: Record<string, string>;
  order_type: string; place: number | null; is_wasted: boolean };

const PENDING_COLUMNS = "id,status,id_product,quantity,note,price_shown,order_type,id_customer,id_reservation,delivery_phone," +
  "delivery_address,is_gift_wish,id_customer_gifter,id_reservation_gifter";
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
/** The tables the tablet reads that exist only on the cloud, and the tables a read of them may join (all synced copies
 *  of what staff read on this PC anyway). */
export const CLOUD_TABLES = new Set(["reservation_order_pending", "customer"]);
const JOINABLE = new Set(["product", "reservation", "place"]);
const READ_PARAMS = new Set(["select", "order", "limit", "offset", "or"]);

/** A refusal with the staff app's code, in Supabase's shape (the app reads `details`). */
export class OrderError extends Error {
  status: number;
  code: string;
  extra: Record<string, unknown>;
  constructor(status: number, code: string, message: string, extra: Record<string, unknown> = {}) {
    super(message); this.status = status; this.code = code; this.extra = extra;
  }
}

/** Unticked dishes of an accepted order the cloud has not heard of yet, by order group: which ticked ones they came with. */
type Refusals = Record<string, { biz: number; ticked: number[]; items: { id: number; status: string; id_staff: number; reason: string }[] }>;

const say = (m: string) => console.log(`app orders: ${m}`);

export function createOrders(deps: { db: Database; cloud: Cloud; now?: () => Date;
  /** where the refusals the cloud has not heard are kept, so they survive a restart */
  refusalsFile: string }) {
  const now = deps.now ?? (() => new Date());
  const busy = new Map<string, Promise<unknown>>();   // one answer per order at a time on this PC (two tablets, a retry)
  let disagreements: Disagreement[] = [];

  let refusals: Refusals = {};
  try { refusals = Object(JSON.parse(readFileSync(deps.refusalsFile, "utf8"))) as Refusals; } catch { /* none yet, or unreadable: they expire on the cloud */ }
  /** Keeps (or, with null, forgets) an order's refusals. A disk that cannot save them never stops the order: they are still sent
   *  while this program runs. */
  const keepRefusals = (group: string, r: Refusals[string] | null) => {
    if (!r && !refusals[group]) return;
    if (r) refusals[group] = r; else delete refusals[group];
    try {
      writeFileSync(`${deps.refusalsFile}.new`, JSON.stringify(refusals), { mode: 0o600, flush: true });
      renameSync(`${deps.refusalsFile}.new`, deps.refusalsFile);
    } catch (e) { jobFailed(say, "saving the refused dishes of an app order", e); }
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
  const linesOf = (biz: number, ids: number[] | null) =>
    asPc<Line[]>({}, "SELECT public.list_app_order_lines($1, $2::bigint[]) AS r", [biz, ids]);
  const setStatus = (items: object[]) => deps.cloud.rpc<{ id: number; status: string }[]>("set_pending_order_status", { p_items: items });
  // the same check the cloud's read policies make (fn_rls_staff_business_with: an active staff member, the owner or with
  // the permission, a login not out of date), on this PC's database
  const mayHandleOrders = async (claims: Claims) =>
    Number(await asTablet<string | null>(claims, "SELECT public.fn_rls_staff_business_with(ARRAY['online_orders']) AS r", [])) === claims.id_business;
  const isStaff = async (claims: Claims) =>
    Number(await asTablet<string | null>(claims, "SELECT public.fn_rls_staff_business() AS r", [])) === claims.id_business;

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

  async function answer(claims: Claims, body: Record<string, unknown>) {
    const biz = business(claims);
    const { group, rejected } = readApproval(body);
    if (!(await mayHandleOrders(claims))) throw new OrderError(403, "NO_PERMISSION", "permission online_orders needed");

    // 0. FETCH: the rows themselves, from the cloud; nothing about the order comes from the tablet
    const search = new URLSearchParams({ select: PENDING_COLUMNS, id_business: `eq.${biz}`, order_group: `eq.${group}`, order: "id" });
    const rows = JSON.parse((await deps.cloud.read("reservation_order_pending", search)).body) as Pending[];
    // only the dishes still waiting are answered, whatever happened to the rest of the order (approve_online_order_cloud, 0223)
    const waiting = rows.filter((r) => r.status === "pending" && !(r.is_gift_wish && !r.id_customer_gifter));
    if (!waiting.length) throw new OrderError(409, "ORDER_NOT_PENDING", "this order was cancelled or handled already");
    const ids = new Set(rows.map((r) => r.id));
    if (rejected.some((r) => !ids.has(r.id))) throw new OrderError(400, "INVALID_VALUE", "an unticked line is not in this order");
    const rejectedIds = new Set(rejected.map((r) => r.id));
    if (rejected.some((r) => !waiting.some((w) => w.id === r.id))) {
      throw new OrderError(409, "ORDER_NOT_PENDING", "an unticked item was cancelled or handled already");
    }
    const ticked = waiting.filter((r) => !rejectedIds.has(r.id));
    const rejectItems = rejected.map((r) => ({ id: r.id, status: "rejected", id_staff: claims.id_staff, reason: r.reason }));

    // On reject: never a dish already on a bill here (approved while the cloud did not hear it), also when other dishes are ticked.
    // Why: refused on the cloud, the check then took it off the bill although cooked, and the ticked ones opened a second bill.
    // Example: Riva's burger printed as the cloud failed; a waiter ticked the fries and unticked the burger: Sara's app said
    // "refused", the burger was wasted and the fries were a second order
    const onBill = rejectedIds.size ? await linesOf(biz, [...rejectedIds]) : [];
    if (onBill.length) {
      throw new OrderError(409, "ALREADY_ON_BILL", `already approved, it is on bill #${onBill[0].id_reservation}`, { id_reservation: onBill[0].id_reservation });
    }
    if (!ticked.length) {
      await setStatus(rejectItems);
      return { rejected: [...rejectedIds] };
    }

    // before step 1, so a power cut right after it forgets no refusal; check() sends them only once the ticked ones are on a bill
    keepRefusals(group, rejectItems.length ? { biz, ticked: ticked.map((r) => r.id), items: rejectItems } : null);

    // 1. LOCAL first: the lines go on one bill with the cloud's own values (WHO MAY CALL IT); a retry adds nothing twice
    const f = ticked[0];
    // a takeaway or delivery dish joins the bill the order's accepted dishes are on, never a second order in the customer's app;
    // only while that bill is open (0225): paid and closed, it takes no line, so the dish gets a bill of its own. Example: Sara
    // paid for her burger; her fries, still waiting, failed "bill closed" on every Accept and then expired. The database also
    // uses it only while that order is still "preparing" (approve_online_order, 0226): done or on the road, a bill of its own
    const accepted = rows.filter((r) => r.status === "approved").map((r) => r.id);
    const bill = f.id_reservation ?? (accepted.length ? (await linesOf(biz, accepted)).find((l) => l.is_open)?.id_reservation ?? null : null);
    const lines = ticked.map((r) => ({ id_pending: r.id, id_product: r.id_product, quantity: r.quantity, note: r.note, price_shown: r.price_shown }));
    const inputs = f.is_gift_wish
      ? [biz, claims.id_staff, JSON.stringify(lines), "on_site", f.id_customer_gifter, f.id_reservation_gifter, null, null, f.id_reservation]
      : [biz, claims.id_staff, JSON.stringify(lines), f.order_type, f.id_customer, bill, f.delivery_phone, f.delivery_address, null];
    let result: { id_reservation: number; approved: number[] };
    try {
      result = await asPc(claims, `SELECT public.approve_online_order($1, $2, $3::jsonb, $4::public.order_type, $5::uuid, $6, $7, $8, $9) AS r`, inputs);
    } catch (e) {
      keepRefusals(group, null);
      // a refusal of the database is logged like any failed call (WHO LOGS A FAILED ACTION)
      const pgCode = (e as { code?: unknown }).code;
      if (typeof pgCode === "string" && pgCode.length === 5) {
        await logFailedCall(deps.db, "approve_online_order", { p_order_group: group, p_lines: lines }, claims, e as DbFailure).catch(() => undefined);
      }
      // the order's own bill (the table, or a wish's wisher) is closed here before the cloud heard it: nobody is left to
      // serve it, so it ends now (GIFT WISH RULE step 4, BILL CLOSED, ORDERS WAITING). A closed gifter's bill is left to the
      // cloud, which opens the wish again when that bill arrives (GIFT WISH RULE step 5).
      // Only the order's own bill: the accepted dishes' bill closing a moment ago ends nothing, the next Accept makes a new one.
      if (codeOf(e) === "BILL_CLOSED" && f.id_reservation !== null && await billClosed(claims, f.id_reservation)) {
        await setStatus(waiting.map((r) => ({ id: r.id, status: "expired" }))).catch(() => undefined);
      }
      throw e;
    }

    // 2. CLOUD second: each only if still waiting
    let after: { id: number; status: string }[];
    try {
      after = await setStatus([...ticked.map((r) => ({ id: r.id, status: "approved", id_staff: claims.id_staff, approved_at: now().toISOString() })), ...rejectItems]);
    } catch (e) {
      // the bill keeps the lines; the APPROVAL CHECK finishes step 2 when the cloud answers again
      jobFailed(say, "telling the cloud about an approved app order", e);
      return { ...result, rejected: [...rejectedIds] };
    }
    keepRefusals(group, null);
    const gone = after.filter((a) => !rejectedIds.has(a.id) && a.status !== "approved").map((a) => a.id);
    if (gone.length) {
      // the customer cancelled (or it expired) a moment ago: nothing was cooked yet, so the stock goes back
      const onBill = await linesOf(biz, gone);
      let left = 0;
      for (const l of onBill) {
        try { await asTablet(claims, "SELECT public.cancel_order_line($1, false) AS r", [l.id_line]); }
        catch { left++; }
      }
      if (left) {
        throw new OrderError(409, "CUSTOMER_CANCELLED_ON_BILL", `the customer cancelled just now; take it off bill #${result.id_reservation}`,
          { id_reservation: result.id_reservation });
      }
      throw new OrderError(409, "CUSTOMER_CANCELLED", "the customer cancelled just now; it was taken off the bill");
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
      const key = typeof body.p_order_group === "string" ? body.p_order_group.toLowerCase() : "";
      const before = busy.get(key) ?? Promise.resolve();
      const run = before.catch(() => undefined).then(() => answer(claims, body));
      busy.set(key, run);
      try { return await run; } finally { if (busy.get(key) === run) busy.delete(key); }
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

    /** The APPROVAL CHECK: every app line on an open bill here, against its row on the cloud. Still waiting there → tell
     *  the cloud now, as approved by the staff member who approved it, at that time. Cancelled, rejected or expired
     *  there → the line comes off the bill (remove_app_line_after_cancel). Staff cannot change the cloud row. The
     *  customer can send a cancelled order back to waiting. The page shows what was taken off while the cloud row
     *  is still cancelled, rejected or expired (list_removed_app_order_lines). */
    async check() {
      const biz = deps.cloud.businessId();
      if (biz === null) return;
      const cloudStatus = async (ids: number[]) => {
        const cloud = new Map<number, string>();
        if (!ids.length) return cloud;
        for (let i = 0; i < ids.length; i += 100) {
          const part = ids.slice(i, i + 100);
          const search = new URLSearchParams({ select: "id,status", id_business: `eq.${biz}`, id: `in.(${part.join(",")})` });
          for (const r of JSON.parse((await deps.cloud.read("reservation_order_pending", search)).body) as { id: number; status: string }[]) {
            cloud.set(r.id, r.status);
          }
        }
        return cloud;
      };
      // the dishes staff refused while the internet was gone (not those of an order being answered right now)
      for (const [group, r] of Object.entries(refusals)) {
        if (busy.has(group)) continue;
        try {
          if (r.biz === biz && (await linesOf(biz, r.ticked)).length) await setStatus(r.items);
          if (!busy.has(group)) keepRefusals(group, null);
        } catch (e) { jobFailed(say, "telling the cloud about refused dishes", e); }
      }
      const lines = await linesOf(biz, null);
      const cloud = await cloudStatus(lines.map((l) => l.id_pending));
      const waiting = lines.filter((l) => cloud.get(l.id_pending) === "pending");
      for (let i = 0; i < waiting.length; i += 100) {
        const part = waiting.slice(i, i + 100);
        const after = await setStatus(part.map((l) => ({ id: l.id_pending, status: "approved", id_staff: l.id_staff, approved_at: l.created_at })));
        for (const a of after) cloud.set(a.id, a.status);
      }
      for (const l of lines) {
        const s = cloud.get(l.id_pending);
        if (s !== "cancelled" && s !== "rejected" && s !== "expired") continue;
        try {
          await asPc({}, "SELECT public.remove_app_line_after_cancel($1, $2) AS r", [biz, l.id_line]);
        } catch (e) {
          jobFailed(say, "taking a cancelled app order off its bill", e);
        }
      }
      const off = await asPc<{ id_pending: number; id_line: number; id_reservation: number; is_wasted: boolean }[]>(
        {}, "SELECT public.list_removed_app_order_lines($1) AS r", [biz]) ?? [];
      const offCloud = await cloudStatus(off.map((l) => l.id_pending));
      const found: Disagreement[] = [];
      const newest = new Map<number, number>();
      for (const l of off) newest.set(l.id_pending, Math.max(newest.get(l.id_pending) ?? 0, l.id_line));
      for (const l of off) {
        if (newest.get(l.id_pending) !== l.id_line) continue;   // cancelled, sent again and cancelled again: one message
        const s = offCloud.get(l.id_pending);
        if (s === "cancelled" || s === "rejected" || s === "expired") {
          found.push({ id_pending: l.id_pending, id_line: l.id_line, id_reservation: l.id_reservation, status: s, wasted: l.is_wasted });
        }
      }
      for (const d of found) if (!disagreements.some((x) => x.id_pending === d.id_pending)) {
        console.warn(`app order ${d.id_pending} is ${d.status} on the cloud: taken off bill #${d.id_reservation}`);
      }
      disagreements = found;
    },
    disagreements: () => disagreements,

    /** The Online orders page's messages: each app order the cloud says is cancelled, rejected or expired after this PC
     *  put it on a bill. The line is already off the bill. Staff who may handle app orders only. */
    async conflicts(claims: Claims): Promise<Conflict[]> {
      const biz = business(claims);
      if (!(await mayHandleOrders(claims))) throw new OrderError(403, "NO_PERMISSION", "permission online_orders needed");
      if (!disagreements.length) return [];
      // a bill closed since the last check leaves at once
      const lines = await asTablet<{ id: number; quantity: string; name: Record<string, string>; order_type: string; place: number | null }[] | null>(claims,
        `SELECT pg_catalog.jsonb_agg(pg_catalog.jsonb_build_object('id', o.id, 'quantity', o.quantity, 'name', p.name, 'order_type', r.order_type,
           'place', pl.number)) AS r
           FROM public.reservation_order o
           JOIN public.product p ON p.id_business = o.id_business AND p.id = o.id_product
           JOIN public.reservation r ON r.id_business = o.id_business AND r.id = o.id_reservation
           LEFT JOIN public.place pl ON pl.id_business = r.id_business AND pl.id = r.id_place
          WHERE o.id_business = $1 AND o.id = ANY ($2::bigint[]) AND NOT r.is_discharged`,
        [biz, disagreements.map((d) => d.id_line)]) ?? [];
      const byLine = new Map(lines.map((l) => [l.id, l]));
      return disagreements.filter((d) => byLine.has(d.id_line)).map((d) => {
        const l = byLine.get(d.id_line)!;
        return { id_pending: d.id_pending, id_reservation: d.id_reservation, status: d.status, quantity: Number(l.quantity), product: l.name,
          order_type: l.order_type, place: l.place, is_wasted: d.wasted };
      });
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
  // after each check, the Online orders page reads again when its cards changed (a new disagreement, or one gone)
  const key = () => orders.disagreements().map((d) => d.id_pending).join(",");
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
