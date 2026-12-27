-- sql_test/attack/97_late_online_payments.sql — ONLINE PAYMENT GATEWAY RULE point 10 (0303, cloud): an online payment paid
-- after its bill was closed is on no bill; Corrections lists it (list_late_online_payments) until staff give it back
-- (give_back_online_payment: in cash, the drawer goes down; through the provider's app, nothing leaves the drawer), once. On a
-- hybrid business its shop PC lists it and marks it (list_late_online_payments_server, give_back_online_payment_server). And
-- finish_online_payment keeps a payment paid with no bill row only for a closed bill: any other failure undoes the call, so
-- the try stays waiting. c1 sits at 901's bill 5000 (table 5, a cola of 1,500), c2 at 5001 (table 6, a cola).
-- Categories A (another business), C (permission), D (anonymous), E (direct writes), F (bad values), M (modes), R (retry).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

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
-- a customer's try, given ZainCash's id
CREATE FUNCTION pg_temp.try(p_c uuid, p_amount numeric, p_ref text) RETURNS bigint LANGUAGE plpgsql AS $f$
DECLARE v_id bigint;
BEGIN
  v_id := (atk.val(atk.cust(p_c), format('SELECT public.start_online_payment(gen_random_uuid(), 901, %L, %s)', 'custom', p_amount)) ->> 'id')::bigint;
  PERFORM pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', v_id, p_ref));
  RETURN v_id;
END $f$;
CREATE FUNCTION pg_temp.late(p_claims jsonb) RETURNS jsonb LANGUAGE sql AS $f$ SELECT atk.val(p_claims, 'SELECT public.list_late_online_payments()') $f$;
CREATE FUNCTION pg_temp.drawer() RETURNS numeric LANGUAGE sql AS
  $f$ SELECT balance FROM public.business_summary WHERE id_business = 901 AND id_currency = 5000 $f$;
CREATE FUNCTION pg_temp.give(p_key uuid, p_id bigint, p_cash boolean) RETURNS text LANGUAGE sql AS
  $f$ SELECT format('SELECT public.give_back_online_payment(%L, %s, %L)', p_key, p_id, p_cash) $f$;

SELECT is(pg_temp.pay(format('SELECT public.save_payment_gateway(901, %s, %L, %L::jsonb, true, gen_random_uuid(), %L)',
  (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin), 'zaincash', '{"client_id":"758055f4a8044779"}', 'Pefp')), 'ok', 'LP setup: 901 saves ZainCash');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'LP setup: 901 switches it on');

-- ---------------------------------------------------------------- LP01: any failure but a closed bill undoes the call
-- a database error while the payment goes on the bill (a guard written for this test): before 0303 the try was kept paid with
-- no bill row, hidden; now it stays waiting, and the sweep or the customer's return asks again
SELECT pg_temp.try(atk.c(2), 500, 'zc-lp-0') AS t0 \gset
CREATE FUNCTION pg_temp.boom() RETURNS trigger LANGUAGE plpgsql AS $f$
BEGIN
  IF pg_catalog.current_setting('test.boom', true) = 'code' THEN PERFORM public.fn_raise('TEST_FAILURE', 'a failure nobody foresaw', NULL, NULL); END IF;
  IF pg_catalog.current_setting('test.boom', true) = 'state' THEN RAISE division_by_zero; END IF;
  RETURN NEW;
END $f$;
CREATE TRIGGER lp_boom BEFORE INSERT ON public.reservation_transaction FOR EACH ROW EXECUTE FUNCTION pg_temp.boom();
SET LOCAL test.boom = 'code';
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t0, 'SUCCESS')), 'TEST_FAILURE',
  'LP01 a failure with another code: the call is refused');
SET LOCAL test.boom = 'state';
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t0, 'SUCCESS')), '22012',
  'LP01 a failure of another kind: refused too');
SELECT is((SELECT row(status, paid_at IS NULL, id_reservation_transaction IS NULL)::text FROM public.customer_online_payment WHERE id = :t0),
  row('pending', true, true)::text, 'LP01 the try still waits, never paid with no bill row');
