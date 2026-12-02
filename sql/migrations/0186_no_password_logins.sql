-- 0186_no_password_logins
--
-- RUNS ON: cloud
-- WHAT:    EMAIL CODE LOGIN RULE: a Supabase login made with a password gets nothing. custom_access_token_hook adds no
--          business claims to it, and fn_owner_reauth accepts only an email code (amr method 'otp'; it took 'password' too
--          since 0093). The customer side refuses it in 0187 (fn_customer_uid runs on both servers).
-- WHY:     the apps never show a password, but Supabase's public sign-up address still accepts an email with a password,
--          without proving the person holds that mailbox. Example: someone signs up through that address with Riva's
--          business email and a password; before this, the hook gave that login Riva's owner claims.
-- MATCHES: sql/rpc/custom_access_token_hook.sql, sql/rpc/fn_owner_reauth.sql; sql/RULES.md EMAIL CODE LOGIN RULE,
--          OWNER REAUTH RULE

-- rpc/custom_access_token_hook.sql
CREATE OR REPLACE FUNCTION public.custom_access_token_hook(event jsonb)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE v_email text := pg_catalog.lower(event -> 'claims' ->> 'email'); v_claims jsonb := event -> 'claims'; v_biz bigint; v_staff bigint;
BEGIN
  SELECT s.id_business, s.id INTO v_biz, v_staff FROM public.staff s JOIN public.business b ON b.id = s.id_business
   WHERE b.email = v_email AND s.is_admin AND b.closed_at IS NULL;
  v_claims := v_claims - 'id_business' - 'id_staff' - 'login_kind';
  IF v_staff IS NOT NULL AND NOT COALESCE(v_claims -> 'amr', '[]'::jsonb) @> '[{"method":"password"}]'
     AND COALESCE(event ->> 'authentication_method', '') <> 'password' THEN
    v_claims := v_claims || pg_catalog.jsonb_build_object('id_business', v_biz, 'id_staff', v_staff);
  END IF;
  RETURN pg_catalog.jsonb_set(event, '{claims}', v_claims);
END
$$;
ALTER FUNCTION public.custom_access_token_hook(jsonb) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.custom_access_token_hook(jsonb) FROM PUBLIC;

-- rpc/fn_owner_reauth.sql
CREATE OR REPLACE FUNCTION public.fn_owner_reauth()
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_auth_at double precision;
BEGIN
  SELECT pg_catalog.max((a ->> 'timestamp')::double precision) INTO v_auth_at
    FROM pg_catalog.jsonb_array_elements(CASE WHEN pg_catalog.jsonb_typeof(auth.jwt() -> 'amr') = 'array' THEN auth.jwt() -> 'amr' ELSE '[]'::jsonb END) a
   WHERE a ->> 'method' = 'otp';
  IF auth.uid() IS NULL OR v_auth_at IS NULL OR pg_catalog.to_timestamp(v_auth_at) < pg_catalog.now() - interval '10 minutes' THEN
    PERFORM public.fn_raise('REAUTH_NEEDED', 'log in again with the code sent to your email first', 'staff', NULL);
  END IF;
END
$$;
ALTER FUNCTION public.fn_owner_reauth() OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_owner_reauth() FROM PUBLIC;
