-- sql_test/attack/95_pay_online_shop_pc.sql — ONLINE PAYMENT GATEWAY RULE point 7 (0300, cloud): a hybrid business's shop PC
-- takes the online payments its customers paid on the cloud (list_online_payments, mark_online_payments_taken). c1 sits at
-- 901's bill 5000 and pays with ZainCash; 901 works on its shop PC, so the cloud keeps the payment paid with no bill row and
-- only 901's active PC lists it, once, until it marks it taken; the move back to the cloud waits for it (OP09, 0343). Categories A (another business), C (permission), D (anonymous),
-- E (direct writes), F (bad values), M (modes), R (retry). OP10 (0344): the shop PC's own record of the payments it took
-- (online_payment_taken, local only) is not on the cloud; what it does is checked by sql_test/70_sync.sql (taken again after
-- the 2-day request key is gone, for a bill and for a debt).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();
SELECT atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901') AS pc \gset

-- the payment-gateway cloud function's role (as 92_pay_online.sql)
CREATE FUNCTION pg_temp.pay(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_detail text; v_state text;
BEGIN
  BEGIN
    SET LOCAL ROLE fasolya_payments;
    EXECUTE p_sql;
    RESET ROLE;
    RETURN 'ok';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL, v_state = RETURNED_SQLSTATE;
    RETURN CASE WHEN v_detail LIKE '{%code%' THEN COALESCE(v_detail::jsonb ->> 'code', v_state) ELSE v_state END;
  END;
END $f$;
CREATE FUNCTION pg_temp.list() RETURNS jsonb LANGUAGE sql AS $f$ SELECT atk.val(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
  'SELECT public.list_online_payments()') $f$;

-- 901 saves ZainCash and switches it on; c1 starts paying 1,000 while 901 still works on the cloud
SELECT is(pg_temp.pay(format('SELECT public.save_payment_gateway(901, %s, %L, %L::jsonb, true, gen_random_uuid(), %L)',
  (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin), 'zaincash', '{"client_id":"758055f4a8044779"}', 'Pefp')), 'ok', 'OP setup: 901 saves ZainCash');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'OP setup: 901 switches it on');
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 1000)$$) ->> 'id')::bigint AS t1 \gset
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 500)$$) ->> 'id')::bigint AS t2 \gset

-- ---------------------------------------------------------------- OP01 (M): a cloud business: nothing to take
SELECT is(pg_temp.list(), '[]'::jsonb, 'OP01 a business on the cloud: its PC lists nothing (the cloud puts payments on its bills)');

-- 901 moves to its shop PC (a test setup step, as 52_hybrid_push_and_bill_requests); ZainCash confirms c1's 1,000
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t1, 'zc-op-1')), 'ok', 'OP setup: ZainCash started it');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t1, 'SUCCESS')), 'ok', 'OP setup: ZainCash says paid');
SELECT is((SELECT row(status, id_reservation_transaction, taken_at)::text FROM public.customer_online_payment WHERE id = :t1),
  row('paid', NULL::bigint, NULL::timestamptz)::text, 'OP setup: paid, not on a bill (the bill lives on the shop PC)');

-- ---------------------------------------------------------------- OP02: the PC lists it, with what its bill needs
SELECT is(pg_temp.list(), jsonb_build_array(jsonb_build_object('id', :t1, 'id_reservation', 5000, 'amount', 1000.000,
  'id_currency', (SELECT id_currency FROM public.customer_online_payment WHERE id = :t1), 'provider', 'zaincash',
  'id_business_customer', NULL)),
  'OP02 901''s PC lists c1''s paid 1,000 for bill 5000 (no debt: 0319); the try still at ZainCash is not listed');

