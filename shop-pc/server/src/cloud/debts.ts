// shop-pc/server/src/cloud/debts.ts — debts on customers with the app, on a hybrid shop's tablets (sql/RULES.md: DEBT CONFIRMED
// FIRST RULE, 0235–0237). The requests live on the cloud only (debt_request), because only the cloud can ask the customer's
// phone and hear the answer. A tablet on this PC's address asks exactly what it asks the cloud (list_bill_debts, ask_debt,
// remove_debt_request: the same staff app, CLAUDE.md section 5); this PC checks the login on its own database (an active
// staff member of its business who may take payments, a login not out of date) and passes the call on with its device
// token (the _server versions). When a bill closes on a debt, the database asks for the cloud's answer (DEBT_NEEDS_INTERNET)
// and this PC reads it (read_bill_debts) for the call to run once more (server.ts).
// Why not the tablet's login: it is this PC's own, which the cloud does not know (TOKEN SIGNING RULE in the design notes).
import type { Database } from "../database/db.ts";
import type { Claims } from "../tablets/jwt.ts";
import { CloudError, type Cloud } from "./cloud.ts";
import { OrderError } from "./orders.ts";
import { RequestError } from "../tablets/rest.ts";

/** The calls a tablet makes and the inputs each may carry; anything else is refused before the cloud is asked. */
const INPUTS = {
  list_bill_debts: ["p_id_reservation"],
  ask_debt: ["p_id_join_table", "p_amount"],
  remove_debt_request: ["p_id_debt_request"],
} as const;
export type DebtCall = keyof typeof INPUTS;
export const DEBT_CALLS = Object.keys(INPUTS) as DebtCall[];

/** A whole number the database can hold, or null: every id. */
const whole = (v: unknown): number | null => (typeof v === "number" && Number.isSafeInteger(v) ? v : null);
/** Any real number, or null: the debt's amount. Its range and decimals are the cloud's to check, with its own codes (0 is
 *  INVALID_VALUE, below 0 NEGATIVE_VALUE: fn_ask_debt), so a hybrid tablet gets the answer a cloud one gets. Why not whole():
 *  a debt of 42.50 dollars was refused here and taken on the cloud (2026-12-07). */
const money = (v: unknown): number | null => (typeof v === "number" && Number.isFinite(v) ? v : null);

export function createDebtRelay(deps: { db: Database; cloud: Cloud }) {
  /** The tablet's login on this PC's database: an active staff member of this PC's business who may take payments. */
  async function checked(claims: Claims) {
    const id = deps.cloud.businessId();
    if (id === null) throw new CloudError("CLOUD_NOT_PAIRED", 502);
    if (id !== claims.id_business) throw new OrderError(403, "NO_PERMISSION", "this shop PC serves another business");
    const { active, allowed } = await deps.db.asLogin("authenticated", claims, async (q) => {
      const row = (await q("SELECT public.fn_rls_staff_business() AS active, public.fn_rls_staff_business_with(ARRAY['take_payment']) AS allowed", [])).rows[0];
      return { active: Number(row?.active), allowed: Number(row?.allowed) };
    });
    if (active !== claims.id_business) throw new OrderError(401, "LOGIN_AGAIN", "log in again");
    if (allowed !== claims.id_business) throw new OrderError(403, "NO_PERMISSION", "you may not take payments");
  }

  return {
    /** list_bill_debts, ask_debt or remove_debt_request from a tablet, read strictly, passed on for its staff member. */
    async relay(claims: Claims, name: DebtCall, body: Record<string, unknown>) {
      if (Object.keys(body).some((k) => !(INPUTS[name] as readonly string[]).includes(k))) throw new RequestError(404, "PGRST202", "no such inputs");
      const ids = INPUTS[name].map((k) => (k === "p_amount" ? money : whole)(body[k]));
      if (ids.some((v) => v === null)) throw new OrderError(400, "INVALID_VALUE", "an id is a whole number, an amount a number");
      await checked(claims);
      // the cloud checks the rest (the bill and the seat in this business, the amount's range) and answers its own codes
      if (name === "list_bill_debts") return deps.cloud.rpc("list_bill_debts_server", { p_id_reservation: ids[0] });
      if (name === "ask_debt") return deps.cloud.rpc("ask_debt_server", { p_id_staff: claims.id_staff, p_id_join_table: ids[0], p_amount: ids[1] });
      return deps.cloud.rpc("remove_debt_request_server", { p_id_debt_request: ids[0] });
    },
    /** The cloud's requests for one bill of this business, for close_bill to read (app.bill_debts, fn_debt_request_read). */
    read: (idBill: number) => deps.cloud.rpc<unknown>("read_bill_debts", { p_id_reservation: idBill }),
  };
}
export type DebtRelay = ReturnType<typeof createDebtRelay>;
