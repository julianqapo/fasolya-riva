-- sql_test/attack/23_subscription.sql — SUBSCRIPTION RULE (0113, 0114): a business pays a monthly fee for the cloud, after
-- one free month. Shows: a payment adds exactly one month (from the old end while time is left, from now once it ran out),
-- a payment sent twice adds one month, a wrong amount or currency adds none, only the billing role may record one; the
-- months are append-only and the paid time can only move through a row; an unpaid business on the cloud opens no new bill
-- or booking, adds no supplier, invoice or product, takes no online order, and its customers cannot join, chat or wish,
-- each refused by the function AND by the table itself; what is already open still works (more dishes, payment, closing,
-- leaving the table, switching to hybrid); an unpaid hybrid business's sync push is refused and goes through after paying;
-- and every table of the database is either guarded or listed with its reason (S20 GUARD), so a new table must decide.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- the billing Edge Function's role: like atk.run, as fasolya_billing
CREATE FUNCTION pg_temp.bill(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_detail text; v_state text;
BEGIN
  BEGIN
    SET LOCAL ROLE fasolya_billing;
    EXECUTE p_sql;
    RESET ROLE;
    RETURN 'ok';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL, v_state = RETURNED_SQLSTATE;
    RETURN CASE WHEN v_detail LIKE '{%code%' THEN COALESCE(v_detail::jsonb ->> 'code', v_state) ELSE v_state END;
  END;
END $$;
CREATE FUNCTION pg_temp.bill_refused(p_sql text, p_code text, p_label text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_before text := atk.fp(); v_got text;
BEGIN
  v_got := pg_temp.bill(p_sql);
  RETURN is(v_got || CASE WHEN v_before = atk.fp() THEN '' ELSE ' (DATA CHANGED)' END, p_code, p_label);
END $$;
-- a statement straight into a table as the database owner, past every function: its code, or 'ok'
CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE v_detail text; v_state text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RETURN 'ok';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL, v_state = RETURNED_SQLSTATE;
    RETURN CASE WHEN v_detail LIKE '{%code%' THEN COALESCE(v_detail::jsonb ->> 'code', v_state) ELSE v_state END;
  END;
END $$;
-- test-only time travel: moves every month of business b into the past, so its paid time ended a minute ago, as if the
-- months had really passed (the rows stay one after the other; the receipts are append-only, so its guard is lifted for
-- this one statement)
CREATE FUNCTION pg_temp.expire(p_b bigint) RETURNS void LANGUAGE plpgsql AS $$
DECLARE v_shift interval;
BEGIN
  SELECT max(expire_at) - now() + interval '1 minute' INTO v_shift FROM public.business_subscription WHERE id_business = p_b;
  ALTER TABLE public.business_subscription DISABLE TRIGGER trg_business_subscription_immutable;
  UPDATE public.business_subscription SET starts_at = starts_at - v_shift, expire_at = expire_at - v_shift WHERE id_business = p_b;
  ALTER TABLE public.business_subscription ENABLE TRIGGER trg_business_subscription_immutable;
  UPDATE public.business SET subscribed_until = (SELECT max(expire_at) FROM public.business_subscription
                                                  WHERE id_business = p_b AND reversed_at IS NULL)
   WHERE id = p_b;
END $$;
CREATE FUNCTION pg_temp.pay(p_b bigint, p_ref text) RETURNS text LANGUAGE sql AS $$
  -- the plan's price is read here, as the owner: the billing role itself reads no table (S05)
  SELECT pg_temp.bill(format('SELECT public.record_subscription_payment(%s, %s, %L, %s, %L)', p_b, sp.id, p_ref, sp.fee, sp.currency_code))
    FROM public.subscription_plan sp WHERE sp.is_default $$;
SELECT id AS plan, fee, currency_code AS cur FROM public.subscription_plan WHERE is_default \gset

-- S00 the owner's price (0115): 15 US dollars a month, counted in cents like every money amount. Fails on 0114's placeholder.
SELECT is(:fee || ' ' || :'cur', '1500 USD', 'S00 the plan costs 15 US dollars a month (1500 cents)');

-- S01 every business has its free month: one row, free, one calendar month, copied to business.subscribed_until
SELECT is((SELECT count(*) FROM public.business_subscription WHERE id_business = 903 AND fee = 0 AND payment_ref IS NULL), 1::bigint,
  'S01 the business has exactly one free month');
SELECT is((SELECT expire_at = starts_at + interval '1 month' FROM public.business_subscription WHERE id_business = 903), true,
  'S01 the free month is one calendar month');
SELECT is((SELECT b.subscribed_until = s.expire_at FROM public.business b JOIN public.business_subscription s ON s.id_business = b.id
            WHERE b.id = 903), true, 'S01 business.subscribed_until is the month''s end');

-- S02 a payment while time is left starts where the paid time ends (the owner loses nothing by paying early)
SELECT subscribed_until AS until903 FROM public.business WHERE id = 903 \gset
SELECT is(pg_temp.pay(903, 'pay_903_a'), 'ok', 'S02 allowed: the billing role records a payment');
SELECT is((SELECT starts_at FROM public.business_subscription WHERE payment_ref = 'pay_903_a'), :'until903'::timestamptz,
  'S02 the paid month starts where the free month ends');
SELECT is((SELECT expire_at FROM public.business_subscription WHERE payment_ref = 'pay_903_a'), :'until903'::timestamptz + interval '1 month',
  'S02 it ends one calendar month later');
SELECT is((SELECT subscribed_until FROM public.business WHERE id = 903), :'until903'::timestamptz + interval '1 month',
  'S02 the paid time moved with it');
SELECT is((SELECT fee FROM public.business_subscription WHERE payment_ref = 'pay_903_a'), :fee::bigint, 'S02 the receipt keeps the price paid');

-- S03 the provider sends its "paid" message again: still one month
SELECT is(pg_temp.pay(903, 'pay_903_a'), 'ok', 'S03 the same payment sent again is accepted');
SELECT is((SELECT count(*) FROM public.business_subscription WHERE id_business = 903), 2::bigint, 'S03 ... and adds no second month');
SELECT is((SELECT subscribed_until FROM public.business WHERE id = 903), :'until903'::timestamptz + interval '1 month',
  'S03 ... and the paid time did not move');

-- S04 what a payment may never do
SELECT pg_temp.bill_refused(format('SELECT public.record_subscription_payment(904, %s, %L, %s, %L)', :plan, 'pay_903_a', :fee, :'cur'),
  'INVALID_VALUE', 'S04 a payment id already used by another business');
SELECT pg_temp.bill_refused(format('SELECT public.record_subscription_payment(903, %s, %L, %s, %L)', :plan, 'pay_903_b', :fee - 1, :'cur'),
  'PAYMENT_MISMATCH', 'S04 a payment below the price buys no month');
SELECT pg_temp.bill_refused(format('SELECT public.record_subscription_payment(903, %s, %L, %s, %L)', :plan, 'pay_903_b', :fee + 1, :'cur'),
  'PAYMENT_MISMATCH', 'S04 a payment above the price buys no month (the provider charged something else)');
SELECT pg_temp.bill_refused(format('SELECT public.record_subscription_payment(903, %s, %L, %s, %L)', :plan, 'pay_903_b', :fee,
  CASE :'cur' WHEN 'USD' THEN 'IQD' ELSE 'USD' END),
  'PAYMENT_MISMATCH', 'S04 the price''s number in another currency buys no month');
SELECT pg_temp.bill_refused(format('SELECT public.record_subscription_payment(903, %s, %L, NULL, NULL)', :plan, 'pay_903_b'),
  'PAYMENT_MISMATCH', 'S04 a payment with no amount');
SELECT pg_temp.bill_refused(format('SELECT public.record_subscription_payment(903, -1, %L, %s, %L)', 'pay_903_b', :fee, :'cur'),
  'NOT_FOUND', 'S04 a plan that does not exist');
SELECT pg_temp.bill_refused(format('SELECT public.record_subscription_payment(903, %s, %L, %s, %L)', :plan, '  ', :fee, :'cur'),
  'INVALID_VALUE', 'S04 an empty payment id');
SELECT pg_temp.bill_refused(format('SELECT public.record_subscription_payment(903, %s, %L, %s, %L)', :plan, repeat('x', 256), :fee, :'cur'),
  'INVALID_VALUE', 'S04 a payment id longer than 255');
SELECT pg_temp.bill_refused(format('SELECT public.record_subscription_payment(99999, %s, %L, %s, %L)', :plan, 'pay_x', :fee, :'cur'),
  'NOT_FOUND', 'S04 a business that does not exist');
SELECT pg_temp.bill_refused(format('SELECT public.record_subscription_payment(NULL, %s, %L, %s, %L)', :plan, 'pay_x', :fee, :'cur'),
  'NOT_FOUND', 'S04 no business');
UPDATE public.business SET closed_at = now() WHERE id = 904;
SELECT pg_temp.bill_refused(format('SELECT public.record_subscription_payment(904, %s, %L, %s, %L)', :plan, 'pay_904', :fee, :'cur'),
  'BUSINESS_CLOSED', 'S04 a closed business');
UPDATE public.business SET closed_at = NULL WHERE id = 904;

-- S05 only the billing role records a payment: no login, whatever kind
SELECT atk.refused(atk.owner(903), format('SELECT public.record_subscription_payment(903, %s, %L, %s, %L)', :plan, 'pay_own', :fee, :'cur'),
  '42501', 'S05 the owner cannot give the business a month');
SELECT atk.refused(atk.cust(atk.c(5)), format('SELECT public.record_subscription_payment(903, %s, %L, %s, %L)', :plan, 'pay_own', :fee, :'cur'),
  '42501', 'S05 a customer cannot');
SELECT atk.refused(atk.server(901, 'sync', 'bbbbbbbb-0000-4000-8000-000000000901'),
  format('SELECT public.record_subscription_payment(901, %s, %L, %s, %L)', :plan, 'pay_own', :fee, :'cur'), '42501', 'S05 the shop''s sync account cannot');
SELECT atk.refused(atk.anon(), format('SELECT public.record_subscription_payment(903, %s, %L, %s, %L)', :plan, 'pay_own', :fee, :'cur'),
  '42501', 'S05 nobody logged in cannot');
SELECT pg_temp.bill_refused('SELECT count(*) FROM public.business_subscription', '42501', 'S05 the billing role reads no table itself');
SELECT pg_temp.bill_refused('SELECT public.open_bill(gen_random_uuid(), NULL, ''takeaway'')', '42501', 'S05 the billing role calls nothing else');

-- S06 reading: the owner sees the business's months; a waiter and another business see none; every login sees the price
SELECT is(atk.q(atk.owner(903), 'SELECT count(*) FROM public.business_subscription'), '2', 'S06 the owner reads the business''s months');
SELECT is(atk.q(atk.staff(903, 5001), 'SELECT count(*) FROM public.business_subscription'), '0', 'S06 a waiter reads none (FINANCE READ RULE)');
SELECT is(atk.q(atk.owner(904), 'SELECT count(*) FROM public.business_subscription WHERE id_business = 903'), '0',
  'S06 another business''s owner reads none');
SELECT is(atk.q(atk.cust(atk.c(5)), 'SELECT count(*) FROM public.business_subscription'), '0', 'S06 a customer reads none');
SELECT is(atk.q(atk.staff(903, 5002), 'SELECT fee FROM public.subscription_plan WHERE is_default'), :fee::text, 'S06 every login reads the price');

-- S07 straight into the tables, past every function: logins write nothing
SELECT atk.refused(atk.owner(903), format($$INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, payment_ref,
  starts_at, expire_at) VALUES (903, %s, 1, 'IQD', 'free', now(), now() + interval '10 years')$$, :plan), '42501', 'S07 the owner inserts a month');
SELECT atk.refused(atk.owner(903), $$UPDATE public.business SET subscribed_until = now() + interval '10 years' WHERE id = 903$$, '42501',
  'S07 the owner moves the paid time');
SELECT atk.refused(atk.owner(903), 'UPDATE public.subscription_plan SET fee = 1', '42501', 'S07 the owner changes the price');
SELECT atk.refused(atk.owner(903), 'DELETE FROM public.business_subscription', '42501', 'S07 the owner deletes the months');

-- S08 the tables' own rules (DATABASE IS THE GATE RULE), as the database owner
SELECT is(pg_temp.direct('UPDATE public.business_subscription SET expire_at = expire_at + interval ''1 year'' WHERE id_business = 903'),
  'APPEND_ONLY', 'S08 a month is never changed');
SELECT is(pg_temp.direct('DELETE FROM public.business_subscription WHERE id_business = 903'), 'APPEND_ONLY', 'S08 a month is never deleted');
SELECT is(pg_temp.direct('UPDATE public.business SET subscribed_until = now() + interval ''10 years'' WHERE id = 903'),
  'SUBSCRIPTION_LOCKED', 'S08 the paid time moves only with a month row');
SELECT is(pg_temp.direct('UPDATE public.business SET subscribed_until = NULL WHERE id = 903'),
  'SUBSCRIPTION_LOCKED', 'S08 ... also not back to nothing');
SELECT is(pg_temp.direct($$INSERT INTO public.business (organization_slug, email, name, id_business_type, timezone, subscribed_until)
  VALUES ('free-ride', 'free@atk.test', 'Free', 1, 'Asia/Baghdad', now() + interval '1 year')$$), 'SUBSCRIPTION_LOCKED',
  'S08 a new business never starts with paid time of its own');
SELECT is(pg_temp.direct(format($$INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, starts_at, expire_at)
  VALUES (903, %s, 0, 'IQD', now(), now())$$, :plan)), '23505', 'S08 a second free month');
