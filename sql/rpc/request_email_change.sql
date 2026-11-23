-- request_email_change(p_request_key uuid, p_new_email text) RETURNS jsonb   [K]
--
-- RUNS ON:   cloud only
-- PURPOSE:   The owner asks to change the business's login email (OWNER EMAIL CHANGE RULE, step 1). Saves a pending
--            request valid for 1 hour and expires any older open one. The app then asks Supabase to send a code to the
--            new email (step 2); this function never makes or returns a code.
-- INPUTS:    the request key; the new email
-- OUTPUT:    {"id": the request, "expires_at": ...}
-- TABLES:    business_email_change (insert, update), business (read), log (insert, cloud mode)
-- LOCKS:     the business lock and the owner's staff row (fn_staff_login); the open request (one UPDATE); the
--            one-open-request UNIQUE index for "only one"
-- CHECKS:    owner only, from the owner's own Supabase login whose email is still business.email (LOGIN_AGAIN, in
--            fn_staff_login); the password typed again in the last 10 minutes (REAUTH_NEEDED: the token's amr time);
--            a valid email, not the current one (INVALID_VALUE), not another business's (EMAIL_TAKEN)
-- CALLED BY: settings (owner), "Change email"
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and
--            staff from the login, never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, REAUTH_NEEDED, INVALID_VALUE, EMAIL_TAKEN, REQUEST_KEY_MISSING,
--            REQUEST_KEY_REUSED, BUSINESS_CLOSED

CREATE FUNCTION public.request_email_change(p_request_key uuid, p_new_email text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_prev jsonb; v_id bigint; v_email text := pg_catalog.lower(pg_catalog.btrim(COALESCE(p_new_email, '')));
  v_auth_at double precision; v_exp timestamptz;
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  -- the owner's own Supabase login with the password typed again just now (a POS login has no amr): someone holding
  -- an unlocked phone cannot change the email
  SELECT pg_catalog.max((a ->> 'timestamp')::double precision) INTO v_auth_at
    FROM pg_catalog.jsonb_array_elements(CASE WHEN pg_catalog.jsonb_typeof(auth.jwt() -> 'amr') = 'array' THEN auth.jwt() -> 'amr' ELSE '[]'::jsonb END) a
   WHERE a ->> 'method' = 'password';
  IF auth.uid() IS NULL OR v_auth_at IS NULL OR pg_catalog.to_timestamp(v_auth_at) < pg_catalog.now() - interval '10 minutes' THEN
    PERFORM public.fn_raise('REAUTH_NEEDED', 'type your password again first', 'staff', l.o_id_staff);
  END IF;
  v_prev := public.fn_request_key_begin(l.o_id_business, p_request_key, 'request_email_change', pg_catalog.jsonb_build_object('e', pg_catalog.md5(v_email)));
  IF v_prev IS NOT NULL THEN RETURN v_prev; END IF;
  IF pg_catalog.char_length(v_email) > 320 OR v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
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
ALTER FUNCTION public.request_email_change(uuid, text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.request_email_change(uuid, text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_email_change(uuid, text) TO authenticated;
