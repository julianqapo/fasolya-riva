-- sql_test/attack/96_payment_sweep.sql — ONLINE PAYMENT GATEWAY RULE point 9 (0302, cloud): the payment sweep. Every minute
-- wake_payment_sweep wakes the payment-sweep cloud function when a try waits without an answer; it asks the provider about the
-- tries list_waiting_online_payments gives (pending, started by the provider, 1 minute to 24 hours old: every minute the first
-- hour, then every 10 minutes, 0316; at most 100, the ones never asked first, then the ones asked longest ago, each marked asked,
-- 0360; the ones a run never reached before its time ran out are given back, release_waiting_online_payments, 0369) and records
-- "paid" or "failed" as soon as the provider says it (a failed try is final), with finish_online_payment. c1 sits at 901's bill 5000 and pays with ZainCash and Qi Card; c1 never comes back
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
-- what the sweep reads in one run, as its role, for the four test businesses only (901-904), in its own order. Why: the list is
-- every business's, and the development database holds real ones; a try waiting there (2026-12-14: one from a person trying Pay
-- online) made every PS01 and PS02 count fail on the development database, though the function was right. The run marks what it
-- lists as asked (0360).
CREATE FUNCTION pg_temp.run() RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE v jsonb;
BEGIN
  SET LOCAL ROLE fasolya_payments;
  v := public.list_waiting_online_payments();
  RESET ROLE;
  RETURN COALESCE((SELECT jsonb_agg(e ORDER BY n) FROM jsonb_array_elements(v) WITH ORDINALITY x(e, n)
                    WHERE (e ->> 'id_business')::bigint BETWEEN 901 AND 904), '[]'::jsonb);
END $f$;
-- when the sweep last asked about a try (time cannot pass in a test: the ask is moved back, a test setup step); NULL: never
CREATE FUNCTION pg_temp.asked(p_id bigint, p_minutes int) RETURNS void LANGUAGE sql AS
  $f$ UPDATE public.customer_online_payment SET asked_at = now() - make_interval(mins => p_minutes) WHERE id = p_id $f$;
-- a run in which none of the test tries was asked before (the questions about what is listed, not about when)
CREATE FUNCTION pg_temp.waiting() RETURNS jsonb LANGUAGE plpgsql AS $f$
BEGIN
  UPDATE public.customer_online_payment SET asked_at = NULL WHERE id_business BETWEEN 901 AND 904 AND status = 'pending';
  RETURN pg_temp.run();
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
SELECT is(pg_temp.waiting(), jsonb_build_array(jsonb_build_object('id_business', 901, 'id', :t1, 'provider', 'zaincash', 'provider_ref', 'zc-ps-1')),
  'PS01 two minutes with no answer: listed with its business, provider and reference (no "final": a failed try is final, 0360)');
SELECT isnt((SELECT asked_at FROM public.customer_online_payment WHERE id = :t1), NULL, 'PS01 the run marks it asked (0360)');
SELECT is(pg_temp.run(), '[]'::jsonb, 'PS01 asked in this run: not listed again by a second run in the same minute');
SELECT pg_temp.asked(:t1, 1);
SELECT is(pg_temp.run() -> 0 ->> 'id', :t1::text, 'PS01 in its first hour: asked again the next minute');
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 500, 'qicard')$$) ->> 'id')::bigint AS t2 \gset
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t2, 'qi-ps-2')), 'ok', 'PS setup: Qi Card started c1''s 500');
SELECT pg_temp.age(:t2, 30);
SELECT is((SELECT jsonb_agg((e ->> 'id')::bigint) FROM jsonb_array_elements(pg_temp.waiting()) e), jsonb_build_array(:t1, :t2),
  'PS01 both never asked: newest first (a try under 15 minutes still holds the bill, so it is asked first)');
SELECT is(pg_temp.waiting() -> 1 ->> 'provider', 'qicard', 'PS01 each with its own provider');
SELECT pg_temp.asked(:t1, 2);
SELECT pg_temp.asked(:t2, 5);
SELECT is((SELECT jsonb_agg((e ->> 'id')::bigint) FROM jsonb_array_elements(pg_temp.run()) e), jsonb_build_array(:t2, :t1),
  'PS01 0360: the one asked longest ago first, newer or not');
-- 0316: asked for 24 hours (before, never after the first hour: a provider down that long left a paid try pending for ever);
-- 0360: after the first hour every 10 minutes from its last ask (replaced: when its age in whole minutes ended in 0, so a try
-- left out of a full run waited for its next tenth minute)
CREATE FUNCTION pg_temp.listed_at(p_id bigint, p_minutes int, p_asked int) RETURNS boolean LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM pg_temp.age(p_id, p_minutes);
  UPDATE public.customer_online_payment SET asked_at = CASE WHEN p_asked IS NOT NULL THEN now() - make_interval(mins => p_asked) END
   WHERE id = p_id;
  RETURN EXISTS (SELECT 1 FROM jsonb_array_elements(pg_temp.run()) e WHERE (e ->> 'id')::bigint = p_id);