SELECT is(pg_temp.direct(format($$INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, payment_ref, starts_at, expire_at)
  VALUES (903, %s, 0, 'IQD', 'pay_free', now(), now())$$, :plan)), '23514', 'S08 a "payment" of 0');
SELECT is(pg_temp.direct(format($$INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, payment_ref, starts_at, expire_at)
  VALUES (903, %s, -5, 'IQD', 'pay_neg', now(), now())$$, :plan)), '23514', 'S08 a negative fee');
SELECT is(pg_temp.direct(format($$INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, payment_ref, starts_at, expire_at)
  VALUES (903, %s, 1, 'iq', 'pay_cur', now(), now())$$, :plan)), '23514', 'S08 a currency that is not an ISO code');
SELECT is(pg_temp.direct('INSERT INTO public.subscription_plan (name, fee, currency_code) VALUES (''regular'', 1, ''IQD'')'), '23505',
  'S08 two plans with one name');
SELECT is(pg_temp.direct('INSERT INTO public.subscription_plan (name, fee, currency_code, is_default) VALUES (''second'', 1, ''IQD'', true)'), '23505',
  'S08 two default plans');
SELECT is(pg_temp.direct('INSERT INTO public.subscription_plan (name, fee, currency_code) VALUES (''freebie'', 0, ''IQD'')'), '23514',
  'S08 a plan with no price');
