-- 0393_business_needs_a_mailbox
--
-- RUNS ON: cloud
-- WHAT:    A business's owner always has an email of their own:
--          - register_business refuses a login whose email is a Face ID account's stand-in address (EMAIL_NOT_VERIFIED: such an
--            account has no confirmed email until it adds one on Account);
--          - request_email_change refuses it as the new email (INVALID_VALUE), so a business cannot be moved to it later.
-- WHY:     Security review, 2026-12-22 (0392 has the example): both asked only for a confirmed or well-written email, and the
--          stand-in is both. The table refuses it too (0392); here the person gets a clear answer.
-- SAFE:    Both functions keep their inputs, outputs and error codes; only the stand-in address is refused.
-- MATCHES: sql/rpc/register_business.sql, sql/rpc/request_email_change.sql; sql/RULES.md BUSINESS REGISTRATION RULE,
--          OWNER EMAIL CHANGE RULE, PASSKEY SIGN-UP RULE
-- TESTS:   sql_test/attack/126_business_has_a_mailbox.sql

-- sql/rpc/register_business.sql
CREATE OR REPLACE FUNCTION public.register_business(p_name text, p_organization_slug text, p_timezone text, p_base_code text, p_base_symbol text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_uid uuid := auth.uid(); v_email text; v_ok timestamptz; v_origin text; v_type bigint; v_id bigint;
BEGIN
  IF v_uid IS NULL OR auth.jwt() ? 'id_staff' THEN PERFORM public.fn_raise('NO_PERMISSION', 'log in first', NULL, NULL); END IF;
  SELECT pg_catalog.lower(u.email), u.email_confirmed_at INTO v_email, v_ok FROM auth.users u WHERE u.id = v_uid;   -- lowercase, as the table requires
  -- a Face ID account's stand-in address (PASSKEY SIGN-UP RULE) counts as no email: nobody could ever reach the owner (0393)
  IF v_email IS NULL OR v_ok IS NULL OR v_email LIKE '%@passkey.fasolya.com' THEN
    PERFORM public.fn_raise('EMAIL_NOT_VERIFIED', 'confirm your email first', NULL, NULL);
  END IF;
  v_origin := COALESCE(NULLIF(pg_catalog.current_setting('request.headers', true), ''), '{}')::jsonb ->> 'origin';
  SELECT id INTO v_type FROM public.business_type
   WHERE name = COALESCE(pg_catalog.substring(COALESCE(v_origin, ''), '^https://([a-z]+)\.fasolya\.com$'),
                         -- the developer's own computer (0122): <type>.localhost, which browsers send only from that machine
                         pg_catalog.substring(COALESCE(v_origin, ''), '^http://([a-z]+)\.localhost(:[0-9]{1,5})?$'));
  IF v_type IS NULL THEN PERFORM public.fn_raise('INVALID_VALUE', 'sign up on your business type''s address', NULL, NULL); END IF;
  IF COALESCE(p_organization_slug, '') !~ '^[a-z][a-z0-9-]{1,38}[a-z0-9]$'
     OR p_organization_slug IN ('login', 'logout', 'signup', 'account', 'orders', 'settings', 'help', 'offline') THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'a link name of 3 to 40 lowercase letters, digits and hyphens', NULL, NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE organization_slug = p_organization_slug) THEN
    PERFORM public.fn_raise('SLUG_TAKEN', 'this link name is taken', 'business', NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE email = v_email) THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'this email is already registered', 'business', NULL);
  END IF;
  IF pg_catalog.btrim(COALESCE(p_name, '')) = '' OR NOT EXISTS (SELECT 1 FROM pg_catalog.pg_timezone_names WHERE name = p_timezone)
     OR COALESCE(p_base_code, '') !~ '^[A-Z]{3}$' OR pg_catalog.btrim(COALESCE(p_base_symbol, '')) = '' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'check the name, time zone and base currency', NULL, NULL);
  END IF;
  INSERT INTO public.business (organization_slug, email, name, id_business_type, timezone, sync_type)
  VALUES (p_organization_slug, v_email, pg_catalog.btrim(p_name), v_type, p_timezone, 'cloud') RETURNING id INTO v_id;
  INSERT INTO public.currency (id_business, code, symbol, is_base)
  VALUES (v_id, p_base_code, p_base_symbol, true);
  -- SUBSCRIPTION RULE: the free first month; its dates are set by the table (trg_business_subscription_period)
  INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, payment_ref, starts_at, expire_at)
  SELECT v_id, sp.id, 0, sp.currency_code, NULL, pg_catalog.now(), pg_catalog.now() FROM public.subscription_plan sp WHERE sp.is_default;
  RETURN pg_catalog.jsonb_build_object('id_business', v_id);
END
$$;

-- sql/rpc/request_email_change.sql
CREATE OR REPLACE FUNCTION public.request_email_change(p_request_key uuid, p_new_email text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_email text := pg_catalog.lower(pg_catalog.btrim(COALESCE(p_new_email, '')));
  v_exp timestamptz;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  -- the owner's own Supabase login with an email code, at any time (a POS login has no amr): someone who saw the POS
  -- password cannot change the email (OWNER REAUTH RULE, 0313)
  PERFORM public.fn_owner_reauth();
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'request_email_change', pg_catalog.jsonb_build_object('e', pg_catalog.md5(v_email)));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  -- @passkey.fasolya.com: a Face ID account's stand-in address (PASSKEY SIGN-UP RULE), which no inbox receives (0393)
  IF pg_catalog.char_length(v_email) > 320 OR v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' OR v_email LIKE '%@passkey.fasolya.com' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'type a valid email', 'business_email_change', NULL);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND email = v_email) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'this is already the business''s email', 'business', l.o_id_business);
  END IF;
  IF EXISTS (SELECT 1 FROM public.business WHERE email = v_email) THEN
    PERFORM public.fn_raise('EMAIL_TAKEN', 'this email is already registered', 'business', NULL);
  END IF;
  -- a newer request replaces the open one (compare-and-set), so only the newest can be confirmed
  UPDATE public.business_email_change SET status = 'expired', updated_at = pg_catalog.now()
   WHERE id_business = l.o_id_business AND status = 'pending';
  v_exp := pg_catalog.now() + interval '1 hour';
  INSERT INTO public.business_email_change (id_business, id_staff, new_email, expires_at)
  VALUES (l.o_id_business, l.o_id_staff, v_email, v_exp) RETURNING id INTO v_id;
  IF EXISTS (SELECT 1 FROM public.business WHERE id = l.o_id_business AND sync_type = 'cloud') THEN
    PERFORM public.fn_log(l.o_id_business, 'business_email_change', v_id, 'insert', pg_catalog.jsonb_build_object('email_change', 'requested'), l.o_id_staff, NULL);
  END IF;
  RETURN public.fn_request_key_finish(l.o_id_business, p_request_key, pg_catalog.jsonb_build_object('id', v_id, 'expires_at', v_exp));
END
$$;
