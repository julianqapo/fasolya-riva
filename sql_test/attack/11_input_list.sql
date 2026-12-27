-- sql_test/attack/11_input_list.sql — F06 GUARD (ATTACK TEST RULE, MINIMUM INPUT RULE, category F).
-- The ONE list of every input of every function a login can call, each with its kind. The test reads the real
-- database catalog, so a new function, a new input or a renamed input fails here until it is written below
-- with a kind; a name scan alone (F01, 05_input_abuse.sql) misses a price sent under a name it does not expect.
-- Kinds (sql/RULES.md, MINIMUM INPUT RULE):
--   row       which row the user picked (an id, a slug, an order group)
--   count     how many
--   money     the money handed over, given back, refunded or written off (checked against the bill / debt)
--   currency  the currency of that money
--   method    the payment or refund method
--   choice    the user's choice (a status, a flag, a type, a booking time, a theme, a seat number)
--   text      free text the user types (a note, a name, a phone, a password)
--   json      a list from the user; only the keys listed next to it may be read from it, by the function itself
--             (F06g) and by every inner function it hands the list to (F06h)
--   key       the request key of one tap (REQUEST KEY RULE)
--   device    what the device itself knows (its push address and keys)
--   server    supplied by the business's own server, never by the app (only fn_server_login / sync functions)
--   price_setting  a price, cost or rate: only in the three functions whose whole job is to set it
--   supplier_cost  the supplier's price: only receive_stock and correct_batch (the rule's two named cases)
-- An input whose name speaks of a price, cost, rate, total, balance or saved stock is refused unless it is one
-- of the last two kinds, so it cannot slip in as a "choice".
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE TEMP TABLE input_list (fn text PRIMARY KEY, inputs text NOT NULL, json_keys text[]) ON COMMIT DROP;
INSERT INTO input_list (fn, inputs, json_keys) VALUES
  ('add_contact', 'p_phone_number:text', NULL),
  ('add_currency', 'p_code:text p_symbol:text', NULL),
  ('set_business_location', 'p_id_city:row p_street:text p_unit_number:text p_directions:text p_latitude:device p_longitude:device', NULL),   -- the point is what the owner's device knows
  ('set_search_listing', 'p_is_listed:choice', NULL),
  ('payment_gateway_owner', 'p_provider:choice', NULL),   -- ONLINE PAYMENT GATEWAY RULE (0295)
  ('get_payment_gateways', '', NULL),
  ('start_online_payment', 'p_request_key:key p_id_business:row p_choice:choice p_amount:money p_provider:choice', NULL),   -- 0296: the amount only for "custom", checked against the bill
  ('my_online_payment', 'p_id_business:row p_id:row', NULL),
  ('start_debt_payment', 'p_request_key:key p_id_business:row p_id_debt:row p_amount:money p_provider:choice', NULL),   -- 0319: none: all still owed; checked against the debt
  ('set_payment_gateway_enabled', 'p_provider:choice p_is_enabled:choice', NULL),
  ('list_search_listings', '', NULL),   -- a visitor's read for the sitemap: no input at all
  ('search_businesses', 'p_text:text p_type:choice p_id_city:row p_latitude:device p_longitude:device p_offset:count', NULL),   -- the phone's point, for this search only
  ('add_favourite_business', 'p_id_business:row', NULL),
  ('remove_favourite_business', 'p_id_business:row', NULL),
  ('add_location', 'p_id_city:row p_street:text p_unit_number:text', NULL),
  ('add_product_image', 'p_id_product:row p_is_main:choice', NULL),
  ('add_shortcut_order', 'p_shortcut:text', NULL),
  ('add_staff', 'p_username:text p_password:text p_theme_id:choice', NULL),   -- p_theme_id: not saved since 0196, kept for older apps
  ('answer_chat', 'p_id_business:row p_id_customer_chat:row p_accept:choice', NULL),
  ('apply_sync_batch', 'p_rows:server', NULL),
  ('answer_debt', 'p_id_business:row p_id_debt_confirmation:row p_confirm:choice', NULL),
  ('answer_debt_request', 'p_id_business:row p_id_debt_request:row p_confirm:choice p_id_customer_contact:row', NULL),
  ('ask_debt', 'p_id_join_table:row p_amount:money', NULL),
  ('ask_debt_server', 'p_id_staff:server p_id_join_table:row p_amount:money', NULL),
  ('list_bill_debts', 'p_id_reservation:row', NULL),
  ('list_bill_debts_server', 'p_id_reservation:row', NULL),
  ('list_my_debt_requests', '', NULL),
  ('read_bill_debts', 'p_id_reservation:row', NULL),
  ('remove_debt_request', 'p_id_debt_request:row', NULL),
  ('remove_debt_request_server', 'p_id_debt_request:row', NULL),
  ('approve_local_server', 'p_id_local_server:row', NULL),
  ('disconnect_local_server', '', NULL),
  ('get_local_server_status', '', NULL),
  ('reject_local_server', '', NULL),
  ('cancel_move_to_cloud', '', NULL),   -- 0285: the owner's own request, from the login
  ('request_local_server', 'p_secret:device', NULL),   -- made by the PC from its own key (SHOP PC SECRET RULE); no login knows it
  ('approve_online_order_cloud', 'p_order_group:row p_rejected:json', '{id,reason}'),
  ('block_customer', 'p_id_business:row p_id_join_table:row p_id_customer_chat:row', NULL),
  ('cancel_add_take_money', 'p_id:row p_note:text p_request_key:key', NULL),
  ('cancel_booking', 'p_id_booking:row p_status:choice p_note:text', NULL),
  ('cancel_expenditure', 'p_id:row p_note:text p_request_key:key', NULL),
  ('cancel_invoice_transaction', 'p_id_invoice_transaction:row p_note:text p_request_key:key', NULL),
  ('cancel_movement', 'p_id_product_finish_movement:row p_note:text p_request_key:key', NULL),
  ('cancel_online_order', 'p_id_customer_order_tracking:row p_reason:text p_is_wasted:choice p_request_key:key', NULL),
  ('cancel_order_line', 'p_id_reservation_order:row p_is_wasted:choice p_request_key:key', NULL),
  ('cancel_pending_order', 'p_id_business:row p_order_group:row', NULL),
  ('restore_cancelled_order', 'p_id_business:row p_order_group:row', NULL),
  ('cancel_transaction', 'p_id_transaction:row p_note:text p_request_key:key', NULL),
  ('checkout_order', 'p_request_key:key p_id_business:row p_lines:json p_order_type:choice p_id_contact:row p_id_customer_location:row', '{id_product,quantity,note}'),
  ('close_bill', 'p_request_key:key p_id_reservation:row p_settle_way:choice p_amount:money p_id_currency:currency p_payment_method:method p_change_amount:money p_change_id_currency:currency p_tip_amount:money p_keep_change:choice p_id_business_customer:row p_refund_method:method p_note:text p_debt_amount:money p_write_off_amount:money p_id_debt_request:row p_name:text p_debts:json p_refund_id_currency:currency p_pay_for:money', '{amount,id_business_customer,id_debt_request,name}'),   -- p_debts: SEVERAL ON THE TAB RULE (0253)
  ('close_business', '', NULL),
  ('confirm_email_change', 'p_id_request:row', NULL),
  ('correct_batch', 'p_id_product_finish:row p_quantity:count p_total_cost:supplier_cost p_note:text', NULL),
  ('correct_transaction', 'p_request_key:key p_id_transaction:row p_payment_method:method p_id_business_customer:row p_id_currency:currency p_amount:money p_settle_way:choice p_note:text p_debts:json p_revalue:choice p_refund_id_currency:currency', '{id_business_customer,amount}'),
  ('create_booking', 'p_request_key:key p_id_place:row p_booked_for:choice p_people_count:count p_booker_name:text p_booker_phone:text p_departure_at:choice p_note:text', NULL),
  ('create_expenditure_type', 'p_request_key:key p_name:text', NULL),
  ('create_gift_wish', 'p_id_business:row p_id_product:row', NULL),
  ('create_invoice', 'p_request_key:key p_id_supplier:row p_id_currency:currency p_due_date:choice', NULL),   -- the day on the supplier's paper (0322)
  ('create_invoice_with_stock', 'p_request_key:key p_id_supplier:row p_id_currency:currency p_due_date:choice p_lines:json',
    ARRAY['id_product', 'name', 'en', 'ar', 'syr', 'ku', 'id_menu', 'unit', 'quantity', 'total', 'expiry', 'barcode']),   -- the paper's lines (0323): "total" is the supplier's price, the rule's third named case; en, ar, syr, ku are the new product's name, read to find the same new product on two lines (0374)
  ('set_invoice_due_date', 'p_id_invoice:row p_due_date:choice', NULL),   -- 0322
  ('list_supplier_invoices', 'p_id_supplier:row p_status:choice p_sort:choice p_descending:choice p_offset:count', NULL),   -- TABLE READ RULE (0322)
  ('create_menu', 'p_request_key:key p_name:text', NULL),
  ('create_place', 'p_request_key:key p_number:choice p_characters:text', NULL),
  ('create_product', 'p_request_key:key p_id_menu:row p_name:text p_unit:choice', NULL),   -- p_is_prepared removed by the owner (0357)
  ('create_supplier', 'p_request_key:key p_name:text p_email:text', NULL),
  ('delete_currency', 'p_id_currency:row', NULL),
  ('delete_customer_account', '', NULL),
  ('delete_product_image', 'p_id_product_img:row', NULL),
  ('delete_unused_batch', 'p_id_product_finish:row', NULL),
  ('find_or_create_app_business_customer', 'p_id_join_table:row p_name:text', NULL),
  ('find_or_create_business_customer', 'p_name:text p_phone_number:text', NULL),
  ('fn_menu_photo', 'p_name:row', NULL),   -- the photo file a storage read policy checks; answers only true / false (0190)
  ('fn_rls_customer_order_current', 'p_id_business:row p_id_reservation:row', NULL),   -- the row a read policy checks; answers only true / false (0082)
  ('fn_rls_customer_since', '', NULL),
  ('fn_rls_server_business', '', NULL),
  ('fn_rls_staff_business', '', NULL),
  ('fn_rls_staff_business_with', 'p_codes:choice', NULL),   -- the permissions a read policy asks for; it answers only for the login's own
  ('get_business', 'p_organization_slug:row', NULL),
  ('get_menu', 'p_id_business:row', NULL),
  ('get_my_bill', 'p_id_business:row', NULL),
  ('get_my_profile', '', NULL),
  ('get_sync_position', '', NULL),
  ('list_print_jobs_cloud', '', NULL),   -- printing in cloud mode (0178)
  ('list_bill_prints_cloud', '', NULL),   -- the bills printer in cloud mode (0241)
  ('server_dns_name', '', NULL),   -- the shop PC's DNS name (0179)
  ('list_orphan_product_images', '', NULL),   -- photo files left in the cloud after a delete on the shop PC (0181)
  ('save_push_subscription_server', 'p_id_staff:server p_endpoint:device p_p256dh:device p_auth_secret:device p_language:choice', NULL),   -- a hybrid tablet's push, passed on by its shop PC (0184)
  ('remove_push_subscription_server', 'p_id_staff:server p_endpoint:device', NULL),
  ('list_bill_requests', '', NULL),   -- a customer's "Ask for the bill", taken by the hybrid shop PC (0184)
  ('mark_bill_requests_sent', 'p_items:server', NULL),
  ('list_online_payments', '', NULL),   -- the online payments a hybrid shop PC takes (0300)
  ('mark_online_payments_taken', 'p_items:server', NULL),
  ('list_late_online_payments', '', NULL),   -- Corrections' online payments on no bill (0303)
  ('list_late_online_payments_server', '', NULL),
  ('list_overpaid_bills', '', NULL),   -- Reservations with unreturned overpayments on reservation_transaction (0424)
  ('refund_overpayment', 'p_request_key:key p_id_reservation:row p_amount:money p_refund_way:choice p_note:text p_refund_id_currency:currency', NULL),
  ('list_bill_history', 'p_from:choice p_to:choice p_status:choice p_amount_from:choice p_amount_to:choice p_id_product:row p_name:text p_bills:row p_sort:choice p_descending:choice p_offset:count p_id_reservation:row', NULL),   -- Reservation history (0308): filters only
  ('list_bill_guests', 'p_name:text p_ids:row', NULL),   -- 0309: who joined, by nickname
  ('list_bill_guests_server', 'p_name:text p_ids:row', NULL),
  ('give_back_online_payment', 'p_request_key:key p_id_online_payment:row p_from_drawer:choice', NULL),
  ('give_back_online_payment_server', 'p_request_key:key p_id_online_payment:row', NULL),
  ('list_print_problems', '', NULL),   -- "Printer problem" on staff screens (0177)
  ('gift_wish', 'p_id_business:row p_id_wish:row', NULL),
  ('go_back_to_cloud', '', NULL),
  ('join_reservation', 'p_id_business:row p_id_reservation:row p_join_token:text', NULL),
  ('leave_table', 'p_id_business:row', NULL),
  ('list_deleted_customers', 'p_id_business:row', NULL),   -- refused unless it is the server's own business
  ('list_gift_wishes', 'p_id_business:row', NULL),
  ('list_my_blocks', '', NULL),
  ('list_my_debts', '', NULL),
  ('list_my_orders', '', NULL),
  ('get_my_seat', '', NULL),   -- 0147
  ('list_my_chats', 'p_id_business:row', NULL),   -- 0149
  ('set_my_photo', 'p_choice:choice p_path:text', NULL),   -- 0148
  ('set_enable_chat', 'p_on:choice', NULL),   -- 0153
  ('set_my_customer_language', 'p_language:choice', NULL),   -- 0199
  ('list_my_visits', 'p_offset:count p_status:choice p_from:choice p_to:choice', NULL),   -- 0147, 0312
  ('list_people_here', 'p_id_business:row', NULL),
  ('mark_booking_arrived', 'p_id_booking:row p_id_place:row', NULL),
  ('mark_lines_printed_cloud', 'p_ids:server', NULL),
  ('mark_bill_printed_cloud', 'p_id_reservation:server p_since:server', NULL),   -- 0241: what the PC printed, as it read it
  ('mark_product_image_uploaded', 'p_id_product_img:row', NULL),
  ('open_bill', 'p_request_key:key p_id_place:row p_order_type:choice', NULL),
  ('open_booking_bill', 'p_id_booking:row', NULL),
  ('push_system_errors', 'p_rows:server', NULL),
  ('read_bill_joins', 'p_id_reservation:row', NULL),
  ('read_costs', 'p_kind:choice p_ids:row', NULL),   -- COST READ RULE (0104)
  ('list_stock', 'p_filter:choice p_search:text p_sort:choice p_descending:choice p_language:choice p_offset:count', NULL),   -- TABLE READ RULE (0124)
  ('list_stock_outs', 'p_id_product:row p_offset:count', NULL),   -- TABLE READ RULE (0286)
  ('list_menu_products', 'p_id_menu:row p_search:text p_sort:choice p_descending:choice p_language:choice p_offset:count p_on_sale:choice', NULL),   -- TABLE READ RULE (0129); p_on_sale 0305
  ('list_products_on_sale', '', NULL),   -- the Bill's menu: what can be sold now (0305)
  ('list_customers', 'p_filter:choice p_search:text p_sort:choice p_descending:choice p_offset:count', NULL),   -- TABLE READ RULE (0131)
  ('list_suppliers', 'p_search:text p_sort:choice p_descending:choice p_offset:count', NULL),   -- TABLE READ RULE (0132)
  ('read_owed', '', NULL),   -- the Dashboard's two money cards (0354)
  ('list_expenses', 'p_sort:choice p_descending:choice p_offset:count', NULL),   -- TABLE READ RULE (0133)
  ('list_logs', 'p_period:choice p_id_staff:row p_sort:choice p_descending:choice p_offset:count', NULL),   -- TABLE READ RULE (0134)
  ('list_month_ends', 'p_sort:choice p_descending:choice p_offset:count', NULL),   -- TABLE READ RULE (0135)
  ('list_currencies', 'p_sort:choice p_descending:choice p_offset:count', NULL),   -- TABLE READ RULE (0136)
  ('list_printers', 'p_sort:choice p_descending:choice p_offset:count', NULL),   -- TABLE READ RULE (0137)
  ('list_bookings', 'p_day:choice p_sort:choice p_descending:choice p_offset:count', NULL),   -- TABLE READ RULE (0138)
  ('list_closed_bills', 'p_period:choice p_number:row p_sort:choice p_descending:choice p_offset:count', NULL),   -- TABLE READ RULE (0139)
  ('list_app_orders', 'p_sort:choice p_descending:choice p_offset:count', NULL),   -- TABLE READ RULE (0141)
  ('receive_stock', 'p_request_key:key p_id_product:row p_quantity:count p_total_cost:supplier_cost p_id_invoice:row p_expiry_date:choice', NULL),   -- p_source removed 0372
  ('receive_stock_lines', 'p_request_key:key p_id_invoice:row p_lines:json', ARRAY['id_product', 'name', 'en', 'ar', 'syr', 'ku', 'id_menu', 'unit', 'quantity', 'total', 'expiry', 'barcode']),   -- 0323, 0374, as create_invoice_with_stock
  ('set_low_stock_limit', 'p_id_product:row p_limit:count', NULL),   -- the number at which it is Low, only the owner knows it (0353)
  ('set_product_barcode', 'p_id_product:row p_barcode:text', NULL),   -- the code on the box, typed or scanned (0323)
  ('record_add_take_money', 'p_request_key:key p_amount:money p_id_currency:currency p_is_tip_payout:choice p_note:text', NULL),
  ('record_consumption', 'p_request_key:key p_id_product_finish:row p_quantity:count p_note:text', NULL),
  ('record_damage', 'p_request_key:key p_id_product_finish:row p_quantity:count p_note:text', NULL),
  ('record_debt_payment', 'p_request_key:key p_id_business_customer:row p_id_reservation:row p_amount:money p_id_currency:currency p_payment_method:method p_note:text p_change_amount:money p_change_id_currency:currency', NULL),   -- change given back (0258)
  ('record_expenditure', 'p_request_key:key p_id_expenditure_type:row p_amount:money p_id_currency:currency p_payment_method:method p_id_staff_receiver:row p_recipient_name:text p_note:text', NULL),
  ('record_invoice_payment', 'p_request_key:key p_id_invoice:row p_type:choice p_amount:money p_id_currency:currency p_payment_method:method p_note:text', NULL),
  ('record_payment', 'p_request_key:key p_id_reservation:row p_amount:money p_id_currency:currency p_payment_method:method p_change_amount:money p_change_id_currency:currency p_tip_amount:money p_keep_change:choice p_note:text p_pay_for:money', NULL),
  ('record_return_to_supplier', 'p_request_key:key p_id_product_finish:row p_quantity:count p_note:text', NULL),
  ('record_write_off', 'p_request_key:key p_id_product_finish:row p_quantity:count p_note:text', NULL),
  ('refund_bill', 'p_request_key:key p_id_reservation:row p_amount:money p_refund_way:choice p_note:text p_debts:json p_refund_id_currency:currency', '{id_business_customer,amount}'),
  ('register_business', 'p_name:text p_organization_slug:text p_timezone:choice p_base_code:text p_base_symbol:text', NULL),
  ('register_customer', 'p_name:text p_nickname:text', NULL),
  ('set_my_customer_email', '', NULL),   -- 0288: no input, the email is the login's own, confirmed by Supabase
  ('remove_contact', 'p_id:row', NULL),
  ('remove_discount', 'p_id_reservation:row p_id_invoice:row p_request_key:key', NULL),
  ('remove_location', 'p_id:row', NULL),
  ('remove_menu_printer', 'p_id_menu_printer:row', NULL),
  ('remove_printer', 'p_id_printer:row', NULL),   -- 0208
  ('print_bill_again', 'p_id_reservation:row', NULL),   -- 0241: Print on the Bill page
  ('remove_push_subscription', 'p_endpoint:device p_app:choice', NULL),
  ('remove_shortcut_order', 'p_id_shortcut_order:row', NULL),
  ('request_chat', 'p_id_business:row p_id_join_table:row', NULL),
  ('request_email_change', 'p_request_key:key p_new_email:text', NULL),
  ('request_mode_switch', 'p_to:choice', NULL),
  ('return_items', 'p_request_key:key p_id_reservation:row p_items:json p_back_to_stock:choice p_refund_way:choice p_note:text p_debts:json p_refund_id_currency:currency', '{id_reservation_order,quantity,id_business_customer,amount}'),
  ('save_push_subscription', 'p_endpoint:device p_p256dh:device p_auth_secret:device p_language:choice p_app:choice', NULL),
  ('send_order', 'p_request_key:key p_id_reservation:row p_lines:json', '{id_product,quantity,note,customer_number}'),   -- SEND ORDER RULE (0107)
  ('send_chat_message', 'p_id_business:row p_id_customer_chat:row p_body:text p_ciphertext:device p_iv:device', NULL),   -- locked on the phone (0298)
  ('set_chat_key', 'p_id_business:row p_id_customer_chat:row p_public_key:device', NULL),   -- the phone's public key (0298)
  ('set_discount', 'p_id_reservation:row p_id_invoice:row p_type:choice p_value:choice', NULL),
  ('set_exchange_rate', 'p_id_currency:row p_rate:price_setting p_direction:choice', NULL),
  ('set_line_done', 'p_id_reservation_order:row p_is_done:choice', NULL),
  ('set_bill_request', 'p_id_reservation:row p_requested:choice', NULL),   -- "Wants bill" (0125)
  ('move_bill', 'p_id_reservation:row p_id_place:row', NULL),   -- 0125
  ('ask_for_bill', 'p_id_business:row', NULL),   -- the customer's "Wants bill" (0126)
  ('set_menu_printer', 'p_id_menu:row p_id_printer:row', NULL),   -- 0208 (before: p_printer_name)
  ('set_printer', 'p_hardware_id:row p_name:text p_paper_mm:choice p_prints_bills:choice', NULL),
  ('set_print_cancelled', 'p_on:choice', NULL),   -- 0337: the business's one "Print cancelled dishes" switch   -- 0208: the printer picked, by its factory number; 0241: whether it prints bills
  ('set_my_language', 'p_language:choice', NULL),   -- 0198
  ('set_my_theme', 'p_theme_id:choice p_color_mode:choice', NULL),   -- p_theme_id: not saved since 0196
  ('set_order_status', 'p_id_customer_order_tracking:row p_status:choice', NULL),
  ('set_owner_pos_login', 'p_username:text p_password:text', NULL),
  ('set_pending_order_status', 'p_items:server', NULL),
  ('set_product_prep_cost', 'p_id_product:row p_cost:price_setting', NULL),
  ('set_product_description', 'p_id_product:row p_description:text', NULL),   -- 0146
  ('set_product_price', 'p_id_product:row p_price:price_setting', NULL),
  ('set_staff_permission', 'p_id_staff:row p_id_access_list:row p_is_active:choice', NULL),
  ('switch_step', 'p_step:server', NULL),
  ('download_rows', 'p_table:server p_offset:server p_after:server p_count:server', NULL),   -- the shop PC copies its business, table by table (0160)
  ('report_local_server', 'p_copied:server p_to_copy:server p_unsent:server p_photos_fetched:server p_photos_to_fetch:server p_photos_sent:server p_photos_to_send:server', NULL),   -- the shop PC's progress and queue (0164), its photos (0183)
  ('report_server_version', 'p_version:server', NULL),
  ('admin_sign_in', '', NULL), ('admin_list_admins', '', NULL), ('admin_list_alert_emails', '', NULL),   -- ADMIN LOGIN RULE (0379)
  ('admin_add_admin', 'p_email:text p_reason:text', NULL), ('admin_disable_admin', 'p_id_admin_user:row p_reason:text', NULL),
  ('admin_delete_admin', 'p_id_admin_user:row p_reason:text', NULL),   -- 0391
  ('admin_add_alert_email', 'p_email:text p_reason:text', NULL), ('admin_remove_alert_email', 'p_id_admin_alert_email:row p_reason:text', NULL),
  ('admin_save_push_subscription', 'p_endpoint:device p_p256dh:device p_auth_secret:device p_language:choice', NULL),
  ('admin_remove_push_subscription', 'p_endpoint:device', NULL),
  ('admin_add_month', 'p_request_key:key p_id_business:row p_id_subscription_plan:row p_reason:text', NULL),   -- 0380: the price is the plan's
  ('admin_reverse_month', 'p_id_business_subscription:row p_reason:text', NULL),
  ('admin_list_businesses', 'p_type:choice p_status:choice p_search:text p_sort:choice p_descending:choice p_offset:count', NULL),   -- 0381, TABLE READ RULE
  ('admin_business_counts', '', NULL),
  ('admin_list_shop_pcs', 'p_show:choice p_search:text p_sort:choice p_descending:choice p_offset:count', NULL),   -- 0382, TABLE READ RULE
  ('admin_list_backups', '', NULL),   -- 0383
  ('admin_business_detail', 'p_id_business:row', NULL),   -- 0384
  ('admin_list_errors', 'p_period:choice p_severity:choice p_search:text p_sort:choice p_descending:choice p_offset:count', NULL),   -- TABLE READ RULE
  ('admin_error_rows', 'p_error_code:row p_id_business:row p_period:choice', NULL),   -- the line picked: its code at its business
  ('admin_list_actions', 'p_offset:count', NULL), ('admin_list_alerts', 'p_show:choice p_offset:count', NULL),
  ('admin_mark_alerts_seen', 'p_ids:row', NULL),   -- the alerts opened   -- the version of our program the shop PC runs (0377)
  ('report_period_sales', 'p_from:choice', NULL),   -- the period the person picked (0205)
  ('insight_forecast', 'p_sort:choice p_descending:choice p_language:choice p_offset:count', NULL),   -- Insights (0355), TABLE READ RULE
  ('insight_waste', 'p_from:choice p_sort:choice p_descending:choice p_language:choice p_offset:count', NULL),
  ('insight_profit', 'p_from:choice p_sort:choice p_descending:choice p_language:choice p_offset:count', NULL),
  ('insight_busy_hours', 'p_from:choice', NULL),
  ('insight_shopping_list', 'p_days:choice', NULL),   -- 7 or 30 (0356)
  ('insight_suppliers', 'p_filter:choice p_sort:choice p_descending:choice p_language:choice p_offset:count', NULL),
  ('get_sync_checksum', 'p_table:server p_columns:server', NULL),
  ('request_owner_pos_password', 'p_password:text', NULL),   -- the owner's new shop PC password, from the cloud (0174)
  ('confirm_owner_pos_password', 'p_requested_at:server', NULL),   -- the shop PC took it (0174)   -- the daily comparison, one synced table (0168)
  ('unblock_customer', 'p_id_customer_block:row', NULL),
  ('update_booking', 'p_id_booking:row p_id_place:row p_booked_for:choice p_people_count:count p_booker_name:text p_booker_phone:text p_departure_at:choice p_note:text', NULL),
  ('update_business_customer', 'p_id_business_customer:row p_name:text p_phone_number:text p_note:text p_is_active:choice p_is_deleted:choice', NULL),
  ('update_currency', 'p_id_currency:row p_code:text p_symbol:text p_is_active:choice', NULL),
  ('update_expenditure_type', 'p_id_expenditure_type:row p_name:text p_is_deleted:choice', NULL),
  ('update_menu', 'p_id_menu:row p_name:text p_is_deleted:choice', NULL),
  ('update_my_profile', 'p_name:text p_nickname:text p_theme_id:choice p_color_mode:choice', NULL),   -- p_theme_id: not saved since 0197
  ('update_place', 'p_id_place:row p_number:choice p_characters:text p_status:choice p_is_deleted:choice', NULL),
  ('update_product', 'p_id_product:row p_id_menu:row p_name:text p_unit:choice p_is_prepared:choice p_is_active:choice p_is_deleted:choice', NULL),
  ('update_staff', 'p_id_staff:row p_username:text p_password:text p_is_active:choice p_is_deleted:choice', NULL),
  ('update_supplier', 'p_id_supplier:row p_name:text p_email:text p_is_active:choice p_is_deleted:choice', NULL),
  ('write_off_debt', 'p_request_key:key p_id_business_customer:row p_id_reservation:row p_amount:money p_note:text', NULL);

