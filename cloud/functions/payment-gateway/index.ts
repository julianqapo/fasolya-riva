// cloud/functions/payment-gateway/index.ts — the payment-gateway cloud function (ONLINE PAYMENT GATEWAY RULE) as Supabase runs
// it: what it does is in handler.ts; here it is given the project's database (postgres.ts) and settings. Deployed with JWT
// checking on.
// Secrets: ZAINCASH_LIVE_URL and QICARD_LIVE_URL (the live servers, given at each contract; without them only the test servers
// work, and only on the development project: testPaymentsAllowed). FastPay's live server is in its documentation.
import { paymentGateway } from "./handler.ts";
import { testPaymentsAllowed } from "./gateway.ts";
import { cloudDb } from "./postgres.ts";

const URL_ = Deno.env.get("SUPABASE_URL")!;
Deno.serve(paymentGateway({
  db: cloudDb(),
  url: URL_,
  anon: Deno.env.get("SUPABASE_ANON_KEY")!,
  live: { zaincash: Deno.env.get("ZAINCASH_LIVE_URL"), qicard: Deno.env.get("QICARD_LIVE_URL") },
  testPayments: testPaymentsAllowed(URL_),
}));