SET LOCAL test.boom = 'off';
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t0, 'SUCCESS')), 'ok', 'LP01 asked again once it works');
SELECT is((SELECT row(status, id_reservation_transaction IS NOT NULL)::text FROM public.customer_online_payment WHERE id = :t0),
  row('paid', true)::text, 'LP01 on the bill');
DROP TRIGGER lp_boom ON public.reservation_transaction;

-- ---------------------------------------------------------------- LP02: paid after the bill closed: recorded on reservation_transaction as 'overpayment' (0425),
-- and legacy pre-0424 rows (id_reservation_transaction IS NULL) remain listed by list_late_online_payments
SELECT pg_temp.try(atk.c(1), 1000, 'zc-lp-1') AS t1 \gset
SELECT pg_temp.try(atk.c(1), 500, 'zc-lp-2') AS t2 \gset
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5000, 'payment', 1500, 5000, 'cash')$$,
  'LP setup: the cashier closes table 5 with 1,500 cash while c1 is still at ZainCash');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t1, 'SUCCESS')), 'ok', 'LP02 ZainCash says paid');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t2, 'SUCCESS')), 'ok', 'LP02 and the other');
SELECT is((SELECT string_agg(t.type::text || ':' || trim_scale(t.amount), ' ' ORDER BY p.id)
             FROM public.customer_online_payment p
             JOIN public.reservation_transaction t ON t.id_business = p.id_business AND t.id = p.id_reservation_transaction
            WHERE p.id IN (:t1, :t2)),
  'overpayment:1000 overpayment:500', 'LP02 both recorded directly on reservation_transaction as overpayment (0425)');
-- Simulate legacy pre-0424 floating rows (id_reservation_transaction IS NULL) to keep legacy give_back coverage
UPDATE public.customer_online_payment SET id_reservation_transaction = NULL WHERE id IN (:t1, :t2);
SELECT is((pg_temp.late(atk.staff(901, 5003)) -> 1) - 'paid_at', jsonb_build_object('id', :t1, 'amount', 1000.000, 'id_currency', 5000,
  'provider', 'zaincash', 'id_reservation', 5000, 'order_type', (SELECT order_type FROM public.reservation WHERE id_business = 901 AND id = 5000),
  'place_number', 5, 'nickname', (SELECT nickname FROM public.customer WHERE id = atk.c(1)), 'id_business_customer', NULL,
  'customer_name', NULL), 'LP02 legacy pre-0424 rows still listed by list_late_online_payments');
SELECT is((SELECT string_agg(e ->> 'id', ' ') FROM jsonb_array_elements(pg_temp.late(atk.staff(901, 5003))) e), :t2 || ' ' || :t1,
  'LP02 newest first; the payment on a bill (LP01) is not listed');
SELECT is(jsonb_array_length(pg_temp.late(atk.owner(901))), 2, 'LP02 the owner sees them too');

-- ---------------------------------------------------------------- LP03 (A, C, D): who may list them
SELECT is(pg_temp.late(atk.staff(902, 5003)), '[]'::jsonb, 'LP03 (A) another business sees none of 901''s');
SELECT atk.refused(r, 'SELECT public.list_late_online_payments()', c, 'LP03 refused: ' || d)
  FROM (VALUES (atk.staff(901, 5001), 'NO_PERMISSION', 'a waiter without corrections'), (atk.staff(901, 5002), 'NO_PERMISSION', 'staff with no permission'),
               (atk.staff(901, 5004), 'STAFF_INACTIVE', 'a suspended staff member'), (atk.cust(atk.c(1)), 'NO_PERMISSION', 'the customer who paid'),
               (atk.anon(), '42501', 'a visitor')) v(r, c, d);
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.list_late_online_payments_server()',
  'SYNC_NOT_HYBRID', 'LP03 a cloud business''s shop PC: its tablets ask the cloud themselves');

