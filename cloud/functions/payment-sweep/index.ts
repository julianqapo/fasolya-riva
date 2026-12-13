// cloud/functions/payment-sweep/index.ts — the payment sweep (sql/RULES.md: ONLINE PAYMENT GATEWAY RULE point 9). wake_payment_sweep
// calls it (pg_cron every minute, through pg_net) when a customer's online payment has waited 1 to 60 minutes without an answer:
// the customer's phone never came back from the provider's page. It asks the provider about each one
// (list_waiting_online_payments) and records only "paid" (finish_online_payment, as the role fasolya_payments), so the bill gets
// it as if the customer had come back. Example: Sara pays 40,000 IQD with Qi Card and loses signal on Qi Card's page; a minute or
// two later table 4's bill shows it paid, before the cashier takes the money from her friend.
// Why only "paid": the customer may still be on the provider's page, where a failure can still become a payment (a wrong code
// typed again); "paid" is final. A try still waiting stops holding the bill after 15 minutes anyway (start_online_payment).
// Secrets (Edge Functions > Secrets, never in the repo): PAYMENT_SWEEP_KEY (the same as the Vault's 'payment_sweep_key');
// ZAINCASH_LIVE_URL and QICARD_LIVE_URL, as payment-gateway. Deployed with JWT checking off: its own key guards it.
import postgres from "npm:postgres@3.4.5";
import { readAccount } from "../payment-gateway/account.ts";
import { finishTry } from "../payment-gateway/finish.ts";
import { baseOf, paymentStatus, type Account, type ProviderName } from "../payment-gateway/gateway.ts";
import { sameKey } from "../push-sender/message.ts";

type Waiting = { id_business: number; id: number; provider: ProviderName; provider_ref: string };

const LIVE = { zaincash: Deno.env.get("ZAINCASH_LIVE_URL"), qicard: Deno.env.get("QICARD_LIVE_URL") };
const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { max: 1, prepare: false });
const asPayments = <T,>(run: (tx: postgres.TransactionSql) => Promise<T>) => sql.begin(async (tx) => {
  await tx`SET LOCAL ROLE fasolya_payments`;
  return await run(tx);
});

Deno.serve(async (req) => {
  if (!sameKey(req.headers.get("x-sweep-key"), Deno.env.get("PAYMENT_SWEEP_KEY"))) return new Response("no", { status: 401 });
  const until = Date.now() + 25_000;   // one call works at most 25 seconds; the next minute asks the rest
  let paid = 0;
  try {
    const [{ w }] = await asPayments((tx) => tx<{ w: Waiting[] }[]>`SELECT public.list_waiting_online_payments() AS w`);
    // one read of each account per run; an account the provider did not answer is not asked again this run, so one provider
    // that is down never takes the whole run from the others
    const accounts = new Map<string, Account | null>();
    for (const t of w) {
      if (Date.now() > until) break;
      const k = `${t.id_business}/${t.provider}`;
      try {
        if (!accounts.has(k)) accounts.set(k, (await readAccount(sql, t.id_business, t.provider)) ?? null);
        const acc = accounts.get(k);
        const base = acc ? baseOf(acc, LIVE) : null;
        if (!acc || !base) continue;   // the account is gone or has no live server: only the customer's own return can tell
        const s = await paymentStatus(acc, base, t.provider_ref);
        if (!s) { accounts.set(k, null); continue; }
        if (s.state !== "paid") continue;
        // not recorded (a database error): logged for the developer by finishTry, asked again next minute (0303)
        if (await finishTry(sql, t.id_business, t.id, true, s.status, "cron_job")) paid++;
      } catch (e) {
        // one payment that failed never stops the others; the next minute asks it again
        console.error("payment-sweep: a payment failed", t.id_business, t.id, e instanceof Error ? e.message : e);
      }
    }
  } catch (e) {
    console.error("payment-sweep failed", e instanceof Error ? e.message : e);
    return Response.json({ paid }, { status: 500 });
  }
  return Response.json({ paid });
});
