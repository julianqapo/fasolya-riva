-- sql_test/attack/00_permission_matrix.sql — every granted function × every kind of login (categories C, D).
-- Each function is called with NULL arguments (valid ones where the function checks inputs before the
-- login) and ALWAYS undone (atk.try), so only the login gate is tested here: a refused login gets its
-- refusal code; an allowed login gets past the gate (any other answer, usually a validation error).
-- The gate of each function is the list below, read from its first line (fn_staff_login(<code>),
-- fn_staff_login(NULL, true), fn_customer_login(), fn_server_login()). A granted function missing from the
-- list fails the first test, so a new function cannot be added without its row here.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE TEMP TABLE gate (fn text PRIMARY KEY, g text NOT NULL, args text) ON COMMIT DROP;
INSERT INTO gate (fn, g) VALUES
  ('open_bill','take_orders'), ('send_order','take_orders'), ('set_line_done','take_orders'), ('set_bill_request','take_orders'), ('move_bill','take_orders'),   -- 0125
  ('create_booking','take_orders'),
  ('update_booking','take_orders'), ('open_booking_bill','take_orders'), ('mark_booking_arrived','take_orders'), ('cancel_booking','take_orders'),
  ('cancel_order_line','cancel_order_line'),
  ('record_payment','take_payment'), ('close_bill','take_payment'), ('list_bill_debts','take_payment'), ('ask_debt','take_payment'), ('remove_debt_request','take_payment'), ('record_debt_payment','take_payment'),
  ('cancel_transaction','cancel_payment'),
  ('set_discount','receive_stock'), ('remove_discount','receive_stock'),   -- NULL bill = the invoice discount (bill: corrections since 0262, file 11)
  ('create_invoice','receive_stock'), ('receive_stock','receive_stock'), ('correct_batch','receive_stock'), ('delete_unused_batch','receive_stock'),
  ('create_supplier','receive_stock'), ('update_supplier','receive_stock'),
  ('record_invoice_payment','pay_suppliers'), ('cancel_invoice_transaction','cancel_supplier_payment'),
  ('record_damage','stock_loss'), ('record_write_off','stock_loss'), ('record_consumption','stock_loss'), ('record_return_to_supplier','stock_loss'),
  ('cancel_movement','stock_loss'),
  ('create_product','manage_menu'), ('update_product','manage_menu'), ('set_product_price','manage_menu'), ('set_product_description','manage_menu'), ('set_product_prep_cost','manage_menu'),
  ('create_menu','manage_menu'), ('update_menu','manage_menu'), ('add_shortcut_order','manage_menu'), ('remove_shortcut_order','manage_menu'),
  ('add_product_image','manage_menu'), ('delete_product_image','manage_menu'), ('mark_product_image_uploaded','manage_menu'),
  ('set_menu_printer','manage_printers'), ('remove_menu_printer','manage_printers'),
  ('set_printer','manage_printers'), ('remove_printer','manage_printers'), ('set_print_cancelled','manage_printers'),
  ('create_place','manage_places'), ('update_place','manage_places'),
  ('create_expenditure_type','expenses'), ('update_expenditure_type','expenses'), ('record_expenditure','expenses'),
  ('cancel_expenditure','cancel_expense'),
  ('record_add_take_money','cash_drawer'), ('cancel_add_take_money','cancel_cash_drawer'),
  ('find_or_create_business_customer','manage_customers'), ('update_business_customer','manage_customers'),
  ('find_or_create_app_business_customer','manage_customers'),
  ('set_staff_permission','grant_permissions'),
  ('set_order_status','online_orders'), ('cancel_online_order','online_orders'), ('approve_online_order_cloud','online_orders'),
  ('write_off_debt','corrections'), ('refund_bill','corrections'), ('return_items','corrections'), ('correct_transaction','corrections'),
  ('list_overpaid_bills','corrections'), ('refund_overpayment','corrections'),
  ('add_currency','owner'), ('update_currency','owner'), ('delete_currency','owner'), ('set_exchange_rate','owner'), ('add_staff','owner'),
  ('update_staff','owner'), ('set_owner_pos_login','owner'), ('set_business_location','owner'), ('set_search_listing','owner'),
  ('get_payment_gateways','owner'), ('set_payment_gateway_enabled','owner'),   -- ONLINE PAYMENT GATEWAY RULE (0295)
  -- OWNER REAUTH RULE (0062, 0313): the owner's email login at any time; the owner's POS login is refused (EMAIL_LOGIN_NEEDED)
  ('approve_local_server','owner_email'), ('disconnect_local_server','owner_email'), ('request_mode_switch','owner_email'), ('request_owner_pos_password','owner_email'), ('go_back_to_cloud','owner_email'),
  ('close_business','owner_email'), ('request_email_change','owner_email'),
  ('payment_gateway_owner','owner_email'),   -- the same, checked by the function itself (0310)
  ('confirm_email_change','email_proof'),   -- any login; only one proven for the request's new email gets past NOT_FOUND
  ('set_my_theme','any_staff'), ('set_my_language','any_staff'), ('read_costs','any_staff'), ('list_stock','any_staff'), ('list_stock_outs','any_staff'), ('list_menu_products','any_staff'), ('list_products_on_sale','any_staff'), ('list_customers','take_payment'), ('list_suppliers','any_staff'), ('read_owed','any_staff'), ('list_expenses','expenses'), ('list_logs','any_staff'), ('list_month_ends','view_reports'), ('report_period_sales','view_reports'), ('list_currencies','any_staff'), ('list_printers','any_staff'), ('list_bookings','any_staff'), ('list_closed_bills','corrections'), ('list_app_orders','online_orders'),   -- or manage_customers or corrections (DEBT CUSTOMER READ RULE)
    -- TABLE READ RULE (0124)
  ('request_local_server','any_staff'), ('reject_local_server','owner'), ('get_local_server_status','owner'),   -- SERVER APPROVAL RULE (0095)
  ('cancel_move_to_cloud','owner'),   -- SYNC BARRIER (0285): takes back the owner's own request, switches nothing off
  ('save_push_subscription','customer'), ('remove_push_subscription','customer'),   -- with p_app = 'customer' (args below)
  ('register_customer','customer'), ('update_my_profile','customer'), ('add_contact','customer'), ('remove_contact','customer'),
  ('add_location','customer'), ('remove_location','customer'), ('join_reservation','customer'), ('leave_table','customer'), ('ask_for_bill','customer'),
  ('checkout_order','customer'), ('cancel_pending_order','customer'), ('restore_cancelled_order','customer'), ('create_gift_wish','customer'), ('list_gift_wishes','customer'),
  ('gift_wish','customer'), ('list_people_here','customer'), ('request_chat','customer'), ('answer_chat','customer'),
  ('send_chat_message','customer'), ('set_chat_key','customer'), ('block_customer','customer'), ('unblock_customer','customer'), ('list_my_blocks','customer'),
  ('delete_customer_account','customer'), ('get_business','public'), ('get_menu','public'), ('get_my_bill','customer'), ('get_my_profile','customer'),
  ('list_my_orders','customer'), ('get_my_seat','customer'), ('list_my_chats','customer'), ('set_my_photo','customer'), ('set_enable_chat','customer'), ('set_my_customer_language','customer'), ('set_my_customer_email','customer'), ('list_my_visits','customer'), ('list_my_debts','customer'), ('answer_debt','customer'),
  ('search_businesses','customer'), ('start_online_payment','customer'), ('my_online_payment','customer'),   -- ONLINE PAYMENT GATEWAY RULE (0296)
  ('start_debt_payment','customer'),   -- 0319: a customer pays a debt online
  ('list_online_payments','server'), ('mark_online_payments_taken','server'),   -- 0300: a hybrid shop PC takes the online payments
  ('list_late_online_payments','corrections'), ('give_back_online_payment','corrections'),   -- 0303: online payments on no bill
  ('list_late_online_payments_server','server'), ('give_back_online_payment_server','server'),
  ('create_invoice_with_stock','receive_stock'), ('receive_stock_lines','receive_stock'), ('set_product_barcode','manage_menu'), ('set_low_stock_limit','receive_stock'),   -- 0323; a new product on a paper needs manage_menu too (104 IL05)
  ('set_invoice_due_date','receive_stock'), ('list_supplier_invoices','receive_stock'),   -- 0322; the list: or view_reports, pay_suppliers, cancel_supplier_payment (FINANCE READ RULE)
  ('list_bill_history','view_reports'), ('list_bill_guests','view_reports'), ('list_bill_guests_server','server'),   -- 0308, 0309: Reservation history
  ('insight_forecast','advanced_reports'), ('insight_waste','advanced_reports'), ('insight_profit','advanced_reports'),   -- 0355: Insights
  ('insight_busy_hours','advanced_reports'), ('insight_suppliers','advanced_reports'), ('insight_shopping_list','advanced_reports'),   -- 0356
  ('list_my_debt_requests','customer'), ('answer_debt_request','customer'), ('add_favourite_business','customer'), ('remove_favourite_business','customer'),
  ('register_business','signup'),
  ('apply_sync_batch','sync'),
  ('push_system_errors','server'), ('set_pending_order_status','server'), ('read_bill_joins','server'), ('read_bill_debts','server'), ('list_bill_debts_server','server'), ('ask_debt_server','server'), ('remove_debt_request_server','server'), ('list_deleted_customers','server'),
  ('switch_step','server'), ('mark_lines_printed_cloud','server'), ('get_sync_position','server'), ('download_rows','server'), ('report_local_server','server'), ('report_server_version','server'),
  ('admin_sign_in','admin'), ('admin_list_admins','admin'), ('admin_add_admin','admin'), ('admin_disable_admin','admin'), ('admin_delete_admin','admin'), ('admin_list_alert_emails','admin'),   -- 0379: no business login is an admin
  ('admin_add_alert_email','admin'), ('admin_remove_alert_email','admin'), ('admin_save_push_subscription','admin'), ('admin_remove_push_subscription','admin'),
  ('admin_add_month','admin'), ('admin_reverse_month','admin'),   -- 0380
  ('admin_list_businesses','admin'), ('admin_business_counts','admin'),   -- 0381
  ('admin_list_shop_pcs','admin'),   -- 0382
  ('admin_list_backups','admin'),   -- 0383
  ('admin_business_detail','admin'), ('admin_list_errors','admin'), ('admin_error_rows','admin'), ('admin_list_actions','admin'),   -- 0384
  ('admin_list_alerts','admin'), ('admin_mark_alerts_seen','admin'),
  ('get_sync_checksum','server'), ('confirm_owner_pos_password','server'), ('list_print_jobs_cloud','server'), ('server_dns_name','server'), ('list_orphan_product_images','server'), ('save_push_subscription_server','server'), ('remove_push_subscription_server','server'), ('list_bill_requests','server'), ('mark_bill_requests_sent','server'), ('list_print_problems','any_staff'),
  ('list_bill_prints_cloud','server'), ('mark_bill_printed_cloud','server'), ('print_bill_again','any_staff'),   -- BILL PRINT RULE (0241)
  ('fn_rls_staff_business','rls'), ('fn_rls_staff_business_with','rls'), ('fn_rls_server_business','rls'),
  ('fn_rls_customer_since','rls'), ('fn_rls_customer_order_current','rls');
