-- sql_test/attack/04_direct_writes_and_functions.sql — categories D (anonymous), E (skipping the functions),
-- P (function safety), L05 (ON DELETE rules). Generated from the catalog, so a new table or function is
-- covered without editing this file (RPC ONLY RULE, WRITE-FLOW RULE, SOFT-DELETE RULE).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- D01, P02: no function runs for PUBLIC or anon; logins only on the granted list (00_permission_matrix). The one
-- exception (BUSINESS DIRECTORY RULE, 0119): a visitor who is not signed in may look at a business by its link, and see
-- its menu's photos (fn_menu_photo, the storage read policy's check, 0190), and read the links of the businesses whose
-- owners listed them for search engines (list_search_listings, the sitemap: SEARCH LISTING RULE, 0290).
SELECT is(has_function_privilege('anon', p.oid, 'EXECUTE'), p.proname IN ('get_business', 'get_menu', 'fn_menu_photo', 'list_search_listings'),
          'D01 anon calls ' || p.proname || ' only if it is get_business, get_menu, fn_menu_photo or list_search_listings')
  FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace ORDER BY p.proname;
SELECT is((SELECT count(*) FROM pg_proc p, aclexplode(COALESCE(p.proacl, acldefault('f', p.proowner))) a
            WHERE p.pronamespace = 'public'::regnamespace AND a.grantee = 0 AND a.privilege_type = 'EXECUTE'), 0::bigint,
  'P02 no function in public is executable by PUBLIC');

-- D02, E01: no login (anon, authenticated) may INSERT / UPDATE / DELETE / TRUNCATE any table, or use a sequence
SELECT is(has_table_privilege(r, c.oid, 'INSERT') OR has_table_privilege(r, c.oid, 'UPDATE') OR has_table_privilege(r, c.oid, 'DELETE')
       OR has_table_privilege(r, c.oid, 'TRUNCATE') OR has_table_privilege(r, c.oid, 'REFERENCES') OR has_table_privilege(r, c.oid, 'TRIGGER'),
          false, 'E01 ' || r || ' cannot write ' || c.relname)
  FROM pg_class c, unnest(ARRAY['anon', 'authenticated']) r
 WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p', 'v', 'm') ORDER BY c.relname, r;
SELECT is(has_table_privilege('anon', c.oid, 'SELECT'), false, 'D02 anon cannot read ' || c.relname)
  FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p', 'v', 'm') ORDER BY c.relname;
SELECT is(has_sequence_privilege(r, c.oid, 'USAGE') OR has_sequence_privilege(r, c.oid, 'UPDATE'), false, 'E01 ' || r || ' cannot use sequence ' || c.relname)
  FROM pg_class c, unnest(ARRAY['anon', 'authenticated']) r WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'S' ORDER BY c.relname, r;
-- and in practice (E02): the protected columns, written straight from a login
SELECT is(atk.run(atk.owner(901), x), '42501', 'E02 the owner writes the table directly: ' || x) FROM unnest(ARRAY[
  'UPDATE public.product_price SET price = 0 WHERE id_business = 901',
  'UPDATE public.reservation SET paid = total WHERE id_business = 901',
  'UPDATE public.reservation_order SET price_sell = 0 WHERE id_business = 901',
  'UPDATE public.product_finish SET item_left = 999 WHERE id_business = 901',
  'UPDATE public.business_summary SET balance = 10000000 WHERE id_business = 901',
  'DELETE FROM public.reservation_transaction WHERE id_business = 901',
  $$INSERT INTO public.reservation_transaction (id_business, id_reservation, id_currency, exchange_rate, type, payment_method, amount, amount_in_base_currency) VALUES (901, 5000, 5000, 1, 'payment', 'cash', 1, 1)$$,
  'TRUNCATE public.log']) x;

-- D03: anon sees no table through GraphQL either (it has no SELECT: D02); the schema itself
SELECT is(has_schema_privilege('anon', 'public', 'CREATE') OR has_schema_privilege('authenticated', 'public', 'CREATE'), false,
  'P03 no login can create objects in public (no look-alike tables or functions)');
