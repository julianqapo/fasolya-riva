-- 0288_passkey_accounts
--
-- RUNS ON: cloud
-- WHAT:    Customers may make their account with Face ID or a fingerprint (a passkey), with no email (PASSKEY SIGN-UP RULE):
--          - table passkey_signup and note_passkey_signup: the customer-signup cloud function counts each such account by
--            the address it came from and refuses the 31st in an hour (SIGNUP_LIMIT); rows older than 24 hours go.
--          - fn_customer_email: the login's real email, or NULL for the stand-in address (<random>@passkey.fasolya.com)
--            Supabase needs on a login before it may use a passkey.
--          - register_customer saves fn_customer_email(), so a Face ID account's row has no email (never the stand-in).
--          - customer: CHECK the email is never the stand-in (customer_email_real_check, NOT VALID).
--          - set_my_customer_email: after the customer adds an email on Account and types its code, saves the login's
--            now-confirmed email on their row (EMAIL_TAKEN when another live account has it).
-- WHY:     Owner, 2026-12-12: customers choose Face ID / a fingerprint or an email code, Face ID shown first. Supabase lets
--          a passkey be added only to a login with a confirmed email, so the cloud makes the login with an address only
--          Fasolya owns; nobody can read mail sent there. Without the limit, a script could make millions of empty
--          accounts, each one billed by Supabase as an active user.
--          Example: Sara taps "Create account with Face ID", looks at her phone and is in; her Account says "No email
--          yet" until she adds one.
-- SAFE:    One new table, three new functions and one CHECK added NOT VALID (no saved email can be a stand-in: the address
--          did not exist before); register_customer keeps its inputs and output. No row changes.
-- MATCHES: sql/tables/passkey_signup.sql, sql/tables/customer.sql, sql/rpc/note_passkey_signup.sql, sql/rpc/fn_customer_email.sql,
--          sql/rpc/register_customer.sql, sql/rpc/set_my_customer_email.sql; sql/RULES.md PASSKEY SIGN-UP RULE
-- TESTS:   sql_test/attack/87_passkey_accounts.sql

-- tables/customer.sql (SAFE CONSTRAINT RULE: NOT VALID; no saved row can break it, since no Face ID account existed before)
ALTER TABLE public.customer ADD CONSTRAINT customer_email_real_check
  CHECK (email IS NULL OR pg_catalog.lower(email) NOT LIKE '%@passkey.fasolya.com') NOT VALID;

-- tables/passkey_signup.sql
CREATE TABLE public.passkey_signup (
  id       bigserial   NOT NULL,
  ip       inet        NOT NULL,
  made_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT passkey_signup_pkey PRIMARY KEY (id)
);

CREATE INDEX passkey_signup_ip_idx ON public.passkey_signup (ip, made_at);
CREATE INDEX passkey_signup_made_at_idx ON public.passkey_signup (made_at);
ALTER TABLE public.passkey_signup ENABLE ROW LEVEL SECURITY;   -- no policy, no grant: no login reads it
GRANT DELETE ON public.passkey_signup TO fasolya_api;   -- rows older than 24 hours (SOFT-DELETE RULE list)

-- rpc/note_passkey_signup.sql
CREATE FUNCTION public.note_passkey_signup(p_ip inet)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  IF p_ip IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'no address', NULL, NULL); END IF;
  PERFORM pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('passkey_signup ' || p_ip::text, 0));

  DELETE FROM public.passkey_signup WHERE made_at < pg_catalog.now() - interval '24 hours';
  IF (SELECT pg_catalog.count(*) FROM public.passkey_signup
       WHERE ip = p_ip AND made_at > pg_catalog.now() - interval '1 hour') >= 30 THEN
    PERFORM public.fn_raise('SIGNUP_LIMIT', 'too many new accounts from this address in the last hour', NULL, NULL);
  END IF;
  INSERT INTO public.passkey_signup (ip) VALUES (p_ip);
END
$$;
ALTER FUNCTION public.note_passkey_signup(inet) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.note_passkey_signup(inet) FROM PUBLIC;

-- rpc/fn_customer_email.sql
CREATE FUNCTION public.fn_customer_email()
RETURNS text
LANGUAGE sql
STABLE
SET search_path = ''
AS $$
  SELECT CASE WHEN v.e LIKE '%@passkey.fasolya.com' THEN NULL ELSE v.e END
    FROM (SELECT NULLIF(pg_catalog.lower(pg_catalog.btrim(auth.jwt() ->> 'email')), '') AS e) v
$$;
ALTER FUNCTION public.fn_customer_email() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_customer_email() FROM PUBLIC;

-- rpc/register_customer.sql
CREATE OR REPLACE FUNCTION public.register_customer(p_name text, p_nickname text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_id bigint; v_prev jsonb;
BEGIN
  v_me := public.fn_customer_uid();   -- not fn_customer_login: a deleted account may open a new one (0082)

  IF pg_catalog.char_length(COALESCE(p_nickname, '')) > 30 THEN PERFORM public.fn_raise('INVALID_VALUE', 'a nickname has at most 30 characters', NULL, NULL); END IF;
  INSERT INTO public.customer (id, email, name, nickname) VALUES (v_me, public.fn_customer_email(), p_name, NULLIF(pg_catalog.btrim(p_nickname), ''))
  ON CONFLICT (id) DO UPDATE SET email = EXCLUDED.email, name = EXCLUDED.name, nickname = EXCLUDED.nickname, photo_choice = 'default', photo_path = NULL,
     enable_chat = true, color_mode = 'system', language = NULL, is_deleted = false, deleted_at = NULL, created_at = pg_catalog.now()
   WHERE public.customer.is_deleted;
  RETURN pg_catalog.jsonb_build_object('id', v_me);
END
$$;
ALTER FUNCTION public.register_customer(text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.register_customer(text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_customer(text, text) TO authenticated;

-- rpc/set_my_customer_email.sql
CREATE FUNCTION public.set_my_customer_email()
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_me uuid; v_email text;
BEGIN
  v_me := public.fn_customer_login();
  v_email := public.fn_customer_email();
  IF v_email IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'this login has no confirmed email yet', 'customer', NULL); END IF;

  BEGIN
    UPDATE public.customer SET email = v_email WHERE id = v_me AND NOT is_deleted;
    IF NOT FOUND THEN PERFORM public.fn_raise('NOT_FOUND', 'no account', 'customer', NULL); END IF;
  EXCEPTION WHEN unique_violation THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'another account uses this email', 'customer', NULL);
  END;
  RETURN pg_catalog.jsonb_build_object('id', v_me, 'email', v_email);
END
$$;
ALTER FUNCTION public.set_my_customer_email() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.set_my_customer_email() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.set_my_customer_email() TO authenticated;
