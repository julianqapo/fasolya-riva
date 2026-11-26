-- 0122_register_business_on_localhost
--
-- RUNS ON: cloud
-- WHAT:    register_business also takes the business type from a developer's own address, http://<type>.localhost
--          (any port), besides https://<type>.fasolya.com.
-- WHY:     Owners sign up with the same email-code login they log in with (EMAIL CODE LOGIN RULE, owner 2026-11-26),
--          and the staff app is built and tried on the developer's computer against the development database
--          (DEVELOPMENT DATABASE RULE). From http://localhost the function refused every sign-up (INVALID_VALUE), so
--          sign-up could not be tried before release. It adds no risk on any database: the Origin is only ever trusted
--          to pick the caller's OWN new business's type (a forged one can do no more than the real address could), and a
--          browser sends a *.localhost origin only from a page on that same machine.
-- MATCHES: sql/rpc/register_business.sql; sql/RULES.md BUSINESS REGISTRATION RULE, EMAIL CODE LOGIN RULE

CREATE OR REPLACE FUNCTION public.register_business(p_name text, p_organization_slug text, p_timezone text, p_base_code text, p_base_symbol text,
  p_base_decimal_places integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_uid uuid := auth.uid(); v_email text; v_ok timestamptz; v_origin text; v_type bigint; v_id bigint;
BEGIN
  IF v_uid IS NULL OR auth.jwt() ? 'id_staff' THEN PERFORM public.fn_raise('NO_PERMISSION', 'log in first', NULL, NULL); END IF;
  SELECT pg_catalog.lower(u.email), u.email_confirmed_at INTO v_email, v_ok FROM auth.users u WHERE u.id = v_uid;   -- lowercase, as the table requires
  IF v_email IS NULL OR v_ok IS NULL THEN PERFORM public.fn_raise('EMAIL_NOT_VERIFIED', 'confirm your email first', NULL, NULL); END IF;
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
     OR COALESCE(p_base_code, '') !~ '^[A-Z]{3}$' OR pg_catalog.btrim(COALESCE(p_base_symbol, '')) = '' OR p_base_decimal_places NOT BETWEEN 0 AND 4 THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'check the name, time zone and base currency', NULL, NULL);
  END IF;
  INSERT INTO public.business (organization_slug, email, name, id_business_type, timezone, sync_type)
  VALUES (p_organization_slug, v_email, pg_catalog.btrim(p_name), v_type, p_timezone, 'cloud') RETURNING id INTO v_id;
  INSERT INTO public.currency (id_business, code, symbol, decimal_places, is_base)
  VALUES (v_id, p_base_code, p_base_symbol, p_base_decimal_places, true);
  -- SUBSCRIPTION RULE: the free first month; its dates are set by the table (trg_business_subscription_period)
  INSERT INTO public.business_subscription (id_business, id_subscription_plan, fee, currency_code, payment_ref, starts_at, expire_at)
  SELECT v_id, sp.id, 0, sp.currency_code, NULL, pg_catalog.now(), pg_catalog.now() FROM public.subscription_plan sp WHERE sp.is_default;
  RETURN pg_catalog.jsonb_build_object('id_business', v_id);
END
$$;