-- one row per listed input
CREATE TEMP VIEW listed AS
  SELECT l.fn, split_part(x, ':', 1) AS arg, split_part(x, ':', 2) AS kind, l.json_keys
    FROM input_list l, regexp_split_to_table(l.inputs, ' ') x WHERE x <> '';
-- one row per real input of every function a login can call
CREATE TEMP VIEW granted AS
  SELECT p.proname::text AS fn, p.prosrc, a AS arg
    FROM pg_proc p LEFT JOIN LATERAL unnest(p.proargnames[1:p.pronargs]) a ON true
   WHERE p.pronamespace = 'public'::regnamespace AND has_function_privilege('authenticated', p.oid, 'EXECUTE');

-- F06a: every function a login can call is on the list (a new function fails until its inputs are written down)
SELECT ok(false, 'F06a ' || fn || ' is callable by a login but missing from input_list')
  FROM (SELECT DISTINCT fn FROM granted) g WHERE fn NOT IN (SELECT fn FROM input_list);
-- F06b: each function takes exactly the listed inputs: no new input, none renamed
SELECT ok(false, 'F06b ' || g.fn || ' takes ' || g.arg || ', which is not on its input_list row')
  FROM granted g JOIN input_list l USING (fn)
 WHERE g.arg IS NOT NULL AND NOT EXISTS (SELECT 1 FROM listed s WHERE s.fn = g.fn AND s.arg = g.arg);
