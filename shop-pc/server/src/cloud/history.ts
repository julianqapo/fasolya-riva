// shop-pc/server/src/cloud/history.ts — who joined a hybrid shop's bills with the app, for its tablets' Reservation history
// (0309). The bills are on this PC (list_bill_history runs on its own database), but who joined them is on the cloud only
// (join_table). A tablet asks list_bill_guests exactly as it asks the cloud (the same staff app, CLAUDE.md section 5); this PC
// checks the login on its own database (an active staff member of its business who may view reports) and passes the call on
// with its device token (list_bill_guests_server). With no internet the call fails and the page shows the bills without the
// guests, saying they need the internet (owner, 2026-12-13, choice B).
// Why not the tablet's login: it is this PC's own, which the cloud does not know (TOKEN SIGNING RULE in the design notes).
import type { Database } from "../database/db.ts";
import type { Claims } from "../tablets/jwt.ts";
import { CloudError, type Cloud } from "./cloud.ts";
import { OrderError } from "./orders.ts";
import { RequestError } from "../tablets/rest.ts";

const INPUTS = ["p_name", "p_ids"];
export const HISTORY_CALLS = ["list_bill_guests"];

export function createHistoryRelay(deps: { db: Database; cloud: Cloud }) {
  return {
    /** list_bill_guests from a tablet, read strictly, passed on for its staff member. */
    async relay(claims: Claims, body: Record<string, unknown>) {
      if (Object.keys(body).some((k) => !INPUTS.includes(k))) throw new RequestError(404, "PGRST202", "no such inputs");
      const { p_name: name = null, p_ids: ids = null } = body;
      // the lengths are the cloud's to check, with its own code; only the kinds are checked here
      if ((name !== null && typeof name !== "string") || (ids !== null && (!Array.isArray(ids) || ids.length > 50
        || !ids.every((x) => typeof x === "number" && Number.isSafeInteger(x)))))
        throw new OrderError(400, "INVALID_VALUE", "a name, and at most 50 whole numbers");
      const id = deps.cloud.businessId();
      if (id === null) throw new CloudError("CLOUD_NOT_PAIRED", 502);
      if (id !== claims.id_business) throw new OrderError(403, "NO_PERMISSION", "this shop PC serves another business");
      const { active, allowed } = await deps.db.asLogin("authenticated", claims, async (q) => {
        const row = (await q("SELECT public.fn_rls_staff_business() AS active, public.fn_rls_staff_business_with(ARRAY['view_reports']) AS allowed", [])).rows[0];
        return { active: Number(row?.active), allowed: Number(row?.allowed) };
      });
      if (active !== claims.id_business) throw new OrderError(401, "LOGIN_AGAIN", "log in again");
      if (allowed !== claims.id_business) throw new OrderError(403, "NO_PERMISSION", "you may not view reports");
      return deps.cloud.rpc("list_bill_guests_server", { p_name: name, p_ids: ids });
    },
  };
}
export type HistoryRelay = ReturnType<typeof createHistoryRelay>;
