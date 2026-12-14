// cloud/functions/payment-sweep/index.ts — the payment sweep (sql/RULES.md: ONLINE PAYMENT GATEWAY RULE point 9) as Supabase runs
// it: wake_payment_sweep calls it (pg_cron every minute, through pg_net) when a customer's online payment waits for an answer
// (list_waiting_online_payments: up to 24 hours, 0316); one run is in sweep.ts. Deployed with JWT checking off: its own key
// guards it.
// Secrets (Edge Functions > Secrets, never in the repo): PAYMENT_SWEEP_KEY (the same as the Vault's 'payment_sweep_key');
// ZAINCASH_LIVE_URL and QICARD_LIVE_URL, as payment-gateway.
import { testPaymentsAllowed } from "../payment-gateway/gateway.ts";
import { cloudDb } from "../payment-gateway/postgres.ts";
import { sameKey } from "../push-sender/message.ts";
import { sweep } from "./sweep.ts";

const LIVE = { zaincash: Deno.env.get("ZAINCASH_LIVE_URL"), qicard: Deno.env.get("QICARD_LIVE_URL") };
const TEST = testPaymentsAllowed(Deno.env.get("SUPABASE_URL"));
const db = cloudDb();

Deno.serve(async (req) => {
  if (!sameKey(req.headers.get("x-sweep-key"), Deno.env.get("PAYMENT_SWEEP_KEY"))) return new Response("no", { status: 401 });
  // one call works at most 25 seconds; the next minute asks the rest
  const r = await sweep(db, LIVE, TEST, Date.now() + 25_000);
  return Response.json({ paid: r.paid, ended: r.ended }, { status: r.failed ? 500 : 200 });
});
