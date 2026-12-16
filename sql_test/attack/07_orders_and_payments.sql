-- sql_test/attack/07_orders_and_payments.sql — categories I (orders, app checkout) and K (payments, refunds, debts).
-- The restaurant 901: bills 5000 and 5001 (one cola each, 1,500 IQD), staff 5001 = waiter, 5003 = all permissions.
-- Every refused call also changes nothing.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.bill(p_id bigint, p_col text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v text; BEGIN EXECUTE format('SELECT %I::text FROM public.reservation WHERE id_business = 901 AND id = $1', p_col) INTO v USING p_id; RETURN v; END $$;
-- I05: every bill's caches match its rows (total = active lines; paid = its money rows)
CREATE FUNCTION pg_temp.bills_ok() RETURNS boolean LANGUAGE sql AS $$
  SELECT bool_and(r.total = COALESCE((SELECT sum(round(o.quantity * o.price_sell)) FROM public.reservation_order o
                                       WHERE o.id_business = r.id_business AND o.id_reservation = r.id AND NOT o.is_deleted), 0))
    FROM public.reservation r WHERE r.id_business BETWEEN 901 AND 904 $$;

-- I01: app checkout that must be refused
SELECT ok(atk.run(atk.cust(c), format($$SELECT public.checkout_order(gen_random_uuid(), %s, %L, %L, %s, %s)$$, b, l, t, ct, loc)) <> 'ok', 'I01 ' || why)
  FROM (VALUES (atk.c(5), 901, '[]', 'takeaway', '5000', 'NULL', 'no lines'),
               (atk.c(5), 901, '[{"id_product":999999,"quantity":1}]', 'takeaway', '5000', 'NULL', 'a product that does not exist'),
               (atk.c(5), 902, '[{"id_product":5000,"quantity":1}]', 'delivery', '5000', 'NULL', 'a delivery without an address'),
               (atk.c(5), 901, '[{"id_product":5000,"quantity":1}]', 'delivery', 'NULL', '5000', 'a delivery without a phone'),
               (atk.c(5), 901, '[{"id_product":5000,"quantity":1}]', 'on_site', '5000', 'NULL', 'on site without being seated'),
               (atk.c(6), 901, '[{"id_product":5000,"quantity":1}]', 'takeaway', 'NULL', 'NULL', 'a login with no customer row')) v(c, b, l, t, ct, loc, why);
UPDATE public.product SET is_active = false WHERE id_business = 901 AND id = 5001;
SELECT ok(atk.run(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":1}]', 'takeaway', 5000, NULL)$$) <> 'ok',
  'I01 a product switched off');
UPDATE public.product SET is_active = true WHERE id_business = 901 AND id = 5001;
UPDATE public.business SET closed_at = now() WHERE id = 904;
SELECT ok(atk.run(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 904, '[{"id_product":5000,"quantity":1}]', 'takeaway', 5000, NULL)$$) <> 'ok',
  'I01 a closed business');

-- I02, I03, I04: one app order through approval
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order('dddddddd-0000-4000-8000-000000000001', 901, '[{"id_product":5001,"quantity":2}]', 'takeaway', 5000, NULL)$$,
  'I03 setup: c5 orders 2 dishes as a takeaway');
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order('dddddddd-0000-4000-8000-000000000001', 901, '[{"id_product":5001,"quantity":2}]', 'takeaway', 5000, NULL)$$,
  'K06 the same checkout sent again ("Try again")');
SELECT is((SELECT count(DISTINCT order_group) FROM public.reservation_order_pending WHERE id_customer = atk.c(5)), 1::bigint, 'K06 it is still one order');
SELECT (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(5) LIMIT 1) AS grp \gset
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.approve_online_order_cloud(%L)', :'grp'), 'NO_PERMISSION', 'I03 the waiter (no online_orders) approves');
SELECT atk.refused(atk.staff(902, 5003), format('SELECT public.approve_online_order_cloud(%L)', :'grp'), 'ORDER_NOT_PENDING', 'I03 another business approves it');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)', :'grp'), 'I03 allowed: approve');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)', :'grp'), 'ORDER_NOT_PENDING', 'I03 approve it a second time');
SELECT is((SELECT count(*) FROM public.reservation_order WHERE id_business = 901 AND id_reservation_order_pending IN
            (SELECT id FROM public.reservation_order_pending WHERE order_group = :'grp')), 1::bigint, 'I03 the order is on one bill line, once');
SELECT atk.refused(atk.cust(atk.c(5)), format('SELECT public.cancel_pending_order(901, %L)', :'grp'), 'ORDER_NOT_PENDING', 'I02 c5 cancels after approval');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.approve_online_order_cloud(%L, jsonb_build_array(jsonb_build_object('id', %s, 'reason', 'none left')))$$,
  :'grp', (SELECT min(id) FROM public.reservation_order_pending WHERE order_group = :'grp')), 'ORDER_NOT_PENDING', 'I04 reject an order already on a bill');
SELECT (SELECT id FROM public.customer_order_tracking WHERE id_business = 901 ORDER BY id DESC LIMIT 1) AS trk,
       (SELECT id_reservation FROM public.reservation_order WHERE id_business = 901 AND id_reservation_order_pending IS NOT NULL LIMIT 1) AS appbill \gset

-- I08: order steps out of order
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.set_order_status(%s, %L)$$, :trk, s), c, 'I08 a takeaway order jumps to ' || s)
  FROM (VALUES ('shipping', 'STATUS_ALREADY_CHANGED'), ('delivered', 'STATUS_ALREADY_CHANGED'), ('cancelled', 'STATUS_NOT_ALLOWED'),
               ('preparing', 'STATUS_NOT_ALLOWED')) v(s, c);   -- not the next step (trigger) / set only by approval or cancel_online_order
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.set_order_status(%s, 'done')$$, :trk), 'I08 allowed: preparing -> done');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.set_order_status(%s, 'done')$$, :trk), 'STATUS_ALREADY_CHANGED', 'I08 done twice (two tablets)');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.set_order_status(%s, 'preparing')$$, :trk), 'STATUS_NOT_ALLOWED', 'I08 back from done to preparing');
-- N26 list_app_orders (TABLE READ RULE, 0141): the approved app orders still on their way, for online_orders only
SELECT is((SELECT r ->> 'status' FROM jsonb_array_elements(atk.val(atk.staff(901, 5003), $$SELECT public.list_app_orders('bill', false, 0)$$) -> 'rows') r
  WHERE (r ->> 'id')::bigint = :trk), 'done', 'N26 allowed: the order on its way shows with its step');
SELECT is((atk.val(atk.staff(901, 5003), $$SELECT public.list_app_orders('step', true, 0)$$) ->> 'total')::bigint,
  (SELECT count(*) FROM public.customer_order_tracking WHERE id_business = 901 AND status IN ('preparing', 'done', 'shipping')), 'N26 only 901''s orders on their way');
SELECT is((SELECT count(*) FROM jsonb_array_elements(atk.val(atk.staff(902, 5003), $$SELECT public.list_app_orders('bill', false, 0)$$) -> 'rows') r
  WHERE (r ->> 'id')::bigint = :trk AND (r ->> 'id_reservation')::bigint = :appbill), 0::bigint, 'N26 another business never sees it');
SELECT atk.refused(atk.staff(901, 5001), $$SELECT public.list_app_orders('bill', false, 0)$$, 'NO_PERMISSION', 'N26 the waiter (no online_orders) lists app orders');
SELECT atk.refused(atk.cust(atk.c(5)), $$SELECT public.list_app_orders('bill', false, 0)$$, 'NO_PERMISSION', 'N26 a customer lists app orders');
SELECT atk.refused(atk.owner(901), format('SELECT public.list_app_orders(%s)', a), 'INVALID_VALUE', 'N26 list_app_orders(' || a || ')')
  FROM unnest(ARRAY[$$'colour', false, 0$$, $$NULL, false, 0$$, $$'bill', NULL, 0$$, $$'bill', false, -1$$, $$'bill', false, 100001$$]) a;

-- I09: cancelling a paid app order needs the refund first
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 30000, 5000, 'cash')$$, :appbill), 'I09 setup: the order is paid');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.cancel_online_order(%s, 'kitchen closed', false)$$, :trk), 'REFUND_FIRST', 'I09 cancel a paid order');

-- I06, I07: discounts
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.set_discount(5000, NULL, 'percent', 101)$$, 'INVALID_VALUE', 'I07 a discount of 101 %');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.set_discount(5000, NULL, 'amount', -1)$$, 'NEGATIVE_VALUE', 'I07 a negative discount');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.set_discount(5000, 5000, 'amount', 1)$$, 'INVALID_VALUE', 'I07 one discount for a bill and an invoice at once');
SELECT is(atk.run(atk.staff(901, 5003), $$SELECT public.set_discount(5000, NULL, 'amount', 999999)$$) || '/' || COALESCE(pg_temp.bill(5000, 'final_total'), '?'),
  'ok/0.000', 'I07 an amount above the bill: the bill costs 0, never less');
SELECT atk.allowed(atk.staff(901, 5003), 'SELECT public.remove_discount(5000, NULL)', 'I07 remove it again');

-- I07 (0046): the kitchen's ready / not ready works on an open bill only
SELECT id AS done_line FROM public.reservation_order WHERE id_business = 901 AND id_reservation = 5000 AND parent_order_id IS NULL ORDER BY id LIMIT 1 \gset
SELECT atk.allowed(atk.staff(901, 5001), format('SELECT public.set_line_done(%s, true)', :done_line), 'I07 allowed: mark a line ready on an open bill');
-- K10, K01: closing and refunding
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.close_bill(gen_random_uuid(), 5000)', 'INVALID_VALUE', 'K10 close without saying how it is settled');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5000, 'payment', 100, 5000, 'cash')$$, 'BILL_UNPAID', 'K10 close a 1,500 bill with 100 paid');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5000, 'payment', 2000, 5000, 'cash')$$, 'PAID_TOO_MUCH',
  'K10 close a 1,500 bill with 2,000 and no change typed: paid too much, not unpaid (0256; fails before 0256: BILL_UNPAID)');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.refund_bill(gen_random_uuid(), 5000, 100, 'cash', 'x')$$, 'INVALID_VALUE', 'K01 refund an open bill');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5000, 'payment', 2000, 5000, 'cash', 500, 5000)$$,
  'K10 allowed: pay 2,000, get 500 back, close');
SELECT is(pg_temp.bill(5000, 'paid') || '/' || pg_temp.bill(5000, 'is_discharged'), '1500.000/true', 'K10 the bill closed exactly paid');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.send_order(gen_random_uuid(), 5000, ''[{"id_product":5000,"quantity":1}]'')', 'BILL_CLOSED', 'I06 add a line to a closed bill');
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.set_line_done(%s, false)', :done_line), 'BILL_CLOSED', 'I07 mark a closed bill''s line not ready');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.cancel_order_line(%s, false)', :done_line), 'BILL_CLOSED', 'I07 cancel a closed bill''s line');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.remove_discount(5000, NULL)', 'BILL_CLOSED', 'I07 remove a discount from a closed bill');
-- I08 GUARD (owner, 2026-11-22): once a bill is closed nobody changes anything on it. Every function a login can call that
-- takes a bill or an order line must be on one of these two lists, so a NEW function cannot be added without someone
-- deciding whether it may touch a closed bill and adding its closed-bill test above (I06, I07).
--   refuses a closed bill: send_order, set_line_done, cancel_order_line, set_discount, remove_discount, record_payment, close_bill,
--     set_bill_request, move_bill (0125, tested in 26_bill_request_and_move: W10, M08),
--     approve_online_order (the local server's; through fn_place_order_line, tested in 10_modes_and_consistency / 50_cloud_customers)
--   allowed on a closed bill (CLOSED BILL BALANCE RULE corrections, debts, reads): refund_bill, return_items, write_off_debt,
--     record_debt_payment, join_reservation (refuses with NOT_FOUND), read_bill_joins (read only),
--     list_bill_debts, list_bill_debts_server, read_bill_debts (read only; asking refuses a closed bill, 63_debt_requests N36),
--     fn_rls_customer_order_current (read only: a read policy's true / false, 0082),
--     print_bill_again, mark_bill_printed, mark_bill_printed_cloud (a paper only, no money: the receipt of a closed bill prints
--     again; BILL PRINT RULE, 0241, tested in 64_bill_printing B07),
--     list_bill_history (read only: Reservation History, one bill by its number from a customer's QR code, 0311,
--     tested in 100_bill_history BH08)
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace
              AND p.proargnames && ARRAY['p_id_reservation', 'p_id_reservation_order']
              AND (has_function_privilege('authenticated', p.oid, 'EXECUTE') OR has_function_privilege('fasolya_local_server', p.oid, 'EXECUTE'))
              AND p.proname <> ALL (ARRAY['send_order', 'set_line_done', 'cancel_order_line', 'set_discount', 'remove_discount', 'set_bill_request', 'move_bill',
                                          'record_payment', 'close_bill', 'approve_online_order', 'refund_bill', 'return_items', 'write_off_debt',
                                          'record_debt_payment', 'join_reservation', 'read_bill_joins', 'list_bill_debts', 'list_bill_debts_server', 'read_bill_debts',
                                          'fn_rls_customer_order_current', 'print_bill_again', 'mark_bill_printed', 'mark_bill_printed_cloud', 'list_bill_history'])),
          NULL, 'I08 every login function that takes a bill or a line is classified for closed bills (add it to I08 and test it)');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.set_discount(5000, NULL, 'amount', 1)$$, 'BILL_CLOSED', 'I06 discount a closed bill');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.record_payment(gen_random_uuid(), 5000, 100, 5000, 'cash')$$, 'BILL_CLOSED', 'I06 pay a closed bill');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.refund_bill(gen_random_uuid(), 5000, 1501, 'cash', 'x')$$, 'INVALID_VALUE', 'K01 refund more than the bill');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.refund_bill(gen_random_uuid(), 5000, 1000, 'cash', 'cold')$$, 'K01 allowed: refund 1,000');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.refund_bill(gen_random_uuid(), 5000, 1000, 'cash', 'again')$$, 'INVALID_VALUE', 'K01 refund 1,000 again (the bill is 500 now)');

-- K03: cancel a payment once; the change cannot be cancelled alone
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 1, 5001, 'cash', 300, 5000)$$, :appbill),
  'K03 setup: $1.00 handed over, 300 IQD change');
SELECT (SELECT max(id) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :appbill AND type = 'payment') AS pay \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.cancel_transaction(%s, 'wrong bill')$$, :pay), 'K03 allowed: cancel the app order''s payment');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.cancel_transaction(%s, 'again')$$, :pay), 'ALREADY_CANCELLED', 'K03 cancel it twice');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.cancel_transaction(%s, 'x')$$,
  (SELECT max(id) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :appbill AND is_change AND id_reversed_transaction IS NULL)), 'CHANGE_LINKED', 'K03 cancel only the change of a payment');

-- K04, K05: the drawer and the tips never go below 0
SELECT (SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000) AS drawer \gset
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_add_take_money(gen_random_uuid(), %s, 5000)$$, -(:drawer + 1)), 'INSUFFICIENT_FUNDS', 'K04 take out more cash than the drawer holds');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), -1, 5000, true)$$, 'TIPS_EXCEEDED', 'K05 pay out a tip nobody left');
SELECT (atk.val(atk.owner(901), $$SELECT public.create_expenditure_type(gen_random_uuid(), 'Rent')$$) ->> 'id') AS rent \gset
SELECT atk.refused(atk.owner(901), format($$SELECT public.record_expenditure(gen_random_uuid(), %s, %s, 5000, 'cash', NULL, 'landlord')$$, :rent, :drawer + 1),
  'INSUFFICIENT_FUNDS', 'K04 pay an expense with more cash than the drawer holds');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_invoice_payment(gen_random_uuid(), 5000, 'payment', 999999999, 5000, 'card')$$,
  'OVERPAY', 'K08 pay a supplier more than the invoice');

-- K06: a request key used for other inputs
SELECT atk.allowed(atk.owner(901), $$SELECT public.record_add_take_money('eeeeeeee-0000-4000-8000-000000000001', 1000, 5000)$$, 'K06 cash in 1,000 with key K');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money('eeeeeeee-0000-4000-8000-000000000001', 9000, 5000)$$, 'REQUEST_KEY_REUSED', 'K06 key K again with 9,000');
SELECT (SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000) AS d1 \gset
SELECT atk.allowed(atk.owner(901), $$SELECT public.record_add_take_money('eeeeeeee-0000-4000-8000-000000000001', 1000, 5000)$$, 'K06 key K again, same inputs ("Try again")');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000), :d1::numeric, 'K06 the retry added nothing');
SELECT atk.refused(atk.owner(901), $$SELECT public.record_add_take_money(NULL, 1000, 5000)$$, 'REQUEST_KEY_MISSING', 'K06 no key');