-- the dates a writer gives are ignored: the table sets them
SELECT subscribed_until AS until903b FROM public.business WHERE id = 903 \gset
SELECT is(pg_temp.direct(format($$INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, payment_ref, starts_at, expire_at)
  VALUES (903, %s, %s, %L, 'pay_903_dates', '2020-01-01', '2040-01-01')$$, :plan, :fee, :'cur')), 'ok', 'S08 setup: a month written with dates of its own');
SELECT is((SELECT starts_at = :'until903b'::timestamptz AND expire_at = :'until903b'::timestamptz + interval '1 month'
             FROM public.business_subscription WHERE payment_ref = 'pay_903_dates'), true, 'S08 ... gets the table''s dates, not its own');
-- two months of one business never overlap, even if the dates trigger were gone
ALTER TABLE public.business_subscription DISABLE TRIGGER trg_business_subscription_period;
SELECT is(pg_temp.direct(format($$INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, payment_ref, starts_at, expire_at)
  VALUES (903, %s, %s, %L, 'pay_903_overlap', now(), now() + interval '1 month')$$, :plan, :fee, :'cur')), '23P01', 'S08 an overlapping month');
SELECT is(pg_temp.direct(format($$INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, payment_ref, starts_at, expire_at)
  VALUES (903, %s, %s, %L, 'pay_903_back', now() + interval '20 years', now() + interval '19 years')$$, :plan, :fee, :'cur')), '23514', 'S08 a month that ends before it starts');