-- functions that check their inputs before the login: called with valid inputs
UPDATE gate SET args = $$'https://fcm.googleapis.com/fcm/send/1', 'k', 'a', 'en', 'customer'$$ WHERE fn = 'save_push_subscription';   -- the customer app
-- (the staff app's p_app = 'staff' is tested in 08_bookings_and_deletion.sql, L10)
UPDATE gate SET args = $$NULL, 5000, 'amount', 1$$ WHERE fn = 'set_discount';
UPDATE gate SET args = $$NULL, 5000$$ WHERE fn = 'remove_discount';
UPDATE gate SET args = $$'https://fcm.googleapis.com/fcm/send/2', 'customer'$$ WHERE fn = 'remove_push_subscription';
INSERT INTO public.customer_push_subscription (id_customer, endpoint, p256dh, auth_secret, language)
VALUES (atk.c(1), 'https://fcm.googleapis.com/fcm/send/2', 'k', 'a', 'en');

-- every granted function has a gate row, and every gate row is a granted function
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'public' AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
              AND NOT EXISTS (SELECT 1 FROM gate WHERE fn = p.proname)), NULL, 'C00 every function granted to logins has a gate in this matrix');
SELECT is((SELECT string_agg(fn, ', ') FROM gate WHERE NOT EXISTS (SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'public' AND p.proname = gate.fn)), NULL, 'C00 every gate row is a real function');