-- K15 (0106, REQUEST KEY RULE): "Try again" on a takeaway bill returns the first bill instead of opening a second one
SELECT (atk.val(atk.staff(901, 5001), $$SELECT public.open_bill('eeeeeeee-0000-4000-8000-000000000015', NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS k15 \gset
SELECT (SELECT count(*) FROM public.reservation WHERE id_business = 901) AS k15n \gset
SELECT is((atk.val(atk.staff(901, 5001), $$SELECT public.open_bill('eeeeeeee-0000-4000-8000-000000000015', NULL, 'takeaway')$$) ->> 'id_reservation')::bigint,
  :k15::bigint, 'K15 a retry with the same key returns the first takeaway bill');
SELECT is((SELECT count(*) FROM public.reservation WHERE id_business = 901), :k15n::bigint, 'K15 ... and opens no second bill');
SELECT atk.refused(atk.staff(901, 5001), $$SELECT public.open_bill('eeeeeeee-0000-4000-8000-000000000015', 5000, 'on_site')$$, 'REQUEST_KEY_REUSED',
  'K15 the same key for another place');
SELECT atk.refused(atk.staff(901, 5001), $$SELECT public.open_bill(NULL, NULL, 'takeaway')$$, 'REQUEST_KEY_MISSING', 'K15 no key');
SELECT ok((atk.val(atk.staff(901, 5001), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint <> :k15,
  'K15 allowed: a new tap (a new key) opens a new takeaway bill');
SELECT (atk.val(atk.staff(901, 5001), $$SELECT public.open_bill(gen_random_uuid(), 5001, 'on_site')$$) ->> 'id_reservation')::bigint AS k15t \gset
SELECT is((atk.val(atk.staff(901, 5001), $$SELECT public.open_bill(gen_random_uuid(), 5001, 'on_site')$$) ->> 'id_reservation')::bigint, :k15t::bigint,
  'K15 allowed: a table''s second open, with a new key, still returns its open bill');

-- K02, K09: debts
SELECT atk.allowed(atk.staff(901, 5003), 'SELECT public.close_bill(gen_random_uuid(), 5001, ''debt'', p_id_business_customer => 5000)', 'K02 setup: bill 5001 goes on Ahmed''s tab');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.record_debt_payment(gen_random_uuid(), 5000, 5001, 1501, 5000, 'cash')$$, 'DEBT_OVERPAY', 'K02 Ahmed pays 1,501 of a 1,500 debt');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.record_debt_payment(gen_random_uuid(), 5000, 5000, 1, 5000, 'cash')$$, 'DEBT_OVERPAY', 'K02 a debt payment on a bill with no debt');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.write_off_debt(gen_random_uuid(), 5000, 5001, 1501, 'x')$$, 'DEBT_OVERPAY', 'K02 forgive more than is owed');
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.record_debt_payment(gen_random_uuid(), 5000, 5001, 1000, 5000, 'cash')$$, 'K02 allowed: Ahmed pays 1,000');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.write_off_debt(gen_random_uuid(), 5000, 5001, 501, 'x')$$, 'DEBT_OVERPAY', 'K02 forgive 501 of the 500 left');
SELECT is((SELECT debt FROM public.business_customer WHERE id_business = 901 AND id = 5000), 500::numeric, 'K02 Ahmed owes exactly 500');

-- K07: invoice numbers come from the database, one after the other
SELECT atk.allowed(atk.owner(902), 'SELECT public.create_invoice(gen_random_uuid(), 5000, 5000)', 'K07 setup: two invoices')
  FROM generate_series(1, 2);
SELECT is((SELECT array_agg(inv_num ORDER BY inv_num) FROM public.invoice WHERE id_business = 902), ARRAY[1, 2, 3]::bigint[],
  'K07 numbered 1, 2, 3 in this business (the seeded invoice got 1; the 0 it was sent was overwritten)');
SELECT is(atk.run(atk.owner(902), 'UPDATE public.invoice SET inv_num = 7 WHERE id_business = 902'), '42501', 'K07 a number cannot be written');

-- I05: after all of the above, every bill's caches still match its rows
SELECT ok(pg_temp.bills_ok(), 'I05 every bill''s total = its active lines');
-- WAITING ORDER TIMEOUT RULE: an app order nobody answers for 30 minutes expires; a newer one, a gift wish and an
-- answered order are left alone; an expired order can no longer be approved
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 902, '[{"id_product":5001,"quantity":1}]', 'takeaway', 5000, NULL)$$, 'T01 setup: an old order');
UPDATE public.reservation_order_pending SET created_at = now() - interval '31 minutes' WHERE id_business = 902 AND id_customer = atk.c(5);
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 902, '[{"id_product":5000,"quantity":1}]', 'takeaway', 5000, NULL)$$, 'T01 setup: a new order');
-- (every restaurant bill is closed by now, so the wish row is written directly: a wish made 2 hours ago)
INSERT INTO public.reservation_order_pending (id_business, id_reservation, order_group, order_type, id_product, quantity, id_customer, is_gift_wish, created_at)
VALUES (902, 5000, gen_random_uuid(), 'on_site', 5001, 1, atk.c(2), true, now() - interval '2 hours');
SELECT ok(public.expire_waiting_orders() >= 1, 'T01 the job expires something');
SELECT is((SELECT string_agg(status::text, ',' ORDER BY id) FROM public.reservation_order_pending WHERE id_business = 902 AND id_customer = atk.c(5)),
  'expired,pending', 'T01 the 31-minute order expired; the new one still waits');
SELECT is((SELECT status::text FROM public.reservation_order_pending WHERE id_customer = atk.c(2) AND is_gift_wish), 'pending', 'T01 a gift wish never expires with time');
SELECT is((SELECT count(*) FROM public.reservation_order_pending WHERE status = 'expired' AND id_business = 901 AND order_group = :'grp'), 0::bigint,
  'T01 the order approved earlier is untouched');
SELECT atk.refused(atk.staff(902, 5003), format('SELECT public.approve_online_order_cloud(%L)',
  (SELECT order_group FROM public.reservation_order_pending WHERE id_business = 902 AND id_customer = atk.c(5) AND status = 'expired')), 'ORDER_NOT_PENDING',
  'T01 staff approve an expired order');
SELECT is(has_function_privilege('authenticated', 'public.expire_waiting_orders()', 'EXECUTE'), false, 'T01 no login can run the job');

-- T02 ORDER SENT AGAIN RULE (0245): an order the customer sends again counts as sent now, so it waits a fresh 30 minutes.
-- Example: ordered at 20:00, cancelled at 20:25, sent again at 20:35; before 0245 it expired at 20:36.
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 902, '[{"id_product":5000,"quantity":1}]', 'takeaway', 5000, NULL)$$, 'T02 setup: an order');
SELECT order_group AS grp_again FROM public.reservation_order_pending WHERE id_business = 902 AND id_customer = atk.c(5) ORDER BY id DESC LIMIT 1 \gset
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.cancel_pending_order(902, %L)', :'grp_again'), 'T02 setup: the customer cancels it');
UPDATE public.reservation_order_pending SET created_at = now() - interval '40 minutes' WHERE id_business = 902 AND order_group = :'grp_again';
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.restore_cancelled_order(902, %L)', :'grp_again'), 'T02 the customer sends it again 40 minutes after ordering');
SELECT is((SELECT created_at FROM public.reservation_order_pending WHERE id_business = 902 AND order_group = :'grp_again'), now(), 'T02 sent again counts as sent now');
SELECT public.expire_waiting_orders();
SELECT is((SELECT status::text FROM public.reservation_order_pending WHERE id_business = 902 AND order_group = :'grp_again'), 'pending',
  'T02 the expiry leaves an order sent again waiting');
-- past the function: a write that sends it again with an old time still gets this moment (the table holds the rule)
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.cancel_pending_order(902, %L)', :'grp_again'), 'T02 setup: cancelled again');
SELECT set_config('request.jwt.claims', atk.cust(atk.c(5))::text, true);
UPDATE public.reservation_order_pending SET status = 'pending', created_at = now() - interval '2 hours' WHERE id_business = 902 AND order_group = :'grp_again';
SELECT set_config('request.jwt.claims', '', true);
SELECT is((SELECT created_at FROM public.reservation_order_pending WHERE id_business = 902 AND order_group = :'grp_again'), now(),
  'T02 a direct write cannot send it again with an old time');

-- M03: after everything above, every stored total still equals its true count (the nightly check finds nothing)
SELECT is(atk.drift(), '', 'M03 no cache differs from its rows after this file''s actions');

-- I05 SHOWN PRICE RULE (0073, 0074): an app order is never billed at a price its payer was not shown
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":1}]', 'takeaway', 5000, NULL)$$,
  'I05 setup: c5 orders a dish shown at 15,000');
SELECT (SELECT order_group FROM public.reservation_order_pending WHERE id_business = 901 AND id_customer = atk.c(5) AND status = 'pending'
         ORDER BY id DESC LIMIT 1) AS grp5 \gset
SELECT is((SELECT price_shown FROM public.reservation_order_pending WHERE id_business = 901 AND order_group = :'grp5'), 15000::numeric,
  'I05 the waiting line keeps the price c5 was shown');
SELECT is(atk.run(atk.cust(atk.c(5)), format($$UPDATE public.reservation_order_pending SET price_shown = 1 WHERE order_group = %L$$, :'grp5')), '42501',
  'I05 the customer cannot change the price kept on the order');
UPDATE public.product_price SET price = 18000 WHERE id_business = 901 AND id_product = 5001;   -- the owner raised the price meanwhile
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)', :'grp5'), 'PRICE_CHANGED',
  'I05 approving after the price changed is refused, nothing saved');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.approve_online_order_cloud(%L, jsonb_build_array(jsonb_build_object('id', %s, 'reason', 'price changed')))$$,
  :'grp5', (SELECT min(id) FROM public.reservation_order_pending WHERE id_business = 901 AND order_group = :'grp5')), 'I05 allowed: staff reject it');
-- the table itself: a row written past the functions with a price of its own gets the product's real price
INSERT INTO public.reservation_order_pending (id_business, order_group, order_type, id_product, quantity, id_customer, price_shown)
VALUES (901, gen_random_uuid(), 'takeaway', 5001, 1, atk.c(5), 1) RETURNING price_shown AS i05_forged \gset
SELECT is(:i05_forged::numeric, 18000::numeric, 'I05 a direct write cannot save a price of its own');
UPDATE public.product_price SET price = 15000 WHERE id_business = 901 AND id_product = 5001;

-- K11: a return shrinks a fixed discount by the bill's share (RETURN DISCOUNT RULE). Each fails on the code before 0086.
CREATE FUNCTION pg_temp.dsc(p_bill bigint) RETURNS text LANGUAGE sql AS
  $$ SELECT type || ' ' || value FROM public.reservation_discount WHERE id_business = 901 AND id_reservation = p_bill $$;
CREATE FUNCTION pg_temp.k11_bill(p_dishes int, p_type text, p_value bigint) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint; i int;
BEGIN
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  FOR i IN 1..p_dishes LOOP
    PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', v));
  END LOOP;
  IF p_type IS NOT NULL THEN
    PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.set_discount(%s, NULL, %L, %s)', v, p_type, p_value));
  END IF;
  PERFORM atk.val(atk.staff(901, 5003), format($q$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', %s, 5000, 'cash')$q$,
    v, pg_temp.bill(v, 'final_total')));
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.line(p_bill bigint, p_n int) RETURNS bigint LANGUAGE sql AS
  $$ SELECT id FROM public.reservation_order WHERE id_business = 901 AND id_reservation = p_bill AND NOT is_deleted
       AND parent_order_id IS NULL ORDER BY id OFFSET p_n - 1 LIMIT 1 $$;
CREATE FUNCTION pg_temp.ret(p_key uuid, p_bill bigint, p_line bigint) RETURNS text LANGUAGE sql AS
  $$ SELECT format($q$SELECT public.return_items(%L, %s, '[{"id_reservation_order": %s, "quantity": 1}]', true, 'cash', 'back')$q$,
       p_key, p_bill, p_line) $$;
-- 2 dishes at 15,000 with 10,000 off, paid 20,000
SELECT pg_temp.k11_bill(2, 'amount', 10000) AS k11 \gset
SELECT pg_temp.line(:k11, 1) AS k11l1 \gset
SELECT pg_temp.line(:k11, 2) AS k11l2 \gset
SELECT atk.refused(atk.staff(901, 5001), pg_temp.ret(gen_random_uuid(), :k11, :k11l1), 'NO_PERMISSION', 'K11 the waiter (no corrections) returns a dish');
SELECT atk.refused(atk.staff(902, 5003), pg_temp.ret(gen_random_uuid(), :k11, :k11l1), 'NOT_FOUND', 'K11 another business returns it');
SELECT is(atk.run(atk.staff(901, 5003), format('UPDATE public.reservation_discount SET value = 1 WHERE id_business = 901 AND id_reservation = %s', :k11)),
  '42501', 'K11 a login cannot change the discount itself');
SELECT is(atk.val(atk.staff(901, 5003), pg_temp.ret('dddddddd-0000-4000-8000-0000000000b1', :k11, :k11l1)) -> 'money_back' ->> 'refund', '10000.000',
  'K11 allowed: 1 of 2 dishes back gives back the 10,000 paid for it, not 15,000');
SELECT is(pg_temp.dsc(:k11) || ' / ' || pg_temp.bill(:k11, 'final_total') || ' / ' || pg_temp.bill(:k11, 'paid'), 'amount 5000.000 / 10000.000 / 10000.000',
  'K11 the discount is halved with the bill, which stays balanced');
SELECT is((SELECT (details -> 'discount')::text FROM public.log WHERE id_business = 901 AND table_name = 'reservation' AND record_id = :k11
            AND details ? 'return_items' ORDER BY id DESC LIMIT 1), '{"new_value": 5000.000, "old_value": 10000.000}', 'K11 the Log row names the discount change');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.ret('dddddddd-0000-4000-8000-0000000000b1', :k11, :k11l1), 'ok',
  'K11 "Try again" with the same key returns the first answer and shrinks nothing twice');
SELECT is(atk.val(atk.staff(901, 5003), pg_temp.ret(gen_random_uuid(), :k11, :k11l2)) -> 'money_back' ->> 'refund', '10000.000',
  'K11 allowed: the last dish back gives back its 10,000 (the bill is 0, the discount stays)');
SELECT is(pg_temp.dsc(:k11) || ' / ' || pg_temp.bill(:k11, 'final_total') || ' / ' || pg_temp.bill(:k11, 'paid'), 'amount 5000.000 / 0.000 / 0.000',
  'K11 everything back: all 20,000 paid came back, never more');
-- a percent discount is not touched: 2 dishes at 50% off, paid 15,000, 1 back gives 7,500
SELECT pg_temp.k11_bill(2, 'percent', 50) AS k11p \gset
SELECT is(atk.val(atk.staff(901, 5003), pg_temp.ret(gen_random_uuid(), :k11p, pg_temp.line(:k11p, 1))) -> 'money_back' ->> 'refund', '7500.000',
  'K11 allowed: a percent discount already shrinks with the bill');
SELECT is(pg_temp.dsc(:k11p), 'percent 50.000', 'K11 the percent discount is left as it was');
-- 1 IQD off 3 dishes: a third of 1 is 0.333 (3 digits after the point, MONEY IS A NUMBER RULE, 0244); a share that would
-- round to 0, which the table refuses, stays at 0.001
SELECT pg_temp.k11_bill(3, 'amount', 1) AS k11r \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.return_items(gen_random_uuid(), %s, '[{"id_reservation_order": %s, "quantity": 1},
  {"id_reservation_order": %s, "quantity": 1}]', true, 'cash', 'back')$$, :k11r, pg_temp.line(:k11r, 1), pg_temp.line(:k11r, 2)), 'K11 allowed: 2 of 3 dishes back in one call');
SELECT is(pg_temp.dsc(:k11r) || ' / ' || pg_temp.bill(:k11r, 'final_total') || ' / ' || pg_temp.bill(:k11r, 'paid'), 'amount 0.333 / 14999.667 / 14999.667',
  'K11 a discount keeps its share of the bill, 0.333 of 1');