-- ---------------------------------------------------------------- LP04: given back in cash, once
SELECT pg_temp.drawer() AS d0 \gset
SELECT gen_random_uuid() AS k1 \gset
SELECT atk.val(atk.staff(901, 5003), pg_temp.give(:'k1', :t1, true)) AS r1 \gset
SELECT is((SELECT status FROM public.customer_online_payment WHERE id = :t1), 'refunded', 'LP04 c1''s 1,000 is given back');
SELECT is(pg_temp.drawer(), :d0 - 1000, 'LP04 the drawer shows 1,000 less');
SELECT is((SELECT row(amount, id_currency, id_staff, note)::text FROM public.add_take_money
            WHERE id_business = 901 AND id = (:'r1'::jsonb ->> 'id_add_take_money')::bigint),
  row(-1000.000, 5000::bigint, 5003::bigint, 'ZainCash · online payment ' || :t1 || ' given back')::text, 'LP04 the take-out names the payment and who gave it');
SELECT is((SELECT row(action, id_staff, details ->> 'from_drawer')::text FROM public.log
            WHERE id_business = 901 AND table_name = 'customer_online_payment' AND record_id = :t1),
  row('update', 5003::bigint, 'true')::text, 'LP04 the Log says who gave it back, and how');
SELECT is(atk.val(atk.staff(901, 5003), pg_temp.give(:'k1', :t1, true)), :'r1'::jsonb, 'LP04 (R) "Try again" with the same tap: the first answer');
SELECT is(pg_temp.drawer(), :d0 - 1000, 'LP04 (R) the drawer lowered once');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.give(gen_random_uuid(), :t1, true), 'PAYMENT_ALREADY_GIVEN_BACK', 'LP04 a second tablet''s tap');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.give(:'k1', :t1, false), 'REQUEST_KEY_REUSED', 'LP04 the same tap with another choice');
SELECT is((SELECT string_agg(e ->> 'id', ' ') FROM jsonb_array_elements(pg_temp.late(atk.staff(901, 5003))) e), :t2::text, 'LP04 only c1''s 500 is left');

-- ---------------------------------------------------------------- LP05: through ZainCash's own app: nothing leaves the drawer
SELECT is(atk.val(atk.owner(901), pg_temp.give(gen_random_uuid(), :t2, false)) -> 'id_add_take_money', 'null'::jsonb, 'LP05 the owner gives c1''s 500 back through the app');
SELECT is(pg_temp.drawer(), :d0 - 1000, 'LP05 the drawer did not move');
SELECT is((SELECT details ->> 'from_drawer' FROM public.log WHERE id_business = 901 AND table_name = 'customer_online_payment' AND record_id = :t2),
  'false', 'LP05 the Log says through the app');
SELECT is(pg_temp.late(atk.staff(901, 5003)), '[]'::jsonb, 'LP05 nothing left to give back');

-- ---------------------------------------------------------------- LP06 (A, C, D, F): refused, nothing saved
-- c2's 500 went on the open bill 5001 (LP01); c2 starts paying the rest; the cashier closes 5001 by card; ZainCash then says paid
SELECT final_total - paid AS rest5001 FROM public.reservation WHERE id_business = 901 AND id = 5001 \gset
SELECT pg_temp.try(atk.c(2), :rest5001, 'zc-lp-3') AS t3 \gset
SELECT atk.refused(atk.staff(901, 5003), pg_temp.give(gen_random_uuid(), :t3, false), 'PAYMENT_NOT_LATE', 'LP06 a try still at ZainCash');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.give(gen_random_uuid(), :t0, false), 'PAYMENT_NOT_LATE', 'LP06 a payment that is on its bill');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5001, 'payment', %s, 5000, 'card')$$, :rest5001),
  'LP setup: table 6 is closed by card');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t3, 'SUCCESS')), 'ok', 'LP06 paid after closing');