SELECT ok(false, 'F06b ' || s.fn || ' is listed with ' || s.arg || ', which it does not take')
  FROM listed s WHERE s.fn IN (SELECT fn FROM granted)
   AND NOT EXISTS (SELECT 1 FROM granted g WHERE g.fn = s.fn AND g.arg = s.arg);
-- F06c: every kind is one of the rule's kinds
SELECT ok(false, 'F06c ' || fn || '.' || arg || ' has unknown kind "' || kind || '"')
  FROM listed WHERE kind NOT IN ('row', 'count', 'money', 'currency', 'method', 'choice', 'text', 'json', 'key', 'device',
                                 'server', 'price_setting', 'supplier_cost');
-- F06d: the two exception kinds only where the rule names them
SELECT ok(false, 'F06d ' || fn || '.' || arg || ' is ' || kind || ', allowed only in the functions the MINIMUM INPUT RULE names')
  FROM listed WHERE (kind = 'price_setting' AND fn NOT IN ('set_product_price', 'set_product_prep_cost', 'set_exchange_rate'))
                 OR (kind = 'supplier_cost' AND fn NOT IN ('receive_stock', 'correct_batch'));
-- F06e: a name that speaks of a price, cost, rate, total, balance or saved stock cannot hide under another kind
SELECT ok(false, 'F06e ' || fn || '.' || arg || ' looks like a value the database decides but is listed as ' || kind)
  FROM listed WHERE arg ~ '(^p_|_)(price|cost|rate|total|totals|paid|balance|exchange|item_left|created_at|updated_at)(_|$)'
   AND kind NOT IN ('price_setting', 'supplier_cost');
