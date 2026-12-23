-- sql_test/attack/126_business_has_a_mailbox.sql — a business's owner always has an email of their own (0392, 0393, cloud; security
-- review 2026-12-22). A Face ID account carries a stand-in address (<random>@passkey.fasolya.com) that Supabase marks as
-- confirmed and no inbox receives (PASSKEY SIGN-UP RULE). It may not register a business, a business may not be moved to it,
-- and the table refuses it past every function. Each refusal fails before 0392 / 0393.
BEGIN;
\ir _setup.sql
SELECT * FROM no_plan();

-- a statement written straight into a table, past every function
CREATE FUNCTION pg_temp.direct(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_state text; v_rule text;
BEGIN
  BEGIN
    EXECUTE p_sql;
    RAISE EXCEPTION USING ERRCODE = 'P0999';
  EXCEPTION WHEN OTHERS THEN
    GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_rule = CONSTRAINT_NAME;
    RETURN CASE v_state WHEN 'P0999' THEN 'saved' ELSE v_state || ' ' || v_rule END;
  END;
END $f$;
-- a login as Supabase gives it: its id, its email, signed in with a passkey or an email code
CREATE FUNCTION pg_temp.login(p_id uuid, p_email text, p_method text) RETURNS jsonb LANGUAGE sql AS
  $f$ SELECT jsonb_build_object('sub', p_id, 'role', 'authenticated', 'email', p_email,
       'amr', jsonb_build_array(jsonb_build_object('method', p_method, 'timestamp', extract(epoch FROM now())))) $f$;
SELECT '00000000-0000-4000-8000-00000000b261'::uuid AS face, '00000000-0000-4000-8000-00000000b262'::uuid AS alike \gset
SELECT :'face' || '@passkey.fasolya.com' AS standin \gset
SELECT set_config('request.headers', '{"origin":"https://restaurant.fasolya.com"}', true) AS x \gset
INSERT INTO auth.users (id, email, email_confirmed_at) VALUES (:'face', :'standin', now()), (:'alike', 'omar@passkey.fasolya.com.example', now());

-- BM01 a Face ID account registers a business: refused, nothing saved, the link name stays free. The email code method too:
-- customer-signup signs the new login in with a one-time link, which Supabase calls 'otp'
SELECT atk.refused(pg_temp.login(:'face', :'standin', m), $$SELECT public.register_business('X', 'atk-face', 'Asia/Baghdad', 'IQD', 'IQD')$$,
  'EMAIL_NOT_VERIFIED', 'BM01 refused: a Face ID account with no email of its own (' || m || ')') FROM unnest(ARRAY['passkey', 'otp']) m;
UPDATE auth.users SET email = 'AB@Passkey.Fasolya.COM' WHERE id = :'face';
SELECT atk.refused(pg_temp.login(:'face', 'AB@Passkey.Fasolya.COM', 'otp'),
  $$SELECT public.register_business('X', 'atk-face', 'Asia/Baghdad', 'IQD', 'IQD')$$, 'EMAIL_NOT_VERIFIED', 'BM01 refused in any letter case');
SELECT is((SELECT count(*) FROM public.business WHERE organization_slug = 'atk-face'), 0::bigint, 'BM01 the link name is still free');

-- BM02 the same account adds its real email on Account (Supabase changes the login's email once the code is typed): allowed
UPDATE auth.users SET email = 'face.owner@atk.test' WHERE id = :'face';
SELECT atk.allowed(pg_temp.login(:'face', 'face.owner@atk.test', 'otp'),
  $$SELECT public.register_business('X', 'atk-face', 'Asia/Baghdad', 'IQD', 'IQD')$$, 'BM02 allowed: with an email of its own');
SELECT is((SELECT email FROM public.business WHERE organization_slug = 'atk-face')::text, 'face.owner@atk.test', 'BM02 the business has that email');
SELECT atk.allowed(pg_temp.login(:'alike', 'omar@passkey.fasolya.com.example', 'otp'),
  $$SELECT public.register_business('Y', 'atk-alike', 'Asia/Baghdad', 'IQD', 'IQD')$$, 'BM02 allowed: an address that only looks alike');

-- BM03 the owner moves the business to a stand-in address: refused, no request saved; a real one is still accepted
SELECT atk.refused(atk.owner_email(901), format('SELECT public.request_email_change(gen_random_uuid(), %L)', e), 'INVALID_VALUE',
  'BM03 refused: the business''s email cannot become ' || e) FROM unnest(ARRAY['x@passkey.fasolya.com', ' X@Passkey.Fasolya.COM ']) e;
SELECT atk.allowed(atk.owner_email(901), $$SELECT public.request_email_change(gen_random_uuid(), 'riva.real@atk.test')$$,
  'BM03 allowed: a real address');

-- BM04 the table itself refuses it, written past every function (DATABASE IS THE GATE RULE)
SELECT is(pg_temp.direct($$UPDATE public.business SET email = 'x@passkey.fasolya.com' WHERE id = 901$$), '23514 business_email_real_check',
  'BM04 the business table refuses a stand-in as its email');
SELECT is(pg_temp.direct($$INSERT INTO public.business (organization_slug, email, name, id_business_type, timezone)
  SELECT 'atk-direct', 'y@passkey.fasolya.com', 'X', id, 'Asia/Baghdad' FROM public.business_type WHERE name = 'restaurant'$$),
  '23514 business_email_real_check', 'BM04 a new business too');
SELECT is(pg_temp.direct($$UPDATE public.business SET email = 'x@passkey.fasolya.com.example' WHERE id = 901$$), 'saved',
  'BM04 an address that only looks alike is fine');

SELECT * FROM finish();
ROLLBACK;
