-- sql_test/attack/96_payment_sweep.sql — ONLINE PAYMENT GATEWAY RULE point 9 (0302, cloud): the payment sweep. Every minute
-- wake_payment_sweep wakes the payment-sweep cloud function when a try waits without an answer; it asks the provider about the
-- tries list_waiting_online_payments gives (pending, started by the provider, 1 minute to 24 hours old: every minute the first
-- hour, then every 10 minutes of the try's age, 0316; newest first) and records "paid", and "failed" once the list says it is
-- final (over an hour old), with finish_online_payment. c1 sits at 901's bill 5000 and pays with ZainCash and Qi Card; c1 never comes back
-- from the provider's page, so only the sweep can tell the bill. Categories C (permission), D (anonymous), M (modes), R (retry).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- the payment-gateway and payment-sweep cloud functions' role (as 92_pay_online.sql)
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
-- what the sweep reads, as its role, for the four test businesses only (901-904), in its own order. Why: the list is every
-- business's, and the development database holds real ones; a try waiting there (2026-12-14: one from a person trying Pay
-- online) made every PS01 and PS02 count fail on the development database, though the function was right
CREATE FUNCTION pg_temp.waiting() RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE v jsonb;
BEGIN
  SET LOCAL ROLE fasolya_payments;
  v := public.list_waiting_online_payments();
  RESET ROLE;
  RETURN COALESCE((SELECT jsonb_agg(e ORDER BY n) FROM jsonb_array_elements(v) WITH ORDINALITY x(e, n)
                    WHERE (e ->> 'id_business')::bigint BETWEEN 901 AND 904), '[]'::jsonb);
END $f$;
-- a try the customer started n minutes ago (time cannot pass in a test: the start is moved back, a test setup step)
CREATE FUNCTION pg_temp.age(p_id bigint, p_minutes int) RETURNS void LANGUAGE sql AS
  $f$ UPDATE public.customer_online_payment SET created_at = now() - make_interval(mins => p_minutes) WHERE id = p_id $f$;
CREATE FUNCTION pg_temp.left5000() RETURNS numeric LANGUAGE sql AS
  $f$ SELECT final_total - paid FROM public.reservation WHERE id_business = 901 AND id = 5000 $f$;

-- 901 saves ZainCash and Qi Card and switches both on
SELECT is(pg_temp.pay(format('SELECT public.save_payment_gateway(901, %s, %L, %L::jsonb, true, gen_random_uuid(), %L)',
  (SELECT id FROM public.staff WHERE id_business = 901 AND is_admin), p, s, 'Pefp')), 'ok', 'PS setup: 901 saves ' || p)
  FROM (VALUES ('zaincash', '{"client_id":"758055f4a8044779"}'), ('qicard', '{"terminal_id":"237984","username":"paymentgatewaytest"}')) v(p, s);
SELECT atk.allowed(atk.owner(901), format('SELECT public.set_payment_gateway_enabled(%L, true)', p), 'PS setup: 901 switches on ' || p)
  FROM unnest(ARRAY['zaincash', 'qicard']) p;

-- ---------------------------------------------------------------- PS01: which tries the sweep asks about
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 1000)$$) ->> 'id')::bigint AS t1 \gset
SELECT pg_temp.age(:t1, 5);
SELECT is(pg_temp.waiting(), '[]'::jsonb, 'PS01 a try the provider never started (no reference) cannot be asked about');
-- (a try gets its reference within its first minute, 0317)
SELECT pg_temp.age(:t1, 0);
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t1, 'zc-ps-1')), 'ok', 'PS setup: ZainCash started c1''s 1,000');
SELECT is(pg_temp.waiting(), '[]'::jsonb, 'PS01 under a minute old: the customer''s own way back asks first');
SELECT pg_temp.age(:t1, 2);
SELECT is(pg_temp.waiting(), jsonb_build_array(jsonb_build_object('id_business', 901, 'id', :t1, 'provider', 'zaincash', 'provider_ref', 'zc-ps-1',
  'final', false)), 'PS01 two minutes with no answer: listed with its business, provider and reference; a "failed" is not final yet');
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 500, 'qicard')$$) ->> 'id')::bigint AS t2 \gset
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t2, 'qi-ps-2')), 'ok', 'PS setup: Qi Card started c1''s 500');
SELECT pg_temp.age(:t2, 30);
SELECT is((SELECT jsonb_agg((e ->> 'id')::bigint) FROM jsonb_array_elements(pg_temp.waiting()) e), jsonb_build_array(:t1, :t2),
  'PS01 both, newest first (a try under 15 minutes still holds the bill, so it is asked first)');