UPDATE public.customer_online_payment SET id_reservation_transaction = NULL WHERE id = :t3;   -- test legacy give_back guards on t3
-- the drawer holds less than the payment: in cash is refused before anything changes, through the app still works
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.record_add_take_money(gen_random_uuid(), %s, 5000)', -pg_temp.drawer()),
  'LP setup: the drawer is emptied') WHERE pg_temp.drawer() > 0;
SELECT atk.refused(atk.staff(901, 5003), pg_temp.give(gen_random_uuid(), :t3, true), 'INSUFFICIENT_FUNDS', 'LP06 more cash than the drawer holds');
SELECT atk.refused(r, q, c, 'LP06 refused: ' || d)
  FROM (VALUES (atk.staff(902, 5003), pg_temp.give(gen_random_uuid(), :t3, false), 'NOT_FOUND', 'another business''s staff'),
               (atk.staff(901, 5001), pg_temp.give(gen_random_uuid(), :t3, false), 'NO_PERMISSION', 'a waiter without corrections'),
               (atk.staff(901, 5004), pg_temp.give(gen_random_uuid(), :t3, false), 'STAFF_INACTIVE', 'a suspended staff member'),
               (atk.cust(atk.c(2)), pg_temp.give(gen_random_uuid(), :t3, false), 'NO_PERMISSION', 'the customer'),
               (atk.anon(), pg_temp.give(gen_random_uuid(), :t3, false), '42501', 'a visitor'),
               (atk.staff(901, 5003), format('SELECT public.give_back_online_payment(NULL, %s, false)', :t3), 'REQUEST_KEY_MISSING', 'no request key'),
               (atk.staff(901, 5003), 'SELECT public.give_back_online_payment(gen_random_uuid(), NULL, false)', 'INVALID_VALUE', 'no payment'),
               (atk.staff(901, 5003), format('SELECT public.give_back_online_payment(gen_random_uuid(), %s, NULL)', :t3), 'INVALID_VALUE', 'not saying how'),
               (atk.staff(901, 5003), pg_temp.give(gen_random_uuid(), 424242, false), 'NOT_FOUND', 'a payment that does not exist'),
               (atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.give_back_online_payment_server(gen_random_uuid(), %s)', :t3),
                'SYNC_NOT_HYBRID', 'a cloud business''s shop PC')) v(r, q, c, d);
SELECT is(atk.val(atk.staff(901, 5003), pg_temp.give(gen_random_uuid(), :t3, false)) ->> 'id', :t3::text, 'LP06 through the app it is given back');

-- ---------------------------------------------------------------- LP07 (E): the table holds the rule itself
SELECT throws_ok(format('UPDATE public.customer_online_payment SET status = %L WHERE id = %s', 'refunded', :t0), '23514', NULL,
  'LP07 a payment on its bill can never be marked given back, even written straight into the table');
SELECT is(atk.run(atk.staff(901, 5003), format('UPDATE public.customer_online_payment SET status = %L WHERE id = %s', 'refunded', :t0)), '42501',
  'LP07 no login writes the table');

-- ---------------------------------------------------------------- LP08 (M): a business on its shop PC
-- c1 starts a new bill's try while 901 is on the cloud; 901 moves to its shop PC; the shop PC closed the bill before the
-- payment came, so it marks the payment taken with no row (95_pay_online_shop_pc.sql OP07): now it is listed
SELECT atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), 5000, 'on_site')$$) ->> 'id_reservation' AS b8 \gset
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.join_reservation(901, %s, %L)', :b8,
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = :b8)), 'LP setup: c1 sits at the new bill');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.send_order(gen_random_uuid(), %s, '[{"id_product":5000,"quantity":1}]')$$, :b8),
  'LP setup: a cola');
SELECT pg_temp.try(atk.c(1), 700, 'zc-lp-8') AS t8 \gset
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t8, 'SUCCESS')), 'ok', 'LP08 paid while 901 works on its shop PC');
SELECT is(atk.val(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.list_late_online_payments_server()'), '[]'::jsonb,
  'LP08 not listed while its shop PC has not looked at it yet (it may still go on the bill)');
SELECT is(atk.val(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), format('SELECT public.mark_online_payments_taken(%L::jsonb)',
  jsonb_build_array(jsonb_build_object('id', :t8, 'id_reservation_transaction', NULL)))) ->> 'marked', '1', 'LP08 the shop PC found its bill closed');
