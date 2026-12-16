-- sql_test/attack/114_gateway_change_while_paying.sql — ONLINE PAYMENT GATEWAY RULE point 2 (0359, cloud): a business's payment
-- account (business_payment_gateway.settings, is_test_mode) changes only once no customer may still be paying into it: a try
-- of that account pending and under an hour old refuses the change (PAYMENTS_IN_PROGRESS), through save_payment_gateway and
-- straight into the table (trg_payment_gateway_not_while_paying); a new secret alone, switching it on or off, "Test
-- connection", another provider's account and another business's are never held. c1 sits at 901's bill 5000 (_setup) and
-- orders from the app; 901 accepts.
-- Categories A (another business), E (direct writes), F (bad values: the change itself), G (table rules), R (retry).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- the payment-gateway cloud function's role (as 91_payment_gateway.sql)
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
-- the save the cloud function makes for business p_b's owner, after the provider accepted the logins
CREATE FUNCTION pg_temp.save(p_b bigint, p_provider text, p_settings text, p_test boolean, p_secret uuid) RETURNS text LANGUAGE sql AS $f$
  SELECT format('SELECT public.save_payment_gateway(%s, %s, %L, %L::jsonb, %L::boolean, %L::uuid, %L)', p_b,
    (SELECT id FROM public.staff WHERE id_business = p_b AND is_admin), p_provider, p_settings, p_test, p_secret, 'Pefp') $f$;
CREATE FUNCTION pg_temp.zc901() RETURNS text LANGUAGE sql AS $f$
  SELECT row(settings ->> 'client_id', is_test_mode, is_enabled, test_passed)::text
    FROM public.business_payment_gateway WHERE id_business = 901 AND provider = 'zaincash' $f$;
CREATE FUNCTION pg_temp.age(p_id bigint, p_minutes int) RETURNS void LANGUAGE sql AS
  $f$ UPDATE public.customer_online_payment SET created_at = now() - make_interval(mins => p_minutes) WHERE id = p_id $f$;

SELECT gen_random_uuid() AS s1, gen_random_uuid() AS s2, gen_random_uuid() AS s3, gen_random_uuid() AS s4 \gset

-- c1 orders from the phone and 901 accepts; 901 saves ZainCash and switches it on
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":2}]', 'on_site', NULL, NULL)$$,
  'GC setup: c1 orders two dishes');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)',
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(1) AND id_business = 901 ORDER BY id DESC LIMIT 1)), 'GC setup: 901 accepts');
SELECT is(pg_temp.pay(pg_temp.save(901, 'zaincash', '{"client_id":"758055f4a8044779"}', true, :'s1')), 'ok', 'GC setup: 901 saves ZainCash');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'GC setup: 901 switches it on');

-- ---------------------------------------------------------------- GC01: nobody paying, the account may change
SELECT is(pg_temp.pay(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000new1"}', true, :'s1')), 'ok',
  'GC01 allowed: no customer is paying, so another ZainCash account is saved');
SELECT is(pg_temp.zc901(), '(riva0000new1,t,t,t)', 'GC01 the new account, still switched on');

-- ---------------------------------------------------------------- GC02-GC03 (F): a customer is paying, the account holds
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 1000)$$) ->> 'id')::bigint AS t1 \gset
SELECT pg_temp.pay_refused(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000other"}', true, :'s1'), 'PAYMENTS_IN_PROGRESS',
  'GC02 a try with no page yet (the function is asking ZainCash for it): another account is refused');
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t1, 'zc-114-1')), 'ok', 'GC setup: ZainCash gave the page');
SELECT pg_temp.pay_refused(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000other"}', true, :'s1'), 'PAYMENTS_IN_PROGRESS',
  'GC02 c1 on ZainCash''s page: another client id is refused (she would pay into the old account, looked for in the new one)');
SELECT pg_temp.pay_refused(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000new1"}', false, :'s1'), 'PAYMENTS_IN_PROGRESS',
  'GC03 the same client id from test to live is refused too (her try lives on the test server)');
SELECT pg_temp.pay_refused(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000other"}', true, :'s2'), 'PAYMENTS_IN_PROGRESS',
  'GC03 another account with a new secret is refused');
SELECT is(pg_temp.zc901(), '(riva0000new1,t,t,t)', 'GC03 the account is as it was');
SELECT pg_temp.pay_refused(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000other"}', true, :'s1'), 'PAYMENTS_IN_PROGRESS',
  'GC03 (R) a "Try again" of the save is refused the same way');