SELECT is(pg_temp.waiting() -> 1 ->> 'provider', 'qicard', 'PS01 each with its own provider');
-- 0316: asked for 24 hours (before, never after the first hour: a provider down that long left a paid try pending for ever);
-- after the first hour only when its age in whole minutes ends in 0, and then a "failed" is final
-- the ids listed once a try is n minutes old, in that order (aged first, then read)
CREATE FUNCTION pg_temp.ids_at(p_id bigint, p_minutes int) RETURNS jsonb LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM pg_temp.age(p_id, p_minutes);
  RETURN (SELECT COALESCE(jsonb_agg((e ->> 'id')::bigint), '[]') FROM jsonb_array_elements(pg_temp.waiting()) e);
END $f$;
SELECT is(pg_temp.ids_at(:t2, v.m), CASE WHEN v.asked THEN jsonb_build_array(:t1, :t2) ELSE jsonb_build_array(:t1) END, 'PS01 ' || v.why)
  FROM (VALUES (59, true, '59 minutes old: still every minute'), (61, false, '61 minutes: after the first hour, not every minute'),
               (70, true, '70 minutes: asked every 10 minutes'), (125, false, '2 hours 5 minutes: not this minute'),
               (1430, true, '23 hours 50 minutes: still asked'), (1450, false, 'over 24 hours: no longer asked'),
               (1440, false, 'exactly 24 hours: no longer asked')) v(m, asked, why);
SELECT pg_temp.age(:t2, 59);
SELECT is(pg_temp.waiting() -> 1 -> 'final', 'false'::jsonb, 'PS01 under an hour: a "failed" is not final (the customer may still pay on the page)');
SELECT pg_temp.age(:t2, 90);
SELECT is(pg_temp.waiting() -> 1 -> 'final', 'true'::jsonb, 'PS01 over an hour: a "failed" is final (the page can no longer be used)');
SELECT pg_temp.age(:t2, 30);

-- ---------------------------------------------------------------- PS02 (R): the sweep hears "paid"; the bill gets it once
SELECT pg_temp.age(:t2, 20);
SELECT pg_temp.left5000() AS before \gset
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t2, 'SUCCESS')), 'ok',
  'PS02 the sweep: Qi Card says c1''s 500 is paid, 20 minutes after c1 left its page');
SELECT is(pg_temp.left5000(), :before - 500, 'PS02 table 4''s bill shows the 500 paid');
SELECT is((SELECT t.note FROM public.reservation_transaction t JOIN public.customer_online_payment p
            ON p.id_business = t.id_business AND p.id_reservation_transaction = t.id WHERE p.id = :t2),
  'Qi Card · online payment ' || :t2, 'PS02 noted with Qi Card and the try, not ZainCash (0302)');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t2, 'SUCCESS')), 'ok',
  'PS02 c1''s phone comes back after all and asks again');
SELECT is(pg_temp.left5000(), :before - 500, 'PS02 nothing paid twice');
SELECT is((SELECT jsonb_agg((e ->> 'id')::bigint) FROM jsonb_array_elements(pg_temp.waiting()) e), jsonb_build_array(:t1),
  'PS02 a paid try is no longer asked about');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, false, %L)', :t1, 'FAILED')), 'ok', 'PS02 c1''s 1,000 failed');
SELECT is(pg_temp.waiting(), '[]'::jsonb, 'PS02 a failed try is no longer asked about');

