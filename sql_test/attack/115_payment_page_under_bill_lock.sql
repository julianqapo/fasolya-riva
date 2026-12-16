-- sql_test/attack/115_payment_page_under_bill_lock.sql — ONLINE PAYMENT GATEWAY RULE point 7 (0361, cloud): a try gets the
-- provider's page (set_online_payment_ref) only under its bill's lock, and a try that pays a bill only while the bill's money
-- still covers it (trg_online_payment_ref_in_time, held by the table). c1 (Sara) sits at 901's bill 5000; c5 (Ali) joins it;
-- each orders from the app and 901 accepts: the bill is 48,000 (as 92_pay_online.sql). Time cannot pass in a test: a try's
-- start is moved back (a test setup step), the way the clock would have moved between two requests.
-- Categories E (direct writes), G (table rules), R (retry).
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
-- refused with its code, and every row of every table as it was
CREATE FUNCTION pg_temp.pay_refused(p_sql text, p_code text, p_label text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_before text := atk.fp(); v_got text;
BEGIN
  v_got := pg_temp.pay(p_sql);
  RETURN is(v_got || CASE WHEN v_before = atk.fp() THEN '' ELSE ' (DATA CHANGED)' END, p_code, p_label);
END $f$;
-- a statement straight into a table as the database owner, past every function: its error code, or 'saved'
CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_detail text; v_state text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL, v_state = RETURNED_SQLSTATE;
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' WHEN v_detail LIKE '{%code%' THEN COALESCE(v_detail::jsonb ->> 'code', v_state) ELSE v_state END;
  END;
END $f$;
CREATE FUNCTION pg_temp.start(p_choice text, p_amount numeric DEFAULT NULL) RETURNS text LANGUAGE sql AS
  $f$ SELECT format('SELECT public.start_online_payment(gen_random_uuid(), 901, %L, %s)', p_choice, COALESCE(p_amount::text, 'NULL')) $f$;
CREATE FUNCTION pg_temp.ref(p_id bigint, p_ref text) RETURNS text LANGUAGE sql AS
  $f$ SELECT format('SELECT public.set_online_payment_ref(901, %s, %L)', p_id, p_ref) $f$;
CREATE FUNCTION pg_temp.made_ago(p_id bigint, p_secs int) RETURNS void LANGUAGE sql AS
  $f$ UPDATE public.customer_online_payment SET created_at = now() - make_interval(secs => p_secs) WHERE id = p_id $f$;
CREATE FUNCTION pg_temp.ended(p_id bigint) RETURNS text LANGUAGE sql AS
  $f$ SELECT pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, false, %L)', p_id, 'FAILED')) $f$;
CREATE FUNCTION pg_temp.left5000() RETURNS numeric LANGUAGE sql AS
  $f$ SELECT final_total - paid FROM public.reservation WHERE id_business = 901 AND id = 5000 $f$;

-- c5 sits down at c1's table; each orders from the phone and 901 accepts; 901 saves ZainCash and switches it on
SELECT atk.allowed(atk.cust(atk.c(5)), format('SELECT public.join_reservation(901, 5000, %L)',
  (SELECT join_token FROM public.reservation WHERE id_business = 901 AND id = 5000)), 'PL setup: c5 joins c1''s table');
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":2}]', 'on_site', NULL, NULL)$$,
  'PL setup: c1 orders two dishes');
SELECT atk.allowed(atk.cust(atk.c(5)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":1},{"id_product":5000,"quantity":1}]', 'on_site', NULL, NULL)$$,
  'PL setup: c5 orders a dish and a cola');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)', o.order_group), 'PL setup: 901 accepts')
  FROM (SELECT DISTINCT ON (id_customer) order_group FROM public.reservation_order_pending
         WHERE id_business = 901 AND id_customer IN (atk.c(1), atk.c(5)) ORDER BY id_customer, id DESC) o;
SELECT is(pg_temp.left5000(), 48000::numeric, 'PL setup: 48,000 left on the bill');
SELECT is(pg_temp.pay(format('SELECT public.save_payment_gateway(901, %s, %L, %L::jsonb, true, gen_random_uuid(), %L)',
  (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin), 'zaincash', '{"client_id":"758055f4a8044779"}', 'Pefp')), 'ok', 'PL setup: 901 saves ZainCash');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'PL setup: 901 switches it on');

