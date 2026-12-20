// shop-pc/server/src/cloud/online-payments.ts — a customer's online payment reaches a hybrid shop's bill (ONLINE PAYMENT GATEWAY
// RULE point 7, 0300, 0301). The customer pays on the cloud (ZainCash, FastPay or Qi Card, confirmed there by the provider);
// this PC takes the paid payments it has not taken yet (list_online_payments), puts each on its own bill as a card payment
// (apply_online_payment: once per payment, so taking one again adds nothing), then tells the cloud it took them, with the
// payment row it made (mark_online_payments_taken).
// It looks when it starts and every 20 seconds (so within 20 seconds of the internet coming back too). Why not a live watch, as
// bill-requests.ts does: no login may read the cloud's payment table (it holds every customer's payments), so a live
// subscription would hear nothing. Why 20 seconds: the cashier must see the payment before taking the money again. Example: Sara pays 18,000 IQD at table 4; within 20 seconds the
// cashier's tablet shows it paid.
// A payment of a customer's debt (id_business_customer set, ONLINE PAYMENT GATEWAY RULE point 12, 0320) goes on that debt
// instead (apply_online_debt_payment), or on none when less is still owed than it paid; Corrections then lists it.
// A payment the PC could not put on the bill (moving back to the cloud, a database error) is not marked taken, so the next look
// tries it again; a bill that is closed or not here is marked taken with no row, and Corrections lists it for staff to give back.
// Given back on a hybrid tablet (createLatePaymentRelay, 0303, 0304, 0340): the list is the cloud's, so this PC checks the tablet's
// login and asks the cloud with its own. Given back records the drawer's take-out and the Log row here
// (record_online_payment_given_back, with the amount, currency and provider the cloud listed) and HOLDS them, not saved, while
// the cloud is asked to mark the payment (give_back_online_payment_server): saved only once the cloud said yes, undone when it
// refused or could not be reached. Why nothing is kept unless the cloud said yes (owner, 2026-12-15: "online payments are online
// records, local is not the source of truth"): saved here first, a tap the cloud failed kept its choice, so the cashier's next
// tap with the other way was ignored. Example: she taps "through the app" by mistake for Sara's 18,000, the internet drops, she
// picks "in cash" and taps again; nothing was kept, so the drawer goes down 18,000.
// Why held and not tried, undone and recorded after the cloud (owner, 2026-12-19): between the try and the recording the cloud
// was asked, and another tablet could take the drawer's cash in that moment; the cloud then said "given back" while this PC's
// recording was refused, the next tap got PAYMENT_ALREADY_GIVEN_BACK, and the payment was in no list with nothing recorded.
// Example: the drawer holds 20,000; the cashier gives Sara's 18,000 back in cash while another tablet saves a 5,000 expense.
// Held, the expense waits for the give-back and is then answered by what the drawer really holds. The cost: every save of this
// business waits while the cloud answers (the business lock), usually under a second, 8 seconds at most (cloud.ts).
// A drawer without the cash (INSUFFICIENT_FUNDS) is refused before the cloud is asked. An answer that was lost: the tablet's
// next tap (same key) gets the cloud's first answer, and this PC records its half then, once (one key per payment).
import type { Database, Query } from "../database/db.ts";
import { CloudError, type Cloud } from "./cloud.ts";
import { OrderError, UUID } from "./orders.ts";
import type { Claims } from "../tablets/jwt.ts";
import { jobFailed } from "../tablets/guard.ts";
import { RequestError } from "../tablets/rest.ts";

type Paid = { id: number; id_reservation: number; amount: string | number; id_currency: number; provider: string;
  id_business_customer?: number | null };
type Applied = { applied: boolean; id_reservation_transaction?: number | null };

