-- fn_admin_login(p_change boolean) RETURNS bigint
--
-- RUNS ON:   cloud only
-- PURPOSE:   The first line of every admin function (ADMIN LOGIN RULE): the login must be an admin's own Supabase login,
--            linked to an admin_user row that is not switched off, and made with a code sent to the email. For a change
--            (p_change: adding a month, an admin, an alert address), that code must have been typed in the last 10 minutes
--            (owner, 2026-12-20). A change also takes the admin lock first, so admin changes run one after another.
--            Why 10 minutes for admins when owners have no limit (OWNER REAUTH RULE, 0313): an admin login reaches every
--            business. Example: an admin's laptop left open in a café; whoever sits down can read, but cannot add a month
--            or an admin without a new code from the admin's mailbox.
-- INPUTS:    p_change  true for a function that changes something
-- OUTPUT:    the admin's admin_user.id
-- TABLES:    admin_user (read)
-- LOCKS:     for a change, the admin lock (pg_advisory_xact_lock(3, 0): its own key space, never a business's lock, taken
--            before any business lock)
-- CHECKS:    a Supabase login linked to an admin not switched off (NO_PERMISSION: also every POS, shop PC and customer
--            login); an email code typed (EMAIL_LOGIN_NEEDED); for a change, typed in the last 10 minutes (ADMIN_CODE_NEEDED)
-- CALLED BY: every admin_ function but admin_sign_in, which links the login first
-- ACCESS:    internal, never granted. SET search_path = ''.
-- ERRORS:    NO_PERMISSION, EMAIL_LOGIN_NEEDED, ADMIN_CODE_NEEDED

CREATE FUNCTION public.fn_admin_login(p_change boolean)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE v_id bigint; v_amr jsonb;
BEGIN
  IF p_change THEN
    PERFORM pg_catalog.pg_advisory_xact_lock(3, 0);   -- the admin lock: two admins switching each other off run one after the other
  END IF;
  SELECT id INTO v_id FROM public.admin_user WHERE id_auth_user = auth.uid() AND disabled_at IS NULL;
  IF auth.uid() IS NULL OR v_id IS NULL THEN
    PERFORM public.fn_raise('NO_PERMISSION', 'not an admin', NULL, NULL);
  END IF;
  v_amr := CASE WHEN pg_catalog.jsonb_typeof(auth.jwt() -> 'amr') = 'array' THEN auth.jwt() -> 'amr' ELSE '[]'::jsonb END;
  IF NOT EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(v_amr) a WHERE a ->> 'method' = 'otp') THEN
    PERFORM public.fn_raise('EMAIL_LOGIN_NEEDED', 'an admin signs in with a code sent to the email', 'admin_user', v_id);
  END IF;
  IF p_change AND NOT EXISTS (SELECT 1 FROM pg_catalog.jsonb_array_elements(v_amr) a
                               WHERE a ->> 'method' = 'otp' AND pg_catalog.jsonb_typeof(a -> 'timestamp') = 'number'
                                 AND (a ->> 'timestamp')::numeric >= pg_catalog.date_part('epoch', pg_catalog.now()) - 600) THEN
    PERFORM public.fn_raise('ADMIN_CODE_NEEDED', 'a change needs an email code from the last 10 minutes', 'admin_user', v_id);
  END IF;
  RETURN v_id;
END
$$;
ALTER FUNCTION public.fn_admin_login(boolean) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.fn_admin_login(boolean) FROM PUBLIC;
