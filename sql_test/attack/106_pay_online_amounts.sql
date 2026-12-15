-- sql_test/attack/106_pay_online_amounts.sql — ONLINE PAYMENT GATEWAY RULE point 7 (0339, cloud): the Pay online window shows
-- what is pending and exactly what Pay charges. get_my_bill's pay_amounts {pending, left, mine} come from the same
-- calculation start_online_payment charges with (fn_bill_online_amounts), so a guest never reads one amount and pays another.
-- Before 0339 the phone worked them out without anyone's pending payments: Ali read 40,000 and was charged 25,000. 901's
-- bill 5000 holds one cola (1,500, typed by the waiter); c1 sits at it. 0342 (PA07): the amounts are exact, and only what is
-- charged goes down to the provider's step (fn_online_payment_step). Categories C (permission), M (modes), R (retry), V (values).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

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
CREATE FUNCTION pg_temp.shown() RETURNS jsonb LANGUAGE sql AS $f$
  SELECT atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(901)') -> 'pay_amounts' $f$;
CREATE FUNCTION pg_temp.start(p_choice text, p_amount numeric DEFAULT NULL) RETURNS jsonb LANGUAGE sql AS $f$
  SELECT atk.val(atk.cust(atk.c(1)), format('SELECT public.start_online_payment(gen_random_uuid(), 901, %L, %s)', p_choice, COALESCE(p_amount::text, 'NULL'))) $f$;

SELECT is(pg_temp.pay(format('SELECT public.save_payment_gateway(901, %s, %L, %L::jsonb, true, gen_random_uuid(), %L)',
  (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin), 'zaincash', '{"client_id":"758055f4a8044779"}', 'Pefp')), 'ok', 'PA setup: 901 saves ZainCash');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'PA setup: 901 switches it on');

-- ---------------------------------------------------------------- PA01: nothing paid yet
SELECT is(pg_temp.shown(), '{"pending": 0, "left": 1500, "mine": 0}'::jsonb, 'PA01 nothing pending: Pay full charges 1,500, Pay mine 0 (the waiter typed the cola)');

-- ---------------------------------------------------------------- PA02: a payment on the provider's page
SELECT (pg_temp.start('custom', 1000) ->> 'id')::bigint AS t1 \gset
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t1, 'zc-pa-1')), 'ok', 'PA02 setup: c1''s 1,000 is on ZainCash''s page');
SELECT is(pg_temp.shown(), '{"pending": 1000, "left": 500, "mine": 0}'::jsonb, 'PA02 the window shows 1,000 pending and 500 left (before 0339: 1,500 left)');
SELECT pg_temp.start('full') AS f2 \gset
SELECT is((:'f2'::jsonb ->> 'amount')::numeric, 500::numeric, 'PA02 and Pay full charges exactly the 500 the window showed');
SELECT is(pg_temp.shown(), '{"pending": 1500, "left": 0, "mine": 0}'::jsonb, 'PA02 now everything is pending: nothing left');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'full', NULL)$$, 'PAYMENT_WAITING',
  'PA02 (R) a third Pay full is refused, as the window said');

-- ---------------------------------------------------------------- PA03: an unpaid try stops being pending
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, false, %L)', (:'f2'::jsonb ->> 'id')::bigint, 'EXPIRED')), 'ok',
  'PA03 setup: the 500 was not paid');
SELECT is(pg_temp.shown(), '{"pending": 1000, "left": 500, "mine": 0}'::jsonb, 'PA03 the 500 is left again');

-- ---------------------------------------------------------------- PA04 (M): 200 paid on the cloud, then the move to the shop PC
SELECT (pg_temp.start('custom', 200) ->> 'id')::bigint AS t4 \gset
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t4, 'zc-pa-4')), 'ok', 'PA04 setup: c1''s 200 on ZainCash''s page');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t4, 'SUCCESS')), 'ok', 'PA04 setup: paid; the cloud puts it on the bill');
SELECT is(pg_temp.shown(), '{"pending": 1000, "left": 300, "mine": 0}'::jsonb, 'PA04 on the cloud: 200 paid, 1,000 pending, 300 left');
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;   -- a test setup step, as 95_pay_online_shop_pc
SELECT is(pg_temp.shown(), '{"pending": 1000, "left": 300, "mine": 0}'::jsonb,
  'PA04 after the move the 200 already on the bill is not pending again (0338 counted it twice: 100 left)');