-- ---------------------------------------------------------------- PL01 (R): the race at the end of the minute
-- Sara taps Pay full; ZainCash is slow. At 60.1 seconds her try no longer holds the bill, and Ali's Pay full starts. Sara's
-- save began at 59.9 seconds, when her try still held: before 0361 it waited for nothing and gave her the page too.
SELECT (atk.val(atk.cust(atk.c(1)), pg_temp.start('full')) ->> 'id')::bigint AS sara \gset
SELECT pg_temp.made_ago(:sara, 61);
SELECT atk.val(atk.cust(atk.c(5)), pg_temp.start('full')) AS ali_try \gset
SELECT is((:'ali_try'::jsonb ->> 'amount')::numeric, 48000::numeric, 'PL01 setup: Ali''s Pay full starts at 60.1 seconds: 48,000 (Sara''s try no longer holds it)');
SELECT (:'ali_try'::jsonb ->> 'id')::bigint AS ali \gset
-- Sara's save, begun at 59.9 seconds (her try still holding then)
SELECT pg_temp.made_ago(:sara, 59);
SELECT pg_temp.pay_refused(pg_temp.ref(:sara, 'zc-sara'), 'PAYMENT_TRY_FAILED',
  'PL01 Sara''s page is refused: Ali is paying the same 48,000 (before 0361 she got it, and both paid)');
SELECT pg_temp.pay_refused(pg_temp.ref(:sara, 'zc-sara'), 'PAYMENT_TRY_FAILED', 'PL01 (R) her save tried again: still refused');
SELECT is(pg_temp.direct(format($$UPDATE public.customer_online_payment SET provider_ref = 'zc-sara' WHERE id = %s$$, :sara)),
  'PAYMENT_TRY_FAILED', 'PL01 (E, G) the id written straight into the table, past set_online_payment_ref: refused by the table');
SELECT is((SELECT provider_ref FROM public.customer_online_payment WHERE id = :sara), NULL, 'PL01 Sara''s try has no page');
-- a few seconds later, Ali's own save: Sara's try no longer holds anything
SELECT pg_temp.made_ago(:sara, 65);
SELECT is(pg_temp.pay(pg_temp.ref(:ali, 'zc-ali')), 'ok', 'PL01 Ali gets his page: only one of them pays the 48,000');
SELECT is(pg_temp.ended(:ali), 'ok', 'PL setup: Ali''s payment fails on ZainCash''s page');

-- ---------------------------------------------------------------- PL02: two parts that fit the bill both get their page
SELECT (atk.val(atk.cust(atk.c(1)), pg_temp.start('custom', 15000)) ->> 'id')::bigint AS p1 \gset
SELECT (atk.val(atk.cust(atk.c(5)), pg_temp.start('custom', 25000)) ->> 'id')::bigint AS p2 \gset
SELECT is(pg_temp.pay(pg_temp.ref(:p2, 'zc-p2')), 'ok', 'PL02 Ali''s 25,000 gets its page');
SELECT is(pg_temp.pay(pg_temp.ref(:p1, 'zc-p1')), 'ok', 'PL02 Sara''s 15,000 too: 40,000 of 48,000, the money covers both');
SELECT is(pg_temp.ended(:p1) || pg_temp.ended(:p2), 'okok', 'PL setup: both fail on ZainCash''s page');

-- ---------------------------------------------------------------- PL03: the cashier took the money meanwhile
SELECT (atk.val(atk.cust(atk.c(1)), pg_temp.start('full')) ->> 'id')::bigint AS p3 \gset
SELECT atk.allowed(atk.staff(901, 5003), $$SELECT public.record_payment(gen_random_uuid(), 5000, 48000, 5000, 'cash')$$,
  'PL03 setup: while ZainCash is slow, Sara''s friend pays the 48,000 in cash at the cashier');
SELECT pg_temp.pay_refused(pg_temp.ref(:p3, 'zc-p3'), 'PAYMENT_TRY_FAILED',
  'PL03 Sara gets no page: the bill is paid (before 0361 she paid 48,000 more, for the cashier to give back)');

-- ---------------------------------------------------------------- PL04: guards
SELECT is((SELECT count(*) FROM pg_trigger WHERE tgrelid = 'public.customer_online_payment'::regclass
            AND tgname = 'trg_online_payment_ref_in_time' AND tgenabled <> 'D'), 1::bigint, 'PL04 guard: the table''s check is on');
SELECT ok((SELECT prosrc FROM pg_proc WHERE oid = 'public.set_online_payment_ref(bigint,bigint,text)'::regprocedure)
            ~ 'FROM public\.reservation WHERE .* FOR UPDATE',
  'PL04 guard: set_online_payment_ref takes the bill''s lock before the page is saved');

SELECT * FROM finish();
ROLLBACK;
