// shop-pc/server/src/cloud/online-payments.ts — a customer's online payment reaches a hybrid shop's bill (ONLINE PAYMENT GATEWAY
// RULE point 7, 0300, 0301, 0426). The customer pays on the cloud (ZainCash, FastPay or Qi Card, confirmed there by the provider);
// this PC takes the paid payments it has not taken yet (list_online_payments), puts each on its own bill as a card payment
// (apply_online_payment: once per payment, so taking one again adds nothing; if the bill is already closed, recorded directly on
// reservation_transaction as type = 'overpayment', 0426), then tells the cloud it took them, with the payment row it made
// (mark_online_payments_taken).
// It looks when it starts and every 20 seconds (so within 20 seconds of the internet coming back too). Why not a live watch, as
// bill-requests.ts does: no login may read the cloud's payment table (it holds every customer's payments), so a live
// subscription would hear nothing. Why 20 seconds: the cashier must see the payment before taking the money again. Example: Sara pays 18,000 IQD at table 4; within 20 seconds the
// cashier's tablet shows it paid.
// A payment of a customer's debt (id_business_customer set, ONLINE PAYMENT GATEWAY RULE point 12, 0320, 0426, 0429) goes on that
// debt instead (apply_online_debt_payment), or directly on the debt's reservation as type = 'overpayment' when less is still owed.
// Unreturned overpayments appear locally in Corrections (list_overpaid_bills) and are returned locally via refund_overpayment.
// A payment the PC could not put on the bill (moving back to the cloud, a database error) is not marked taken, so the next look
// tries it again.
import type { Database } from "../database/db.ts";
import type { Cloud } from "./cloud.ts";
import { jobFailed } from "../tablets/guard.ts";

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
