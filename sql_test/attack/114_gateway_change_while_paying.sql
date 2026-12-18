-- sql_test/attack/114_gateway_change_while_paying.sql — ONLINE PAYMENT GATEWAY RULE point 2 (0370, cloud; replaced 0359): a
-- business's payment account (business_payment_gateway.settings, is_test_mode) may change at any time, even while a customer
-- pays: each try keeps a copy of the account it is paid into (customer_online_payment.gateway_settings, gateway_secret_id,
-- gateway_is_test_mode), made when it is saved (trg_online_payment_account) and never changed, so it is still asked about at
-- the old account. Another account gets its own Vault secret (trg_payment_gateway_own_secret); a new secret alone is the same
-- account. Before 0370 a try was asked about with the account as it is now, and 0359 refused another account only for an hour.
-- c1 sits at 901's bill 5000 (_setup) and orders from the app; 901 accepts.
-- Categories A (another business), E (direct writes), F (bad values), G (table rules), R (retry).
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

-- what a try kept: the account's client id, its secret, and test or live
CREATE FUNCTION pg_temp.kept(p_id bigint) RETURNS text LANGUAGE sql AS $f$
  SELECT row(gateway_settings ->> 'client_id', gateway_secret_id, gateway_is_test_mode)::text FROM public.customer_online_payment WHERE id = p_id $f$;
-- a try written straight into the table as the database owner, saying an account of its own: what it kept (then undone)
CREATE FUNCTION pg_temp.inserted_kept(p_like bigint) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v text;
BEGIN
  BEGIN
    INSERT INTO public.customer_online_payment (id_business, id_reservation, id_customer, id_business_payment_gateway, amount, id_currency,
        gateway_settings, gateway_secret_id, gateway_is_test_mode)
      SELECT id_business, id_reservation, id_customer, id_business_payment_gateway, 1, id_currency, '{"client_id":"evil00000000"}', gen_random_uuid(), false
        FROM public.customer_online_payment WHERE id = p_like
      RETURNING row(gateway_settings ->> 'client_id', gateway_secret_id, gateway_is_test_mode)::text INTO v;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN SQLSTATE 'P0999' THEN RETURN v;
  END;
END $f$;
-- the account 901 has saved now, as a try keeps it
CREATE FUNCTION pg_temp.now901() RETURNS text LANGUAGE sql AS $f$
  SELECT row(settings ->> 'client_id', secret_id, is_test_mode)::text FROM public.business_payment_gateway WHERE id_business = 901 AND provider = 'zaincash' $f$;

SELECT gen_random_uuid() AS s1, gen_random_uuid() AS s2, gen_random_uuid() AS s3, gen_random_uuid() AS s4, gen_random_uuid() AS s5, gen_random_uuid() AS s6 \gset

-- c1 orders from the phone and 901 accepts; 901 saves ZainCash and switches it on
SELECT atk.allowed(atk.cust(atk.c(1)), $$SELECT public.checkout_order(gen_random_uuid(), 901, '[{"id_product":5001,"quantity":2}]', 'on_site', NULL, NULL)$$,
  'GC setup: c1 orders two dishes');
SELECT atk.allowed(atk.staff(901, 5003), format('SELECT public.approve_online_order_cloud(%L)',
  (SELECT order_group FROM public.reservation_order_pending WHERE id_customer = atk.c(1) AND id_business = 901 ORDER BY id DESC LIMIT 1)), 'GC setup: 901 accepts');
SELECT is(pg_temp.pay(pg_temp.save(901, 'zaincash', '{"client_id":"758055f4a8044779"}', true, :'s1')), 'ok', 'GC setup: 901 saves ZainCash');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'GC setup: 901 switches it on');

-- ---------------------------------------------------------------- GC01: a try keeps the account it is paid into
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 1000)$$) ->> 'id')::bigint AS t1 \gset
SELECT is(pg_temp.kept(:t1), format('(758055f4a8044779,%s,t)', :'s1'), 'GC01 c1''s try kept 901''s ZainCash account: its client id, secret and test server');
SELECT is(pg_temp.pay(format('SELECT public.set_online_payment_ref(901, %s, %L)', :t1, 'zc-114-1')), 'ok', 'GC setup: ZainCash gave the page');

