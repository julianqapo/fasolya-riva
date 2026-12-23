-- sql_test/attack/128_order_flood.sql — one customer cannot fill a business's Online orders screen (ORDER FLOOD RULE, 0395, cloud;
-- owner, 2026-12-22): at most 3 takeaway and delivery orders waiting, at most 10 sent in 30 minutes. Each refusal fails before
-- 0395. Seed: c1 sits at 901's bill 5000, c3 and c5 sit nowhere; staff 5003 'all'.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- a statement written straight into a table, past every function: 'saved', a guard's code, or the SQLSTATE and the rule's name
CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_detail text; v_rule text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_detail = PG_EXCEPTION_DETAIL, v_rule = CONSTRAINT_NAME;
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' WHEN v_detail LIKE '{%code%' THEN v_detail::jsonb ->> 'code' ELSE v_state || ' ' || v_rule END;
  END;
END $f$;
CREATE FUNCTION pg_temp.take(p_c int, p_b bigint DEFAULT 901, p_key uuid DEFAULT gen_random_uuid()) RETURNS text LANGUAGE sql AS
  $f$ SELECT format($$SELECT public.checkout_order(%L, %s, '[{"id_product":5001,"quantity":1}]', 'takeaway')$$, p_key, p_b) $f$;
CREATE FUNCTION pg_temp.waiting(p_c int, p_b bigint DEFAULT 901) RETURNS bigint LANGUAGE sql AS
  $f$ SELECT count(DISTINCT order_group) FROM public.reservation_order_pending WHERE id_business = p_b AND id_customer = atk.c(p_c) AND status = 'pending' $f$;
CREATE FUNCTION pg_temp.last_waiting(p_c int, p_b bigint DEFAULT 901) RETURNS uuid LANGUAGE sql AS
  $f$ SELECT order_group FROM public.reservation_order_pending WHERE id_business = p_b AND id_customer = atk.c(p_c) AND status = 'pending' ORDER BY id DESC LIMIT 1 $f$;

-- OF01 three wait, the fourth is refused and nothing is saved
SELECT 'cccccccc-0000-4000-8000-0000000000f3'::uuid AS key3 \gset
SELECT atk.allowed(atk.cust(atk.c(5)), pg_temp.take(5), 'OF01 allowed: the first order');
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1},{"id_product":5001,"quantity":2}]',
  'delivery', 5000, 5000)$$, 'OF01 allowed: the second, a delivery of two dishes');
SELECT atk.allowed(atk.cust(atk.c(5)), pg_temp.take(5, 901, :'key3'), 'OF01 allowed: the third');
SELECT atk.refused(atk.cust(atk.c(5)), pg_temp.take(5), 'TOO_MANY_ORDERS', 'OF01 refused: a fourth while three wait');
SELECT atk.refused(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'delivery', 5000, 5000)$$,
  'TOO_MANY_ORDERS', 'OF01 refused: a delivery counts the same');
-- "Try again" after a lost answer is the same order, not a fourth
SELECT atk.allowed(atk.cust(atk.c(5)), pg_temp.take(5, 901, :'key3'), 'OF01 allowed: the third sent again with its own key');
SELECT is(pg_temp.waiting(5), 3::bigint, 'OF01 three wait: whole orders count, not their dishes');

-- OF02 only this customer, only here
SELECT atk.allowed(atk.cust(atk.c(3)), pg_temp.take(3), 'OF02 allowed: another customer orders at the same place');
SELECT atk.allowed(atk.cust(atk.c(5)), pg_temp.take(5, 902), 'OF02 allowed: the same customer orders at another place');

-- OF03 orders at a table never count: c1's table sends six rounds before the waiter answers, and may still order a takeaway
SELECT is((SELECT count(*) FROM generate_series(1, 6) n WHERE atk.run(atk.cust(atk.c(1)),
  $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5000,"quantity":1}]', 'on_site')$$) = 'ok'), 6::bigint, 'OF03 allowed: six rounds at the table');
SELECT atk.allowed(atk.cust(atk.c(1)), pg_temp.take(1), 'OF03 allowed: a takeaway beside them');

-- OF04 once staff answer one, the customer may order again
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)', pg_temp.last_waiting(5)), 'OF04 staff accept one');
SELECT atk.allowed(atk.cust(atk.c(5)), pg_temp.take(5), 'OF04 allowed: another in its place');
SELECT atk.refused(atk.cust(atk.c(5)), pg_temp.take(5), 'TOO_MANY_ORDERS', 'OF04 refused again at three');