SELECT is((SELECT string_agg(e ->> 'id', ' ') FROM jsonb_array_elements(atk.val(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
  'SELECT public.list_late_online_payments_server()')) e), :t8::text, 'LP08 the shop PC lists it for its tablets');
SELECT is(jsonb_array_length(pg_temp.late(atk.staff(901, 5003))), 1, 'LP08 the owner away from the shop sees it too');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.give(gen_random_uuid(), :t8, true), 'HYBRID_READ_ONLY', 'LP08 not given back on the cloud''s copy');
SELECT atk.refused(r, format('SELECT public.give_back_online_payment_server(gen_random_uuid(), %s)', :t8), c, 'LP08 refused: ' || d)
  FROM (VALUES (atk.staff(901, 5003), 'NO_PERMISSION', 'a staff login'), (atk.owner(901), 'NO_PERMISSION', 'the owner'),
               (atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-00000000dead'), 'SERVER_REPLACED', 'a PC switched off'),
               (atk.server(902, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SERVER_REPLACED', '901''s PC id under 902''s name')) v(r, c, d);
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.give_back_online_payment_server(NULL, 1)',
  'REQUEST_KEY_MISSING', 'LP08 refused: no request key');
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.give_back_online_payment_server(gen_random_uuid(), NULL)',
  'INVALID_VALUE', 'LP08 refused: no payment');
SELECT gen_random_uuid() AS k8 \gset
-- 0340: the answer carries what the shop PC records after it (it marks the cloud first): the payment's amount, currency, provider
SELECT jsonb_build_object('id', p.id, 'amount', p.amount, 'id_currency', p.id_currency, 'provider', g.provider)::text AS want8
  FROM public.customer_online_payment p JOIN public.business_payment_gateway g ON g.id_business = p.id_business AND g.id = p.id_business_payment_gateway
 WHERE p.id_business = 901 AND p.id = :t8 \gset
SELECT is(atk.val(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
  format('SELECT public.give_back_online_payment_server(%L, %s)', :'k8', :t8)), :'want8'::jsonb, 'LP08 the shop PC marks it given back');
SELECT is((SELECT status FROM public.customer_online_payment WHERE id = :t8), 'refunded', 'LP08 given back');
SELECT is((SELECT count(*) FROM public.log WHERE id_business = 901 AND table_name = 'customer_online_payment' AND record_id = :t8), 0::bigint,
  'LP08 no Log row on the cloud''s read-only copy: the shop PC wrote it');
SELECT is(atk.val(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
  format('SELECT public.give_back_online_payment_server(%L, %s)', :'k8', :t8)), :'want8'::jsonb,
  'LP08 (R) its reply was lost: the first answer, with what the shop PC records');
SELECT atk.refused(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'),
  format('SELECT public.give_back_online_payment_server(gen_random_uuid(), %s)', :t8), 'PAYMENT_ALREADY_GIVEN_BACK', 'LP08 another tablet''s tap');
UPDATE public.business SET sync_type = 'cloud' WHERE id = 901;

-- ---------------------------------------------------------------- LP09: guards
SELECT is((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login', 'fasolya_billing', 'fasolya_local_server', 'fasolya_payments']) r,
                unnest(ARRAY['public.fn_late_online_payments(bigint)', 'public.fn_give_back_online_payment(bigint,bigint)']) f
            WHERE has_function_privilege(r, f::regprocedure, 'EXECUTE')), 0::bigint, 'LP09 guard: the two inner functions are never called by a login');
SELECT is(to_regprocedure('public.record_online_payment_given_back(bigint,bigint,bigint,numeric,bigint,text,boolean)'), NULL,
  'LP09 the shop PC''s half is not on the cloud');

SELECT * FROM finish();
ROLLBACK;