-- ---------------------------------------------------------------- GC02 (R): another account while she pays is saved; her try keeps hers
SELECT is(pg_temp.pay(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000new1"}', true, :'s2')), 'ok',
  'GC02 allowed: another ZainCash account, with its own secret, while c1 is on ZainCash''s page (before 0370: refused for an hour)');
SELECT is(pg_temp.now901(), format('(riva0000new1,%s,t)', :'s2'), 'GC02 new payments go to the new account');
SELECT is(pg_temp.kept(:t1), format('(758055f4a8044779,%s,t)', :'s1'),
  'GC02 c1''s try is still asked at the old account, with its old secret (before 0370: looked for in the new one, never found)');
SELECT is(pg_temp.pay(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000new1"}', true, :'s2')), 'ok', 'GC02 (R) a "Try again" of the save changes nothing');
SELECT is(pg_temp.pay(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000new1"}', false, :'s3')), 'ok', 'GC02 allowed: test to live, with its own secret');
SELECT is(pg_temp.kept(:t1), format('(758055f4a8044779,%s,t)', :'s1'), 'GC02 c1''s try still on the test server it began on');
-- a try started now keeps the new account
SELECT (atk.val(atk.cust(atk.c(1)), $$SELECT public.start_online_payment(gen_random_uuid(), 901, 'custom', 1000)$$) ->> 'id')::bigint AS t2 \gset
SELECT is(pg_temp.kept(:t2), format('(riva0000new1,%s,f)', :'s3'), 'GC02 a try started after the change keeps the new account');

-- ---------------------------------------------------------------- GC03 (F, G): another account never keeps the old secret
SELECT pg_temp.pay_refused(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000new2"}', false, :'s3'), 'INVALID_VALUE',
  'GC03 another client id with the old secret is refused (a later new password would be written over the old account''s too)');
SELECT pg_temp.pay_refused(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000new1"}', true, :'s3'), 'INVALID_VALUE',
  'GC03 live to test with the old secret is refused');
SELECT is(pg_temp.direct($$UPDATE public.business_payment_gateway SET settings = '{"client_id":"riva0000new2"}' WHERE id_business = 901 AND provider = 'zaincash'$$),
  'INVALID_VALUE', 'GC03 (E) another account straight into the table, keeping the secret, is refused');
SELECT is(pg_temp.direct($$UPDATE public.business_payment_gateway SET is_test_mode = true WHERE id_business = 901 AND provider = 'zaincash'$$),
  'INVALID_VALUE', 'GC03 (E) live to test straight into the table, keeping the secret, is refused');
SELECT is(pg_temp.now901(), format('(riva0000new1,%s,f)', :'s3'), 'GC03 the account is as it was');

-- ---------------------------------------------------------------- GC04: a new secret alone is the same account
SELECT is(pg_temp.pay(pg_temp.save(901, 'zaincash', '{"client_id":"riva0000new1"}', false, :'s4')), 'ok', 'GC04 allowed: the same account with a new secret');
SELECT is(pg_temp.pay(pg_temp.save(901, 'zaincash', '{ "client_id" : "riva0000new1" }', false, :'s4')), 'ok',
  'GC04 allowed: the same settings written with other spaces are the same account (the same secret kept)');
SELECT is(pg_temp.direct($$UPDATE public.business_payment_gateway SET secret_last4 = 'abcd', updated_at = now() WHERE id_business = 901 AND provider = 'zaincash'$$),
  'saved', 'GC04 a new secret''s last 4 straight into the table is not this rule''s (saved)');
SELECT is(pg_temp.kept(:t2), format('(riva0000new1,%s,f)', :'s3'),
  'GC04 a try keeps the secret it began with (the payment-gateway function writes a new password over that same secret)');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', false)$$, 'GC04 allowed: switching it off while she pays');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'GC04 allowed: and on again');
SELECT is(pg_temp.pay($$SELECT public.record_payment_gateway_test(901, 'zaincash', true)$$), 'ok', 'GC04 allowed: "Test connection"');

-- ---------------------------------------------------------------- GC05 (E, G): what a try kept never changes, past every function
SELECT is(pg_temp.direct(format($$UPDATE public.customer_online_payment SET gateway_secret_id = %L WHERE id = %s$$, :'s4', :t1)),
  'INVALID_VALUE', 'GC05 (E) another secret for a saved try is refused');
SELECT is(pg_temp.direct(format($$UPDATE public.customer_online_payment SET gateway_settings = '{"client_id":"riva0000new1"}' WHERE id = %s$$, :t1)),
  'INVALID_VALUE', 'GC05 (E) another account for a saved try is refused');
SELECT is(pg_temp.direct(format($$UPDATE public.customer_online_payment SET gateway_is_test_mode = false WHERE id = %s$$, :t1)),
  'INVALID_VALUE', 'GC05 (E) another server for a saved try is refused');
SELECT is(pg_temp.direct(format($$UPDATE public.customer_online_payment SET gateway_settings = NULL WHERE id = %s$$, :t1)),
  'INVALID_VALUE', 'GC05 (E) emptying it is refused');
SELECT is(pg_temp.kept(:t1), format('(758055f4a8044779,%s,t)', :'s1'), 'GC05 c1''s try kept its account');
SELECT is(pg_temp.inserted_kept(:t1), pg_temp.now901(),
  'GC05 (E) a try written straight into the table with an account of its own keeps the account 901 has saved, not that one');
SELECT is((SELECT count(*) FROM pg_trigger WHERE tgenabled = 'O' AND (tgrelid, tgname) IN
            (('public.customer_online_payment'::regclass, 'trg_online_payment_account'), ('public.business_payment_gateway'::regclass, 'trg_payment_gateway_own_secret'))),
  2::bigint, 'GC05 guard: both triggers are on their tables');
SELECT is((SELECT count(*) FROM pg_trigger WHERE tgname = 'trg_payment_gateway_not_while_paying'), 0::bigint,
  'GC05 guard: the hour''s block is gone (0370: another account is saved at any time)');
SELECT is((SELECT count(*) FROM public.customer_online_payment WHERE gateway_settings IS NULL OR gateway_secret_id IS NULL OR gateway_is_test_mode IS NULL),
  0::bigint, 'GC05 every try has its account (those saved before 0370 were given theirs)');

-- ---------------------------------------------------------------- GC06 (R): her try finishes with the old account's answer
SELECT is(pg_temp.pay(format('SELECT public.finish_online_payment(901, %s, true, %L)', :t1, 'SUCCESS')), 'ok',
  'GC06 the old account says c1 paid: it reaches the bill, after the account changed three times');
SELECT is((SELECT status FROM public.customer_online_payment WHERE id = :t1), 'paid', 'GC06 c1''s try is paid');
SELECT is(pg_temp.kept(:t1), format('(758055f4a8044779,%s,t)', :'s1'), 'GC06 and still names the account it was paid into');

-- ---------------------------------------------------------------- GC07 (A): another business is never touched
SELECT is(pg_temp.pay(pg_temp.save(902, 'zaincash', '{"client_id":"adamgrill001"}', true, :'s5')), 'ok', 'GC07 (A) setup: 902 saves ZainCash');
SELECT is(pg_temp.pay(pg_temp.save(902, 'zaincash', '{"client_id":"adamgrill002"}', true, :'s6')), 'ok', 'GC07 (A) allowed: 902 changes its account');
SELECT is(pg_temp.kept(:t2), format('(riva0000new1,%s,f)', :'s3'), 'GC07 (A) 901''s try keeps 901''s account');
SELECT pg_temp.pay_refused(pg_temp.save(902, 'zaincash', '{"client_id":"adamgrill003"}', true, :'s1'), 'INVALID_VALUE',
  'GC07 (A) the secret c1''s try at 901 keeps is never 902''s (before 0370: no account row held it any more)');
SELECT pg_temp.pay_refused(pg_temp.save(901, 'fastpay', '{"store_id":"riva-fp-1"}', true, :'s1'), 'INVALID_VALUE',
  'GC07 nor 901''s FastPay account''s');

SELECT * FROM finish();
ROLLBACK;