ALTER TABLE public.business_subscription ENABLE TRIGGER trg_business_subscription_period;

-- S09 a payment after the paid time ended starts now: the owner does not pay for the days the cloud was closed to them
SELECT pg_temp.expire(903);
SELECT is(pg_temp.pay(903, 'pay_903_late'), 'ok', 'S09 setup: Adam pays after his time ran out');
SELECT ok((SELECT starts_at BETWEEN now() - interval '1 second' AND now() + interval '1 second' FROM public.business_subscription
            WHERE payment_ref = 'pay_903_late'), 'S09 the month starts now, not where the old time ended');
SELECT is((SELECT expire_at = starts_at + interval '1 month' FROM public.business_subscription WHERE payment_ref = 'pay_903_late'), true,
  'S09 ... and ends one calendar month later');
SELECT ok((SELECT subscribed_until > now() FROM public.business WHERE id = 903), 'S09 the business may use the cloud again');

-- ---------------------------------------------------------------- an unpaid business (cloud mode)
-- c5 placed a takeaway order while 901 still had time; then the paid time ends
SELECT is(atk.run(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'takeaway', 5000, NULL)$$),
  'ok', 'S10 setup: an app order placed before the paid time ended');
SELECT order_group AS og FROM public.reservation_order_pending WHERE id_business = 901 AND id_customer = atk.c(5) AND status = 'pending' LIMIT 1 \gset
SELECT pg_temp.expire(901);
SELECT is(atk.q(atk.cust(atk.c(5)), $$SELECT public.get_business('atk-rest') ->> 'takes_orders'$$), 'false',
  'S10 the customer app learns the business is not taking orders right now');
SELECT is(atk.q(atk.cust(atk.c(5)), $$SELECT public.get_business('atk-clinic') ->> 'takes_orders'$$), 'true',
  'S10 ... while a paid business takes orders');

-- S11 nothing new: each refused with SUBSCRIPTION_EXPIRED, nothing saved
SELECT atk.refused(atk.staff(901, 5001), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'SUBSCRIPTION_EXPIRED', 'S11 a new bill');
SELECT atk.refused(atk.owner(901), $$SELECT public.create_booking(gen_random_uuid(), 5001, now() + interval '3 days', 2, 'Omar', NULL)$$,
  'SUBSCRIPTION_EXPIRED', 'S11 a new booking');