-- a complaint first (refund_bill saves it as an amount discount), then a return: the kept dish never ends up free
SELECT pg_temp.k11_bill(2, NULL, NULL) AS k11c \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 20000, 'cash', 'cold food')$$, :k11c), 'K11 allowed: 20,000 back for a complaint');
SELECT is(atk.val(atk.staff(901, 5003), pg_temp.ret(gen_random_uuid(), :k11c, pg_temp.line(:k11c, 1))) -> 'money_back' ->> 'refund', '5000.000',
  'K11 after a complaint, 1 of 2 dishes back gives back 5,000 (before 0086: 10,000, and the kept dish cost nothing)');
SELECT is(atk.drift(), '', 'K11 every cache still matches its rows after the returns');

-- K12 CASH BACK RULE (0088): at closing, cash goes back only up to the cash paid on the bill. The refusals fail on the
-- code before 0088, where the waiter's fake card payment took 98,500 cash out of the drawer.
SELECT atk.allowed(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 200000, 5000)$$, 'K12 setup: 200,000 cash in the drawer');
CREATE FUNCTION pg_temp.k12_bill() RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5001), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5001), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', v));
  RETURN v;   -- one dish: 15,000
END $$;
CREATE FUNCTION pg_temp.pay(p_bill bigint, p_amount bigint, p_cur bigint, p_method text) RETURNS void LANGUAGE sql AS
  $$ SELECT atk.val(atk.staff(901, 5001), format($q$SELECT public.record_payment(gen_random_uuid(), %s, %s, %s, %L)$q$, p_bill, p_amount, p_cur, p_method)) $$;
CREATE FUNCTION pg_temp.drawer() RETURNS bigint LANGUAGE sql AS
  $$ SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000 $$;
-- the attack: a 100,000 card payment that never happened, then close
SELECT pg_temp.k12_bill() AS k12 \gset
SELECT pg_temp.pay(:k12, 100000, 5000, 'card');
SELECT pg_temp.drawer() AS k12d \gset
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.close_bill(gen_random_uuid(), %s)', :k12), 'CASH_BACK_TOO_BIG',
  'K12 a fake card overpayment is not handed back in cash at closing');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.close_bill(gen_random_uuid(), %s, p_refund_method => 'cash')$$, :k12),
  'CASH_BACK_TOO_BIG', 'K12 not when cash is chosen on purpose either');
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.close_bill(gen_random_uuid(), %s, p_refund_method => 'card')$$, :k12),
  'K12 allowed: the extra goes back to the card (a cancelled card deposit)');
SELECT is(pg_temp.drawer(), :k12d::bigint, 'K12 no cash left the drawer for money that came in by card');
-- a cash overpayment still gets its change in cash
SELECT pg_temp.k12_bill() AS k12c \gset
SELECT pg_temp.pay(:k12c, 20000, 5000, 'cash');
SELECT atk.allowed(atk.staff(901, 5001), format('SELECT public.close_bill(gen_random_uuid(), %s)', :k12c), 'K12 allowed: 20,000 cash on 15,000 gives 5,000 cash back');
SELECT is(pg_temp.drawer(), (:k12d + 15000)::bigint, 'K12 the drawer keeps exactly the 15,000 of the bill');
-- paid partly in cash: cash back up to that cash, never more
SELECT pg_temp.k12_bill() AS k12m \gset
SELECT pg_temp.pay(:k12m, 10000, 5000, 'cash');
SELECT pg_temp.pay(:k12m, 10000, 5000, 'card');
SELECT atk.allowed(atk.staff(901, 5001), format('SELECT public.close_bill(gen_random_uuid(), %s)', :k12m), 'K12 allowed: 5,000 back in cash out of 10,000 paid in cash');
SELECT pg_temp.k12_bill() AS k12n \gset
SELECT pg_temp.pay(:k12n, 2000, 5000, 'cash');
SELECT pg_temp.pay(:k12n, 18000, 5000, 'card');
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.close_bill(gen_random_uuid(), %s)', :k12n), 'CASH_BACK_TOO_BIG',
  'K12 5,000 back in cash when only 2,000 came in cash');
-- dollars in cash count as cash: $20 (26,200 IQD) on 15,000 gives 11,200 IQD back
SELECT pg_temp.k12_bill() AS k12u \gset
SELECT pg_temp.pay(:k12u, 20, 5001, 'cash');
SELECT atk.allowed(atk.staff(901, 5001), format('SELECT public.close_bill(gen_random_uuid(), %s)', :k12u), 'K12 allowed: dollars paid in cash, dinars back in cash');
SELECT is(atk.drift(), '', 'K12 every cache still matches its rows');

-- K13 (0092): return_items on an open bill removes the reservation_order and leaves reservation.paid.
-- Fails on the code before 0092, which inserted a refund of reservation.paid − reservation.final_total.
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS k13 \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5000,"quantity":1}]'')', :k13)) -> 'id_reservation_order' ->> 0 AS k13o \gset
SELECT pg_temp.pay(:k13, 100000, 5000, 'cash');
SELECT pg_temp.drawer() AS k13d \gset
SELECT is(atk.val(atk.staff(901, 5003), format($$SELECT public.return_items('dddddddd-0000-4000-8000-0000000000c1', %s,
  '[{"id_reservation_order": %s, "quantity": 1}]', true, 'cash', 'did not take it')$$, :k13, :k13o)) -> 'money_back' ->> 'refund', '0',
  'K13 allowed: returning the 1,500 cola on an open bill paid 100,000 gives nothing back');
SELECT is(pg_temp.bill(:k13, 'paid') || ' / ' || pg_temp.bill(:k13, 'final_total') || ' / ' || pg_temp.bill(:k13, 'is_discharged'),
  '100000.000 / 0.000 / false', 'K13 reservation.paid stays 100,000 and reservation.final_total is 0');
SELECT is((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :k13 AND type = 'refund'), 0::bigint,
  'K13 no reservation_transaction refund while the bill is open');
SELECT is(pg_temp.drawer(), :k13d::bigint, 'K13 the 100,000 stays in the drawer');
SELECT is((SELECT is_deleted FROM public.reservation_order WHERE id_business = 901 AND id = :k13o), true,
  'K13 the cola reservation_order is deleted');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.return_items('dddddddd-0000-4000-8000-0000000000c1', %s,
  '[{"id_reservation_order": %s, "quantity": 1}]', true, 'cash', 'did not take it')$$, :k13, :k13o), 'ok',
  'K13 the same key again changes nothing');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :k13),
  'K13 allowed: a 15,000 dish goes on the same open bill');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.close_bill(gen_random_uuid(), %s)', :k13),
  'K13 allowed: close_bill gives back only what is still above the total');
SELECT is(pg_temp.bill(:k13, 'paid') || ' / ' || pg_temp.bill(:k13, 'final_total'), '15000.000 / 15000.000',
  'K13 the closed bill is balanced at the dish');
SELECT is((SELECT amount FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :k13 AND type = 'refund'),
  -85000::numeric, 'K13 the refund is 85,000, not the 100,000 deposit');
SELECT is(pg_temp.drawer(), (:k13d - 85000)::bigint, 'K13 the drawer loses 85,000 only at closing');
-- a card deposit is not turned into cash by the return
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS k13c \gset
SELECT atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5000,"quantity":1}]'')', :k13c)) -> 'id_reservation_order' ->> 0 AS k13co \gset
SELECT pg_temp.pay(:k13c, 100000, 5000, 'card');
SELECT pg_temp.drawer() AS k13cd \gset
SELECT is(atk.val(atk.staff(901, 5003), format($$SELECT public.return_items(gen_random_uuid(), %s,
  '[{"id_reservation_order": %s, "quantity": 1}]', true, 'cash', 'did not take it')$$, :k13c, :k13co)) -> 'money_back' ->> 'refund', '0',
  'K13 allowed: a card deposit stays when the cola comes back');
SELECT is((SELECT count(*) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :k13c AND type = 'refund'), 0::bigint,
  'K13 no cash refund row for the card deposit');
SELECT is(pg_temp.drawer(), :k13cd::bigint, 'K13 the drawer is unchanged');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, p_refund_method => 'card')$$, :k13c),
  'K13 allowed: at closing the card deposit goes back to the card');
SELECT is(pg_temp.drawer(), :k13cd::bigint, 'K13 closing the card deposit takes no cash out');
SELECT is(atk.drift(), '', 'K13 every cache still matches its rows');

-- I09 CLOSED BILL RULE (0089): a closed bill never changes, also when its total would not move (a free line, 100% off,
-- refunded to 0). Each refusal fails on the code before 0089, where the stock came back and the bill changed.
CREATE FUNCTION pg_temp.i09_bill(p_product bigint) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5001), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5001), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":%s,"quantity":1}]'')', v, p_product));
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.i09_line(p_bill bigint, p_product bigint) RETURNS bigint LANGUAGE sql AS
  $$ SELECT id FROM public.reservation_order WHERE id_business = 901 AND id_reservation = p_bill AND id_product = p_product
       AND parent_order_id IS NULL AND NOT is_deleted ORDER BY id LIMIT 1 $$;
-- a comped bill: one cola at 100% off, closed at 0
SELECT pg_temp.i09_bill(5000) AS i09a \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.set_discount(%s, NULL, 'percent', 100)$$, :i09a), 'I09 setup: 100% off');
SELECT atk.allowed(atk.staff(901, 5001), format('SELECT public.close_bill(gen_random_uuid(), %s)', :i09a), 'I09 setup: closed at 0');
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.cancel_order_line(%s, false)', pg_temp.i09_line(:i09a, 5000)), 'BILL_CLOSED',
  'I09 the waiter cancels the comped cola after closing (put back)');
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.cancel_order_line(%s, true)', pg_temp.i09_line(:i09a, 5000)), 'BILL_CLOSED',
  'I09 or as wasted');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.set_discount(%s, NULL, 'amount', 777)$$, :i09a), 'BILL_CLOSED',
  'I09 the comped bill''s discount is rewritten after closing');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.return_items(gen_random_uuid(), %s, '[{"id_reservation_order": %s, "quantity": 1}]',
  true, 'cash', 'unopened, back to the fridge')$$, :i09a, pg_temp.i09_line(:i09a, 5000)), 'I09 allowed: the cola really comes back through return_items');
-- a complaint refunds the whole bill (refund_bill may change a closed bill); its cola still cannot be put back by a cancel
SELECT pg_temp.i09_bill(5000) AS i09b \gset
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 1500, 5000, 'cash')$$, :i09b), 'I09 setup: paid and closed');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.refund_bill(gen_random_uuid(), %s, 1500, 'cash', 'warm')$$, :i09b),
  'I09 allowed: a full complaint refund still changes the closed bill''s discount');
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.cancel_order_line(%s, false)', pg_temp.i09_line(:i09b, 5000)), 'BILL_CLOSED',
  'I09 the refunded bill''s cola is put back by a cancel');
-- an ordinary paid bill with a free cola (price 0): the free line cannot be cancelled after closing
SELECT atk.allowed(atk.owner(901), 'SELECT public.set_product_price(5000, 0)', 'I09 setup: the cola is free today');
SELECT pg_temp.i09_bill(5001) AS i09c \gset
SELECT atk.allowed(atk.staff(901, 5001), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5000,"quantity":1}]'')', :i09c), 'I09 setup: a free cola with the dish');
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000, 5000, 'cash')$$, :i09c), 'I09 setup: paid and closed');
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.cancel_order_line(%s, false)', pg_temp.i09_line(:i09c, 5000)), 'BILL_CLOSED',
  'I09 the free cola is cancelled after closing');
SELECT is(atk.drift(), '', 'I09 every cache still matches its rows');

-- K14 CHANGE GIVEN BACK RULE (0096): change is given back only for a cash payment. The refusals fail on the code before
-- 0096, where "$100 by card" with 116,000 IQD change closed a 15,000 bill and 116,000 cash left the drawer.
SELECT pg_temp.k12_bill() AS k14 \gset
SELECT pg_temp.drawer() AS k14d \gset
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.record_payment(gen_random_uuid(), %s, 100, 5001, 'card', 116000, 5000)$$, :k14),
  'CHANGE_NEEDS_CASH', 'K14 a card payment in dollars with dinar change in cash');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 100, 5001, 'card', 116000, 5000)$$, :k14),
  'CHANGE_NEEDS_CASH', 'K14 the same at closing');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.record_payment(gen_random_uuid(), %s, 100, 5001, 'transfer', 116000, 5000)$$, :k14),
  'CHANGE_NEEDS_CASH', 'K14 a transfer with change in cash');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'card', 5000)$$, :k14),
  'CHANGE_NEEDS_CASH', 'K14 a card payment with change in the same currency');
SELECT is(pg_temp.drawer(), :k14d::bigint, 'K14 no cash left the drawer');
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20, 5001, 'cash', 11200, 5000)$$, :k14),
  'K14 allowed: $20 cash with 11,200 IQD change');
SELECT is(pg_temp.drawer(), (:k14d - 11200)::bigint, 'K14 the dinar drawer gives the 11,200 change');
SELECT atk.allowed(atk.staff(901, 5001), format('SELECT public.close_bill(gen_random_uuid(), %s)', :k14), 'K14 allowed: the bill closes');
SELECT pg_temp.k12_bill() AS k14b \gset
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 5000)$$, :k14b),
  'K14 allowed: 20,000 cash with 5,000 change, saved as one 15,000 payment');
SELECT pg_temp.k12_bill() AS k14c \gset
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.record_payment(gen_random_uuid(), %s, 16000, 5000, 'card', 0, NULL, 0, true)$$, :k14c),
  'K14 allowed: a card payment with "keep the change" (a card tip, no change)');
SELECT is(atk.drift(), '', 'K14 every cache still matches its rows');

