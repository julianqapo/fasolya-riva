-- sql_test/attack/89_customer_name_required.sql — every customer account has a name and a nickname, with email or Face ID
-- (PASSKEY SIGN-UP RULE point 3, 0291, owner 2026-12-12). register_customer refuses a blank name (NAME_REQUIRED) or a blank
-- nickname (NICKNAME_REQUIRED) and saves nothing; update_my_profile never takes either away; the table itself refuses a live
-- row without both (customer_complete_check). An account kept from before 0291 with none gets them through register_customer,
-- keeping its other choices. Each NM test fails before 0291, when Face ID made an account with no name and no nickname.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- a statement written straight into a table, past every function: the SQLSTATE it ends with, or 'saved'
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
-- Sara, new, after the finger: a passkey login with the stand-in address and no account yet
CREATE FUNCTION pg_temp.sara() RETURNS jsonb LANGUAGE sql AS
  $f$ SELECT jsonb_build_object('sub', '00000000-0000-4000-8000-00000000a891', 'role', 'authenticated',
       'email', '00000000-0000-4000-8000-00000000a891@passkey.fasolya.com',
       'amr', jsonb_build_array(jsonb_build_object('method', 'passkey', 'timestamp', extract(epoch FROM now())))) $f$;
SELECT '00000000-0000-4000-8000-00000000a891'::uuid AS sara \gset

-- NM01 the name step: no name, or only spaces, makes nothing; the same for the nickname
SELECT atk.refused(pg_temp.sara(), $$SELECT public.register_customer(NULL, 'Sara')$$, 'NAME_REQUIRED', 'NM01 Face ID with no name: refused, nothing saved');
SELECT atk.refused(pg_temp.sara(), $$SELECT public.register_customer(E' \t ', 'Sara')$$, 'NAME_REQUIRED', 'NM01 a name of only spaces and a tab is no name');
SELECT atk.refused(pg_temp.sara(), $$SELECT public.register_customer('Sara Haddad', NULL)$$, 'NICKNAME_REQUIRED', 'NM01 no nickname: refused, nothing saved');
SELECT atk.refused(pg_temp.sara(), $$SELECT public.register_customer('Sara Haddad')$$, 'NICKNAME_REQUIRED', 'NM01 the nickname left out (an older app): refused');
SELECT atk.refused(pg_temp.sara(), $$SELECT public.register_customer('Sara Haddad', '   ')$$, 'NICKNAME_REQUIRED', 'NM01 a nickname of only spaces is none');
SELECT atk.refused(pg_temp.sara(), $$SELECT public.register_customer('Sara Haddad', repeat('s', 31))$$, 'INVALID_VALUE', 'NM01 a nickname of 31 characters');
SELECT atk.refused(pg_temp.sara(), $$SELECT public.register_customer(repeat('n', 201), 'Sara')$$, 'INVALID_VALUE', 'NM01 a name of 201 characters');
SELECT atk.refused(atk.cust(atk.c(9)), $$SELECT public.register_customer('', 'x')$$, 'NAME_REQUIRED', 'NM01 an email sign-up with no name: refused too');
SELECT is((SELECT count(*) FROM public.customer WHERE id = :'sara'), 0::bigint, 'NM01 no account was made');

-- NM02 both given: made, trimmed; the stand-in is still never the email
SELECT atk.allowed(pg_temp.sara(), $$SELECT public.register_customer('  Sara Haddad ', ' Sara  ')$$, 'NM02 Sara gives her name and nickname');
SELECT is((SELECT name || '|' || nickname || '|' || COALESCE(email, 'none') FROM public.customer WHERE id = :'sara'), 'Sara Haddad|Sara|none',
  'NM02 saved trimmed, with no email');
SELECT atk.allowed(pg_temp.sara(), $$SELECT public.register_customer('Someone else', 'other')$$, 'NM02 the name step again ("Try again"): allowed');
SELECT is((SELECT name || '|' || nickname FROM public.customer WHERE id = :'sara'), 'Sara Haddad|Sara', 'NM02 and it changes nothing');

