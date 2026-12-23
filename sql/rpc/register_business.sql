-- register_business(p_name text, p_organization_slug text, p_timezone text, p_base_code text, p_base_symbol text)
--   RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   Sign-up (BUSINESS REGISTRATION RULE, CLOUD FIRST RULE): creates the business in cloud mode and its base currency
--            in one transaction; triggers add the owner's staff row, the invoice counter, the sync row and the drawer
--            row; and the free first month on the default plan (SUBSCRIPTION RULE, 0114). The email is the confirmed login's own; the business type is the address the page was opened on
--            (the request's Origin, <type>.fasolya.com, or <type>.localhost on a developer's computer: 0122), never an
--            input. A forged Origin can only change the
--            caller's own new business.
-- INPUTS:    the business's name, link name (slug), time zone (IANA), and the base currency (code, symbol; no decimal places: MONEY IS A NUMBER RULE, 0244)
-- OUTPUT:    {"id_business": id}
-- TABLES:    auth.users (read), business_type (read), subscription_plan (read), business, currency, business_subscription (insert)
-- LOCKS:     the UNIQUE slug and email rules
-- CHECKS:    a logged-in, not-yet-owner login (NO_PERMISSION) with a confirmed email of its own (EMAIL_NOT_VERIFIED; a Face ID
--            account has none until it adds one: its stand-in address is marked confirmed, but no inbox receives it, 0393);
--            a known type address (INVALID_VALUE); a valid slug (INVALID_VALUE), free (SLUG_TAKEN); email not used
--            (EMAIL_TAKEN); a valid time zone and currency (INVALID_VALUE)
-- CALLED BY: the sign-up page of <type>.fasolya.com
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff / customer from the login, never from inputs (RPC ONLY RULE). 
-- ERRORS:    NO_PERMISSION, EMAIL_NOT_VERIFIED, INVALID_VALUE, SLUG_TAKEN, EMAIL_TAKEN

CREATE FUNCTION public.register_business(p_name text, p_organization_slug text, p_timezone text, p_base_code text, p_base_symbol text)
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
ALTER FUNCTION public.register_business(text, text, text, text, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.register_business(text, text, text, text, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.register_business(text, text, text, text, text) TO authenticated;
