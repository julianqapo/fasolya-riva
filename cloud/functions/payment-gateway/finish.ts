// cloud/functions/payment-gateway/finish.ts — records the provider's answer about a customer's try (finish_online_payment, as
// the role fasolya_payments), for payment-gateway (the customer's return to the app) and payment-sweep (ONLINE PAYMENT GATEWAY
// RULE points 6 and 9). When it cannot be recorded (a database error; a closed bill is not one: finish_online_payment keeps that
// payment for Corrections, 0303), the try stays waiting, so the next ask records it, and the failure goes to the developer's
// log (system_error_log). Why: the provider already holds the customer's money; a failure only printed to the function's
// console went unseen. Example: Sara's 18,000 IQD is confirmed by ZainCash during a moment's database error; her phone says
// "not confirmed yet", the sweep records it a minute later, and the developer sees the error.
import type postgres from "npm:postgres@3.4.5";
import { dbCode } from "./gateway.ts";

/** The try's status once recorded ("paid", "failed", …), or null when it could not be recorded (logged; it stays waiting). */
export async function finishTry(sql: postgres.Sql, idBusiness: number, id: number, paid: boolean, providerStatus: string | null,
  source: "api" | "cron_job"): Promise<string | null> {
  try {
    const rows = await sql.begin(async (tx) => {
      await tx`SET LOCAL ROLE fasolya_payments`;
      return await tx`SELECT public.finish_online_payment(${idBusiness}, ${id}, ${paid}, ${providerStatus}) AS r`;
    });
    return ((rows[0] as { r: { status: string } }).r).status;
  } catch (e) {
    const code = dbCode(e) ?? (e as { code?: unknown })?.code ?? "PAYMENT_NOT_RECORDED";
    try {
      await sql`SELECT public.log_system_error(${idBusiness}, ${source}::public.error_source, ${String(code)},
        ${e instanceof Error ? e.message : String(e)}, ${sql.json({ function: "finish_online_payment", paid })},
        'critical'::public.error_severity, 'customer_online_payment', ${id})`;
    } catch (x) { console.error("payments: could not log", x instanceof Error ? x.message : x); }
    return null;
  }
}