END $f$;
SELECT is(pg_temp.listed_at(:t2, v.m, v.a), v.asked, 'PS01 ' || v.why)
  FROM (VALUES (59, 1, true, '59 minutes old, asked a minute ago: still every minute'),
               (61, 1, false, '61 minutes, asked a minute ago: after the first hour, not every minute'),
               (70, 9, false, '70 minutes, asked 9 minutes ago: not yet'),
               (70, 10, true, '70 minutes, asked 10 minutes ago: asked'),
               (125, 10, true, '2 hours 5 minutes, asked 10 minutes ago: asked (before 0360 only at a tenth minute, so never once left out)'),
               (125, NULL, true, '2 hours 5 minutes, never asked: asked'),
               (1430, 10, true, '23 hours 50 minutes: still asked'),
               (1450, NULL, false, 'over 24 hours: no longer asked'),
               (1440, NULL, false, 'exactly 24 hours: no longer asked')) v(m, a, asked, why);
SELECT pg_temp.age(:t2, 30);

-- PS01 (0360): more than 100 due at once: the ones a full run left out are the first of the next run. Before, the 100 newest
-- were listed every run, and an older paid try was never asked on a busy night. 101 of c1's tries, each given its page and
-- made 20 minutes old (so it no longer holds the bill and the next can start)
CREATE TEMP TABLE many (id bigint);
DO $d$
DECLARE v bigint;
BEGIN
  FOR i IN 1..101 LOOP
    v := (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 100)$$) ->> 'id')::bigint;
    IF pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', v, 'zc-many-' || i)) <> 'ok' THEN RAISE 'no page for %', i; END IF;
    UPDATE public.customer_online_payment SET created_at = now() - make_interval(mins => 20, secs => i) WHERE id = v;
    INSERT INTO many VALUES (v);
  END LOOP;
END $d$;
SELECT pg_temp.asked(:t1, 5);
SELECT pg_temp.asked(:t2, 6);
CREATE TEMP TABLE first_run AS SELECT (e ->> 'id')::bigint AS id FROM jsonb_array_elements(pg_temp.run()) e;
SELECT ok((SELECT count(*) FROM first_run) <= 100 AND (SELECT count(*) FROM many WHERE id NOT IN (SELECT id FROM first_run)) >= 1,
  'PS01 setup: a full run of at most 100 leaves some of the 101 out');
SELECT ok(:t1 NOT IN (SELECT id FROM first_run) AND :t2 NOT IN (SELECT id FROM first_run),
  'PS01 never asked first: the two asked 5 and 6 minutes ago wait');
-- the next minute
UPDATE public.customer_online_payment SET asked_at = asked_at - interval '1 minute' WHERE id_business BETWEEN 901 AND 904 AND asked_at IS NOT NULL;
CREATE TEMP TABLE second_run AS SELECT (e ->> 'id')::bigint AS id, n FROM jsonb_array_elements(pg_temp.run()) WITH ORDINALITY x(e, n);
SELECT is((SELECT count(*) FROM many WHERE id NOT IN (SELECT id FROM first_run) AND id NOT IN (SELECT id FROM second_run)), 0::bigint,
  'PS01 every try the full run left out is asked the next run');
SELECT ok((SELECT max(n) FROM second_run WHERE id NOT IN (SELECT id FROM first_run))
          < (SELECT min(n) FROM second_run WHERE id IN (SELECT id FROM first_run)),
  'PS01 and before any try the run before asked');
SELECT ok((SELECT n FROM second_run WHERE id = :t2) < (SELECT n FROM second_run WHERE id = :t1),
  'PS01 then the one asked longest ago');
-- the 101 end (as if each provider said failed), so the rest of the file sees only its own tries
SELECT is((SELECT count(*) FROM many WHERE pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, false, %L)', id, 'FAILED')) <> 'ok'),
  0::bigint, 'PS setup: the 101 ended');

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
SELECT is((SELECT asked_at FROM public.customer_online_payment WHERE id = :t6), NULL,
  'PS05 0360: the wake-up only looks whether a try is due; it marks nothing asked, so the sweep still asks it');
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t4, 'zc-ps-4')), 'INVALID_VALUE',
  'PS05 a late page for the ended try is refused: it is finished (the payment-gateway function answers PAYMENT_TRY_FAILED before asking the provider)');
SELECT is((SELECT status FROM public.customer_online_payment WHERE id = :t4), 'failed', 'PS05 and it stays failed');
SELECT is((SELECT e ->> 'status' FROM jsonb_array_elements(atk.val(atk.cust(atk.c(1)), $$SELECT public.get_my_bill(901)$$) -> 'online') e
            WHERE (e ->> 'id')::bigint = :t4), 'failed',
  'PS05 c1''s bill shows it failed, not waiting');
CALL public.wake_payment_sweep();
SELECT is((SELECT count(*) FROM public.customer_online_payment WHERE id IN (:t4, :t5, :t6) AND status = 'pending'), 2::bigint,
  'PS05 the next minute changes nothing more');

