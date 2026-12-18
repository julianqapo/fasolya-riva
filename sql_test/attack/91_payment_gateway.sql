-- sql_test/attack/91_payment_gateway.sql — ONLINE PAYMENT GATEWAY RULE, the owner's part (0295, cloud): only the owner, with
-- an email login made in the last 10 minutes, starts a save (payment_gateway_owner); only the payment-gateway cloud
-- function's role (fasolya_payments) saves the account and records a check, for an active owner of an open business, with
-- right settings; customers may pay with it only after a passed check; a failed check switches it off; no login reads or
-- writes either table, the owner reads only the secret's last 4 characters; and the tables refuse what the functions would.
-- Categories A (another business), C (permission), D (anonymous), E (direct writes), F (bad values), G (table rules),
-- M (modes), R (retry).
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- the payment-gateway cloud function's role: like atk.run, as fasolya_payments (as 23_subscription.sql does for billing)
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
-- a statement straight into a table as the database owner, past every function: its code, or 'saved'
CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_state text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE;
    RETURN CASE WHEN v_state = 'P0999' THEN 'saved' ELSE v_state END;
  END;
END $f$;
-- the save the cloud function makes for business p_b's owner, after the provider accepted the logins
CREATE FUNCTION pg_temp.save(p_b bigint, p_settings text, p_test boolean, p_secret uuid, p_last4 text) RETURNS text LANGUAGE sql AS $f$
  SELECT format('SELECT public.save_payment_gateway(%s, %s, %L, %L::jsonb, %L::boolean, %L::uuid, %L)', p_b,
    (SELECT id FROM public.staff WHERE id_business = p_b AND is_admin), 'zaincash', p_settings, p_test, p_secret, p_last4) $f$;
CREATE FUNCTION pg_temp.row901() RETURNS text LANGUAGE sql AS $f$
  SELECT row(settings ->> 'client_id', secret_last4, is_test_mode, is_enabled, test_passed, tested_at IS NOT NULL)::text
    FROM public.business_payment_gateway WHERE id_business = 901 AND provider = 'zaincash' $f$;

SELECT gen_random_uuid() AS s1, gen_random_uuid() AS s2, gen_random_uuid() AS s3, gen_random_uuid() AS s4 \gset
SELECT id AS owner901 FROM public.staff WHERE id_business = 901 AND is_admin \gset

-- ---------------------------------------------------------------- G01-G03 (C, D): who may start a save
SELECT is(atk.val(atk.owner_email(901), $$SELECT public.payment_gateway_owner('zaincash')$$),
  jsonb_build_object('id_business', 901, 'id_staff', :owner901, 'secret_id', NULL, 'is_test_mode', NULL),
  'G01 allowed: the owner with a fresh email login; nothing saved yet');
SELECT atk.refused(atk.owner(901), $$SELECT public.payment_gateway_owner('zaincash')$$, 'EMAIL_LOGIN_NEEDED',
  'G02 the owner''s POS login cannot choose where the money goes (its own code since 0310)');
SELECT is(atk.val(atk.owner_email(901, '9 hours'), $$SELECT public.payment_gateway_owner('zaincash')$$) ->> 'id_business', '901',
  'G02 allowed: an email login made hours ago (0310, owner 2026-12-13: "no matter how long they have been logged in"; refused before)');
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.payment_gateway_owner('zaincash')$$, 'NO_PERMISSION', 'G02 a staff member with every permission');
SELECT atk.refused(atk.staff(901, 5004), $$SELECT public.payment_gateway_owner('zaincash')$$, 'STAFF_INACTIVE', 'G02 a suspended staff member');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.payment_gateway_owner('zaincash')$$, 'NO_PERMISSION', 'G02 a customer');
SELECT atk.refused(atk.anon(), $$SELECT public.payment_gateway_owner('zaincash')$$, '42501', 'G02 a visitor');
SELECT atk.refused(atk.owner_email(901), $$SELECT public.payment_gateway_owner('paypal')$$, 'INVALID_VALUE', 'G03 an unknown provider');
SELECT atk.refused(atk.owner_email(901), $$SELECT public.payment_gateway_owner(NULL)$$, 'INVALID_VALUE', 'G03 no provider');