-- ---------------------------------------------------------------- GC04: what is never held
SELECT is(pg_temp.pay(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000new1"}', true, :'s1')), 'ok',
  'GC04 allowed: the same account saved again (only its secret may be new): her try is still asked at the same account');
SELECT is(pg_temp.pay(pg_temp.save(901, 'zaincash', '{ "client_id" : "riva0000new1" }', true, :'s1')), 'ok',
  'GC04 allowed: the same settings written with other spaces are the same account');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', false)$$, 'GC04 allowed: switching it off while she pays');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'GC04 allowed: and on again');
SELECT is(pg_temp.pay($$SELECT public.record_payment_gateway_test(901, 'zaincash', true)$$), 'ok', 'GC04 allowed: "Test connection"');
SELECT is(pg_temp.pay(pg_temp.save(901, 'fastpay', '{"store_id":"riva-old"}', true, :'s3')), 'ok', 'GC04 allowed: another provider saved');
SELECT is(pg_temp.pay(pg_temp.save(901, 'fastpay', '{"store_id":"riva-new"}', true, :'s3')), 'ok',
  'GC04 allowed: and changed: no one pays with FastPay, the ZainCash try does not hold it');
SELECT is(pg_temp.pay(pg_temp.save(902, 'zaincash', '{"client_id":"adamgrill001"}', true, :'s4')), 'ok', 'GC04 (A) setup: 902 saves ZainCash');
SELECT is(pg_temp.pay(pg_temp.save(902, 'zaincash', '{"client_id":"adamgrill002"}', true, :'s4')), 'ok',
  'GC04 (A) allowed: 902 changes its account; 901''s customer paying never holds another business');

-- ---------------------------------------------------------------- GC05 (E, G): the table holds it, past every function
SELECT is(pg_temp.direct($$UPDATE public.business_payment_gateway SET settings = '{"client_id":"riva0000other"}' WHERE id_business = 901 AND provider = 'zaincash'$$),
  'PAYMENTS_IN_PROGRESS', 'GC05 a change of settings straight into the table is refused');
SELECT is(pg_temp.direct($$UPDATE public.business_payment_gateway SET is_test_mode = false WHERE id_business = 901 AND provider = 'zaincash'$$),
  'PAYMENTS_IN_PROGRESS', 'GC05 test to live straight into the table is refused');
SELECT is(pg_temp.direct($$UPDATE public.business_payment_gateway SET secret_last4 = 'abcd', updated_at = now() WHERE id_business = 901 AND provider = 'zaincash'$$),
  'saved', 'GC05 a new secret''s last 4 straight into the table is not this rule''s (saved)');
SELECT is(pg_temp.zc901(), '(riva0000new1,t,t,t)', 'GC05 the account is as it was');
SELECT is((SELECT count(*) FROM pg_trigger WHERE tgrelid = 'public.business_payment_gateway'::regclass
            AND tgname = 'trg_payment_gateway_not_while_paying' AND tgenabled = 'O'), 1::bigint, 'GC05 guard: the trigger is on the table');

-- ---------------------------------------------------------------- GC06: once the try ends, the account may change
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t1, 'SUCCESS')), 'ok', 'GC06 setup: ZainCash says c1 paid');
SELECT is(pg_temp.pay(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000other"}', true, :'s1')), 'ok',
  'GC06 allowed: her payment is on the bill, so another account is saved');

-- a try that failed ends it too
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 1000)$$) ->> 'id')::bigint AS t2 \gset
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t2, 'zc-114-2')), 'ok', 'GC setup: a second try on ZainCash''s page');
SELECT pg_temp.pay_refused(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000new1"}', true, :'s1'), 'PAYMENTS_IN_PROGRESS', 'GC06 held while it waits');
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, false, %L)', :t2, 'FAILED')), 'ok', 'GC06 setup: ZainCash says it failed');
SELECT is(pg_temp.pay(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000new1"}', true, :'s1')), 'ok', 'GC06 allowed: a failed try holds nothing');

-- a try over an hour old holds nothing: its page can no longer be used (point 9)
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 1000)$$) ->> 'id')::bigint AS t3 \gset
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t3, 'zc-114-3')), 'ok', 'GC setup: a third try on ZainCash''s page');
SELECT pg_temp.age(:t3, 59);
SELECT pg_temp.pay_refused(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000other"}', true, :'s1'), 'PAYMENTS_IN_PROGRESS',
  'GC06 a try 59 minutes old still holds it');
SELECT pg_temp.age(:t3, 61);
SELECT is(pg_temp.pay(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000other"}', true, :'s1')), 'ok',
  'GC06 allowed: 61 minutes old, still pending (an abandoned page) holds nothing');
SELECT is(pg_temp.zc901(), '(riva0000other,t,t,t)', 'GC06 the new account is saved');

SELECT * FROM finish();
ROLLBACK;