-- F06f: "server" inputs only in functions that only the business's own server can call
SELECT ok(false, 'F06f ' || s.fn || '.' || s.arg || ' is a server input, but the function is not a server or sync function')
  FROM listed s JOIN (SELECT DISTINCT fn, prosrc FROM granted) g USING (fn)
 WHERE s.kind = 'server' AND g.prosrc NOT LIKE '%fn_server_login()%' AND s.fn <> 'apply_sync_batch';   -- apply_sync_batch: fasolya_sync_apply only (P04)
-- F06g: from a user's list (json), the function reads only the listed keys, so an extra "price" key is never used
SELECT ok(false, 'F06g ' || g.fn || ' reads key "' || k[1] || '", not listed for its json input')
  FROM (SELECT DISTINCT fn, prosrc FROM granted) g JOIN input_list l USING (fn),
       regexp_matches(g.prosrc, '->>?\s*''([a-z_]+)''', 'g') k
 WHERE l.inputs LIKE '%:json%' AND NOT k[1] = ANY (l.json_keys);
SELECT ok(false, 'F06g ' || fn || ' has a json input but no json_keys') FROM listed WHERE kind = 'json' AND json_keys IS NULL;
-- F06h: the same list followed into the inner functions it is handed to (close_bill → fn_close_debts, refund_bill →
-- fn_money_back, …): they too read only the listed keys. Why: F06g reads only the called function's own code, so an inner
-- function reading a "rate" key from p_debts would pass it, and a tablet could refund dollars at a rate of its own.
-- A statement that names the list and calls public.<fn>(…) hands it on to that fn's json inputs, up to 4 functions deep.
-- shortcut: a list first copied into a local variable is not followed; follow assignments if a function ever does that.
CREATE TEMP VIEW helper_keys AS
  WITH RECURSIVE j AS (
    SELECT p.oid, s.fn, s.arg COLLATE "C", s.json_keys, 0 AS depth
      FROM listed s JOIN pg_proc p ON p.proname = s.fn AND p.pronamespace = 'public'::regnamespace
     WHERE s.kind = 'json' AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
    UNION
    SELECT h.oid, j.fn, y.ha COLLATE "C", j.json_keys, j.depth + 1
      FROM j JOIN pg_proc c ON c.oid = j.oid,
           regexp_split_to_table(c.prosrc, ';') st,
           regexp_matches(st, 'public\.([a-z_0-9]+)\(', 'g') m
      JOIN pg_proc h ON h.proname = m[1] AND h.pronamespace = 'public'::regnamespace,
           unnest(h.proargnames[1:h.pronargs], h.proargtypes::oid[]) AS y(ha, ht)
     WHERE st ~ ('\m' || j.arg || '\M') AND y.ht IN ('jsonb'::regtype, 'json'::regtype) AND j.depth < 4
  )
  SELECT DISTINCT j.fn, h.proname::text AS helper, k[1] AS key, j.json_keys
    FROM j JOIN pg_proc h ON h.oid = j.oid, regexp_matches(h.prosrc, '->>?\s*''([a-z_]+)''', 'g') k
   WHERE j.depth > 0;
