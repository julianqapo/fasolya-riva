-- sql_test/attack/146_online_payment_ref_lock_and_overpaid.sql — 0435 (cloud):
-- 1. set_online_payment_ref acquires the business advisory lock first and enforces its checks cleanly.
-- 2. finish_online_payment and my_online_payment report "overpaid": false for normal bill/debt payments and
--    failed/pending tries, and "overpaid": true for late bill overpayments (bill closed before confirm) and
--    late debt overpayments (debt paid before confirm), on both the initial finish and repeat/read calls.
-- Restaurant 901: base IQD 5000; bill 5000 (c1 seated, 1,500 IQD cola), bill 5001 (1,500 IQD cola); staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

CREATE FUNCTION pg_temp.pay_val(p_sql text) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE v jsonb;
BEGIN
  SET LOCAL ROLE fasolya_payments;
  EXECUTE p_sql INTO v;
  RESET ROLE;
  RETURN v;
END $f$;

CREATE FUNCTION pg_temp.pay_run(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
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

-- enable ZainCash on 901
SELECT id AS owner901 FROM public.staff WHERE id_business = 901 AND is_admin \gset
SELECT is(pg_temp.pay_run(format('SELECT public.save_payment_gateway(901, %s, ''zaincash'', ''{"client_id":"758055f4a8044779"}''::jsonb, true, gen_random_uuid(), ''Pefp'')', :owner901)),
  'ok', 'OP00 setup: save ZainCash gateway');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'OP00 setup: enable ZainCash');

-- ── OP01: normal bill online payment -> overpaid = false ─────────────────────────────────────────────────────────────
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 500, 'zaincash')$$) ->> 'id')::bigint AS p1 \gset
SELECT is((atk.val(atk.cust(atk.c(1)), format('SELECT public.my_online_payment(901, %s)', :p1)) ->> 'overpaid')::boolean, false,
  'OP01: pending try reports overpaid = false');
SELECT is(pg_temp.pay_run(format('SELECT public.set_online_payment_ref(901, %s, ''zc-op-1'')', :p1)), 'ok',
  'OP01: set_online_payment_ref succeeds under business advisory lock');
SELECT is(pg_temp.pay_run(format('SELECT public.set_online_payment_ref(901, %s, ''zc-op-1b'')', :p1)), 'INVALID_VALUE',
  'OP01: second set_online_payment_ref still refused with INVALID_VALUE');
SELECT pg_temp.pay_val(format('SELECT public.finish_online_payment(901, %s, true, ''SUCCESS'')', :p1)) AS r1 \gset
SELECT is(:'r1'::jsonb ->> 'status', 'paid', 'OP01: normal bill try paid');
SELECT is((:'r1'::jsonb ->> 'overpaid')::boolean, false, 'OP01: normal bill payment reports overpaid = false');
SELECT is((pg_temp.pay_val(format('SELECT public.finish_online_payment(901, %s, true, ''SUCCESS'')', :p1)) ->> 'overpaid')::boolean, false,
  'OP01: repeat finish_online_payment on normal bill payment reports overpaid = false');
SELECT is((atk.val(atk.cust(atk.c(1)), format('SELECT public.my_online_payment(901, %s)', :p1)) ->> 'overpaid')::boolean, false,
  'OP01: my_online_payment on normal bill payment reports overpaid = false');

-- ── OP02: late bill online payment (bill closed before provider confirms) -> overpaid = true ─────────────────────────
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 1000, 'zaincash')$$) ->> 'id')::bigint AS p2 \gset
SELECT is(pg_temp.pay_run(format('SELECT public.set_online_payment_ref(901, %s, ''zc-op-2'')', :p2)), 'ok',
  'OP02 setup: provider ref saved while bill open');
-- cashier closes bill 5000 with remaining 1,000 cash before provider confirms
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.close_bill(gen_random_uuid(), 5000, 'payment', 1000, 5000, 'cash')$$,
  'OP02 setup: bill 5000 closed by cashier');
SELECT pg_temp.pay_val(format('SELECT public.finish_online_payment(901, %s, true, ''SUCCESS'')', :p2)) AS r2 \gset
SELECT is(:'r2'::jsonb ->> 'status', 'paid', 'OP02: late bill try marked paid');
SELECT is((:'r2'::jsonb ->> 'overpaid')::boolean, true, 'OP02: late bill payment finish_online_payment reports overpaid = true');
SELECT is((pg_temp.pay_val(format('SELECT public.finish_online_payment(901, %s, true, ''SUCCESS'')', :p2)) ->> 'overpaid')::boolean, true,
  'OP02: repeat finish_online_payment on late bill payment still reports overpaid = true');
SELECT is((atk.val(atk.cust(atk.c(1)), format('SELECT public.my_online_payment(901, %s)', :p2)) ->> 'overpaid')::boolean, true,
  'OP02: my_online_payment on late bill payment reports overpaid = true');