SELECT atk.refused(atk.owner(901), $$SELECT public.create_supplier(gen_random_uuid(), 'Al-Rafidain', NULL)$$, 'SUBSCRIPTION_EXPIRED', 'S11 a new supplier');
SELECT atk.refused(atk.owner(901), $$SELECT public.create_invoice(gen_random_uuid(), 5000, 5000)$$, 'SUBSCRIPTION_EXPIRED', 'S11 a new supplier invoice');
SELECT atk.refused(atk.owner(901), $$SELECT public.create_product(gen_random_uuid(), 5000, '{"en":"Tea","ar":"-","syr":"-","ku":"-"}', 'piece')$$,
  'SUBSCRIPTION_EXPIRED', 'S11 a new product');
SELECT atk.refused(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)', :'og'), 'SUBSCRIPTION_EXPIRED',
  'S11 approving an online order');
SELECT atk.refused(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'takeaway', 5000, NULL)$$,
  'SUBSCRIPTION_EXPIRED', 'S11 a customer''s new online order');
SELECT atk.refused(atk.cust(atk.c(5)), format('SELECT public.join_reservation(901, 5000, %L)',
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = 5000)), 'SUBSCRIPTION_EXPIRED', 'S11 a customer joining a table');
SELECT atk.refused(atk.cust(atk.c(1)), format('SELECT public.request_chat(901, %s)', atk.ctx('join_c2')), 'SUBSCRIPTION_EXPIRED',
  'S11 a chat request');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.create_gift_wish(901, 5001)', 'SUBSCRIPTION_EXPIRED', 'S11 a gift wish');

-- S12 the same, straight into each table past every function (DATABASE IS THE GATE RULE)
SELECT is(pg_temp.direct($$INSERT INTO public.reservation (id_business, order_type) VALUES (901, 'takeaway')$$), 'SUBSCRIPTION_EXPIRED',
  'S12 reservation: a bill written straight into the table');
SELECT is(pg_temp.direct($$INSERT INTO public.booking (id_business, id_place, booked_for, people_count, booker_name)
  VALUES (901, 5001, now() + interval '3 days', 2, 'Omar')$$), 'SUBSCRIPTION_EXPIRED', 'S12 booking');
SELECT is(pg_temp.direct($$INSERT INTO public.supplier (id_business, name) VALUES (901, 'Direct')$$), 'SUBSCRIPTION_EXPIRED', 'S12 supplier');
SELECT is(pg_temp.direct($$INSERT INTO public.invoice (id_business, id_supplier, id_currency, exchange_rate, inv_num) VALUES (901, 5000, 5000, 1, 0)$$),
  'SUBSCRIPTION_EXPIRED', 'S12 invoice');
SELECT is(pg_temp.direct($$INSERT INTO public.product (id_business, id_menu, name, unit, is_prepared)
  VALUES (901, 5000, '{"en":"Tea","ar":"-","syr":"-","ku":"-"}', 'piece', false)$$), 'SUBSCRIPTION_EXPIRED', 'S12 product');
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_order_pending (id_business, order_group, order_type, id_product, quantity, price_shown,
  id_customer) VALUES (901, gen_random_uuid(), 'takeaway', 5000, 1, 1500, %L)$$, atk.c(5))), 'SUBSCRIPTION_EXPIRED', 'S12 reservation_order_pending');
SELECT is(pg_temp.direct(format($$INSERT INTO public.join_table (id_business, id_customer, id_reservation) VALUES (901, %L, 5000)$$, atk.c(5))),
  'SUBSCRIPTION_EXPIRED', 'S12 join_table');
SELECT is(pg_temp.direct(format($$INSERT INTO public.customer_chat (id_business, id_customer_requester, id_customer_receiver, id_reservation_requester,
  id_reservation_receiver) VALUES (901, %L, %L, 5000, 5001)$$, atk.c(1), atk.c(2))), 'SUBSCRIPTION_EXPIRED', 'S12 customer_chat');
-- a business that never had a month counts as unpaid too
SELECT is(pg_temp.direct($$INSERT INTO public.business (id, organization_slug, email, name, id_business_type, timezone) VALUES (950, 'never-paid', 'np@atk.test',
  'Never', 1, 'Asia/Baghdad')$$), 'ok', 'S12 setup: a business with no month at all');
SELECT is(pg_temp.direct($$INSERT INTO public.supplier (id_business, name) VALUES (950, 'X')$$), 'SUBSCRIPTION_EXPIRED',
  'S12 a business with no month adds nothing either');

-- S13 what is already open keeps working: more dishes, a cancelled dish, payment, closing, leaving, switching to hybrid
SELECT atk.allowed(atk.staff(901, 5001), $$SELECT public.send_order(gen_random_uuid(), 5000, '[{"id_product":5000,"quantity":1}]')$$,
  'S13 allowed: another cola on a table that was already open');