-- ---------------------------------------------------------------- G04-G05 (C, D): only the cloud function's role saves
SELECT atk.refused(atk.owner_email(901), pg_temp.save(901, '{"client_id":"758055f4a8044779"}', true, :'s1', '7Pef'), '42501',
  'G04 the owner cannot save past the cloud function (it would skip the provider''s check and the Vault)');
SELECT atk.refused(atk.staff(901, 5003), pg_temp.save(901, '{"client_id":"758055f4a8044779"}', true, :'s1', '7Pef'), '42501', 'G04 staff cannot');
SELECT atk.refused(atk.cust(atk.c(1)), pg_temp.save(901, '{"client_id":"758055f4a8044779"}', true, :'s1', '7Pef'), '42501', 'G04 a customer cannot');
SELECT atk.refused(atk.anon(), pg_temp.save(901, '{"client_id":"758055f4a8044779"}', true, :'s1', '7Pef'), '42501', 'G04 a visitor cannot');
SELECT atk.refused(atk.owner_email(901), $$SELECT public.record_payment_gateway_test(901, 'zaincash', true)$$, '42501',
  'G04 the owner cannot record a check that never happened');
SELECT is((SELECT count(*) FROM unnest(ARRAY['anon', 'authenticated', 'fasolya_login', 'fasolya_billing', 'fasolya_local_server']) r,
                unnest(ARRAY['public.save_payment_gateway(bigint,bigint,text,jsonb,boolean,uuid,text)',
                             'public.record_payment_gateway_test(bigint,text,boolean)']) f
            WHERE has_function_privilege(r, f::regprocedure, 'EXECUTE')), 0::bigint, 'G05 guard: no login role can call the two');
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace AND has_function_privilege('fasolya_payments', p.oid, 'EXECUTE')
              AND NOT has_function_privilege('public', p.oid, 'EXECUTE')),
  'finish_online_payment, list_waiting_online_payments, record_payment_gateway_test, release_waiting_online_payments, save_payment_gateway, set_online_payment_ref',
  'G05 guard: fasolya_payments calls only these six (0296: the two that finish a customer''s try; 0302: the payment sweep''s list; 0369: what it gives back)');
SELECT is((SELECT count(*) FROM information_schema.role_table_grants WHERE grantee = 'fasolya_payments'), 0::bigint,
  'G05 guard: fasolya_payments holds no right on any table');

-- ---------------------------------------------------------------- G06 (F): bad values, nothing saved
SELECT pg_temp.pay_refused(pg_temp.save(901, '{"client_id":"short"}', true, :'s1', '7Pef'), 'INVALID_VALUE', 'G06 a client id too short');
SELECT pg_temp.pay_refused(pg_temp.save(901, '{"client_id":"758055f4 a8044779"}', true, :'s1', '7Pef'), 'INVALID_VALUE', 'G06 a client id with a space');
SELECT pg_temp.pay_refused(pg_temp.save(901, '{"client_id":"758055f4a8044779","secret":"x"}', true, :'s1', '7Pef'), 'INVALID_VALUE',
  'G06 an extra key (a secret pasted in the wrong place)');