-- ---------------------------------------------------------------- PS06 (R, F, C, 0369): a run that ran out of time gives back the rest
-- One run works at most 25 seconds. The list marks every try it lists as asked; before 0369 the ones the run never reached stayed
-- marked, and the oldest, at the end of the list again the next time, were never really asked: Sara's 30,000 paid at 20:50 was
-- heard at 23:30, after her friend had paid it again in cash. Now the sweep gives them back (release_waiting_online_payments).
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 100)$$) ->> 'id')::bigint AS t7 \gset
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t7, 'zc-ps-7')), 'ok', 'PS setup: ZainCash started c1''s 100');
SELECT pg_temp.age(:t7, 20);
CREATE TEMP TABLE ran AS SELECT pg_temp.waiting() AS list;
SELECT ok(jsonb_array_length((SELECT list FROM ran)) >= 2, 'PS06 setup: the run lists at least two of the test tries');
-- the run asked the first, then its time ran out: it gives back the rest, as listed
SELECT is(pg_temp.pay(format('SELECT public.release_waiting_online_payments(%L::jsonb)', (SELECT jsonb_path_query_array(list, '$[1 to last]') FROM ran))),
  'ok', 'PS06 the sweep gives back the tries it never reached');
SELECT isnt((SELECT asked_at FROM public.customer_online_payment WHERE id = ((SELECT list FROM ran) -> 0 ->> 'id')::bigint), NULL,
  'PS06 the try it asked stays marked asked');
SELECT is((SELECT count(*) FROM public.customer_online_payment p, jsonb_array_elements((SELECT jsonb_path_query_array(list, '$[1 to last]') FROM ran)) e
            WHERE p.id_business = 901 AND p.id = (e ->> 'id')::bigint AND p.asked_at IS NOT NULL), 0::bigint,
  'PS06 the ones it never asked are marked never asked again');
SELECT is(pg_temp.run(), (SELECT jsonb_path_query_array(list, '$[1 to last]') FROM ran),
  'PS06 the next run lists exactly them, first (before 0369 none of them: they stayed marked asked)');
-- a try finished meanwhile (the customer came back) is left as it is
SELECT pg_temp.asked(:t4, 5);
SELECT is(pg_temp.pay(format('SELECT public.release_waiting_online_payments(%L::jsonb)', jsonb_build_array(jsonb_build_object('id_business', 901, 'id', :t4)))),
  'ok', 'PS06 giving back a finished try is not an error');
SELECT isnt((SELECT asked_at FROM public.customer_online_payment WHERE id = :t4), NULL, 'PS06 but it changes nothing on it: it is finished');
SELECT is(pg_temp.pay($$SELECT public.release_waiting_online_payments('[]'::jsonb)$$), 'ok', 'PS06 nothing to give back: nothing changes');
-- F: a list the sweep never sends is refused, and nothing changes
SELECT pg_temp.asked(:t7, 1);
SELECT is(pg_temp.pay(format('SELECT public.release_waiting_online_payments(%s)', v.list)), 'INVALID_VALUE', 'PS06 refused: ' || v.why)
  FROM (VALUES ('NULL', 'no list'),
               ($$'{"id_business": 901, "id": 1}'::jsonb$$, 'one try, not a list'),
               ($$'[{"id_business": 901}]'::jsonb$$, 'a try without its id'),
               ($$'[{"id_business": 901, "id": "abc"}]'::jsonb$$, 'an id that is not a number'),
               ($$'[{"id_business": 901, "id": -1}]'::jsonb$$, 'a negative id'),
               ($$'[{"id_business": 901, "id": 1.5}]'::jsonb$$, 'an id that is not whole'),
               ($$'[{"id_business": 901, "id": 1234567890123456789}]'::jsonb$$, 'an id too long for a bigint'),
               ($$'[[901, 1]]'::jsonb$$, 'a try as a list'),
               ($$(SELECT jsonb_agg(jsonb_build_object('id_business', 901, 'id', g)) FROM generate_series(1, 101) g)$$, '101 tries (one run lists at most 100)'),
               (format($$jsonb_build_array(jsonb_build_object('id_business', 901, 'id', %s), 'x'::text)$$, :t7), 'a good try beside a bad one')) v(list, why);
SELECT isnt((SELECT asked_at FROM public.customer_online_payment WHERE id = :t7), NULL, 'PS06 and the good try in the refused list is still marked asked');
-- C, D: only the payment sweep's role gives back
SELECT is(atk.run(r, $$SELECT public.release_waiting_online_payments('[]'::jsonb)$$), '42501', 'PS06 refused: ' || d)
  FROM (VALUES (atk.owner(901), 'the owner'), (atk.staff(901, 5003), 'staff'), (atk.cust(atk.c(1)), 'the customer who pays'),
               (atk.anon(), 'anon'), (atk.server(901, 'server', 'bbbbbbbb-0000-4000-8000-000000000901'), 'the shop PC')) v(r, d);

SELECT * FROM finish();
ROLLBACK;