SELECT is((SELECT count(*) FROM pg_namespace n WHERE n.nspname NOT LIKE 'pg\_%' AND n.nspname <> 'information_schema'
            AND (has_schema_privilege('authenticated', n.oid, 'CREATE') OR has_schema_privilege('anon', n.oid, 'CREATE'))), 0::bigint,
  'P03 no login can create objects in any schema');

-- E03: a login turns on the session flags the functions use, then acts; no rule may be skipped
SELECT is(atk.run(atk.owner(901), 'SET LOCAL session_replication_role = replica'), '42501', 'E03 a login cannot turn triggers off');

-- E04: the functions' owner may hard-delete only the tables on the SOFT-DELETE RULE's list
SELECT is(has_table_privilege('fasolya_api', c.oid, 'DELETE'),
          c.relname = ANY (ARRAY['currency', 'customer_block', 'customer_chat', 'customer_chat_message', 'customer_contact', 'customer_location',
            'customer_favourite_business', 'customer_push_subscription', 'invoice_discount', 'login_attempt', 'menu_printer', 'passkey_signup', 'printer', 'product_finish', 'product_img', 'request_key',
            'reservation_discount', 'shortcut_order', 'staff_push_subscription', 'sync_queue', 'admin_push_subscription']),
          'E04 fasolya_api DELETE on ' || c.relname || ' only if it is on the may-be-hard-deleted list')
  FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' ORDER BY c.relname;
SELECT is(has_table_privilege('fasolya_api', c.oid, 'TRUNCATE'), false, 'E04 fasolya_api cannot TRUNCATE ' || c.relname)
  FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' ORDER BY c.relname;