-- ---------------------------------------------------------------- PS03 (M): a business on its shop PC: paid, for its PC to take
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 901;   -- a test setup step, as 95_pay_online_shop_pc.sql
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 700)$$) ->> 'id')::bigint AS t3 \gset
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t3, 'zc-ps-3')), 'ok', 'PS setup: ZainCash started c1''s 700');
SELECT pg_temp.age(:t3, 3);
SELECT is(pg_temp.waiting() -> 0 ->> 'id', :t3::text, 'PS03 a hybrid business''s try is asked about too (the cloud holds the tries)');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t3, 'SUCCESS')), 'ok', 'PS03 the sweep hears paid');
SELECT is(atk.val(atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'SELECT public.list_online_payments()') -> 0 ->> 'id',
  :t3::text, 'PS03 and 901''s shop PC lists it to put on its bill');

-- ---------------------------------------------------------------- PS04 (C, D): nobody else reads the list or wakes the sweep
SELECT is(atk.run(r, 'SELECT public.list_waiting_online_payments()'), '42501', 'PS04 refused: ' || d)
  FROM (VALUES (atk.owner(901), 'the owner'), (atk.staff(901, 5003), 'staff'), (atk.cust(atk.c(1)), 'the customer who pays'),
               (atk.anon(), 'anon'), (atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'the shop PC')) v(r, d);
SELECT is((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login', 'fasolya_billing', 'fasolya_local_server', 'fasolya_payments']) r
            WHERE has_function_privilege(r, 'public.wake_payment_sweep()', 'EXECUTE')), 0::bigint, 'PS04 no role but the database owner wakes the sweep');
SELECT lives_ok('CALL public.wake_payment_sweep()', 'PS04 waking the sweep without its setup (no pg_net, no Vault secrets) changes nothing');

-- ---------------------------------------------------------------- PS05 (R, 0345): a try that never got its page is ended after its minute
-- c1 taps Pay and ZainCash cannot be reached: the try has no reference. After its minute it can never get one
-- (fn_online_payment_ref_in_time), so the sweep's wake-up ends it; before 0345 it stayed 'pending' for ever and c1's bill
-- showed "Waiting" all night. A try still in its minute, and one with its page, are left alone.
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 100)$$) ->> 'id')::bigint AS t4 \gset
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 100)$$) ->> 'id')::bigint AS t5 \gset
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 100)$$) ->> 'id')::bigint AS t6 \gset
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t6, 'zc-ps-6')), 'ok', 'PS setup: ZainCash started c1''s other 100');
SELECT pg_temp.age(:t4, 2);
SELECT pg_temp.age(:t6, 30);
CALL public.wake_payment_sweep();
SELECT is((SELECT (status, failure_reason, provider_ref) FROM public.customer_online_payment WHERE id = :t4)::text,
  '(failed,"no payment page within a minute",)', 'PS05 no page after its minute: ended, with its reason');
SELECT is((SELECT status FROM public.customer_online_payment WHERE id = :t5), 'pending', 'PS05 no page yet, still in its minute: left waiting');
SELECT is((SELECT status FROM public.customer_online_payment WHERE id = :t6), 'pending', 'PS05 its page given in time: left for the provider''s answer');
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t4, 'zc-ps-4')), 'INVALID_VALUE',
  'PS05 a late page for the ended try is refused: it is finished (the payment-gateway function answers PAYMENT_TRY_FAILED before asking the provider)');
SELECT is((SELECT status FROM public.customer_online_payment WHERE id = :t4), 'failed', 'PS05 and it stays failed');
SELECT is((SELECT e ->> 'status' FROM jsonb_array_elements(atk.val(atk.cust(atk.c(1)), $$SELECT public.get_my_bill(901)$$) -> 'online') e
            WHERE (e ->> 'id')::bigint = :t4), 'failed',
  'PS05 c1''s bill shows it failed, not waiting');
CALL public.wake_payment_sweep();
SELECT is((SELECT count(*) FROM public.customer_online_payment WHERE id IN (:t4, :t5, :t6) AND status = 'pending'), 2::bigint,
  'PS05 the next minute changes nothing more');

SELECT * FROM finish();
ROLLBACK;
