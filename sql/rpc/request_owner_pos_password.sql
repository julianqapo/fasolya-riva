-- request_owner_pos_password(p_password text) RETURNS jsonb
--
-- RUNS ON:   cloud only
-- PURPOSE:   OWNER PASSWORD FROM THE CLOUD RULE: the owner of a business working on its shop PC sets a new shop PC password
--            from the cloud address, with their email login, e.g. because they forgot it (the shop PC accepts only the
--            username and password, and the cloud copy of a hybrid business is read only). The password is checked
--            (STAFF PASSWORD RULE), hashed here and kept in business_sync until the shop PC takes it (get_sync_position,
--            apply_owner_pos_password, confirm_owner_pos_password). Only the owner's own password: the function takes no
--            staff, the username stays, and it works only from the owner's own email login.
-- INPUTS:    the new password
-- OUTPUT:    {"requested_at": when}
-- TABLES:    business_sync (update: pos_reset_hash, pos_reset_at), business, staff (read)
-- LOCKS:     the business lock (fn_staff_login), then the business_sync row by its UPDATE
-- CHECKS:    the owner only (NO_PERMISSION), from their email login at any time (0313; EMAIL_LOGIN_NEEDED, OWNER
--            REAUTH RULE: a POS login is refused, so a stolen shop PC login can never set a new password); the business
--            works on its shop PC (INVALID_VALUE: on the cloud, set_owner_pos_login changes it at once); the owner has a
--            username login (INVALID_VALUE); a strong password (WEAK_PASSWORD)
-- RECORD:    business_sync.pos_reset_at here (the cloud Log of a hybrid business is read only, SYNC LOCK GUARD); the shop PC
--            writes the Log row when it applies it, and that row syncs back (P10 list)
-- CALLED BY: settings (owner), on the cloud address of a hybrid business
-- ACCESS:    granted to logins (authenticated). SECURITY DEFINER, SET search_path = '', business and staff from the login,
--            never from inputs (RPC ONLY RULE).
-- ERRORS:    NO_PERMISSION, STAFF_INACTIVE, LOGIN_AGAIN, EMAIL_LOGIN_NEEDED, INVALID_VALUE, WEAK_PASSWORD

CREATE FUNCTION public.request_owner_pos_password(p_password text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE l record; v_at timestamptz := pg_catalog.now();
BEGIN
  SELECT * INTO l FROM public.fn_staff_login(NULL, true);
  PERFORM public.fn_owner_reauth();   -- OWNER REAUTH RULE: the owner's email login, at any time (0313); never the POS login
  IF (SELECT sync_type FROM public.business WHERE id = l.o_id_business) <> 'hybrid' THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'on the cloud, change it with your username and password login', 'business', l.o_id_business);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.staff WHERE id_business = l.o_id_business AND id = l.o_id_staff AND username IS NOT NULL) THEN
    PERFORM public.fn_raise('INVALID_VALUE', 'set your username and password login first', 'staff', l.o_id_staff);
  END IF;
  PERFORM public.fn_check_password(p_password);   -- STAFF PASSWORD RULE
  UPDATE public.business_sync SET pos_reset_hash = extensions.crypt(p_password, extensions.gen_salt('bf', 10)), pos_reset_at = v_at,
         updated_at = v_at
   WHERE id_business = l.o_id_business;
  RETURN pg_catalog.jsonb_build_object('requested_at', v_at);
END
$$;
ALTER FUNCTION public.request_owner_pos_password(text) OWNER TO fasolya_api;
REVOKE ALL ON FUNCTION public.request_owner_pos_password(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.request_owner_pos_password(text) TO authenticated;
