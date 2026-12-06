// shop-pc/server/src/cloud/push.ts — push notifications on a hybrid shop's tablets (CLAUDE.md section 8). A tablet on this PC's
// address is logged in with this PC's own login, which the cloud does not know, so its "turn notifications on" cannot reach
// the cloud by itself. The tablet asks exactly what it asks the cloud (save_push_subscription / remove_push_subscription,
// the same staff app: CLAUDE.md section 5); this PC checks the login on its own database (an active staff member of its
// business, a login not out of date) and passes it on for that staff member with its device token
// (save_push_subscription_server / remove_push_subscription_server, 0184). The cloud then sends that tablet the business's
// notifications like any other staff device.
import type { Database } from "../database/db.ts";
import type { Claims } from "../tablets/jwt.ts";
import { CloudError, type Cloud } from "./cloud.ts";
import { OrderError } from "./orders.ts";
import { RequestError } from "../tablets/rest.ts";

const SAVE_INPUTS = ["p_endpoint", "p_p256dh", "p_auth_secret", "p_language", "p_app"];
const REMOVE_INPUTS = ["p_endpoint", "p_app"];

export function createPushRelay(deps: { db: Database; cloud: Cloud }) {
  /** The tablet's login on this PC's database: an active staff member of this PC's business (fn_rls_staff_business). */
  async function checked(claims: Claims) {
    const id = deps.cloud.businessId();
    if (id === null) throw new CloudError("CLOUD_NOT_PAIRED", 502);
    if (id !== claims.id_business) throw new OrderError(403, "NO_PERMISSION", "this shop PC serves another business");
    const me = await deps.db.asLogin("authenticated", claims, async (q) => (await q("SELECT public.fn_rls_staff_business() AS r", [])).rows[0]?.r);
    if (Number(me) !== claims.id_business) throw new OrderError(403, "NO_PERMISSION", "log in again");
  }

  return {
    /** save_push_subscription or remove_push_subscription from a tablet, read strictly, passed on for its staff member. */
    async relay(claims: Claims, name: "save_push_subscription" | "remove_push_subscription", body: Record<string, unknown>) {
      const inputs = name === "save_push_subscription" ? SAVE_INPUTS : REMOVE_INPUTS;
      if (Object.keys(body).some((k) => !inputs.includes(k))) throw new RequestError(404, "PGRST202", "no such inputs");
      // the staff app only: a customer never uses a shop PC
      if (body.p_app !== "staff") throw new OrderError(400, "INVALID_VALUE", "only the staff app turns push on here");
      if (typeof body.p_endpoint !== "string") throw new OrderError(400, "INVALID_VALUE", "the push subscription is incomplete");
      await checked(claims);
      if (name === "remove_push_subscription") {
        return deps.cloud.rpc("remove_push_subscription_server", { p_id_staff: claims.id_staff, p_endpoint: body.p_endpoint });
      }
      // the cloud checks the rest (keys given, lengths, a known language) and answers its own codes
      return deps.cloud.rpc("save_push_subscription_server", { p_id_staff: claims.id_staff, p_endpoint: body.p_endpoint,
        p_p256dh: body.p_p256dh ?? null, p_auth_secret: body.p_auth_secret ?? null, p_language: body.p_language ?? null });
    },
  };
}
export type PushRelay = ReturnType<typeof createPushRelay>;