-- ── OP03: debt online payment (normal vs late after cashier took cash) ───────────────────────────────────────────────
-- c1 joins bill 5001 and confirms 1,500 debt
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.join_reservation(901, 5001, %L)',
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = 5001)), 'OP03 setup: c1 joins bill 5001');
SELECT id AS j2 FROM public.join_table WHERE id_business = 901 AND id_customer = atk.c(1) AND id_reservation = 5001 AND NOT is_discharged \gset
SELECT (atk.val(atk.staff(901, 5003), format('SELECT public.ask_debt(%s, 1500)', :j2)) ->> 'id')::bigint AS req2 \gset
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.answer_debt_request(901, %s, true, 5001)', :req2), 'OP03 setup: c1 confirms 1,500');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.close_bill(gen_random_uuid(), 5001, 'split', p_debts => '[{"id_debt_request":%s,"amount":1500}]')$$, :req2),
  'OP03 setup: bill 5001 closed on c1 debt');
SELECT id AS bc1 FROM public.business_customer WHERE id_business = 901 AND id_customer = atk.c(1) AND NOT is_deleted \gset
SELECT (atk.val(atk.cust(atk.c(1)), 'SELECT public.list_my_debts()') -> 0 ->> 'id')::bigint AS debt1 \gset

-- normal partial debt payment (500) -> overpaid = false
SELECT (atk.val(atk.cust(atk.c(1)), format('SELECT public.start_debt_payment(gen_random_uuid(), 901, %s, 500, ''zaincash'')', :debt1)) ->> 'id')::bigint AS pd1 \gset
SELECT is(pg_temp.pay_run(format('SELECT public.set_online_payment_ref(901, %s, ''zc-op-d1'')', :pd1)), 'ok', 'OP03 setup: debt ref 1');
SELECT pg_temp.pay_val(format('SELECT public.finish_online_payment(901, %s, true, ''SUCCESS'')', :pd1)) AS rd1 \gset
SELECT is((:'rd1'::jsonb ->> 'overpaid')::boolean, false, 'OP03: normal debt payment reports overpaid = false');
SELECT is((atk.val(atk.cust(atk.c(1)), format('SELECT public.my_online_payment(901, %s)', :pd1)) ->> 'overpaid')::boolean, false,
  'OP03: my_online_payment on normal debt payment reports overpaid = false');

-- late debt payment (1,000 started online, cashier collects 1,000 cash before provider confirms) -> overpaid = true
SELECT (atk.val(atk.cust(atk.c(1)), format('SELECT public.start_debt_payment(gen_random_uuid(), 901, %s, 1000, ''zaincash'')', :debt1)) ->> 'id')::bigint AS pd2 \gset
SELECT is(pg_temp.pay_run(format('SELECT public.set_online_payment_ref(901, %s, ''zc-op-d2'')', :pd2)), 'ok', 'OP03 setup: debt ref 2');
SELECT atk.allowed(atk.staff(901, 5003), format($$SELECT public.record_debt_payment(gen_random_uuid(), %s, 5001, 1000, 5000, 'cash')$$, :bc1),
  'OP03 setup: cashier collects remaining 1,000 debt in cash');
SELECT pg_temp.pay_val(format('SELECT public.finish_online_payment(901, %s, true, ''SUCCESS'')', :pd2)) AS rd2 \gset
SELECT is(:'rd2'::jsonb ->> 'status', 'paid', 'OP03: late debt try marked paid');
SELECT is((:'rd2'::jsonb ->> 'overpaid')::boolean, true, 'OP03: late debt payment finish_online_payment reports overpaid = true');
SELECT is((pg_temp.pay_val(format('SELECT public.finish_online_payment(901, %s, true, ''SUCCESS'')', :pd2)) ->> 'overpaid')::boolean, true,
  'OP03: repeat finish_online_payment on late debt payment reports overpaid = true');
SELECT is((atk.val(atk.cust(atk.c(1)), format('SELECT public.my_online_payment(901, %s)', :pd2)) ->> 'overpaid')::boolean, true,
  'OP03: my_online_payment on late debt payment reports overpaid = true');

-- ── OP04: failed try -> overpaid = false ─────────────────────────────────────────────────────────────────────────────
SELECT (atk.val(atk.owner(901), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS b_fail \gset
SELECT atk.val(atk.owner(901), format('SELECT public.send_order(gen_random_uuid(), %s, ''[{"id_product":5001,"quantity":1}]'')', :b_fail));
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.join_reservation(901, %s, %L)', :b_fail,
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = :b_fail)), 'OP04 setup: c1 joins open bill');
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 500, 'zaincash')$$) ->> 'id')::bigint AS pf \gset
SELECT pg_temp.pay_val(format('SELECT public.finish_online_payment(901, %s, false, ''FAILED'')', :pf)) AS rf \gset
SELECT is(:'rf'::jsonb ->> 'status', 'failed', 'OP04: failed try marked failed');
SELECT is((:'rf'::jsonb ->> 'overpaid')::boolean, false, 'OP04: failed try reports overpaid = false');
SELECT is((atk.val(atk.cust(atk.c(1)), format('SELECT public.my_online_payment(901, %s)', :pf)) ->> 'overpaid')::boolean, false,
  'OP04: my_online_payment on failed try reports overpaid = false');

SELECT * FROM finish();
ROLLBACK;