SELECT max(id) AS line FROM public.reservation_order WHERE id_business = 901 AND id_reservation = 5000 \gset
SELECT atk.allowed(atk.staff(901, 5001), format('SELECT public.cancel_order_line(%s, false)', :line), 'S13 allowed: cancel a wrong dish on it');
SELECT atk.allowed(atk.staff(901, 5001), $$SELECT public.close_bill(gen_random_uuid(), 5001, 'payment', 1500, 5000, 'cash')$$,
  'S13 allowed: take the payment and close an open table');
SELECT atk.allowed(atk.cust(atk.c(1)), 'SELECT public.leave_table(901)', 'S13 allowed: a customer leaves the table');
SELECT atk.allowed(atk.owner(901), $$SELECT public.create_menu(gen_random_uuid(), '{"en":"Drinks","ar":"-","syr":"-","ku":"-"}')$$,
  'S13 allowed: what the owner did not ask to block (a menu section) still works');
SELECT atk.allowed(atk.owner_email(901), $$SELECT public.set_owner_pos_login('boss', 'Pass#1234'), public.request_mode_switch('hybrid')$$,
  'S13 allowed: an unpaid cloud business moves to the free local version');
SELECT atk.allowed(atk.owner(901), 'SELECT count(*) FROM public.reservation', 'S13 allowed: staff read their data');

-- ---------------------------------------------------------------- an unpaid hybrid business: sync waits
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 902;
UPDATE public.business_sync SET pending_local_server = 'bbbbbbbb-0000-4000-8000-000000000902', pending_requested_by = 5001,
       pending_requested_at = now() WHERE id_business = 902;
UPDATE public.business_sync SET id_local_server = pending_local_server, pending_local_server = NULL, pending_requested_by = NULL,
       pending_requested_at = NULL WHERE id_business = 902;
SET LOCAL app.origin = '';   -- as on hosted Supabase
SELECT pg_temp.expire(902);
SELECT jsonb_build_array(jsonb_build_object('queue_id', 1, 'table_name', 'supplier', 'op', 'upsert', 'payload',
  jsonb_build_object('id', 7900, 'id_business', 902, 'name', 'Made on the shop PC', 'is_deleted', false)))::text AS push902 \gset
SELECT atk.refused(atk.server(902, 'sync', 'bbbbbbbb-0000-4000-8000-000000000902'), format('SELECT public.apply_sync_batch(%L)', :'push902'),
  'SUBSCRIPTION_EXPIRED', 'S14 an unpaid hybrid business''s push is refused, nothing reaches the cloud');
SELECT is(pg_temp.pay(902, 'pay_902'), 'ok', 'S14 setup: the owner pays');
SELECT is(atk.run(atk.server(902, 'sync', 'bbbbbbbb-0000-4000-8000-000000000902'), format('SELECT public.apply_sync_batch(%L)', :'push902')), 'ok',
  'S14 the same push goes through once paid');
SELECT is((SELECT name::text FROM public.supplier WHERE id_business = 902 AND id = 7900), 'Made on the shop PC',
  'S14 the row made while unpaid reaches the cloud as it was made');

