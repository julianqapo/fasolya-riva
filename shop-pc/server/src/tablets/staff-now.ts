// shop-pc/server/src/tablets/staff-now.ts — is the person behind a login still allowed in, right now? A login lasts up to 12 hours and its
// signature only proves who it was made for, so every door the PC answers itself asks this first (server.ts: staff, live.ts).
// The database's own check answers, the one behind every read policy (fn_rls_staff_business): an active staff member, not
// removed, the password not changed since, the business not closed. The PC asks its own database; when the business works on the
// cloud the PC has no staff of its own, so it asks the cloud with the person's own login.
// Why: a waiter switched off at 6 pm kept a login until 5 am, and with it could make the kitchen printer print all night.
import type { Database } from "../database/db.ts";
import type { Identity } from "./server.ts";
import { CloudError } from "../cloud/cloud.ts";
import { verifyJwt, type Claims } from "./jwt.ts";

export type StaffNow = { active: boolean; may: boolean };
export type AskStaffNow = (token: string, claims: Claims, permission?: string, waitMs?: number) => Promise<StaffNow>;

/** active: the person may use the app now; may: and has `permission` (true when none is asked).
 *  Errors: CLOUD_UNREACHABLE (the business works on the cloud, which does not answer): never "allowed" and never "not active". */
export function createStaffNow(deps: { db: Database; key: string; identity: () => Identity; cloud?: { url: string; key: string }; now?: () => number }): AskStaffNow {
  const now = deps.now ?? (() => Math.floor(Date.now() / 1000));
  return async (token, claims, permission, waitMs = 10_000) => {
    const mine = (v: unknown) => v !== null && v !== undefined && Number(v) === claims.id_business;
    const me = deps.identity();
    if (me.ready && me.mode !== "cloud") {
      return deps.db.asLogin("authenticated", claims, async (q) => {
        const r = (await q("SELECT public.fn_rls_staff_business() AS active, CASE WHEN $1::text IS NOT NULL THEN public.fn_rls_staff_business_with(ARRAY[$1::text]) END AS may",
          [permission ?? null])).rows[0] as { active: unknown; may: unknown } | undefined;
        return { active: mine(r?.active), may: mine(permission ? r?.may : r?.active) };
      }, waitMs);   // the same wait as on the cloud: the setup status asks with 3 seconds, so a busy database never holds a tablet 10
    }
    // a login this PC signed before the business moved to the cloud: the cloud does not know it
    if (!deps.cloud || verifyJwt(token, deps.key, now())) return { active: false, may: false };
    const { url, key } = deps.cloud;
    const ask = async (fn: string, body: object) => {
      let status = 0, answer: unknown;
      try {
        const r = await fetch(`${url.replace(/\/+$/, "")}/rest/v1/rpc/${fn}`, { method: "POST", body: JSON.stringify(body), signal: AbortSignal.timeout(waitMs),
          headers: { apikey: key, authorization: `Bearer ${token}`, "content-type": "application/json" } });
        status = r.status;
        answer = await r.json();
      } catch { /* no answer in time, or not JSON: below */ }
      if (status === 401) return false;
      // a Wi-Fi's own page is not the cloud's answer either
      if (status !== 200 || (answer !== null && typeof answer !== "number")) throw new CloudError("CLOUD_UNREACHABLE", 502, "the cloud cannot be reached from the shop PC");
      return mine(answer);
    };
    if (permission && await ask("fn_rls_staff_business_with", { p_codes: [permission] })) return { active: true, may: true };
    const active = await ask("fn_rls_staff_business", {});
    return { active, may: active && !permission };
  };
}