-- I10 LEAVING RULE (0098, cloud): a customer who leaves the table does not keep ordering for it. Fails on the code before
-- 0098, where Sara's waiting order stayed pending and staff approved it onto the table she had left. Two fresh bills; c5
-- is seated nowhere.
SELECT (atk.val(atk.owner(901), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS i10x \gset
SELECT (atk.val(atk.owner(901), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS i10y \gset
CREATE FUNCTION pg_temp.i10_join(p_bill bigint) RETURNS text LANGUAGE sql AS $$
  SELECT atk.run(atk.cust(atk.c(5)), format('SELECT public.join_reservation(901, %s, %L)', p_bill,
    (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = p_bill))) $$;
CREATE FUNCTION pg_temp.i10_order(p_product bigint, p_qty int) RETURNS uuid LANGUAGE sql AS $$
  SELECT (atk.val(atk.cust(atk.c(5)), format($q$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product": %s, "quantity": %s}]', 'on_site', NULL, NULL)$q$,
    p_product, p_qty)) ->> 'order_group')::uuid $$;
CREATE FUNCTION pg_temp.i10_status(p_group uuid) RETURNS text LANGUAGE sql AS $$
  SELECT string_agg(DISTINCT status::text, ',') FROM public.reservation_order_pending WHERE id_business = 901 AND order_group = p_group $$;
SELECT is(pg_temp.i10_join(:i10x), 'ok', 'I10 setup: Sara joins table X');
SELECT pg_temp.i10_order(5001, 3) AS i10a \gset
SELECT atk.allowed(atk.cust(atk.c(5)), 'SELECT public.leave_table(901)', 'I10 setup: Sara taps Leave table');
SELECT is(pg_temp.i10_status(:'i10a'), 'expired', 'I10 her waiting order expired when she left');
SELECT atk.refused(atk.owner(901), format($q$SELECT public.approve_online_order_cloud(%L, '[]')$q$, :'i10a'), 'ORDER_NOT_PENDING',
  'I10 staff cannot approve it onto the table she left');
SELECT is(pg_temp.bill(:i10x, 'final_total'), '0.000', 'I10 the table''s bill did not change');
-- joining another table ends the old join the same way
SELECT is(pg_temp.i10_join(:i10x), 'ok', 'I10 setup: Sara sits at table X again');
SELECT pg_temp.i10_order(5001, 1) AS i10b \gset
SELECT is(pg_temp.i10_join(:i10y), 'ok', 'I10 setup: Sara moves to table Y');
SELECT is(pg_temp.i10_status(:'i10b'), 'expired', 'I10 her order for table X expired when she moved');
-- an order already on the bill (approved on the shop PC, the cloud not told yet) stays, and closing the bill approves it
SELECT pg_temp.i10_order(5000, 1) AS i10c \gset
SELECT public.approve_online_order(901, 5003, (SELECT jsonb_agg(jsonb_build_object('id_pending', id, 'id_product', id_product, 'quantity', quantity,
  'price_shown', price_shown)) FROM public.reservation_order_pending WHERE id_business = 901 AND order_group = :'i10c'::uuid), 'on_site', atk.c(5),
  :i10y, NULL, NULL, NULL) IS NOT NULL AS i10on \gset
SELECT atk.allowed(atk.cust(atk.c(5)), 'SELECT public.leave_table(901)', 'I10 setup: Sara leaves after her cola is on the bill');
SELECT is(pg_temp.i10_status(:'i10c'), 'pending', 'I10 an order already on the bill is not expired by leaving');
SELECT atk.allowed(atk.owner(901), format($q$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', %s, 5000, 'cash')$q$, :i10y,
  (SELECT final_total - paid FROM public.reservation WHERE id_business = 901 AND id = :i10y)), 'I10 setup: table Y pays and closes');
SELECT is(pg_temp.i10_status(:'i10c'), 'approved', 'I10 closing the bill marks it approved, as before');
SELECT is(atk.drift(), '', 'I10 every cache still matches its rows');

-- I11 GIFT WISH RULE (0103, cloud): a gifter who leaves the table gives back the gift staff have not approved yet. Fails on
-- the code before 0103, where approving it billed the table the gifter had left.
SELECT (atk.val(atk.owner(901), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS i11x \gset
SELECT (atk.val(atk.owner(901), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS i11y \gset
SELECT 'dddddddd-0000-4000-8000-0000000000a8'::uuid AS i11g \gset
SELECT atk.allowed(atk.cust(:'i11g'), $q$SELECT public.register_customer('Omar', 'omar')$q$, 'I11 setup: Omar signs up');
SELECT is(pg_temp.i10_join(:i11x), 'ok', 'I11 setup: Sara sits at table X');
SELECT (atk.val(atk.cust(atk.c(5)), 'SELECT public.create_gift_wish(901, 5001)') ->> 'id')::bigint AS i11w \gset
CREATE FUNCTION pg_temp.i11_omar(p_sql text) RETURNS text LANGUAGE sql AS $$ SELECT atk.run(atk.cust('dddddddd-0000-4000-8000-0000000000a8'), p_sql) $$;
SELECT is(pg_temp.i11_omar(format('SELECT public.join_reservation(901, %s, %L)', :i11y,
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = :i11y))), 'ok', 'I11 setup: Omar sits at table Y');
SELECT is(pg_temp.i11_omar(format('SELECT public.gift_wish(901, %s)', :i11w)), 'ok', 'I11 setup: Omar gifts Sara''s dessert');
SELECT is(pg_temp.i11_omar('SELECT public.leave_table(901)'), 'ok', 'I11 setup: Omar taps Leave table');
SELECT is((SELECT status::text || ' / ' || COALESCE(id_reservation_gifter::text, 'no gifter') FROM public.reservation_order_pending
            WHERE id_business = 901 AND id = :i11w), 'pending / no gifter', 'I11 the gift went back to an open wish when Omar left');
SELECT atk.refused(atk.owner(901), format($q$SELECT public.approve_online_order_cloud((SELECT order_group FROM public.reservation_order_pending
  WHERE id_business = 901 AND id = %s), '[]')$q$, :i11w), 'ORDER_NOT_PENDING', 'I11 staff cannot approve it onto the table Omar left');
SELECT is(pg_temp.bill(:i11y, 'final_total'), '0.000', 'I11 table Y''s bill did not change');
-- an approved gift stays approved when the gifter leaves
SELECT is(pg_temp.i11_omar(format('SELECT public.join_reservation(901, %s, %L)', :i11y,
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = :i11y))), 'ok', 'I11 setup: Omar comes back to table Y');
SELECT is(pg_temp.i11_omar(format('SELECT public.gift_wish(901, %s)', :i11w)), 'ok', 'I11 setup: Omar gifts it again');
SELECT atk.allowed(atk.owner(901), format($q$SELECT public.approve_online_order_cloud((SELECT order_group FROM public.reservation_order_pending
  WHERE id_business = 901 AND id = %s), '[]')$q$, :i11w), 'I11 allowed: staff approve the gift onto table Y');
SELECT is(pg_temp.i11_omar('SELECT public.leave_table(901)'), 'ok', 'I11 setup: Omar leaves after it was approved');
SELECT is((SELECT status::text FROM public.reservation_order_pending WHERE id_business = 901 AND id = :i11w), 'approved',
  'I11 an approved gift stays approved and billed');
SELECT is(atk.drift(), '', 'I11 every cache still matches its rows');

-- I12 SEND ORDER RULE (0107): the waiter's "Send" puts every chosen item on the bill in one transaction, or none of them,
-- so the kitchen gets one ticket for the order, not one per item. Fails on the code before 0107, which had no send_order.
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS i12 \gset
SELECT atk.val(atk.staff(901, 5001), format($$SELECT public.send_order('f0000000-0000-4000-8000-0000000000c1', %s,
  '[{"id_product":5001,"quantity":1,"note":"no onion","customer_number":2},{"id_product":5000,"quantity":2}]')$$, :i12)) AS i12out \gset
SELECT is((SELECT count(*) FROM public.reservation_order WHERE id_business = 901 AND id_reservation = :i12 AND parent_order_id IS NULL),
  2::bigint, 'I12 allowed: one send puts the dish and the colas on the bill');
SELECT is((SELECT id_product || '/' || quantity || '/' || note || '/' || customer_number || '/' || price_sell FROM public.reservation_order
            WHERE id_business = 901 AND id = (:'i12out'::jsonb -> 'id_reservation_order' ->> 0)::bigint), '5001/1.000/no onion/2/15000.000',
  'I12 the reply gives each item''s line in the order sent, with its note, person and the database''s price');
SELECT is((SELECT id_product FROM public.reservation_order WHERE id_business = 901 AND id_reservation = :i12 ORDER BY id LIMIT 1), 5000::bigint,
  'I12 the items are saved in product-id order, so two sends always lock their products in the same order');
-- "Try again" after a lost reply: the same lines back, nothing saved twice; the same key with other items is refused
SELECT is(atk.val(atk.staff(901, 5001), format($$SELECT public.send_order('f0000000-0000-4000-8000-0000000000c1', %s,
  '[{"id_product":5001,"quantity":1,"note":"no onion","customer_number":2},{"id_product":5000,"quantity":2}]')$$, :i12)), :'i12out'::jsonb,
  'I12 a retry returns the first reply');
SELECT is((SELECT count(*) FROM public.reservation_order WHERE id_business = 901 AND id_reservation = :i12 AND parent_order_id IS NULL),
  2::bigint, 'I12 the retry saved nothing');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.send_order('f0000000-0000-4000-8000-0000000000c1', %s,
  '[{"id_product":5000,"quantity":1}]')$$, :i12), 'REQUEST_KEY_REUSED', 'I12 the same key with other items');
-- one refused item refuses the whole send: the cola and the dish before it are not saved either
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.send_order(gen_random_uuid(), %s,
  '[{"id_product":5001,"quantity":1},{"id_product":5000,"quantity":1},{"id_product":5000,"quantity":999}]')$$, :i12),
  'INSUFFICIENT_STOCK', 'I12 a send with one item out of stock saves nothing');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.send_order(gen_random_uuid(), %s,
  '[{"id_product":5000,"quantity":1},{"id_product":424242,"quantity":1}]')$$, :i12), 'NOT_FOUND', 'I12 a send with one unknown product saves nothing');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.send_order(gen_random_uuid(), %s,
  '[{"id_product":5000,"quantity":1},{"id_product":5000,"quantity":0}]')$$, :i12), 'NEGATIVE_VALUE', 'I12 a send with one zero quantity saves nothing');
-- a list that is not a list of items is refused with a clear code, never a raw cast error
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.send_order(gen_random_uuid(), %s, %L)', :i12, v), 'INVALID_VALUE',
  'I12 refuses the list ' || COALESCE(v, 'NULL'))
  FROM unnest(ARRAY[NULL, '[]', '{}', '"x"', '[1]', '[{}]', '[{"id_product":5000}]', '[{"quantity":1}]', '[{"id_product":5000,"quantity":"2"}]',
                    '[{"id_product":"abc","quantity":1}]', '[{"id_product":-5000,"quantity":1}]', '[{"id_product":5000.5,"quantity":1}]',
                    '[{"id_product":5000,"quantity":1,"note":7}]', '[{"id_product":5000,"quantity":1,"customer_number":1.5}]',
                    '[{"id_product":5000,"quantity":1,"customer_number":"two"}]', '[{"id_product":5000,"quantity":null}]']) v;
-- MINIMUM INPUT RULE: a price, cost or batch slipped into an item is never read
SELECT atk.val(atk.staff(901, 5001), format($$SELECT public.send_order(gen_random_uuid(), %s,
  '[{"id_product":5000,"quantity":1,"price_sell":1,"price_buy":0,"id_product_finish":5000,"id_staff":5003}]')$$, :i12)) AS i12x \gset
SELECT is((SELECT (ro.price_sell = pp.price) || '/' || (ro.price_buy = pf.cost_base) || '/' || ro.id_staff FROM public.reservation_order ro
              JOIN public.product_finish pf ON pf.id_business = ro.id_business AND pf.id = ro.id_product_finish
              JOIN public.product_price pp ON pp.id_business = ro.id_business AND pp.id_product = ro.id_product
            WHERE ro.id_business = 901 AND ro.id = (:'i12x'::jsonb -> 'id_reservation_order' ->> 0)::bigint), 'true/true/5001',
  'I12 the price, the batch''s own cost and the staff member come from the database and the login');
SELECT is(atk.drift(), '', 'I12 every cache still matches its rows');

