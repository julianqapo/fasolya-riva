// cloud/functions/payment-gateway/finish.ts — records the provider's answer about a customer's try (finish_online_payment, as
// the role fasolya_payments), for payment-gateway (the customer's return to the app) and payment-sweep (ONLINE PAYMENT GATEWAY
// RULE points 6 and 9). When it cannot be recorded (a database error; a closed bill is not one: finish_online_payment records it
// on reservation_transaction as type = 'overpayment' and returns overpaid: true, 0425, 0435), the try stays waiting, so the next ask records it, and the failure goes to the developer's
// log (system_error_log). Why: the provider already holds the customer's money; a failure only printed to the function's
// console went unseen. Example: Sara's 18,000 IQD is confirmed by ZainCash during a moment's database error; her phone says
// "not confirmed yet", the sweep records it a minute later, and the developer sees the error.
// logFailure is the same log for every other failure of the two functions nobody foresaw (CLAUDE.md section 9, NOTHING STOPS
// THE PROGRAM: the developer hears it, never only a line in the function's console).
import type { Db } from "./db.ts";
import { dbCode } from "./gateway.ts";

/** Writes a failure to the developer's log (system_error_log); a log that itself fails is printed, and never throws. `code`:
 *  the database's own code when it gave one, else PROGRAM_ERROR (a failure nobody foresaw; a log code, never sent to an app). */
export async function logFailure(db: Db, f: { idBusiness: number; source: "api" | "cron_job"; code?: string | null; error: unknown;
  details: Record<string, unknown>; severity: "warning" | "critical"; table?: string; id?: number }): Promise<void> {
  try {
    await db.query(`SELECT public.log_system_error($1, $2::public.error_source, $3, $4, $5::jsonb, $6::public.error_severity, $7, $8)`,
      [f.idBusiness, f.source, f.code ?? "PROGRAM_ERROR", f.error instanceof Error ? f.error.message : String(f.error), JSON.stringify(f.details), f.severity,
        f.table ?? null, f.id ?? null]);
  } catch (x) { console.error("payments: could not log", x instanceof Error ? x.message : x); }
}

const AMOUNT_MISMATCH = "PAYMENT_AMOUNT_MISMATCH";   // log code only, never sent to an app (handler returns "pending")

/** Logs a critical mismatch when a provider reports "paid" with a missing, different amount or currency than the try's own. */
export async function logAmountMismatch(db: Db, m: { idBusiness: number; id: number; source: "api" | "cron_job"; fn: string;
  provider: string; ref: string; expectedAmount: number; gotAmount?: number | null; gotCurrency?: string | null }): Promise<void> {
  await logFailure(db, {
    idBusiness: m.idBusiness, source: m.source, code: AMOUNT_MISMATCH,
    error: new Error("provider returned a missing or mismatched amount or currency"),
    details: { function: m.fn, provider: m.provider, ref: m.ref, expectedAmount: m.expectedAmount, expectedCurrency: "IQD",
      gotAmount: m.gotAmount ?? null, gotCurrency: m.gotCurrency ?? null },
    severity: "critical", table: "customer_online_payment", id: m.id,
  });
}

/** The try's status once recorded ("paid", "failed", …) and whether a paid try landed as an overpayment (bill closed or debt
 *  already changed), or null when it could not be recorded (logged; it stays waiting). */
export async function finishTryResult(db: Db, idBusiness: number, id: number, paid: boolean, providerStatus: string | null,
  source: "api" | "cron_job"): Promise<{ status: string; overpaid: boolean } | null> {
  try {
    const rows = await db.begin(async (q) => {
      await q("SET LOCAL ROLE fasolya_payments");
      return await q("SELECT public.finish_online_payment($1, $2, $3, $4) AS r", [idBusiness, id, paid, providerStatus]);
    });
    const r = rows[0].r as { status: string; overpaid?: boolean };
    return { status: r.status, overpaid: r.overpaid === true };
  } catch (e) {
    const code = dbCode(e) ?? (e as { code?: unknown })?.code ?? "PAYMENT_NOT_RECORDED";
    await logFailure(db, { idBusiness, source, code: String(code), error: e, details: { function: "finish_online_payment", paid },
      severity: "critical", table: "customer_online_payment", id });
    return null;
  }
}

/** The try's status once recorded ("paid", "failed", …), or null when it could not be recorded (logged; it stays waiting). */
export async function finishTry(db: Db, idBusiness: number, id: number, paid: boolean, providerStatus: string | null,
  source: "api" | "cron_job"): Promise<string | null> {
  return (await finishTryResult(db, idBusiness, id, paid, providerStatus, source))?.status ?? null;
}