SELECT pg_temp.pay_refused(pg_temp.save(901, '{"client_id":12345678}', true, :'s1', '7Pef'), 'INVALID_VALUE', 'G06 a client id that is a number');
SELECT pg_temp.pay_refused(pg_temp.save(901, '[]', true, :'s1', '7Pef'), 'INVALID_VALUE', 'G06 no object');
SELECT pg_temp.pay_refused(pg_temp.save(901, '{"client_id":"758055f4a8044779"}', true, NULL, '7Pef'), 'INVALID_VALUE', 'G06 no secret');
SELECT pg_temp.pay_refused(pg_temp.save(901, '{"client_id":"758055f4a8044779"}', true, :'s1', 'Pef'), 'INVALID_VALUE', 'G06 last 4 not 4 characters');
SELECT pg_temp.pay_refused(pg_temp.save(901, '{"client_id":"758055f4a8044779"}', NULL, :'s1', '7Pef'), 'INVALID_VALUE', 'G06 test or live not said');
SELECT pg_temp.pay_refused(format('SELECT public.save_payment_gateway(901, %s, %L, %L::jsonb, true, %L::uuid, %L)', :owner901, 'paypal',
  '{"client_id":"758055f4a8044779"}', :'s1', '7Pef'), 'INVALID_VALUE', 'G06 an unknown provider');
SELECT pg_temp.pay_refused(format('SELECT public.save_payment_gateway(901, 5003, %L, %L::jsonb, true, %L::uuid, %L)', 'zaincash',
  '{"client_id":"758055f4a8044779"}', :'s1', '7Pef'), 'NO_PERMISSION', 'G06 (A) a staff member who is not the owner');
SELECT pg_temp.pay_refused(format('SELECT public.save_payment_gateway(902, %s, %L, %L::jsonb, true, %L::uuid, %L)', :owner901, 'zaincash',
  '{"client_id":"758055f4a8044779"}', :'s1', '7Pef'), 'NO_PERMISSION', 'G06 (A) another business''s owner');
SELECT pg_temp.pay_refused(format('SELECT public.save_payment_gateway(424242, %s, %L, %L::jsonb, true, %L::uuid, %L)', :owner901, 'zaincash',
  '{"client_id":"758055f4a8044779"}', :'s1', '7Pef'), 'NOT_FOUND', 'G06 a business that does not exist');
SELECT is((SELECT count(*) FROM public.business_payment_gateway WHERE id_business IN (901, 902)), 0::bigint, 'G06 every refusal saved nothing');

-- ---------------------------------------------------------------- G07-G09: the save, switching on, a retry
SELECT is(pg_temp.pay(pg_temp.save(901, '{"client_id":"758055f4a8044779"}', true, :'s1', '7Pef')), 'ok', 'G07 allowed: the cloud function saves');
SELECT is(pg_temp.row901(), '(758055f4a8044779,7Pef,t,f,t,t)', 'G07 saved switched off, checked and passed');
SELECT is((SELECT id_staff FROM public.business_payment_gateway WHERE id_business = 901), :owner901::bigint, 'G07 with who saved it (no Log row in hybrid)');
SELECT is(atk.val(atk.owner_email(901), $$SELECT public.payment_gateway_owner('zaincash') -> 'secret_id'$$), to_jsonb(:'s1'::text),
  'G07 the next save knows the Vault secret to replace');
SELECT is(pg_temp.pay(pg_temp.save(901, '{"client_id":"758055f4a8044779"}', true, :'s1', '7Pef')), 'ok', 'G08 (R) a "Try again" saves the same again');
SELECT is((SELECT count(*) FROM public.business_payment_gateway WHERE id_business = 901), 1::bigint, 'G08 still one row');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$,
  'G09 allowed: the owner switches it on (no fresh email login needed: the logins were checked)');
SELECT is(pg_temp.row901(), '(758055f4a8044779,7Pef,t,t,t,t)', 'G09 customers may pay with it');
SELECT pg_temp.pay_refused(pg_temp.save(901, '{"client_id":"758055f4a8044779aa"}', false, :'s1', 'x9Q2'), 'INVALID_VALUE',
  'G09 another account keeping the old secret is refused (0370: the old account''s tries keep it)');
SELECT is(pg_temp.pay(pg_temp.save(901, '{"client_id":"758055f4a8044779aa"}', false, :'s4', 'x9Q2')), 'ok', 'G09 saved again, now live, with its own secret');
SELECT is(pg_temp.row901(), '(758055f4a8044779aa,x9Q2,f,t,t,t)', 'G09 a new save keeps it switched on');