-- keys an inner function reads from the database's own answers, never from the user's list, each with its why
CREATE TEMP TABLE helper_db_keys (helper text, key text, why text NOT NULL, PRIMARY KEY (helper, key)) ON COMMIT DROP;
INSERT INTO helper_db_keys VALUES
  ('fn_close_debts', 'id_customer', 'read from fn_debt_request_read, the debt request the database holds');
SELECT ok(false, 'F06h ' || fn || ' hands its list to ' || helper || ', which reads key "' || key || '", not listed for it')
  FROM helper_keys h
 WHERE NOT key = ANY (json_keys) AND NOT EXISTS (SELECT 1 FROM helper_db_keys d WHERE d.helper = h.helper AND d.key = h.key);
SELECT ok(EXISTS (SELECT 1 FROM helper_keys WHERE fn = 'close_bill' AND helper = 'fn_close_debts')
      AND EXISTS (SELECT 1 FROM helper_keys WHERE fn = 'refund_bill' AND helper = 'fn_money_back'),
          'F06h follows close_bill''s and refund_bill''s lists into fn_close_debts and fn_money_back');
SELECT pass('F06 the input list was checked against the database');

-- F06 self-test: the guard catches what it is for. A new function a login can call, taking a price under an
-- unexpected name, is missing from the list (F06a) and its name gives it away (F06e).
CREATE FUNCTION public.zz_sell_by_weight(p_id_reservation bigint, p_unit_price bigint) RETURNS void LANGUAGE sql AS $$ SELECT $$;
GRANT EXECUTE ON FUNCTION public.zz_sell_by_weight(bigint, bigint) TO authenticated;
SELECT ok(EXISTS (SELECT 1 FROM granted WHERE fn = 'zz_sell_by_weight') AND 'zz_sell_by_weight' NOT IN (SELECT fn FROM input_list),
          'F06 self-test: an unlisted function a login can call is found');