-- the logins
CREATE TEMP TABLE who (w text PRIMARY KEY, claims jsonb, perms text[]) ON COMMIT DROP;
INSERT INTO who VALUES
  ('anon',          atk.anon(), NULL),
  ('customer',      atk.cust(atk.c(5)), NULL),
  ('no_claims',     '{"role":"authenticated"}', NULL),
  ('staff_nobody',  atk.staff(901, 5002), '{}'),
  ('staff_waiter',  atk.staff(901, 5001), '{take_orders,cancel_order_line,take_payment}'),
  ('staff_all',     atk.staff(901, 5003), (SELECT array_agg(code) FROM public.access_list)),
  ('owner',         atk.owner(901), NULL),                 -- the owner's POS login (no email, no password time)
  ('owner_email',   atk.owner_email(901, '9 hours'), NULL), -- the owner's email login, its code typed 9 hours ago (0313: any time)
  ('suspended',     atk.staff(901, 5004), NULL),
  ('removed',       atk.staff(901, 5005), NULL),
  ('sync',          atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'), NULL),
  ('server',        atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), NULL),
  ('replaced_sync', atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-00000000dead'), NULL),
  ('forged_kind',   atk.server(901, 'admin', 'bbbbbbbb-0000-4000-8000-000000000901'), NULL);

-- expected answer of each (login, gate): a refusal code, or 'pass' (got past the gate)
CREATE TEMP TABLE result AS
SELECT w.w, g.fn, g.g,
       atk.try(w.claims, format('SELECT public.%I(%s)', g.fn,
         COALESCE(g.args, (SELECT string_agg('NULL::' || format_type(t, NULL), ', ' ORDER BY o)
                             FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace,
                                  unnest(p.proargtypes) WITH ORDINALITY u(t, o)
                            WHERE n.nspname = 'public' AND p.proname = g.fn), ''))) AS got,
       CASE
         -- BUSINESS DIRECTORY RULE (0119): a visitor who is not signed in, or any customer, may look at a business
         WHEN g.g = 'public' THEN CASE WHEN w.w IN ('anon', 'customer', 'owner_email') THEN 'pass' ELSE 'NO_PERMISSION' END
         WHEN w.w = 'anon' THEN '42501'
         WHEN g.g = 'rls' THEN 'pass'
         WHEN g.g = 'admin' THEN 'NO_PERMISSION'   -- ADMIN LOGIN RULE (0379): an admin is an admin_user row, never a business's login
         WHEN g.g = 'email_proof' THEN 'NOT_FOUND'   -- none of these logins read the new inbox (OWNER EMAIL CHANGE RULE)
         WHEN w.w IN ('suspended', 'removed') AND g.g NOT IN ('customer', 'signup', 'sync', 'server') THEN 'STAFF_INACTIVE'
         -- ONE LOGIN TWO APPS RULE (0079): the owner's email login is also a customer; POS staff logins and the shop PC are not
         WHEN g.g = 'customer' THEN CASE WHEN w.w IN ('customer', 'owner_email') THEN 'pass' ELSE 'NO_PERMISSION' END
         WHEN g.g = 'signup' THEN CASE WHEN w.w IN ('customer', 'sync', 'server', 'replaced_sync', 'forged_kind') THEN 'pass' ELSE 'NO_PERMISSION' END
         WHEN g.g = 'sync' THEN CASE w.w WHEN 'sync' THEN 'pass' WHEN 'replaced_sync' THEN 'SERVER_REPLACED' ELSE 'NO_PERMISSION' END
         WHEN g.g = 'server' THEN CASE WHEN w.w IN ('sync', 'server') THEN 'pass' WHEN w.w = 'replaced_sync' THEN 'SERVER_REPLACED' ELSE 'NO_PERMISSION' END
         WHEN g.g = 'owner_email' THEN CASE w.w WHEN 'owner_email' THEN 'pass' WHEN 'owner' THEN 'EMAIL_LOGIN_NEEDED' ELSE 'NO_PERMISSION' END
         WHEN w.w IN ('owner', 'owner_email') THEN 'pass'
         WHEN g.g = 'owner' THEN 'NO_PERMISSION'
         WHEN w.w IN ('staff_nobody', 'staff_waiter', 'staff_all') THEN
           CASE WHEN g.g = 'any_staff' OR g.g = ANY (w.perms) THEN 'pass' ELSE 'NO_PERMISSION' END
         ELSE 'NO_PERMISSION'
       END AS want
  FROM who w CROSS JOIN gate g;

-- one test per (function, login): every granted function × 14 logins
-- anon cannot even resolve the app's type names (42704) or functions (42501): both are refusals
SELECT is(CASE WHEN w = 'anon' AND got = '42704' THEN '42501'
               WHEN want = 'pass' AND got NOT IN ('NO_PERMISSION', '42501', 'STAFF_INACTIVE', 'SERVER_REPLACED', 'REAUTH_NEEDED', 'EMAIL_LOGIN_NEEDED') THEN 'pass' ELSE got END,
          want, format('C01 %s as %s (gate %s)', fn, w, g))
  FROM result ORDER BY fn, w;

-- the gate does not depend on the data: a staff login without the permission is refused even with real ids
SELECT atk.refused(atk.staff(901, 5002), 'SELECT public.send_order(gen_random_uuid(), 5000, ''[{"id_product":5000,"quantity":1}]'')', 'NO_PERMISSION', 'C01 no permission, real ids: refused, nothing saved');
SELECT atk.allowed(atk.staff(901, 5001), 'SELECT public.send_order(gen_random_uuid(), 5000, ''[{"id_product":5000,"quantity":1}]'')', 'C01 allowed: the waiter adds the same line');

-- CLOSED BUSINESS RULE: the same table once more, after 901 closed, with logins issued before: nothing lets its owner, its staff
-- or its shop PC in any more (a new function is in the table above, so it is tried here too). Only the
-- 'rls' helpers answer: nothing. (SYNC_NOT_HYBRID: only a cloud business can be closed, so its sync rows are refused as that.)
UPDATE public.business SET closed_at = now() WHERE id = 901;
CREATE TEMP TABLE closed AS
SELECT w.w, g.fn, g.g, atk.try(w.claims, format('SELECT public.%I(%s)', g.fn,
         COALESCE(g.args, (SELECT string_agg('NULL::' || format_type(t, NULL), ', ' ORDER BY o)
                             FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace,
                                  unnest(p.proargtypes) WITH ORDINALITY u(t, o)
                            WHERE n.nspname = 'public' AND p.proname = g.fn), ''))) AS got
  FROM who w CROSS JOIN gate g
 WHERE w.w IN ('owner', 'owner_email', 'staff_nobody', 'staff_waiter', 'staff_all', 'sync', 'server')
   AND g.g NOT IN ('rls', 'public', 'customer', 'signup', 'email_proof');
SELECT ok(got IN ('BUSINESS_CLOSED', 'NO_PERMISSION', 'STAFF_INACTIVE', 'EMAIL_LOGIN_NEEDED', 'SERVER_REPLACED', 'SYNC_NOT_HYBRID'), format('C13 closed business: %s as %s is refused (got %s)', fn, w, got))
  FROM closed ORDER BY fn, w;

SELECT * FROM finish();
ROLLBACK;