SELECT pg_temp.start('custom', 300) AS f4 \gset
SELECT is((:'f4'::jsonb ->> 'amount')::numeric, 300::numeric, 'PA04 so the 300 left can be paid');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, false, %L)', (:'f4'::jsonb ->> 'id')::bigint, 'EXPIRED')), 'ok',
  'PA04 setup: that 300 is not paid');

-- ---------------------------------------------------------------- PA05 (M): hybrid: paid, not on the cloud's bill yet
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t1, 'SUCCESS')), 'ok', 'PA05 setup: ZainCash says the 1,000 is paid');
SELECT is(pg_temp.shown(), '{"pending": 1000, "left": 300, "mine": 0}'::jsonb,
  'PA05 paid but not on the bill yet: still shown pending, 300 left (the shop PC has not taken it)');

-- ---------------------------------------------------------------- PA06 (C): the calculation itself is not open to anyone
SELECT is(atk.run(r, 'SELECT public.fn_bill_online_amounts(901, 5000, ' || quote_literal(atk.c(1)) || '::uuid)'), '42501', 'PA06 refused: ' || d)
  FROM (VALUES (atk.cust(atk.c(1)), 'the customer'), (atk.cust(atk.c(3)), 'another business''s customer'),
               (atk.staff(901, 5003), 'staff'), (atk.owner(901), 'the owner'), (atk.anon(), 'anon')) v(r, d);

-- ---------------------------------------------------------------- PA07 (0342): exact amounts, one rounding: the provider's step
-- 901 back on the cloud; the dish priced 7,500.5 and ordered by c1 from the app.
UPDATE public.business SET sync_type = 'cloud' WHERE id = 901;   -- back to the cloud, as before PA04
SELECT is((SELECT public.fn_online_payment_step(p) FROM (VALUES ('zaincash'), ('fastpay'), ('qicard')) v(p) GROUP BY 1), 1::numeric,
  'PA07 ZainCash, FastPay and Qi Card all charge whole dinars');
SELECT is(public.fn_online_payment_step('paypal'), NULL, 'PA07 a provider it does not know has no step');
SELECT atk.allowed(atk.owner(901), 'SELECT public.set_product_price(5001, 7500.5)', 'PA07 setup: the dish costs 7,500.5');
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":1}]', 'on_site', NULL, NULL)$$,
  'PA07 setup: c1 orders the dish');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)',
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(1) AND id_business = 901 ORDER BY id DESC LIMIT 1)), 'PA07 setup: 901 accepts it');
SELECT is((atk.val(atk.cust(atk.c(1)), 'SELECT public.get_my_bill(901)') ->> 'my_total')::numeric, 7500.5::numeric,
  'PA07 "Only mine" is exact: 7,500.5 (before 0342 each dish was rounded: 7,501)');
SELECT is((pg_temp.shown() ->> 'mine')::numeric, 6300::numeric, 'PA07 Pay mine goes down to whole dinars only at the end: 7,500.5 less c1''s 1,200 paid online, 6,300');
SELECT is((pg_temp.shown() ->> 'left')::numeric, 8800::numeric, 'PA07 and so does Pay full: 9,000.5 less the 200 on the bill is 8,800.5, charged 8,800');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 100.5)$$, 'AMOUNT_DECIMALS',
  'PA07 a custom amount ZainCash cannot charge (100.5) is refused');
SELECT is((pg_temp.start('custom', 100) ->> 'amount')::numeric, 100::numeric, 'PA07 a whole number of the step (100) is taken');
SELECT is((pg_temp.start('mine') ->> 'amount')::numeric, 6200::numeric, 'PA07 Pay mine then charges what the window says: 6,200.5 less the 100 c1 is paying, 6,200');

SELECT * FROM finish();
ROLLBACK;