-- OF05 a cancelled order sent again counts too: cancel one, order another, bring the first back
SELECT pg_temp.last_waiting(5) AS again \gset
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.cancel_pending_order(901, %L)', :'again'), 'OF05 setup: c5 cancels one');
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.restore_cancelled_order(901, %L)', :'again'), 'OF05 allowed: sent again while two others wait');
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.cancel_pending_order(901, %L)', :'again'), 'OF05 setup: cancelled again');
SELECT atk.allowed(atk.cust(atk.c(5)), pg_temp.take(5), 'OF05 setup: another in its place');
SELECT atk.refused(atk.cust(atk.c(5)), format('SELECT public.restore_cancelled_order(901, %L)', :'again'), 'TOO_MANY_ORDERS', 'OF05 refused: it would be a fourth');

-- OF06 sending and cancelling in a loop: ten in 30 minutes, then no more until time has passed. c3 sent one above
CREATE FUNCTION pg_temp.send_and_cancel(p_c int) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v text := atk.run(atk.cust(atk.c(p_c)), pg_temp.take(p_c));
BEGIN
  IF v <> 'ok' THEN RETURN v; END IF;
  RETURN atk.run(atk.cust(atk.c(p_c)), format('SELECT public.cancel_pending_order(901, %L)', pg_temp.last_waiting(p_c)));
END $f$;
SELECT is((SELECT count(*) FROM generate_series(1, 9) n WHERE pg_temp.send_and_cancel(3) = 'ok'), 9::bigint, 'OF06 setup: nine more sent and cancelled, ten in all');
SELECT atk.refused(atk.cust(atk.c(3)), pg_temp.take(3), 'TOO_MANY_ORDERS', 'OF06 refused: an eleventh in 30 minutes, though only one waits');
UPDATE public.reservation_order_pending SET created_at = now() - interval '31 minutes' WHERE id_customer = atk.c(3) AND status = 'cancelled';
SELECT atk.allowed(atk.cust(atk.c(3)), pg_temp.take(3), 'OF06 allowed: half an hour later');

-- OF07 the table itself refuses it, written past every function (DATABASE IS THE GATE RULE), also many in one statement
SELECT is(pg_temp.direct(format($$INSERT INTO public.reservation_order_pending (id_business, order_group, order_type, id_product, quantity, id_customer)
  VALUES (901, gen_random_uuid(), 'takeaway', 5001, 1, %L)$$, atk.c(5))), 'TOO_MANY_ORDERS', 'OF07 a fourth written straight into the table');
SELECT is(pg_temp.direct($$INSERT INTO public.reservation_order_pending (id_business, order_group, order_type, id_product, quantity, id_customer)
  SELECT 902, gen_random_uuid(), 'takeaway', 5001, 1, '00000000-0000-4000-8000-0000000000f9' FROM generate_series(1, 4)$$), 'TOO_MANY_ORDERS', 'OF07 four in one statement');
SELECT is(pg_temp.direct($$INSERT INTO public.reservation_order_pending (id_business, order_group, order_type, id_product, quantity, id_customer)
  SELECT 902, '00000000-0000-4000-8000-0000000000fa', 'takeaway', 5001, 1, '00000000-0000-4000-8000-0000000000f9' FROM generate_series(1, 200)$$), 'saved',
  'OF07 allowed: one order of 200 lines');

-- OF08 more than three waiting from before the rule: nothing else that happens to them is refused
ALTER TABLE public.reservation_order_pending DISABLE TRIGGER trg_reservation_order_pending_limit;
INSERT INTO public.reservation_order_pending (id_business, order_group, order_type, id_product, quantity, id_customer)
  SELECT 902, gen_random_uuid(), 'takeaway', 5001, 1, atk.c(1) FROM generate_series(1, 5);
ALTER TABLE public.reservation_order_pending ENABLE TRIGGER trg_reservation_order_pending_limit;
SELECT is(pg_temp.waiting(1, 902), 5::bigint, 'OF08 setup: five wait from before the rule');
SELECT is(pg_temp.direct(format($$UPDATE public.reservation_order_pending SET note = 'no onions' WHERE id_business = 902 AND id_customer = %L$$, atk.c(1))), 'saved',
  'OF08 a change to them is saved');
SELECT atk.allowed(atk.staff(902, 5003), format('SELECT public.approve_online_order_cloud(%L)', pg_temp.last_waiting(1, 902)), 'OF08 staff accept one');
SELECT atk.allowed(atk.cust(atk.c(1)), format('SELECT public.cancel_pending_order(902, %L)', pg_temp.last_waiting(1, 902)), 'OF08 the customer cancels one');
UPDATE public.reservation_order_pending SET created_at = now() - interval '31 minutes' WHERE id_business = 902 AND id_customer = atk.c(1) AND status = 'pending';
SELECT ok(public.expire_waiting_orders() >= 1, 'OF08 the rest expire');
SELECT is(pg_temp.waiting(1, 902), 0::bigint, 'OF08 none waits any more');

SELECT * FROM finish();
ROLLBACK;