export function keepOnlinePayments(opts: { db: Database; cloud: Cloud; everyMs?: number; log?: (m: string) => void }): { check(): Promise<void>; stop(): void } {
  const say = opts.log ?? ((m: string) => console.log(`online payments: ${m}`));
  let running: Promise<void> | null = null, again = false;

  async function once() {
    const biz = opts.cloud.businessId();
    if (biz === null) return;
    const paid = await opts.cloud.rpc<Paid[]>("list_online_payments", {});
    if (!Array.isArray(paid)) return;
    const taken: { id: number; id_reservation_transaction: number | null }[] = [];
    for (const p of paid) {
      try {
        const r = await opts.db.asLogin("fasolya_local_server", {}, async (q) => (await (p.id_business_customer
          ? q("SELECT public.apply_online_debt_payment($1, $2, $3, $4, $5::numeric, $6, $7) AS r",
              [biz, p.id, p.id_reservation, p.id_business_customer, String(p.amount), p.id_currency, p.provider])
          : q("SELECT public.apply_online_payment($1, $2, $3, $4::numeric, $5, $6) AS r",
              [biz, p.id, p.id_reservation, String(p.amount), p.id_currency, p.provider]))).rows[0]?.r as Applied | undefined);
        if (r) taken.push({ id: p.id, id_reservation_transaction: r.applied ? Number(r.id_reservation_transaction) || null : null });
      } catch (e) {
        jobFailed(say, "a customer's online payment", e);
      }
    }
    if (taken.length) await opts.cloud.rpc("mark_online_payments_taken", { p_items: taken });
  }

  /** One look at a time; a call during a look makes one more look right after it. */
  function check(): Promise<void> {
    if (running) { again = true; return running; }
    running = (async () => {
      try {
        do { again = false; await once(); } while (again);
      } catch (e) {
        jobFailed(say, "the customers' online payments", e);
      } finally { running = null; }
    })();
    return running;
  }

  const timer = setInterval(() => void check(), opts.everyMs ?? 20_000);
  timer.unref();
  void check();
  return { check, stop() { clearInterval(timer); } };
}

/** The calls a tablet makes about online payments on no bill (Corrections), and the inputs each may carry. */
const LATE_INPUTS = {
  list_late_online_payments: [],
  give_back_online_payment: ["p_request_key", "p_id_online_payment", "p_from_drawer"],
} as const;
export type LatePaymentCall = keyof typeof LATE_INPUTS;
export const LATE_PAYMENT_CALLS = Object.keys(LATE_INPUTS) as LatePaymentCall[];

export function createLatePaymentRelay(deps: { db: Database; cloud: Cloud }) {
  /** The tablet's login on this PC's database: an active staff member of this PC's business who may make corrections. */
  async function checked(claims: Claims): Promise<number> {
    const id = deps.cloud.businessId();
    if (id === null) throw new CloudError("CLOUD_NOT_PAIRED", 502);
    if (id !== claims.id_business) throw new OrderError(403, "NO_PERMISSION", "this shop PC serves another business");
    const me = await deps.db.asLogin("authenticated", claims, async (q) =>
      (await q("SELECT public.fn_rls_staff_business_with(ARRAY['corrections']) AS r", [])).rows[0]?.r);
    if (Number(me) !== claims.id_business) throw new OrderError(403, "NO_PERMISSION", "you may not make corrections");
    return id;
  }

  return {
    /** list_late_online_payments or give_back_online_payment from a tablet, read strictly, answered for its staff member. */
    async relay(claims: Claims, name: LatePaymentCall, body: Record<string, unknown>) {
      if (Object.keys(body).some((k) => !(LATE_INPUTS[name] as readonly string[]).includes(k))) throw new RequestError(404, "PGRST202", "no such inputs");
      if (name === "list_late_online_payments") {
        await checked(claims);
        return deps.cloud.rpc("list_late_online_payments_server", {});
      }
      const { p_request_key: key, p_id_online_payment: id, p_from_drawer: cash } = body;
      if (typeof key !== "string" || !UUID.test(key) || typeof id !== "number" || !Number.isSafeInteger(id) || typeof cash !== "boolean")
        throw new OrderError(400, "INVALID_VALUE", "the tap's key, the payment's id and whether from the drawer");
      const biz = await checked(claims);
      // what the cloud says about it, never what the tablet says: its amount, currency and provider
      const record = (p: Pick<Paid, "amount" | "id_currency" | "provider">) => (q: Query) => q(
        "SELECT public.record_online_payment_given_back($1, $2, $3, $4::numeric, $5, $6, $7) AS r",
        [biz, claims.id_staff, id, String(p.amount), p.id_currency, p.provider, cash]);
      const late = await deps.cloud.rpc<Paid[]>("list_late_online_payments_server", {});
      const p = Array.isArray(late) ? late.find((x) => x.id === id) : undefined;
      const mark = () => deps.cloud.rpc<Paid>("give_back_online_payment_server", { p_request_key: key, p_id_online_payment: id });
      // listed: recorded here and held, not saved, while the cloud is asked. A drawer without the cash or a staff member
      // switched off is refused before the cloud marks it; the cloud refusing or out of reach undoes the recording; and no
      // other tablet can take the drawer's cash in between (the business lock is held until this is saved)
      if (p) return deps.db.asLogin("fasolya_local_server", {}, async (q) => { await record(p)(q); return { id: (await mark()).id }; });
      // not listed (this tap's earlier answer was lost, or another tablet gave it back): the cloud answers which
      const done = await mark();
      await deps.db.asLogin("fasolya_local_server", {}, record(done));
      return { id: done.id };
    },
  };
}
export type LatePaymentRelay = ReturnType<typeof createLatePaymentRelay>;