-- P01: every function in public pins its search_path to '' (no hijack through a look-alike object)
SELECT ok(EXISTS (SELECT 1 FROM unnest(COALESCE(p.proconfig, '{}')) cfg WHERE cfg IN ('search_path=""', 'search_path=')),
          'P01 ' || p.proname || ' has SET search_path = ''''')
  FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.prolang IN (SELECT oid FROM pg_language WHERE lanname IN ('plpgsql', 'sql')) AND p.prokind = 'f'
   AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = p.oid AND d.deptype = 'e')
 ORDER BY p.proname;

-- P04: who owns what. No function is owned by a superuser or a login role; apply_sync_batch alone is fasolya_sync_apply's
SELECT ok(pg_get_userbyid(p.proowner) = CASE WHEN p.proname = 'apply_sync_batch' THEN 'fasolya_sync_apply' ELSE 'fasolya_api' END,
          'P04 ' || p.proname || ' is owned by ' || pg_get_userbyid(p.proowner))
  FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace AND p.prokind = 'f'
   AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = p.oid AND d.deptype = 'e') ORDER BY p.proname;
SELECT is((SELECT rolsuper OR rolcreaterole OR rolcreatedb OR rolcanlogin FROM pg_roles WHERE rolname = r), false,
  'P04 ' || r || ' is not a superuser and cannot log in or create roles') FROM unnest(ARRAY['fasolya_api', 'fasolya_sync_apply']) r;
SELECT is((SELECT count(*) FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
            AND pg_get_userbyid(c.relowner) IN ('fasolya_api', 'fasolya_sync_apply', 'authenticated', 'anon')), 0::bigint,
  'P04 no table is owned by the function roles or a login (an owner skips RLS and has every right)');

-- every table has RLS on (no table readable without a policy)
SELECT ok(c.relrowsecurity, 'RLS is on for ' || c.relname) FROM pg_class c WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r' ORDER BY c.relname;

-- L05: no foreign key deletes or empties children (CASCADE / SET NULL / SET DEFAULT), except the four sql/RULES.md names
SELECT is(array_agg(conrelid::regclass::text || ' -> ' || confrelid::regclass::text ORDER BY conrelid::regclass::text),
          ARRAY['business_summary -> currency', 'business_supplier_summary -> currency', 'business_sync -> business',
                'customer_chat_message -> customer_chat'],
          'L05 only the documented ON DELETE CASCADE keys exist')
  FROM pg_constraint WHERE contype = 'f' AND confdeltype IN ('c', 'n', 'd') AND connamespace = 'public'::regnamespace;

-- P10 GUARD (owner, 2026-11-22): every action leaves a record. Every function a login can call that may write must call
-- fn_log itself, or be on this list with its reason, so a NEW function cannot be added without a Log row or a decision.
--   through another function that logs: approve_online_order_cloud (approve_online_order), set_owner_pos_login
--     (update_staff), record_damage / record_write_off / record_return_to_supplier / record_consumption (fn_record_movement)
--   customer functions (RPC ONLY RULE exception: they write only cloud-only tables, which keep their own record):
--     add_contact, add_location, answer_chat, answer_debt, answer_debt_request, block_customer, cancel_pending_order, restore_cancelled_order, checkout_order, create_gift_wish,
--     delete_customer_account, gift_wish, join_reservation, leave_table, ask_for_bill, register_customer, remove_contact,
--     remove_location, request_chat, send_chat_message, set_chat_key, unblock_customer, update_my_profile, set_my_customer_language, set_my_customer_email, add_favourite_business,
--     remove_favourite_business
--   reads only: get_business, get_menu, search_businesses, get_my_bill, list_gift_wishes, list_my_blocks, list_my_debts, list_my_orders, list_people_here,
--     list_bill_debts, list_bill_debts_server, list_my_debt_requests, read_bill_debts,
--     list_deleted_customers, read_bill_joins, get_sync_position, read_costs, list_stock, list_stock_outs, list_menu_products, list_products_on_sale, list_customers, list_suppliers, read_owed, list_expenses, list_logs, list_month_ends, report_period_sales, list_currencies, list_printers, list_bookings, list_closed_bills, list_overpaid_bills, list_app_orders, get_local_server_status, download_rows, get_sync_checksum,
--     list_print_jobs_cloud, list_print_problems, list_orphan_product_images, list_bill_requests, list_bill_prints_cloud
--   local server steps (the owner's request is recorded, 0048): apply_sync_batch (saves pushed rows as they are),
--     report_local_server (the shop PC's own progress and queue, not anyone's change), report_server_version (the version
--     it runs, 0377), server_dns_name (its own count of DNS calls, 0399), switch_step,
--     confirm_owner_pos_password and request_owner_pos_password (the shop PC writes the Log row when it applies the password,
--     OWNER PASSWORD FROM THE CLOUD RULE; the cloud Log of a hybrid business is read only), set_pending_order_status, mark_lines_printed_cloud, push_system_errors,
--     mark_bill_printed_cloud (a paper came out, no person's change: BILL PRINT RULE, 0241)
--   Fasolya's admin app (0379), which belongs to no business, so it has no business Log: each change keeps its admin_action
--     row instead (ADMIN TABLE RULE point 4): admin_add_admin, admin_disable_admin, admin_delete_admin (0391), admin_add_alert_email,
--     admin_remove_alert_email, admin_add_month, admin_reverse_month (0380); signing in (admin_sign_in links the login) and an admin's device (admin_save_push_subscription,
--     admin_remove_push_subscription) are not changes; admin_list_admins, admin_list_alert_emails, admin_list_businesses and admin_business_counts (0381), admin_list_shop_pcs (0382), admin_list_backups (0383), admin_business_detail, admin_list_errors, admin_error_rows,
--     admin_list_actions and admin_list_alerts (0384) only read; admin_mark_alerts_seen (0384) only notes an alert was opened (ADMIN LOGIN RULE point 8)
--   device and upload state, not a person's change: save_push_subscription, remove_push_subscription,
--     save_push_subscription_server, remove_push_subscription_server (a hybrid tablet's, passed on by its shop PC, 0184),
--   a hybrid shop PC's debt requests (0236): ask_debt_server, remove_debt_request_server (the cloud Log of a hybrid business is
--     read only; the request row keeps who asked, id_staff, and when)
--     mark_bill_requests_sent (the shop PC's note of the asks it took; the customer's ask writes none: ask_for_bill),
--     mark_product_image_uploaded (add_product_image logs the photo)
--   sign-up: register_business (the business row and its created_at are the record; no staff exists before it)
--   cloud-only owner settings that also run for hybrid businesses, whose cloud Log is read-only (SYNC LOCK GUARD): set_business_location,
--     set_search_listing (business_search_listing keeps who set it, id_staff, and when, updated_at),
--     set_payment_gateway_enabled (business_payment_gateway keeps who set it and when: ONLINE PAYMENT GATEWAY RULE)
--   reads only, for the owner's Online payments card and the payment-gateway cloud function's owner check (0295):
--     get_payment_gateways, payment_gateway_owner
--   a customer's own try to pay online, which keeps itself (customer_online_payment, 0296): start_online_payment, and of a debt
--     start_debt_payment (0319); and its read:
--     my_online_payment
--   a hybrid shop PC taking the online payments customers paid on the cloud (0300): list_online_payments (a read), and
--     mark_online_payments_taken (the shop PC's note of what it took; the payment row it made on its bill is the record)
--   online payments on no bill (0303): list_late_online_payments, list_late_online_payments_server (reads), and
--     give_back_online_payment_server (a hybrid shop PC's mark; the cloud Log of a hybrid business is read only, so the shop
--     PC writes the Log row, and the drawer's take-out, on its own database: record_online_payment_given_back)
--   Reservation history (0308, 0309), reads only: list_bill_history, list_bill_guests, list_bill_guests_server
--   a supplier's page (0322), a read only: list_supplier_invoices
--   Insights (0355, 0356), reads only: insight_forecast, insight_waste, insight_profit, insight_busy_hours, insight_suppliers,
--     insight_shopping_list
--   a paper's lines on an open invoice (0323): receive_stock_lines, whose every batch, new product and barcode is logged by
--     fn_receive_lines (the second check below)
--   the owner taking back their own move back to the cloud, only ever for a hybrid business, whose cloud Log is read only, and
--     changing no row of the business (SYNC BARRIER, 0285): cancel_move_to_cloud
--     (business_location keeps who set it, id_staff, and when, updated_at)
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND p.provolatile = 'v'
              AND has_function_privilege('authenticated', p.oid, 'EXECUTE') AND p.prosrc !~ 'fn_log\('
              AND p.proname <> ALL (ARRAY['approve_online_order_cloud', 'set_owner_pos_login', 'record_damage', 'record_write_off',
                'record_return_to_supplier', 'record_consumption', 'add_contact', 'add_location', 'answer_chat', 'answer_debt', 'answer_debt_request', 'block_customer',
                'list_bill_debts', 'list_bill_debts_server', 'list_my_debt_requests', 'read_bill_debts', 'ask_debt_server', 'remove_debt_request_server',
                'cancel_pending_order', 'restore_cancelled_order', 'checkout_order', 'create_gift_wish', 'delete_customer_account', 'gift_wish', 'join_reservation',
                'leave_table', 'ask_for_bill', 'register_customer', 'remove_contact', 'remove_location', 'request_chat', 'send_chat_message', 'set_chat_key',
                'unblock_customer', 'update_my_profile', 'set_my_photo', 'set_enable_chat', 'set_my_customer_language', 'set_my_customer_email', 'add_favourite_business', 'remove_favourite_business', 'get_business', 'get_menu', 'get_my_bill', 'list_gift_wishes', 'list_my_blocks',
                'list_my_debts', 'list_my_orders', 'get_my_seat', 'list_my_visits', 'list_my_chats', 'list_people_here', 'list_deleted_customers', 'read_bill_joins', 'get_sync_position', 'read_costs', 'list_stock', 'list_stock_outs', 'list_menu_products', 'list_products_on_sale', 'list_customers', 'list_suppliers', 'read_owed', 'list_expenses', 'list_logs', 'list_month_ends', 'report_period_sales', 'list_currencies', 'list_printers', 'list_bookings', 'list_closed_bills', 'list_overpaid_bills', 'list_app_orders', 'get_local_server_status', 'download_rows', 'get_sync_checksum', 'list_print_jobs_cloud', 'list_bill_prints_cloud', 'list_print_problems', 'server_dns_name', 'list_orphan_product_images', 'list_bill_requests', 'apply_sync_batch', 'switch_step',
                'set_pending_order_status', 'mark_lines_printed_cloud', 'mark_bill_printed_cloud', 'push_system_errors', 'report_local_server', 'report_server_version', 'admin_sign_in', 'admin_list_admins', 'admin_add_admin', 'admin_disable_admin', 'admin_delete_admin', 'admin_list_alert_emails', 'admin_add_alert_email', 'admin_remove_alert_email', 'admin_save_push_subscription', 'admin_remove_push_subscription', 'admin_add_month', 'admin_reverse_month', 'admin_list_businesses', 'admin_business_counts', 'admin_list_shop_pcs', 'admin_list_backups', 'admin_business_detail', 'admin_list_errors', 'admin_error_rows', 'admin_list_actions', 'admin_list_alerts', 'admin_mark_alerts_seen', 'confirm_owner_pos_password', 'request_owner_pos_password', 'save_push_subscription',
                'remove_push_subscription', 'save_push_subscription_server', 'remove_push_subscription_server', 'mark_bill_requests_sent', 'mark_product_image_uploaded', 'register_business', 'set_business_location', 'set_search_listing', 'cancel_move_to_cloud',
                'set_payment_gateway_enabled', 'get_payment_gateways', 'payment_gateway_owner', 'start_online_payment', 'start_debt_payment', 'my_online_payment',
                'list_online_payments', 'mark_online_payments_taken', 'list_late_online_payments', 'list_late_online_payments_server',
                'list_bill_history', 'list_bill_guests', 'list_bill_guests_server', 'list_supplier_invoices', 'receive_stock_lines',
                'insight_forecast', 'insight_waste', 'insight_profit', 'insight_busy_hours', 'insight_suppliers', 'insight_shopping_list',
                'give_back_online_payment_server'])),
          NULL, 'P10 every login function that writes calls fn_log or is listed with its reason (add a Log row, or list it here)');
SELECT is((SELECT string_agg(proname, ', ' ORDER BY proname) FROM pg_proc WHERE pronamespace = 'public'::regnamespace
            AND proname IN ('approve_online_order', 'update_staff', 'fn_record_movement', 'fn_receive_lines') AND prosrc !~ 'fn_log\('),
          NULL, 'P10 the functions the list relies on still write their Log row');

-- P11 GUARD (0060): the roles that own the functions can read the login on this server. On Supabase only membership of
-- authenticated gives them the auth schema; without it every staff, customer and sync function fails ("permission denied
-- for schema auth"), on the dev project too.
SELECT ok(has_schema_privilege(r, 'auth', 'USAGE') AND has_function_privilege(r, 'auth.jwt()', 'EXECUTE')
          AND has_function_privilege(r, 'auth.uid()', 'EXECUTE'), 'P11 GUARD ' || r || ' can read the login (auth.jwt, auth.uid)')
  FROM unnest(ARRAY['fasolya_api', 'fasolya_sync_apply']) r;
SELECT is((SELECT count(*) FROM pg_roles r WHERE r.rolname IN ('fasolya_api', 'fasolya_sync_apply') AND r.rolcanlogin), 0::bigint,
  'P11 GUARD the function-owner roles still cannot log in');

-- P12 GUARD (0077, RLS SPEED RULE): every policy reads the login once per query: each auth.uid() / auth.jwt() in a policy
-- is inside a (SELECT ...), never bare, so it is not run again for every row
SELECT is((SELECT string_agg(tablename || '.' || policyname, ', ' ORDER BY tablename, policyname) FROM pg_policies
            WHERE schemaname = 'public'
              AND regexp_count(COALESCE(qual, '') || ' ' || COALESCE(with_check, ''), 'auth\.(uid|jwt)\(\)')
                > regexp_count(COALESCE(qual, '') || ' ' || COALESCE(with_check, ''), 'SELECT auth\.(uid|jwt)\(\)')), NULL,
  'P12 GUARD no policy calls auth.uid() or auth.jwt() once per row');

SELECT * FROM finish();
ROLLBACK;