INSERT INTO input_list VALUES ('zz_sell_by_weight', 'p_id_reservation:row p_unit_price:choice', NULL);
SELECT ok(EXISTS (SELECT 1 FROM listed WHERE fn = 'zz_sell_by_weight' AND arg ~ '(^p_|_)(price|cost|rate|total|totals|paid|balance|exchange|item_left|created_at|updated_at)(_|$)'
                     AND kind NOT IN ('price_setting', 'supplier_cost')),
          'F06 self-test: a price listed as a "choice" is caught');
-- F06h self-test: a login's function hands its list to an inner function that reads a "rate" from it; it is caught
CREATE FUNCTION public.zz_rate_from_list(p_list jsonb) RETURNS numeric LANGUAGE plpgsql AS $$
BEGIN RETURN (p_list -> 0 ->> 'rate')::numeric; END $$;
CREATE FUNCTION public.zz_refund_with_list(p_debts jsonb) RETURNS void LANGUAGE plpgsql AS $$
BEGIN PERFORM public.zz_rate_from_list(p_debts); END $$;
GRANT EXECUTE ON FUNCTION public.zz_refund_with_list(jsonb) TO authenticated;
INSERT INTO input_list VALUES ('zz_refund_with_list', 'p_debts:json', '{amount}');
SELECT ok(EXISTS (SELECT 1 FROM helper_keys WHERE fn = 'zz_refund_with_list' AND helper = 'zz_rate_from_list' AND key = 'rate'
                     AND NOT key = ANY (json_keys)),
          'F06h self-test: a "rate" read from the list by an inner function is caught');

SELECT * FROM finish();
ROLLBACK;
