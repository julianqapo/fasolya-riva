// shop-pc/server/src/tablets/cloud-calls.ts — the few function calls of the staff app this PC does not pass to its own database:
// those that exist only on the cloud, and those it answers itself. Every other call goes to the database as the tablet's
// login, and the database alone decides whether that login may run it (owner, 2026-12-01). Why no list of allowed
// functions any more: it was written by hand and missed four stock-loss buttons, so they failed on every shop PC; the
// database already refuses a login every function not granted to it, e.g. approve_online_order (sql/RULES.md: WHO MAY
// CALL IT), exactly as the cloud does.
/** Functions the staff app calls that exist only on the cloud (sql/INDEX.md: WHERE EACH TABLE EXISTS). Refused here with
 *  CLOUD_ONLY until the server passes them on to the cloud (Build order step 8, the cloud relay).
 *  shortcut: refused, not relayed; the business location, sign-up and closing the business
 *  then fail on the shop PC address until the relay is built. */
export const CLOUD_ONLY_FUNCTIONS: readonly string[] = [
  "approve_local_server", "close_business", "get_local_server_status", "go_back_to_cloud", "reject_local_server", "request_mode_switch", "request_owner_pos_password",
  "register_business", "set_business_location",
];

/** Functions of the cloud that this PC answers itself, doing their hybrid steps: approving or rejecting an app order
 *  (orders.ts; sql/RULES.md, Approval order), and "the photo's file arrived" (photos.ts: the file is on this PC, the cloud
 *  gets it later; IMAGE SYNC RULE), a tablet's push sign-up (push.ts: this PC checks the login, the cloud does not know
 *  it, 0184), and a tablet's debt requests (debts.ts, 0236: the requests are the cloud's). Why not passed on as they came: in hybrid the bill and the photo are on this PC, the cloud's copy of a hybrid
 *  business is read-only (SYNC LOCK GUARD), and the tablet's login is this PC's own. */
export const RELAYED_FUNCTIONS: readonly string[] = ["approve_online_order_cloud", "ask_debt", "list_bill_debts", "mark_product_image_uploaded",
  "remove_debt_request", "remove_push_subscription", "save_push_subscription"];