-- I13 GIFT WISH RULE (0108, cloud): a gifter who deletes the account keeps the gift already on a bill (approved on the shop
-- PC, the cloud not told yet); one not on a bill goes back to open. Fails on the code before 0108, where the gift on the bill
-- lost its gifter and Ali could gift it again while Omar's table paid for it.
SELECT (atk.val(atk.owner(901), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS i13x \gset
SELECT (atk.val(atk.owner(901), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS i13y \gset
SELECT (atk.val(atk.owner(901), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS i13z \gset
CREATE FUNCTION pg_temp.i13_join(p_who uuid, p_bill bigint) RETURNS text LANGUAGE sql AS $$
  SELECT atk.run(atk.cust(p_who), format('SELECT public.join_reservation(901, %s, %L)', p_bill,
    (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = p_bill))) $$;
CREATE FUNCTION pg_temp.i13_gifter(p_wish bigint) RETURNS text LANGUAGE sql AS $$
  SELECT status::text || ' / ' || COALESCE(id_customer_gifter::text, 'no gifter') FROM public.reservation_order_pending
   WHERE id_business = 901 AND id = p_wish $$;
SELECT 'dddddddd-0000-4000-8000-0000000000a9'::uuid AS i13o \gset
SELECT 'dddddddd-0000-4000-8000-0000000000aa'::uuid AS i13a \gset
SELECT 'dddddddd-0000-4000-8000-0000000000ab'::uuid AS i13n \gset
SELECT 'dddddddd-0000-4000-8000-0000000000ac'::uuid AS i13s \gset
SELECT atk.allowed(atk.cust(:'i13o'), $q$SELECT public.register_customer('Omar B', 'omarb')$q$, 'I13 setup: Omar signs up');
SELECT atk.allowed(atk.cust(:'i13a'), $q$SELECT public.register_customer('Ali', 'ali')$q$, 'I13 setup: Ali signs up');
SELECT atk.allowed(atk.cust(:'i13n'), $q$SELECT public.register_customer('Nour', 'nour')$q$, 'I13 setup: Nour signs up');
SELECT atk.allowed(atk.cust(:'i13s'), $q$SELECT public.register_customer('Sara B', 'sarab')$q$, 'I13 setup: Sara signs up');
SELECT is(pg_temp.i13_join(:'i13s', :i13x), 'ok', 'I13 setup: Sara sits at table X');
SELECT is(pg_temp.i13_join(:'i13n', :i13x), 'ok', 'I13 setup: Nour sits at table X');
SELECT (atk.val(atk.cust(:'i13s'), 'SELECT public.create_gift_wish(901, 5001)') ->> 'id')::bigint AS i13w \gset
SELECT (atk.val(atk.cust(:'i13n'), 'SELECT public.create_gift_wish(901, 5001)') ->> 'id')::bigint AS i13v \gset
SELECT is(pg_temp.i13_join(:'i13o', :i13y), 'ok', 'I13 setup: Omar sits at table Y');
SELECT is(atk.run(atk.cust(:'i13o'), format('SELECT public.gift_wish(901, %s)', :i13w)), 'ok', 'I13 setup: Omar gifts Sara''s dessert');
SELECT is(atk.run(atk.cust(:'i13o'), format('SELECT public.gift_wish(901, %s)', :i13v)), 'ok', 'I13 setup: Omar gifts Nour''s dessert');
-- the shop PC approves Sara's gift onto table Y; the cloud is not told yet (its wish stays pending)
SELECT public.approve_online_order(901, 5003, (SELECT jsonb_agg(jsonb_build_object('id_pending', id, 'id_product', id_product,
  'quantity', quantity, 'note', note, 'price_shown', price_shown)) FROM public.reservation_order_pending WHERE id_business = 901 AND id = :i13w),
  'on_site', :'i13o'::uuid, :i13y, NULL, NULL, :i13x) IS NOT NULL AS i13on \gset
SELECT pg_temp.bill(:i13y, 'final_total') AS i13total \gset
SELECT atk.allowed(atk.cust(:'i13o'), 'SELECT public.delete_customer_account()', 'I13 setup: Omar deletes his account');
SELECT is(pg_temp.i13_gifter(:i13w), 'pending / ' || :'i13o', 'I13 the gift already on table Y keeps Omar as its gifter');
SELECT is(pg_temp.i13_gifter(:i13v), 'pending / no gifter', 'I13 the gift not on a bill yet goes back to open');
SELECT is(pg_temp.i13_join(:'i13a', :i13z), 'ok', 'I13 setup: Ali sits at table Z');
SELECT atk.refused(atk.cust(:'i13a'), format('SELECT public.gift_wish(901, %s)', :i13w), 'WISH_TAKEN',
  'I13 Ali cannot gift the dessert Omar''s table already pays for');
SELECT is(atk.run(atk.cust(:'i13a'), format('SELECT public.gift_wish(901, %s)', :i13v)), 'ok', 'I13 allowed: Ali gifts the open one');
SELECT is(pg_temp.bill(:i13y, 'final_total'), :'i13total', 'I13 table Y''s bill did not change');
SELECT is(atk.drift(), '', 'I13 every cache still matches its rows');

-- I14 GIFT WISH RULE (0110, cloud): a gift already on the gifter's bill (approved on the shop PC, the cloud not told yet)
-- keeps its gifter when a bill closes. Closing the gifter's bill marks it approved WITH the gifter; closing the wisher's bill
-- first leaves it waiting for the gifter's bill. A gift not on a bill still goes back to open. Fails on the code before 0110,
-- where the gifter was cleared first (approved with no gifter), and the wisher's bill closing expired a gift already paid for.
CREATE FUNCTION pg_temp.i14_bill() RETURNS bigint LANGUAGE sql AS $$
  SELECT (atk.val(atk.owner(901), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint $$;
CREATE FUNCTION pg_temp.i14_close(p_bill bigint) RETURNS text LANGUAGE sql AS $$
  SELECT atk.run(atk.owner(901), CASE WHEN r.final_total - r.paid > 0
    THEN format($q$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', %s, 5000, 'cash')$q$, p_bill, r.final_total - r.paid)
    ELSE format('SELECT public.close_bill(gen_random_uuid(), %s)', p_bill) END)
  FROM public.reservation r WHERE r.id_business = 901 AND r.id = p_bill $$;
CREATE FUNCTION pg_temp.i14_person(p_n int, p_bill bigint) RETURNS uuid LANGUAGE plpgsql AS $$
DECLARE v uuid := ('dddddddd-0000-4000-8000-0000000000c' || p_n)::uuid;
BEGIN
  PERFORM atk.val(atk.cust(v), format($q$SELECT public.register_customer('P%s', 'p14%s')$q$, p_n, p_n));
  PERFORM atk.val(atk.cust(v), format('SELECT public.join_reservation(901, %s, %L)', p_bill,
    (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = p_bill)));
  RETURN v;
END $$;
CREATE FUNCTION pg_temp.i14_wish(p_wisher uuid, p_gifter uuid, p_gifter_bill bigint, p_on_bill boolean) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE w bigint;
BEGIN
  w := (atk.val(atk.cust(p_wisher), 'SELECT public.create_gift_wish(901, 5001)') ->> 'id')::bigint;
  PERFORM atk.val(atk.cust(p_gifter), format('SELECT public.gift_wish(901, %s)', w));
  IF p_on_bill THEN   -- the shop PC approves it onto the gifter's bill; the cloud is not told (the wish stays pending)
    PERFORM public.approve_online_order(901, 5003, (SELECT jsonb_agg(jsonb_build_object('id_pending', id, 'id_product', id_product,
      'quantity', quantity, 'note', note, 'price_shown', price_shown)) FROM public.reservation_order_pending WHERE id_business = 901 AND id = w),
      'on_site', p_gifter, p_gifter_bill, NULL, NULL,
      (SELECT id_reservation FROM public.reservation_order_pending WHERE id_business = 901 AND id = w));
  END IF;
  RETURN w;
END $$;
-- the gifter's bill closes first
SELECT pg_temp.i14_bill() AS i14x \gset
SELECT pg_temp.i14_bill() AS i14y \gset
SELECT pg_temp.i14_person(1, :i14x) AS i14s \gset
SELECT pg_temp.i14_person(2, :i14x) AS i14n \gset
SELECT pg_temp.i14_person(3, :i14y) AS i14o \gset
SELECT pg_temp.i14_wish(:'i14s', :'i14o', :i14y, true) AS i14w \gset
SELECT pg_temp.i14_wish(:'i14n', :'i14o', :i14y, false) AS i14v \gset
SELECT is(pg_temp.i14_close(:i14y), 'ok', 'I14 setup: Omar''s table pays and closes');
SELECT is(pg_temp.i13_gifter(:i14w), 'approved / ' || :'i14o', 'I14 the gift on Omar''s bill is approved with Omar as its gifter');
SELECT is(pg_temp.i13_gifter(:i14v), 'pending / no gifter', 'I14 the gift not on a bill goes back to open');
-- the wisher's bill closes first
SELECT pg_temp.i14_bill() AS i14x2 \gset
SELECT pg_temp.i14_bill() AS i14y2 \gset
SELECT pg_temp.i14_person(4, :i14x2) AS i14s2 \gset
SELECT pg_temp.i14_person(5, :i14y2) AS i14o2 \gset
SELECT pg_temp.i14_wish(:'i14s2', :'i14o2', :i14y2, true) AS i14u \gset
SELECT is(pg_temp.i14_close(:i14x2), 'ok', 'I14 setup: the wisher''s table closes first');
SELECT is(pg_temp.i13_gifter(:i14u), 'pending / ' || :'i14o2', 'I14 a gift already paid on the gifter''s bill is not expired');
SELECT is(pg_temp.i14_close(:i14y2), 'ok', 'I14 setup: then the gifter''s table pays and closes');
SELECT is(pg_temp.i13_gifter(:i14u), 'approved / ' || :'i14o2', 'I14 then it is approved with its gifter');
SELECT is(atk.drift(), '', 'I14 every cache still matches its rows');

-- I15 INPUT SIZE RULE (0112): one "Send" has at most 1,000 different items. Why: send_order holds the business lock while it
-- saves, so one huge send would freeze every other tablet of the shop. 1,001 items are refused and nothing is saved;
-- 1,000 are saved. Fails on the code before 0112, which saved any number.
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS i15 \gset
CREATE FUNCTION pg_temp.i15_items(p_n int) RETURNS text LANGUAGE sql AS $$
  SELECT jsonb_agg(jsonb_build_object('id_product', 5001, 'quantity', 1))::text FROM generate_series(1, p_n) $$;
SELECT atk.refused(atk.staff(901, 5001), format('SELECT public.send_order(gen_random_uuid(), %s, %L)', :i15, pg_temp.i15_items(1001)),
  'INVALID_VALUE', 'I15 a send with 1,001 items saves nothing');
SELECT atk.allowed(atk.staff(901, 5001), format('SELECT public.send_order(gen_random_uuid(), %s, %L)', :i15, pg_temp.i15_items(1000)),
  'I15 allowed: a send with 1,000 items');
SELECT is((SELECT count(*) FROM public.reservation_order WHERE id_business = 901 AND id_reservation = :i15), 1000::bigint,
  'I15 the 1,000 items are on the bill');
SELECT is(atk.drift(), '', 'I15 every cache still matches its rows');

-- I16 DEBT REFUSAL CODES (0130, CLEAR ERRORS): cancelling or moving a debt that was partly paid, or changing a removed
-- customer's debt, is refused by the table rules; the cashier gets its own code, never a bare check error (23514, "Something
-- went wrong"), and nothing is saved. Business 903: Ahmed (customer 5000) owes bill 5000's 1,500 and paid 1,000 of it.
SELECT atk.val(atk.owner(903), $$SELECT public.find_or_create_business_customer('Omar', NULL)$$) ->> 'id' AS omar \gset
SELECT atk.allowed(atk.owner(903), 'SELECT public.close_bill(gen_random_uuid(), 5000, ''debt'', NULL, NULL, NULL, 0, NULL, 0, false, 5000)',
  'I16 setup: bill 5000 closed on Ahmed''s tab');
SELECT atk.allowed(atk.owner(903), 'SELECT public.record_debt_payment(gen_random_uuid(), 5000, 5000, 1000, 5000, ''cash'')', 'I16 setup: Ahmed pays 1,000');
SELECT id AS debt_row FROM public.reservation_transaction WHERE id_business = 903 AND id_reservation = 5000 AND type = 'debt' \gset
SELECT id AS pay_row FROM public.reservation_transaction WHERE id_business = 903 AND id_reservation = 5000 AND type = 'debt_payment' \gset
SELECT atk.refused(atk.owner(903), format('SELECT public.cancel_transaction(%s, ''wrong customer'')', :debt_row), 'DEBT_ALREADY_PAID',
  'I16 cancel a debt Ahmed already partly paid');
SELECT atk.refused(atk.owner(903), format('SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, %s, NULL, NULL, NULL, ''wrong customer'')',
  :debt_row, :omar), 'DEBT_ALREADY_PAID', 'I16 move a debt Ahmed already partly paid to Omar');
-- the way the message points: cancel the payment first, then the move works
SELECT atk.allowed(atk.owner(903), format('SELECT public.cancel_transaction(%s, ''paid on the wrong tab'')', :pay_row), 'I16 cancel Ahmed''s payment first');
SELECT atk.allowed(atk.owner(903), format('SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, %s, NULL, NULL, NULL, ''wrong customer'')',
  :debt_row, :omar), 'I16 then the debt moves to Omar');
SELECT is((SELECT string_agg(name || ':' || debt, ' ' ORDER BY name) FROM public.business_customer WHERE id_business = 903 AND id IN (5000, :omar)),
  'Ahmed:0.000 Omar:1500.000', 'I16 Ahmed owes nothing, Omar owes 1,500');
-- a removed customer: Omar pays it all, is removed, then his payment is cancelled
SELECT atk.allowed(atk.owner(903), format('SELECT public.record_debt_payment(gen_random_uuid(), %s, 5000, 1500, 5000, ''cash'')', :omar), 'I16 setup: Omar pays 1,500');
SELECT atk.allowed(atk.owner(903), format('SELECT public.update_business_customer(%s, ''Omar'', NULL, NULL, false, true)', :omar), 'I16 setup: Omar is removed');
SELECT atk.refused(atk.owner(903), format('SELECT public.cancel_transaction(%s, ''bounced'')',
  (SELECT max(id) FROM public.reservation_transaction WHERE id_business = 903 AND type = 'debt_payment' AND id_business_customer = :omar)),
  'CUSTOMER_REMOVED', 'I16 cancel a removed customer''s payment');
SELECT is(atk.drift(), '', 'I16 every cache still matches its rows');

-- I17 PAID DEBT STAYS (0140): Omar's dinner (bill 5001) was put on Ahmed's tab by mistake; Ahmed also owes his own bill
-- 5000 and paid 1,000 on bill 5001. Moving bill 5001's debt to Omar is refused until the cashier cancels that payment:
-- before 0140 the move was saved (Ahmed's total stayed above 0), his 1,000 stayed on a bill he no longer owed, and his own
-- bill 5000 kept showing 1,500 owed. Business 902 (no join needed: Ahmed and Omar have no app account).
SELECT atk.val(atk.owner(902), $$SELECT public.find_or_create_business_customer('Omar', NULL)$$) ->> 'id' AS omar2 \gset
SELECT atk.allowed(atk.owner(902), 'SELECT public.close_bill(gen_random_uuid(), 5000, ''debt'', NULL, NULL, NULL, 0, NULL, 0, false, 5000)',
  'I17 setup: Ahmed''s own bill 5000 on his tab');
SELECT atk.allowed(atk.owner(902), 'SELECT public.close_bill(gen_random_uuid(), 5001, ''debt'', NULL, NULL, NULL, 0, NULL, 0, false, 5000)',
  'I17 setup: Omar''s bill 5001 on Ahmed''s tab by mistake');
SELECT atk.allowed(atk.owner(902), 'SELECT public.record_debt_payment(gen_random_uuid(), 5000, 5001, 1000, 5000, ''cash'')', 'I17 setup: Ahmed pays 1,000 on bill 5001');
SELECT id AS debt2 FROM public.reservation_transaction WHERE id_business = 902 AND id_reservation = 5001 AND type = 'debt' \gset
SELECT id AS pay2 FROM public.reservation_transaction WHERE id_business = 902 AND id_reservation = 5001 AND type = 'debt_payment' \gset
SELECT atk.refused(atk.owner(902), format('SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, %s, NULL, NULL, NULL, ''wrong customer'')',
  :debt2, :omar2), 'DEBT_ALREADY_PAID', 'I17 moving a partly paid debt while Ahmed owes another bill: refused, nothing saved');
-- the order the message asks for: cancel the payment, move the debt, record the payment again on Ahmed's own bill
SELECT atk.allowed(atk.owner(902), format('SELECT public.cancel_transaction(%s, ''paid on the wrong bill'')', :pay2), 'I17 cancel Ahmed''s payment on bill 5001');
SELECT atk.allowed(atk.owner(902), format('SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, %s, NULL, NULL, NULL, ''wrong customer'')',
  :debt2, :omar2), 'I17 then the debt moves to Omar');
SELECT atk.allowed(atk.owner(902), 'SELECT public.record_debt_payment(gen_random_uuid(), 5000, 5000, 1000, 5000, ''cash'')', 'I17 Ahmed''s 1,000 recorded on his own bill');
SELECT is(public.fn_bill_open_debt(902, 5000, 5000) || '/' || public.fn_bill_open_debt(902, 5001, 5000) || '/' || public.fn_bill_open_debt(902, 5001, :omar2)
  || '/' || (SELECT debt FROM public.business_customer WHERE id_business = 902 AND id = 5000), '500.000/0.000/1500.000/500.000',
  'I17 every bill adds up: Ahmed owes 500 on his own bill and nothing on Omar''s, Omar owes 1,500, Ahmed''s total 500');
SELECT atk.allowed(atk.owner(902), 'SELECT public.record_debt_payment(gen_random_uuid(), 5000, 5000, 500, 5000, ''cash'')', 'I17 Ahmed pays the rest in full');
-- money back still lowers a partly paid debt by what is still owed on it (MONEY BACK step 1 stays within the bill)
SELECT atk.allowed(atk.owner(902), format('SELECT public.record_debt_payment(gen_random_uuid(), %s, 5001, 600, 5000, ''cash'')', :omar2), 'I17 setup: Omar pays 600');
SELECT atk.allowed(atk.owner(902), 'SELECT public.refund_bill(gen_random_uuid(), 5001, 1500, ''cash'', ''complaint'')', 'I17 a full refund on Omar''s partly paid bill');
SELECT is(public.fn_bill_open_debt(902, 5001, :omar2), 0::numeric, 'I17 the refund took off only what Omar still owed, never below 0');
SELECT is(atk.drift(), '', 'I17 every cache still matches its rows');

-- I18 ONE LINE PER APP DISH (0265; replaced 0218, cloud): an app dish goes on a bill once. A line
-- staff took off counts as placed: approving the dish again (the shop PC's APPROVAL CHECK, a retry) adds nothing and keeps its
-- bill. Fails on the code before 0265, where the cancelled line did not count and the dish was put back and cooked again. An
-- order whose line was taken off and still waits (only lines made before 2026-12-07): closing the table says it was not served
-- (expired), never approved. Two lines of one order are still refused by the table itself.
CREATE FUNCTION pg_temp.i18_on(p_group uuid, p_bill bigint) RETURNS bigint LANGUAGE sql AS $$   -- as the shop PC does it: the cloud is not told
  SELECT (public.approve_online_order(901, 5003, (SELECT jsonb_agg(jsonb_build_object('id_pending', id, 'id_product', id_product, 'quantity', quantity,
    'price_shown', price_shown)) FROM public.reservation_order_pending WHERE id_business = 901 AND order_group = p_group), 'on_site', atk.c(5),
    p_bill, NULL, NULL, NULL) ->> 'id_reservation')::bigint $$;
CREATE FUNCTION pg_temp.i18_lines(p_group uuid) RETURNS text LANGUAGE sql AS $$
  SELECT count(*) FILTER (WHERE NOT o.is_deleted) || ' on, ' || count(*) FILTER (WHERE o.is_deleted) || ' off' FROM public.reservation_order o
    JOIN public.reservation_order_pending p ON p.id_business = o.id_business AND p.id = o.id_reservation_order_pending
   WHERE o.id_business = 901 AND p.order_group = p_group $$;
CREATE FUNCTION pg_temp.i18_off(p_group uuid) RETURNS text LANGUAGE sql AS $$
  SELECT atk.run(atk.owner(901), format('SELECT public.cancel_order_line(%s, false)', (SELECT o.id FROM public.reservation_order o
    JOIN public.reservation_order_pending p ON p.id_business = o.id_business AND p.id = o.id_reservation_order_pending
   WHERE o.id_business = 901 AND p.order_group = p_group AND NOT o.is_deleted))) $$;
SELECT (atk.val(atk.owner(901), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS i18x \gset
SELECT is(pg_temp.i10_join(:i18x), 'ok', 'I18 setup: Sara sits at table X');
SELECT pg_temp.i10_order(5001, 1) AS i18a \gset
SELECT is(pg_temp.i18_on(:'i18a', :i18x), :i18x::bigint, 'I18 setup: her order is on the bill');
SELECT is(pg_temp.i18_off(:'i18a'), 'ok', 'I18 setup: and taken off');
SELECT is(pg_temp.i18_on(:'i18a', :i18x), :i18x::bigint, 'I18 approved again: the bill of its cancelled line');
SELECT is(pg_temp.i18_lines(:'i18a'), '0 on, 1 off', 'I18 nothing is added: the dish staff took off stays off');
SELECT is(pg_temp.i18_on(:'i18a', :i18x), :i18x::bigint, 'I18 a repeated approval');
SELECT is(pg_temp.i18_lines(:'i18a'), '0 on, 1 off', 'I18 still nothing');
SELECT pg_temp.i10_order(5001, 1) AS i18b \gset
SELECT is(pg_temp.i18_on(:'i18b', :i18x), :i18x::bigint, 'I18 setup: a second order stays on the bill');
-- a direct second line of the same order, past every function
SELECT throws_ok(format($q$INSERT INTO public.reservation_order (id_business, id_reservation, id_product, quantity, price_buy, price_sell, id_product_prep, id_menu, id_reservation_order_pending)
  SELECT id_business, id_reservation, id_product, quantity, price_buy, price_sell, id_product_prep, id_menu, id_reservation_order_pending
    FROM public.reservation_order o WHERE id_business = 901 AND NOT is_deleted AND id_reservation_order_pending IN
      (SELECT id FROM public.reservation_order_pending WHERE id_business = 901 AND order_group = %L)$q$, :'i18b'), '23505', NULL,
  'I18 the table refuses a second line of one app order');
-- its line taken off and still waiting when the table closes: not served
SELECT is(pg_temp.i10_status(:'i18a'), 'pending', 'I18 setup: it waits for staff');
SELECT is(pg_temp.i14_close(:i18x), 'ok', 'I18 setup: the table pays and closes');
SELECT is(pg_temp.i10_status(:'i18a'), 'expired', 'I18 the order on no bill: the bill was closed first');
SELECT is(pg_temp.i10_status(:'i18b'), 'approved', 'I18 the one on the bill: approved, as before');
-- the same when she leaves: an order whose line was taken off does not stay waiting at a table she left
SELECT (atk.val(atk.owner(901), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS i18y \gset
SELECT is(pg_temp.i10_join(:i18y), 'ok', 'I18 setup: Sara sits at table Y');
SELECT pg_temp.i10_order(5001, 1) AS i18c \gset
SELECT is(pg_temp.i18_on(:'i18c', :i18y), :i18y::bigint, 'I18 setup: on the bill');
SELECT is(pg_temp.i18_off(:'i18c'), 'ok', 'I18 setup: and taken off');
SELECT atk.allowed(atk.cust(atk.c(5)), 'SELECT public.leave_table(901)', 'I18 setup: Sara leaves');
SELECT is(pg_temp.i10_status(:'i18c'), 'expired', 'I18 it expired with her leaving');
-- GUARD: no function may ask "is this app order on a bill now" and count cancelled lines. Each function that looks a line up by
-- its app order says NOT is_deleted, or is listed here with its reason: fn_place_order_line asks "was a line ever made for this
-- dish" (ONE LINE PER APP DISH, 0265), so a cancelled one counts on purpose.
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
   AND p.prosrc ~ 'id_reservation_order_pending' AND p.prosrc !~ 'NOT (ro\.|o\.)?is_deleted'
   AND p.proname <> ALL (ARRAY['list_my_orders', 'fn_place_order_line'])), NULL, 'I18 every function that looks for an app order''s line skips cancelled ones');
SELECT is(atk.drift(), '', 'I18 every cache still matches its rows');

-- I19 (0223): every dish still waiting is the staff's to answer, whatever happened to the rest of its order. Example: the shop PC
-- put Sara's grill on the bill and told the cloud, and its database restarted before it told the cloud the salad and cake;
-- before, staff could answer neither ("handled already") and both waited 30 minutes to expire. An accepted one joins the order's
-- own bill: a second takeaway bill would make a second order in Sara's app
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order('dddddddd-0000-4000-8000-000000000019', 901,
  '[{"id_product":5001,"quantity":1},{"id_product":5001,"quantity":2},{"id_product":5001,"quantity":3}]', 'takeaway', 5000, NULL)$$, 'I19 setup: c5 orders three dishes');
SELECT order_group AS g19 FROM public.reservation_order_pending WHERE id_business = 901 AND id_customer = atk.c(5) ORDER BY id DESC LIMIT 1 \gset
SELECT (SELECT id FROM public.reservation_order_pending WHERE order_group = :'g19' ORDER BY id LIMIT 1) AS i19a,
       (SELECT id FROM public.reservation_order_pending WHERE order_group = :'g19' ORDER BY id OFFSET 1 LIMIT 1) AS i19b,
       (SELECT id FROM public.reservation_order_pending WHERE order_group = :'g19' ORDER BY id OFFSET 2 LIMIT 1) AS i19c \gset
-- the first went on a bill and the cloud heard it; the other two never reached the cloud
SELECT public.approve_online_order(901, 5003, jsonb_build_array(jsonb_build_object('id_pending', :i19a, 'id_product', 5001, 'quantity', 1, 'note', NULL,
  'price_shown', 15000)), 'takeaway', atk.c(5), NULL, NULL, NULL, NULL) ->> 'id_reservation' AS i19bill \gset
UPDATE public.reservation_order_pending SET status = 'approved', id_staff_approved = 5003, approved_at = now() WHERE id = :i19a;
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.approve_online_order_cloud(%L, jsonb_build_array(jsonb_build_object('id', %s, 'reason', 'no')))$$,
  :'g19', :i19a), 'ORDER_NOT_PENDING', 'I19 a dish already accepted is not refused');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.approve_online_order_cloud(%L, jsonb_build_array(jsonb_build_object('id', %s, 'reason', 'none left')))$$,
  :'g19', :i19b), 'I19 allowed: the two still waiting answered on their own');
SELECT is((SELECT string_agg(status::text, ',' ORDER BY id) FROM public.reservation_order_pending WHERE order_group = :'g19'),
  'approved,rejected,approved', 'I19 the refused one rejected, the other accepted, the first untouched');
SELECT is((SELECT id_reservation FROM public.reservation_order WHERE id_business = 901 AND id_reservation_order_pending = :i19c), :i19bill::bigint,
  'I19 the accepted one joins the order''s own bill');
SELECT is((SELECT count(*) FROM public.customer_order_tracking WHERE id_business = 901 AND id_customer = atk.c(5) AND id_reservation IN
            (SELECT id_reservation FROM public.reservation_order WHERE id_business = 901 AND id_reservation_order_pending IN (:i19a, :i19b, :i19c))), 1::bigint,
  'I19 one order in the customer''s app, never a second');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)', :'g19'), 'ORDER_NOT_PENDING',
  'I19 nothing left waiting');

-- I20 (0225): a dish still waiting joins the accepted dishes' bill only while it is open. Before, it was sent to that bill even
-- once paid and closed; a closed bill takes no line, so Accept failed BILL_CLOSED every time. Example: Sara paid for her grill;
-- her salad, still waiting, could never be served
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order('dddddddd-0000-4000-8000-000000000020', 901,
  '[{"id_product":5001,"quantity":1},{"id_product":5001,"quantity":2}]', 'takeaway', 5000, NULL)$$, 'I20 setup: c5 orders two dishes');
SELECT order_group AS g20 FROM public.reservation_order_pending WHERE id_business = 901 AND id_customer = atk.c(5) ORDER BY id DESC LIMIT 1 \gset
SELECT (SELECT id FROM public.reservation_order_pending WHERE order_group = :'g20' ORDER BY id LIMIT 1) AS i20a,
       (SELECT id FROM public.reservation_order_pending WHERE order_group = :'g20' ORDER BY id OFFSET 1 LIMIT 1) AS i20b \gset
-- the first went on a bill and the cloud heard it; the second never reached the cloud
SELECT public.approve_online_order(901, 5003, jsonb_build_array(jsonb_build_object('id_pending', :i20a, 'id_product', 5001, 'quantity', 1, 'note', NULL,
  'price_shown', 15000)), 'takeaway', atk.c(5), NULL, NULL, NULL, NULL) ->> 'id_reservation' AS i20bill \gset
UPDATE public.reservation_order_pending SET status = 'approved', id_staff_approved = 5003, approved_at = now() WHERE id = :i20a;
-- as a real day runs: the kitchen finishes it, Sara picks it up and pays, the bill closes
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.set_order_status(%s, 'done')$$,
  (SELECT id FROM public.customer_order_tracking WHERE id_business = 901 AND id_reservation = :i20bill)), 'I20 setup: the kitchen marks it done');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', %s, 5000, 'cash')$$,
  :i20bill, pg_temp.bill(:i20bill, 'final_total')), 'I20 setup: Sara pays, the bill closes');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)', :'g20'),
  'I20 allowed: the dish still waiting is accepted after the rest was paid');
