// cloud/functions/payment-sweep/sweep.ts — one run of the payment sweep (sql/RULES.md: ONLINE PAYMENT GATEWAY RULE point 9):
// index.ts calls it when wake_payment_sweep wakes the function; the tests call it on the development copy of the cloud database
// (shared/services/supabase/dev-cloud.int.ts). A customer's online payment that has waited 1 to 60 minutes without an answer
// (the phone never came back from the provider's page) is asked about (list_waiting_online_payments), and only "paid" is
// recorded (finish_online_payment, as the role fasolya_payments), so the bill gets it as if the customer had come back.
// Example: Sara pays 40,000 IQD with Qi Card and loses signal on Qi Card's page; a minute or two later table 4's bill shows it
// paid, before the cashier takes the money from her friend.
// Why only "paid": the customer may still be on the provider's page, where a failure can still become a payment (a wrong code
// typed again); "paid" is final. A try still waiting stops holding the bill after 15 minutes anyway (start_online_payment).
// A failure nobody foresaw is written to the developer's log (system_error_log, logFailure), never only to the console.
import { readAccount } from "../payment-gateway/account.ts";
import type { Db } from "../payment-gateway/db.ts";
import { finishTry, logFailure } from "../payment-gateway/finish.ts";
import { baseOf, paymentStatus, type Account, type LiveUrls, type ProviderName } from "../payment-gateway/gateway.ts";

type Waiting = { id_business: number | string; id: number | string; provider: ProviderName; provider_ref: string };

/** One run, until `until` (a time in ms): how many tries it recorded paid, and whether the run itself failed (logged). */
export async function sweep(db: Db, live: LiveUrls, testPayments: boolean, until: number): Promise<{ paid: number; failed: boolean }> {
  let paid = 0;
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
        const s = await paymentStatus(acc, base, t.provider_ref);
        if (!s) { accounts.set(k, null); continue; }
        if (s.state !== "paid") continue;
        // not recorded (a database error): logged for the developer by finishTry, asked again next minute (0303)
        if (await finishTry(db, idBusiness, id, true, s.status, "cron_job")) paid++;
      } catch (e) {
        // one payment that failed never stops the others; the next minute asks it again
        await logFailure(db, { idBusiness, source: "cron_job", error: e, details: { function: "payment-sweep" },
          severity: "critical", table: "customer_online_payment", id });
      }
    }
  } catch (e) {
    await logFailure(db, { idBusiness: 0, source: "cron_job", error: e, details: { function: "payment-sweep" }, severity: "critical" });
    return { paid, failed: true };
  }
  return { paid, failed: false };
}