-- S20 GUARD (ATTACK TEST RULE): every table either refuses new rows of an unpaid business (trg_<table>_subscription) or is
-- on this list with its reason, so a NEW table cannot be added without deciding. Owner's decision, 2026-11-25: only what
-- starts something new is blocked.
--   finishing what is open (a bill's dishes, payments, discounts, statuses, cooking, printing; an invoice's payments and stock):
--     reservation_order, reservation_transaction, reservation_discount, order_status, customer_order_tracking, invoice_transaction,
--     invoice_discount, product_finish, product_finish_movement, add_take_money, expenditure
--   settings the owner did not ask to block: menu, menu_printer, printer, place, product_price, product_prep, product_img, shortcut_order,
--     currency, exchange_rate, expenditure_type, staff, access_permission, business_customer
--   written only by triggers or jobs as a result of other rows: log, product_price_history, exchange_rate_history,
--     business_summary, business_supplier_summary, business_invoice_counter, monthly_business_summary_snapshot, daily_job_run,
--     push_outbox (the notifications of what happened; an unpaid owner must still get "your paid time ends")
--   the system's own: business, business_type, access_list, business_sync (pairing and the switch to hybrid must work unpaid),
--     schema_migration, request_key, login_attempt, system_error_log, sync_queue (local only), business_email_change
--   customers' own, protecting them: customer, customer_contact, customer_location, customer_block, customer_chat_message (only
--     in a chat already accepted), debt_confirmation (the customer answers a debt), debt_request (asked on a bill already open, so it
--     finishes what was started; the customer answers it), customer_push_subscription, staff_push_subscription
--   the subscription itself (paying must work unpaid): subscription_plan, business_subscription
--   fixed lists written only by migrations, no business's rows: country, city (CITY LIST RULE)
--   where the business is, a setting that starts nothing: business_location (BUSINESS DIRECTORY RULE)
--   whether search engines may show it, a setting that starts nothing: business_search_listing (SEARCH LISTING RULE)
--   a customer's own pins (an unpaid business can still be pinned, and shows "not taking orders"): customer_favourite_business
--   no business at all, counted before any account exists: passkey_signup (PASSKEY SIGN-UP RULE)
--   the business's own payment account, a setting that starts nothing: business_payment_gateway; and the customers' online
--   payments, refused for an unpaid business by the function that starts one (ONLINE PAYMENT GATEWAY RULE): customer_online_payment
--   Fasolya's own admin app, never a business's (ADMIN TABLE RULE): admin_user, admin_action, admin_backup_run, admin_alert,
--     admin_alert_email, admin_push_subscription; an admin adds a month to exactly the business that has not paid
SELECT is((SELECT string_agg(c.relname, ', ' ORDER BY c.relname) FROM pg_class c
            WHERE c.relnamespace = 'public'::regnamespace AND c.relkind = 'r'
              AND NOT EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgrelid = c.oid AND t.tgname = 'trg_' || c.relname || '_subscription'
                                AND t.tgfoid = 'public.fn_require_subscription_row'::regproc)
              AND c.relname <> ALL (ARRAY['reservation_order', 'reservation_transaction', 'reservation_discount', 'order_status',
                'customer_order_tracking', 'invoice_transaction', 'invoice_discount', 'product_finish', 'product_finish_movement', 'add_take_money',
                'expenditure', 'menu', 'menu_printer', 'printer', 'place', 'product_price', 'product_prep', 'product_img', 'shortcut_order', 'currency',
                'exchange_rate', 'expenditure_type', 'staff', 'access_permission', 'business_customer', 'log', 'product_price_history',
                'exchange_rate_history', 'business_summary', 'business_supplier_summary', 'business_invoice_counter',
                'monthly_business_summary_snapshot', 'daily_job_run', 'push_outbox', 'business', 'business_type', 'access_list', 'business_sync',
                'schema_migration', 'request_key', 'login_attempt', 'system_error_log', 'sync_queue', 'business_email_change', 'customer',
                'customer_contact', 'customer_location', 'customer_block', 'customer_chat_message', 'debt_confirmation', 'debt_request',
                'customer_push_subscription', 'staff_push_subscription', 'subscription_plan', 'business_subscription', 'country', 'city', 'business_location', 'business_search_listing', 'customer_favourite_business',
                'passkey_signup', 'business_payment_gateway', 'customer_online_payment', 'admin_user', 'admin_action', 'admin_backup_run',
                'admin_alert', 'admin_alert_email', 'admin_push_subscription'])),
          NULL, 'S20 every table refuses an unpaid business''s new rows or is listed with its reason');
SELECT is((SELECT string_agg(x, ', ' ORDER BY x) FROM unnest(ARRAY['reservation', 'booking', 'supplier', 'invoice', 'product',
            'reservation_order_pending', 'join_table', 'customer_chat']) x
            WHERE NOT EXISTS (SELECT 1 FROM pg_trigger t WHERE t.tgrelid = ('public.' || x)::regclass AND t.tgname = 'trg_' || x || '_subscription'
                                AND t.tgfoid = 'public.fn_require_subscription_row'::regproc AND t.tgenabled <> 'D')),
          NULL, 'S20 the eight blocked tables still have their subscription trigger, switched on');

SELECT is(atk.drift(), '', 'S21 every cache still matches its rows');

-- ---------------------------------------------------------------- S21-S26 (0121): a lost chargeback ends its month
-- Adam's hotel (904): its paid time ran out, he pays, his bank takes the money back, Stripe closes the dispute as lost.
-- Fails on 0114-0120, where nothing could take a paid month away.
SELECT pg_temp.expire(904);
SELECT is(pg_temp.pay(904, 'cb_904_a'), 'ok', 'S21 setup: Adam pays after his time ran out');
SELECT atk.allowed(atk.staff(904, 5001), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'S21 setup: paid, the hotel opens a bill');
SELECT pg_temp.bill_refused('SELECT public.reverse_subscription_payment(''no_such_payment'', ''dp_1'')', 'NOT_FOUND', 'S21 a payment that does not exist');
SELECT pg_temp.bill_refused('SELECT public.reverse_subscription_payment(''cb_904_a'', ''  '')', 'INVALID_VALUE', 'S21 an empty dispute id');
SELECT pg_temp.bill_refused('SELECT public.reverse_subscription_payment(NULL, ''dp_1'')', 'INVALID_VALUE', 'S21 no payment id');
SELECT pg_temp.bill_refused(format('SELECT public.reverse_subscription_payment(''cb_904_a'', %L)', repeat('x', 256)), 'INVALID_VALUE', 'S21 a dispute id longer than 255');
SELECT atk.refused(atk.owner_email(901), 'SELECT public.reverse_subscription_payment(''cb_904_a'', ''dp_1'')', '42501',
  'S21 no login may take a paid month away (not even another business''s owner)');