-- NM03 Account never takes either away
SELECT atk.refused(pg_temp.sara(), $$SELECT public.update_my_profile(NULL, 'Sara', NULL, 'system')$$, 'NAME_REQUIRED', 'NM03 the name removed: refused');
SELECT atk.refused(pg_temp.sara(), $$SELECT public.update_my_profile('  ', 'Sara', NULL, 'system')$$, 'NAME_REQUIRED', 'NM03 the name blanked: refused');
SELECT atk.refused(pg_temp.sara(), $$SELECT public.update_my_profile('Sara Haddad', NULL, NULL, 'system')$$, 'NICKNAME_REQUIRED', 'NM03 the nickname removed: refused');
SELECT atk.refused(pg_temp.sara(), $$SELECT public.update_my_profile('Sara Haddad', E'\t', NULL, 'system')$$, 'NICKNAME_REQUIRED', 'NM03 the nickname blanked: refused');
SELECT atk.refused(pg_temp.sara(), $$SELECT public.update_my_profile(repeat('n', 201), 'Sara', NULL, 'system')$$, 'INVALID_VALUE', 'NM03 a name of 201 characters');
SELECT atk.allowed(pg_temp.sara(), $$SELECT public.update_my_profile(' Sara H ', ' Sari ', NULL, 'dark')$$, 'NM03 both changed: allowed');
SELECT is((SELECT name || '|' || nickname FROM public.customer WHERE id = :'sara'), 'Sara H|Sari', 'NM03 saved trimmed');

-- NM04 the table itself refuses a live account without both, past every function
SELECT is(pg_temp.direct(format($$UPDATE public.customer SET nickname = NULL WHERE id = %L$$, :'sara')), '23514', 'NM04 a direct write removing the nickname: refused');
SELECT is(pg_temp.direct(format($$UPDATE public.customer SET name = '   ' WHERE id = %L$$, :'sara')), '23514', 'NM04 a direct write blanking the name: refused');
SELECT is(pg_temp.direct($$INSERT INTO public.customer (id, name) VALUES ('00000000-0000-4000-8000-00000000a892', 'Lana')$$), '23514',
  'NM04 a direct insert with no nickname: refused');
SELECT is(pg_temp.direct($$INSERT INTO public.customer (id, nickname) VALUES ('00000000-0000-4000-8000-00000000a892', 'lana')$$), '23514',
  'NM04 a direct insert with no name: refused');

-- NM05 an account kept from before 0291, made with Face ID with no name and no nickname (the CHECK is NOT VALID, so it may
-- exist): register_customer completes it and keeps its look, language and created time
ALTER TABLE public.customer DROP CONSTRAINT customer_complete_check;
INSERT INTO public.customer (id, color_mode, language, created_at) VALUES ('00000000-0000-4000-8000-00000000a893', 'dark', 'ku', now() - interval '1 day');
ALTER TABLE public.customer ADD CONSTRAINT customer_complete_check CHECK (is_deleted
    OR (COALESCE(name ~ '[^[:space:]]', false) AND COALESCE(nickname ~ '[^[:space:]]', false))) NOT VALID;
SELECT atk.refused(atk.cust('00000000-0000-4000-8000-00000000a893'), $$SELECT public.register_customer('Noor', NULL)$$, 'NICKNAME_REQUIRED',
  'NM05 the old account at the name step with no nickname: refused, nothing saved');
SELECT atk.allowed(atk.cust('00000000-0000-4000-8000-00000000a893'), $$SELECT public.register_customer('Noor Aziz', 'Noor')$$,
  'NM05 the old account gives its name and nickname');
SELECT is((SELECT name || '|' || nickname || '|' || color_mode || '|' || language || '|' || (created_at < now() - interval '1 hour')::text
             FROM public.customer WHERE id = '00000000-0000-4000-8000-00000000a893'), 'Noor Aziz|Noor|dark|ku|true',
  'NM05 completed, its look, language and start kept');
SELECT atk.allowed(atk.cust('00000000-0000-4000-8000-00000000a893'), $$SELECT public.register_customer('Other', 'other')$$, 'NM05 again: allowed');
SELECT is((SELECT name FROM public.customer WHERE id = '00000000-0000-4000-8000-00000000a893'), 'Noor Aziz', 'NM05 and a complete account is never changed by it');

-- NM06 a deleted account still opens again empty, now with its new name and nickname (0082)
SELECT atk.allowed(pg_temp.sara(), $$SELECT public.delete_customer_account()$$, 'NM06 setup: Sara deletes her account');
SELECT atk.refused(pg_temp.sara(), $$SELECT public.register_customer('Sara', '')$$, 'NICKNAME_REQUIRED', 'NM06 reopened with no nickname: refused');
SELECT atk.allowed(pg_temp.sara(), $$SELECT public.register_customer('Sara N', 'saran')$$, 'NM06 reopened with both');
SELECT is((SELECT name || '|' || nickname || '|' || color_mode || '|' || is_deleted::text FROM public.customer WHERE id = :'sara'), 'Sara N|saran|system|false',
  'NM06 the same row, open, empty, with the new name and nickname');

SELECT * FROM finish();
ROLLBACK;