-- ---------------------------------------------------------------- OP03 (A, C, D): nobody else lists or marks
SELECT is(atk.run(r, q), c, 'OP03 refused: ' || d || ' / ' || left(q, 40))
  FROM (VALUES (atk.owner(901), 'NO_PERMISSION', 'the owner'), (atk.staff(901, 5003), 'NO_PERMISSION', 'staff'),
               (atk.cust(atk.c(1)), 'NO_PERMISSION', 'the customer who paid'), (atk.anon(), '42501', 'anon'),
               (atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-00000000dead'), 'SERVER_REPLACED', 'a PC switched off'),
               (atk.server(902, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SERVER_REPLACED', '901''s PC id under 902''s name')) v(r, c, d),
       unnest(ARRAY['SELECT public.list_online_payments()', format('SELECT public.mark_online_payments_taken(%L::jsonb)',
         jsonb_build_array(jsonb_build_object('id', :t1, 'id_reservation_transaction', 1)))]) q;
SELECT is((SELECT taken_at FROM public.customer_online_payment WHERE id = :t1), NULL, 'OP03 still waiting for 901''s PC');

-- ---------------------------------------------------------------- OP04 (F): a bad list is refused and saves nothing
SELECT atk.refused(:'pc', format('SELECT public.mark_online_payments_taken(%L::jsonb)', j), 'INVALID_VALUE', 'OP04 refused: ' || d)
  FROM (VALUES ('{}', 'not a list'), ('[1]', 'an item that is not an object'), ('[{}]', 'no id'),
               (format('[{"id":"%s","id_reservation_transaction":1}]', :t1), 'an id as text'),
               (format('[{"id":%s.5,"id_reservation_transaction":1}]', :t1), 'an id with decimals'),
               (format('[{"id":-%s,"id_reservation_transaction":1}]', :t1), 'a negative id'),
               (format('[{"id":%s,"id_reservation_transaction":"1"}]', :t1), 'a row id as text'),
               (format('[{"id":%s,"id_reservation_transaction":-1}]', :t1), 'a negative row id'),
               (format('[{"id":%s}]', :t1), 'no row id and no null'),
               ((SELECT jsonb_agg(jsonb_build_object('id', g, 'id_reservation_transaction', NULL)) FROM generate_series(1, 201) g)::text, '201 items')) v(j, d);
SELECT atk.refused(:'pc', 'SELECT public.mark_online_payments_taken(NULL)', 'INVALID_VALUE', 'OP04 refused: nothing');

-- ---------------------------------------------------------------- OP05: a try not paid is never marked
SELECT is(atk.val(:'pc', format('SELECT public.mark_online_payments_taken(%L::jsonb)',
  jsonb_build_array(jsonb_build_object('id', :t2, 'id_reservation_transaction', 9)))) ->> 'marked', '0', 'OP05 the try still at ZainCash: not marked');

-- ---------------------------------------------------------------- OP06 (R): marked once, with the PC's row
SELECT is(atk.val(:'pc', format('SELECT public.mark_online_payments_taken(%L::jsonb)',
  jsonb_build_array(jsonb_build_object('id', :t1, 'id_reservation_transaction', 777)))) ->> 'marked', '1', 'OP06 901''s PC marks it taken');
SELECT is((SELECT row(id_reservation_transaction, taken_at IS NOT NULL)::text FROM public.customer_online_payment WHERE id = :t1),
  row(777, true)::text, 'OP06 with the payment row it made on its bill');
SELECT is(pg_temp.list(), '[]'::jsonb, 'OP06 nothing waits any more');
SELECT is(atk.val(:'pc', format('SELECT public.mark_online_payments_taken(%L::jsonb)',
  jsonb_build_array(jsonb_build_object('id', :t1, 'id_reservation_transaction', 778)))) ->> 'marked', '0', 'OP06 (R) marked again: nothing changes');
SELECT is((SELECT id_reservation_transaction FROM public.customer_online_payment WHERE id = :t1), 777::bigint, 'OP06 still the first row');

-- ---------------------------------------------------------------- OP07: a bill the PC no longer has: taken with no row
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t2, 'zc-op-2')), 'ok', 'OP07 setup: ZainCash started c1''s 500');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t2, 'SUCCESS')), 'ok', 'OP07 setup: paid');
SELECT is(jsonb_array_length(pg_temp.list()), 1, 'OP07 listed');
SELECT is(atk.val(:'pc', format('SELECT public.mark_online_payments_taken(%L::jsonb)',
  jsonb_build_array(jsonb_build_object('id', :t2, 'id_reservation_transaction', NULL)))) ->> 'marked', '1', 'OP07 its bill was closed: marked taken, no row');
SELECT is((SELECT row(status, id_reservation_transaction, taken_at IS NOT NULL)::text FROM public.customer_online_payment WHERE id = :t2),
  row('paid', NULL::bigint, true)::text, 'OP07 paid, with no bill row, for staff to give back from Corrections; never listed again');
SELECT is(pg_temp.list(), '[]'::jsonb, 'OP07 nothing waits');

-- ---------------------------------------------------------------- OP08 (E): the table holds the rule itself
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 100)$$) ->> 'id')::bigint AS t3 \gset
SELECT throws_ok(format('UPDATE public.customer_online_payment SET taken_at = now() WHERE id = %s', :t3), '23514', NULL,
  'OP08 a try not paid can never be marked taken, even written straight into the table');
SELECT is(atk.run(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
  format('UPDATE public.customer_online_payment SET taken_at = now() WHERE id = %s', :t1)), '42501', 'OP08 the PC''s login cannot write the table');

-- ---------------------------------------------------------------- OP09 (M, audit #21, 0343): the move never takes over while a
-- payment is on its way to a bill. The PC looked a moment ago; the sweep confirms c1's 100 before the PC's last step
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t3, 'zc-op-3')), 'ok', 'OP09 setup: ZainCash started c1''s 100');
UPDATE public.business_sync SET switch_requested_to = 'cloud', switch_requested_at = now() WHERE id_business = 901;   -- as request_mode_switch('cloud')
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t3, 'SUCCESS')), 'ok', 'OP09 setup: the sweep says paid');
SELECT atk.refused(:'pc', $$SELECT public.switch_step('finish_to_cloud')$$, 'PAYMENTS_IN_PROGRESS',
  'OP09 refused: the cloud does not take over while c1''s paid 100 is not on its bill yet (before 0343 it took over, and the 100 reached no bill)');
SELECT is((SELECT sync_type::text FROM public.business WHERE id = 901), 'hybrid', 'OP09 still on the shop PC');
-- the PC's lock ends, it puts the 100 on the bill and marks it taken; the move then finishes
SELECT is(atk.val(:'pc', format('SELECT public.mark_online_payments_taken(%L::jsonb)',
  jsonb_build_array(jsonb_build_object('id', :t3, 'id_reservation_transaction', 779)))) ->> 'marked', '1', 'OP09 the PC took it');
SELECT atk.allowed(:'pc', $$SELECT public.switch_step('finish_to_cloud')$$, 'OP09 then the cloud takes over');
SELECT is((SELECT sync_type::text FROM public.business WHERE id = 901), 'cloud', 'OP09 on the cloud');

-- OP10 (0344): the shop PC's record of the payments it took is local only; on the cloud the payment's own row is the record
SELECT is(to_regclass('public.online_payment_taken'), NULL, 'OP10 no online_payment_taken on the cloud');
SELECT is((SELECT count(*) FROM pg_proc WHERE pronamespace = 'public'::regnamespace
            AND proname IN ('apply_online_payment', 'apply_online_debt_payment')), 0::bigint,
  'OP10 and none of the shop PC''s functions that take a payment');

SELECT * FROM finish();
ROLLBACK;