SELECT atk.refused(atk.owner(904), 'SELECT public.reverse_subscription_payment(''cb_904_a'', ''dp_1'')', '42501', 'S21 nor the business''s own owner');

SELECT is(pg_temp.bill('SELECT public.reverse_subscription_payment(''cb_904_a'', ''dp_1'')'), 'ok', 'S22 allowed: the billing role records the lost chargeback');
SELECT ok((SELECT reversed_at IS NOT NULL AND reversal_ref = 'dp_1' FROM public.business_subscription WHERE payment_ref = 'cb_904_a'),
  'S22 the month is marked reversed, with the dispute id');
SELECT ok((SELECT subscribed_until < now() FROM public.business WHERE id = 904), 'S22 the paid time moved back: it is over');
SELECT atk.refused(atk.staff(904, 5001), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'SUBSCRIPTION_EXPIRED',
  'S22 so the hotel opens no new bill until it pays again');
SELECT reversed_at AS rev904 FROM public.business_subscription WHERE payment_ref = 'cb_904_a' \gset
SELECT is(pg_temp.bill('SELECT public.reverse_subscription_payment(''cb_904_a'', ''dp_1'')'), 'ok', 'S23 Stripe sends the same message again');
SELECT is((SELECT reversed_at FROM public.business_subscription WHERE payment_ref = 'cb_904_a'), :'rev904'::timestamptz, 'S23 ... and nothing changes');

SELECT is(pg_temp.pay(904, 'cb_904_b'), 'ok', 'S24 Adam pays again');
SELECT ok((SELECT starts_at = created_at FROM public.business_subscription WHERE payment_ref = 'cb_904_b'),
  'S24 the new month starts now, inside the reversed month''s old dates');
SELECT ok((SELECT subscribed_until > now() + interval '27 days' FROM public.business WHERE id = 904), 'S24 and the paid time is one month from now');
SELECT atk.allowed(atk.staff(904, 5001), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$, 'S24 the hotel works again');
SELECT pg_temp.bill_refused('SELECT public.reverse_subscription_payment(''cb_904_b'', ''dp_1'')', 'INVALID_VALUE',
  'S25 a dispute id already used for another payment');

-- S26: the table itself, past every function (DATABASE IS THE GATE RULE)
SELECT is(pg_temp.direct($$UPDATE public.business_subscription SET reversed_at = NULL, reversal_ref = NULL WHERE payment_ref = 'cb_904_a'$$),
  'APPEND_ONLY', 'S26 a reversal is never undone');
SELECT is(pg_temp.direct($$UPDATE public.business_subscription SET expire_at = expire_at + interval '1 year' WHERE payment_ref = 'cb_904_b'$$),
  'APPEND_ONLY', 'S26 a month''s dates never change');
SELECT is(pg_temp.direct($$UPDATE public.business_subscription SET reversed_at = now(), reversal_ref = 'dp_x', fee = 0 WHERE payment_ref = 'cb_904_b'$$),
  'APPEND_ONLY', 'S26 a reversal that also changes the receipt');
SELECT is(pg_temp.direct($$DELETE FROM public.business_subscription WHERE payment_ref = 'cb_904_a'$$), 'APPEND_ONLY', 'S26 a receipt is never deleted');
SELECT is(pg_temp.direct($$UPDATE public.business_subscription SET reversed_at = now(), reversal_ref = 'dp_free' WHERE id_business = 904 AND payment_ref IS NULL$$),
  '23514', 'S26 the free month cannot be reversed');
SELECT is(pg_temp.direct($$UPDATE public.business_subscription SET reversed_at = now() WHERE payment_ref = 'cb_904_b'$$), '23514',
  'S26 a reversal with no dispute id');
SELECT is(pg_temp.direct($$UPDATE public.business_subscription SET reversed_at = now(), reversal_ref = 'dp_1' WHERE payment_ref = 'cb_904_b'$$), '23505',
  'S26 one dispute id reverses one payment');
-- the free month's end: its value is a real month's end, but not the latest one still standing
SELECT is(pg_temp.direct($$UPDATE public.business SET subscribed_until = (SELECT expire_at FROM public.business_subscription WHERE id_business = 904 AND payment_ref IS NULL) WHERE id = 904$$),
  'SUBSCRIPTION_LOCKED', 'S26 the paid time is always the end of the latest month not reversed');

SELECT * FROM finish();
ROLLBACK;