SELECT isnt((SELECT id_reservation FROM public.reservation_order WHERE id_business = 901 AND id_reservation_order_pending = :i20b AND NOT is_deleted),
  :i20bill::bigint, 'I20 a closed bill takes no line: the dish gets a bill of its own');
SELECT is((SELECT r.is_discharged FROM public.reservation_order o JOIN public.reservation r ON r.id_business = o.id_business AND r.id = o.id_reservation
            WHERE o.id_business = 901 AND o.id_reservation_order_pending = :i20b AND NOT o.is_deleted), false, 'I20 on an open bill, to be cooked');
SELECT is((SELECT status::text FROM public.reservation_order_pending WHERE id = :i20b), 'approved', 'I20 the customer sees it accepted, never expired');
SELECT is(atk.drift(), '', 'I20 every cache still matches its rows');


-- I21 (0226): a dish still waiting joins the accepted dishes' bill only while that order is still 'preparing'. Before, it joined
-- any open bill: a takeaway 'done' (at the counter) or a delivery 'shipping' (on the road) got the line, and its step can never go
-- back to 'preparing'. Example: Sara's burger left with the driver; her fries, accepted late, were billed on it and never sent
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order('dddddddd-0000-4000-8000-000000000021', 901,
  '[{"id_product":5001,"quantity":1},{"id_product":5001,"quantity":2}]', 'takeaway', 5000, NULL)$$, 'I21 setup: c5 orders two dishes');
SELECT order_group AS g21 FROM public.reservation_order_pending WHERE id_business = 901 AND id_customer = atk.c(5) ORDER BY id DESC LIMIT 1 \gset
SELECT (SELECT id FROM public.reservation_order_pending WHERE order_group = :'g21' ORDER BY id LIMIT 1) AS i21a,
       (SELECT id FROM public.reservation_order_pending WHERE order_group = :'g21' ORDER BY id OFFSET 1 LIMIT 1) AS i21b \gset
-- the first went on a bill and the cloud heard it; the second never reached the cloud
SELECT public.approve_online_order(901, 5003, jsonb_build_array(jsonb_build_object('id_pending', :i21a, 'id_product', 5001, 'quantity', 1, 'note', NULL,
  'price_shown', 15000)), 'takeaway', atk.c(5), NULL, NULL, NULL, NULL) ->> 'id_reservation' AS i21bill \gset
UPDATE public.reservation_order_pending SET status = 'approved', id_staff_approved = 5003, approved_at = now() WHERE id = :i21a;
-- as a real day runs: the kitchen finishes it; it waits at the counter, not paid yet
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.set_order_status(%s, 'done')$$,
  (SELECT id FROM public.customer_order_tracking WHERE id_business = 901 AND id_reservation = :i21bill)), 'I21 setup: the kitchen marks it done');
-- the shop PC's way: it passes the accepted dishes' bill itself; a bill no longer 'preparing' is not used
SELECT is((public.approve_online_order(901, 5003, jsonb_build_array(jsonb_build_object('id_pending', :i21b, 'id_product', 5001, 'quantity', 2,
  'note', NULL, 'price_shown', 15000)), 'takeaway', atk.c(5), :i21bill, NULL, NULL, NULL) ->> 'id_reservation')::bigint <> :i21bill::bigint, true,
  'I21 the shop PC''s call: an order already done takes no line, the dish gets a bill of its own');
SELECT is((SELECT count(*)::int FROM public.reservation_order WHERE id_business = 901 AND id_reservation = :i21bill AND NOT is_deleted), 1,
  'I21 the done order keeps only its own dish');
SELECT is((SELECT t.status::text FROM public.reservation_order o JOIN public.customer_order_tracking t ON t.id_business = o.id_business
            AND t.id_reservation = o.id_reservation WHERE o.id_business = 901 AND o.id_reservation_order_pending = :i21b AND NOT o.is_deleted),
  'preparing', 'I21 the new bill is its own order, being cooked');
SELECT is(atk.drift(), '', 'I21 every cache still matches its rows');

-- I22 (0226): the cloud's own approval, the same: a dish still waiting after its order left with the driver gets a bill of its own
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order('dddddddd-0000-4000-8000-000000000022', 901,
  '[{"id_product":5001,"quantity":1},{"id_product":5001,"quantity":2}]', 'takeaway', 5000, NULL)$$, 'I22 setup: c5 orders two dishes');
SELECT order_group AS g22 FROM public.reservation_order_pending WHERE id_business = 901 AND id_customer = atk.c(5) ORDER BY id DESC LIMIT 1 \gset
SELECT (SELECT id FROM public.reservation_order_pending WHERE order_group = :'g22' ORDER BY id LIMIT 1) AS i22a,
       (SELECT id FROM public.reservation_order_pending WHERE order_group = :'g22' ORDER BY id OFFSET 1 LIMIT 1) AS i22b \gset
SELECT public.approve_online_order(901, 5003, jsonb_build_array(jsonb_build_object('id_pending', :i22a, 'id_product', 5001, 'quantity', 1, 'note', NULL,
  'price_shown', 15000)), 'takeaway', atk.c(5), NULL, NULL, NULL, NULL) ->> 'id_reservation' AS i22bill \gset
UPDATE public.reservation_order_pending SET status = 'approved', id_staff_approved = 5003, approved_at = now() WHERE id = :i22a;
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.set_order_status(%s, 'done')$$,
  (SELECT id FROM public.customer_order_tracking WHERE id_business = 901 AND id_reservation = :i22bill)), 'I22 setup: the kitchen marks it done');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)', :'g22'),
  'I22 allowed: the dish still waiting is accepted after the rest was done');
SELECT isnt((SELECT id_reservation FROM public.reservation_order WHERE id_business = 901 AND id_reservation_order_pending = :i22b AND NOT is_deleted),
  :i22bill::bigint, 'I22 an order already done takes no line: the dish gets a bill of its own');
SELECT is((SELECT status::text FROM public.reservation_order_pending WHERE id = :i22b), 'approved', 'I22 the customer sees it accepted');
SELECT is(atk.drift(), '', 'I22 every cache still matches its rows');

-- K15 SPLIT CLOSE (0229): what is left goes partly on a customer's debt and is partly written off, the two exactly what is
-- left. Fails on the code before 0229, which had no 'split' and no p_debt_amount / p_write_off_amount.
SELECT pg_temp.k12_bill() AS k15 \gset
SELECT pg_temp.pay(:k15, 5000, 5000, 'cash');   -- 10,000 left
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_id_business_customer => 5000,
  p_debt_amount => 6000, p_write_off_amount => 3000, p_note => 'regular')$$, :k15), 'BILL_UNPAID', 'K15 a split that leaves 1,000 unsettled');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_id_business_customer => 5000,
  p_debt_amount => 7000, p_write_off_amount => 4000, p_note => 'regular')$$, :k15), 'BILL_UNPAID', 'K15 a split that settles more than is left');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_id_business_customer => 5000,
  p_debt_amount => 14000, p_write_off_amount => -4000, p_note => 'regular')$$, :k15), 'NEGATIVE_VALUE', 'K15 a negative write-off that pads the debt');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_id_business_customer => 5000,
  p_debt_amount => 1)$$, :k15), 'INVALID_VALUE', 'K15 a debt amount with the settle way debt');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 10000, 5000, 'cash',
  p_write_off_amount => 0)$$, :k15), 'INVALID_VALUE', 'K15 a write-off amount with the settle way payment');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split',
  p_debt_amount => 6000, p_write_off_amount => 4000, p_note => 'regular')$$, :k15), 'NOT_FOUND', 'K15 a debt with no customer');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_id_business_customer => 5000,
  p_debt_amount => 6000, p_write_off_amount => 4000)$$, :k15), 'NOTE_REQUIRED', 'K15 a write-off with no note');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_id_business_customer => 5000,
  p_debt_amount => 6000, p_write_off_amount => 4000, p_note => 'regular')$$, :k15), 'NO_PERMISSION', 'K15 a waiter without corrections (the write-off permission) writes off part');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_id_business_customer => 5000,
  p_debt_amount => 6000, p_write_off_amount => 4000, p_note => 'regular')$$, :k15), 'NOT_FOUND', 'K15 another business''s staff on this bill');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_id_business_customer => 5000,
  p_debt_amount => 6000, p_write_off_amount => 4000, p_note => 'regular')$$, :k15), 'K15 allowed: 6,000 on Ahmed''s debt, 4,000 written off');
SELECT is((SELECT string_agg(type || ':' || amount || ':' || COALESCE(id_business_customer::text, '-'), ' ' ORDER BY type::text)
             FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :k15 AND type IN ('debt', 'write_off')),
  'debt:6000.000:5000 write_off:4000.000:-', 'K15 one debt row on Ahmed and one write-off row');
SELECT is(pg_temp.bill(:k15, 'is_discharged'), 'true', 'K15 the bill is closed');
-- a waiter may still split with no write-off: all of it on the debt
SELECT pg_temp.k12_bill() AS k15b \gset
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_id_business_customer => 5000,
  p_debt_amount => 15000, p_write_off_amount => 0)$$, :k15b), 'K15 allowed: a waiter splits with nothing written off');

-- K16 CHANGE WITH A TIP (0229): "give 2,000 back, keep the rest". Fails on the code before 0229, which refused keep the
-- change together with change given back.
SELECT pg_temp.k12_bill() AS k16 \gset
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 2000, 5000, 0, true)$$, :k16),
  'K16 allowed: 20,000 on 15,000, 2,000 back, the rest a tip');
SELECT is((SELECT string_agg(type || ':' || amount, ' ' ORDER BY type::text) FROM public.reservation_transaction
            WHERE id_business = 901 AND id_reservation = :k16), 'payment:15000.000 tip:3000.000', 'K16 a 15,000 payment and a 3,000 tip');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.record_payment(gen_random_uuid(), %s, 5000, 5000, 'cash', 1000, 5000, 0, true)$$, :k16),
  'INVALID_VALUE', 'K16 change out of a tip on a bill with nothing left');
SELECT pg_temp.k12_bill() AS k16b \gset
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 2000, 5000, 500, true)$$, :k16b),
  'INVALID_VALUE', 'K16 keep the change with a tip typed apart');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'cash', 20000, 5000, 0, true)$$, :k16b),
  'INVALID_VALUE', 'K16 change as big as the money handed over');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.record_payment(gen_random_uuid(), %s, 20000, 5000, 'card', 2000, 5000, 0, true)$$, :k16b),
  'CHANGE_NEEDS_CASH', 'K16 change with a tip on a card');

