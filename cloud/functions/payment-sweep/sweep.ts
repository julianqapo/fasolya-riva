// cloud/functions/payment-sweep/sweep.ts — one run of the payment sweep (sql/RULES.md: ONLINE PAYMENT GATEWAY RULE point 9):
// index.ts calls it when wake_payment_sweep wakes the function; the tests call it on the development copy of the cloud database
// (shared/services/supabase/dev-cloud.int.ts). A customer's online payment left without an answer (the phone never came back
// from the provider's page) is asked about for 24 hours (list_waiting_online_payments: every minute the first hour, then every
// 10 minutes, 0316; the ones never asked first, then the ones asked longest ago, 0360), and the answer is recorded
// (finish_online_payment, as the role fasolya_payments) as soon as the provider gives it: "paid", so the bill gets it as if the
// customer had come back, or "failed".
// Example: Sara pays 40,000 IQD with Qi Card and loses signal on Qi Card's page; a minute or two later table 4's bill shows it
// paid, before the cashier takes the money from her friend; had Qi Card been down until 22:10, it shows then.
// A failed try is final (owner, 2026-12-15): the customer's next tap is a new try. A try still waiting stops holding the bill
// after 15 minutes anyway (start_online_payment).
// Each try is asked about with the account it is paid into, the copy it kept when it was saved (readTryAccount, 0370), never
// the account the owner saved since. An account whose provider gives no answer is asked nothing more this run; an answer about
// one payment (not found) leaves only that payment waiting (aboutTheAccount, 0316).
// The tries the run never reached before its time ran out are given back (release_waiting_online_payments, 0369): the list marks
// what it lists, so without it they stayed marked asked and the oldest were never really asked. Example: Sara's 30,000 paid
// with ZainCash at 20:50, her phone dead; her friend paid it again in cash, and the sweep heard "paid" only at 23:30.
// A failure nobody foresaw is written to the developer's log (system_error_log, logFailure), never only to the console.
import { readTryAccount } from "../payment-gateway/account.ts";
import type { Db } from "../payment-gateway/db.ts";
import { finishTry, logAmountMismatch, logFailure } from "../payment-gateway/finish.ts";
import { baseOf, paidMatches, paymentStatus, type LiveUrls, type ProviderName } from "../payment-gateway/gateway.ts";

type Waiting = { id_business: number | string; id: number | string; provider: ProviderName; provider_ref: string };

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
    // the accounts (by their Vault secret) whose provider did not answer: not asked again this run, so one provider that is
    // down never takes the whole run from the others
    const down = new Set<string>();
    const tries = w as Waiting[];
    for (const [i, t] of tries.entries()) {
      if (Date.now() > until) {
        // time is up: the rest were never asked, so they go first the next run (0369)
        await db.begin(async (q) => {
          await q("SET LOCAL ROLE fasolya_payments");
          await q("SELECT public.release_waiting_online_payments($1::jsonb)", [JSON.stringify(tries.slice(i))]);
        });
        break;
      }
      const idBusiness = Number(t.id_business), id = Number(t.id);
      try {
        const mine = await readTryAccount(db, idBusiness, id);
        if (!mine || down.has(mine.key)) continue;
        const acc = mine.account;
        // a test account only where test payments are taken (testPaymentsAllowed: never production)
        const base = !acc.testMode || testPayments ? baseOf(acc, live) : null;
        if (!base) continue;   // its secret is gone or its live server is not known: only the customer's own return can tell
        const s = await paymentStatus(acc, base, t.provider_ref, fetcher);
        if (!s) { down.add(mine.key); continue; }   // the provider gave no answer: none of this account's this run
        if (s.state === "pending") continue;
        // verify any amount / currency returned by the provider matches what we started before crediting the bill
        if (s.state === "paid" && !paidMatches(s, mine.amount)) {
          await logAmountMismatch(db, { idBusiness, id, source: "cron_job", fn: "payment-sweep",
            provider: acc.provider, ref: t.provider_ref, expectedAmount: mine.amount, gotAmount: s.amount, gotCurrency: s.currency });
          continue;
        }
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
