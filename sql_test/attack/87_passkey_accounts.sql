-- sql_test/attack/87_passkey_accounts.sql — customer accounts made with Face ID or a fingerprint (PASSKEY SIGN-UP RULE, 0288,
-- owner 2026-12-12). The customer-signup cloud function counts each one by address (note_passkey_signup: 30 an hour, then
-- SIGNUP_LIMIT); the login carries a stand-in address only Fasolya owns (<random>@passkey.fasolya.com), which is never saved
-- as the customer's email (fn_customer_email, register_customer, and the table's own customer_email_real_check); a real email
-- added later is saved by set_my_customer_email, from the login only. Each fails before 0288, when none of it existed and
-- register_customer saved the login's email as it came.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- a sign-up counted the way the cloud function does it: with the project's database login, never a person's
CREATE FUNCTION pg_temp.signup(p_ip text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_detail text; v_state text;
BEGIN
  BEGIN
    PERFORM public.note_passkey_signup(p_ip::inet);
    RETURN 'ok';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_detail = PG_EXCEPTION_DETAIL, v_state = RETURNED_SQLSTATE;
    RETURN CASE WHEN v_detail LIKE '{%code%' THEN COALESCE(v_detail::jsonb ->> 'code', v_state) ELSE v_state END;
  END;
END $f$;
-- a statement written straight into a table, past every function
CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_state text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE;
    RETURN CASE v_state WHEN 'P0999' THEN 'saved' ELSE v_state END;
  END;
END $f$;
-- Sara's login after making her account with Face ID: her own id, the stand-in address, signed in with a passkey
CREATE FUNCTION pg_temp.sara(p_email text DEFAULT '00000000-0000-4000-8000-00000000a881@passkey.fasolya.com',
                             p_method text DEFAULT 'passkey') RETURNS jsonb LANGUAGE sql AS
  $f$ SELECT jsonb_build_object('sub', '00000000-0000-4000-8000-00000000a881', 'role', 'authenticated', 'email', p_email,
       'amr', jsonb_build_array(jsonb_build_object('method', p_method, 'timestamp', extract(epoch FROM now())))) $f$;
SELECT '00000000-0000-4000-8000-00000000a881'::uuid AS sara \gset

-- PK01 30 Face ID accounts an hour per address; the 31st is refused and not counted; other addresses go on
SELECT is((SELECT count(*) FROM generate_series(1, 30) n WHERE pg_temp.signup('10.8.0.1') = 'ok'), 30::bigint,
  'PK01 30 new Face ID accounts from one address in an hour: allowed (a restaurant''s Wi-Fi on a busy night)');
SELECT is((SELECT count(*) FROM public.passkey_signup WHERE ip = '10.8.0.1'), 30::bigint, 'PK01 each one is counted');
SELECT is(pg_temp.signup('10.8.0.1'), 'SIGNUP_LIMIT', 'PK01 the 31st from that address is refused');
SELECT is((SELECT count(*) FROM public.passkey_signup WHERE ip = '10.8.0.1'), 30::bigint, 'PK01 the refused one is not counted');
SELECT is(pg_temp.signup('10.8.0.2'), 'ok', 'PK01 another address is not held back');
SELECT is(pg_temp.signup(NULL), 'INVALID_VALUE', 'PK01 no address: refused');
UPDATE public.passkey_signup SET made_at = now() - interval '61 minutes' WHERE ip = '10.8.0.1';
SELECT is(pg_temp.signup('10.8.0.1'), 'ok', 'PK01 an hour later the address may again');
UPDATE public.passkey_signup SET made_at = now() - interval '25 hours' WHERE ip = '10.8.0.2';
SELECT is(pg_temp.signup('10.8.0.3'), 'ok', 'PK01 setup: one more sign-up');
SELECT is((SELECT count(*) FROM public.passkey_signup WHERE ip = '10.8.0.2'), 0::bigint,
  'PK01 rows older than 24 hours are deleted on the way (an address is personal data)');

-- PK02 no login counts a sign-up, reads the counter or writes it: only the cloud function does, with the address it saw
SELECT ok(NOT has_function_privilege(r, 'public.note_passkey_signup(inet)', 'EXECUTE'),
  'PK02 ' || r || ' may not count a sign-up (it could send any address)') FROM unnest(ARRAY['authenticated', 'anon']) r;
SELECT ok(NOT has_function_privilege(r, 'public.fn_customer_email()', 'EXECUTE'), 'PK02 ' || r || ' may not call fn_customer_email')
  FROM unnest(ARRAY['authenticated', 'anon']) r;
SELECT is(atk.run(atk.cust(atk.c(5)), s), '42501', 'PK02 a customer cannot touch the counter: ' || split_part(s, ' ', 1))
  FROM unnest(ARRAY['SELECT * FROM public.passkey_signup', $$INSERT INTO public.passkey_signup (ip) VALUES ('1.1.1.1')$$,
                    'DELETE FROM public.passkey_signup']) s;
SELECT is(atk.run(atk.cust(atk.c(5)), $$SELECT public.note_passkey_signup('1.1.1.1')$$), '42501', 'PK02 a customer calling the count: refused');

-- PK03 the login's email as the database reads it: the stand-in, in any letter case, is no email; a real one in small letters
SELECT set_config('request.jwt.claims', pg_temp.sara('AB@Passkey.Fasolya.COM')::text, true) AS x \gset
SELECT is(public.fn_customer_email(), NULL, 'PK03 the stand-in address, in any letter case, is no email');
SELECT set_config('request.jwt.claims', '{"email": " Sara@Mail.TEST "}', true) AS x \gset
SELECT is(public.fn_customer_email(), 'sara@mail.test', 'PK03 a real email, trimmed and in small letters');
SELECT set_config('request.jwt.claims', '{}', true) AS x \gset
SELECT is(public.fn_customer_email(), NULL, 'PK03 no email on the login: none');

-- PK04 Sara makes her account with Face ID: her row has no email, never the stand-in, and Account shows none
SELECT atk.allowed(pg_temp.sara(), $$SELECT public.register_customer('Sara Face', 'saraf')$$, 'PK04 a Face ID login makes its account');
SELECT is((SELECT email FROM public.customer WHERE id = :'sara'), NULL, 'PK04 her row has no email (the stand-in is never saved)');
SELECT is(atk.val(pg_temp.sara(), 'SELECT public.get_my_profile()') ->> 'email', NULL, 'PK04 her Account shows no email');
SELECT is(atk.val(pg_temp.sara(), 'SELECT public.get_my_profile()') ->> 'name', 'Sara Face', 'PK04 and her name');
SELECT atk.allowed(pg_temp.sara(), $$SELECT public.register_customer('Sara Face', 'saraf')$$, 'PK04 "Try again": allowed, changes nothing');

-- PK05 "Add email" before the code was typed: the login still has only the stand-in, so nothing is saved
SELECT atk.refused(pg_temp.sara(), $$SELECT public.set_my_customer_email()$$, 'INVALID_VALUE',
  'PK05 refused: the login has no confirmed email yet');

-- PK06 she typed the code: Supabase changed her login's email; it is saved on her row, nobody else's changes
SELECT md5(coalesce(string_agg(id || ':' || coalesce(email, ''), ',' ORDER BY id), '')) AS others FROM public.customer WHERE id <> :'sara' \gset
SELECT is(atk.val(pg_temp.sara('Sara.Face@Mail.TEST'), 'SELECT public.set_my_customer_email()') ->> 'email', 'sara.face@mail.test',
  'PK06 allowed: the email her login now has is saved');
SELECT is((SELECT email FROM public.customer WHERE id = :'sara')::text, 'sara.face@mail.test', 'PK06 on her own row');
SELECT is(atk.val(pg_temp.sara('sara.face@mail.test'), 'SELECT public.get_my_profile()') ->> 'email', 'sara.face@mail.test',
  'PK06 her Account shows it');
SELECT atk.allowed(pg_temp.sara('sara.face@mail.test'), $$SELECT public.set_my_customer_email()$$, 'PK06 "Try again": allowed');
SELECT is((SELECT md5(coalesce(string_agg(id || ':' || coalesce(email, ''), ',' ORDER BY id), '')) FROM public.customer WHERE id <> :'sara'),
  :'others', 'PK06 nobody else''s row changed');

-- PK07 an email another live account has: refused, nothing saved (Supabase refuses it first; this is the database's own gate)
SELECT atk.refused(pg_temp.sara((SELECT email FROM public.customer WHERE id = atk.c(5))), $$SELECT public.set_my_customer_email()$$,
  'EMAIL_TAKEN', 'PK07 refused: another account''s email');

-- PK08 only a customer's own login: staff, a password login and no login are refused
SELECT atk.refused(atk.owner(901), $$SELECT public.set_my_customer_email()$$, 'NO_PERMISSION', 'PK08 a staff login: refused');
SELECT atk.refused(pg_temp.sara('sara.face@mail.test', 'password'), $$SELECT public.set_my_customer_email()$$, 'NO_PERMISSION',
  'PK08 a login made with a password (EMAIL CODE LOGIN RULE point 4): refused');
SELECT atk.refused(atk.anon(), $$SELECT public.set_my_customer_email()$$, '42501', 'PK08 no login: refused');
SELECT atk.refused(pg_temp.sara('sara.face@mail.test', 'password'), $$SELECT public.register_customer('X', NULL)$$, 'NO_PERMISSION',
  'PK08 a password login makes no account either');

-- PK09 a deleted account saves nothing; opened again with Face ID, it again has no email
SELECT atk.allowed(pg_temp.sara(), $$SELECT public.delete_customer_account()$$, 'PK09 setup: Sara deletes her account');
SELECT atk.refused(pg_temp.sara('sara.face@mail.test'), $$SELECT public.set_my_customer_email()$$, 'CUSTOMER_INACTIVE',
  'PK09 a deleted account saves no email');
SELECT atk.allowed(pg_temp.sara(), $$SELECT public.register_customer('Sara Again', 'saraa')$$, 'PK09 setup: she opens a new one with Face ID');
SELECT is((SELECT email FROM public.customer WHERE id = :'sara'), NULL, 'PK09 the new account has no email');

-- PK10 the table itself refuses the stand-in as an email, written past every function (DATABASE IS THE GATE RULE)
SELECT is(pg_temp.direct(format($$UPDATE public.customer SET email = %L WHERE id = %L$$, :'sara' || '@passkey.fasolya.com', :'sara')),
  '23514', 'PK10 the customer table refuses a stand-in address as an email');
SELECT is(pg_temp.direct(format($$UPDATE public.customer SET email = 'X@PASSKEY.Fasolya.com' WHERE id = %L$$, :'sara')),
  '23514', 'PK10 in any letter case');
SELECT is(pg_temp.direct(format($$UPDATE public.customer SET email = 'sara@passkey.fasolya.com.example' WHERE id = %L$$, :'sara')),
  'saved', 'PK10 a real address that only looks alike is fine');

-- PK11 GUARD: no function saves the login's email on a customer row as it came; each goes through fn_customer_email, so a
-- new one cannot save a Face ID account's stand-in. Fails before 0288 (register_customer saved auth.jwt() ->> 'email').
SELECT is((SELECT string_agg(p.proname, ', ' ORDER BY p.proname) FROM pg_proc p
            WHERE p.pronamespace = 'public'::regnamespace
              AND p.prosrc ~ $re$(INSERT INTO public\.customer\M[^;]*|UPDATE public\.customer\M[^;]*\memail\s*=\s*[^,;]*)jwt\(\)\s*->>\s*'email'$re$), NULL,
  'PK11 GUARD every function saves a customer''s email through fn_customer_email');

SELECT * FROM finish();
ROLLBACK;