-- ---------------------------------------------------------------- G10: a failed check switches it off
SELECT is(pg_temp.pay($$SELECT public.record_payment_gateway_test(901, 'zaincash', false)$$), 'ok', 'G10 the provider refused the logins');
SELECT is(pg_temp.row901(), '(758055f4a8044779aa,x9Q2,f,f,f,t)', 'G10 switched off and marked failed');
SELECT atk.refused(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'GATEWAY_NOT_TESTED',
  'G10 it cannot be switched on until the provider accepts the logins');
SELECT is(pg_temp.pay($$SELECT public.record_payment_gateway_test(901, 'zaincash', true)$$), 'ok', 'G10 "Test connection" passes again');
SELECT is(pg_temp.row901(), '(758055f4a8044779aa,x9Q2,f,f,t,t)', 'G10 passed, still off until the owner switches it on');
SELECT pg_temp.pay_refused($$SELECT public.record_payment_gateway_test(902, 'zaincash', true)$$, 'NOT_FOUND', 'G10 (A) a business with no account');
SELECT pg_temp.pay_refused($$SELECT public.record_payment_gateway_test(901, 'zaincash', NULL)$$, 'INVALID_VALUE', 'G10 no answer');

-- ---------------------------------------------------------------- G11 (C, F): switching on and off
SELECT atk.refused(atk.staff(901, 5003), $$SELECT public.set_payment_gateway_enabled('zaincash', false)$$, 'NO_PERMISSION', 'G11 a staff member');
SELECT atk.refused(atk.cust(atk.c(1)), $$SELECT public.set_payment_gateway_enabled('zaincash', false)$$, 'NO_PERMISSION', 'G11 a customer');
SELECT atk.refused(atk.anon(), $$SELECT public.set_payment_gateway_enabled('zaincash', false)$$, '42501', 'G11 a visitor');
SELECT atk.refused(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', NULL)$$, 'INVALID_VALUE', 'G11 no choice');
SELECT atk.refused(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('qicard', true)$$, 'NOT_FOUND', 'G11 a provider not saved');
SELECT atk.refused(atk.owner(902), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'NOT_FOUND', 'G11 (A) another owner has none');
SELECT atk.allowed(atk.owner(901), $$SELECT public.set_payment_gateway_enabled('zaincash', false)$$, 'G11 allowed: switching off, always');

-- ---------------------------------------------------------------- G12 (A, C): who reads what
SELECT is(atk.val(atk.owner(901), 'SELECT public.get_payment_gateways()') -> 0 ->> 'secret_last4', 'x9Q2', 'G12 the owner sees the last 4 characters');
SELECT is((SELECT array_agg(k ORDER BY k) FROM jsonb_object_keys(atk.val(atk.owner(901), 'SELECT public.get_payment_gateways() -> 0')) k),
  ARRAY['is_enabled', 'is_test_mode', 'provider', 'secret_last4', 'settings', 'test_passed', 'tested_at', 'updated_at'],
  'G12 and never the Vault id');
SELECT is(atk.val(atk.owner(902), 'SELECT public.get_payment_gateways()'), '[]'::jsonb, 'G12 (A) another owner sees nothing of it');
SELECT atk.refused(atk.staff(901, 5003), 'SELECT public.get_payment_gateways()', 'NO_PERMISSION', 'G12 staff cannot read it');
SELECT atk.refused(atk.cust(atk.c(1)), 'SELECT public.get_payment_gateways()', 'NO_PERMISSION', 'G12 a customer cannot');
SELECT is(atk.run(atk.owner(901), x), '42501', 'G12 no login reads a table straight: ' || x) FROM unnest(ARRAY[
  'SELECT count(*) FROM public.business_payment_gateway', 'SELECT count(*) FROM public.customer_online_payment']) x;
SELECT is(atk.run(atk.cust(atk.c(1)), 'SELECT count(*) FROM public.customer_online_payment'), '42501', 'G12 nor a customer');

-- ---------------------------------------------------------------- G13 (M): a hybrid business sets it on the cloud too
UPDATE public.business SET sync_type = 'hybrid' WHERE id = 904;
SET LOCAL app.origin = '';   -- as on hosted Supabase
SELECT is(pg_temp.pay(pg_temp.save(904, '{"client_id":"abcdefgh12345678"}', true, :'s2', 'abcd')), 'ok', 'G13 allowed: saved for a hybrid business');
SELECT atk.allowed(atk.owner(904), $$SELECT public.set_payment_gateway_enabled('zaincash', true)$$, 'G13 allowed: and switched on, on the cloud');
SELECT pg_temp.pay_refused(pg_temp.save(902, '{"client_id":"abcdefgh12345678"}', true, :'s2', 'abcd'), 'INVALID_VALUE',
  'G13 (A) one Vault secret is never another business''s');
SET LOCAL app.origin = 'cloud';

-- ---------------------------------------------------------------- G14: a closed business
UPDATE public.business SET closed_at = now() WHERE id = 904;
SELECT pg_temp.pay_refused(pg_temp.save(904, '{"client_id":"abcdefgh12345678"}', true, :'s2', 'abcd'), 'BUSINESS_CLOSED', 'G14 a closed business saves nothing');
SELECT atk.refused(atk.owner_email(904), $$SELECT public.payment_gateway_owner('zaincash')$$, 'BUSINESS_CLOSED', 'G14 nor starts a save');

-- ---------------------------------------------------------------- G15 (E, G): direct writes and table rules
SELECT is(atk.run(atk.owner(901), x), '42501', 'G15 the owner writes a table straight: ' || x) FROM unnest(ARRAY[
  $$UPDATE public.business_payment_gateway SET is_enabled = true WHERE id_business = 901$$,
  $$DELETE FROM public.business_payment_gateway WHERE id_business = 901$$,
  $$INSERT INTO public.customer_online_payment (id_business, id_reservation, id_customer, id_business_payment_gateway, amount, id_currency)
    VALUES (901, 1, gen_random_uuid(), 1, 1, 1)$$]) x;
SELECT is(pg_temp.direct(x), c, 'G15 business_payment_gateway refuses: ' || x) FROM (VALUES
  (format($$INSERT INTO public.business_payment_gateway (id_business, provider, settings, secret_id, secret_last4, id_staff)
    VALUES (903, 'zaincash', '{"client_id":"abc"}', %L, 'abcd', (SELECT id FROM public.staff WHERE id_business = 903 AND is_admin))$$, :'s3'), '23514'),
  (format($$INSERT INTO public.business_payment_gateway (id_business, provider, settings, secret_id, secret_last4, id_staff)
    VALUES (903, 'stripe', '{"client_id":"abcdefgh12"}', %L, 'abcd', (SELECT id FROM public.staff WHERE id_business = 903 AND is_admin))$$, :'s3'), '23514'),
  (format($$INSERT INTO public.business_payment_gateway (id_business, provider, settings, secret_id, secret_last4, id_staff)
    VALUES (903, 'zaincash', '{"client_id":"abcdefgh12"}', %L, 'abc', (SELECT id FROM public.staff WHERE id_business = 903 AND is_admin))$$, :'s3'), '23514'),
  (format($$INSERT INTO public.business_payment_gateway (id_business, provider, settings, secret_id, secret_last4, id_staff, is_enabled)
    VALUES (903, 'zaincash', '{"client_id":"abcdefgh12"}', %L, 'abcd', (SELECT id FROM public.staff WHERE id_business = 903 AND is_admin), true)$$, :'s3'), '23514'),
  (format($$INSERT INTO public.business_payment_gateway (id_business, provider, settings, secret_id, secret_last4, id_staff, test_passed)
    VALUES (903, 'zaincash', '{"client_id":"abcdefgh12"}', %L, 'abcd', (SELECT id FROM public.staff WHERE id_business = 903 AND is_admin), true)$$, :'s3'), '23514'),
  (format($$INSERT INTO public.business_payment_gateway (id_business, provider, settings, secret_id, secret_last4, id_staff)
    VALUES (903, 'zaincash', '{"client_id":"abcdefgh12"}', %L, 'abcd', %s)$$, :'s3', :owner901), '23503'),
  (format($$INSERT INTO public.business_payment_gateway (id_business, provider, settings, secret_id, secret_last4, id_staff)
    VALUES (901, 'zaincash', '{"client_id":"abcdefgh12"}', %L, 'abcd', %s)$$, :'s3', :owner901), '23505'),
  (format($$INSERT INTO public.business_payment_gateway (id_business, provider, settings, secret_id, secret_last4, id_staff)
    VALUES (903, 'zaincash', '{"client_id":"abcdefgh12"}', %L, 'abcd', (SELECT id FROM public.staff WHERE id_business = 903 AND is_admin))$$, :'s4'), '23505'),
  (format($$INSERT INTO public.business_payment_gateway (id_business, provider, settings, secret_id, secret_last4, id_staff)
    VALUES (903, 'qicard', '{"terminal_id":"T1","username":"riva"}', %L, 'abcd', (SELECT id FROM public.staff WHERE id_business = 903 AND is_admin))$$, :'s3'), 'saved')
  ) v(x, c);

-- customer_online_payment: a bill of 901 and its base currency to point at
SELECT (atk.val(atk.staff(901, 5003), $$SELECT public.open_bill(gen_random_uuid(), NULL, 'takeaway')$$) ->> 'id_reservation')::bigint AS bill \gset
SELECT id AS cur FROM public.currency WHERE id_business = 901 AND is_base \gset
SELECT id AS gw FROM public.business_payment_gateway WHERE id_business = 901 \gset
CREATE FUNCTION pg_temp.cop(p_cols text, p_vals text) RETURNS text LANGUAGE sql AS $f$
  SELECT format('INSERT INTO public.customer_online_payment (id_business, id_reservation, id_customer, id_business_payment_gateway, amount, id_currency%s) VALUES (901, %s, %L, %s, %s)',
    p_cols, current_setting('atk.bill'), atk.c(1), current_setting('atk.gw'), p_vals) $f$;
SELECT set_config('atk.bill', :'bill', true), set_config('atk.gw', :'gw', true);
SELECT is(pg_temp.direct(x), c, 'G15 customer_online_payment refuses: ' || x) FROM (VALUES
  (pg_temp.cop('', format('0, %s', :cur)), '23514'),
  (pg_temp.cop(', status', format('100, %s, %L', :cur, 'stolen')), '23514'),
  (pg_temp.cop(', status', format('100, %s, %L', :cur, 'paid')), '23514'),
  (pg_temp.cop(', status, paid_at', format('100, %s, %L, now()', :cur, 'paid')), '23514'),
  (pg_temp.cop(', paid_at', format('100, %s, now()', :cur)), '23514'),
  (pg_temp.cop(', failure_reason', format('100, %s, %L', :cur, 'no money')), '23514'),
  (pg_temp.cop(', id_reservation_transaction', format('100, %s, 1', :cur)), '23514'),
  (pg_temp.cop('', '100, 424242'), '23503'),
  -- another business's account: refused by the account check (0370: 902 has no such account to copy) before its foreign key
  (format('INSERT INTO public.customer_online_payment (id_business, id_reservation, id_customer, id_business_payment_gateway, amount, id_currency) VALUES (902, %s, %L, %s, 100, %s)',
    :bill, atk.c(1), :gw, :cur), '23514'),
  (pg_temp.cop('', format('100, %s', :cur)), 'saved'),
  (pg_temp.cop(', status, provider_ref, paid_at', format('100, %s, %L, %L, now()', :cur, 'paid', 'zc-1')), 'saved')
  ) v(x, c);

SELECT * FROM finish();
ROLLBACK;