-- K17 (0229): a whole-unit currency with dinar change. A euro with no cents at 1,310: €12 (15,720) on 15,000 with 720 back.
-- Fails on the code before 0229, where the rounding cap cut the payment to 15,000 and the change left the bill 720 short.
SELECT (atk.val(atk.owner(901), $$SELECT public.add_currency('EUR', '€')$$) ->> 'id')::bigint AS eur \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_exchange_rate(%s, 1310, 'base_per_unit')$$, :eur), 'K17 setup: 1 EUR = 1,310 IQD');
SELECT pg_temp.k12_bill() AS k17 \gset
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 12, %s, 'cash', 720, 5000)$$, :k17, :eur),
  'K17 allowed: €12 with 720 IQD back closes a 15,000 bill');
SELECT is(pg_temp.bill(:k17, 'paid'), '15000.000', 'K17 the bill is paid exactly');
SELECT pg_temp.k12_bill() AS k17b \gset
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 13, %s, 'cash', 720, 5000, 0, true)$$, :k17b, :eur),
  'K17 allowed: €13 with 720 IQD back, the rest a tip');
SELECT is((SELECT string_agg(type || ':' || amount || ':' || id_currency, ' ' ORDER BY type::text, amount) FROM public.reservation_transaction
            WHERE id_business = 901 AND id_reservation = :k17b), format('payment:12.000:%s refund:-720.000:5000 tip:1.000:%s', :eur, :eur),
  'K17 €12 pays, 720 IQD back, €1 tip');
SELECT is(pg_temp.bill(:k17b, 'paid'), '15000.000', 'K17 the bill is paid exactly');
-- K18 (0230): change in another currency worth as much as the money handed over or more is refused, whatever the call,
-- and nothing is saved. €1 is 1,310 IQD. Fails on the code before 0230, which saved "€1 cash, 100,000 IQD change".
SELECT pg_temp.k12_bill() AS k18 \gset
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.record_payment(gen_random_uuid(), %s, 1, %s, 'cash', 100000, 5000)$$, :k18, :eur),
  'INVALID_VALUE', 'K18 €1 cash with 100,000 IQD back');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.record_payment(gen_random_uuid(), %s, 1, %s, 'cash', 1310, 5000)$$, :k18, :eur),
  'INVALID_VALUE', 'K18 €1 cash with exactly its worth back');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 12, %s, 'cash', 100000, 5000)$$, :k18, :eur),
  'INVALID_VALUE', 'K18 closing with €12 and 100,000 IQD back');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.record_payment(gen_random_uuid(), %s, 1, %s, 'cash', 100000, 5000, 0, true)$$, :k18, :eur),
  'INVALID_VALUE', 'K18 the same with keep the change');
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.record_payment(gen_random_uuid(), %s, 1, %s, 'cash', 1300, 5000)$$, :k18, :eur),
  'K18 allowed: €1 cash with 1,300 IQD back');
SELECT is(pg_temp.bill(:k18, 'paid'), '10.000', 'K18 the bill counts the 10 IQD that stayed');
-- K19 (0231): cancelling a payment with a request key. "Try again" with the same key returns the first result instead of
-- ALREADY_CANCELLED and saves nothing again; the same key on another payment is refused. Fails on the code before 0231,
-- which had no key and answered the retry with ALREADY_CANCELLED.
SELECT pg_temp.k12_bill() AS k19 \gset
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 1000, 5000, 'cash')$$, :k19)) ->> 'payment')::bigint AS k19a \gset
SELECT (atk.val(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 2000, 5000, 'cash')$$, :k19)) ->> 'payment')::bigint AS k19b \gset
SELECT gen_random_uuid() AS k19key \gset
SELECT atk.val(atk.staff(901, 5003), format($$SELECT public.cancel_transaction(%s, 'typed twice', %L)$$, :k19a, :'k19key')) AS k19first \gset
SELECT is(atk.val(atk.staff(901, 5003), format($$SELECT public.cancel_transaction(%s, 'typed twice', %L)$$, :k19a, :'k19key'))::text,
  :'k19first', 'K19 allowed: Try again with the same key returns the first result');
SELECT is((SELECT count(*)::int FROM public.reservation_transaction WHERE id_business = 901 AND id_reversed_transaction = :k19a), 1,
  'K19 one cancellation row, never two');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.cancel_transaction(%s, 'other', %L)$$, :k19b, :'k19key'),
  'REQUEST_KEY_REUSED', 'K19 the same key on another payment');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.cancel_transaction(%s, 'again', %L)$$, :k19a, gen_random_uuid()),
  'ALREADY_CANCELLED', 'K19 a new tap on a cancelled payment');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.cancel_transaction(%s, 'no right', %L)$$, :k19b, gen_random_uuid()),
  'NO_PERMISSION', 'K19 a login without cancel_payment, with a key');
SELECT is(pg_temp.bill(:k19, 'paid'), '2000.000', 'K19 only the first payment is cancelled');
SELECT is(atk.drift(), '', 'K15-K19 every cache still matches its rows');

-- K20 (0232): a payment's share. Closing a 15,000 bill with 5,000 on a debt or written off, the money handed over pays the
-- other 10,000, and keep the change splits against that share, not the whole bill. Fails on the code before 0232, which
-- had no p_pay_for, so the tip went into the bill and the debt no longer fit.
CREATE FUNCTION pg_temp.rows(p_bill bigint) RETURNS text LANGUAGE sql AS
  $$ SELECT string_agg(type || ':' || amount, ' ' ORDER BY type::text, amount) FROM public.reservation_transaction
      WHERE id_business = 901 AND id_reservation = p_bill $$;
-- a tip: 12,000 cash for a 10,000 share
SELECT pg_temp.k12_bill() AS k20 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 12000, 5000, 'cash', 0, NULL, 0, true,
  p_pay_for => 10000)$$, :k20), 'K20 allowed: 12,000 cash for a 10,000 share, keep the change');
SELECT is(pg_temp.rows(:k20), 'payment:10000.000 tip:2000.000', 'K20 a 10,000 payment and a 2,000 tip');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_id_business_customer => 5000,
  p_debt_amount => 5000, p_write_off_amount => 0)$$, :k20), 'K20 allowed: the other 5,000 on Ahmed''s debt closes the bill');
SELECT is(pg_temp.bill(:k20, 'is_discharged'), 'true', 'K20 the bill is closed');
-- part back: 14,000 cash for a 10,000 share, 1,000 back, the rest a tip; the other 5,000 written off
SELECT pg_temp.k12_bill() AS k20b \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 14000, 5000, 'cash', 1000, 5000, 0, true,
  p_pay_for => 10000)$$, :k20b), 'K20 allowed: 14,000 cash for a 10,000 share, 1,000 back');
SELECT is(pg_temp.rows(:k20b), 'payment:10000.000 tip:3000.000', 'K20 a 10,000 payment (change netted) and a 3,000 tip');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_debt_amount => 0,
  p_write_off_amount => 5000, p_note => 'staff meal')$$, :k20b), 'K20 allowed: the other 5,000 written off closes the bill');
-- a card: the card is charged 12,000, 2,000 of it the tip
SELECT pg_temp.k12_bill() AS k20c \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 12000, 5000, 'card', 0, NULL, 0, true,
  p_pay_for => 10000)$$, :k20c), 'K20 allowed: 12,000 by card for a 10,000 share');
SELECT is(pg_temp.rows(:k20c), 'payment:10000.000 tip:2000.000', 'K20 the card pays 10,000 and tips 2,000');
-- another currency: €10 (13,100) for a 10,000 share: €7.64 (10,008.4) pays it, €2.36 is the tip (CENT STEP RULE, 0244: the
-- smallest amount in steps of 0.01 that covers the share; before 0244 the euro had 0 decimal places, so €8 and €2)
SELECT pg_temp.k12_bill() AS k20d \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 10, %s, 'cash', 0, NULL, 0, true,
  p_pay_for => 10000)$$, :k20d, :eur), 'K20 allowed: €10 for a 10,000 share');
SELECT is(pg_temp.rows(:k20d), 'payment:7.640 tip:2.360', 'K20 €7.64 pays the share, €2.36 is the tip');
-- 0264: the payment counts as exactly its share, so the other 5,000 still fits. Fails before 0264: the cap aimed at all that
-- was left, the €7.64 counted as 10,008.4, and closing was refused with BILL_UNPAID ("4991.6 left, the debt makes 5000").
SELECT is((SELECT amount_in_base_currency FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :k20d
            AND type = 'payment'), 10000.000, 'K20 €7.64 counts as exactly the 10,000 share in the base currency');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'split', p_id_business_customer => 5000,
  p_debt_amount => 5000, p_write_off_amount => 0)$$, :k20d), 'K20 allowed: the other 5,000 on Ahmed''s debt closes the euro share''s bill');
SELECT is(pg_temp.bill(:k20d, 'is_discharged'), 'true', 'K20 the bill paid in euros and a debt is closed');
-- without a share the cap is unchanged: €12 keep the change for the whole 15,000 counts as exactly 15,000
SELECT pg_temp.k12_bill() AS k20f \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 12, %s, 'cash', 0, NULL, 0, true)$$,
  :k20f, :eur), 'K20 allowed: €12 for the whole bill, keep the change');
SELECT is(pg_temp.bill(:k20f, 'paid'), '15000.000', 'K20 with no share the payment still counts as exactly what was left');
-- the share is checked: above 0, and at most what is left now, with keep the change or all the change back (0281)
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 12000, 5000, 'cash', 2000, 5000, 0, false,
  p_pay_for => 10000)$$, :k20c), 'BILL_CHANGED', 'K20 a share with all the change back, bigger than is left now (0281; before: INVALID_VALUE)');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 1000, 5000, 'cash', 0, NULL, 0, true,
  p_pay_for => 0)$$, :k20c), 'NEGATIVE_VALUE', 'K20 a share of 0');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 1000, 5000, 'cash', 0, NULL, 0, true,
  p_pay_for => -5)$$, :k20c), 'NEGATIVE_VALUE', 'K20 a negative share');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 9000, 5000, 'cash', 0, NULL, 0, true,
  p_pay_for => 6000)$$, :k20c), 'BILL_CHANGED', 'K20 a share bigger than is left now (another tablet paid meanwhile)');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 9000, 5000, 'cash', 0, NULL, 0, true,
  p_pay_for => 10000000000000000)$$, :k20c), 'NUMBER_TOO_BIG', 'K20 a share above the number limit');
SELECT atk.refused(atk.staff(902, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 6000, 5000, 'cash', 0, NULL, 0, true,
  p_pay_for => 5000)$$, :k20c), 'NOT_FOUND', 'K20 another business''s staff on this bill');
-- Try again with the same key returns the first result; the same key with another share is refused
SELECT pg_temp.k12_bill() AS k20e \gset
SELECT gen_random_uuid() AS k20key \gset
SELECT atk.val(atk.staff(901, 5003), format($$SELECT public.record_payment(%L, %s, 8000, 5000, 'cash', 0, NULL, 0, true, p_pay_for => 7000)$$,
  :'k20key', :k20e)) AS k20first \gset
SELECT is(atk.val(atk.staff(901, 5003), format($$SELECT public.record_payment(%L, %s, 8000, 5000, 'cash', 0, NULL, 0, true, p_pay_for => 7000)$$,
  :'k20key', :k20e))::text, :'k20first', 'K20 allowed: Try again returns the first result');
SELECT is(pg_temp.rows(:k20e), 'payment:7000.000 tip:1000.000', 'K20 saved once');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_payment(%L, %s, 8000, 5000, 'cash', 0, NULL, 0, true, p_pay_for => 6000)$$,
  :'k20key', :k20e), 'REQUEST_KEY_REUSED', 'K20 the same key with another share');
SELECT is(atk.drift(), '', 'K20 every cache still matches its rows');

-- K21 (0257): money typed for a bill with nothing left to pay is refused, never dropped. Two staff take money for the same
-- bill at once: Omar saves Sara's 15,000, then Lana, whose screen still shows 15,000 left, closes with Ali's 15,000 cash.
-- Before 0257 the close skipped Ali's money and closed the bill: his cash was in the drawer with no row for it.
SELECT pg_temp.k12_bill() AS k21 \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 15000, 5000, 'card')$$, :k21),
  'K21 allowed: Sara pays the whole 15,000 on another tablet');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000, 5000, 'cash')$$, :k21),
  'BILL_ALREADY_PAID', 'K21 close with Ali''s 15,000 typed on a bill already paid (fails before 0257: closed, Ali''s money dropped)');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 5000, 5000, 'cash', 0, NULL, 0, true)$$,
  :k21), 'BILL_ALREADY_PAID', 'K21 the same with keep the change (a tip on a paid bill goes through record_payment)');
SELECT is(pg_temp.bill(:k21, 'is_discharged'), 'false', 'K21 the bill is still open');
SELECT is(pg_temp.rows(:k21), 'payment:15000.000', 'K21 only Sara''s payment is saved');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s)$$, :k21),
  'K21 allowed: with no money typed the paid bill closes');
SELECT is(pg_temp.bill(:k21, 'is_discharged'), 'true', 'K21 the bill is closed');
-- paid above the total (Sara paid 16,000 on an open bill): money typed is refused too, before any money goes back
SELECT pg_temp.k12_bill() AS k21b \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_payment(gen_random_uuid(), %s, 16000, 5000, 'cash')$$, :k21b),
  'K21 allowed: 16,000 on an open 15,000 bill');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000, 5000, 'cash')$$, :k21b),
  'BILL_ALREADY_PAID', 'K21 close with money typed on an overpaid bill (fails before 0257: the 1,000 went back and the money was dropped)');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), %s, p_refund_method => 'cash')$$, :k21b),
  'K21 allowed: with no money typed the extra 1,000 goes back and the bill closes');
SELECT is(pg_temp.rows(:k21b), 'payment:16000.000 refund:-1000.000', 'K21 the payment and the 1,000 back, nothing else');
SELECT is(atk.drift(), '', 'K21 every cache still matches its rows');

-- K22 (0258, CHANGE GIVEN BACK RULE): a debt payment gives change back, as a bill payment does. Ahmed owes 15,000 IQD on a
-- bill and hands Lana $20 (26,200 at 1,310); she gives 11,200 IQD back. Before 0258 it was refused (DEBT_OVERPAY), so the
-- cashier typed 15,000 IQD and the dollar drawer was 20 short at night, the dinar drawer 15,000 over.
CREATE FUNCTION pg_temp.k22_debt() RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint := pg_temp.k12_bill();
BEGIN
  PERFORM atk.val(atk.staff(901, 5003), format($q$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_id_business_customer => 5000)$q$, v));
  RETURN v;   -- 15,000 on Ahmed's tab
END $$;
CREATE FUNCTION pg_temp.cash(p_cur bigint) RETURNS numeric LANGUAGE sql AS
  $$ SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = p_cur $$;
CREATE FUNCTION pg_temp.owed(p_bill bigint) RETURNS numeric LANGUAGE sql AS $$ SELECT public.fn_bill_open_debt(901, p_bill, 5000) $$;
CREATE FUNCTION pg_temp.ahmed() RETURNS numeric LANGUAGE sql AS $$ SELECT debt FROM public.business_customer WHERE id_business = 901 AND id = 5000 $$;
SELECT atk.val(atk.owner(901), $$SELECT public.record_add_take_money(gen_random_uuid(), 100000, 5000)$$);
SELECT pg_temp.k22_debt() AS k22 \gset
SELECT pg_temp.cash(5000) AS k22iqd, pg_temp.cash(5001) AS k22usd, pg_temp.ahmed() AS k22ahmed \gset
SELECT gen_random_uuid() AS k22key \gset
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(%L, 5000, %s, 20, 5001, 'cash', NULL, 11200, 5000)$$, :'k22key', :k22),
  'K22 allowed: Ahmed pays his 15,000 with $20 and gets 11,200 IQD back (fails before 0258: DEBT_OVERPAY)');
SELECT is(pg_temp.owed(:k22), 0::numeric, 'K22 nothing is owed on the bill any more');
SELECT is(pg_temp.ahmed(), :k22ahmed - 15000, 'K22 Ahmed owes exactly 15,000 less');
SELECT is(pg_temp.cash(5001), :k22usd + 20, 'K22 $20 into the dollar drawer');
SELECT is(pg_temp.cash(5000), :k22iqd - 11200, 'K22 11,200 IQD out of the dinar drawer');
SELECT is(pg_temp.rows(:k22), 'debt:15000.000 debt_payment:-11200.000 debt_payment:20.000', 'K22 the debt, the $20 and its change row');
SELECT is((SELECT count(*)::int FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :k22 AND is_change
            AND id_payment_transaction IS NOT NULL AND id_business_customer = 5000 AND payment_method = 'cash'), 1, 'K22 the change is cash, Ahmed''s, linked to the $20');
