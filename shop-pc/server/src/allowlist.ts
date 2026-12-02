// shop-pc/server/src/allowlist.ts — the RPC allow-list (CLAUDE.md section 2, Local server jobs and Known risks): the only
// database functions a tablet may call through this PC. It is exactly the functions the staff app calls that exist on the
// local database (allowlist.test.ts checks both against the app's code and the database). Never on it: functions the
// server calls itself with values it read from the cloud, e.g. approve_online_order (sql/RULES.md: WHO MAY CALL IT).
export const ALLOWED_FUNCTIONS: readonly string[] = [
  "add_currency", "add_product_image", "add_shortcut_order", "add_staff", "cancel_add_take_money", "cancel_booking",
  "cancel_expenditure", "cancel_invoice_transaction", "cancel_movement", "cancel_online_order", "cancel_order_line",
  "cancel_transaction", "close_bill", "correct_batch", "correct_transaction", "create_booking", "create_expenditure_type",
  "create_invoice", "create_menu", "create_place", "create_product", "create_supplier", "delete_currency",
  "delete_product_image", "delete_unused_batch", "find_or_create_business_customer", "list_app_orders", "list_bookings",
  "list_closed_bills", "list_currencies", "list_customers", "list_expenses", "list_logs", "list_menu_products", "list_print_problems", "list_unsent_changes",
  "list_month_ends", "list_printers", "list_stock", "list_suppliers", "mark_booking_arrived", "move_bill", "open_bill", "open_booking_bill", "read_costs",
  "receive_stock", "record_add_take_money", "record_debt_payment", "record_expenditure", "record_invoice_payment",
  "record_payment", "refund_bill", "remove_discount", "remove_menu_printer", "remove_shortcut_order", "return_items",
  "send_order", "set_bill_request", "set_discount", "set_exchange_rate", "set_line_done", "set_menu_printer",
  "set_order_status", "set_owner_pos_login", "set_product_description", "set_product_prep_cost", "set_product_price",
  "set_staff_permission", "update_booking", "update_business_customer", "update_currency", "update_expenditure_type",
  "update_menu", "update_place", "update_product", "update_staff", "update_supplier", "write_off_debt",
];

/** Functions the staff app calls that exist only on the cloud (sql/INDEX.md: WHERE EACH TABLE EXISTS). Refused here with
 *  CLOUD_ONLY until the server passes them on to the cloud (Build order step 8, the cloud relay).
 *  shortcut: refused, not relayed; the business location, sign-up and closing the business
 *  then fail on the shop PC address until the relay is built. */
export const CLOUD_ONLY_FUNCTIONS: readonly string[] = [
  "approve_local_server", "close_business", "get_local_server_status", "reject_local_server", "request_mode_switch", "request_owner_pos_password",
  "register_business", "set_business_location",
];

/** Functions of the cloud that this PC answers itself, doing their hybrid steps: approving or rejecting an app order
 *  (orders.ts; sql/RULES.md, Approval order), and "the photo's file arrived" (photos.ts: the file is on this PC, the cloud
 *  gets it later; IMAGE SYNC RULE), and a tablet's push sign-up (push.ts: this PC checks the login, the cloud does not know
 *  it, 0184). Why not passed on as they came: in hybrid the bill and the photo are on this PC, the cloud's copy of a hybrid
 *  business is read-only (SYNC LOCK GUARD), and the tablet's login is this PC's own. */
export const RELAYED_FUNCTIONS: readonly string[] = ["approve_online_order_cloud", "mark_product_image_uploaded", "remove_push_subscription",
  "save_push_subscription"];
