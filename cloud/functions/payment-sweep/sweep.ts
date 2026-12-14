// cloud/functions/payment-sweep/sweep.ts — one run of the payment sweep (sql/RULES.md: ONLINE PAYMENT GATEWAY RULE point 9):
// index.ts calls it when wake_payment_sweep wakes the function; the tests call it on the development copy of the cloud database
// (shared/services/supabase/dev-cloud.int.ts). A customer's online payment left without an answer (the phone never came back
// from the provider's page) is asked about for 24 hours (list_waiting_online_payments: every minute the first hour, then every
// 10 minutes, 0316), and the answer is recorded (finish_online_payment, as the role fasolya_payments): "paid" at once, so the
// bill gets it as if the customer had come back; "failed" only once the list says it is final (over an hour old).
// Example: Sara pays 40,000 IQD with Qi Card and loses signal on Qi Card's page; a minute or two later table 4's bill shows it
// paid, before the cashier takes the money from her friend; had Qi Card been down until 22:10, it shows then.
// Why "failed" only after an hour: the customer may still be on the provider's page, where a failure can still become a payment
// (a wrong PIN typed again); after an hour the page cannot be used. A try still waiting stops holding the bill after 15 minutes
// anyway (start_online_payment).
// An account whose provider gives no answer is asked nothing more this run; an answer about one payment (not found) leaves only
// that payment waiting (aboutTheAccount, 0316).
// A failure nobody foresaw is written to the developer's log (system_error_log, logFailure), never only to the console.
import { readAccount } from "../payment-gateway/account.ts";
import type { Db } from "../payment-gateway/db.ts";
import { finishTry, logFailure } from "../payment-gateway/finish.ts";
import { baseOf, paymentStatus, type Account, type LiveUrls, type ProviderName } from "../payment-gateway/gateway.ts";

type Waiting = { id_business: number | string; id: number | string; provider: ProviderName; provider_ref: string; final?: boolean };

/** One run, until `until` (a time in ms): how many tries it recorded paid and failed, and whether the run itself failed (logged).
 *  `fetcher` reaches the providers: the network, or in a test a stand-in for the answers no test can make happen (a customer
 *  paying on the provider's page). */
export async function sweep(db: Db, live: LiveUrls, testPayments: boolean, until: number, fetcher: typeof fetch = fetch):
  Promise<{ paid: number; ended: number; failed: boolean }> {
  let paid = 0, ended = 0;
  try {
    const [{ w }] = await db.begin(async (q) => {
      await q("SET LOCAL ROLE fasolya_payments");
      return await q("SELECT public.list_waiting_online_payments() AS w");
    });
    // one read of each account per run; an account the provider did not answer is not asked again this run, so one provider
    // that is down never takes the whole run from the others
    const accounts = new Map<string, Account | null>();
    for (const t of w as Waiting[]) {
      if (Date.now() > until) break;
      const idBusiness = Number(t.id_business), id = Number(t.id), k = `${idBusiness}/${t.provider}`;
      try {
        if (!accounts.has(k)) accounts.set(k, (await readAccount(db, idBusiness, t.provider)) ?? null);
        const acc = accounts.get(k);
        // a test account only where test payments are taken (testPaymentsAllowed: never production)
        const base = acc && (!acc.testMode || testPayments) ? baseOf(acc, live) : null;
        if (!acc || !base) continue;   // the account is gone or has no live server: only the customer's own return can tell
        const s = await paymentStatus(acc, base, t.provider_ref, fetcher);
        if (!s) { accounts.set(k, null); continue; }   // the provider gave no answer: none of this account's this run
        if (s.state === "pending" || (s.state === "failed" && t.final !== true)) continue;
        // not recorded (a database error): logged for the developer by finishTry, asked again next run (0303)
        if (await finishTry(db, idBusiness, id, s.state === "paid", s.status, "cron_job")) { if (s.state === "paid") paid++; else ended++; }
      } catch (e) {
        // one payment that failed never stops the others; the next minute asks it again
        await logFailure(db, { idBusiness, source: "cron_job", error: e, details: { function: "payment-sweep" },
          severity: "critical", table: "customer_online_payment", id });
      }
    }
  } catch (e) {
    await logFailure(db, { idBusiness: 0, source: "cron_job", error: e, details: { function: "payment-sweep" }, severity: "critical" });
    return { paid, ended, failed: true };
  }
  return { paid, ended, failed: false };
}