SELECT is(atk.drift(), '', 'K22 every cache still matches its rows');
SELECT is(atk.run(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(%L, 5000, %s, 20, 5001, 'cash', NULL, 11200, 5000)$$, :'k22key', :k22)),
  'ok', 'K22 "Try again" with the same key returns the first result');
SELECT is(pg_temp.rows(:k22), 'debt:15000.000 debt_payment:-11200.000 debt_payment:20.000', 'K22 and saves nothing twice');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(%L, 5000, %s, 20, 5001, 'cash', NULL, 11000, 5000)$$, :'k22key', :k22),
  'REQUEST_KEY_REUSED', 'K22 the same key with another change');
-- cancelling the $20 cancels its change too: the debt, both drawers back where they were
SELECT atk.allowed(atk.owner(901), format($$SELECT public.cancel_transaction(%s, 'typed on the wrong bill')$$,
  (SELECT id FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :k22 AND type = 'debt_payment' AND amount = 20)),
  'K22 allowed: cancel the $20');
SELECT is(pg_temp.owed(:k22), 15000::numeric, 'K22 the 15,000 is owed again');
SELECT is(pg_temp.ahmed(), :k22ahmed, 'K22 Ahmed owes what he did before');
SELECT is(pg_temp.cash(5001), :k22usd, 'K22 the dollar drawer is back');
SELECT is(pg_temp.cash(5000), :k22iqd, 'K22 the dinar drawer is back');
SELECT is(atk.drift(), '', 'K22 every cache still matches its rows after the cancel');
-- what must be refused, each saving nothing
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20, 5001, 'card', NULL, 11200, 5000)$$, :k22),
  'CHANGE_NEEDS_CASH', 'K22 change for a debt paid by card');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20, 5001, 'cash', NULL, 5000, 5000)$$, :k22),
  'DEBT_OVERPAY', 'K22 too little change: 21,200 would stay for a 15,000 debt (a debt payment has no tip)');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 5, 5001, 'cash', NULL, 7000, 5000)$$, :k22),
  'INVALID_VALUE', 'K22 7,000 IQD back for $5 (6,550)');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20000, 5000, 'cash', NULL, 20000, 5000)$$, :k22),
  'INVALID_VALUE', 'K22 the same currency: all of it back');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20, 5001, 'cash', NULL, -1, 5000)$$, :k22),
  'NEGATIVE_VALUE', 'K22 a negative change');
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20, 5001, 'cash', NULL, 11200, 999999)$$, :k22),
  'NOT_FOUND', 'K22 change in a currency that does not exist');
-- the same currency: one row of what stays
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20000, 5000, 'cash', NULL, 5000)$$, :k22),
  'K22 allowed: 20,000 IQD handed over, 5,000 back');
SELECT is(pg_temp.rows(:k22), 'debt:15000.000 debt_payment:-11200.000 debt_payment:-20.000 debt_payment:20.000 debt_payment:11200.000 debt_payment:15000.000',
  'K22 one debt payment of 15,000, no change row');
SELECT is(pg_temp.owed(:k22), 0::numeric, 'K22 nothing is owed');
-- correcting a debt payment with change keeps its change: $20 → $15 (19,650), 11,200 back, 8,450 stays
SELECT pg_temp.k22_debt() AS k22c \gset
SELECT atk.val(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), 5000, %s, 20, 5001, 'cash', NULL, 11200, 5000)$$, :k22c));
SELECT (SELECT id FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :k22c AND type = 'debt_payment' AND amount = 20) AS k22pay \gset
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'card', NULL, NULL, NULL, NULL, 'was card')$$, :k22pay),
  'CHANGE_NEEDS_CASH', 'K22 correct it to card while change went back in cash');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, 30, NULL, 'was $30')$$, :k22pay),
  'DEBT_OVERPAY', 'K22 correct it to $30: 28,100 would stay for 15,000');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, 15, NULL, 'it was $15')$$, :k22pay),
  'K22 allowed: correct it to $15 (fails before 0258: DEBT_OVERPAY, the change was cancelled after the copy)');
SELECT is(pg_temp.owed(:k22c), 6550::numeric, 'K22 6,550 is still owed (15,000 − 19,650 + 11,200)');
SELECT is((SELECT count(*)::int FROM public.reservation_transaction c WHERE c.id_business = 901 AND c.id_reservation = :k22c AND c.is_change
            AND c.id_reversed_transaction IS NULL AND c.id_corrected_transaction IS NOT NULL AND c.type = 'debt_payment' AND c.id_business_customer = 5000), 1,
  'K22 the change is saved again with the corrected payment, on Ahmed');
SELECT is(atk.drift(), '', 'K22 every cache still matches its rows after the correction');

-- K23 (0260, CURRENCY OFF RULE, CLEAR ERRORS): a payment in a currency the owner turned off since answers CURRENCY_INACTIVE
-- when it is corrected, not "currency not found". Ahmed paid £15 by card (the pound drawer stays 0), the owner turns pounds
-- off, a week later the manager fixes it to cash. Fails before 0260: NOT_FOUND.
SELECT (atk.val(atk.owner(901), $$SELECT public.add_currency('GBP', '£')$$) ->> 'id')::bigint AS gbp \gset
SELECT atk.allowed(atk.owner(901), format($$SELECT public.set_exchange_rate(%s, 1000, 'base_per_unit')$$, :gbp), 'K23 setup: 1 GBP = 1,000 IQD');
SELECT pg_temp.k12_bill() AS k23 \gset
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15, %s, 'card')$$, :k23, :gbp),
  'K23 setup: £15 by card closes the 15,000 bill');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.update_currency(%s, 'GBP', '£', false)$$, :gbp),
  'K23 setup: pounds turned off (nothing in their drawer)');
SELECT id AS k23pay FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :k23 AND type = 'payment' \gset
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, NULL, NULL, NULL, 'was cash')$$, :k23pay),
  'CURRENCY_INACTIVE', 'K23 fixing the method of a payment in pounds, turned off since');
SELECT atk.refused(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, 999999, NULL, NULL, 'was cash')$$, :k23pay),
  'NOT_FOUND', 'K23 a currency that does not exist is still NOT_FOUND');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.update_currency(%s, 'GBP', '£', true)$$, :gbp), 'K23 pounds turned on again');
SELECT atk.allowed(atk.owner(901), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, 'cash', NULL, NULL, NULL, NULL, 'was cash')$$, :k23pay),
  'K23 allowed once pounds are on: the payment is fixed to cash');
SELECT is((SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = :gbp), 15::numeric(19,3), 'K23 £15 now in the pound drawer');
SELECT is(atk.drift(), '', 'K23 every cache still matches its rows');

-- K24 (0261, ONE WRITE-OFF PERMISSION RULE): every write-off needs 'corrections'. Before, a bill's write-off needed
-- 'write_off_bill' and a debt's 'corrections', so a login refused one did the other: Omar (5001) could not write off his
-- friend's 15,000 bill, closed it as Ahmed's debt, then wrote off Ahmed's debt.
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_staff_permission(5001, 3, true)$$, 'K24 setup: Omar takes payments');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_staff_permission(5001, 6, true)$$, 'K24 setup: Omar holds the retired write_off_bill');
SELECT pg_temp.k12_bill() AS k24a \gset
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'write_off', p_note => 'friend')$$, :k24a),
  'NO_PERMISSION', 'K24 write_off_bill alone no longer writes off a bill (fails before 0261: allowed)');
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'debt', p_id_business_customer => 5000)$$, :k24a),
  'K24 Omar closes it as Ahmed''s debt');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.write_off_debt(gen_random_uuid(), 5000, %s, 15000, 'friend')$$, :k24a),
  'NO_PERMISSION', 'K24 and cannot write off Ahmed''s debt either');
SELECT is(public.fn_bill_open_debt(901, :k24a, 5000), 15000::numeric, 'K24 Ahmed still owes the 15,000');
-- with 'corrections' (write_off_bill taken away), every write-off works: a bill's, a debt's, a short payment's
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_staff_permission(5001, 6, false)$$, 'K24 setup: write_off_bill taken away');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_staff_permission(5001, 7, true)$$, 'K24 setup: Omar given corrections');
SELECT pg_temp.k12_bill() AS k24b \gset
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'write_off', p_note => 'complaint')$$, :k24b),
  'K24 allowed with corrections: a bill written off (fails before 0261: NO_PERMISSION)');
SELECT is((SELECT sum(amount) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :k24b AND type = 'write_off'),
  15000::numeric(19,3), 'K24 the whole 15,000 written off');
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.write_off_debt(gen_random_uuid(), 5000, %s, 15000, 'moved away')$$, :k24a),
  'K24 allowed with corrections: Ahmed''s debt written off');
SELECT is(public.fn_bill_open_debt(901, :k24a, 5000), 0::numeric, 'K24 Ahmed owes nothing on it');
SELECT pg_temp.k12_bill() AS k24c \gset
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', 15000, 5000, 'cash')$$, :k24c),
  'K24 setup: 15,000 cash closes a bill');
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.correct_transaction(gen_random_uuid(), %s, NULL, NULL, NULL, 10000, 'write_off', 'typed 15,000, was 10,000')$$,
  (SELECT id FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :k24c AND type = 'payment')),
  'K24 allowed with corrections: a short payment''s 5,000 written off (fails before 0261: NO_PERMISSION)');
SELECT is((SELECT sum(amount) FROM public.reservation_transaction WHERE id_business = 901 AND id_reservation = :k24c AND type = 'write_off'),
  5000::numeric(19,3), 'K24 5,000 written off');
SELECT is(atk.drift(), '', 'K24 every cache still matches its rows');
-- guard: no function checks the retired permission again, so a new write-off cannot slip back to it
SELECT is((SELECT string_agg(p.proname, ', ') FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'public' AND p.prosrc LIKE '%write_off_bill%'), NULL, 'K24 no function checks write_off_bill');

-- K25 (0262, ONE WRITE-OFF PERMISSION RULE): a bill's discount needs 'corrections' too. With 'give_discount' alone, Omar
-- (5001, its corrections taken away) set 100% off an eaten bill and closed it free, and after a cash payment the 100% off
-- made closing hand the cash back out of the drawer.
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_staff_permission(5001, 7, false)$$, 'K25 setup: corrections taken away');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_staff_permission(5001, 5, true)$$, 'K25 setup: Omar holds the retired give_discount');
SELECT pg_temp.drawer() AS k25d \gset
SELECT pg_temp.k12_bill() AS k25 \gset
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.record_payment(gen_random_uuid(), %s, 15000, 5000, 'cash')$$, :k25),
  'K25 setup: the table pays 15,000 cash');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.set_discount(%s, NULL, 'percent', 100)$$, :k25),
  'NO_PERMISSION', 'K25 give_discount alone no longer sets a discount (fails before 0262: allowed, and closing gave the cash back)');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.set_discount(%s, NULL, 'amount', 15000)$$, :k25),
  'NO_PERMISSION', 'K25 nor a fixed discount of the whole bill');
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.close_bill(gen_random_uuid(), %s)$$, :k25), 'K25 the bill closes on what was paid');
SELECT is((pg_temp.drawer() - :k25d)::numeric, 15000::numeric, 'K25 the 15,000 stays in the drawer');
-- with 'corrections': set and remove a discount on an open bill
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_staff_permission(5001, 7, true)$$, 'K25 setup: Omar given corrections');
SELECT pg_temp.k12_bill() AS k25b \gset
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.set_discount(%s, NULL, 'percent', 10)$$, :k25b), 'K25 allowed with corrections: 10%% off');
SELECT is(pg_temp.bill(:k25b, 'final_total'), '13500.000', 'K25 the bill is 13,500');
SELECT atk.allowed(atk.staff(901, 5001), format($$SELECT public.remove_discount(%s, NULL)$$, :k25b), 'K25 allowed with corrections: the discount removed');
SELECT is(pg_temp.bill(:k25b, 'final_total'), '15000.000', 'K25 the bill is 15,000 again');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_staff_permission(5001, 7, false)$$, 'K25 setup: corrections taken away again');
SELECT atk.refused(atk.staff(901, 5001), format($$SELECT public.remove_discount(%s, NULL)$$, :k25b), 'NO_PERMISSION', 'K25 removing one needs it too');
SELECT is(atk.drift(), '', 'K25 every cache still matches its rows');
-- guard: no function checks the retired permission again
SELECT is((SELECT string_agg(p.proname, ', ') FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
            WHERE n.nspname = 'public' AND p.prosrc LIKE '%give_discount%'), NULL, 'K25 no function checks give_discount');

-- K26 (0364): the same line twice in one return is one return of the two together. Staff type the phone
-- once per unit; before 0364 the second entry found the line already cancelled by the first and the whole
-- return was refused NOT_FOUND, nothing back. More than was sold, added together, still refuses.
CREATE FUNCTION pg_temp.k26_bill(p_qty int) RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE v bigint;
BEGIN
  v := (atk.val(atk.staff(901, 5003), $q$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$q$) ->> 'id_reservation')::bigint;
  PERFORM atk.val(atk.staff(901, 5003), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":%s}]'')', v, p_qty));
  PERFORM atk.val(atk.staff(901, 5003), format($q$SELECT public.close_bill(gen_random_uuid(), %s, 'payment', %s, 5000, 'cash')$q$,
    v, pg_temp.bill(v, 'final_total')));
  RETURN v;
END $$;
-- 2 phones on one line, paid 30,000; both back, typed once per phone
SELECT pg_temp.k26_bill(2) AS k26 \gset
SELECT pg_temp.line(:k26, 1) AS k26l \gset
SELECT is(atk.val(atk.staff(901, 5003), format($$SELECT public.return_items(gen_random_uuid(), %s,
  '[{"id_reservation_order": %s, "quantity": 1}, {"id_reservation_order": %s, "quantity": 1}]', true, 'cash', 'both phones back')$$,
  :k26, :k26l, :k26l)) -> 'money_back' ->> 'refund', '30000.000',
  'K26 allowed: the same line twice returns both phones, 30,000 back (fails before 0364: NOT_FOUND, nothing back)');
SELECT is(pg_temp.bill(:k26, 'final_total') || ' / ' || pg_temp.bill(:k26, 'paid'), '0.000 / 0.000',
  'K26 the bill is 0 and balanced');
-- 3 phones, 1 + 1 back typed twice: one stays
SELECT pg_temp.k26_bill(3) AS k26b \gset
SELECT pg_temp.line(:k26b, 1) AS k26bl \gset
SELECT is(atk.val(atk.staff(901, 5003), format($$SELECT public.return_items(gen_random_uuid(), %s,
  '[{"id_reservation_order": %s, "quantity": 1}, {"id_reservation_order": %s, "quantity": 1}]', true, 'cash', 'two of three back')$$,
  :k26b, :k26bl, :k26bl)) -> 'money_back' ->> 'refund', '30000.000',
  'K26 allowed: 1 + 1 of 3 phones back gives back 30,000');
SELECT is(pg_temp.bill(:k26b, 'final_total') || ' / ' || pg_temp.bill(:k26b, 'paid'), '15000.000 / 15000.000',
  'K26 one phone stays on the bill, balanced');
-- more than was sold, added together: 1 + 2 back of 2 phones refuses and saves nothing
SELECT pg_temp.k26_bill(2) AS k26c \gset
SELECT pg_temp.line(:k26c, 1) AS k26cl \gset
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.return_items(gen_random_uuid(), %s,
  '[{"id_reservation_order": %s, "quantity": 1}, {"id_reservation_order": %s, "quantity": 2}]', true, 'cash', 'three back')$$,
  :k26c, :k26cl, :k26cl), 'INVALID_VALUE', 'K26 1 + 2 back of 2 phones is refused: more than was sold');
-- a negative quantity cannot hide inside a sum
SELECT atk.refused(atk.staff(901, 5003), format($$SELECT public.return_items(gen_random_uuid(), %s,
  '[{"id_reservation_order": %s, "quantity": -1}, {"id_reservation_order": %s, "quantity": 2}]', true, 'cash', 'back')$$,
  :k26c, :k26cl, :k26cl), 'INVALID_VALUE', 'K26 a negative quantity typed beside a real one is refused');
SELECT is(atk.drift(), '', 'K26 every cache still matches its rows after the returns');

SELECT * FROM finish();
ROLLBACK;
